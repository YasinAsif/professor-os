"""Comprehensive regression tests for the multi-persona, multi-section, grading, and exam audit wave."""

from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest
from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.api.v1.analytics import get_analytics, get_master_course_parity
from app.api.v1.assignments import delete_assignment
from app.api.v1.courses import export_course_gradebook_csv, get_my_course_grades
from app.api.v1.exams import (
    ExamDecisionRequest,
    SubmitExamRequest,
    submit_exam,
    update_exam_attempt_decision,
)
from app.api.v1.submissions import (
    CreateAppealRequest,
    ResolveAppealRequest,
    batch_ai_grade_submissions,
    get_my_submission,
    resolve_grade_appeal,
    submit_grade_appeal,
)
from app.api.v1.users import delete_user, update_user_role, update_user_status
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
from app.schemas.course import CourseCreate
from app.schemas.user import RoleUpdateRequest, UserStatusUpdate
from app.services.analytics_service import compute_student_course_grade
from app.services.course_service import CourseService
from app.services.user_service import UserService


@pytest.fixture
async def wave_db():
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
        ExamAttempt.__table__,
        ExamViolation.__table__,
        ExamAuditLog.__table__,
        AnalyticsSnapshot.__table__,
        AtRiskRecord.__table__,
    ]
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all, tables=tables)

    session_factory = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)
    async with session_factory() as session:
        yield session

    await engine.dispose()


async def _seed_basic(db: AsyncSession):
    admin = User(
        id=1, email="admin@uni.edu", full_name="Admin", hashed_password="x",
        role=UserRole.ADMIN.value, is_active=True, is_verified=True, is_approved=True,
    )
    prof1 = User(
        id=2, email="prof1@uni.edu", full_name="Prof One", hashed_password="x",
        role=UserRole.PROFESSOR.value, is_active=True, is_verified=True, is_approved=True,
    )
    prof2 = User(
        id=3, email="prof2@uni.edu", full_name="Prof Two", hashed_password="x",
        role=UserRole.PROFESSOR.value, is_active=True, is_verified=True, is_approved=True,
    )
    stu1 = User(
        id=4, email="stu1@uni.edu", full_name="Student One", hashed_password="x",
        role=UserRole.STUDENT.value, is_active=True, is_verified=True, is_approved=True,
    )
    stu2 = User(
        id=5, email="stu2@uni.edu", full_name="Student Two", hashed_password="x",
        role=UserRole.STUDENT.value, is_active=True, is_verified=True, is_approved=True,
    )
    mc = MasterCourse(id=10, code="CS101", title="Intro Computing", department="CS")
    db.add_all([admin, prof1, prof2, stu1, stu2, mc])
    await db.flush()
    return {"admin": admin, "prof1": prof1, "prof2": prof2, "stu1": stu1, "stu2": stu2, "mc": mc}


@pytest.mark.asyncio
async def test_submit_exam_after_grace_period_returns_submission_id(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    c = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    wave_db.add(c)
    await wave_db.flush()
    a = Assignment(
        id=1, course_id=c.id, title="Timed Quiz", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="quiz", max_marks=10.0,
        time_limit_minutes=10,
    )
    wave_db.add(a)
    await wave_db.flush()

    expired_start = datetime.now(timezone.utc) - timedelta(minutes=25)
    att = ExamAttempt(
        id=1, assignment_id=a.id, student_id=env["stu1"].id,
        started_at=expired_start, duration_minutes=10,
        current_answers='{"v": 1, "kind": "text", "data": "Draft response"}',
    )
    wave_db.add(att)
    await wave_db.commit()

    res = await submit_exam(
        course_id=c.id,
        assignment_id=a.id,
        user=env["stu1"],
        db=wave_db,
        body=SubmitExamRequest(content="Late content"),
    )
    assert res["auto_submitted"] is True
    assert res["attempt_id"] == att.id
    assert res["submission_id"] is not None


@pytest.mark.asyncio
async def test_invalidate_attempt_1_preserves_attempt_2_and_retake_flag(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    c = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    wave_db.add(c)
    await wave_db.flush()
    wave_db.add(Enrollment(course_id=c.id, user_id=env["stu1"].id, role="student"))
    a = Assignment(
        id=1, course_id=c.id, title="Midterm", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="midterm", max_marks=20.0,
        time_limit_minutes=60, max_attempts=1,
    )
    wave_db.add(a)
    await wave_db.flush()

    now = datetime.now(timezone.utc)
    att1 = ExamAttempt(
        id=10, assignment_id=a.id, student_id=env["stu1"].id,
        started_at=now - timedelta(hours=2), submitted_at=now - timedelta(hours=1),
        attempt_number=1, retake_granted=True, decision="allow_retake",
    )
    att2 = ExamAttempt(
        id=11, assignment_id=a.id, student_id=env["stu1"].id,
        started_at=now - timedelta(minutes=30), submitted_at=now - timedelta(minutes=5),
        attempt_number=2,
    )
    wave_db.add_all([att1, att2])
    await wave_db.flush()

    sub1 = Submission(
        id=100, assignment_id=a.id, student_id=env["stu1"].id, attempt_id=att1.id,
        submission_type="text", content="Attempt 1", status=SubmissionStatus.PENDING.value,
    )
    sub2 = Submission(
        id=101, assignment_id=a.id, student_id=env["stu1"].id, attempt_id=att2.id,
        submission_type="text", content="Attempt 2 clean", status=SubmissionStatus.GRADED.value, score=18.0,
    )
    wave_db.add_all([sub1, sub2])
    await wave_db.commit()

    await update_exam_attempt_decision(
        course_id=c.id, assignment_id=a.id, attempt_id=att1.id,
        payload=ExamDecisionRequest(action="invalidate", reason="Attempt 1 violation"),
        user=env["prof1"], db=wave_db,
    )
    await wave_db.refresh(sub1)
    await wave_db.refresh(sub2)
    assert sub1.status == SubmissionStatus.INVALIDATED.value
    assert sub2.status == SubmissionStatus.GRADED.value
    assert sub2.score == 18.0

    # Retake granted check when student has 1 completed attempt and 1 retake granted (max_attempts=1 => allowed 2)
    att2.submitted_at = None
    await wave_db.commit()
    my_sub = await get_my_submission(course_id=c.id, aid=a.id, user=env["stu1"], db=wave_db)
    assert my_sub.can_retake is True
    assert my_sub.retake_granted is True


@pytest.mark.asyncio
async def test_batch_ai_grade_skips_invalidated_submissions(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    c = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    wave_db.add(c)
    await wave_db.flush()
    a = Assignment(
        id=1, course_id=c.id, title="Quiz 1", type=AssignmentType.MCQ.value,
        status=AssignmentStatus.PUBLISHED.value, category="quiz", max_marks=10.0,
        description='{"questions": [{"question": "2+2?", "options": ["3", "4"], "correct": 1}]}',
    )
    wave_db.add(a)
    await wave_db.flush()

    inv_sub = Submission(
        id=200, assignment_id=a.id, student_id=env["stu1"].id,
        submission_type="mcq", content='{"0": 1}', status=SubmissionStatus.INVALIDATED.value,
    )
    wave_db.add(inv_sub)
    await wave_db.commit()

    res = await batch_ai_grade_submissions(course_id=c.id, aid=a.id, user=env["prof1"], db=wave_db)
    assert res["graded_count"] == 0
    await wave_db.refresh(inv_sub)
    assert inv_sub.status == SubmissionStatus.INVALIDATED.value


@pytest.mark.asyncio
async def test_appeal_double_resolve_blocked_and_submission_cap_enforced(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    c = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    wave_db.add(c)
    await wave_db.flush()
    a = Assignment(
        id=1, course_id=c.id, title="HW 1", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="assignment", max_marks=10.0,
    )
    wave_db.add(a)
    await wave_db.flush()
    sub = Submission(
        id=300, assignment_id=a.id, student_id=env["stu1"].id,
        submission_type="text", content="Ans", status=SubmissionStatus.GRADED.value, score=6.0,
    )
    wave_db.add(sub)
    await wave_db.commit()

    ap1 = await submit_grade_appeal(
        sid=sub.id,
        payload=CreateAppealRequest(justification="Please recheck question 1"),
        user=env["stu1"], db=wave_db,
    )
    await resolve_grade_appeal(
        appeal_id=ap1["id"],
        payload=ResolveAppealRequest(status="rejected", professor_feedback="Rubric stands"),
        user=env["prof1"], db=wave_db,
    )
    with pytest.raises(HTTPException) as exc_double:
        await resolve_grade_appeal(
            appeal_id=ap1["id"],
            payload=ResolveAppealRequest(status="accepted", adjusted_score=9.0),
            user=env["prof1"], db=wave_db,
        )
    assert exc_double.value.status_code == 409

    ap2 = await submit_grade_appeal(
        sid=sub.id,
        payload=CreateAppealRequest(justification="Second appeal check"),
        user=env["stu1"], db=wave_db,
    )
    await resolve_grade_appeal(
        appeal_id=ap2["id"],
        payload=ResolveAppealRequest(status="rejected", professor_feedback="Still stands"),
        user=env["prof1"], db=wave_db,
    )
    with pytest.raises(HTTPException) as exc_cap:
        await submit_grade_appeal(
            sid=sub.id,
            payload=CreateAppealRequest(justification="Third attempt spam"),
            user=env["stu1"], db=wave_db,
        )
    assert exc_cap.value.status_code == 400


@pytest.mark.asyncio
async def test_analytics_blocks_students_and_grades_match_across_endpoints(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    c = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    wave_db.add(c)
    await wave_db.flush()
    wave_db.add(Enrollment(course_id=c.id, user_id=env["stu1"].id, role="student"))

    mid = Assignment(
        id=1, course_id=c.id, title="Midterm", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="midterm", max_marks=20.0, weightage=20.0,
    )
    fin = Assignment(
        id=2, course_id=c.id, title="Final", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="final", max_marks=50.0, weightage=50.0,
    )
    q1 = Assignment(
        id=3, course_id=c.id, title="Quiz 1", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="quiz", max_marks=10.0, weightage=10.0,
    )
    hw1 = Assignment(
        id=4, course_id=c.id, title="HW 1", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="assignment", max_marks=20.0, weightage=0.0,
    )
    wave_db.add_all([mid, fin, q1, hw1])
    await wave_db.flush()

    wave_db.add_all([
        Submission(assignment_id=1, student_id=env["stu1"].id, submission_type="text", content="m", status="graded", score=15.0),
        Submission(assignment_id=2, student_id=env["stu1"].id, submission_type="text", content="f", status="graded", score=40.0),
        Submission(assignment_id=3, student_id=env["stu1"].id, submission_type="text", content="q", status="graded", score=8.0),
        Submission(assignment_id=4, student_id=env["stu1"].id, submission_type="text", content="h", status="graded", score=10.0),
    ])
    await wave_db.commit()

    # 1. Student blocked from /courses/{id}/analytics
    with pytest.raises(HTTPException) as exc_stu:
        await get_analytics(course_id=c.id, user=env["stu1"], db=wave_db)
    assert exc_stu.value.status_code == 403

    # 2. Unified formula: Mid=15/20(15.0), Fin=40/50(40.0), Q1=8/10*10(8.0), HW1=10/20*(30-10)=10.0 => Internal=18.0, Total=73.0
    my_grades = await get_my_course_grades(course_id=c.id, user=env["stu1"], db=wave_db)
    assert my_grades.midterm_score == 15.0
    assert my_grades.final_score == 40.0
    assert my_grades.internal_score == 18.0
    assert my_grades.total_score == 73.0

    # 3. Gradebook CSV agrees with student grade summary
    csv_resp = await export_course_gradebook_csv(course_id=c.id, user=env["prof1"], db=wave_db)
    csv_text = csv_resp.body.decode("utf-8")
    assert "73.0" in csv_text

    # 4. Analytics dashboard cohort breakdown agrees
    dash = await get_analytics(course_id=c.id, user=env["prof1"], db=wave_db)
    assert dash.midterm_score == 15.0
    assert dash.final_score == 40.0
    assert dash.internal_score == 18.0
    assert dash.total_score == 73.0


@pytest.mark.asyncio
async def test_multi_section_uniqueness_cross_semester_and_student_duplicate_block(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    svc = CourseService(wave_db)

    sec_a_fall = await svc.create_course(
        CourseCreate(
            title="Intro Computing", code="CS101", semester="Fall 2026",
            master_course_id=10, section="Section A", professor_id=env["prof1"].id,
        ),
        professor_id=env["prof1"].id,
    )
    # Different professor on exact same section + semester -> blocked
    with pytest.raises(ValueError, match="already assigned to Prof One"):
        await svc.create_course(
            CourseCreate(
                title="Intro Computing", code="CS101", semester="Fall 2026",
                master_course_id=10, section="Section  A", professor_id=env["prof2"].id,
            ),
            professor_id=env["prof2"].id,
        )

    # Same professor on same section in DIFFERENT semester -> allowed
    sec_a_spring = await svc.create_course(
        CourseCreate(
            title="Intro Computing", code="CS101", semester="Spring 2027",
            master_course_id=10, section="Section A", professor_id=env["prof1"].id,
        ),
        professor_id=env["prof1"].id,
    )
    assert sec_a_spring.id != sec_a_fall.id

    # Different professor on Section B same semester -> allowed
    sec_b_fall = await svc.create_course(
        CourseCreate(
            title="Intro Computing", code="CS101", semester="Fall 2026",
            master_course_id=10, section="Section B", professor_id=env["prof2"].id,
        ),
        professor_id=env["prof2"].id,
    )

    # Student enrolls in Section A, then tries to enroll/join Section B in same semester -> blocked
    await svc.enroll_user(sec_a_fall.id, env["stu1"].id, role="student")
    with pytest.raises(ValueError, match="another section"):
        await svc.enroll_user(sec_b_fall.id, env["stu1"].id, role="student")
    with pytest.raises(ValueError, match="another section"):
        await svc.join_course(env["stu1"].id, sec_b_fall.join_code)

    # Student CAN enroll in Spring 2027 offering
    await svc.enroll_user(sec_a_spring.id, env["stu1"].id, role="student")


@pytest.mark.asyncio
async def test_admin_self_guards_professor_demotion_and_assignment_delete_guard(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    svc = CourseService(wave_db)
    c = await svc.create_course(
        CourseCreate(
            title="Intro Computing", code="CS101", semester="Fall 2026",
            master_course_id=10, section="Section A", professor_id=env["prof1"].id,
        ),
        professor_id=env["prof1"].id,
    )
    a = Assignment(
        id=9, course_id=c.id, title="Locked HW", type=AssignmentType.TEXT.value,
        status=AssignmentStatus.PUBLISHED.value, category="assignment", max_marks=10.0,
    )
    wave_db.add(a)
    await wave_db.flush()
    wave_db.add(Submission(assignment_id=a.id, student_id=env["stu1"].id, submission_type="text", content="x"))
    await wave_db.commit()

    # Delete assignment with submission -> 409
    with pytest.raises(HTTPException) as exc_del_a:
        await delete_assignment(course_id=c.id, aid=a.id, user=env["prof1"], db=wave_db)
    assert exc_del_a.value.status_code == 409

    # Admin self-suspension, self-deletion, self-demotion -> 400
    with pytest.raises(HTTPException) as exc_sus:
        await update_user_status(user_id=env["admin"].id, body=UserStatusUpdate(is_active=False), admin=env["admin"], db=wave_db)
    assert exc_sus.value.status_code == 400
    with pytest.raises(HTTPException) as exc_del_u:
        await delete_user(user_id=env["admin"].id, admin=env["admin"], db=wave_db)
    assert exc_del_u.value.status_code == 400
    with pytest.raises(HTTPException) as exc_dem:
        await update_user_role(user_id=env["admin"].id, body=RoleUpdateRequest(role="student"), admin=env["admin"], db=wave_db)
    assert exc_dem.value.status_code == 400

    # Demoting professor with active course -> 409
    with pytest.raises(HTTPException) as exc_prof_dem:
        await UserService(wave_db).update_user_role(env["prof1"].id, "student")
    assert exc_prof_dem.value.status_code == 409


@pytest.mark.asyncio
async def test_master_course_parity_detects_spread_warning(wave_db: AsyncSession):
    env = await _seed_basic(wave_db)
    c1 = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    c2 = Course(
        id=2, master_course_id=10, section="Section B", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof2"].id,
    )
    wave_db.add_all([c1, c2])
    await wave_db.flush()

    a1 = Assignment(id=1, course_id=c1.id, title="HW", type="text", status="published", max_marks=100.0)
    a2 = Assignment(id=2, course_id=c2.id, title="HW", type="text", status="published", max_marks=100.0)
    wave_db.add_all([a1, a2])
    await wave_db.flush()

    wave_db.add_all([
        Submission(assignment_id=a1.id, student_id=env["stu1"].id, submission_type="text", content="ok", status="graded", score=90.0),
        Submission(assignment_id=a2.id, student_id=env["stu2"].id, submission_type="text", content="ok", status="graded", score=50.0),
    ])
    await wave_db.commit()

    parity = await get_master_course_parity(master_course_id=10, user=env["admin"], db=wave_db, semester="Fall 2026")
    assert len(parity["sections"]) == 2
    assert parity["max_mean_spread"] == 40.0
    assert parity["parity_warning"] is True


@pytest.mark.asyncio
async def test_assignment_clo_codes_and_status_toggle_guards(wave_db: AsyncSession):
    from app.api.v1.assignments import create_assignment, get_assignment, list_assignments, publish_assignment, update_assignment
    from app.schemas.assignment import AssignmentCreate, AssignmentUpdate
    from app.schemas.rubric import RubricCreate, RubricCriterionCreate, RubricLevelCreate
    from app.services.assignment_service import AssignmentService

    env = await _seed_basic(wave_db)
    c = Course(
        id=1, master_course_id=10, section="Section A", title="Intro Computing",
        code="CS101", semester="Fall 2026", professor_id=env["prof1"].id,
    )
    wave_db.add(c)
    await wave_db.flush()
    clo = CLO(id=50, course_id=c.id, code="CLO-1", description="Understand algorithms")
    wave_db.add(clo)
    await wave_db.commit()

    created = await create_assignment(
        course_id=c.id,
        body=AssignmentCreate(
            title="Quiz 1", category="quiz", type="mcq", max_marks=10.0, weightage=10.0,
            description='{"questions": [{"question": "2+2?", "options": ["3", "4"], "correct": 1}]}',
            clo_ids=[clo.id],
        ),
        user=env["prof1"],
        db=wave_db,
    )
    assert created.clo_codes == ["CLO-1"]

    # Draft cannot be force-published via PUT update_assignment
    with pytest.raises(HTTPException) as exc_bypass:
        await update_assignment(
            course_id=c.id, aid=created.id,
            body=AssignmentUpdate(status="published"),
            user=env["prof1"], db=wave_db,
        )
    assert exc_bypass.value.status_code in (400, 404)

    # Publish normally, then toggle closed <-> published
    pub = await publish_assignment(course_id=c.id, aid=created.id, user=env["prof1"], db=wave_db)
    assert pub.status == "published"
    assert pub.clo_codes == ["CLO-1"]

    closed = await update_assignment(
        course_id=c.id, aid=created.id,
        body=AssignmentUpdate(status="closed"),
        user=env["prof1"], db=wave_db,
    )
    assert closed.status == "closed"

    reopened = await update_assignment(
        course_id=c.id, aid=created.id,
        body=AssignmentUpdate(status="published"),
        user=env["prof1"], db=wave_db,
    )
    assert reopened.status == "published"

    fetched = await get_assignment(course_id=c.id, aid=created.id, user=env["prof1"], db=wave_db)
    assert fetched.clo_codes == ["CLO-1"]
    listed = await list_assignments(
        course_id=c.id,
        user=env["prof1"],
        db=wave_db,
        status=None,
        page=1,
        page_size=50,
    )
    assert listed.assignments[0].clo_codes == ["CLO-1"]

