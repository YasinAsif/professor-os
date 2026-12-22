"""ProfessorOS – Admin user management endpoints (M-01)."""

from typing import Annotated, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, UploadFile, File
from fastapi.responses import Response
from sqlalchemy import select
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.dependencies import get_current_user, require_roles
from app.db.base import get_db
from app.models.user import User
from app.models.course import Course, Enrollment
from app.models.assignment import Assignment
from app.models.submission import Submission
from app.schemas.user import (
    CSVImportResult, ChangePasswordRequest, UserListResponse,
    UserResponse, UserStatusUpdate, UserUpdateRequest, RoleUpdateRequest,
    AdminCreateUserRequest, AdminResetPasswordRequest, UserStatsResponse,
    ApprovalActionRequest,
)
from app.core.security import hash_password, verify_password
from app.services.user_service import UserService
from app.services.student_dashboard_service import build_student_dashboard

router = APIRouter(tags=["Users"])
MAX_USER_CSV_BYTES = 5 * 1024 * 1024


async def _read_upload_with_limit(file: UploadFile, max_bytes: int) -> bytes:
    chunks: list[bytes] = []
    total_bytes = 0
    while True:
        chunk = await file.read(1024 * 1024)
        if not chunk:
            return b"".join(chunks)
        total_bytes += len(chunk)
        if total_bytes > max_bytes:
            raise HTTPException(status_code=413, detail="Uploaded file exceeds its maximum allowed size.")
        chunks.append(chunk)



# ── Current user profile ──────────────────────────────

@router.get("/users/me", response_model=UserResponse)
async def get_me(user: Annotated[User, Depends(get_current_user)]):
    return user


@router.get("/users/me/student-dashboard")
async def get_student_dashboard(
    user: Annotated[User, Depends(require_roles("student", "ta"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    courses_result = await db.execute(
        select(Course)
        .join(Enrollment)
        .where(
            Enrollment.user_id == user.id,
            Enrollment.role == "student",
            Course.is_archived == False,
        )
        .options(selectinload(Course.assignments))
        .order_by(Course.created_at.desc())
    )
    courses = list(courses_result.scalars().unique().all())
    assignments = [assignment for course in courses for assignment in course.assignments]
    assignment_ids = [assignment.id for assignment in assignments]
    submissions = {}
    if assignment_ids:
        submission_result = await db.execute(
            select(Submission)
            .where(
                Submission.student_id == user.id,
                Submission.assignment_id.in_(assignment_ids),
            )
            .order_by(Submission.submitted_at.asc(), Submission.id.asc())
        )
        submissions = {submission.assignment_id: submission for submission in submission_result.scalars().all()}
    return build_student_dashboard(courses, assignments, submissions)


@router.get("/users/me/ta-dashboard")
async def get_ta_dashboard(
    user: Annotated[User, Depends(get_current_user)],  # only returns courses where the user is a TA
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Aggregated TA workload dashboard in one round-trip (avoids client N+1+M fan-out)."""
    from sqlalchemy import func
    from app.models.assignment import Assignment, assignment_ta_table
    from app.models.submission import SubmissionStatus

    courses_result = await db.execute(
        select(Course)
        .join(Enrollment)
        .where(
            Enrollment.user_id == user.id,
            Enrollment.role == "ta",
            Course.is_archived == False,
        )
        .order_by(Course.created_at.desc())
    )
    courses = list(courses_result.scalars().unique().all())
    course_ids = [c.id for c in courses]
    course_map = {c.id: c for c in courses}

    delegated_aids: set[int] = set()
    if course_ids:
        del_res = await db.execute(
            select(assignment_ta_table.c.assignment_id)
            .join(Assignment, Assignment.id == assignment_ta_table.c.assignment_id)
            .where(
                assignment_ta_table.c.user_id == user.id,
                Assignment.course_id.in_(course_ids),
            )
        )
        delegated_aids = {row[0] for row in del_res.all()}

    published_assignments = []
    if delegated_aids and course_ids:
        a_res = await db.execute(
            select(Assignment).where(
                Assignment.id.in_(delegated_aids),
                Assignment.course_id.in_(course_ids),
            )
        )
        published_assignments = [
            a
            for a in a_res.scalars().all()
            if str(getattr(a.status, "value", a.status) or "").lower() == "published"
        ]
    aid_list = [a.id for a in published_assignments]

    pending_counts: dict[int, int] = {}
    total_counts: dict[int, int] = {}
    if aid_list:
        counts_res = await db.execute(
            select(Submission.assignment_id, Submission.status, func.count(Submission.id))
            .where(Submission.assignment_id.in_(aid_list))
            .group_by(Submission.assignment_id, Submission.status)
        )
        for aid_row, status_val, cnt in counts_res.all():
            c_int = int(cnt or 0)
            total_counts[aid_row] = total_counts.get(aid_row, 0) + c_int
            if str(getattr(status_val, "value", status_val) or "").lower() == SubmissionStatus.PENDING.value:
                pending_counts[aid_row] = pending_counts.get(aid_row, 0) + c_int

    pending_assignments = []
    for a in published_assignments:
        p_cnt = pending_counts.get(a.id, 0)
        if p_cnt > 0:
            c = course_map.get(a.course_id)
            pending_assignments.append({
                "course_id": a.course_id,
                "course_title": c.title if c else "Course",
                "course_code": c.code if c else "",
                "assignment_id": a.id,
                "assignment_title": a.title,
                "pending_count": p_cnt,
                "total_count": total_counts.get(a.id, 0),
                "deadline": a.deadline.isoformat() if a.deadline else None,
            })

    total_pending = sum(item["pending_count"] for item in pending_assignments)
    return {
        "courses": [
            {
                "id": c.id,
                "title": c.title,
                "code": c.code,
                "semester": c.semester,
                "section": getattr(c, "section", None),
            }
            for c in courses
        ],
        "pending_assignments": pending_assignments,
        "stats": {
            "total_courses": len(courses),
            "pending_submissions": total_pending,
            "assignments_with_pending": len(pending_assignments),
        },
    }


@router.get("/users/me/professor-dashboard")
async def get_professor_dashboard(
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Aggregated cross-course Command Center readout for professors and admins."""
    from sqlalchemy import func
    from app.models.assignment import Assignment
    from app.models.exam_attempt import ExamAttempt
    from app.models.submission import GradeAppeal, SubmissionStatus

    role = getattr(user.role, "value", user.role)
    course_stmt = select(Course).where(Course.is_archived == False)
    if str(role).lower() == "professor":
        from app.models.course import CO_TEACHER
        course_stmt = course_stmt.where(
            (Course.professor_id == user.id)
            | Course.enrollments.any((Enrollment.user_id == user.id) & (Enrollment.role == CO_TEACHER))
        )
    courses_res = await db.execute(course_stmt.order_by(Course.created_at.desc()))
    courses = list(courses_res.scalars().unique().all())
    course_ids = [c.id for c in courses]
    course_map = {c.id: c for c in courses}

    assignments: list[Assignment] = []
    if course_ids:
        a_res = await db.execute(
            select(Assignment).where(Assignment.course_id.in_(course_ids))
        )
        assignments = list(a_res.scalars().all())
    aid_list = [a.id for a in assignments]

    pending_counts: dict[int, int] = {}
    total_sub_counts: dict[int, int] = {}
    appeal_counts: dict[int, int] = {}
    flagged_counts: dict[int, int] = {}
    live_counts: dict[int, int] = {}

    if aid_list:
        sub_res = await db.execute(
            select(Submission.assignment_id, Submission.status, func.count(Submission.id))
            .where(Submission.assignment_id.in_(aid_list))
            .group_by(Submission.assignment_id, Submission.status)
        )
        for aid_row, status_val, cnt in sub_res.all():
            c_int = int(cnt or 0)
            total_sub_counts[aid_row] = total_sub_counts.get(aid_row, 0) + c_int
            if str(getattr(status_val, "value", status_val) or "").lower() == SubmissionStatus.PENDING.value:
                pending_counts[aid_row] = pending_counts.get(aid_row, 0) + c_int

        app_res = await db.execute(
            select(GradeAppeal.assignment_id, func.count(GradeAppeal.id))
            .where(GradeAppeal.assignment_id.in_(aid_list), GradeAppeal.status == "pending")
            .group_by(GradeAppeal.assignment_id)
        )
        for aid_row, cnt in app_res.all():
            appeal_counts[aid_row] = int(cnt or 0)

        att_res = await db.execute(
            select(
                ExamAttempt.assignment_id,
                ExamAttempt.is_flagged,
                ExamAttempt.decision,
                ExamAttempt.submitted_at,
            ).where(ExamAttempt.assignment_id.in_(aid_list))
        )
        for aid_row, is_flagged, decision, submitted_at in att_res.all():
            if is_flagged and decision is None:
                flagged_counts[aid_row] = flagged_counts.get(aid_row, 0) + 1
            if submitted_at is None:
                live_counts[aid_row] = live_counts.get(aid_row, 0) + 1

    def _base_item(a: Assignment) -> dict:
        c = course_map.get(a.course_id)
        return {
            "course_id": a.course_id,
            "course_code": c.code if c else "",
            "course_title": c.title if c else "Course",
            "assignment_id": a.id,
            "assignment_title": a.title,
            "deadline": a.deadline.isoformat() if a.deadline else None,
        }

    grading_queue = sorted(
        [
            {
                **_base_item(a),
                "pending_count": pending_counts[a.id],
                "total_submissions": total_sub_counts.get(a.id, 0),
            }
            for a in assignments
            if pending_counts.get(a.id, 0) > 0
        ],
        key=lambda item: (-item["pending_count"], item["assignment_id"]),
    )[:6]

    pending_appeals_queue = sorted(
        [
            {
                **_base_item(a),
                "pending_appeals": appeal_counts[a.id],
            }
            for a in assignments
            if appeal_counts.get(a.id, 0) > 0
        ],
        key=lambda item: (-item["pending_appeals"], item["assignment_id"]),
    )[:5]

    flagged_exams_queue = sorted(
        [
            {
                **_base_item(a),
                "flagged_count": flagged_counts.get(a.id, 0),
                "active_count": live_counts.get(a.id, 0),
            }
            for a in assignments
            if flagged_counts.get(a.id, 0) > 0 or live_counts.get(a.id, 0) > 0
        ],
        key=lambda item: (-item["flagged_count"], -item["active_count"], item["assignment_id"]),
    )[:5]

    return {
        "stats": {
            "active_courses": len(courses),
            "pending_submissions": sum(pending_counts.values()),
            "pending_appeals": sum(appeal_counts.values()),
            "flagged_attempts": sum(flagged_counts.values()),
            "live_exams": sum(live_counts.values()),
        },
        "grading_queue": grading_queue,
        "pending_appeals_queue": pending_appeals_queue,
        "flagged_exams_queue": flagged_exams_queue,
    }


@router.put("/users/me", response_model=UserResponse)
async def update_me(
    body: UserUpdateRequest,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    if body.full_name:
        user.full_name = body.full_name
    await db.flush()
    return user




import asyncio

@router.put("/users/me/password")
async def change_password(
    body: ChangePasswordRequest,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    from app.api.v1.auth import _validate_password_strength
    from app.services.auth_service import AuthService

    _validate_password_strength(body.new_password)
    if not await asyncio.to_thread(verify_password, body.old_password, user.hashed_password):
        raise HTTPException(status_code=400, detail="Current password is incorrect.")
    user.hashed_password = hash_password(body.new_password)
    await db.flush()
    await AuthService(db).revoke_all_sessions(user.id)
    return {"message": "Password changed successfully."}


@router.delete("/users/me/sessions")
async def sign_out_all(
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    from app.services.auth_service import AuthService
    svc = AuthService(db)
    await svc.revoke_all_sessions(user.id)
    return {"message": "Signed out from all devices."}


# ── Admin endpoints ───────────────────────────────────

@router.get("/admin/users", response_model=UserListResponse)
async def list_users(
    user: Annotated[User, Depends(require_roles("admin", "professor"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    page: int = Query(1, ge=1),
    page_size: int = Query(20, ge=1, le=100),
    role: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
):
    caller_role = getattr(user.role, "value", user.role)
    if caller_role == "professor":
        role = "professor"

    svc = UserService(db)
    users, total = await svc.list_users(page, page_size, role, search)
    return UserListResponse(
        users=[UserResponse.model_validate(u) for u in users],
        total=total, page=page, page_size=page_size,
    )


@router.post("/admin/users/import", response_model=CSVImportResult)
async def import_users_csv(
    user: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    file: UploadFile = File(...),
):
    if not (file.filename or '').lower().endswith('.csv'):
        raise HTTPException(status_code=400, detail='Only .csv files are supported.')
    content = await _read_upload_with_limit(file, MAX_USER_CSV_BYTES)
    svc = UserService(db)
    return await svc.import_csv(content, admin_id=user.id)


@router.patch("/admin/users/{user_id}/status", response_model=UserResponse)
async def update_user_status(
    user_id: int,
    body: UserStatusUpdate,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    if user_id == admin.id and not body.is_active:
        raise HTTPException(status_code=400, detail="Administrators cannot suspend their own account.")
    svc = UserService(db)
    try:
        updated = await svc.update_status(user_id, body.is_active)
        return updated
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))


@router.delete("/admin/users/{user_id}")
async def delete_user(
    user_id: int,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    if user_id == admin.id:
        raise HTTPException(status_code=400, detail="Administrators cannot delete their own account.")
    svc = UserService(db)
    try:
        await svc.delete_user(user_id)
        return {"message": "User deleted."}
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))


@router.post("/admin/users", response_model=UserResponse, status_code=201)
async def create_user(
    body: AdminCreateUserRequest,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = UserService(db)
    try:
        user = await svc.create_user_by_admin(
            email=body.email,
            full_name=body.full_name,
            role=body.role,
            password=body.password,
        )
        return user
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


@router.get("/admin/users/stats", response_model=UserStatsResponse)
async def get_user_stats(
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = UserService(db)
    return await svc.get_user_stats()


@router.get("/admin/users/export")
async def export_users(
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    role: Optional[str] = Query(None),
    search: Optional[str] = Query(None),
):
    svc = UserService(db)
    csv_data = await svc.export_users_csv(role_filter=role, search=search)
    return Response(
        content=csv_data,
        media_type="text/csv",
        headers={"Content-Disposition": 'attachment; filename="users_export.csv"'},
    )


@router.patch("/admin/users/{user_id}/role", response_model=UserResponse)
async def update_user_role(
    user_id: int,
    body: RoleUpdateRequest,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    if user_id == admin.id and body.role != "admin":
        raise HTTPException(status_code=400, detail="Administrators cannot demote their own role.")
    svc = UserService(db)
    try:
        return await svc.update_user_role(user_id, body.role)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


@router.post("/admin/users/{user_id}/reset-password")
async def admin_reset_password(
    user_id: int,
    body: AdminResetPasswordRequest,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = UserService(db)
    try:
        await svc.admin_reset_password(user_id, body.new_password)
        return {"message": "Password reset successfully."}
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))


# ── Pending Approval endpoints ────────────────────────

@router.get("/admin/users/pending", response_model=list[UserResponse])
async def list_pending_users(
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = UserService(db)
    return await svc.list_pending_users()


@router.patch("/admin/users/{user_id}/approve", response_model=UserResponse)
async def approve_user(
    user_id: int,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = UserService(db)
    try:
        return await svc.approve_user(user_id)
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


@router.patch("/admin/users/{user_id}/reject")
async def reject_user(
    user_id: int,
    admin: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    body: ApprovalActionRequest | None = None,
):
    svc = UserService(db)
    try:
        await svc.reject_user(user_id, body.reason if body else None)
        return {"message": "User registration rejected and removed."}
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
