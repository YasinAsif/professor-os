"""Marks, rubrics, CLO links, rosters and sections stay consistent once students are involved."""

import csv
import io
import json

import pytest

from app.models.assignment import assignment_clo_table
from app.models.course import CLO, Course, normalize_semester
from app.models.submission import Submission
from app.services.analytics_service import compute_student_grade
from test_course_roles_and_records import OTHER, PROF, STUDENT, call, factory  # noqa: F401

LEVELS = ("excellent", "satisfactory", "developing", "insufficient")
RUBRIC = {
    "criteria": [
        {"name": n, "weight": w, "levels": [{"level": lv, "description": lv} for lv in LEVELS]}
        for n, w in (("Method", 50), ("Results", 30), ("Clarity", 20))
    ]
}


def _quiz(answer):
    return json.dumps({"instructions": "Read well", "questions": [
        {"question": "Unit?", "marks": 100, "reference_answer": answer}
    ]})


async def _csv(call, content):
    return await call(PROF, "POST", "/courses/1/enroll/csv", files={"file": ("roster.csv", content, "text/csv")})


# ── Rules freeze once students start ─────────────────

async def test_rubric_is_frozen_after_a_submission_but_free_before(call):
    assert (await call(PROF, "POST", "/assignments/2/rubric", json=RUBRIC)).status_code == 201
    assert (await call(PROF, "POST", "/assignments/2/rubric", json=RUBRIC)).status_code == 201

    # Assignment 1 has a submission: a first rubric may still be added, then it is fixed.
    assert (await call(PROF, "POST", "/assignments/1/rubric", json=RUBRIC)).status_code == 201
    assert (await call(PROF, "POST", "/assignments/1/rubric", json=RUBRIC)).status_code == 409
    assert (await call(PROF, "PUT", "/courses/1/assignments/1/rubric", json=RUBRIC)).status_code == 409
    assert (await call(PROF, "DELETE", "/assignments/1/rubric")).status_code == 409
    assert (await call(PROF, "DELETE", "/courses/1/assignments/1/rubric")).status_code == 409
    assert (await call(PROF, "DELETE", "/assignments/2/rubric")).status_code == 200


async def test_answer_key_is_frozen_after_a_submission_but_instructions_are_not(call, factory):
    url = "/courses/1/assignments/2"
    assert (await call(PROF, "PUT", url, json={"description": _quiz("Volt")})).status_code == 200
    assert (await call(PROF, "PUT", url, json={"description": _quiz("Ohm")})).status_code == 200
    async with factory() as s:
        s.add(Submission(id=9, assignment_id=2, student_id=STUDENT, content="x", status="pending"))
        await s.commit()
    assert (await call(PROF, "PUT", url, json={"description": _quiz("Volt")})).status_code == 409
    reworded = _quiz("Ohm").replace("Read well", "Read carefully")
    assert (await call(PROF, "PUT", url, json={"description": reworded, "title": "New"})).status_code == 200


async def test_weight_and_category_are_frozen_after_grading(call):
    url = "/courses/1/assignments/1"  # graded
    for change in ({"weightage": 3}, {"category": "project"}, {"max_marks": 50}):
        assert (await call(PROF, "PUT", url, json=change)).status_code == 409, change
    assert (await call(PROF, "PUT", url, json={"weightage": 5, "title": "Same weight"})).status_code == 200
    assert (await call(PROF, "PUT", "/courses/1/assignments/4", json={"weightage": 3})).status_code == 200


async def test_rule_violation_on_update_is_a_bad_request(call):
    bad = await call(PROF, "PUT", "/courses/1/assignments/2", json={"category": "midterm"})
    assert bad.status_code == 400
    assert (await call(PROF, "PUT", "/courses/1/assignments/999", json={"title": "x"})).status_code == 404


# ── Rubric choices are kept ──────────────────────────

async def _grade(call, sid=2, **body):
    current = (await call(PROF, "GET", "/courses/1/assignments/4/submissions")).json()["submissions"][0]
    return await call(PROF, "PUT", f"/submissions/{sid}/grade",
                      json={"expected_graded_at": current["graded_at"], **body})


async def test_rubric_levels_are_saved_with_the_grade(call):
    await call(PROF, "POST", "/assignments/4/rubric", json=RUBRIC)
    levels = {"Method": "excellent", "Results": "developing"}
    graded = await _grade(call, score=65, rubric_levels=levels)
    assert graded.status_code == 200
    meta = json.loads(graded.json()["evaluation_metadata"])
    assert meta["rubric_levels"] == levels
    assert [(c["criterion_name"], c["score_awarded"], c["max_score"]) for c in meta["criteria_evaluations"]] == [
        ("Method", 50, 50), ("Results", 15, 30)
    ]
    assert (await call(PROF, "GET", "/courses/1/analytics")).json()["criterion_scores"] == {
        "Method": 100.0, "Results": 50.0
    }

    # A regrade that says nothing about the rubric keeps it; an empty choice clears it.
    kept = json.loads((await _grade(call, score=60)).json()["evaluation_metadata"])
    assert kept["rubric_levels"] == levels
    cleared = json.loads((await _grade(call, score=60, rubric_levels={})).json()["evaluation_metadata"])
    assert "rubric_levels" not in cleared and "criteria_evaluations" not in cleared


async def test_unknown_rubric_choice_is_refused(call):
    await call(PROF, "POST", "/assignments/4/rubric", json=RUBRIC)
    assert (await _grade(call, score=5, rubric_levels={"Nope": "excellent"})).status_code == 422
    assert (await _grade(call, score=5, rubric_levels={"Method": "perfect"})).status_code == 422


# ── University grading key ───────────────────────────

@pytest.mark.parametrize("percentage, letter, point", [
    (100, "A", 4.00), (85, "A", 4.00), (84.5, "A", 4.00), (84.4, "A-", 3.66), (80, "A-", 3.66), (79, "B+", 3.33), (75, "B+", 3.33),
    (74, "B", 3.00), (70, "B", 3.00), (69, "B-", 2.66), (67, "B-", 2.66), (66, "C+", 2.33), (64, "C+", 2.33),
    (63, "C", 2.00), (60, "C", 2.00), (59, "C-", 1.66), (57, "C-", 1.66), (56, "D+", 1.33), (54, "D+", 1.33),
    (53, "D", 1.00), (50, "D", 1.00), (49.5, "D", 1.00), (49.4, "F", 0.00), (0, "F", 0.00),
])
def test_student_grade_follows_the_university_key(percentage, letter, point):
    assert compute_student_grade(percentage) == (letter, point)


@pytest.mark.parametrize("score, letter, passing", [(49.5, "D", True), (49.4, "F", False)])
async def test_pass_status_follows_the_rounded_letter(call, factory, score, letter, passing):
    async with factory() as s:
        (await s.get(Submission, 1)).score = score
        await s.commit()
    grades = (await call(STUDENT, "GET", "/courses/1/grades/me")).json()
    assert (grades["current_percentage"], grades["letter_grade"], grades["is_passing"]) == (score, letter, passing)


async def test_letter_and_grade_point_reach_the_student_and_the_gradebook(call):
    grades = (await call(STUDENT, "GET", "/courses/1/grades/me")).json()
    assert (grades["letter_grade"], grades["grade_point"]) == ("A", 4.0)
    header, *rows = csv.reader(io.StringIO((await call(PROF, "GET", "/courses/1/gradebook/csv")).text))
    row = next(r for r in rows if r[0] == str(STUDENT))
    assert header[-2:] == ["Letter Grade", "Grade Point"] and row[-2:] == ["A", "4.00"]


# ── Analytics count students ─────────────────────────

async def test_analytics_count_students_not_papers(call, factory):
    async with factory() as s:  # STUDENT already has 90 on assignment 1
        s.add(Submission(id=9, assignment_id=2, student_id=STUDENT, content="x", status="graded", score=70))
        s.add(Submission(id=10, assignment_id=2, student_id=OTHER, content="x", status="graded", score=30))
        await s.commit()
    data = (await call(PROF, "GET", "/courses/1/analytics")).json()
    assert data["enrolled_students"] == 2 and data["total_students"] == 2
    assert {b["label"]: b["count"] for b in data["distribution"]} == {
        "0-20": 0, "21-40": 1, "41-60": 0, "61-80": 1, "81-100": 0
    }
    assert data["mean"] == 55  # (80 + 30) / 2


async def test_midterm_average_ignores_unmarked_students(call, factory):
    created = await call(PROF, "POST", "/courses/1/assignments", json={
        "title": "Mid", "type": "text", "category": "midterm", "weightage": 20, "max_marks": 20,
    })
    assert created.status_code == 201, created.text
    async with factory() as s:
        from app.models.assignment import Assignment
        (await s.get(Assignment, created.json()["id"])).status = "published"
        s.add(Submission(id=9, assignment_id=created.json()["id"], student_id=OTHER, content="x",
                         status="graded", score=16))
        await s.commit()
    assert (await call(PROF, "GET", "/courses/1/analytics")).json()["midterm_score"] == 16


# ── CLOs ─────────────────────────────────────────────

async def test_linked_clo_cannot_be_deleted(call, factory):
    async with factory() as s:
        s.add_all([CLO(id=1, course_id=1, code="CLO-1", description="a"),
                   CLO(id=2, course_id=1, code="CLO-2", description="b")])
        await s.flush()
        await s.execute(assignment_clo_table.insert().values(assignment_id=1, clo_id=1))
        await s.commit()
    refused = await call(PROF, "DELETE", "/courses/1/clos/1")
    assert refused.status_code == 409 and "1 assessment." in refused.json()["detail"]
    assert (await call(PROF, "DELETE", "/courses/1/clos/2")).status_code == 200


async def test_blank_text_is_refused(call):
    for body in ({"code": "  ", "description": "x"}, {"code": "CLO-9", "description": "  "}):
        assert (await call(PROF, "POST", "/courses/1/clos", json=body)).status_code == 422
    assert (await call(PROF, "PUT", "/users/me", json={"full_name": "   "})).status_code == 422


# ── Sections and semesters ───────────────────────────

def test_whole_number_semester_has_one_spelling():
    assert normalize_semester("Semester 4.0") == normalize_semester("Semester-4") == "Semester 4"
    assert normalize_semester("Semester 10.0") == "Semester 10"


@pytest.mark.parametrize("stored, sent", [("Semester 4.0", "Semester 4"), ("Semester 4", "Semester 4.0")])
async def test_section_is_not_offered_twice_under_two_spellings(call, factory, stored, sent):
    async with factory() as s:
        s.add(Course(id=5, title="Circuits", code="EE210", section="Section A", semester=stored, professor_id=PROF))
        await s.commit()
    body = {"title": "Circuits", "code": "EE210", "section": "Section A", "professor_id": PROF}
    assert (await call(1, "POST", "/courses", json={**body, "semester": sent})).status_code == 400
    assert (await call(1, "POST", "/courses", json={**body, "semester": "Semester 5"})).status_code == 201
    assert (await call(1, "POST", "/courses", json={**body, "semester": "Spring 1900"})).status_code == 422


# ── Limits, archive, roster ──────────────────────────

@pytest.mark.parametrize("bad", [
    {"title": "   "}, {"late_penalty_per_day": 500}, {"max_marks": 1e9}, {"max_attempts": 9999},
])
async def test_assignment_limits(call, bad):
    body = {"title": "Task", "type": "text", "max_marks": 10, **bad}
    assert (await call(PROF, "POST", "/courses/1/assignments", json=body)).status_code == 422
    assert (await call(PROF, "PUT", "/courses/1/assignments/2", json=bad)).status_code == 422


async def test_archived_course_takes_no_new_content(call):
    for method, path, body in (
        ("POST", "/courses/2/assignments", {"title": "Task", "type": "text"}),
        ("POST", "/courses/2/assignments/3/publish", None),
        ("POST", "/assignments/3/rubric", RUBRIC),
        ("POST", "/courses/2/clos", {"code": "CLO-1", "description": "x"}),
        ("POST", "/courses/2/enroll", {"user_id": OTHER}),
        ("POST", "/courses/2/ta", {"user_id": OTHER}),
    ):
        assert (await call(PROF, method, path, json=body)).status_code == 409, path
    assert (await call(PROF, "GET", "/courses/2/enrollments")).status_code == 200


async def test_professor_cannot_join_their_own_course_as_ta(call):
    assert (await call(PROF, "POST", "/courses/1/ta", json={"user_id": PROF})).status_code == 400
    rows = (await _csv(call, b"email,role\nu2@uni.edu.pk,ta\n")).json()
    assert rows["created"] == 0 and "teaches" in rows["errors"][0]["reason"]


@pytest.mark.parametrize("content", [
    b"Email,Role\nu7@uni.edu.pk,student\n",
    b"email;role\r\nu7@uni.edu.pk;student\r\n",
    "\ufeffEMAIL\tName\nu7@uni.edu.pk\tZo\u00eb\n".encode("utf-8"),
    "Name,Email\nZo\u00eb,u7@uni.edu.pk\n".encode("cp1252"),
    "Name\tEmail\nZo\u00eb\tu7@uni.edu.pk\n".encode("utf-16"),
])
async def test_roster_formats_excel_saves(call, content):
    result = await _csv(call, content)
    assert result.status_code == 200 and result.json() == {"created": 1, "errors": []}


@pytest.mark.parametrize("content", [b"", b"name\nAli\n", b"email,role\n"])
async def test_unusable_roster_is_an_error_not_a_success(call, content):
    assert (await _csv(call, content)).status_code == 400
