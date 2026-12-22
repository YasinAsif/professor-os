"""ProfessorOS – Course, MasterCourse, CLO, and Enrollment schemas."""

from datetime import datetime
from typing import Optional, List

from pydantic import BaseModel, ConfigDict, Field, field_validator

from app.models.course import DEFAULT_AT_RISK_THRESHOLD, normalize_semester


_SEMESTER = r"^(?:(?:Spring|Fall|Summer)(?:\s+|-)20\d{2}|Semester\s+\d{1,2}(?:\.\d)?)$"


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


class EnrollmentResponse(BaseModel):
    id: int
    user_id: int
    user_name: Optional[str] = None
    user_email: Optional[str] = None
    role: str
    enrolled_at: datetime

    model_config = {"from_attributes": True}


# ── Course ────────────────────────────────────────────

class CourseCreate(BaseModel):
    title: str = Field(..., min_length=1, max_length=255)
    code: str = Field(..., min_length=1, max_length=20)
    semester: str = Field(..., min_length=1, max_length=50, pattern=_SEMESTER)
    master_course_id: Optional[int] = Field(None, description="ID of the master curriculum course")
    section: Optional[str] = Field("Section A", max_length=50, pattern=r"^Section\s+[A-Za-z0-9-]+$")
    description: Optional[str] = Field(None, max_length=1000)
    professor_id: Optional[int] = Field(None, description="ID of the professor to assign this course to")
    at_risk_threshold: float = Field(default=DEFAULT_AT_RISK_THRESHOLD, ge=0, le=100)
    quiz_weight: int = Field(default=15, ge=0, le=100)
    assignment_weight: int = Field(default=15, ge=0, le=100)
    midterm_weight: int = Field(default=20, ge=0, le=100)
    final_weight: int = Field(default=50, ge=0, le=100)

    @field_validator("semester")
    @classmethod
    def _canonical_semester(cls, value):
        return normalize_semester(value) if value else value


class CourseUpdate(BaseModel):
    title: Optional[str] = Field(None, min_length=1, max_length=255)
    code: Optional[str] = Field(None, min_length=1, max_length=20)
    section: Optional[str] = Field(None, max_length=50, pattern=r"^Section\s+[A-Za-z0-9-]+$")
    semester: Optional[str] = Field(None, min_length=1, max_length=50, pattern=_SEMESTER)
    description: Optional[str] = Field(None, max_length=1000)
    professor_id: Optional[int] = Field(None, description="Admin-only: reassign course professor")
    at_risk_threshold: Optional[float] = Field(None, ge=0, le=100)
    quiz_weight: Optional[int] = Field(None, ge=0, le=100)
    assignment_weight: Optional[int] = Field(None, ge=0, le=100)
    midterm_weight: Optional[int] = Field(None, ge=0, le=100)
    final_weight: Optional[int] = Field(None, ge=0, le=100)

    @field_validator("semester")
    @classmethod
    def _canonical_semester(cls, value):
        return normalize_semester(value) if value else value


class CourseResponse(BaseModel):
    id: int
    master_course_id: Optional[int] = None
    section: Optional[str] = "Section A"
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
    enrollment_count: Optional[int] = 0
    assignment_count: Optional[int] = 0
    my_role: Optional[str] = None  # the caller's role in this course
    created_at: datetime

    model_config = {"from_attributes": True}


class CourseJoinRequest(BaseModel):
    join_code: str = Field(..., min_length=6, max_length=10)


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
