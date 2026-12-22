"""ProfessorOS – Assignment & Rubric endpoints (M-02)."""

from typing import Annotated, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, Response
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth_guards import course_role
from app.core.dependencies import get_current_user, require_roles
from app.db.base import get_db
from app.models.user import User
from app.schemas.assignment import (
    AssignmentCreate, AssignmentListResponse, AssignmentResponse, AssignmentUpdate,
    AssignmentTARequest, AssignmentTAResponse,
)
from app.schemas.rubric import RubricCreate, RubricResponse
from app.services.assignment_service import AssignmentService
from app.services.course_service import CourseService
from app.core.proctor_config import is_assignment_proctored
from app.models.exam_attempt import ExamAttempt
from app.models.submission import Submission
from sqlalchemy import select
import json
import re
from datetime import datetime, timezone


_STUDENT_SECRET_KEYS = (
    "teacher_reference_answer",
    "reference_answer",
    "reference_solution",
    "solution_code",
    "hidden_test_cases",
    "answer_key",
    "rubric_guidelines",
    "ground_truth",
    "correct",
    "correct_answer",
    "answer",
    "distractor_rationale",
    "rationale",
)


def _strip_question_secrets(item: dict) -> None:
    for secret in _STUDENT_SECRET_KEYS:
        item.pop(secret, None)
    raw_cases = item.get("test_cases")
    if isinstance(raw_cases, list):
        visible_cases = []
        hidden_count = 0
        for tc in raw_cases:
            if isinstance(tc, dict) and (tc.get("is_hidden") or tc.get("hidden")):
                hidden_count += 1
            else:
                visible_cases.append(tc)
        item["test_cases"] = visible_cases
        item["hidden_test_cases_count"] = hidden_count
    raw_opts = item.get("options")
    if isinstance(raw_opts, list):
        clean_opts = []
        for opt in raw_opts:
            if isinstance(opt, dict):
                clean_opts.append(str(opt.get("text") or opt.get("option") or opt.get("label") or opt).strip())
            else:
                clean_opts.append(str(opt).strip())
        item["options"] = clean_opts
    parts = item.get("parts")
    if isinstance(parts, list):
        for p in parts:
            if isinstance(p, dict):
                _strip_question_secrets(p)


def _sanitize_mcq_description(desc: Optional[str]) -> Optional[str]:
    """Sanitizes assignment description for student visibility, stripping teacher ground truth."""
    if not desc:
        return desc
    stripped = desc.strip()
    if stripped.startswith("{") and stripped.endswith("}"):
        try:
            data = json.loads(stripped)
            if isinstance(data, dict):
                for k in _STUDENT_SECRET_KEYS:
                    data.pop(k, None)
                questions = data.get("questions")
                if isinstance(questions, list):
                    for q in questions:
                        if isinstance(q, dict):
                            _strip_question_secrets(q)
                return json.dumps(data)
        except Exception:
            pass

    sanitized = re.sub(r"<teacher_reference_answer>[\s\S]*?</teacher_reference_answer>", "", desc, flags=re.IGNORECASE)
    sanitized = re.sub(r"(?im)^\s*(?:Answer|Correct|Correct Option)[:\s]+[A-Ea-e\d].*$", "", sanitized)
    return sanitized.strip()

router = APIRouter(tags=["Assignments"])


@router.get("/courses/{course_id}/assignments", response_model=AssignmentListResponse)
async def list_assignments(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
    status: Optional[str] = Query(None),
    page: int = Query(1, ge=1),
    page_size: int = Query(50, ge=1, le=200),
):
    course_svc = CourseService(db)
    try:
        # Verify user has access to this course
        await course_svc.get_course_with_access_check(course_id, user)
        
        svc = AssignmentService(db)
        assignments = await svc.list_assignments(course_id, status)
        role = await course_role(db, course_id, user)
        if role == "ta":
            delegated_ids = await svc.delegated_ta_ids_for_user(course_id, user.id)
            assignments = [a for a in assignments if a.id in delegated_ids]
        elif role == "student":
            assignments = [a for a in assignments if (a.status or "").lower() != "draft"]
        # Apply pagination
        total = len(assignments)
        start = (page - 1) * page_size
        end = start + page_size
        paginated = assignments[start:end]
        items = []
        appeal_counts = {}
        if role != "student" and paginated:
            from app.models.submission import GradeAppeal
            from sqlalchemy import func
            p_ids = [a.id for a in paginated]
            appeal_stmt = (
                select(GradeAppeal.assignment_id, func.count(GradeAppeal.id))
                .where(GradeAppeal.assignment_id.in_(p_ids), GradeAppeal.status == "pending")
                .group_by(GradeAppeal.assignment_id)
            )
            appeal_res = await db.execute(appeal_stmt)
            appeal_counts = dict(appeal_res.all())

        for a in paginated:
            is_proc = is_assignment_proctored(a)
            resp = AssignmentResponse.model_validate(a)
            resp.clo_ids = [c.id for c in a.clos] if a.clos else []
            resp.clo_codes = [c.code for c in a.clos] if a.clos else []
            resp.has_rubric = a.rubric is not None
            resp.is_proctored = is_proc
            resp.pending_appeals_count = appeal_counts.get(a.id, 0)
            if role == "student":
                if is_proc:
                    resp.description = None
                elif resp.description:
                    resp.description = _sanitize_mcq_description(resp.description)
            items.append(resp)
        return AssignmentListResponse(assignments=items, total=total)
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/courses/{course_id}/assignments", response_model=AssignmentResponse, status_code=201)
async def create_assignment(
    course_id: int, body: AssignmentCreate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user, active_only=True)
        
        svc = AssignmentService(db)
        assignment = await svc.create_assignment(course_id, body)
        resp = AssignmentResponse.model_validate(assignment)
        resp.clo_ids = [c.id for c in assignment.clos] if assignment.clos else []
        resp.clo_codes = [c.code for c in assignment.clos] if assignment.clos else []
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


@router.put("/courses/{course_id}/assignments/{aid}", response_model=AssignmentResponse)
async def update_assignment(
    course_id: int, aid: int, body: AssignmentUpdate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user)
        
        svc = AssignmentService(db)
        assignment = await svc.get_assignment(aid)
        # Verify assignment belongs to this course
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        
        assignment = await svc.update_assignment(aid, body)
        resp = AssignmentResponse.model_validate(assignment)
        resp.clo_ids = [c.id for c in assignment.clos] if assignment.clos else []
        resp.clo_codes = [c.code for c in assignment.clos] if assignment.clos else []
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else (404 if str(e).endswith("not found.") else 400)
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/courses/{course_id}/assignments/{aid}/publish", response_model=AssignmentResponse)
async def publish_assignment(
    course_id: int, aid: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user, active_only=True)
        
        svc = AssignmentService(db)
        assignment = await svc.get_assignment(aid)
        # Verify assignment belongs to this course
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        
        assignment = await svc.publish_assignment(aid)
        resp = AssignmentResponse.model_validate(assignment)
        resp.clo_ids = [c.id for c in assignment.clos] if assignment.clos else []
        resp.clo_codes = [c.code for c in assignment.clos] if assignment.clos else []
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else (422 if "options" in str(e).lower() else 400)
        raise HTTPException(status_code=code, detail=str(e))


@router.get("/courses/{course_id}/assignments/{aid}", response_model=AssignmentResponse)
async def get_assignment(
    course_id: int, aid: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    try:
        svc = AssignmentService(db)
        assignment = await svc.verify_assignment_access(aid, user)
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        is_proc = is_assignment_proctored(assignment)
        resp = AssignmentResponse.model_validate(assignment)
        resp.clo_ids = [c.id for c in assignment.clos] if assignment.clos else []
        resp.clo_codes = [c.code for c in assignment.clos] if assignment.clos else []
        resp.has_rubric = assignment.rubric is not None
        resp.is_proctored = is_proc
        role = await course_role(db, course_id, user)
        resp.my_role = role
        resp.course_archived = bool(assignment.course and assignment.course.is_archived)
        if role == "student":
            if is_proc:
                att_res = await db.execute(
                    select(ExamAttempt).where(
                        ExamAttempt.assignment_id == aid,
                        ExamAttempt.student_id == user.id,
                        ExamAttempt.submitted_at.is_(None),
                    ).limit(1)
                )
                if not att_res.scalar_one_or_none():
                    resp.description = None
            if resp.description:
                # Only reveal answer keys once the student's submission is graded and results are released
                from app.models.submission import SubmissionStatus
                sub_res = await db.execute(
                    select(Submission).where(
                        Submission.assignment_id == aid,
                        Submission.student_id == user.id,
                    ).order_by(Submission.submitted_at.desc(), Submission.id.desc()).limit(1)
                )
                latest_sub = sub_res.scalars().first()
                is_graded = latest_sub is not None and latest_sub.status == SubmissionStatus.GRADED.value
                show_answers = is_graded and bool(getattr(assignment, "show_results_after", True))
                if show_answers and latest_sub.graded_by_id is None:
                    # Marked automatically on submit: hold the key while classmates can still answer.
                    deadline = assignment.deadline
                    if deadline and deadline.tzinfo is None:
                        deadline = deadline.replace(tzinfo=timezone.utc)
                    show_answers = assignment.status == "closed" or bool(
                        deadline and not assignment.allow_late and datetime.now(timezone.utc) > deadline
                    )
                if not show_answers:
                    resp.description = _sanitize_mcq_description(resp.description)
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.get("/courses/{course_id}/assignments/{aid}/tas", response_model=list[AssignmentTAResponse])
async def list_assignment_tas(
    course_id: int,
    aid: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        await course_svc.verify_course_management_access(course_id, user)
        svc = AssignmentService(db)
        assignment = await svc.get_assignment(aid)
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        return await svc.list_delegated_tas(aid)
    except (ValueError, PermissionError) as e:
        raise HTTPException(status_code=403 if isinstance(e, PermissionError) else 404, detail=str(e))


@router.post("/courses/{course_id}/assignments/{aid}/tas", response_model=AssignmentTAResponse, status_code=201)
async def assign_ta_to_assignment(
    course_id: int,
    aid: int,
    body: AssignmentTARequest,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        await course_svc.verify_course_management_access(course_id, user)
        svc = AssignmentService(db)
        assignment = await svc.get_assignment(aid)
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        return await svc.delegate_ta(aid, body.user_id)
    except (ValueError, PermissionError) as e:
        raise HTTPException(status_code=403 if isinstance(e, PermissionError) else 400, detail=str(e))


@router.delete("/courses/{course_id}/assignments/{aid}/tas/{ta_user_id}")
async def remove_ta_from_assignment(
    course_id: int,
    aid: int,
    ta_user_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        await course_svc.verify_course_management_access(course_id, user)
        svc = AssignmentService(db)
        assignment = await svc.get_assignment(aid)
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
        await svc.remove_ta(aid, ta_user_id)
        return {"message": "TA removed from assignment."}
    except (ValueError, PermissionError) as e:
        raise HTTPException(status_code=403 if isinstance(e, PermissionError) else 404, detail=str(e))


# ── Rubric endpoints ─────────────────────────────────

@router.get("/courses/{course_id}/assignments/{aid}/rubric", response_model=RubricResponse)
async def get_rubric(
    course_id: int,
    aid: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = AssignmentService(db)
    try:
        assignment = await svc.verify_assignment_access(aid, user)
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
    except (ValueError, PermissionError) as e:
        raise HTTPException(status_code=403 if isinstance(e, PermissionError) else 404, detail=str(e))
    rubric = await svc.get_rubric(aid)
    if not rubric:
        raise HTTPException(status_code=404, detail="Rubric not found.")
    resp = RubricResponse.model_validate(rubric)
    resp.total_weight = sum(c.weight for c in rubric.criteria)
    return resp


@router.post("/courses/{course_id}/assignments/{aid}/rubric", response_model=RubricResponse, status_code=201)
async def create_rubric(
    course_id: int, aid: int, body: RubricCreate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    svc = AssignmentService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user, active_only=True)

        assignment = await svc.get_assignment(aid)
        # Verify assignment belongs to this course
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
    except (ValueError, PermissionError) as e:
        raise HTTPException(status_code=403 if isinstance(e, PermissionError) else 404, detail=str(e))
    rubric = await svc.create_or_update_rubric(aid, body)
    resp = RubricResponse.model_validate(rubric)
    resp.total_weight = sum(c.weight for c in rubric.criteria)
    return resp


@router.put("/courses/{course_id}/assignments/{aid}/rubric", response_model=RubricResponse)
async def update_rubric(
    course_id: int, aid: int, body: RubricCreate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    svc = AssignmentService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user, active_only=True)

        assignment = await svc.get_assignment(aid)
        # Verify assignment belongs to this course
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")
    except (ValueError, PermissionError) as e:
        raise HTTPException(status_code=403 if isinstance(e, PermissionError) else 404, detail=str(e))
    rubric = await svc.create_or_update_rubric(aid, body)
    resp = RubricResponse.model_validate(rubric)
    resp.total_weight = sum(c.weight for c in rubric.criteria)
    return resp


@router.delete("/courses/{course_id}/assignments/{aid}")
async def delete_assignment(
    course_id: int, aid: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Delete an assignment owned by the course manager."""
    course_svc = CourseService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user)

        svc = AssignmentService(db)
        assignment = await svc.get_assignment(aid)
        # Verify assignment belongs to this course
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")

        sub_chk = await db.execute(
            select(Submission.id).where(Submission.assignment_id == aid).limit(1)
        )
        att_chk = await db.execute(
            select(ExamAttempt.id).where(ExamAttempt.assignment_id == aid).limit(1)
        )
        if sub_chk.first() or att_chk.first():
            raise HTTPException(
                status_code=409,
                detail="Cannot permanently delete an assignment with existing student submissions or exam attempts.",
            )

        await db.delete(assignment)
        await db.commit()
        return {"message": "Assignment deleted."}
    except HTTPException:
        raise
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))
    except Exception as e:
        await db.rollback()
        raise HTTPException(status_code=500, detail="Failed to delete assignment.")


@router.delete("/courses/{course_id}/assignments/{aid}/rubric")
async def delete_rubric(
    course_id: int, aid: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Delete the rubric from an assignment (allows re-creation)."""
    course_svc = CourseService(db)
    svc = AssignmentService(db)
    try:
        # Verify user can manage this course
        await course_svc.verify_course_management_access(course_id, user, active_only=True)

        assignment = await svc.get_assignment(aid)
        # Verify assignment belongs to this course
        if assignment.course_id != course_id:
            raise PermissionError("Assignment not found in this course.")

        if not await svc.delete_rubric(aid):
            raise HTTPException(status_code=404, detail="Rubric not found.")
        return {"message": "Rubric deleted."}
    except HTTPException:
        raise
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        await db.rollback()
        raise HTTPException(status_code=code, detail=str(e))
    except Exception as e:
        await db.rollback()
        raise HTTPException(status_code=500, detail="Failed to delete rubric.")


# ── Rubric aliases (direct assignment ID access) ─────────────

@router.get("/assignments/{aid}/rubric", response_model=RubricResponse)
async def get_assignment_rubric(
    aid: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Retrieve rubric for an assignment directly by assignment ID."""
    svc = AssignmentService(db)
    try:
        await svc.verify_assignment_access(aid, user)
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))

    rubric = await svc.get_rubric(aid)
    if not rubric:
        raise HTTPException(status_code=404, detail="Rubric not found.")
    resp = RubricResponse.model_validate(rubric)
    resp.total_weight = sum(c.weight for c in rubric.criteria)
    return resp


@router.post("/assignments/{aid}/rubric", response_model=RubricResponse, status_code=201)
async def create_or_update_assignment_rubric(
    aid: int,
    body: RubricCreate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Create or update rubric for an assignment directly by assignment ID."""
    svc = AssignmentService(db)
    course_svc = CourseService(db)
    try:
        assignment = await svc.get_assignment(aid)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
    if not assignment:
        raise HTTPException(status_code=404, detail="Assignment not found.")
    try:
        await course_svc.verify_course_management_access(assignment.course_id, user, active_only=True)
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))

    rubric = await svc.create_or_update_rubric(aid, body)
    resp = RubricResponse.model_validate(rubric)
    resp.total_weight = sum(c.weight for c in rubric.criteria)
    return resp


@router.delete("/assignments/{aid}/rubric")
async def delete_assignment_rubric(
    aid: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Delete rubric from an assignment directly by assignment ID."""
    svc = AssignmentService(db)
    course_svc = CourseService(db)
    try:
        assignment = await svc.get_assignment(aid)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
    if not assignment:
        raise HTTPException(status_code=404, detail="Assignment not found.")
    try:
        await course_svc.verify_course_management_access(assignment.course_id, user, active_only=True)
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))

    if not await svc.delete_rubric(aid):
        raise HTTPException(status_code=404, detail="Rubric not found.")
    return {"message": "Rubric deleted."}


@router.get("/courses/{course_id}/assignments/{aid}/export-csv")
async def export_assignment_grades_csv(
    course_id: int,
    aid: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Export all submissions and grades for an assignment as CSV."""
    from sqlalchemy import select
    from app.services.submission_service import SubmissionService
    from app.models.exam_attempt import ExamAttempt
    import csv
    import io

    svc = AssignmentService(db)
    try:
        assignment = await svc.verify_assignment_access(aid, user, staff_only=True)
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
    if assignment.course_id != course_id:
        raise HTTPException(status_code=404, detail="Assignment not found in this course.")

    sub_svc = SubmissionService(db)
    submissions = await sub_svc.list_submissions(aid)

    attempts_res = await db.execute(
        select(ExamAttempt).where(ExamAttempt.assignment_id == aid)
    )
    attempts_map = {a.student_id: a for a in attempts_res.scalars().all()}

    output = io.StringIO()
    writer = csv.writer(output)
    writer.writerow([
        "Student ID", "Student Name", "Email", "Submission Status",
        "Score", "Max Marks", "Percentage", "Submitted At", "Graded At",
        "Graded By", "Tab Switches", "Anti-Cheat Flag", "Flag Reason"
    ])
    for s in submissions:
        student_name = s.student.full_name if s.student else f"Student #{s.student_id}"
        email = s.student.email if s.student else ""
        max_m = float(assignment.max_marks or 100.0)
        pct = round((s.score / max_m * 100.0), 2) if s.score is not None else ""
        grader = s.graded_by.full_name if s.graded_by else ""
        attempt = attempts_map.get(s.student_id)
        switches = attempt.tab_switch_count if attempt else 0
        is_flagged = "FLAGGED" if (attempt and attempt.is_flagged) else "CLEAN"
        flag_reason = attempt.flag_reason if attempt else ""

        from app.core.auth_guards import escape_csv_cell
        writer.writerow([
            s.student_id,
            escape_csv_cell(student_name),
            escape_csv_cell(email),
            escape_csv_cell(s.status),
            s.score if s.score is not None else "",
            max_m, pct,
            s.submitted_at.isoformat() if s.submitted_at else "",
            s.graded_at.isoformat() if s.graded_at else "",
            escape_csv_cell(grader),
            switches,
            is_flagged,
            escape_csv_cell(flag_reason),
        ])

    csv_bytes = output.getvalue().encode("utf-8")
    clean_title = "".join(c if c.isalnum() else "_" for c in assignment.title)[:30]
    return Response(
        content=csv_bytes,
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="{clean_title}_grades.csv"'},
    )

