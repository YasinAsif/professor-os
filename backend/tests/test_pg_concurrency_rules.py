"""Opt-in Postgres tests: integrity rules hold when two requests race.

Run against a scratch database only (tables are dropped):
    TEST_PG_URL=postgresql+asyncpg://user:pass@host:port/scratch_db pytest -m pg tests/test_pg_concurrency_rules.py

Each race holds both requests at a barrier right after the lock (or, for the offering index,
after the friendly pre-check). Without the guard both requests meet there and really race;
with it the second is still waiting on the lock, so the first times out of the barrier alone.
"""

import asyncio
import os
import subprocess
import sys
from pathlib import Path

import asyncpg
import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import func, select, text
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

pytestmark = pytest.mark.pg

PG_URL = os.environ.get("TEST_PG_URL", "")
BACKEND = Path(__file__).resolve().parent.parent
WINDOW = 5.0  # seconds a request waits for its rival inside the guarded section

if not PG_URL:
    pytest.skip("TEST_PG_URL not set", allow_module_level=True)

from app.core.dependencies import get_current_user  # noqa: E402
from app.main import app  # noqa: E402
from app.models.assignment import Assignment  # noqa: E402
from app.models.course import CLO, Course, Enrollment, MasterCourse  # noqa: E402
from app.models.submission import GradeAppeal, Submission  # noqa: E402
from app.models.user import User  # noqa: E402
from app.schemas.assignment import AssignmentCreate  # noqa: E402
from app.schemas.course import CourseCreate  # noqa: E402
from app.schemas.submission import SubmissionCreate  # noqa: E402
from app.services.assignment_service import AssignmentService  # noqa: E402
from app.services.course_service import CourseService  # noqa: E402
from app.services.submission_service import SubmissionService  # noqa: E402

ADMIN, PROF1, PROF2, STUDENT = 1, 2, 3, 4


def _raw_dsn() -> str:
    return PG_URL.replace("postgresql+asyncpg://", "postgresql://")


async def _reset_schema() -> None:
    conn = await asyncpg.connect(_raw_dsn())
    try:
        await conn.execute("DROP SCHEMA public CASCADE; CREATE SCHEMA public;")
    finally:
        await conn.close()


def _alembic(target: str) -> None:
    env = {**os.environ, "DATABASE_URL": PG_URL, "TESTING": "1"}
    subprocess.run([sys.executable, "-m", "alembic", "upgrade", target], cwd=BACKEND, env=env,
                   check=True, capture_output=True)


@pytest.fixture(scope="module")
async def engine():
    eng = create_async_engine(PG_URL)
    yield eng
    await eng.dispose()


@pytest.fixture(scope="module")
async def factory(engine):
    return async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)


def _users():
    def user(uid, role):
        return User(id=uid, email=f"{role}{uid}@uni.edu.pk", full_name=f"{role} {uid}", hashed_password="x",
                    role=role, is_active=True, is_verified=True, is_approved=True)
    return [user(ADMIN, "admin"), user(PROF1, "professor"), user(PROF2, "professor"), user(STUDENT, "student")]


# ── Migration on a database that already holds duplicates ───────────────────────

@pytest.mark.asyncio
async def test_migration_resolves_existing_duplicates(engine, factory):
    await _reset_schema()
    _alembic("20261209_011")  # schema as deployed before these fixes
    await engine.dispose()  # pooled connections cache type ids of the dropped schema
    async with factory() as s:
        s.add_all(_users() + [MasterCourse(id=900, code="TST900", title="Race Test Course")])
        await s.flush()
        kept = Course(id=10, master_course_id=900, title="DS", code="TST900", semester="Fall-2026",
                      section="Section A", professor_id=PROF1)
        empty_copy = Course(id=11, master_course_id=900, title="DS", code="TST900", semester="Fall 2026",
                            section="section a", professor_id=PROF2)
        busy_copy = Course(id=12, master_course_id=900, title="DS", code="tst900", semester="Fall 2026",
                           section="Section A", professor_id=PROF2)
        s.add_all([kept, empty_copy, busy_copy])
        await s.flush()
        # Plain SQL: the model already has columns that this older schema lacks.
        await s.execute(
            text("INSERT INTO enrollments (course_id, user_id, role, enrolled_at) VALUES (:c, :u, :r, now())"),
            [
                {"c": 10, "u": STUDENT, "r": "student"},
                {"c": 10, "u": STUDENT, "r": "student"},  # duplicate row (migration 012)
                {"c": 12, "u": PROF1, "r": "ta"},
            ],
        )
        s.add_all([
            CLO(id=1, course_id=10, code="CLO-1", description="a"),
            CLO(id=2, course_id=10, code="clo-1", description="b"),
        ])
        await s.commit()

    _alembic("head")
    await engine.dispose()

    async with factory() as s:
        courses = {c.id: c for c in (await s.execute(select(Course))).scalars()}
        assert courses[10].semester == "Fall 2026" and not courses[10].is_archived
        assert courses[11].is_archived  # empty double-click copy
        assert courses[12].section == "Section A-DUP12" and not courses[12].is_archived  # kept, flagged
        enrollments = (await s.execute(select(func.count()).select_from(Enrollment)
                                       .where(Enrollment.course_id == 10))).scalar()
        assert enrollments == 1
        clo_codes = sorted((await s.execute(select(CLO.code))).scalars())
        assert clo_codes == ["CLO-1", "clo-1-DUP2"]


# ── Races ──────────────────────────────────────────────────────────────────────

@pytest.fixture
async def seeded(engine, factory):
    """Fresh head schema with users and one master course."""
    await _reset_schema()
    _alembic("head")
    await engine.dispose()  # pooled connections cache type ids of the dropped schema
    async with factory() as s:
        s.add_all(_users() + [MasterCourse(id=900, code="TST900", title="Race Test Course")])
        await s.commit()
    return factory


async def _race(factory, work):
    """Run work(session) twice at once on separate connections; return results or exceptions."""
    async def one():
        async with factory() as s:
            try:
                result = await work(s)
                await s.commit()
                return result
            except Exception:
                await s.rollback()
                raise
    return await asyncio.gather(one(), one(), return_exceptions=True)


def _linger_after(monkeypatch, target, name):
    original = getattr(target, name)
    rendezvous = asyncio.Barrier(2)

    async def slow(*args, **kwargs):
        result = await original(*args, **kwargs)
        try:
            await asyncio.wait_for(rendezvous.wait(), timeout=WINDOW)
        except (asyncio.TimeoutError, asyncio.BrokenBarrierError):
            pass  # rival is blocked behind the guard: proceed alone
        return result

    monkeypatch.setattr(target, name, slow)


def _offering(**overrides):
    data = dict(title="Data Structures", code="TST900", semester="Fall 2026", master_course_id=900,
                section="Section A", professor_id=PROF1, quiz_weight=15, assignment_weight=15)
    data.update(overrides)
    return CourseCreate(**data)


async def _make_course(factory, **overrides) -> int:
    async with factory() as s:
        data = _offering(**overrides)
        course = await CourseService(s).create_course(data, data.professor_id)
        await s.commit()
        return course.id


def _outcomes(results):
    errors = [r for r in results if isinstance(r, Exception)]
    return len(results) - len(errors), errors


@pytest.mark.asyncio
async def test_two_admins_create_same_section(seeded, monkeypatch):
    _linger_after(monkeypatch, CourseService, "_ensure_no_duplicate_offering")
    profs = iter([PROF1, PROF2])

    async def create(s):
        data = _offering(professor_id=next(profs))
        return await CourseService(s).create_course(data, data.professor_id)

    ok, errors = _outcomes(await _race(seeded, create))
    assert ok == 1
    assert len(errors) == 1 and "already assigned" in str(errors[0])


@pytest.mark.asyncio
async def test_student_joins_two_sections_at_once(seeded, monkeypatch):
    section_a = await _make_course(seeded, section="Section A")
    section_b = await _make_course(seeded, section="Section B", professor_id=PROF2)
    async with seeded() as s:
        codes = dict((await s.execute(select(Course.id, Course.join_code))).all())
    import app.services.course_service as cs
    _linger_after(monkeypatch, cs, "lock_row")
    targets = iter([codes[section_a], codes[section_b]])

    ok, errors = _outcomes(await _race(seeded, lambda s: CourseService(s).join_course(STUDENT, next(targets))))
    assert ok == 1
    assert len(errors) == 1 and "another section" in str(errors[0])


@pytest.mark.asyncio
async def test_double_tap_submit_keeps_one_submission(seeded, monkeypatch):
    course_id = await _make_course(seeded)
    async with seeded() as s:
        s.add(Enrollment(course_id=course_id, user_id=STUDENT))
        assignment = Assignment(course_id=course_id, title="A1", type="text", status="published")
        s.add(assignment)
        await s.commit()
        aid = assignment.id
    import app.services.submission_service as ss
    _linger_after(monkeypatch, ss, "lock_row")

    data = SubmissionCreate(submission_type="text", content="my answer")
    ok, errors = _outcomes(await _race(seeded, lambda s: SubmissionService(s).submit(aid, STUDENT, data)))
    assert ok == 2, errors  # the second tap updates the first submission
    async with seeded() as s:
        count = (await s.execute(select(func.count()).select_from(Submission)
                                 .where(Submission.assignment_id == aid))).scalar()
    assert count == 1


@pytest.mark.asyncio
async def test_double_click_creates_one_midterm(seeded, monkeypatch):
    course_id = await _make_course(seeded)
    import app.services.assignment_service as asvc
    _linger_after(monkeypatch, asvc, "lock_row")

    data = AssignmentCreate(title="Midterm", type="text", category="midterm", max_marks=20, weightage=20)
    ok, errors = _outcomes(await _race(seeded, lambda s: AssignmentService(s).create_assignment(course_id, data)))
    assert ok == 1
    assert len(errors) == 1 and "Only 1 Midterm" in str(errors[0])


@pytest.mark.asyncio
async def test_double_tap_appeal_files_one(seeded, monkeypatch):
    course_id = await _make_course(seeded)
    async with seeded() as s:
        s.add(Enrollment(course_id=course_id, user_id=STUDENT))
        assignment = Assignment(course_id=course_id, title="A1", type="text", status="published")
        s.add(assignment)
        await s.flush()
        sub = Submission(assignment_id=assignment.id, student_id=STUDENT, status="graded", score=4)
        s.add(sub)
        await s.commit()
        sid = sub.id
        student = await s.get(User, STUDENT)
    import app.api.v1.submissions as subs_api
    _linger_after(monkeypatch, subs_api, "lock_row")
    app.dependency_overrides[get_current_user] = lambda: student
    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            def appeal():
                return client.post(f"/api/v1/submissions/{sid}/appeal",
                                   json={"justification": "Question 2 was marked wrongly."})
            first, second = await asyncio.gather(appeal(), appeal())
    finally:
        app.dependency_overrides.pop(get_current_user, None)

    assert sorted([first.status_code, second.status_code]) == [201, 400]
    async with seeded() as s:
        pending = (await s.execute(select(func.count()).select_from(GradeAppeal)
                                   .where(GradeAppeal.submission_id == sid))).scalar()
    assert pending == 1


@pytest.mark.asyncio
async def test_combined_class_and_its_member_opened_at_once(seeded, monkeypatch):
    """The unique index cannot see inside "A + B", so the master course lock must."""
    _linger_after(monkeypatch, CourseService, "_ensure_no_duplicate_offering")
    offers = iter([_offering(section="Section BSCS-6A + BSSE-6A"),
                   _offering(section="Section BSSE-6A", professor_id=PROF2)])

    async def create(s):
        data = next(offers)
        return await CourseService(s).create_course(data, data.professor_id)

    ok, errors = _outcomes(await _race(seeded, create))
    assert ok == 1
    assert len(errors) == 1 and "BSSE-6A is already assigned" in str(errors[0])
