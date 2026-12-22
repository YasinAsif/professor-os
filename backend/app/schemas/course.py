"""ProfessorOS – Course, MasterCourse, CLO, and Enrollment schemas."""

from datetime import datetime
from typing import Optional, List

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.models.course import DEFAULT_AT_RISK_THRESHOLD, normalize_semester, section_parts


_SEMESTER = r"^(?:(?:Spring|Fall|Summer)(?:\s+|-)20\d{2}|Semester\s+\d{1,2}(?:\.\d)?)$"

# One class ("Section A") or several taught together ("Section BSCS-6A + BSSE-6A").
_SECTION = r"^Section\s+[A-Za-z0-9-]+(?:\s*\+\s*[A-Za-z0-9-]+)*$"


def _canonical_section(value: Optional[str]) -> Optional[str]:
    if not value:
        return value
    parts = section_parts(value)
    if len({part.lower() for part in parts}) != len(parts):
        raise ValueError("The same class is listed twice in this combined class.")
    return "Section " + " + ".join(parts)


# ── Master Course ─────────────────────────────────────

class MasterCourseCreate(BaseModel):
    code: str = Field(..., min_length=1, max_length=20)
    title: str = Field(..., min_length=1, max_length=255)
    department: Optional[str] = "Computer Science"
    semester: Optional[str] = None


class MasterCourseResponse(BaseModel):
    id: int
    code: str
    title: str
    department: Optional[str] = "Computer Science"
    semester: Optional[str] = None
    created_at: datetime

    model_config = {"from_attributes": True}


# ── CLO ───────────────────────────────────────────────

class CLOCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    code: str = Field(..., min_length=1, max_length=20)
    description: str = Field(..., min_length=1)


class CLOResponse(BaseModel):
    id: int
    code: str
    description: str

    model_config = {"from_attributes": True}


# ── Enrollment ────────────────────────────────────────

class EnrollRequest(BaseModel):
    user_id: Optional[int] = None
    email: Optional[str] = None
    role: str = Field(default="student", pattern="^(student|ta)$")
    section: Optional[str] = Field(None, max_length=50, description="The student's class in a combined offering")


class EnrollmentSectionUpdate(BaseModel):
    section: str = Field(..., min_length=1, max_length=50)


class EnrollmentResponse(BaseModel):
    id: int
    user_id: int
    user_name: Optional[str] = None
    user_email: Optional[str] = None
    role: str
    section: Optional[str] = None
    department: Optional[str] = None
    enrolled_at: datetime

    model_config = {"from_attributes": True}


# ── Course ────────────────────────────────────────────

class CourseCreate(BaseModel):
    title: str = Field(..., min_length=1, max_length=255)
    code: str = Field(..., min_length=1, max_length=20)
    semester: str = Field(..., min_length=1, max_length=50, pattern=_SEMESTER)
    master_course_id: Optional[int] = Field(None, description="ID of the master curriculum course")
    section: Optional[str] = Field("Section A", max_length=50, pattern=_SECTION)
    description: Optional[str] = Field(None, max_length=1000)
    professor_id: Optional[int] = Field(None, description="ID of the professor to assign this course to")
    co_teacher_id: Optional[int] = Field(None, description="Second professor teaching the same class")
    at_risk_threshold: float = Field(default=DEFAULT_AT_RISK_THRESHOLD, ge=0, le=100)
    quiz_weight: int = Field(default=15, ge=0, le=100)
    assignment_weight: int = Field(default=15, ge=0, le=100)
    midterm_weight: int = Field(default=20, ge=0, le=100)
    final_weight: int = Field(default=50, ge=0, le=100)

    @field_validator("semester")
    @classmethod
    def _canonical_semester(cls, value):
        return normalize_semester(value) if value else value

    @field_validator("section")
    @classmethod
    def _section_spelling(cls, value):
        return _canonical_section(value)


class CourseUpdate(BaseModel):
    title: Optional[str] = Field(None, min_length=1, max_length=255)
    code: Optional[str] = Field(None, min_length=1, max_length=20)
    section: Optional[str] = Field(None, max_length=50, pattern=_SECTION)
    semester: Optional[str] = Field(None, min_length=1, max_length=50, pattern=_SEMESTER)
    description: Optional[str] = Field(None, max_length=1000)
    professor_id: Optional[int] = Field(None, description="Admin-only: reassign course professor")
    co_teacher_id: Optional[int] = Field(None, description="Admin-only: second professor; null removes them")
    at_risk_threshold: Optional[float] = Field(None, ge=0, le=100)
    quiz_weight: Optional[int] = Field(None, ge=0, le=100)
    assignment_weight: Optional[int] = Field(None, ge=0, le=100)
    midterm_weight: Optional[int] = Field(None, ge=0, le=100)
    final_weight: Optional[int] = Field(None, ge=0, le=100)

    @field_validator("semester")
    @classmethod
    def _canonical_semester(cls, value):
        return normalize_semester(value) if value else value

    @field_validator("section")
    @classmethod
    def _section_spelling(cls, value):
        return _canonical_section(value)


class CourseBulkCreate(BaseModel):
    """Several sections of a course, each with its own teacher, created together or not at all."""
    offerings: List[CourseCreate] = Field(..., min_length=1, max_length=10)


class CourseResponse(BaseModel):
    id: int
    master_course_id: Optional[int] = None
    section: Optional[str] = "Section A"
    sections: List[str] = []  # the classes in this offering; more than one means a combined class
    departments: List[str] = []
    title: str
    code: str
    join_code: Optional[str] = None
    semester: str
    description: Optional[str] = None
    at_risk_threshold: float
    is_archived: bool
    quiz_weight: int
    assignment_weight: int
    midterm_weight: int
    final_weight: int
    professor_id: int
    professor_name: Optional[str] = None
    co_teacher_id: Optional[int] = None
    co_teacher_name: Optional[str] = None
    enrollment_count: Optional[int] = 0
    assignment_count: Optional[int] = 0
    my_role: Optional[str] = None  # the caller's role in this course
    created_at: datetime

    model_config = {"from_attributes": True}


class CourseJoinRequest(BaseModel):
    join_code: str = Field(..., min_length=6, max_length=10)
    section: Optional[str] = Field(None, max_length=50, description="The student's class in a combined offering")


class CourseListResponse(BaseModel):
    courses: List[CourseResponse]
    total: int


# ── Course Chat (M-09 RAG) ───────────────────────────

class CourseChatMessageItem(BaseModel):
    role: str = Field(..., description="Role of the sender: user or assistant")
    content: str = Field(..., max_length=4000)


class CourseChatRequest(BaseModel):
    message: str = Field(..., min_length=1, max_length=2000)
    session_id: Optional[str] = None
    history: Optional[List[CourseChatMessageItem]] = Field(default_factory=list)


class SourceReference(BaseModel):
    source: str
    chunk_id: Optional[int] = None
    text: str
    score: Optional[float] = None


class CourseChatResponse(BaseModel):
    response: str
    sources: List[SourceReference] = []
    session_id: Optional[str] = None
    intent: str = "COURSE_QA"
    course_id: int
