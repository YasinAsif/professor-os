"""ProfessorOS – Course service (CRUD, enrollment, CLO management)."""

import csv
import io
from typing import List, Optional

from sqlalchemy import func, or_, select
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.course import CLO, Course, Enrollment, MasterCourse
from app.models.user import User
from app.schemas.course import CourseCreate, CourseUpdate
from app.services.student_access import can_student_join_course


class CourseService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def list_master_courses(self) -> List[MasterCourse]:
        result = await self.db.execute(
            select(MasterCourse).order_by(MasterCourse.code.asc())
        )
        return list(result.scalars().all())

    async def create_master_course(self, data) -> MasterCourse:
        code_clean = data.code.strip().upper()
        title_clean = data.title.strip()
        existing = await self.db.execute(
            select(MasterCourse).where(
                (MasterCourse.code == code_clean) | (MasterCourse.title == title_clean)
            )
        )
        if existing.scalars().first():
            raise ValueError(f"Master course with code '{code_clean}' or title '{title_clean}' already exists.")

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
                    & (Enrollment.role == "ta"),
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
                .where(
                    Enrollment.user_id == user.id,
                    Course.is_archived.isnot(True),
                )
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

        # Master course validation
        master_course = None
        if data.master_course_id:
            master_course = await self.db.get(MasterCourse, data.master_course_id)
            if not master_course:
                raise ValueError("Selected master course does not exist.")
        else:
            result = await self.db.execute(
                select(MasterCourse).where(
                    (MasterCourse.code == data.code.strip().upper()) |
                    (MasterCourse.title == data.title.strip())
                )
            )
            master_course = result.scalars().first()

        title = master_course.title if master_course else data.title.strip()
        code = master_course.code if master_course else data.code.strip().upper()
        master_course_id = master_course.id if master_course else None
        section = " ".join((data.section or "Section A").strip().split())
        semester = " ".join(data.semester.strip().split())

        # Prevent duplicate section offering in the same semester (regardless of professor),
        # while allowing the same course+section across different semesters.
        if master_course_id:
            dup_stmt = select(Course).where(
                Course.master_course_id == master_course_id,
                func.lower(Course.section) == section.lower(),
                func.lower(Course.semester) == semester.lower(),
                Course.is_archived.isnot(True),
            )
        else:
            dup_stmt = select(Course).where(
                func.lower(Course.code) == code.lower(),
                func.lower(Course.section) == section.lower(),
                func.lower(Course.semester) == semester.lower(),
                Course.is_archived.isnot(True),
            )
        dup_res = await self.db.execute(dup_stmt)
        existing_offering = dup_res.scalars().first()
        if existing_offering:
            if existing_offering.professor_id == professor_id:
                raise ValueError("This course section is already assigned to this professor.")
            raise ValueError("This course section is already assigned to another professor for this semester.")

        # Requirement D & Weightage validation
        # Midterm = 20, Final = 50 fixed.
        # Internal assessment (quiz + assignment) capped at 30 marks.
        midterm_w = 20
        final_w = 50
        quiz_w = data.quiz_weight
        assign_w = data.assignment_weight
        internal_sum = quiz_w + assign_w
        if internal_sum > 30.01:
            raise ValueError("Internal assessment weightage cannot exceed 30 marks.")
        total = internal_sum + midterm_w + final_w
        if total > 100:
            raise ValueError(f"Total weightage cannot exceed 100 marks (currently {total}).")

        course = Course(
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
        )
        course.professor = professor
        if master_course:
            course.master_course = master_course
        self.db.add(course)
        await self.db.flush()
        return course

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

    async def verify_course_management_access(self, course_id: int, user: User) -> Course:
        """Verify user can manage course (edit enrollments, CLOs, etc.)."""
        course = await self.get_course(course_id)
        
        # Only professor owner or admin can manage
        if user.role == "admin":
            return course
        
        if user.role != "professor" or course.professor_id != user.id:
            raise PermissionError("No permission to manage this course.")
        
        return course

    async def update_course(self, course_id: int, data: CourseUpdate, user: User) -> Course:
        course = await self.get_course(course_id)
        if course.professor_id != user.id and user.role != "admin":
            raise PermissionError("No permission to edit this course.")
        update_data = data.model_dump(exclude_unset=True)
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
                course.professor = new_prof
        weight_keys = {"quiz_weight", "assignment_weight", "midterm_weight", "final_weight"}
        if weight_keys & set(update_data.keys()):
            q = update_data.get("quiz_weight", course.quiz_weight)
            a = update_data.get("assignment_weight", course.assignment_weight)
            m = 20
            f = 50
            if q + a > 30.01:
                raise ValueError("Internal assessment weightage cannot exceed 30 marks.")
            if q + a + m + f > 100:
                raise ValueError(f"Total weightage cannot exceed 100 marks (currently {q+a+m+f}).")
            update_data["midterm_weight"] = m
            update_data["final_weight"] = f
        for key, value in update_data.items():
            if key == "code" and value:
                value = value.upper()
            elif key in ("section", "semester") and isinstance(value, str):
                value = " ".join(value.strip().split())
            setattr(course, key, value)
        await self.db.flush()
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
        course.is_archived = False
        await self.db.flush()
        return course

    async def delete_course(self, course_id: int, user: User) -> None:
        from fastapi import HTTPException
        from app.models.assignment import Assignment
        from app.models.exam_attempt import ExamAttempt

        course = await self.get_course(course_id)
        if course.professor_id != user.id and user.role != "admin":
            raise PermissionError("No permission to delete this course.")

        # Check if course has any assignments with exam attempts
        att_res = await self.db.execute(
            select(ExamAttempt.id)
            .join(Assignment, Assignment.id == ExamAttempt.assignment_id)
            .where(Assignment.course_id == course_id)
            .limit(1)
        )
        if att_res.first():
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
                func.lower(Course.semester) == (course.semester or "").strip().lower(),
            )
        )
        if course.master_course_id is not None:
            stmt = stmt.where(Course.master_course_id == course.master_course_id)
        else:
            stmt = stmt.where(func.lower(Course.code) == (course.code or "").strip().lower())

        conflict_res = await self.db.execute(stmt.limit(1))
        if conflict_res.scalar_one_or_none() is not None:
            raise ValueError("Student is already enrolled in another section of this course for this semester.")

    async def enroll_user(self, course_id: int, user_id: int, role: str = "student") -> Enrollment:
        if role not in ("student", "ta"):
            raise ValueError(f"Invalid enrollment role: {role}. Must be 'student' or 'ta'.")
        user = await self.db.get(User, user_id)
        if not user:
            raise ValueError("User not found.")
        if not user.is_active or not user.is_approved:
            raise ValueError("User is inactive or not approved.")
        if role == "student" and user.role != "student":
            raise ValueError(f"Cannot enroll user with platform role '{user.role}' as student.")
        if role == "ta" and user.role not in ("student", "ta", "professor"):
            raise ValueError("Invalid user role for TA delegation.")
        result = await self.db.execute(
            select(Enrollment).where(Enrollment.course_id == course_id, Enrollment.user_id == user_id)
        )
        if result.scalar_one_or_none():
            raise ValueError("User already enrolled.")
        if role == "student":
            course = await self.db.get(Course, course_id)
            if not course:
                raise ValueError("Course not found.")
            await self._ensure_no_other_section_enrollment(course, user_id)
        enrollment = Enrollment(course_id=course_id, user_id=user_id, role=role)
        self.db.add(enrollment)
        await self.db.flush()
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

    async def import_enrollments_csv(self, course_id: int, file_content: bytes) -> dict:
        created = 0
        errors = []
        text = file_content.decode("utf-8-sig")
        reader = csv.DictReader(io.StringIO(text))
        rows = list(enumerate(reader, start=2))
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
            normalized.append((row_num, email, role))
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
        for row_num, email, role in normalized:
            user = users_by_email.get(email)
            if not user:
                errors.append({"row": row_num, "email": email, "reason": "User not found."})
                continue
            if not user.is_active or not user.is_approved:
                errors.append({"row": row_num, "email": email, "reason": "User is inactive or not approved."})
                continue
            if role == "student" and user.role != "student":
                errors.append({"row": row_num, "email": email, "reason": f"Cannot enroll user with platform role '{user.role}' as student."})
                continue
            if user.id in seen_ids:
                errors.append({"row": row_num, "email": email, "reason": "Already enrolled."})
                continue
            if role == "student" and course is not None:
                try:
                    await self._ensure_no_other_section_enrollment(course, user.id)
                except ValueError as sec_err:
                    errors.append({"row": row_num, "email": email, "reason": str(sec_err)})
                    continue
            self.db.add(Enrollment(course_id=course_id, user_id=user.id, role=role))
            seen_ids.add(user.id)
            created += 1
        await self.db.flush()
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
        clo = CLO(course_id=course_id, code=code, description=description)
        self.db.add(clo)
        await self.db.flush()
        return clo

    async def delete_clo(self, course_id: int, clo_id: int) -> None:
        result = await self.db.execute(
            select(CLO).where(CLO.course_id == course_id, CLO.id == clo_id)
        )
        clo = result.scalar_one_or_none()
        if not clo:
            raise ValueError("CLO not found.")
        await self.db.delete(clo)
        await self.db.flush()

    async def join_course(self, user_id: int, join_code: str) -> Enrollment:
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

        await self._ensure_no_other_section_enrollment(course, user_id)

        enrollment = Enrollment(course_id=course.id, user_id=user_id, role="student")
        self.db.add(enrollment)
        await self.db.flush()
        return enrollment
