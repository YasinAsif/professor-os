"""ProfessorOS – Course service (CRUD, enrollment, CLO management)."""

import csv
import io
from typing import List, Optional

from fastapi import HTTPException
from sqlalchemy import func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.course import (
    CLO, CO_TEACHER, Course, Enrollment, MasterCourse, generate_join_code, normalize_semester,
    course_code_key, same_semester, section_parts,
)
from app.db.base import lock_row
from app.models.assignment import assignment_clo_table
from app.models.user import User
from app.schemas.course import CourseCreate, CourseUpdate
from app.services.student_access import can_student_join_course


def _validate_weights(quiz_w: int, assign_w: int) -> None:
    """HEC weightage: Midterm 20 and Final 50 are fixed, so quizzes + assignments must be exactly 30."""
    internal_sum = quiz_w + assign_w
    if internal_sum > 30:
        raise ValueError("Internal assessment weightage cannot exceed 30 marks.")
    total = internal_sum + 20 + 50
    if total != 100:
        raise ValueError(f"Total weightage must equal 100 marks (currently {total}).")


_ENROLLMENT_UNIQUE = {
    "uq_enrollments_course_user": "User already enrolled.",
    "enrollments.course_id": "User already enrolled.",
}
_OFFERING_UNIQUE = {
    "uq_courses_active_offering": "This course section is already assigned for this semester.",
}
_CLO_UNIQUE = {"uq_clos_course_code": "This CLO code already exists in this course."}


_OWNER_ENROLL = "This person already teaches the course."


class ClassChoiceNeeded(ValueError):
    """A combined class was joined without saying which of its classes the student belongs to."""

    def __init__(self, sections: List[str]):
        self.sections = sections
        super().__init__(f"This is a combined class. Choose the student's class: {', '.join(sections)}.")


def _class_of(course: Course, role: str, section: Optional[str]) -> Optional[str]:
    """The student's class within a combined offering, or None when there is nothing to choose."""
    sections = section_parts(course.section)
    if role != "student" or len(sections) < 2:
        return None
    wanted = " ".join(section_parts(section)).lower()
    for name in sections:
        if name.lower() == wanted:
            return name
    raise ClassChoiceNeeded(sections)


def _read_roster(content: bytes) -> csv.DictReader:
    """Open a roster CSV as Excel really saves it: UTF-8, UTF-16 or Windows text; comma,
    semicolon or tab separated; headers in any letter case."""
    if content.startswith((b"\xff\xfe", b"\xfe\xff")):
        text = content.decode("utf-16", errors="replace")
    else:
        try:
            text = content.decode("utf-8-sig")
        except UnicodeDecodeError:
            text = content.decode("cp1252", errors="replace")
    header = text.lstrip().split("\n", 1)[0]
    reader = csv.DictReader(io.StringIO(text.lstrip()), delimiter=max(",;\t", key=header.count))
    reader.fieldnames = [(name or "").strip().lower() for name in reader.fieldnames or []]
    if "email" not in reader.fieldnames:
        raise ValueError("The file needs a header row with an 'email' column.")
    return reader


def _validate_enrollee(user: User, role: str) -> Optional[str]:
    """Return why this account cannot take this course role, or None if it can."""
    if role not in ("student", "ta"):
        return f"Invalid enrollment role: {role}. Must be 'student' or 'ta'."
    if not user.is_active or not user.is_approved:
        return "User is inactive or not approved."
    platform_role = getattr(user.role, "value", user.role)
    if role == "student" and platform_role not in ("student", "ta"):
        return f"Cannot enroll user with platform role '{platform_role}' as student."
    if role == "ta" and platform_role not in ("student", "ta", "professor"):
        return "Invalid user role for TA delegation."
    return None


class CourseService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def _ensure_no_duplicate_offering(
        self,
        master_course_id: Optional[int],
        code: str,
        section: str,
        semester: str,
        professor_id: int,
        exclude_course_id: Optional[int] = None,
    ) -> None:
        """One active offering per course + section + semester (any professor).

        A combined class occupies each of its classes, so "BSCS-6A + BSSE-6A" clashes with a
        separate "BSSE-6A". The master course row is locked because the unique index only
        sees whole section names, not the classes inside a combined one.
        """
        if master_course_id:
            await lock_row(self.db, MasterCourse, master_course_id)
        stmt = select(Course).where(
            same_semester(Course.semester, semester),
            Course.is_archived.isnot(True),
        )
        if master_course_id:
            stmt = stmt.where(Course.master_course_id == master_course_id)
        else:
            stmt = stmt.where(func.lower(Course.code) == code.lower())
        if exclude_course_id is not None:
            stmt = stmt.where(Course.id != exclude_course_id)
        wanted = {name.lower() for name in section_parts(section)}
        for existing in (await self.db.execute(stmt)).scalars():
            taken = [name for name in section_parts(existing.section) if name.lower() in wanted]
            if not taken:
                continue
            if existing.professor_id == professor_id:
                raise ValueError(
                    f"Section {', '.join(taken)} is already assigned to this professor for this course and semester."
                )
            teacher = existing.professor.full_name if existing.professor else "another professor"
            raise ValueError(
                f"Section {', '.join(taken)} is already assigned to {teacher} for this course and semester."
            )

    async def _set_co_teacher(self, course: Course, user_id: Optional[int]) -> None:
        """Make this professor the course's second teacher; None removes the current one."""
        if user_id == course.co_teacher_id:
            return
        if user_id is not None:
            teacher = await self.db.get(User, user_id)
            if not teacher or getattr(teacher.role, "value", teacher.role) != "professor":
                raise ValueError("The second teacher must be a professor.")
            if not teacher.is_active or not teacher.is_approved:
                raise ValueError("The second teacher's account is inactive or not approved.")
            if user_id == course.professor_id:
                raise ValueError("The second teacher must be a different person from the main teacher.")
        if course.co_teacher:
            course.enrollments.remove(course.co_teacher)
        if user_id is not None:
            member = next((e for e in course.enrollments if e.user_id == user_id), None)
            if member:
                member.role = CO_TEACHER
            else:
                course.enrollments.append(Enrollment(user_id=user_id, user=teacher, role=CO_TEACHER))

    @staticmethod
    def _move_students_to_new_sections(course: Course, new_section: str) -> None:
        """Keep each student's class valid when an admin combines or splits an offering."""
        old, new = section_parts(course.section), section_parts(new_section)
        kept = {name.lower(): name for name in new}
        students = [e for e in course.enrollments if e.role == "student"]
        if len(old) > 1:
            for name in old:
                count = sum(1 for e in students if (e.section or "").lower() == name.lower())
                if count and name.lower() not in kept:
                    raise ValueError(
                        f"{count} student{'' if count == 1 else 's'} in this course {'belongs' if count == 1 else 'belong'} to {name}. "
                        "Move or remove them before taking that class out."
                    )
        for e in students:
            current = e.section if len(old) > 1 else (old[0] if old else None)
            e.section = kept.get((current or "").lower()) if len(new) > 1 else None

    async def _flush_unique(self, messages: dict[str, str]) -> None:
        """Flush, turning a unique-index violation into a clean error.

        The pre-checks give friendly messages for ordinary mistakes; this catches the
        request that raced past them. `messages` maps text found in the database error
        (index name, or SQLite's "table.column") to the message to show.
        """
        try:
            await self.db.flush()
        except IntegrityError as exc:
            await self.db.rollback()
            detail = str(exc.orig)
            for marker, message in messages.items():
                if marker in detail:
                    raise ValueError(message) from exc
            raise

    async def _flush_enrollment(self) -> None:
        await self._flush_unique(_ENROLLMENT_UNIQUE)

    async def _flush_offering(self) -> None:
        await self._flush_unique(_OFFERING_UNIQUE)

    async def list_master_courses(self) -> List[MasterCourse]:
        result = await self.db.execute(
            select(MasterCourse).order_by(MasterCourse.code.asc())
        )
        return list(result.scalars().all())

    async def _master_course_with_code(self, code: str) -> Optional[MasterCourse]:
        """The catalogue course using this code however it is spelled; an exact match wins."""
        key = course_code_key(code)
        alike = [mc for mc in await self.list_master_courses() if course_code_key(mc.code) == key]
        return min(alike, key=lambda mc: mc.code != code.strip().upper(), default=None)

    async def create_master_course(self, data) -> MasterCourse:
        code_clean = data.code.strip().upper()
        title_clean = " ".join(data.title.split())
        if not course_code_key(code_clean):
            raise ValueError("The course code needs letters or numbers, e.g. CS-301.")
        taken = await self._master_course_with_code(code_clean)
        if taken:
            raise ValueError(
                f"Course code {taken.code} already belongs to {taken.title}. Every subject needs its own code."
            )
        same_title = (await self.db.execute(
            select(MasterCourse).where(func.lower(MasterCourse.title) == title_clean.lower())
        )).scalars().first()
        if same_title:
            raise ValueError(f"{same_title.title} already exists with the code {same_title.code}.")

        mc = MasterCourse(
            code=code_clean,
            title=title_clean,
            department=(data.department or "Computer Science").strip(),
            semester=(data.semester or "").strip() or None,
        )
        self.db.add(mc)
        await self.db.flush()
        return mc

    async def list_courses(self, user: User) -> List[Course]:
        courses, _, _ = await self.list_courses_with_counts(user)
        return courses

    async def list_courses_with_counts(self, user: User):
        options = (
            selectinload(Course.master_course),
            selectinload(Course.professor),
        )
        if user.role == "admin":
            result = await self.db.execute(
                select(Course).options(*options).order_by(Course.created_at.desc())
            )
            courses = list(result.scalars().unique().all())
        elif user.role == "professor":
            result = await self.db.execute(
                select(Course).options(*options)
                .outerjoin(
                    Enrollment,
                    (Enrollment.course_id == Course.id)
                    & (Enrollment.user_id == user.id)
                    & (Enrollment.role.in_(("ta", CO_TEACHER))),
                )
                .where(
                    or_(
                        Course.professor_id == user.id,
                        (Enrollment.id.is_not(None)) & (Course.is_archived.isnot(True)),
                    )
                )
                .order_by(Course.created_at.desc())
            )
            courses = list(result.scalars().unique().all())
        else:
            result = await self.db.execute(
                select(Course).options(*options)
                .join(Enrollment)
                .where(Enrollment.user_id == user.id)  # archived ones are listed as past courses
                .order_by(Course.created_at.desc())
            )
            courses = list(result.scalars().unique().all())

        if not courses:
            return [], {}, {}

        from app.models.assignment import Assignment

        cids = [c.id for c in courses]
        enr_res = await self.db.execute(
            select(Enrollment.course_id, func.count(Enrollment.id))
            .where(Enrollment.course_id.in_(cids), Enrollment.role == "student")
            .group_by(Enrollment.course_id)
        )
        enr_counts = dict(enr_res.all())

        assign_query = select(Assignment.course_id, func.count(Assignment.id)).where(
            Assignment.course_id.in_(cids)
        )
        if getattr(user.role, "value", user.role) == "student":
            assign_query = assign_query.where(Assignment.status != "draft")
        assign_res = await self.db.execute(assign_query.group_by(Assignment.course_id))
        assign_counts = dict(assign_res.all())

        return courses, enr_counts, assign_counts

    async def create_course(self, data: CourseCreate, professor_id: int) -> Course:
        # Validate that professor_id belongs to an approved professor
        professor = await self.db.get(User, professor_id)
        if not professor:
            raise ValueError("Professor not found.")
        if professor.role != "professor":
            raise ValueError("The selected user is not a professor.")
        if not professor.is_approved:
            raise ValueError("The selected professor's account is not yet approved.")
        if professor.is_active is False:
            raise ValueError("The selected professor's account is suspended.")

        # Master course validation
        master_course = None
        if data.master_course_id:
            master_course = await self.db.get(MasterCourse, data.master_course_id)
            if not master_course:
                raise ValueError("Selected master course does not exist.")
        else:
            master_course = await self._master_course_with_code(data.code)
            if master_course is None:
                result = await self.db.execute(
                    select(MasterCourse).where(MasterCourse.title == data.title.strip())
                )
                master_course = result.scalars().first()

        title = master_course.title if master_course else data.title.strip()
        code = master_course.code if master_course else data.code.strip().upper()
        master_course_id = master_course.id if master_course else None
        section = " ".join((data.section or "Section A").strip().split())
        semester = " ".join(data.semester.strip().split())

        await self._ensure_no_duplicate_offering(master_course_id, code, section, semester, professor_id)

        midterm_w = 20
        final_w = 50
        quiz_w = data.quiz_weight
        assign_w = data.assignment_weight
        _validate_weights(quiz_w, assign_w)

        join_code = await self._unused_join_code()
        course = Course(
            join_code=join_code,
            master_course_id=master_course_id,
            section=section,
            title=title,
            code=code,
            semester=semester,
            description=data.description,
            at_risk_threshold=data.at_risk_threshold,
            quiz_weight=quiz_w,
            assignment_weight=assign_w,
            midterm_weight=midterm_w,
            final_weight=final_w,
            professor_id=professor_id,
            enrollments=[],
        )
        course.professor = professor
        with self.db.no_autoflush:  # the course is not in the session yet
            await self._set_co_teacher(course, data.co_teacher_id)
        if master_course:
            course.master_course = master_course
        self.db.add(course)
        await self._flush_offering()
        return course

    async def _unused_join_code(self) -> str:
        """A join code no other course uses (6 hex chars, so clashes are rare but possible)."""
        for _ in range(10):
            code = generate_join_code()
            taken = await self.db.execute(select(Course.id).where(Course.join_code == code))
            if taken.scalar_one_or_none() is None:
                return code
        raise ValueError("Could not generate a unique join code. Please try again.")

    async def get_course(self, course_id: int) -> Course:
        result = await self.db.execute(
            select(Course)
            .options(
                selectinload(Course.master_course),
                selectinload(Course.professor),
                selectinload(Course.enrollments).selectinload(Enrollment.user),
                selectinload(Course.assignments),
            )
            .where(Course.id == course_id)
        )
        course = result.scalar_one_or_none()
        if not course:
            raise ValueError("Course not found.")
        return course

    async def get_course_with_access_check(self, course_id: int, user: User) -> Course:
        """Get course only if user has permission (professor owner, admin, or enrolled student)."""
        course = await self.get_course(course_id)
        
        # Admin can view any course
        if user.role == "admin":
            return course
        
        # Professor can view their own courses or courses they are enrolled in (e.g. TA/co-instructor)
        if user.role == "professor":
            if course.professor_id != user.id and not any(e.user_id == user.id for e in course.enrollments):
                raise PermissionError("No permission to view this course.")
            return course
        
        # Students can view only if enrolled
        if not any(e.user_id == user.id for e in course.enrollments):
            raise PermissionError("No permission to view this course.")
        
        return course

    async def verify_course_management_access(
        self, course_id: int, user: User, *, active_only: bool = False
    ) -> Course:
        """Verify user can manage course (edit enrollments, CLOs, etc.).

        `active_only` also refuses archived courses, for calls that add or change content.
        """
        course = await self.get_course(course_id)

        # Only the course's teachers or an admin can manage
        if user.role != "admin" and (
            user.role != "professor" or user.id not in (course.professor_id, course.co_teacher_id)
        ):
            raise PermissionError("No permission to manage this course.")
        if active_only and course.is_archived:
            raise HTTPException(
                status_code=409, detail="This course is archived. Restore it before making changes."
            )
        return course

    async def update_course(self, course_id: int, data: CourseUpdate, user: User) -> Course:
        course = await self.get_course(course_id)
        if course.professor_id != user.id and user.role != "admin":
            raise PermissionError("No permission to edit this course.")
        update_data = data.model_dump(exclude_unset=True)
        co_teacher_id = update_data.pop("co_teacher_id", course.co_teacher_id)
        if co_teacher_id != course.co_teacher_id and getattr(user.role, "value", user.role) != "admin":
            raise PermissionError("Only administrators can change a course's second teacher.")
        if "professor_id" in update_data:
            new_prof_id = update_data.get("professor_id")
            if new_prof_id is None:
                update_data.pop("professor_id")
            elif new_prof_id != course.professor_id:
                if getattr(user.role, "value", user.role) != "admin":
                    raise PermissionError("Only administrators can reassign a course professor.")
                new_prof = await self.db.get(User, new_prof_id)
                if not new_prof:
                    raise ValueError("Professor not found.")
                if getattr(new_prof.role, "value", new_prof.role) != "professor":
                    raise ValueError("The selected user is not a professor.")
                if not new_prof.is_active or not new_prof.is_approved:
                    raise ValueError("The selected professor account is inactive or not approved.")
                if "co_teacher_id" not in data.model_fields_set and co_teacher_id == new_prof_id:
                    co_teacher_id = None  # promoted from second teacher to main teacher
                course.professor = new_prof
                course.professor_id = new_prof_id
                for member in [e for e in course.enrollments if e.user_id == new_prof_id]:
                    course.enrollments.remove(member)
        await self._set_co_teacher(course, co_teacher_id)
        for key in ("code", "section", "semester"):
            value = update_data.get(key)
            if isinstance(value, str):
                value = " ".join(value.strip().split())
                update_data[key] = value.upper() if key == "code" else value
        # Code, title, section and semester define the offering; only admins restructure it.
        def _changed(key: str) -> bool:
            new, old = update_data.get(key), getattr(course, key) or ""
            if new is None:
                return False
            if key == "semester":
                return normalize_semester(new).lower() != normalize_semester(old).lower()
            return str(new).lower() != str(old).lower()

        structural = {key for key in ("code", "title", "section", "semester") if _changed(key)}
        for key in ("code", "title", "section", "semester"):
            if key in update_data and key not in structural:
                update_data.pop(key)  # unchanged; keep the stored value as is
        if structural:
            if getattr(user.role, "value", user.role) != "admin":
                raise PermissionError(
                    "Only administrators can change a course's code, title, section or semester."
                )
            master = course.master_course
            if master and (
                update_data.get("code", master.code).upper() != master.code.upper()
                or update_data.get("title", master.title) != master.title
            ):
                raise ValueError(
                    "This offering is linked to a master course; its code and title come from the catalog."
                )
            await self._ensure_no_duplicate_offering(
                course.master_course_id,
                update_data.get("code", course.code),
                update_data.get("section", course.section),
                update_data.get("semester", course.semester),
                update_data.get("professor_id") or course.professor_id,
                exclude_course_id=course.id,
            )
            if "section" in structural:
                self._move_students_to_new_sections(course, update_data["section"])
        weight_keys = {"quiz_weight", "assignment_weight", "midterm_weight", "final_weight"}
        if weight_keys & set(update_data.keys()):
            q = update_data.get("quiz_weight", course.quiz_weight)
            a = update_data.get("assignment_weight", course.assignment_weight)
            _validate_weights(q, a)
            from app.services.assignment_service import internal_weight_used
            for label, new, old, quizzes in (
                ("Quizzes", q, course.quiz_weight, True),
                ("Assignments and projects", a, course.assignment_weight, False),
            ):
                used = internal_weight_used(course.assignments, quizzes=quizzes)
                if new < old and new < used - 0.01:
                    raise ValueError(
                        f"{label} already use {used:g} marks in this course, so their share cannot drop to {new:g}."
                    )
            update_data["midterm_weight"] = 20
            update_data["final_weight"] = 50
        for key, value in update_data.items():
            setattr(course, key, value)
        await self._flush_offering()
        return course

    async def archive_course(self, course_id: int, user: User) -> Course:
        course = await self.get_course(course_id)
        if course.professor_id != user.id and user.role != "admin":
            raise PermissionError("No permission to archive this course.")
        course.is_archived = True
        await self.db.flush()
        return course

    async def unarchive_course(self, course_id: int, user: User) -> Course:
        course = await self.get_course(course_id)
        if course.professor_id != user.id and getattr(user.role, "value", user.role) != "admin":
            raise PermissionError("No permission to unarchive this course.")
        if course.is_archived:
            # Another active offering may have taken this section while it was archived.
            await self._ensure_no_duplicate_offering(
                course.master_course_id, course.code, course.section, course.semester,
                course.professor_id, exclude_course_id=course.id,
            )
        course.is_archived = False
        await self._flush_offering()
        return course

    async def delete_course(self, course_id: int, user: User) -> None:
        from app.models.assignment import Assignment
        from app.models.exam_attempt import ExamAttempt

        course = await self.get_course(course_id)
        if course.professor_id != user.id and user.role != "admin":
            raise PermissionError("No permission to delete this course.")

        from app.models.submission import Submission

        # Deleting cascades to submissions and grades, so refuse once any student work exists.
        att_res = await self.db.execute(
            select(ExamAttempt.id)
            .join(Assignment, Assignment.id == ExamAttempt.assignment_id)
            .where(Assignment.course_id == course_id)
            .limit(1)
        )
        sub_res = await self.db.execute(
            select(Submission.id)
            .join(Assignment, Assignment.id == Submission.assignment_id)
            .where(Assignment.course_id == course_id)
            .limit(1)
        )
        if att_res.first() or sub_res.first():
            raise HTTPException(
                status_code=409,
                detail="Cannot permanently delete course with existing student exam attempts or academic submissions. Archive the course instead.",
            )

        await self.db.delete(course)
        await self.db.flush()

        # Delete orphan files (uploads, FAISS index)
        import shutil, os
        from app.config.settings import get_settings
        st_root = get_settings().STORAGE_ROOT
        course_upload_dir = os.path.join(st_root, "uploads", f"course_{course_id}")
        course_rag_dir = os.path.join(st_root, "rag", f"course_{course_id}")
        if os.path.exists(course_upload_dir):
            shutil.rmtree(course_upload_dir, ignore_errors=True)
        if os.path.exists(course_rag_dir):
            shutil.rmtree(course_rag_dir, ignore_errors=True)

    async def _ensure_no_other_section_enrollment(self, course: Course, user_id: int) -> None:
        """Prevent a student from enrolling in multiple sections of the same course in one semester."""
        stmt = (
            select(Enrollment.id)
            .join(Course, Course.id == Enrollment.course_id)
            .where(
                Enrollment.user_id == user_id,
                Enrollment.role == "student",
                Course.id != course.id,
                Course.is_archived.isnot(True),
                same_semester(Course.semester, course.semester or ""),
            )
        )
        if course.master_course_id is not None:
            stmt = stmt.where(Course.master_course_id == course.master_course_id)
        else:
            stmt = stmt.where(func.lower(Course.code) == (course.code or "").strip().lower())

        conflict_res = await self.db.execute(stmt.limit(1))
        if conflict_res.scalar_one_or_none() is not None:
            raise ValueError("Student is already enrolled in another section of this course for this semester.")

    async def enroll_user(self, course_id: int, user_id: int, role: str = "student",
                          section: Optional[str] = None) -> Enrollment:
        user = await self.db.get(User, user_id)
        if not user:
            raise ValueError("User not found.")
        reason = _validate_enrollee(user, role)
        if reason:
            raise ValueError(reason)
        result = await self.db.execute(
            select(Enrollment).where(Enrollment.course_id == course_id, Enrollment.user_id == user_id)
        )
        if result.scalar_one_or_none():
            raise ValueError("User already enrolled.")
        course = await self.db.get(Course, course_id)
        if not course:
            raise ValueError("Course not found.")
        if course.professor_id == user_id:
            raise ValueError(_OWNER_ENROLL)
        class_name = _class_of(course, role, section)
        if role == "student":
            await lock_row(self.db, User, user_id)
            await self._ensure_no_other_section_enrollment(course, user_id)
        enrollment = Enrollment(course_id=course_id, user_id=user_id, role=role, section=class_name)
        self.db.add(enrollment)
        await self._flush_enrollment()
        return enrollment

    async def remove_enrollment(self, course_id: int, user_id: int) -> None:
        result = await self.db.execute(
            select(Enrollment).where(Enrollment.course_id == course_id, Enrollment.user_id == user_id)
        )
        enrollment = result.scalar_one_or_none()
        if not enrollment:
            raise ValueError("Enrollment not found.")
        await self.db.delete(enrollment)
        await self.db.flush()

    async def set_enrollment_section(self, course_id: int, user_id: int, section: str) -> Enrollment:
        """Move a student to another class of the same combined offering."""
        course = await self.get_course(course_id)
        enrollment = next(
            (e for e in course.enrollments if e.user_id == user_id and e.role == "student"), None
        )
        if not enrollment:
            raise ValueError("Student not found in this course.")
        if len(section_parts(course.section)) < 2:
            raise ValueError("This course has only one class.")
        enrollment.section = _class_of(course, "student", section)
        await self.db.flush()
        return enrollment

    async def import_enrollments_csv(self, course_id: int, file_content: bytes) -> dict:
        created = 0
        errors = []
        rows = list(enumerate(_read_roster(file_content), start=2))
        if not rows:
            raise ValueError("The file has no students in it.")
        normalized = []
        emails = set()
        for row_num, row in rows:
            email = (row.get("email") or "").strip().lower()
            role = (row.get("role") or "student").strip().lower()
            if not email:
                errors.append({"row": row_num, "email": "", "reason": "Email required."})
                continue
            if role not in ("student", "ta"):
                errors.append({"row": row_num, "email": email, "reason": "Invalid enrollment role."})
                continue
            normalized.append((row_num, email, role, row.get("section")))
            emails.add(email)

        users_by_email = {}
        if emails:
            result = await self.db.execute(select(User).where(User.email.in_(emails)))
            users_by_email = {user.email: user for user in result.scalars().all()}

        user_ids = [user.id for user in users_by_email.values()]
        enrolled_ids = set()
        if user_ids:
            result = await self.db.execute(
                select(Enrollment.user_id).where(
                    Enrollment.course_id == course_id,
                    Enrollment.user_id.in_(user_ids),
                )
            )
            enrolled_ids = {row[0] for row in result.all()}

        course = await self.db.get(Course, course_id)
        seen_ids = set(enrolled_ids)
        for row_num, email, role, section in normalized:
            user = users_by_email.get(email)
            if not user:
                errors.append({"row": row_num, "email": email, "reason": "User not found."})
                continue
            reason = _validate_enrollee(user, role)
            if reason:
                errors.append({"row": row_num, "email": email, "reason": reason})
                continue
            if course is not None and course.professor_id == user.id:
                errors.append({"row": row_num, "email": email, "reason": _OWNER_ENROLL})
                continue
            if user.id in seen_ids:
                errors.append({"row": row_num, "email": email, "reason": "Already enrolled."})
                continue
            class_name = None
            if role == "student" and course is not None:
                try:
                    class_name = _class_of(course, role, section)
                    await lock_row(self.db, User, user.id)
                    await self._ensure_no_other_section_enrollment(course, user.id)
                except ValueError as sec_err:
                    errors.append({"row": row_num, "email": email, "reason": str(sec_err)})
                    continue
            self.db.add(Enrollment(course_id=course_id, user_id=user.id, role=role, section=class_name))
            seen_ids.add(user.id)
            created += 1
        await self._flush_enrollment()
        await self.db.commit()
        return {"created": created, "errors": errors}

    async def list_enrollments(self, course_id: int) -> List[Enrollment]:
        result = await self.db.execute(
            select(Enrollment)
            .options(selectinload(Enrollment.user))
            .where(Enrollment.course_id == course_id)
        )
        return list(result.scalars().all())

    async def list_clos(self, course_id: int) -> List[CLO]:
        result = await self.db.execute(select(CLO).where(CLO.course_id == course_id).order_by(CLO.code))
        return list(result.scalars().all())

    async def create_clo(self, course_id: int, code: str, description: str) -> CLO:
        code = code.strip()
        taken = await self.db.execute(
            select(CLO.id).where(CLO.course_id == course_id, func.lower(CLO.code) == code.lower())
        )
        if taken.scalar_one_or_none() is not None:
            raise ValueError(_CLO_UNIQUE["uq_clos_course_code"])
        clo = CLO(course_id=course_id, code=code, description=description)
        self.db.add(clo)
        await self._flush_unique(_CLO_UNIQUE)
        return clo

    async def delete_clo(self, course_id: int, clo_id: int) -> None:
        result = await self.db.execute(
            select(CLO).where(CLO.course_id == course_id, CLO.id == clo_id)
        )
        clo = result.scalar_one_or_none()
        if not clo:
            raise ValueError("CLO not found.")
        linked = await self.db.scalar(
            select(func.count()).select_from(assignment_clo_table)
            .where(assignment_clo_table.c.clo_id == clo_id)
        )
        if linked:
            raise HTTPException(
                status_code=409,
                detail=f"{clo.code} is linked to {linked} assessment{'' if linked == 1 else 's'}. "
                "Link them to another CLO before deleting it.",
            )
        await self.db.delete(clo)
        await self.db.flush()

    async def join_course(self, user_id: int, join_code: str, section: Optional[str] = None) -> Enrollment:
        user = await self.db.get(User, user_id)
        if not user or not can_student_join_course(user):
            raise PermissionError("Only approved active student accounts can join courses.")
        code_clean = join_code.strip().upper()
        result = await self.db.execute(
            select(Course).where(Course.join_code == code_clean, Course.is_archived == False)
        )
        course = result.scalar_one_or_none()
        if not course:
            raise ValueError("Invalid join code or course does not exist.")

        enroll_res = await self.db.execute(
            select(Enrollment).where(Enrollment.course_id == course.id, Enrollment.user_id == user_id)
        )
        if enroll_res.scalar_one_or_none():
            raise ValueError("You are already enrolled in this course.")

        class_name = _class_of(course, "student", section)
        # Joining Section A and Section B at the same moment must not both succeed.
        await lock_row(self.db, User, user_id)
        await self._ensure_no_other_section_enrollment(course, user_id)

        enrollment = Enrollment(course_id=course.id, user_id=user_id, role="student", section=class_name)
        self.db.add(enrollment)
        await self._flush_enrollment()
        return enrollment
