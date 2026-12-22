from app.schemas.analytics import StudentCourseGradeSummary
"""ProfessorOS – Course endpoints (M-02)."""

import asyncio
from typing import Annotated, Optional

from fastapi import APIRouter, Depends, HTTPException, Query, UploadFile, File, Response
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config.llm_config import get_llm_client, LLMPipeline
from app.core.dependencies import get_current_user, require_roles
from app.db.base import get_db
from app.models.course import DEPARTMENTS, class_department
from app.models.user import User
from app.schemas.course import (
    MasterCourseCreate,
    CLOCreate, CLOResponse, CourseCreate, CourseListResponse, CourseResponse,
    MasterCourseResponse,
    CourseUpdate, EnrollRequest, EnrollmentResponse, CourseJoinRequest,
    CourseBulkCreate, EnrollmentSectionUpdate,
    CourseChatRequest, CourseChatResponse, SourceReference,
)
from app.services.course_service import ClassChoiceNeeded, CourseService
from app.services.document_ingestion import DoclingPipeline
from app.services.intent_router import LocalIntentRouter, get_intent_router

router = APIRouter(prefix="/courses", tags=["Courses"])
MAX_ROSTER_CSV_BYTES = 5 * 1024 * 1024


async def _read_upload_with_limit(file: UploadFile, max_bytes: int) -> bytes:
    """Read an upload in bounded chunks so malformed CSVs cannot exhaust memory."""
    chunks = []
    total_bytes = 0
    while True:
        chunk = await file.read(1024 * 1024)
        if not chunk:
            return b"".join(chunks)
        total_bytes += len(chunk)
        if total_bytes > max_bytes:
            raise HTTPException(status_code=413, detail="Uploaded file exceeds its maximum allowed size.")
        chunks.append(chunk)


@router.get("", response_model=CourseListResponse)
async def list_courses(
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    courses, enr_counts, assign_counts = await svc.list_courses_with_counts(user)
    from sqlalchemy import select
    from app.models.course import CO_TEACHER, Enrollment
    account_role = getattr(user.role, "value", user.role)
    enrolled = await db.execute(
        select(Enrollment.course_id, Enrollment.role).where(Enrollment.user_id == user.id)
    )
    enrolled_as = dict(enrolled.all())
    items = []
    for c in courses:
        resp = CourseResponse.model_validate(c)
        if account_role == "admin":
            resp.my_role = "admin"
        elif c.professor_id == user.id:
            resp.my_role = "professor"
        else:
            role = enrolled_as.get(c.id)
            resp.my_role = "professor" if role == CO_TEACHER else role
        resp.professor_name = c.professor.full_name if c.professor else None
        resp.enrollment_count = enr_counts.get(c.id, 0)
        resp.assignment_count = assign_counts.get(c.id, 0)
        items.append(resp)
    return CourseListResponse(courses=items, total=len(items))


@router.get("/departments")
async def list_departments(user: Annotated[User, Depends(get_current_user)]) -> list[dict[str, str]]:
    """Departments a class can belong to; the code starts the class name, e.g. BSSE-6A."""
    return [{"code": code, "name": name} for code, name in DEPARTMENTS.items()]


@router.get("/master", response_model=list[MasterCourseResponse])
async def list_master_courses(
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    master_courses = await svc.list_master_courses()
    return [MasterCourseResponse.model_validate(mc) for mc in master_courses]


@router.post("/master", response_model=MasterCourseResponse, status_code=201)
async def create_master_course(
    body: MasterCourseCreate,
    user: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Admin only: Add a canonical master course to the university curriculum catalog."""
    svc = CourseService(db)
    from sqlalchemy.exc import IntegrityError
    try:
        mc = await svc.create_master_course(body)
        await db.commit()
        return MasterCourseResponse.model_validate(mc)
    except (ValueError, IntegrityError) as e:
        await db.rollback()
        msg = "Master course with this code or title already exists." if isinstance(e, IntegrityError) else str(e)
        raise HTTPException(status_code=400, detail=msg)


@router.post("", response_model=CourseResponse, status_code=201)
async def create_course(
    body: CourseCreate,
    user: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    if not body.professor_id:
        raise HTTPException(status_code=400, detail="An assigned professor must be selected.")
    svc = CourseService(db)
    try:
        course = await svc.create_course(body, body.professor_id)
        resp = CourseResponse.model_validate(course)
        resp.professor_name = course.professor.full_name if course.professor else None
        return resp
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))
    except ValueError as e:
        raise HTTPException(status_code=400, detail=str(e))


@router.post("/bulk", response_model=CourseListResponse, status_code=201)
async def create_courses_bulk(
    body: CourseBulkCreate,
    user: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Admin only: open several sections at once, each with its own teacher. All or nothing."""
    created = [await create_course(offering, user, db) for offering in body.offerings]
    return CourseListResponse(courses=created, total=len(created))


@router.get("/{course_id}/grades/me", response_model=StudentCourseGradeSummary)
async def get_my_course_grades(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Returns student\'s grade breakdown across Midterm (/20), Final (/50), Internal (/30), and Total (/100)."""
    course_svc = CourseService(db)
    try:
        await course_svc.get_course_with_access_check(course_id, user)
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))

    from sqlalchemy import or_, select
    from app.models.assignment import Assignment
    from app.models.submission import Submission
    from app.services.analytics_service import compute_student_course_grade

    assign_res = await db.execute(
        select(Assignment).where(
            Assignment.course_id == course_id,
            Assignment.status != "draft",
            or_(Assignment.show_results_after.is_(None), Assignment.show_results_after.is_(True)),
        )
    )
    assignments = list(assign_res.scalars().all())
    aids = [a.id for a in assignments]
    submissions = []
    if aids:
        sub_res = await db.execute(
            select(Submission).where(
                Submission.assignment_id.in_(aids),
                Submission.student_id == user.id,
            )
        )
        submissions = list(sub_res.scalars().all())

    grade = compute_student_course_grade(
        assignments, submissions, submitted_ids={s.assignment_id for s in submissions}
    )
    titles = {a.id: a.title for a in assignments}
    return StudentCourseGradeSummary(
        course_id=course_id,
        midterm_score=grade["midterm_score"],
        final_score=grade["final_score"],
        internal_score=grade["internal_score"],
        total_score=grade["total_score"],
        letter_grade=grade["letter_grade"],
        grade_point=grade["grade_point"],
        is_passing=grade["is_passing"],
        midterm_graded=grade["midterm_graded"],
        final_graded=grade["final_graded"],
        graded_weight=grade["graded_weight"],
        current_percentage=grade["current_percentage"],
        replaced_quizzes=[
            {"quiz_title": titles[quiz_id], "extra_title": titles[extra_id]}
            for quiz_id, extra_id in grade["replaced_quizzes"].items()
        ],
    )


@router.get("/{course_id}", response_model=CourseResponse)
async def get_course(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        course = await svc.get_course_with_access_check(course_id, user)
        resp = CourseResponse.model_validate(course)
        resp.professor_name = course.professor.full_name if course.professor else None
        resp.enrollment_count = (
            sum(1 for e in course.enrollments if getattr(e, "role", "student") == "student")
            if course.enrollments
            else 0
        )
        from app.core.auth_guards import course_role
        caller_role = await course_role(db, course_id, user)
        resp.my_role = caller_role
        if course.assignments:
            if caller_role == "student":
                resp.assignment_count = sum(
                    1 for a in course.assignments if getattr(a, "status", None) != "draft"
                )
            else:
                resp.assignment_count = len(course.assignments)
        else:
            resp.assignment_count = 0
        return resp
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))


@router.put("/{course_id}", response_model=CourseResponse)
async def update_course(
    course_id: int, body: CourseUpdate,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        course = await svc.update_course(course_id, body, user)
        resp = CourseResponse.model_validate(course)
        resp.professor_name = course.professor.full_name if course.professor else None
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


@router.delete("/{course_id}")
async def archive_course(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        await svc.archive_course(course_id, user)
        return {"message": "Course archived."}
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/{course_id}/unarchive")
async def unarchive_course(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        await svc.unarchive_course(course_id, user)
        return {"message": "Course unarchived."}
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.delete("/{course_id}/permanent")
async def delete_course_permanently(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Permanently delete a course and its related academic records."""
    svc = CourseService(db)
    try:
        await svc.delete_course(course_id, user)
        return {"message": "Course permanently deleted."}
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


# ── Enrollment ────────────────────────────────────────

@router.get("/{course_id}/enrollments", response_model=list[EnrollmentResponse])
async def list_enrollments(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        # Verify access - only professor owner or admin can list enrollments
        await svc.verify_course_management_access(course_id, user)
        enrollments = await svc.list_enrollments(course_id)
        items = []
        for e in enrollments:
            resp = EnrollmentResponse.model_validate(e)
            resp.user_name = e.user.full_name if e.user else None
            resp.user_email = e.user.email if e.user else None
            items.append(resp)
        return items
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/{course_id}/enroll", response_model=EnrollmentResponse, status_code=201)
async def enroll_user(
    course_id: int, body: EnrollRequest,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        # Verify access - only course professor or admin can enroll users
        await svc.verify_course_management_access(course_id, user, active_only=True)
        user_id = body.user_id
        if user_id is None and body.email:
            from sqlalchemy import select
            lookup = await db.execute(
                select(User).where(User.email == body.email.strip().lower())
            )
            account = lookup.scalar_one_or_none()
            if not account:
                raise ValueError("No user account was found for that email.")
            user_id = account.id
        if user_id is None:
            raise ValueError("Provide a user id or email.")
        account = await db.get(User, user_id)  # held so enrollment.user resolves without a lazy load
        enrollment = await svc.enroll_user(course_id, user_id, body.role, body.section)
        resp = EnrollmentResponse.model_validate(enrollment)
        resp.user_name = enrollment.user.full_name if enrollment.user else None
        resp.user_email = enrollment.user.email if enrollment.user else None
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/join", response_model=EnrollmentResponse, status_code=201)
async def join_course(
    body: CourseJoinRequest,
    user: Annotated[User, Depends(require_roles("student", "ta"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    from app.core.auth_guards import check_join_rate_limit
    check_join_rate_limit(user.id)
    svc = CourseService(db)
    try:
        enrollment = await svc.join_course(user.id, body.join_code, body.section)
        resp = EnrollmentResponse.model_validate(enrollment)
        resp.user_name = user.full_name
        resp.user_email = user.email
        return resp
    except ClassChoiceNeeded as e:
        # The app asks the student for their class and sends the join again.
        raise HTTPException(status_code=409, detail={"message": str(e), "sections": e.sections})
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


@router.delete("/{course_id}/enroll/{uid}")
async def remove_enrollment(
    course_id: int, uid: int,
    user: Annotated[User, Depends(require_roles("professor", "admin", "student", "ta"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    force: bool = Query(False, description="Admin only: remove a student who has graded work."),
):
    svc = CourseService(db)
    role = getattr(user.role, "value", user.role)
    if role in ("student", "ta"):
        if user.id != uid:
            raise HTTPException(status_code=403, detail="Students can only unenroll themselves.")
        from app.models.course import Course
        course = await db.get(Course, course_id)
        if course is not None and course.is_archived:
            raise HTTPException(
                status_code=409,
                detail="This course is archived. It stays in your past courses so you keep your grades.",
            )
        try:
            # Block self-drop once a graded Midterm or Final submission exists
            from app.models.assignment import Assignment
            from app.models.submission import Submission, SubmissionStatus
            exam_res = await db.execute(
                select(Submission.id)
                .join(Assignment, Assignment.id == Submission.assignment_id)
                .where(
                    Assignment.course_id == course_id,
                    Assignment.category.in_(["midterm", "final"]),
                    Submission.student_id == user.id,
                    Submission.status == SubmissionStatus.GRADED.value,
                )
                .limit(1)
            )
            if exam_res.scalar_one_or_none() is not None:
                raise HTTPException(
                    status_code=409,
                    detail="Cannot leave course after Midterm or Final grades have been recorded.",
                )
            await svc.remove_enrollment(course_id, uid)
            return {"message": "You have left the course."}
        except ValueError as e:
            raise HTTPException(status_code=404, detail=str(e))

    try:
        # Verify access - only course professor or admin can remove enrollments
        course = await svc.verify_course_management_access(course_id, user)
        if uid == course.co_teacher_id and role != "admin":
            raise PermissionError("Only administrators can change a course's second teacher.")
        from app.models.assignment import Assignment
        from app.models.submission import Submission, SubmissionStatus
        graded_res = await db.execute(
            select(Submission.id)
            .join(Assignment, Assignment.id == Submission.assignment_id)
            .where(
                Assignment.course_id == course_id,
                Submission.student_id == uid,
                Submission.status == SubmissionStatus.GRADED.value,
            )
            .limit(1)
        )
        if graded_res.scalar_one_or_none() is not None:
            # The student would lose access to recorded grades; only an admin may
            # override, explicitly and on the audit trail.
            if role != "admin" or not force:
                raise HTTPException(
                    status_code=409,
                    detail="This student has graded work in this course. Ask an administrator to remove them.",
                )
            from app.models.user import UserAuditLog
            target = await db.get(User, uid)
            db.add(UserAuditLog(
                admin_id=user.id,
                user_id=uid,
                action=f"course_{course_id}_unenroll_with_grades",
                role=getattr(target.role, "value", target.role) if target else "student",
                email=target.email if target else "",
            ))
        await svc.remove_enrollment(course_id, uid)
        return {"message": "Enrollment removed."}
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.put("/{course_id}/enroll/{uid}", response_model=EnrollmentResponse)
async def set_enrollment_section(
    course_id: int, uid: int, body: EnrollmentSectionUpdate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Move a student to another class of a combined offering."""
    svc = CourseService(db)
    try:
        await svc.verify_course_management_access(course_id, user, active_only=True)
        enrollment = await svc.set_enrollment_section(course_id, uid, body.section)
        resp = EnrollmentResponse.model_validate(enrollment)
        resp.user_name = enrollment.user.full_name if enrollment.user else None
        resp.user_email = enrollment.user.email if enrollment.user else None
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/{course_id}/enroll/csv")
async def enroll_csv(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    file: UploadFile = File(...),
):
    svc = CourseService(db)
    try:
        # Verify access - only course professor or admin can bulk enroll
        await svc.verify_course_management_access(course_id, user, active_only=True)
        if not (file.filename or '').lower().endswith('.csv'):
            raise HTTPException(status_code=400, detail='Only .csv files are supported.')
        content = await _read_upload_with_limit(file, MAX_ROSTER_CSV_BYTES)
        return await svc.import_enrollments_csv(course_id, content)
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


# ── CLOs ──────────────────────────────────────────────

@router.get("/{course_id}/clos", response_model=list[CLOResponse])
async def list_clos(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        # Verify access - only enrolled users or course management can view CLOs
        await svc.get_course_with_access_check(course_id, user)
        clos = await svc.list_clos(course_id)
        return [CLOResponse.model_validate(c) for c in clos]
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/{course_id}/clos", response_model=CLOResponse, status_code=201)
async def create_clo(
    course_id: int, body: CLOCreate,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        # Verify access - only course professor or admin can create CLOs
        await svc.verify_course_management_access(course_id, user, active_only=True)
        clo = await svc.create_clo(course_id, body.code, body.description)
        return CLOResponse.model_validate(clo)
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


@router.delete("/{course_id}/clos/{clo_id}")
async def delete_clo(
    course_id: int, clo_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    svc = CourseService(db)
    try:
        # Verify access - only course professor or admin can delete CLOs
        await svc.verify_course_management_access(course_id, user, active_only=True)
        await svc.delete_clo(course_id, clo_id)
        return {"message": "CLO deleted."}
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 404
        raise HTTPException(status_code=code, detail=str(e))


@router.post("/{course_id}/ta", response_model=EnrollmentResponse, status_code=201)
async def delegate_ta(
    course_id: int, body: EnrollRequest,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Delegate TA role to a user for a course."""
    svc = CourseService(db)
    try:
        # Verify access - only course professor or admin can delegate TA role
        await svc.verify_course_management_access(course_id, user, active_only=True)
        target_user_id = body.user_id
        if target_user_id is None and body.email:
            from sqlalchemy import select
            res = await db.execute(select(User).where(User.email == body.email.strip().lower()))
            found = res.scalar_one_or_none()
            if not found:
                raise ValueError("No user found with that email address.")
            target_user_id = found.id
        if target_user_id is None:
            raise ValueError("Provide either user_id or email to delegate a TA.")
        account = await db.get(User, target_user_id)  # held so enrollment.user resolves without a lazy load
        enrollment = await svc.enroll_user(course_id, target_user_id, role="ta")
        resp = EnrollmentResponse.model_validate(enrollment)
        resp.user_name = enrollment.user.full_name if enrollment.user else None
        resp.user_email = enrollment.user.email if enrollment.user else None
        return resp
    except (ValueError, PermissionError) as e:
        code = 403 if isinstance(e, PermissionError) else 400
        raise HTTPException(status_code=code, detail=str(e))


# ── Course Chat (M-09 RAG) ───────────────────────────

@router.post("/{course_id}/chat", response_model=CourseChatResponse)
async def chat_with_course(
    course_id: int,
    body: CourseChatRequest,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """M-09: AI Teaching Assistant (RAG Chatbot).

    Allows enrolled students, TAs, and professors to ask questions grounded in course materials.
    Uses LocalIntentRouter for fast semantic categorization and Docling/FAISS vector retrieval.
    """
    svc = CourseService(db)
    try:
        course = await svc.get_course_with_access_check(course_id, user)
    except ValueError as e:
        raise HTTPException(status_code=404, detail=str(e))
    except PermissionError as e:
        raise HTTPException(status_code=403, detail=str(e))

    # 1. Local Semantic Intent Routing (< 35ms) and Prompt Injection Guard
    from app.services.document_ingestion import detect_prompt_injection
    injections = detect_prompt_injection(body.message)
    if injections:
        return CourseChatResponse(
            response="[Security Warning]: Adversarial instructions or prompt injection patterns detected in message. Course AI Assistant will not execute override instructions.",
            intent="SECURITY_FLAGGED",
            course_id=course_id,
            sources=[],
        )

    intent_detected = "COURSE_QA"
    try:
        router_svc = get_intent_router()
        routing_res = router_svc.route(body.message)
        intent_detected = routing_res.intent.value
    except Exception:
        pass

    # 2. Vector Semantic Search over course materials
    pipeline = DoclingPipeline(course_id=course_id)
    chunks = await asyncio.to_thread(pipeline.search, body.message, 3)

    sources: list[SourceReference] = []
    context_blocks: list[str] = []
    for c in chunks:
        src = c.get("source_file", "Course Materials")
        txt = c.get("text", "")
        cid = c.get("chunk_id")
        score = c.get("score")
        context_blocks.append(f"--- Document: {src} (Chunk {cid}) ---\n{txt}")
        sources.append(SourceReference(
            source=src,
            chunk_id=cid,
            text=txt[:250] + ("..." if len(txt) > 250 else ""),
            score=round(score, 4) if score is not None else None,
        ))

    context_str = "\n\n".join(context_blocks) if context_blocks else "No specific course materials found for this query."

    # 3. Formulate prompt for LLMPipeline.RAG
    if context_blocks:
        system_prompt = (
            f"You are the authoritative AI Teaching Assistant for the university course '{course.title}' ({course.code}).\n"
            "Your role is to assist students and instructors by explaining concepts accurately, clearly, and pedagogically.\n"
            "Base your explanations primarily on the provided course lecture materials whenever available.\n"
            "If referencing concepts from the documents, clearly indicate the source document.\n"
            "Format responses using clear GitHub-flavored markdown with headers, bullet points, and code blocks where appropriate.\n"
            "Maintain a helpful, scholarly, and encouraging tone."
        )
        user_prompt = (
            f"Relevant Course Materials:\n{context_str}\n\n"
            f"User Question: {body.message}\n\n"
            "Please provide a clear, thorough, and directly helpful response grounded in the course materials above."
        )
    else:
        system_prompt = (
            f"You are the authoritative AI Teaching Assistant for the university course '{course.title}' ({course.code}).\n"
            "Your role is to assist students and instructors by explaining concepts clearly, accurately, and pedagogically.\n"
            "Since no specific lecture slides have been uploaded yet for this course, rely on your authoritative academic knowledge of this subject.\n"
            "Directly address the user's specific request (whether asking for explanations, practice questions, definitions, summaries, or solutions).\n"
            "Format responses using clear GitHub-flavored markdown with headers, bullet points, and code blocks where appropriate.\n"
            "Maintain a helpful, scholarly, and encouraging tone."
        )
        user_prompt = f"User Question: {body.message}"

    messages = [{"role": "system", "content": system_prompt}]
    if body.history:
        for hist_item in body.history[-6:]:
            if hist_item.role in ["user", "assistant"] and hist_item.content.strip():
                messages.append({"role": hist_item.role, "content": hist_item.content.strip()[:1500]})
    messages.append({"role": "user", "content": user_prompt})

    llm = get_llm_client()
    try:
        reply_text = await llm.acomplete(
            pipeline=LLMPipeline.RAG,
            messages=messages,
            temperature=0.2,
        )
    except Exception as e:
        import logging
        logging.getLogger("professor_os.chat").exception("Course chat failed", exc_info=e)
        if chunks:
            top_chunk = chunks[0]
            src_file = top_chunk.get("source_file", "Course Materials")
            reply_text = (
                f"**From Course Materials ({src_file}):**\n\n"
                f"{top_chunk.get('text', '')}\n\n"
                "*(Note: Retrieved directly from course lecture documents.)*"
            )
        else:
            reply_text = (
                f"I am unable to answer right now because no relevant course materials are indexed for this topic in '{course.title}', "
                "and the AI query service is currently unavailable. Please refer to course textbooks or ask your instructor."
            )

    return CourseChatResponse(
        response=reply_text,
        sources=sources,
        session_id=body.session_id,
        intent=intent_detected,
        course_id=course_id,
    )


@router.get("/{course_id}/gradebook/csv")
async def export_course_gradebook_csv(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Export complete semester gradebook for a course as CSV."""
    from sqlalchemy import select
    from app.models.assignment import Assignment
    from app.models.submission import Submission
    from app.services.analytics_service import compute_student_course_grade
    from app.core.auth_guards import escape_csv_cell
    import csv
    import io

    course_svc = CourseService(db)
    try:
        course = await course_svc.verify_course_management_access(course_id, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc
    enrollments = await course_svc.list_enrollments(course_id)
    students = [e for e in enrollments if (getattr(e, "role", "student") == "student")]

    assign_res = await db.execute(
        select(Assignment)
        .where(Assignment.course_id == course_id, Assignment.status != "draft")
        .order_by(Assignment.id.asc())
    )
    assignments = list(assign_res.scalars().all())

    subs_res = await db.execute(
        select(Submission)
        .join(Assignment, Assignment.id == Submission.assignment_id)
        .where(Assignment.course_id == course_id)
    )
    all_subs = list(subs_res.scalars().all())
    sub_map = {
        (s.student_id, s.assignment_id): s.score
        for s in all_subs
        if s.status == "graded" and s.score is not None
    }
    subs_by_student: dict[int, list[Submission]] = {}
    for s in all_subs:
        subs_by_student.setdefault(s.student_id, []).append(s)

    output = io.StringIO()
    writer = csv.writer(output)
    combined = len(course.sections) > 1
    if combined:  # grouped by class so each department's result can be lifted out
        students.sort(key=lambda e: ((e.section or "~").lower(), e.user.full_name if e.user else ""))
    header = ["Student ID", "Student Name", "Email"] + (["Class", "Department"] if combined else [])
    for a in assignments:
        kind = "" if a.counting == "normal" else f", {a.counting}"
        header.append(escape_csv_cell(f"{a.title} (Max {a.max_marks}{kind})"))
    header.extend(["Total Earned", "Total Possible", "Overall Percentage", "Grade So Far (%)", "Letter Grade", "Grade Point"])
    writer.writerow(header)

    for e in students:
        s_user = e.user
        s_name = s_user.full_name if s_user else f"Student #{e.user_id}"
        s_email = s_user.email if s_user else ""
        row = [e.user_id, escape_csv_cell(s_name), escape_csv_cell(s_email)]
        if combined:
            row.extend([
                escape_csv_cell(e.section or "Not set"), class_department(e.section or "") or "-",
            ])
        total_earned = 0.0
        total_possible = 0.0
        for a in assignments:
            score = sub_map.get((e.user_id, a.id))
            row.append("-" if score is None else score)
            if a.counting == "normal":
                total_earned += score or 0.0
                total_possible += float(a.max_marks or 100.0)

        student_subs = subs_by_student.get(e.user_id, [])
        grade = compute_student_course_grade(
            assignments, student_subs, submitted_ids={s.assignment_id for s in student_subs}
        )
        so_far = grade["current_percentage"]
        row.extend([
            round(total_earned, 2), round(total_possible, 2), grade["total_score"],
            "-" if so_far is None else so_far, grade["letter_grade"],
            "-" if so_far is None else f"{grade['grade_point']:.2f}",
        ])
        writer.writerow(row)

    csv_bytes = output.getvalue().encode("utf-8")
    clean_code = "".join(c if c.isalnum() else "_" for c in course.code)
    return Response(
        content=csv_bytes,
        media_type="text/csv",
        headers={"Content-Disposition": f'attachment; filename="Course_{clean_code}_Gradebook.csv"'},
    )

