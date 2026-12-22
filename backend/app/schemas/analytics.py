"""ProfessorOS – Analytics schemas."""

from datetime import datetime
from typing import Optional, List, Dict

from pydantic import BaseModel, Field

from app.models.course import DEFAULT_AT_RISK_THRESHOLD


class DistributionBucket(BaseModel):
    label: str  # "0-20", "21-40", etc.
    count: int


class CloAttainmentItem(BaseModel):
    clo_id: int
    clo_code: str
    clo_description: str
    assignment_count: int = 0
    graded_submissions: int = 0
    average_pct: float = 0.0
    passing_pct: float = 0.0


class AtRiskStudentResponse(BaseModel):
    student_id: int
    student_name: str
    student_email: str
    average_score: Optional[float] = None
    last_submission: Optional[datetime] = None
    reason: str
    detected_at: datetime
    midterm_score: Optional[float] = None
    final_score: Optional[float] = None
    internal_score: Optional[float] = None
    total_score: Optional[float] = None
    graded_assignments: int = 0

    model_config = {"from_attributes": True}


class CohortTrendPoint(BaseModel):
    assignment_id: Optional[int] = None
    assignment_title: str
    average_score: float
    date: Optional[datetime] = None


class ReplacedQuiz(BaseModel):
    quiz_title: str
    extra_title: str


class StudentCourseGradeSummary(BaseModel):
    course_id: int
    midterm_score: float  # out of 20
    final_score: float    # out of 50
    internal_score: float # out of 30
    total_score: float    # out of 100
    letter_grade: str = "F"
    grade_point: Optional[float] = None
    is_passing: bool = False
    midterm_graded: bool = False
    final_graded: bool = False
    graded_weight: float = 0.0  # course marks decided so far, out of 100
    current_percentage: Optional[float] = None  # grade so far; None until something is graded
    replaced_quizzes: list[ReplacedQuiz] = []  # weaker quizzes an extra quiz counts instead of


class AnalyticsDashboardResponse(BaseModel):
    course_id: int
    semester: Optional[str] = None
    total_students: int  # students with at least one grade
    enrolled_students: int = 0
    midterm_graded: bool = False
    final_graded: bool = False
    mean: float
    median: float
    std_dev: float
    distribution: List[DistributionBucket]
    criterion_scores: Dict[str, float]  # For radar chart
    hec_grade: Optional[str] = None  # W, X, Y, Z
    hec_grade_label: Optional[str] = None  # "World Class", "Acceptable", etc.
    overall_score: float
    cohort_trend: List[CohortTrendPoint]
    at_risk_students: List[AtRiskStudentResponse]
    at_risk_threshold: float = DEFAULT_AT_RISK_THRESHOLD
    quiz_weight: int
    assignment_weight: int
    midterm_weight: int
    final_weight: int
    midterm_score: Optional[float] = 0.0
    final_score: Optional[float] = 0.0
    internal_score: Optional[float] = 0.0
    total_score: Optional[float] = 0.0
    clo_attainment: List[CloAttainmentItem] = Field(default_factory=list)
    computed_at: Optional[datetime] = None
