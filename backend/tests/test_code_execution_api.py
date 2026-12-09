"""API & Security tests for code execution endpoints, hidden test stripping, and exam guards."""

import json
import pytest
from datetime import datetime, timedelta, timezone
from fastapi import HTTPException, Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker, AsyncSession

from app.models.user import User, UserRole
from app.models.course import Course, CLO, Enrollment
from app.models.assignment import (
    Assignment,
    AssignmentStatus,
    AssignmentType,
    assignment_clo_table,
    assignment_ta_table,
)
from app.models.rubric import Rubric, RubricCriterion, RubricLevel
from app.models.submission import Submission
from app.models.exam_attempt import ExamAttempt, ExamViolation, ExamAuditLog
from app.models.code_execution import CodeExecutionRun
from app.api.v1.assignments import get_assignment, list_assignments
from app.api.v1.exams import start_exam
from app.api.v1.code_execution import (
    CodeRunRequest,
    VerifyDraftRequest,
    DraftTestCasePayload,
    run_assignment_code,
    verify_assignment_solution,
    verify_draft_solution,
)
from app.services.code_execution import _rate_memory


@pytest.fixture
async def code_api_db():
    _rate_memory.clear()
    engine = create_async_engine("sqlite+aiosqlite:///:memory:", echo=False)
    tables = [
        User.__table__,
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
        ExamAttempt.__table__,
        ExamViolation.__table__,
        ExamAuditLog.__table__,
        CodeExecutionRun.__table__,
    ]
    async with engine.begin() as conn:
        for t in tables:
            await conn.run_sync(t.create, checkfirst=True)

    session_factory = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)
    async with session_factory() as session:
        yield session

    await engine.dispose()


@pytest.fixture
async def code_api_env(code_api_db: AsyncSession):
    prof = User(
        id=1,
        email="prof@code.edu",
        full_name="Prof Code",
        hashed_password="h",
        role=UserRole.PROFESSOR.value,
        is_active=True,
        is_verified=True,
        is_approved=True,
    )
    student = User(
        id=2,
        email="student@code.edu",
        full_name="Student Code",
        hashed_password="h",
        role=UserRole.STUDENT.value,
        is_active=True,
        is_verified=True,
        is_approved=True,
    )
    outsider = User(
        id=3,
        email="outsider@code.edu",
        full_name="Outsider",
        hashed_password="h",
        role=UserRole.STUDENT.value,
        is_active=True,
        is_verified=True,
        is_approved=True,
    )
    course = Course(
        id=10,
        code="CS201",
        title="Data Structures",
        semester="Fall 2026",
        professor_id=prof.id,
    )
    code_api_db.add_all([prof, student, outsider, course])
    await code_api_db.flush()
    code_api_db.add(Enrollment(course_id=course.id, user_id=student.id, role="student"))

    desc = json.dumps({
        "type": "programming",
        "category": "assignment",
        "instructions": "Double the input.",
        "questions": [
            {
                "type": "coding",
                "question": "Print double of input",
                "marks": 20.0,
                "allowed_languages": ["python", "cpp"],
                "default_language": "python",
                "execution_profile": "standard",
                "test_cases": [
                    {"id": "pub1", "name": "Sample 1", "stdin": "5", "expected_output": "10", "is_hidden": False},
                    {"id": "hid1", "name": "Secret 1", "stdin": "99", "expected_output": "198", "is_hidden": True},
                    {"id": "hid2", "name": "Secret 2", "stdin": "0", "expected_output": "0", "is_hidden": True},
                ],
                "reference_solution": {"language": "python", "code": "# MOCK_OUTPUT: 10"},
            }
        ],
    })
    assignment = Assignment(
        id=100,
        course_id=course.id,
        title="Lab 1: Doubler",
        description=desc,
        type=AssignmentType.PROGRAMMING.value,
        status=AssignmentStatus.PUBLISHED.value,
        category="assignment",
        weightage=10.0,
        max_marks=20.0,
    )
    timed_exam = Assignment(
        id=101,
        course_id=course.id,
        title="Midterm Coding Exam",
        description=desc,
        type=AssignmentType.PROGRAMMING.value,
        status=AssignmentStatus.PUBLISHED.value,
        category="midterm",
        weightage=20.0,
        max_marks=20.0,
        time_limit_minutes=60,
    )
    draft_assign = Assignment(
        id=102,
        course_id=course.id,
        title="Draft Coding Lab",
        description=desc,
        type=AssignmentType.PROGRAMMING.value,
        status=AssignmentStatus.DRAFT.value,
        category="assignment",
        weightage=5.0,
        max_marks=10.0,
    )
    code_api_db.add_all([assignment, timed_exam, draft_assign])
    await code_api_db.commit()
    return {
        "db": code_api_db,
        "prof": prof,
        "student": student,
        "outsider": outsider,
        "course": course,
        "assignment": assignment,
        "timed_exam": timed_exam,
        "draft": draft_assign,
    }


@pytest.mark.asyncio
async def test_hidden_test_cases_and_reference_solution_stripped_for_students(code_api_env):
    db = code_api_env["db"]
    student = code_api_env["student"]
    prof = code_api_env["prof"]

    # Student GET assignment
    stu_resp = await get_assignment(10, 100, student, db)
    stu_data = json.loads(stu_resp.description)
    q_stu = stu_data["questions"][0]
    assert "reference_solution" not in q_stu
    assert len(q_stu["test_cases"]) == 1
    assert q_stu["test_cases"][0]["id"] == "pub1"
    assert q_stu["hidden_test_cases_count"] == 2

    # Student list_assignments
    list_resp = await list_assignments(10, student, db, status=None, page=1, page_size=50)
    lab_item = next(a for a in list_resp.assignments if a.id == 100)
    lab_q = json.loads(lab_item.description)["questions"][0]
    assert len(lab_q["test_cases"]) == 1
    assert lab_q["hidden_test_cases_count"] == 2

    # Student timed exam start
    exam_start = await start_exam(10, 101, student, db)
    exam_q = json.loads(exam_start["description"])["questions"][0]
    assert "reference_solution" not in exam_q
    assert len(exam_q["test_cases"]) == 1
    assert exam_q["hidden_test_cases_count"] == 2

    # Professor still sees full hidden test cases & reference_solution
    prof_resp = await get_assignment(10, 100, prof, db)
    prof_q = json.loads(prof_resp.description)["questions"][0]
    assert "reference_solution" in prof_q
    assert len(prof_q["test_cases"]) == 3


@pytest.mark.asyncio
async def test_code_run_access_exam_guard_rate_limit_and_sample_isolation(code_api_env):
    db = code_api_env["db"]
    student = code_api_env["student"]
    outsider = code_api_env["outsider"]

    # 1. Outsider blocked (403)
    with pytest.raises(HTTPException) as exc403:
        await run_assignment_code(
            10, 100,
            CodeRunRequest(language="python", source_code="print('hi')"),
            Response(), outsider, db,
        )
    assert exc403.value.status_code == 403

    # 2. Draft assignment blocked (403)
    with pytest.raises(HTTPException) as exc_draft:
        await run_assignment_code(
            10, 102,
            CodeRunRequest(language="python", source_code="print('hi')"),
            Response(), student, db,
        )
    assert exc_draft.value.status_code == 403

    # 3. Disallowed language rejected (400)
    with pytest.raises(HTTPException) as exc_lang:
        await run_assignment_code(
            10, 100,
            CodeRunRequest(language="java", source_code="class Main{}"),
            Response(), student, db,
        )
    assert exc_lang.value.status_code == 400

    # 4. Timed exam without active ExamAttempt rejected (400)
    with pytest.raises(HTTPException) as exc_no_att:
        await run_assignment_code(
            10, 101,
            CodeRunRequest(language="python", source_code="print('hi')"),
            Response(), student, db,
        )
    assert exc_no_att.value.status_code == 400

    # 5. Sample tests run ONLY public test (1/1) and log CodeExecutionRun
    res = await run_assignment_code(
        10, 100,
        CodeRunRequest(language="python", source_code="# MOCK_OUTPUT: 10", mode="sample_tests"),
        Response(), student, db,
    )
    assert res["mode"] == "sample_tests"
    assert res["total_count"] == 1
    assert res["passed_count"] == 1
    assert all(not o["is_hidden"] for o in res["outcomes"])

    runs = (await db.execute(select(CodeExecutionRun).where(CodeExecutionRun.user_id == student.id))).scalars().all()
    assert len(runs) == 1
    assert runs[0].run_mode == "sample_tests"

    # 6. Immediate second run hits cooldown rate limit (429 with Retry-After)
    resp_429 = Response()
    with pytest.raises(HTTPException) as exc_429:
        await run_assignment_code(
            10, 100,
            CodeRunRequest(language="python", source_code="print('hi')"),
            resp_429, student, db,
        )
    assert exc_429.value.status_code == 429
    assert "Retry-After" in resp_429.headers


@pytest.mark.asyncio
async def test_professor_verify_solution_and_verify_draft(code_api_env):
    db = code_api_env["db"]
    prof = code_api_env["prof"]

    # Verify saved assignment runs ALL 3 tests (1 public + 2 hidden)
    res = await verify_assignment_solution(
        10, 100,
        CodeRunRequest(language="python", source_code="# MOCK_OUTPUT: {stdin}"),
        prof, db,
    )
    assert res["total_count"] == 3

    # Verify draft endpoint runs all draft test cases before publishing
    draft_res = await verify_draft_solution(
        VerifyDraftRequest(
            language="c",
            source_code='// MOCK_OUTPUT: ok',
            execution_profile="systems_os",
            compiler_flags="-lpthread",
            test_cases=[
                DraftTestCasePayload(name="T1", stdin="1", expected_output="ok", is_hidden=False),
                DraftTestCasePayload(name="T2", stdin="2", expected_output="ok", is_hidden=True),
            ],
        ),
        prof,
    )
    assert draft_res["total_count"] == 2
    assert draft_res["passed_count"] == 2
