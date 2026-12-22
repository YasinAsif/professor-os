"""Extra and practice quizzes: allowed when the quiz marks are used up, and never harmful to a grade."""

import csv
import io
import itertools
import random
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

from app.models.assignment import Assignment
from app.models.submission import Submission
from app.services.analytics_service import _best_replacements, compute_student_course_grade
from test_course_roles_and_records import ADMIN, OTHER, PROF, STUDENT, call, factory  # noqa: F401

PAST = datetime.now(timezone.utc) - timedelta(days=2)


def _quiz(aid, weight=5.0, counting="normal", category="quiz", **extra):
    return SimpleNamespace(id=aid, category=category, weightage=weight, counting=counting,
                           max_marks=10.0, deadline=None, status="published", **extra)


def _mark(aid, score):
    return SimpleNamespace(id=aid, assignment_id=aid, status="graded", score=score, submitted_at=None)


def _grade(quizzes, marks, **kwargs):
    return compute_student_course_grade(quizzes, [_mark(a, s) for a, s in marks.items()], **kwargs)


THREE = [_quiz(1), _quiz(2), _quiz(3)]
MARKS = {1: 8, 2: 4, 3: 9}  # 10.5 of 15


def test_extra_quiz_replaces_the_weakest_one():
    g = _grade(THREE + [_quiz(4, 0, "extra")], {**MARKS, 4: 7})
    assert g["internal_score"] == 12.0
    assert g["graded_weight"] == 15.0
    assert g["replaced_quizzes"] == {2: 4}


def test_a_poor_or_skipped_extra_quiz_costs_nothing():
    before = _grade(THREE, MARKS)
    assert _grade(THREE + [_quiz(4, 0, "extra")], {**MARKS, 4: 1}) == before
    skipped = _quiz(4, 0, "extra")
    skipped.deadline = PAST
    assert _grade(THREE + [skipped], MARKS, submitted_ids={1, 2, 3}) == _grade(THREE, MARKS, submitted_ids={1, 2, 3})


def test_extra_quiz_makes_up_for_a_missed_one():
    missed = _quiz(2)
    missed.deadline = PAST
    g = _grade([_quiz(1), missed, _quiz(3, 0, "extra")], {1: 8, 3: 6}, submitted_ids={1, 3})
    assert g["internal_score"] == 7.0
    assert g["replaced_quizzes"] == {2: 3}


def test_an_extra_quiz_never_replaces_an_assignment_or_counts_alone():
    assert _grade([_quiz(1, category="assignment"), _quiz(2, 0, "extra")], {1: 2, 2: 10})["internal_score"] == 1.0
    assert _grade([_quiz(2, 0, "extra")], {2: 10})["current_percentage"] is None


def test_practice_quiz_never_counts():
    for score in (0, 10):
        assert _grade(THREE + [_quiz(4, 0, "practice")], {**MARKS, 4: score}) == _grade(THREE, MARKS)


def test_quizzes_without_a_weightage_can_be_replaced_too():
    g = _grade([_quiz(1, 0), _quiz(2, 0), _quiz(3, 0, "extra")], {1: 10, 2: 0, 3: 5})
    assert g["internal_score"] == 22.5  # two quizzes share the 30 marks


def test_several_extra_quizzes_give_the_best_possible_result():
    """Compared with trying every pairing."""
    rng = random.Random(7)
    for _ in range(300):
        quizzes = [(i, rng.randint(0, 10) / 10, rng.choice([2, 5, 10])) for i in range(rng.randint(0, 4))]
        extras = [(100 + i, rng.randint(0, 10) / 10) for i in range(rng.randint(0, 3))]
        slots = [e for e in extras] + [None] * len(quizzes)
        best = max(
            sum((e[1] - q[1]) * q[2] for q, e in zip(quizzes, choice) if e)
            for choice in itertools.permutations(slots, len(quizzes))
        )
        pairs = _best_replacements(quizzes, extras)
        assert abs(sum(p[2] for p in pairs) - best) < 1e-9
        assert len({p[0] for p in pairs}) == len({p[1] for p in pairs}) == len(pairs)


# ── Through the API ──────────────────────────────────

URL = "/courses/1/assignments"


def _body(title, **values):
    return {"title": title, "type": "text", "category": "quiz", "max_marks": 10, **values}


async def _fill_quiz_marks(factory):
    """Use up all 15 quiz marks with two graded quizzes."""
    async with factory() as s:
        for aid, score in ((21, 9), (22, 2)):
            s.add(Assignment(id=aid, course_id=1, title=f"Quiz {aid}", type="text", category="quiz",
                             weightage=7.5, max_marks=10, status="published"))
            s.add(Submission(assignment_id=aid, student_id=STUDENT, content="x", status="graded", score=score))
        await s.commit()


async def test_full_quiz_marks_still_allow_extra_and_practice(call, factory):
    await _fill_quiz_marks(factory)
    refused = await call(PROF, "POST", URL, json=_body("Quiz 3", weightage=5))
    assert refused.status_code == 400 and "extra or practice" in refused.text
    for kind in ("extra", "practice"):
        made = await call(PROF, "POST", URL, json=_body(kind, counting=kind, weightage=5))
        assert made.status_code == 201, made.text
        assert (made.json()["counting"], made.json()["weightage"]) == (kind, 0.0)


async def test_only_a_quiz_can_be_extra(call):
    for category in ("assignment", "midterm"):
        r = await call(PROF, "POST", URL, json=_body("X", category=category, counting="extra"))
        assert r.status_code == 400, r.text
    assert (await call(PROF, "POST", URL, json=_body("X", counting="bonus"))).status_code == 422


async def test_switching_kind_obeys_the_marks_left_and_freezes_after_grading(call, factory):
    await _fill_quiz_marks(factory)
    aid = (await call(PROF, "POST", URL, json=_body("Extra", counting="extra"))).json()["id"]
    r = await call(PROF, "PUT", f"{URL}/{aid}", json={"counting": "normal", "weightage": 5})
    assert r.status_code == 400
    r = await call(PROF, "PUT", f"{URL}/{aid}", json={"category": "assignment"})
    assert r.status_code == 400
    assert (await call(PROF, "PUT", f"{URL}/{aid}", json={"counting": "practice"})).json()["counting"] == "practice"
    assert (await call(PROF, "PUT", f"{URL}/21", json={"counting": "practice"})).status_code == 409


async def test_student_teacher_and_gradebook_agree(call, factory):
    await _fill_quiz_marks(factory)
    async with factory() as s:
        for aid, kind, score in ((23, "extra", 8), (24, "practice", 0)):
            s.add(Assignment(id=aid, course_id=1, title=f"{kind} quiz", type="text", category="quiz",
                             weightage=0, counting=kind, max_marks=10, status="published"))
            s.add(Submission(assignment_id=aid, student_id=STUDENT, content="x", status="graded", score=score))
        s.add(Assignment(id=25, course_id=1, title="Missed", type="text", category="assignment",
                         weightage=5, max_marks=10, status="published", deadline=PAST))
        await s.commit()

    mine = (await call(STUDENT, "GET", "/courses/1/grades/me")).json()
    assert mine["replaced_quizzes"] == [{"quiz_title": "Quiz 22", "extra_title": "extra quiz"}]
    analytics = (await call(PROF, "GET", "/courses/1/analytics")).json()
    assert analytics["internal_score"] == mine["internal_score"]
    text = (await call(PROF, "GET", "/courses/1/gradebook/csv")).text
    row = next(r for r in csv.DictReader(io.StringIO(text)) if r["Student ID"] == str(STUDENT))
    assert "practice quiz (Max 10.0, practice)" in row
    assert float(row["Overall Percentage"]) == mine["total_score"]


async def test_only_teachers_create_assessments(call):
    assert (await call(ADMIN, "POST", URL, json=_body("X", counting="practice"))).status_code == 403
    assert (await call(ADMIN, "GET", URL)).status_code == 200  # an admin can still look
    assert (await call(PROF, "POST", URL, json=_body("X", counting="practice"))).status_code == 201
