"""ProfessorOS – Assignment schemas."""

from datetime import datetime, timezone
from typing import Annotated, Optional, List

from pydantic import BaseModel, Field, StringConstraints, field_validator

Title = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=255)]


def _validate_deadline_not_past(value: Optional[datetime]) -> Optional[datetime]:
    if value is None:
        return None
    comparable = value if value.tzinfo is not None else value.replace(tzinfo=timezone.utc)
    if comparable < datetime.now(timezone.utc):
        raise ValueError("deadline cannot be in the past.")
    return value


class AssignmentCreate(BaseModel):
    title: Title
    description: Optional[str] = None
    type: str = Field(..., pattern="^(text|file|mcq|programming)$")
    category: Optional[str] = Field("assignment", pattern="^(midterm|final|quiz|assignment|project)$")
    weightage: Optional[float] = Field(0.0, ge=0)
    counting: str = Field("normal", pattern="^(normal|extra|practice)$")
    max_marks: float = Field(default=100.0, gt=0, le=1000)
    deadline: Optional[datetime] = None
    allow_late: bool = False

    @field_validator("deadline")
    @classmethod
    def deadline_is_not_past(cls, value: Optional[datetime]) -> Optional[datetime]:
        return _validate_deadline_not_past(value)
    late_penalty_per_day: float = Field(default=0.0, ge=0, le=100)
    max_penalty_cap: float = Field(default=100.0, ge=0, le=100)
    time_limit_minutes: Optional[int] = Field(default=None, ge=0)
    max_attempts: int = Field(default=1, ge=1, le=100)
    randomize_questions: bool = False
    show_results_after: bool = True
    clo_ids: List[int] = Field(default_factory=list)


class AssignmentUpdate(BaseModel):
    title: Optional[Title] = None
    description: Optional[str] = None
    category: Optional[str] = Field(None, pattern="^(midterm|final|quiz|assignment|project)$")
    weightage: Optional[float] = Field(None, ge=0)
    counting: Optional[str] = Field(None, pattern="^(normal|extra|practice)$")
    max_marks: Optional[float] = Field(None, gt=0, le=1000)
    deadline: Optional[datetime] = None
    allow_late: Optional[bool] = None

    @field_validator("deadline")
    @classmethod
    def deadline_is_not_past(cls, value: Optional[datetime]) -> Optional[datetime]:
        return _validate_deadline_not_past(value)
    late_penalty_per_day: Optional[float] = Field(None, ge=0, le=100)
    max_penalty_cap: Optional[float] = Field(None, ge=0, le=100)
    time_limit_minutes: Optional[int] = Field(default=None, ge=0)
    max_attempts: Optional[int] = Field(default=None, ge=1, le=100)
    randomize_questions: Optional[bool] = None
    show_results_after: Optional[bool] = None
    status: Optional[str] = Field(None, pattern="^(published|closed)$")
    clo_ids: Optional[List[int]] = None


class AssignmentResponse(BaseModel):
    id: int
    course_id: int
    title: str
    description: Optional[str] = None
    type: str
    status: str
    category: Optional[str] = "assignment"
    weightage: Optional[float] = 0.0
    counting: str = "normal"
    max_marks: float
    deadline: Optional[datetime] = None
    allow_late: bool
    late_penalty_per_day: float
    max_penalty_cap: float
    time_limit_minutes: Optional[int] = None
    max_attempts: int = 1
    randomize_questions: bool = False
    show_results_after: bool = True
    clo_ids: List[int] = []
    clo_codes: List[str] = Field(default_factory=list)
    has_rubric: bool = False
    is_proctored: bool = False
    strike_limit_flag: Optional[int] = 3
    strike_limit_autosubmit: Optional[int] = 5
    fullscreen_required: Optional[bool] = True
    block_copy_paste: Optional[bool] = True
    unsupported_browser_policy: Optional[str] = "warn_allow"
    submissions_count: Optional[int] = 0
    graded_count: Optional[int] = 0
    pending_appeals_count: Optional[int] = 0
    my_role: Optional[str] = None  # the caller's role in this course
    course_archived: bool = False
    created_at: datetime

    model_config = {"from_attributes": True}


class AssignmentListResponse(BaseModel):
    assignments: List[AssignmentResponse]
    total: int


class AssignmentTARequest(BaseModel):
    user_id: int


class AssignmentTAResponse(BaseModel):
    user_id: int
    user_name: Optional[str] = None
    user_email: Optional[str] = None
    batch_size: Optional[int] = None
