"""MCQs are marked from the professor's correct options the moment they are handed in."""

import json
from datetime import timedelta
from types import SimpleNamespace

import pytest

from app.api.v1.exams import auto_close_attempt
from app.models.assignment import Assignment
from app.models.exam_attempt import ExamAttempt
from app.models.submission import Submission
from app.services.grading_pipeline import grade_mcq_submission, mcq_answer_key
from tests.test_course_roles_and_records import (  # noqa: F401
    NOW, OTHER, PROF, STUDENT, _assignment, call, factory,
)

QUESTIONS = [
    {"question": "2+2?", "options": ["3", "4", "5"], "correct": 1},
    {"question": "Python is a", "options": ["Language", "Animal"], "correct": 0},
]


def _paper(questions=QUESTIONS):
    return json.dumps({"type": "mcq", "questions": questions})


async def _add(factory, aid, **overrides):
    data = dict(type="mcq", description=_paper(), max_marks=10)
    data.update(overrides)
    async with factory() as s:
        s.add(_assignment(aid, 1, **data))
        await s.commit()


async def _submit(call, aid, content, user=STUDENT, kind="mcq"):
    res = await call(user, "POST", f"/courses/1/assignments/{aid}/submissions",
                     json={"submission_type": kind, "content": content})
    assert res.status_code == 201, res.text
    return res.json()


@pytest.mark.asyncio
async def test_submitting_marks_at_once_and_keeps_the_key_from_classmates(call, factory):
    await _add(factory, 10, fullscreen_required=False)
    sub = await _submit(call, 10, "Question 1: Option B\nQuestion 2: Option B")
    assert (sub["status"], sub["score"], sub["graded_by_id"]) == ("graded", 5.0, None)

    detail = "/courses/1/assignments/10"
    assert '"correct"' not in (await call(STUDENT, "GET", detail)).json()["description"]
    async with factory() as s:
        (await s.get(Assignment, 10)).deadline = NOW - timedelta(minutes=1)
        await s.commit()
    assert '"correct"' in (await call(STUDENT, "GET", detail)).json()["description"]


@pytest.mark.asyncio
async def test_held_results_stay_hidden_and_late_work_is_reduced(call, factory):
    await _add(factory, 11, show_results_after=False)
    sub = await _submit(call, 11, '{"0": 1, "1": 0}')
    assert sub["status"] == "graded" and sub["score"] is None
    assert "correct" not in sub["feedback"] and sub["evaluation_metadata"] is None

    await _add(factory, 12, deadline=NOW - timedelta(hours=1), allow_late=True, late_penalty_per_day=10)
    assert (await _submit(call, 12, '{"0": 1, "1": 0}'))["score"] == 9.0


@pytest.mark.asyncio
@pytest.mark.parametrize("questions", [
    [{"question": "2+2?", "options": ["3", "4"]}],
    [*QUESTIONS, {"question": "Explain.", "type": "text", "reference_answer": "x"}],
])
async def test_paper_without_a_full_key_waits_for_the_professor(call, factory, questions):
    await _add(factory, 13, description=_paper(questions))
    sub = await _submit(call, 13, '{"0": 1}')
    assert (sub["status"], sub["score"]) == ("pending", None)


@pytest.mark.asyncio
async def test_exam_submit_and_time_out_are_marked(call, factory):
    await _add(factory, 14)
    for user, answers in ((STUDENT, {"0": 1, "1": 0}), (OTHER, {})):
        assert (await call(user, "POST", "/courses/1/assignments/14/exam/start")).status_code == 200
        res = await call(user, "POST", "/courses/1/assignments/14/exam/submit", json={
            "submission_type": "mcq", "answers": json.dumps({"v": 1, "kind": "mcq", "data": answers})})
        assert res.status_code == 200, res.text
        async with factory() as s:
            sub = await s.get(Submission, res.json()["submission_id"])
            assert (sub.status, sub.score) == ("graded", 10.0 if answers else 0.0)

    await _add(factory, 15)
    async with factory() as s:
        for i, (user, draft) in enumerate(((STUDENT, '{"v": 1, "kind": "mcq", "data": {"0": 1}}'), (OTHER, None))):
            attempt = ExamAttempt(id=50 + i, assignment_id=15, student_id=user, started_at=NOW,
                                  current_answers=draft, attempt_number=1)
            s.add(attempt)
            await s.flush()
            assert await auto_close_attempt(attempt, await s.get(Assignment, 15), s)
        await s.commit()
        subs = [(x["status"], x["score"], x["student_id"]) for x in
                (await call(PROF, "GET", "/courses/1/assignments/15/submissions")).json()["submissions"]]
    assert sorted(subs, key=lambda x: x[2]) == [("graded", 5.0, STUDENT), ("graded", 0.0, OTHER)]


@pytest.mark.asyncio
async def test_preview_does_not_save(call, factory):
    await _add(factory, 16)
    async with factory() as s:
        s.add(Submission(id=90, assignment_id=16, student_id=STUDENT, submission_type="mcq",
                         content='{"0": 1}', status="pending"))
        await s.commit()
    assert (await call(PROF, "POST", "/submissions/90/ai-grade?preview_only=true")).json()["score"] == 5.0
    async with factory() as s:
        assert (await s.get(Submission, 90)).status == "pending"
    await call(PROF, "POST", "/submissions/90/ai-grade")
    async with factory() as s:
        assert (await s.get(Submission, 90)).score == 5.0


@pytest.mark.parametrize("content,score", [
    ('{"answers": {"0": 1, "1": 0}}', 10.0),
    ('{"0": "B", "1": "Language"}', 10.0),
    ("Question 1: Option B\nQuestion 2: Option None", 5.0),
    ("[No answers selected]", 0.0),
    ("{}", 0.0),
])
def test_answer_shapes(content, score):
    assignment = SimpleNamespace(description=_paper(), max_marks=10)
    sub = SimpleNamespace(id=1, content=content)
    assert grade_mcq_submission(assignment, sub)["score"] == score


def test_plain_text_quiz_without_a_key_never_assumes_option_a():
    text = "1. Pick one\nA) x\nB) y"
    assert mcq_answer_key(SimpleNamespace(description=text)) == []
    assert mcq_answer_key(SimpleNamespace(description=text + "\nAnswer: B")) == [(["x", "y"], 1)]
