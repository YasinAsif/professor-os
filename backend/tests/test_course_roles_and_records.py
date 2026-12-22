"""Per-course TA role, grade so far, weight split, and protection of academic records."""

from datetime import datetime, timedelta, timezone
from types import SimpleNamespace

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import event, func, select
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.core.dependencies import get_current_user
from app.db.base import Base, get_db
from app.main import app
from app.models.assignment import Assignment, assignment_ta_table
from app.models.course import Course, Enrollment
from app.models.submission import Submission
from app.models.user import User
from app.services.analytics_service import compute_student_course_grade
from app.services.grading_pipeline import late_penalty_for

ADMIN, PROF, STUDENT, STUDENT_TA, TA_ACCOUNT, OTHER, NEWCOMER = 1, 2, 3, 4, 5, 6, 7
NOW = datetime.now(timezone.utc)


def _assignment(aid, course_id, **overrides):
    data = dict(
        id=aid, course_id=course_id, title=f"Task {aid}", type="text", status="published",
        category="assignment", weightage=5, max_marks=100, deadline=NOW + timedelta(days=3),
    )
    data.update(overrides)
    return Assignment(**data)


@pytest.fixture
async def factory():
    engine = create_async_engine("sqlite+aiosqlite:///:memory:")

    @event.listens_for(engine.sync_engine, "connect")
    def _enforce_foreign_keys(connection, _record):
        connection.execute("PRAGMA foreign_keys=ON")

    tables = [
        t for t in Base.metadata.sorted_tables if not any(isinstance(c.type, JSONB) for c in t.columns)
    ]
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all, tables=tables)
    make = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)
    roles = {
        ADMIN: "admin", PROF: "professor", STUDENT: "student", STUDENT_TA: "student",
        TA_ACCOUNT: "ta", OTHER: "student", NEWCOMER: "student",
    }
    async with make() as s:
        s.add_all([
            User(id=i, email=f"u{i}@uni.edu.pk", full_name=f"User {i}", hashed_password="x", role=r,
                 is_active=True, is_verified=True, is_approved=True)
            for i, r in roles.items()
        ])
        s.add_all([
            Course(id=1, title="DS", code="CS201", section="A", semester="Fall 2026", professor_id=PROF),
            Course(id=2, title="Old", code="CS101", section="A", semester="Spring 2026", professor_id=PROF,
                   is_archived=True),
        ])
        await s.flush()
        s.add_all([
            Enrollment(course_id=1, user_id=STUDENT), Enrollment(course_id=2, user_id=STUDENT),
            Enrollment(course_id=1, user_id=OTHER),
            Enrollment(course_id=1, user_id=STUDENT_TA, role="ta"),
            _assignment(1, 1), _assignment(2, 1), _assignment(3, 2),
            _assignment(4, 1, deadline=NOW - timedelta(days=1, hours=1), allow_late=True, late_penalty_per_day=10),
        ])
        await s.flush()
        s.add_all([
            Submission(id=1, assignment_id=1, student_id=STUDENT, content="x", status="graded", score=90),
            Submission(id=2, assignment_id=4, student_id=OTHER, content="x", status="pending"),
        ])
        await s.execute(assignment_ta_table.insert().values(assignment_id=1, user_id=STUDENT_TA))
        await s.commit()
    yield make
    await engine.dispose()


@pytest.fixture
async def call(factory):
    """call(user_id, method, path, **kwargs) -> response"""
    who = {}

    async def _db():
        async with factory() as s:
            try:
                yield s
                await s.commit()
            except Exception:
                await s.rollback()
                raise

    async def _user():
        async with factory() as s:
            return await s.get(User, who["id"])

    app.dependency_overrides[get_db] = _db
    app.dependency_overrides[get_current_user] = _user
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://t/api/v1") as client:
        async def _call(user_id, method, path, **kwargs):
            who["id"] = user_id
            return await client.request(method, path, **kwargs)
        yield _call
    app.dependency_overrides.pop(get_db, None)
    app.dependency_overrides.pop(get_current_user, None)


ANSWER = {"submission_type": "text", "content": "answer"}


# ── TA is a role within one course ───────────────────

@pytest.mark.asyncio
async def test_student_made_ta_can_grade_the_delegated_assignment_only(call):
    assert (await call(STUDENT_TA, "GET", "/courses/1/assignments/1/submissions")).status_code == 200
    assert (await call(STUDENT_TA, "GET", "/courses/1/assignments/2/submissions")).status_code == 403
    graded = await call(STUDENT_TA, "PUT", "/submissions/1/grade", json={"score": 80})
    assert graded.status_code == 200 and graded.json()["score"] == 80
    dashboard = await call(STUDENT_TA, "GET", "/users/me/ta-dashboard")
    assert [c["id"] for c in dashboard.json()["courses"]] == [1]
    assert (await call(STUDENT_TA, "GET", "/courses/1")).json()["my_role"] == "ta"
    assert (await call(STUDENT_TA, "GET", "/courses/1/assignments/1")).json()["my_role"] == "ta"


@pytest.mark.asyncio
async def test_ta_cannot_submit_work_in_their_own_course(call):
    assert (await call(STUDENT_TA, "POST", "/courses/1/assignments/1/submissions", json=ANSWER)).status_code == 403
    assert (await call(STUDENT_TA, "POST", "/courses/1/assignments/1/exam/start")).status_code == 403


@pytest.mark.asyncio
@pytest.mark.parametrize("method,path,body", [
    ("GET", "/courses/1/assignments/1/submissions", None),
    ("GET", "/courses/1/assignments/1/export-csv", None),
    ("GET", "/submissions/assignments/1/appeals", None),
    ("GET", "/submissions/1/appeal", None),
    ("GET", "/courses/1/assignments/1/exam/attempts", None),
    ("GET", "/courses/1/assignments/1/exam/export-csv", None),
    ("GET", "/courses/1/question-bank", None),
    ("DELETE", "/courses/1/materials/x", None),
    ("PUT", "/submissions/1/grade", {"score": 100}),
    ("POST", "/submissions/1/ai-grade", None),
    ("POST", "/courses/1/assignments/1/ai-grade-all", None),
])
async def test_ordinary_students_are_still_kept_out_of_staff_routes(call, method, path, body):
    assert (await call(OTHER, method, path, json=body)).status_code == 403


@pytest.mark.asyncio
async def test_ta_account_can_study_in_a_course_without_staff_access(call, factory):
    enrolled = await call(PROF, "POST", "/courses/1/enroll", json={"user_id": TA_ACCOUNT, "role": "student"})
    assert enrolled.status_code == 201
    assert (await call(TA_ACCOUNT, "POST", "/courses/1/assignments/2/submissions", json=ANSWER)).status_code == 201
    assert (await call(TA_ACCOUNT, "GET", "/courses/1/assignments/1/submissions")).status_code == 403


@pytest.mark.asyncio
async def test_ta_account_studying_does_not_see_unreleased_marks(call, factory):
    async with factory() as s:
        s.add_all([
            Enrollment(course_id=1, user_id=TA_ACCOUNT),
            _assignment(9, 1, show_results_after=False),
        ])
        await s.flush()
        s.add(Submission(assignment_id=9, student_id=TA_ACCOUNT, content="x", status="graded", score=40))
        await s.commit()
    mine = await call(TA_ACCOUNT, "GET", "/courses/1/assignments/9/submissions/me")
    assert mine.status_code == 200 and mine.json()["score"] is None


# ── Archived courses ─────────────────────────────────

@pytest.mark.asyncio
async def test_archived_course_is_readable_but_closed(call):
    listed = {c["id"]: c["is_archived"] for c in (await call(STUDENT, "GET", "/courses")).json()["courses"]}
    assert listed == {1: False, 2: True}
    assert (await call(STUDENT, "GET", "/courses/2/grades/me")).status_code == 200
    assert (await call(STUDENT, "POST", "/courses/2/assignments/3/submissions", json=ANSWER)).status_code == 409
    assert (await call(STUDENT, "POST", "/courses/2/assignments/3/exam/start")).status_code == 409
    assert (await call(STUDENT, "DELETE", f"/courses/2/enroll/{STUDENT}")).status_code == 409


# ── Deleting accounts ────────────────────────────────

@pytest.mark.asyncio
async def test_student_with_work_cannot_be_deleted_or_rejected(call, factory):
    for path, method in ((f"/admin/users/{STUDENT}", "DELETE"), (f"/admin/users/{STUDENT}/reject", "PATCH")):
        assert (await call(ADMIN, method, path)).status_code == 409
    async with factory() as s:
        assert (await s.execute(select(func.count(Submission.id)))).scalar() == 2


@pytest.mark.asyncio
async def test_enrolled_student_without_work_can_be_deleted(call, factory):
    async with factory() as s:
        s.add(Enrollment(course_id=1, user_id=NEWCOMER))
        await s.commit()
    assert (await call(ADMIN, "DELETE", f"/admin/users/{NEWCOMER}")).status_code == 200
    async with factory() as s:
        left = await s.execute(select(Enrollment.id).where(Enrollment.user_id == NEWCOMER))
        assert left.first() is None


# ── Marks and weights ────────────────────────────────

@pytest.mark.asyncio
async def test_total_marks_lock_after_grading(call):
    assert (await call(PROF, "PUT", "/courses/1/assignments/1", json={"max_marks": 50})).status_code == 409
    assert (await call(PROF, "PUT", "/courses/1/assignments/1", json={"max_marks": 100})).status_code == 200
    assert (await call(PROF, "PUT", "/courses/1/assignments/2", json={"max_marks": 50})).status_code == 200


@pytest.mark.asyncio
async def test_quiz_and_assignment_split_is_enforced(call):
    # Course split is 15/15 and three assignments already use all 15.
    body = {"title": "Extra", "type": "text", "category": "assignment", "weightage": 1, "max_marks": 10}
    refused = await call(PROF, "POST", "/courses/1/assignments", json=body)
    assert refused.status_code == 400 and "0 are left" in refused.json()["detail"]
    quiz = await call(PROF, "POST", "/courses/1/assignments", json={**body, "category": "quiz", "weightage": 5})
    assert quiz.status_code == 201
    raised = await call(PROF, "PUT", "/courses/1/assignments/2", json={"weightage": 6})
    assert "0 are left" not in raised.json()["detail"] and "5 are left" in raised.json()["detail"]
    dropped = await call(PROF, "PUT", "/courses/1", json={"quiz_weight": 20, "assignment_weight": 10})
    assert dropped.status_code == 400 and "already use 15" in dropped.json()["detail"]


# ── Late work ────────────────────────────────────────

@pytest.mark.asyncio
async def test_grader_is_told_about_the_late_penalty_and_keeps_the_final_say(call):
    row = (await call(PROF, "GET", "/courses/1/assignments/4/submissions")).json()["submissions"][0]
    assert (row["days_late"], row["late_penalty_pct"]) == (2, 20.0)
    saved = await call(PROF, "PUT", "/submissions/2/grade", json={"score": 80})
    assert saved.json()["score"] == 80


def test_late_penalty_respects_deadline_and_cap():
    task = SimpleNamespace(deadline=NOW, late_penalty_per_day=30, max_penalty_cap=50)
    assert late_penalty_for(task, NOW) == (0, 0.0)
    assert late_penalty_for(task, NOW + timedelta(hours=1)) == (1, 30.0)
    assert late_penalty_for(task, NOW + timedelta(days=5)) == (5, 50.0)


# ── Grade so far ─────────────────────────────────────

def _task(aid, category="assignment", weightage=5, deadline=None, **extra):
    return SimpleNamespace(id=aid, category=category, weightage=weightage, max_marks=100, deadline=deadline,
                           allow_late=False, status="published", **extra)


def _graded(aid, score):
    return SimpleNamespace(id=aid, assignment_id=aid, status="graded", score=score, submitted_at=NOW)


def test_ungraded_work_is_not_a_zero():
    grade = compute_student_course_grade(
        [_task(1), _task(2, "midterm", 20), _task(3, "final", 50)], [_graded(1, 90)], submitted_ids={1, 2}
    )
    assert grade["total_score"] == 4.5 and grade["graded_weight"] == 5
    assert grade["current_percentage"] == 90 and grade["is_passing"] is True
    assert grade["midterm_graded"] is False and grade["final_graded"] is False


def test_missed_deadline_is_a_zero_but_awaiting_marks_is_not():
    past = NOW - timedelta(days=1)
    tasks = [_task(1), _task(2, deadline=past), _task(3, deadline=past)]
    grade = compute_student_course_grade(tasks, [_graded(1, 90)], submitted_ids={1, 3}, now=NOW)
    assert grade["graded_weight"] == 10 and grade["current_percentage"] == 45


def test_grade_so_far_is_not_skewed_by_rounded_components():
    grade = compute_student_course_grade([_task(1), _task(2, "quiz")], [_graded(1, 85), _graded(2, 100)])
    assert grade["current_percentage"] == 92.5


def test_no_grade_before_anything_is_graded():
    grade = compute_student_course_grade([_task(1)], [], submitted_ids=set())
    assert grade["current_percentage"] is None
    assert grade["letter_grade"] == "N/A" and grade["is_passing"] is False


def test_complete_course_percentage_equals_total():
    tasks = [_task(1, weightage=30), _task(2, "midterm", 20), _task(3, "final", 50)]
    grade = compute_student_course_grade(tasks, [_graded(1, 50), _graded(2, 80), _graded(3, 60)])
    assert grade["graded_weight"] == 100
    assert grade["current_percentage"] == grade["total_score"] == 61


# ── Defects found in system testing ──────────────────

@pytest.mark.asyncio
async def test_account_locks_after_five_wrong_passwords(call, factory, monkeypatch):
    """Each failure ends in an error reply, which must not undo the failure count."""
    from app.core.security import hash_password
    from app.services import cache_service

    async def _allow(*args, **kwargs):
        return True

    monkeypatch.setattr(cache_service, "allow_login_attempt", _allow)
    async with factory() as s:
        (await s.get(User, NEWCOMER)).hashed_password = hash_password("Right-pass-1")
        await s.commit()
    login = {"email": f"u{NEWCOMER}@example.com", "password": "Wrong-pass-1"}
    async with factory() as s:
        (await s.get(User, NEWCOMER)).email = login["email"]
        await s.commit()
    replies = [await call(NEWCOMER, "POST", "/auth/login", json=login) for _ in range(5)]
    assert "3 attempt(s)" in replies[1].json()["detail"] and "locked" in replies[4].json()["detail"]
    async with factory() as s:
        assert (await s.get(User, NEWCOMER)).locked_until is not None


@pytest.mark.asyncio
async def test_work_waiting_to_be_marked_is_not_low_participation(factory):
    from app.services.analytics_service import AnalyticsService

    async with factory() as s:
        (await s.get(Assignment, 1)).deadline = NOW - timedelta(days=1)
        s.add(Enrollment(course_id=1, user_id=NEWCOMER))
        await s.commit()
        svc = AnalyticsService(s)
        await svc.compute_analytics_from_db(1)
        flagged = {r.student_id for r in await svc.get_at_risk_students(1)}
    assert NEWCOMER in flagged  # handed in nothing
    assert OTHER not in flagged  # submitted, not marked yet


def test_report_is_a_pdf_without_weasyprint(monkeypatch):
    import sys

    from app.api.v1.analytics import _render_report_pdf

    monkeypatch.setitem(sys.modules, "weasyprint", None)
    pdf = _render_report_pdf("<h1>Cohort report</h1><table><tr><td>Sara</td></tr></table>")
    import fitz

    text = "".join(page.get_text() for page in fitz.open(stream=pdf, filetype="pdf"))
    assert pdf.startswith(b"%PDF") and "Cohort report" in text and "Sara" in text
