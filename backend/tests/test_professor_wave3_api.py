import pytest
from httpx import AsyncClient, ASGITransport
from sqlalchemy.ext.asyncio import async_sessionmaker, create_async_engine

from app.core.security import create_access_token
from app.db.base import Base, get_db
from app.main import app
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
from app.models.user import User


@pytest.fixture
async def wave3_db():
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
        ExamAttempt.__table__,
        ExamViolation.__table__,
        ExamAuditLog.__table__,
        Submission.__table__,
        GradeAppeal.__table__,
        AnalyticsSnapshot.__table__,
        AtRiskRecord.__table__,
    ]
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all, tables=tables)

    session_factory = async_sessionmaker(engine, expire_on_commit=False)
    try:
        yield session_factory
    finally:
        await engine.dispose()


@pytest.mark.asyncio
async def test_professor_dashboard_role_guard_and_cross_course_aggregation(wave3_db):
    async with wave3_db() as db:
        prof = User(
            email="prof_w3@example.com",
            hashed_password="hash",
            full_name="Prof Wave3",
            role="professor",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        other_prof = User(
            email="other_prof_w3@example.com",
            hashed_password="hash",
            full_name="Other Prof",
            role="professor",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        ta = User(
            email="ta_w3@example.com",
            hashed_password="hash",
            full_name="TA User",
            role="ta",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        student = User(
            email="stu_w3@example.com",
            hashed_password="hash",
            full_name="Student Wave3",
            role="student",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        db.add_all([prof, other_prof, ta, student])
        await db.flush()

        c_active = Course(
            title="Operating Systems",
            code="CS301",
            semester="Spring 2027",
            professor_id=prof.id,
            join_code="CS301A",
            is_archived=False,
        )
        c_archived = Course(
            title="Legacy Course",
            code="CS100",
            semester="Fall 2024",
            professor_id=prof.id,
            join_code="CS100Z",
            is_archived=True,
        )
        c_other = Course(
            title="Other Prof Course",
            code="CS999",
            semester="Spring 2027",
            professor_id=other_prof.id,
            join_code="CS999X",
            is_archived=False,
        )
        db.add_all([c_active, c_archived, c_other])
        await db.flush()

        a_active = Assignment(
            course_id=c_active.id,
            title="Midterm Exam",
            type=AssignmentType.TEXT.value,
            status=AssignmentStatus.PUBLISHED.value,
            max_marks=20.0,
            category="midterm",
        )
        a_arch = Assignment(
            course_id=c_archived.id,
            title="Old Lab",
            type=AssignmentType.TEXT.value,
            status=AssignmentStatus.PUBLISHED.value,
            max_marks=10.0,
        )
        a_other = Assignment(
            course_id=c_other.id,
            title="Foreign Quiz",
            type=AssignmentType.MCQ.value,
            status=AssignmentStatus.PUBLISHED.value,
            max_marks=10.0,
        )
        db.add_all([a_active, a_arch, a_other])
        await db.flush()

        sub_pending = Submission(
            assignment_id=a_active.id,
            student_id=student.id,
            submission_type="text",
            content="Pending answer",
            status=SubmissionStatus.PENDING.value,
        )
        sub_graded = Submission(
            assignment_id=a_active.id,
            student_id=student.id,
            submission_type="text",
            content="Graded answer",
            status=SubmissionStatus.GRADED.value,
            score=14.0,
        )
        sub_arch = Submission(
            assignment_id=a_arch.id,
            student_id=student.id,
            submission_type="text",
            content="Archived pending",
            status=SubmissionStatus.PENDING.value,
        )
        sub_other = Submission(
            assignment_id=a_other.id,
            student_id=student.id,
            submission_type="text",
            content="Other prof pending",
            status=SubmissionStatus.PENDING.value,
        )
        db.add_all([sub_pending, sub_graded, sub_arch, sub_other])
        await db.flush()

        appeal = GradeAppeal(
            submission_id=sub_graded.id,
            student_id=student.id,
            assignment_id=a_active.id,
            justification="Please review part b.",
            status="pending",
        )
        att_flagged = ExamAttempt(
            assignment_id=a_active.id,
            student_id=student.id,
            tab_switch_count=4,
            is_flagged=True,
            submitted_at=None,
        )
        db.add_all([appeal, att_flagged])
        await db.commit()

    async def override_get_db():
        async with wave3_db() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            stu_token = create_access_token(student.id, "student")
            ta_token = create_access_token(ta.id, "ta")
            prof_token = create_access_token(prof.id, "professor")

            r_stu = await client.get(
                "/api/v1/users/me/professor-dashboard",
                headers={"Authorization": f"Bearer {stu_token}"},
            )
            assert r_stu.status_code == 403

            r_ta = await client.get(
                "/api/v1/users/me/professor-dashboard",
                headers={"Authorization": f"Bearer {ta_token}"},
            )
            assert r_ta.status_code == 403

            r_prof = await client.get(
                "/api/v1/users/me/professor-dashboard",
                headers={"Authorization": f"Bearer {prof_token}"},
            )
            assert r_prof.status_code == 200
            body = r_prof.json()
            assert body["stats"]["active_courses"] == 1
            assert body["stats"]["pending_submissions"] == 1
            assert body["stats"]["pending_appeals"] == 1
            assert body["stats"]["flagged_attempts"] == 1
            assert body["stats"]["live_exams"] == 1
            assert body["grading_queue"][0]["assignment_id"] == a_active.id
            assert body["pending_appeals_queue"][0]["pending_appeals"] == 1
            assert body["flagged_exams_queue"][0]["flagged_count"] == 1
    finally:
        app.dependency_overrides.clear()


@pytest.mark.asyncio
async def test_analytics_returns_clo_attainment_and_at_risk_breakdown(wave3_db):
    async with wave3_db() as db:
        prof = User(
            email="prof_ana@example.com",
            hashed_password="hash",
            full_name="Prof Analytics",
            role="professor",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        s1 = User(
            email="s1_ana@example.com",
            hashed_password="hash",
            full_name="Alice Pass",
            role="student",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        s2 = User(
            email="s2_ana@example.com",
            hashed_password="hash",
            full_name="Bob Risk",
            role="student",
            is_active=True,
            is_verified=True,
            is_approved=True,
        )
        db.add_all([prof, s1, s2])
        await db.flush()

        course = Course(
            title="Compilers",
            code="CS401",
            semester="Spring 2027",
            professor_id=prof.id,
            join_code="COMP401",
            at_risk_threshold=50.0,
        )
        db.add(course)
        await db.flush()

        db.add_all([
            Enrollment(course_id=course.id, user_id=s1.id, role="student"),
            Enrollment(course_id=course.id, user_id=s2.id, role="student"),
        ])

        clo1 = CLO(course_id=course.id, code="CLO-1", description="Lexical analysis")
        db.add(clo1)
        await db.flush()

        midterm = Assignment(
            course_id=course.id,
            title="Midterm",
            type=AssignmentType.TEXT.value,
            status=AssignmentStatus.PUBLISHED.value,
            category="midterm",
            weightage=20.0,
            max_marks=20.0,
        )
        db.add(midterm)
        await db.flush()

        await db.execute(
            assignment_clo_table.insert().values(assignment_id=midterm.id, clo_id=clo1.id)
        )

        db.add_all([
            Submission(
                assignment_id=midterm.id,
                student_id=s1.id,
                submission_type="text",
                content="Strong",
                status=SubmissionStatus.GRADED.value,
                score=18.0,
            ),
            Submission(
                assignment_id=midterm.id,
                student_id=s2.id,
                submission_type="text",
                content="Weak",
                status=SubmissionStatus.GRADED.value,
                score=6.0,
            ),
        ])
        await db.commit()

    async def override_get_db():
        async with wave3_db() as session:
            yield session

    app.dependency_overrides[get_db] = override_get_db
    try:
        transport = ASGITransport(app=app)
        async with AsyncClient(transport=transport, base_url="http://test") as client:
            prof_token = create_access_token(prof.id, "professor")
            res = await client.get(
                f"/api/v1/courses/{course.id}/analytics",
                headers={"Authorization": f"Bearer {prof_token}"},
            )
            assert res.status_code == 200
            data = res.json()
            assert len(data["clo_attainment"]) == 1
            clo_row = data["clo_attainment"][0]
            assert clo_row["clo_code"] == "CLO-1"
            assert clo_row["assignment_count"] == 1
            assert clo_row["graded_submissions"] == 2
            assert clo_row["average_pct"] == 60.0  # (90% + 30%) / 2
            assert clo_row["passing_pct"] == 50.0  # 1 of 2 >= 50%

            assert len(data["at_risk_students"]) == 1
            risk_stu = data["at_risk_students"][0]
            assert risk_stu["student_id"] == s2.id
            assert risk_stu["midterm_score"] == 6.0
            assert risk_stu["graded_assignments"] == 1
    finally:
        app.dependency_overrides.clear()
