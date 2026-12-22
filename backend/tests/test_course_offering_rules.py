"""Course offering, editing, deletion and enrollment rules for admins and professors."""

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.exc import IntegrityError
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine

from app.core.dependencies import get_current_user
from app.db.base import Base, get_db
from app.main import app
from app.models.assignment import Assignment
from app.models.course import Course, Enrollment, MasterCourse
from app.models.submission import Submission
from app.models.user import User, UserAuditLog
from app.schemas.course import CourseCreate, CourseUpdate
from app.services.course_service import CourseService

ADMIN, PROF1, PROF2, STUDENT = 1, 2, 3, 4


@pytest.fixture
async def session_factory():
    engine = create_async_engine("sqlite+aiosqlite:///:memory:")
    # Postgres-only JSONB tables (quiz/OBE) are not involved in these rules.
    tables = [
        t for t in Base.metadata.sorted_tables
        if not any(isinstance(c.type, JSONB) for c in t.columns)
    ]
    async with engine.begin() as conn:
        await conn.run_sync(Base.metadata.create_all, tables=tables)
    factory = async_sessionmaker(engine, expire_on_commit=False, class_=AsyncSession)
    async with factory() as session:
        def user(uid, role):
            return User(
                id=uid, email=f"{role}{uid}@uni.edu.pk", full_name=f"{role} {uid}", hashed_password="x",
                role=role, is_active=True, is_verified=True, is_approved=True,
            )
        session.add_all([
            user(ADMIN, "admin"), user(PROF1, "professor"), user(PROF2, "professor"), user(STUDENT, "student"),
            MasterCourse(id=1, code="CS201", title="Data Structures"),
        ])
        await session.commit()
    yield factory
    await engine.dispose()


@pytest.fixture
async def db(session_factory):
    async with session_factory() as session:
        yield session


async def _get_user(db, uid):
    return await db.get(User, uid)


def _offering(**overrides):
    data = dict(
        title="Data Structures", code="CS201", semester="Fall 2026", master_course_id=1,
        section="Section A", professor_id=PROF1, quiz_weight=15, assignment_weight=15,
    )
    data.update(overrides)
    return CourseCreate(**data)


async def _create(db, **overrides):
    data = _offering(**overrides)
    course = await CourseService(db).create_course(data, data.professor_id)
    await db.commit()
    return course


# ── 2. Semester spelling ─────────────────────────────

def test_semester_is_stored_in_one_spelling():
    assert _offering(semester="Fall-2026").semester == "Fall 2026"


@pytest.mark.asyncio
async def test_hyphenated_semester_cannot_duplicate_a_legacy_offering(db):
    # A row saved before normalization still uses the hyphen.
    db.add(Course(master_course_id=1, title="Data Structures", code="CS201", semester="Fall-2026",
                  section="Section A", professor_id=PROF1))
    await db.commit()
    with pytest.raises(ValueError, match="already assigned"):
        await _create(db, semester="Fall 2026", professor_id=PROF2)


@pytest.mark.asyncio
async def test_student_cannot_join_two_sections_across_semester_spellings(db):
    legacy = Course(master_course_id=1, title="Data Structures", code="CS201", semester="Fall-2026",
                    section="Section A", professor_id=PROF1)
    db.add(legacy)
    await db.commit()
    section_b = await _create(db, section="Section B", professor_id=PROF2)
    svc = CourseService(db)
    await svc.enroll_user(legacy.id, STUDENT)
    with pytest.raises(ValueError, match="another section"):
        await svc.enroll_user(section_b.id, STUDENT)


# ── 3. Editing an offering ───────────────────────────

@pytest.mark.asyncio
async def test_professor_cannot_change_section_or_semester(db):
    course = await _create(db)
    prof = await _get_user(db, PROF1)
    with pytest.raises(PermissionError, match="Only administrators"):
        await CourseService(db).update_course(course.id, CourseUpdate(section="Section B"), prof)


@pytest.mark.asyncio
async def test_professor_can_save_form_with_unchanged_legacy_semester(db):
    course = Course(master_course_id=1, title="Data Structures", code="CS201", semester="Fall-2026",
                    section="Section A", professor_id=PROF1)
    db.add(course)
    await db.commit()
    prof = await _get_user(db, PROF1)
    updated = await CourseService(db).update_course(
        course.id,
        CourseUpdate(code="CS201", title="Data Structures", section="Section A", semester="Fall-2026",
                     description="New outline"),
        prof,
    )
    assert updated.description == "New outline"


@pytest.mark.asyncio
async def test_admin_cannot_move_offering_onto_taken_section(db):
    await _create(db, section="Section A")
    other = await _create(db, section="Section B", professor_id=PROF2)
    admin = await _get_user(db, ADMIN)
    with pytest.raises(ValueError, match="already assigned"):
        await CourseService(db).update_course(other.id, CourseUpdate(section="Section A"), admin)


@pytest.mark.asyncio
async def test_master_linked_offering_keeps_catalog_code(db):
    course = await _create(db)
    admin = await _get_user(db, ADMIN)
    with pytest.raises(ValueError, match="master course"):
        await CourseService(db).update_course(course.id, CourseUpdate(code="CS999"), admin)


# ── 4. Unarchive ─────────────────────────────────────

@pytest.mark.asyncio
async def test_unarchive_refuses_when_section_was_taken(db):
    old = await _create(db)
    admin = await _get_user(db, ADMIN)
    svc = CourseService(db)
    await svc.archive_course(old.id, admin)
    await db.commit()
    await _create(db, professor_id=PROF2)  # same section, now free
    with pytest.raises(ValueError, match="already assigned"):
        await svc.unarchive_course(old.id, admin)


# ── 5. Weightage ─────────────────────────────────────

@pytest.mark.asyncio
async def test_weights_must_total_exactly_100(db):
    with pytest.raises(ValueError, match="must equal 100"):
        await _create(db, quiz_weight=5, assignment_weight=5)
    course = await _create(db)
    admin = await _get_user(db, ADMIN)
    with pytest.raises(ValueError, match="must equal 100"):
        await CourseService(db).update_course(course.id, CourseUpdate(quiz_weight=5), admin)


# ── 6. Enrollment uniqueness ─────────────────────────

@pytest.mark.asyncio
async def test_database_rejects_duplicate_enrollment(db):
    course = await _create(db)
    db.add_all([Enrollment(course_id=course.id, user_id=STUDENT), Enrollment(course_id=course.id, user_id=STUDENT)])
    with pytest.raises(IntegrityError):
        await db.flush()


@pytest.mark.asyncio
async def test_concurrent_duplicate_becomes_clean_error(db):
    course = await _create(db)
    db.add(Enrollment(course_id=course.id, user_id=STUDENT))
    await db.commit()
    # Simulates a second request that passed the pre-check before the first committed.
    db.add(Enrollment(course_id=course.id, user_id=STUDENT))
    with pytest.raises(ValueError, match="already enrolled"):
        await CourseService(db)._flush_enrollment()


# ── 8. CSV roster import uses the same account rules ─

@pytest.mark.asyncio
async def test_csv_import_rejects_admin_as_ta(db):
    course = await _create(db)
    csv_bytes = b"email,role\nadmin1@uni.edu.pk,ta\nstudent4@uni.edu.pk,student\n"
    result = await CourseService(db).import_enrollments_csv(course.id, csv_bytes)
    assert result["created"] == 1
    assert result["errors"] == [
        {"row": 2, "email": "admin1@uni.edu.pk", "reason": "Invalid user role for TA delegation."}
    ]


# ── Database guarantees (Part 1) and CLO codes (Part 2) ─

def _raw_course(**overrides):
    data = dict(master_course_id=1, title="Data Structures", code="CS201", semester="Fall 2026",
                section="Section A", professor_id=PROF1)
    data.update(overrides)
    return Course(**data)


@pytest.mark.asyncio
async def test_index_blocks_duplicate_active_offering(db):
    db.add_all([_raw_course(), _raw_course(code="cs201", section="section a", semester="Fall-2026",
                                           professor_id=PROF2)])
    with pytest.raises(IntegrityError):
        await db.flush()


@pytest.mark.asyncio
async def test_index_ignores_archived_copies(db):
    db.add_all([_raw_course(is_archived=True), _raw_course(is_archived=True), _raw_course()])
    await db.flush()


@pytest.mark.asyncio
async def test_request_racing_past_precheck_gets_friendly_message(db, monkeypatch):
    async def skipped(*args, **kwargs):
        return None  # as if both admins passed the check before either saved

    monkeypatch.setattr(CourseService, "_ensure_no_duplicate_offering", skipped)
    await _create(db)
    with pytest.raises(ValueError, match="already assigned"):
        await _create(db, professor_id=PROF2)


@pytest.mark.asyncio
async def test_join_code_clash_picks_another_code(db, monkeypatch):
    first = await _create(db)
    import app.services.course_service as cs
    codes = iter([first.join_code, "C0FFEE"])
    monkeypatch.setattr(cs, "generate_join_code", lambda: next(codes))
    second = await _create(db, section="Section B")
    assert second.join_code == "C0FFEE"


@pytest.mark.asyncio
async def test_clo_codes_unique_per_course_ignoring_case(db):
    course = await _create(db)
    other = await _create(db, section="Section B")
    svc = CourseService(db)
    await svc.create_clo(course.id, "CLO-1", "Analyse algorithms")
    with pytest.raises(ValueError, match="already exists"):
        await svc.create_clo(course.id, "clo-1", "Duplicate")
    await svc.create_clo(other.id, "CLO-1", "Same code, other course")


def test_migration_013_cleans_up_without_deleting():
    """Empty duplicate is archived, a duplicate with work is renamed, CLOs renamed, re-runnable."""
    import importlib.util
    from pathlib import Path

    import alembic.op as op_proxy
    import sqlalchemy as sa
    from alembic.migration import MigrationContext
    from alembic.operations import Operations

    path = Path(__file__).resolve().parent.parent / "alembic/versions/20261222_013_unique_active_offering_and_clo.py"
    spec = importlib.util.spec_from_file_location("m013", path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)

    engine = sa.create_engine("sqlite://")
    with engine.begin() as conn:
        for ddl in (
            "CREATE TABLE courses (id INTEGER PRIMARY KEY, code TEXT, section TEXT, semester TEXT, is_archived BOOLEAN)",
            "CREATE TABLE enrollments (id INTEGER PRIMARY KEY, course_id INT, user_id INT)",
            "CREATE TABLE assignments (id INTEGER PRIMARY KEY, course_id INT)",
            "CREATE TABLE clos (id INTEGER PRIMARY KEY, course_id INT, code TEXT)",
            "INSERT INTO courses VALUES (1,'CS201','Section A','Fall-2026',0),"
            " (2,'cs201','section a','Fall 2026',0), (3,'CS201','Section A','Fall 2026',0),"
            " (4,'CS201','Section A','Fall 2026',1)",
            "INSERT INTO enrollments VALUES (1,1,9)",
            "INSERT INTO assignments VALUES (1,3)",
            "INSERT INTO clos VALUES (1,1,'CLO-1'), (2,1,'clo-1'), (3,2,'CLO-1')",
        ):
            conn.exec_driver_sql(ddl)
        op_proxy._proxy = Operations(MigrationContext.configure(conn))
        migration.upgrade()
        migration.upgrade()  # deploy retried: must be a no-op

        courses = {r.id: r for r in conn.exec_driver_sql("SELECT * FROM courses").fetchall()}
        assert courses[1].semester == "Fall 2026" and not courses[1].is_archived  # has students: kept
        assert courses[2].is_archived  # empty double-click copy
        assert courses[3].section == "Section A-DUP3" and not courses[3].is_archived  # has work: flagged
        assert courses[4].is_archived and courses[4].section == "Section A"  # archived: untouched
        clos = dict(conn.exec_driver_sql("SELECT id, code FROM clos").fetchall())
        assert clos == {1: "CLO-1", 2: "clo-1-DUP2", 3: "CLO-1"}
        with pytest.raises(sa.exc.IntegrityError):
            conn.exec_driver_sql("INSERT INTO courses VALUES (5,'CS201','SECTION A','Fall-2026',0)")


# ── 1 & 7. Endpoints that guard recorded grades ──────

@pytest.fixture
async def graded_course(session_factory):
    """An offering where the student has one graded submission."""
    async with session_factory() as session:
        course = Course(master_course_id=1, title="Data Structures", code="CS201", semester="Fall 2026",
                        section="Section A", professor_id=PROF1)
        session.add(course)
        await session.flush()
        session.add(Enrollment(course_id=course.id, user_id=STUDENT))
        assignment = Assignment(course_id=course.id, title="A1", type="text", status="published")
        session.add(assignment)
        await session.flush()
        session.add(Submission(assignment_id=assignment.id, student_id=STUDENT, status="graded", score=8))
        await session.commit()
        return course.id


@pytest.fixture
async def client_as(session_factory):
    async def override_get_db():
        async with session_factory() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise

    app.dependency_overrides[get_db] = override_get_db

    async def make(uid):
        async with session_factory() as session:
            user = await session.get(User, uid)
        app.dependency_overrides[get_current_user] = lambda: user
        return AsyncClient(transport=ASGITransport(app=app), base_url="http://test")

    try:
        yield make
    finally:
        app.dependency_overrides.pop(get_db, None)
        app.dependency_overrides.pop(get_current_user, None)


@pytest.mark.asyncio
async def test_permanent_delete_refused_when_submissions_exist(graded_course, client_as, session_factory):
    async with await client_as(PROF1) as client:
        res = await client.delete(f"/api/v1/courses/{graded_course}/permanent")
    assert res.status_code == 409
    async with session_factory() as session:
        assert await session.get(Course, graded_course) is not None


@pytest.mark.asyncio
async def test_professor_cannot_remove_student_with_grades(graded_course, client_as):
    async with await client_as(PROF1) as client:
        res = await client.delete(f"/api/v1/courses/{graded_course}/enroll/{STUDENT}")
    assert res.status_code == 409
    assert "administrator" in res.json()["detail"]


@pytest.mark.asyncio
async def test_admin_needs_force_and_is_audited(graded_course, client_as, session_factory):
    async with await client_as(ADMIN) as client:
        refused = await client.delete(f"/api/v1/courses/{graded_course}/enroll/{STUDENT}")
        forced = await client.delete(f"/api/v1/courses/{graded_course}/enroll/{STUDENT}?force=true")
    assert refused.status_code == 409
    assert forced.status_code == 200, forced.text
    async with session_factory() as session:
        log = (await session.execute(select(UserAuditLog))).scalar_one()
        assert (log.admin_id, log.user_id) == (ADMIN, STUDENT)
        assert log.action == f"course_{graded_course}_unenroll_with_grades"
        enrolled = await session.execute(select(Enrollment).where(Enrollment.user_id == STUDENT))
        assert enrolled.scalar_one_or_none() is None
