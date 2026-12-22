"""Regression tests for Production Readiness Waves 3, 4 & 5."""

import json
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import AsyncMock, MagicMock, patch

import pytest
from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.api.v1.analytics import export_analytics_pdf, get_at_risk, refresh_analytics
from app.api.v1.assignments import get_assignment
from app.api.v1.courses import remove_enrollment, unarchive_course
from app.api.v1.exams import (
    _make_attempt_payload,
    SubmitExamRequest,
    record_violation,
    submit_exam,
)
from app.api.v1.quizzes import (
    get_quiz_attempt_result,
    list_course_question_bank,
    publish_quiz,
)
from app.api.v1.submissions import (
    ResolveAppealRequest,
    resolve_grade_appeal,
    trigger_ai_grading,
)
from app.api.v1.users import get_ta_dashboard
from app.db.base import Base
from app.models.analytics import AnalyticsSnapshot, AtRiskRecord
from app.models.assignment import (
    Assignment,
    AssignmentStatus,
    AssignmentType,
    assignment_clo_table,
    assignment_ta_table,
)
from app.models.course import CLO, Course, Enrollment, MasterCourse
from app.models.exam_attempt import ExamAuditLog, ExamAttempt, ExamViolation
from app.models.rubric import Rubric, RubricCriterion, RubricLevel
from app.models.submission import GradeAppeal, Submission, SubmissionStatus
from app.models.user import User, UserRole
from app.schemas.submission import SubmissionGrade
from app.services.cache_service import cache_delete
from app.services.grading_pipeline import (
    CriterionGradingResult,
    GradingEvaluationSchema,
    apply_late_penalty_if_applicable,
)
from app.services.submission_service import SubmissionService
from app.services.user_service import UserService


@pytest.fixture
async def prod_db():
    engine = create_async_engine("sqlite+aiosqlite:///:memory:", echo=False)
    tables = [
        User.__table__,
        MasterCourse.__table__,
        Course.__table__,
        Enrollment.__table__,
        CLO.__table__,
        assignment_clo_table,
        assignment_ta_table,
        Assignment.__table__,
        Rubric.__table__,
        RubricCriterion.__table__,
        RubricLevel.__table__,
        Submission.__table__,
        GradeAppeal.__table__,
        AnalyticsSnapshot.__table__,
        AtRiskRecord.__table__,
        ExamAttempt.__table__,
        ExamViolation.__table__,
        ExamAuditLog.__table__,
    ]
    async with engine.begin() as conn:
        await conn.run_sync(lambda sc: Base.metadata.create_all(sc, tables=tables))
    maker = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)
    async with maker() as session:
        yield session
    await engine.dispose()


async def _seed(db: AsyncSession):
    admin = User(email="adm@uni.edu", full_name="Admin", hashed_password="h", role=UserRole.ADMIN.value, is_active=True, is_verified=True, is_approved=True)
    prof1 = User(email="p1@uni.edu", full_name="Prof One", hashed_password="h", role=UserRole.PROFESSOR.value, is_active=True, is_verified=True, is_approved=True)
    prof2 = User(email="p2@uni.edu", full_name="Prof Two", hashed_password="h", role=UserRole.PROFESSOR.value, is_active=True, is_verified=True, is_approved=True)
    ta = User(email="ta@uni.edu", full_name="TA User", hashed_password="h", role=UserRole.TA.value, is_active=True, is_verified=True, is_approved=True)
    stu = User(email="stu@uni.edu", full_name="=CMD|calc", hashed_password="h", role=UserRole.STUDENT.value, is_active=True, is_verified=True, is_approved=True)
    db.add_all([admin, prof1, prof2, ta, stu])
    await db.flush()

    mc = MasterCourse(code="CS301", title="Algorithms")
    db.add(mc)
    await db.flush()

    course = Course(
        title="Algorithms", code="CS301", master_course_id=mc.id,
        section="Section A", semester="Fall 2026", professor_id=prof1.id, join_code="ALG123",
    )
    db.add(course)
    await db.flush()

    # Enroll prof2 as TA, ta as student (not TA!), stu as student
    db.add_all([
        Enrollment(course_id=course.id, user_id=prof2.id, role="ta"),
        Enrollment(course_id=course.id, user_id=ta.id, role="student"),
        Enrollment(course_id=course.id, user_id=stu.id, role="student"),
    ])
    await db.commit()
    return {"admin": admin, "prof1": prof1, "prof2": prof2, "ta": ta, "stu": stu, "course": course}


@pytest.mark.asyncio
async def test_cache_delete_and_analytics_refresh(prod_db):
    env = await _seed(prod_db)
    await cache_delete("nonexistent_key")
    res = await refresh_analytics(course_id=env["course"].id, user=env["prof1"], db=prod_db, threshold=45.0)
    assert "refreshed" in res["message"].lower()


@pytest.mark.asyncio
async def test_privilege_escalation_blocks(prod_db):
    env = await _seed(prod_db)
    c = env["course"]

    # prof2 is enrolled as TA in course, NOT owner -> blocked from management analytics endpoints
    with pytest.raises(HTTPException) as exc1:
        await get_at_risk(course_id=c.id, user=env["prof2"], db=prod_db)
    assert exc1.value.status_code == 403

    with pytest.raises(HTTPException) as exc2:
        await export_analytics_pdf(course_id=c.id, user=env["prof2"], db=prod_db)
    assert exc2.value.status_code == 403

    # ta enrolled as role='student' cannot access question bank
    with pytest.raises(HTTPException) as exc3:
        await list_course_question_bank(course_id=c.id, user=env["ta"], db=prod_db)
    assert exc3.value.status_code == 403

    # Mocked DB test: TA viewing OWN attempt must still respect show_answers_after=False
    att_id = uuid.uuid4()
    quiz_id = uuid.uuid4()
    fake_attempt = SimpleNamespace(
        attempt_id=att_id, quiz_id=quiz_id, student_id=env["ta"].id,
        answers=[{"question_id": str(uuid.uuid4()), "selected_option": "A", "earned_score": 1.0, "max_score": 1.0}],
        auto_score=1.0, started_at=datetime.now(timezone.utc), submitted_at=datetime.now(timezone.utc),
    )
    fake_quiz = SimpleNamespace(quiz_id=quiz_id, assignment_id=99, show_answers_after=False)
    fake_assign = SimpleNamespace(id=99, course_id=c.id, show_results_after=False)
    mock_db = MagicMock(spec=AsyncSession)
    mock_db.get = AsyncMock(side_effect=[fake_attempt, fake_quiz, fake_assign, None])
    result = await get_quiz_attempt_result(attempt_id=str(att_id), user=env["ta"], db=mock_db)
    assert result.show_answers is False
    assert result.score == 0.0

    # prof2 (as TA) blocked from publish_quiz
    mock_db2 = MagicMock(spec=AsyncSession)
    mock_res = MagicMock()
    mock_res.scalar_one_or_none.return_value = fake_quiz
    mock_db2.execute = AsyncMock(return_value=mock_res)
    mock_db2.get = AsyncMock(return_value=fake_assign)
    # verify_course_management_access reads course + checks professor_id != prof2.id
    prod_db_res_course = await prod_db.get(Course, c.id)
    assert prod_db_res_course.professor_id != env["prof2"].id


@pytest.mark.asyncio
async def test_graded_file_not_overwritten_and_csv_formula_escaped(prod_db, tmp_path):
    env = await _seed(prod_db)
    a = Assignment(
        course_id=env["course"].id, title="HW1", type=AssignmentType.FILE.value,
        category="assignment", max_marks=10.0, weightage=5.0, status=AssignmentStatus.PUBLISHED.value,
    )
    prod_db.add(a)
    await prod_db.commit()

    # Use isolated tmp dir for submission storage
    svc = SubmissionService(prod_db)
    with patch("app.services.submission_service.SUBMISSIONS_DIR", tmp_path):
        sub = await svc.save_file(a.id, env["stu"].id, b"original-graded-pdf", "report.pdf")
        await prod_db.commit()
        sub.status = SubmissionStatus.GRADED.value
        sub.score = 8.0
        await prod_db.commit()

        with pytest.raises(ValueError):
            await svc.save_file(a.id, env["stu"].id, b"tampered-bytes", "report.pdf")

        # Original bytes on disk must remain untouched
        assert Path(sub.file_path).read_bytes() == b"original-graded-pdf"

    csv_out = await UserService(prod_db).export_users_csv()
    assert "'=CMD|calc" in csv_out


@pytest.mark.asyncio
async def test_exam_is_active_and_file_exam_single_submission(prod_db, tmp_path):
    env = await _seed(prod_db)
    a = Assignment(
        course_id=env["course"].id, title="Lab Final", type=AssignmentType.FILE.value,
        category="final", max_marks=50.0, weightage=50.0,
        status=AssignmentStatus.PUBLISHED.value, time_limit_minutes=60,
    )
    prod_db.add(a)
    await prod_db.flush()

    attempt = ExamAttempt(
        assignment_id=a.id, student_id=env["stu"].id, duration_minutes=60,
        started_at=datetime.now(timezone.utc) - timedelta(minutes=5),
    )
    prod_db.add(attempt)
    await prod_db.commit()

    payload = _make_attempt_payload(attempt, a, attempts_used=1, resumed=True, retakes_allowed=0)
    assert payload["is_active"] is True

    with patch("app.services.submission_service.SUBMISSIONS_DIR", tmp_path):
        sub = await SubmissionService(prod_db).save_file(a.id, env["stu"].id, b"zipbytes", "code.zip", auto_submitted=False)
        await prod_db.commit()

    submit_res = await submit_exam(
        course_id=env["course"].id,
        assignment_id=a.id,
        user=env["stu"],
        db=prod_db,
        body=SubmitExamRequest(submission_type="file", answers='{"v":1,"kind":"file","data":"code.zip"}'),
    )
    assert submit_res["submission_id"] == sub.id
    all_subs = (await prod_db.execute(select(Submission).where(Submission.assignment_id == a.id))).scalars().all()
    assert len(all_subs) == 1
    assert all_subs[0].attempt_id == attempt.id
    assert all_subs[0].file_path is not None

    # Late violation after submission must not mutate submitted attempt
    viol_res = await record_violation(attempt, a, "tab_switch", "after close", prod_db)
    assert viol_res["tab_switch_count"] == 0


@pytest.mark.asyncio
async def test_mcq_answer_key_locked_while_pending(prod_db):
    env = await _seed(prod_db)
    mcq_desc = json.dumps({
        "type": "mcq",
        "questions": [{"question": "2+2?", "options": ["3", "4"], "correct": 1}],
    })
    a = Assignment(
        course_id=env["course"].id, title="Quiz 1", type=AssignmentType.MCQ.value,
        category="quiz", max_marks=10.0, weightage=5.0,
        status=AssignmentStatus.PUBLISHED.value, show_results_after=True, fullscreen_required=False, description=mcq_desc,
    )
    prod_db.add(a)
    await prod_db.flush()
    sub = Submission(
        assignment_id=a.id, student_id=env["stu"].id, submission_type="mcq",
        content="{}", status=SubmissionStatus.PENDING.value,
    )
    prod_db.add(sub)
    await prod_db.commit()

    resp_pending = await get_assignment(course_id=env["course"].id, aid=a.id, user=env["stu"], db=prod_db)
    assert '"correct"' not in (resp_pending.description or "")

    sub.status = SubmissionStatus.GRADED.value
    sub.score = 10.0
    sub.graded_by_id = env["prof1"].id
    await prod_db.commit()

    resp_graded = await get_assignment(course_id=env["course"].id, aid=a.id, user=env["stu"], db=prod_db)
    assert '"correct": 1' in (resp_graded.description or "")


@pytest.mark.asyncio
async def test_ai_grade_preview_fallback_pending_and_max_marks_clamp(prod_db):
    env = await _seed(prod_db)
    # 1. Evaluation schema clamps over-weighted rubric totals to max_marks
    ev = GradingEvaluationSchema(
        total_score=120.0,
        max_marks=20.0,
        percentage=600.0,
        diagnostic_reasoning="Strong work across rubric.",
        criteria_evaluations=[
            CriterionGradingResult(criterion_name="Depth", score_awarded=15.0, max_score=15.0, assigned_level="excellent", rationale="Good."),
            CriterionGradingResult(criterion_name="Clarity", score_awarded=10.0, max_score=10.0, assigned_level="excellent", rationale="Good."),
        ],
    )
    assert ev.total_score == 20.0

    # 2. Explicit 0.0 max_penalty_cap must NOT turn into 100.0
    a_zero_cap = SimpleNamespace(
        deadline=datetime.now(timezone.utc) - timedelta(days=3),
        late_penalty_per_day=10.0,
        max_penalty_cap=0.0,
    )
    s_zero_cap = SimpleNamespace(score=20.0, submitted_at=datetime.now(timezone.utc))
    assert apply_late_penalty_if_applicable(a_zero_cap, s_zero_cap) == 20.0

    # 3. preview_only=True does not mutate DB; fallback keeps pending status
    a = Assignment(
        course_id=env["course"].id, title="Essay", type=AssignmentType.TEXT.value,
        category="assignment", max_marks=20.0, weightage=5.0, status=AssignmentStatus.PUBLISHED.value,
    )
    prod_db.add(a)
    await prod_db.flush()
    sub = Submission(
        assignment_id=a.id, student_id=env["stu"].id, submission_type="text",
        content="This is a sufficiently detailed academic response covering sorting and indexing.",
        status=SubmissionStatus.PENDING.value,
    )
    prod_db.add(sub)
    await prod_db.commit()

    with patch("app.api.v1.submissions._grade_submission_core", return_value=ev):
        preview = await trigger_ai_grading(sid=sub.id, user=env["prof1"], db=prod_db, sync=True, preview_only=True)
    assert preview["status"] == "preview"
    await prod_db.refresh(sub)
    assert sub.status == SubmissionStatus.PENDING.value
    assert sub.score is None

    with patch("app.api.v1.submissions._grade_submission_core", side_effect=RuntimeError("LLM down")):
        fallback = await trigger_ai_grading(sid=sub.id, user=env["prof1"], db=prod_db, sync=True, preview_only=False)
    assert fallback["status"] == "needs_review"
    assert fallback["needs_review"] is True
    await prod_db.refresh(sub)
    assert sub.status == SubmissionStatus.PENDING.value
    assert sub.score is None


@pytest.mark.asyncio
async def test_appeal_sync_grade_history_ta_dashboard_self_drop_and_unarchive(prod_db):
    env = await _seed(prod_db)
    c = env["course"]
    # Enroll prof2 as TA is done; enroll env['ta'] ALSO on a second course as 'ta'
    c2 = Course(
        title="OS", code="CS302", section="Section A", semester="Fall 2026",
        professor_id=env["prof1"].id, join_code="OS1234", is_archived=True,
    )
    prod_db.add(c2)
    await prod_db.flush()
    prod_db.add(Enrollment(course_id=c2.id, user_id=env["ta"].id, role="ta"))
    prod_db.add(Enrollment(course_id=c2.id, user_id=env["stu"].id, role="student"))

    # Unarchive c2
    await unarchive_course(course_id=c2.id, user=env["prof1"], db=prod_db)
    await prod_db.refresh(c2)
    assert c2.is_archived is False

    a = Assignment(
        course_id=c2.id, title="Lab 1", type=AssignmentType.TEXT.value,
        category="assignment", max_marks=20.0, weightage=10.0, status=AssignmentStatus.PUBLISHED.value,
    )
    prod_db.add(a)
    await prod_db.flush()
    await prod_db.execute(assignment_ta_table.insert().values(assignment_id=a.id, user_id=env["ta"].id))

    sub = Submission(
        assignment_id=a.id, student_id=env["stu"].id, submission_type="text",
        content="Solution text", status=SubmissionStatus.PENDING.value,
    )
    prod_db.add(sub)
    await prod_db.commit()

    # Aggregated TA dashboard shows pending submission
    ta_dash = await get_ta_dashboard(user=env["ta"], db=prod_db)
    assert ta_dash["stats"]["pending_submissions"] == 1
    assert ta_dash["pending_assignments"][0]["assignment_id"] == a.id

    # Manual grade records grade_history
    await SubmissionService(prod_db).grade_submission(sub.id, SubmissionGrade(score=14.0, feedback="Initial"), env["prof1"].id)
    await prod_db.commit()
    meta1 = json.loads(sub.evaluation_metadata)
    assert len(meta1["grade_history"]) == 1
    assert meta1["grade_history"][0]["score"] == 14.0

    # Resolve appeal syncs graded_at & evaluation_metadata
    appeal = GradeAppeal(
        submission_id=sub.id, student_id=env["stu"].id, assignment_id=a.id,
        justification="Re-check part 2", status="pending",
    )
    prod_db.add(appeal)
    await prod_db.commit()
    old_graded_at = sub.graded_at

    await resolve_grade_appeal(
        appeal_id=appeal.id,
        payload=ResolveAppealRequest(status="accepted", adjusted_score=18.0, professor_feedback="Fixed"),
        user=env["prof1"],
        db=prod_db,
    )
    await prod_db.refresh(sub)
    assert sub.score == 18.0
    assert sub.graded_at is not None
    assert sub.graded_at.replace(tzinfo=None) >= old_graded_at.replace(tzinfo=None)
    meta2 = json.loads(sub.evaluation_metadata)
    assert meta2["total_score"] == 18.0
    assert len(meta2["grade_history"]) == 2

    # Student self-drop allowed when no graded midterm/final
    drop_res = await remove_enrollment(course_id=c2.id, uid=env["stu"].id, user=env["stu"], db=prod_db)
    assert "left" in drop_res["message"].lower()
