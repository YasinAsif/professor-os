"""ProfessorOS – Models package exporting all ORM entities."""

from app.models.user import User, UserRole, UserAuditLog
from app.models.course import Course, CLO, Enrollment
from app.models.assignment import Assignment, AssignmentType, AssignmentStatus
from app.models.rubric import Rubric, RubricCriterion, RubricLevel
from app.models.submission import Submission, SubmissionStatus, GradeAppeal, AppealStatus
from app.models.analytics import AnalyticsSnapshot, AtRiskRecord
from app.models.exam_attempt import ExamAttempt, ExamViolation, ExamAuditLog
from app.models.code_execution import CodeExecutionRun
from app.models.quiz_obe import (
    CLODefinition,
    QuizConfig,
    QuestionBankItem,
    StudentQuizAttempt,
    AttainmentRecord,
    QuestionGenerationJob,
)

__all__ = [
    "User",
    "UserRole",
    "UserAuditLog",
    "Course",
    "CLO",
    "Enrollment",
    "Assignment",
    "AssignmentType",
    "AssignmentStatus",
    "Rubric",
    "RubricCriterion",
    "RubricLevel",
    "Submission",
    "SubmissionStatus",
    "GradeAppeal",
    "AppealStatus",
    "AnalyticsSnapshot",
    "AtRiskRecord",
    "ExamAttempt",
    "ExamViolation",
    "ExamAuditLog",
    "CodeExecutionRun",
    "CLODefinition",
    "QuizConfig",
    "QuestionBankItem",
    "StudentQuizAttempt",
    "AttainmentRecord",
    "QuestionGenerationJob",
]
