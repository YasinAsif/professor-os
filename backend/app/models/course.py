"""ProfessorOS – Course, MasterCourse, CLO, and Enrollment models."""

from datetime import datetime, timezone
from typing import Optional, List

from sqlalchemy import (
    Boolean, DateTime, Float, ForeignKey, Index, Integer, String, Text, UniqueConstraint, func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db.base import Base

import secrets

# Single source for the at-risk cut-off (course average %, below = at risk).
DEFAULT_AT_RISK_THRESHOLD = 40.0

# Enrollment role of a second professor who teaches the same class: full teaching rights
# (assessments, grading, roster), while settings, archive and delete stay with Course.professor.
CO_TEACHER = "co_teacher"


def generate_join_code() -> str:
    return secrets.token_hex(3).upper()


def normalize_semester(value: str) -> str:
    """Canonical semester text: "Fall-2026" becomes "Fall 2026", "Semester 4.0" becomes "Semester 4"."""
    return " ".join(value.replace("-", " ").split()).removesuffix(".0")


def section_parts(value: Optional[str]) -> List[str]:
    """Classes taught together in one offering: "Section BSCS-6A + BSSE-6A" -> ["BSCS-6A", "BSSE-6A"]."""
    text = " ".join((value or "").split())
    if text.lower().startswith("section "):
        text = text[len("section "):]
    return [part.strip() for part in text.split("+") if part.strip()]


# Prefix of a class name -> the department it belongs to: "BSSE-6A" is Software Engineering.
DEPARTMENTS = {
    "BSCS": "Computer Science",
    "BSSE": "Software Engineering",
    "BSCY": "Cyber Security",
}


def class_department(name: str) -> Optional[str]:
    """Department of a class such as "BSSE-6A"; None for a plain "A", which could be anyone's."""
    return DEPARTMENTS.get(name.split("-")[0].upper())


def course_code_key(code: str) -> str:
    """"CS-301", "cs 301" and "CS301" are one course code."""
    return "".join(ch for ch in code.upper() if ch.isalnum())


def semester_key(column):
    """SQL expression matching normalize_semester().lower(), so legacy "Fall-2026" rows still compare equal."""
    return func.replace(func.lower(column), "-", " ")


def same_semester(column, value: str):
    """SQL condition: stored semester equals `value`, also for legacy rows saved as "Semester 4.0"."""
    return func.replace(semester_key(column), ".0", "") == normalize_semester(value).lower()


class MasterCourse(Base):
    """Canonical Master Course catalog item (unique course code & title)."""
    __tablename__ = "master_courses"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    code: Mapped[str] = mapped_column(String(20), nullable=False, unique=True, index=True)
    title: Mapped[str] = mapped_column(String(255), nullable=False, unique=True)
    department: Mapped[Optional[str]] = mapped_column(String(100), default="Computer Science")
    semester: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
    )

    offerings: Mapped[List["Course"]] = relationship(
        "Course", back_populates="master_course", lazy="selectin"
    )

    def __repr__(self) -> str:
        return f"<MasterCourse {self.id}: {self.code} – {self.title}>"


class Course(Base):
    __tablename__ = "courses"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    master_course_id: Mapped[Optional[int]] = mapped_column(
        ForeignKey("master_courses.id", ondelete="SET NULL"), nullable=True, index=True
    )
    section: Mapped[str] = mapped_column(String(50), default="Section A", nullable=False)
    title: Mapped[str] = mapped_column(String(255), nullable=False)
    code: Mapped[str] = mapped_column(String(20), nullable=False, index=True)
    join_code: Mapped[str] = mapped_column(String(10), nullable=True, unique=True, index=True, default=generate_join_code)
    semester: Mapped[str] = mapped_column(String(50), nullable=False)
    description: Mapped[Optional[str]] = mapped_column(Text, nullable=True)
    at_risk_threshold: Mapped[float] = mapped_column(Float, default=DEFAULT_AT_RISK_THRESHOLD)
    is_archived: Mapped[bool] = mapped_column(Boolean, default=False)

    # ── HEC Assessment Weightage ──────────────────────
    quiz_weight: Mapped[int] = mapped_column(Integer, default=15)
    assignment_weight: Mapped[int] = mapped_column(Integer, default=15)
    midterm_weight: Mapped[int] = mapped_column(Integer, default=20)
    final_weight: Mapped[int] = mapped_column(Integer, default=50)

    # ── Foreign Keys ──────────────────────────────────
    professor_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="RESTRICT"), nullable=False, index=True)

    # ── Timestamps ────────────────────────────────────
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
    )
    updated_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        default=lambda: datetime.now(timezone.utc),
        onupdate=lambda: datetime.now(timezone.utc),
    )

    # ── Relationships ─────────────────────────────────
    master_course = relationship("MasterCourse", back_populates="offerings", lazy="selectin")
    professor = relationship("User", back_populates="courses_owned", lazy="selectin")
    enrollments: Mapped[List["Enrollment"]] = relationship(
        back_populates="course", lazy="selectin", cascade="all, delete-orphan"
    )
    clos: Mapped[List["CLO"]] = relationship(back_populates="course", lazy="selectin", cascade="all, delete-orphan")
    assignments: Mapped[List["Assignment"]] = relationship(
        "Assignment", back_populates="course", lazy="selectin", cascade="all, delete-orphan"
    )

    @property
    def sections(self) -> List[str]:
        return section_parts(self.section)

    @property
    def departments(self) -> List[str]:
        """Departments taught in this offering, each once, in class order."""
        return list(dict.fromkeys(d for d in map(class_department, self.sections) if d))

    @property
    def co_teacher(self) -> Optional["Enrollment"]:
        return next((e for e in self.enrollments if e.role == CO_TEACHER), None)

    @property
    def co_teacher_id(self) -> Optional[int]:
        return self.co_teacher.user_id if self.co_teacher else None

    @property
    def co_teacher_name(self) -> Optional[str]:
        return self.co_teacher.user.full_name if self.co_teacher and self.co_teacher.user else None

    def __repr__(self) -> str:
        return f"<Course {self.id}: {self.code} – {self.title} ({self.section})>"


# One active offering per course code + section + semester, enforced by the database so two
# admins saving at the same moment cannot both succeed. The expressions match
# CourseService._ensure_no_duplicate_offering (case-insensitive, "Fall-2026" == "Fall 2026").
# Linked offerings always carry their master course's code, so code identifies the course.
Index(
    "uq_courses_active_offering",
    func.lower(Course.code),
    func.lower(Course.section),
    semester_key(Course.semester),
    unique=True,
    postgresql_where=Course.is_archived.isnot(True),
    sqlite_where=Course.is_archived.isnot(True),
)


class CLO(Base):
    """Course Learning Outcome – HEC requires assignments to link to at least one."""
    __tablename__ = "clos"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    course_id: Mapped[int] = mapped_column(ForeignKey("courses.id", ondelete="CASCADE"), nullable=False, index=True)
    code: Mapped[str] = mapped_column(String(20), nullable=False)  # e.g., "CLO-1"
    description: Mapped[str] = mapped_column(Text, nullable=False)

    # ── Relationships ─────────────────────────────────
    course = relationship("Course", back_populates="clos", lazy="selectin")

    def __repr__(self) -> str:
        return f"<CLO {self.code}: {self.description[:40]}>"


# "CLO-1" and "clo-1" are the same outcome within one course.
Index("uq_clos_course_code", CLO.course_id, func.lower(CLO.code), unique=True)


class Enrollment(Base):
    __tablename__ = "enrollments"
    __table_args__ = (UniqueConstraint("course_id", "user_id", name="uq_enrollments_course_user"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    course_id: Mapped[int] = mapped_column(ForeignKey("courses.id", ondelete="CASCADE"), nullable=False, index=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True)
    role: Mapped[str] = mapped_column(String(20), nullable=False, default="student")  # "student", "ta" or CO_TEACHER
    # Which class a student belongs to when the offering combines several (see section_parts).
    section: Mapped[Optional[str]] = mapped_column(String(50), nullable=True)
    enrolled_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
    )

    # ── Relationships ─────────────────────────────────
    course = relationship("Course", back_populates="enrollments", lazy="selectin")
    user = relationship("User", back_populates="enrollments", lazy="selectin")

    @property
    def department(self) -> Optional[str]:
        return class_department(self.section or "")

    def __repr__(self) -> str:
        return f"<Enrollment user={self.user_id} course={self.course_id} role={self.role}>"
