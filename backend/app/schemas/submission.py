"""ProfessorOS – Submission schemas."""

from datetime import datetime
from typing import Dict, Optional, List

from pydantic import BaseModel, ConfigDict, Field


class SubmissionCreate(BaseModel):
    submission_type: str = Field(..., pattern="^(text|file|programming|mcq)$")
    content: Optional[str] = Field(None, max_length=200_000)  # Capped at 200 KB (Item 1.17)

    model_config = ConfigDict(extra="ignore")


class SubmissionGrade(BaseModel):
    score: float = Field(..., ge=0, allow_inf_nan=False)
    feedback: Optional[str] = None
    expected_graded_at: Optional[datetime] = None
    rubric_levels: Optional[Dict[str, str]] = None  # criterion name -> level; None leaves it unchanged


class SubmissionResponse(BaseModel):
    id: int
    assignment_id: int
    student_id: int
    attempt_id: Optional[int] = None
    student_name: Optional[str] = None
    student_email: Optional[str] = None
    submission_type: str
    content: Optional[str] = None
    file_name: Optional[str] = None
    status: str
    score: Optional[float] = None
    feedback: Optional[str] = None
    graded_by_id: Optional[int] = None
    grader_name: Optional[str] = None
    submitted_at: datetime
    graded_at: Optional[datetime] = None
    auto_submitted: bool = False
    evaluation_metadata: Optional[str] = None  # JSON blob of XAI grading data
    needs_review: bool = False
    triage_reasons: List[str] = Field(default_factory=list)
    injection_detected: bool = False
    can_retake: bool = False
    retake_granted: bool = False
    days_late: int = 0
    late_penalty_pct: float = 0.0  # suggested deduction; the grader decides the final mark

    model_config = {"from_attributes": True}


class SubmissionListResponse(BaseModel):
    submissions: List[SubmissionResponse]
    total: int
    pending_count: int
    graded_count: int
