"""One teacher for a combined CS + SE class, two teachers for one class, and many sections at once."""

import csv
import io

import pytest
from httpx import ASGITransport, AsyncClient
from pydantic import ValidationError
from sqlalchemy import func, select

from app.core.dependencies import get_current_user
from app.db.base import get_db
from app.main import app
from app.models.course import Course, Enrollment
from app.models.user import User
from app.schemas.course import CourseUpdate
from app.services.course_service import CourseService
from app.services.user_service import UserService
from tests.test_course_offering_rules import (  # noqa: F401 (fixtures)
    ADMIN, PROF1, PROF2, STUDENT, _create, _offering, db, session_factory,
)

COMBINED = "Section BSCS-6A + BSSE-6A"
PROF3, STUDENT2 = 5, 6


@pytest.fixture
async def people(session_factory):
    async with session_factory() as s:
        for uid, role in ((PROF3, "professor"), (STUDENT2, "student")):
            s.add(User(id=uid, email=f"{role}{uid}@uni.edu.pk", full_name=f"{role} {uid}", hashed_password="x",
                       role=role, is_active=True, is_verified=True, is_approved=True))
        await s.commit()


@pytest.fixture
async def api(session_factory, people, monkeypatch):
    """A client per user id, sharing one database, with the real commit/rollback behaviour."""
    async def override_db():
        async with session_factory() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise

    from app.core import auth_guards
    monkeypatch.setattr(auth_guards, "check_join_rate_limit", lambda *a, **k: None)
    app.dependency_overrides[get_db] = override_db

    async def call(uid, method, path, **kwargs):
        async with session_factory() as s:
            person = await s.get(User, uid)
        app.dependency_overrides[get_current_user] = lambda: person
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://t") as client:
            return await client.request(method, f"/api/v1/courses{path}", **kwargs)

    yield call
    app.dependency_overrides.clear()


def _json(**overrides):
    return _offering(**overrides).model_dump()


# ── Combined class ───────────────────────────────────

def test_combined_section_is_stored_in_one_spelling():
    assert _offering(section="Section BSCS-6A+BSSE-6A").section == COMBINED
    with pytest.raises(ValidationError, match="listed twice"):
        _offering(section="Section BSCS-6A + bscs-6a")


@pytest.mark.asyncio
async def test_class_inside_a_combined_offering_cannot_be_opened_again(db, people):
    await _create(db, section=COMBINED)
    with pytest.raises(ValueError, match="BSSE-6A is already assigned to professor 2"):
        await _create(db, section="Section bsse-6a", professor_id=PROF2)
    with pytest.raises(ValueError, match="BSCS-6A is already assigned"):
        await _create(db, section="Section BSAI-6A + BSCS-6A", professor_id=PROF2)
    await _create(db, section="Section BSCS-6B", professor_id=PROF2)  # a different class is fine


@pytest.mark.asyncio
async def test_student_joining_a_combined_class_must_name_their_class(api):
    course = (await api(ADMIN, "POST", "", json=_json(section=COMBINED))).json()
    assert course["sections"] == ["BSCS-6A", "BSSE-6A"]

    asked = await api(STUDENT, "POST", "/join", json={"join_code": course["join_code"]})
    assert asked.status_code == 409
    assert asked.json()["detail"]["sections"] == ["BSCS-6A", "BSSE-6A"]

    joined = await api(STUDENT, "POST", "/join",
                       json={"join_code": course["join_code"], "section": "BSSE-6A"})
    assert joined.status_code == 201 and joined.json()["section"] == "BSSE-6A"

    moved = await api(PROF1, "PUT", f"/{course['id']}/enroll/{STUDENT}", json={"section": "bscs-6a"})
    assert moved.json()["section"] == "BSCS-6A"
    outsider = await api(PROF2, "PUT", f"/{course['id']}/enroll/{STUDENT}", json={"section": "BSSE-6A"})
    assert outsider.status_code == 403


@pytest.mark.asyncio
async def test_roster_file_and_gradebook_carry_the_class(api):
    cid = (await api(ADMIN, "POST", "", json=_json(section=COMBINED))).json()["id"]
    roster = (f"email,role,section\nstudent{STUDENT}@uni.edu.pk,student,BSSE-6A\n"
              f"student{STUDENT2}@uni.edu.pk,student,\n")
    result = (await api(PROF1, "POST", f"/{cid}/enroll/csv",
                        files={"file": ("r.csv", roster, "text/csv")})).json()
    assert result["created"] == 1
    assert "Choose the student's class" in result["errors"][0]["reason"]
    added = await api(PROF1, "POST", f"/{cid}/enroll", json={"user_id": STUDENT2, "section": "BSCS-6A"})
    assert added.status_code == 201

    rows = list(csv.DictReader(io.StringIO((await api(PROF1, "GET", f"/{cid}/gradebook/csv")).text)))
    assert [r["Class"] for r in rows] == ["BSCS-6A", "BSSE-6A"]


@pytest.mark.asyncio
async def test_combining_and_splitting_keeps_students_in_a_valid_class(db, people):
    cid = (await _create(db, section="Section BSCS-6A")).id
    svc = CourseService(db)

    async def act(call):
        db.expire_all()  # each step starts fresh, as a separate request would
        await call
        await db.commit()

    async def update(section):
        await svc.update_course(cid, CourseUpdate(section=section), await db.get(User, ADMIN))

    await act(svc.enroll_user(cid, STUDENT))
    await act(update(COMBINED))
    assert await db.scalar(select(Enrollment.section).where(Enrollment.user_id == STUDENT)) == "BSCS-6A"
    await act(svc.enroll_user(cid, STUDENT2, section="BSSE-6A"))
    with pytest.raises(ValueError, match="1 student in this course"):
        await act(update("Section BSCS-6A"))


# ── Two teachers in one class ────────────────────────

@pytest.mark.asyncio
async def test_co_teacher_can_teach_but_not_change_settings(api):
    course = (await api(ADMIN, "POST", "", json=_json(co_teacher_id=PROF2))).json()
    cid = course["id"]
    assert course["co_teacher_name"] == "professor 3"

    listed = (await api(PROF2, "GET", "")).json()["courses"]
    assert [(c["id"], c["my_role"]) for c in listed] == [(cid, "professor")]
    assert (await api(PROF2, "GET", f"/{cid}")).json()["my_role"] == "professor"
    assert (await api(PROF2, "POST", f"/{cid}/enroll", json={"user_id": STUDENT})).status_code == 201
    assert (await api(PROF2, "GET", f"/{cid}/gradebook/csv")).status_code == 200

    assignment = await api(PROF2, "POST", f"/{cid}/assignments", json={
        "title": "Lab 1", "type": "text", "max_marks": 10, "category": "assignment", "weightage": 5,
        "due_date": "2030-01-01T00:00:00Z",
    })
    assert assignment.status_code == 201, assignment.text
    aid = assignment.json()["id"]
    assert (await api(PROF2, "GET", f"/{cid}/assignments/{aid}")).status_code == 200
    assert (await api(PROF3, "GET", f"/{cid}/assignments/{aid}")).status_code == 403

    assert (await api(PROF2, "PUT", f"/{cid}", json={"quiz_weight": 10, "assignment_weight": 20})).status_code == 403
    assert (await api(PROF2, "DELETE", f"/{cid}")).status_code == 403
    assert (await api(PROF1, "DELETE", f"/{cid}/enroll/{PROF2}")).status_code == 403
    assert (await api(PROF1, "PUT", f"/{cid}", json={"co_teacher_id": PROF3})).status_code == 403

    # The professor dashboard is served by another router but reads the same rule.
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://t") as client:
        await api(PROF2, "GET", "")
        dash = await client.get("/api/v1/users/me/professor-dashboard")
    assert dash.json()["stats"]["active_courses"] == 1


@pytest.mark.asyncio
async def test_admin_can_change_promote_and_remove_the_co_teacher(api):
    cid = (await api(ADMIN, "POST", "", json=_json(co_teacher_id=PROF2))).json()["id"]
    same = await api(ADMIN, "PUT", f"/{cid}", json={"co_teacher_id": PROF1})
    assert same.status_code == 400 and "different person" in same.json()["detail"]

    changed = (await api(ADMIN, "PUT", f"/{cid}", json={"co_teacher_id": PROF3})).json()
    assert changed["co_teacher_id"] == PROF3
    assert (await api(PROF2, "GET", f"/{cid}")).status_code == 403

    promoted = (await api(ADMIN, "PUT", f"/{cid}", json={"professor_id": PROF3})).json()
    assert (promoted["professor_id"], promoted["co_teacher_id"]) == (PROF3, None)

    # The edit form always sends both fields: swap the two teachers, then remove the second.
    swapped = (await api(ADMIN, "PUT", f"/{cid}", json={"professor_id": PROF1, "co_teacher_id": PROF3})).json()
    assert (swapped["professor_id"], swapped["co_teacher_id"]) == (PROF1, PROF3)
    assert (await api(ADMIN, "PUT", f"/{cid}", json={"co_teacher_id": None})).json()["co_teacher_id"] is None
    assert (await api(PROF3, "GET", f"/{cid}")).status_code == 403


@pytest.mark.asyncio
async def test_co_teacher_must_be_an_active_professor(db, people):
    with pytest.raises(ValueError, match="must be a professor"):
        await _create(db, co_teacher_id=STUDENT)
    await db.rollback()
    prof = await db.get(User, PROF2)
    prof.is_active = False
    await db.commit()
    with pytest.raises(ValueError, match="inactive"):
        await _create(db, co_teacher_id=PROF2)
    await db.rollback()
    with pytest.raises(ValueError, match="suspended"):
        await _create(db, professor_id=PROF2)


@pytest.mark.asyncio
async def test_co_teacher_account_cannot_be_demoted_mid_course(db, people):
    from fastapi import HTTPException
    await _create(db, co_teacher_id=PROF2)
    with pytest.raises(HTTPException, match="co-teaches"):
        await UserService(db).update_user_role(PROF2, "student")


# ── Same course, separate sections ───────────────────

@pytest.mark.asyncio
async def test_sections_with_different_teachers_open_together_or_not_at_all(api, session_factory):
    good = [_json(section="Section A"), _json(section="Section B", professor_id=PROF2)]
    clash = good + [_json(section="Section b", professor_id=PROF3)]

    failed = await api(ADMIN, "POST", "/bulk", json={"offerings": clash})
    assert failed.status_code == 400 and "already assigned to professor 3" in failed.json()["detail"]
    async with session_factory() as s:
        assert await s.scalar(select(func.count(Course.id))) == 0

    opened = await api(ADMIN, "POST", "/bulk", json={"offerings": good})
    assert opened.status_code == 201
    assert [(c["section"], c["professor_id"]) for c in opened.json()["courses"]] == [
        ("Section A", PROF1), ("Section B", PROF2)]
    assert (await api(PROF1, "POST", "/bulk", json={"offerings": good})).status_code == 403


@pytest.mark.asyncio
async def test_archived_class_cannot_return_over_a_combined_one(db, people):
    old = await _create(db, section="Section BSSE-6A")
    admin = await db.get(User, ADMIN)
    svc = CourseService(db)
    await svc.archive_course(old.id, admin)
    await db.commit()
    await _create(db, section=COMBINED, professor_id=PROF2)
    with pytest.raises(ValueError, match="already assigned"):
        await svc.unarchive_course(old.id, admin)


@pytest.mark.asyncio
async def test_department_names_follow_the_class(api):
    combined = (await api(ADMIN, "POST", "", json=_json(section="Section BSSE-6A + BSCY-6A"))).json()
    assert combined["departments"] == ["Software Engineering", "Cyber Security"]
    plain = (await api(ADMIN, "POST", "", json=_json(section="Section A"))).json()
    assert plain["departments"] == []  # unknown is left empty, never guessed
    assert {"code": "BSSE", "name": "Software Engineering"} in (await api(PROF1, "GET", "/departments")).json()

    await api(ADMIN, "POST", f"/{combined['id']}/enroll", json={"user_id": STUDENT, "section": "BSCY-6A"})
    rows = csv.DictReader(io.StringIO((await api(PROF1, "GET", f"/{combined['id']}/gradebook/csv")).text))
    assert [r["Department"] for r in rows] == ["Cyber Security"]


@pytest.mark.asyncio
async def test_one_code_per_subject_however_it_is_spelled(api):
    async def add(code, title):
        return await api(ADMIN, "POST", "/master", json={"code": code, "title": title})

    assert (await add("PC-405", "Parallel Computing")).status_code == 201
    for spelling in ("PC405", "pc 405", "Pc-405"):
        clash = await add(spelling, "Network Security")
        assert clash.status_code == 400 and "PC-405 already belongs to Parallel Computing" in clash.text
    renamed = await add("PC-999", "parallel  computing")
    assert renamed.status_code == 400 and "PC-405" in renamed.text
    assert (await add("PC-405L", "Parallel Computing Lab")).status_code == 201
    assert (await add("--", "Nothing")).status_code == 400
