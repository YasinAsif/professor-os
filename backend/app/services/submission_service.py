"""ProfessorOS – Submission service (submit, grade, list)."""

import json
import os
import re
from datetime import datetime, timezone
from pathlib import Path
from typing import List, Optional

from fastapi import HTTPException
from sqlalchemy import select
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession

from app.db.base import lock_row
from app.models.submission import Submission, SubmissionStatus
from app.models.user import User
from app.models.assignment import Assignment
from app.models.rubric import Rubric
from app.schemas.submission import SubmissionCreate, SubmissionGrade
from app.config.settings import get_settings

# Directory for uploaded submission files
SUBMISSIONS_DIR = Path(get_settings().STORAGE_ROOT) / "submissions"

# Share of a criterion's marks each level earns; matches rubricLevelFactor in the SpeedGrader.
RUBRIC_LEVEL_CREDIT = {"excellent": 1.0, "satisfactory": 0.75, "developing": 0.5, "insufficient": 0.25}


def validate_grade_score(score: float, max_marks: float) -> float:
    """Validate a manual grade against the assignment's actual mark scale."""
    if score < 0:
        raise ValueError("Score cannot be negative.")
    if max_marks <= 0:
        raise ValueError("Assignment max marks must be greater than zero.")
    if score > max_marks:
        raise ValueError("Score cannot exceed assignment max marks.")
    return score


def _normalize_utc(value: Optional[datetime]) -> Optional[datetime]:
    if value is None:
        return None
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


class GradeConflictError(ValueError):
    """Raised when another grader changed the submission after it was opened."""


class SubmissionService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def submit(
        self,
        assignment_id: int,
        student_id: int,
        data: SubmissionCreate,
        *,
        auto_submitted: Optional[bool] = None,
    ) -> Submission:
        """Create or update a student's submission (one per student per assignment)."""
        from app.services.grading_pipeline import auto_mark_mcq

        if auto_submitted is None:
            auto_submitted = bool(getattr(data, "auto_submitted", False))
        # Check assignment exists and is published
        assignment = await self.db.get(Assignment, assignment_id)
        if not assignment:
            raise ValueError("Assignment not found.")
        if assignment.status == "closed":
            raise ValueError("This assignment is closed for submissions.")
        if assignment.status != "published":
            raise ValueError("Assignment is not yet published.")

        if assignment.deadline:
            now = datetime.now(timezone.utc)
            dl = assignment.deadline if assignment.deadline.tzinfo else assignment.deadline.replace(tzinfo=timezone.utc)
            if now > dl and not assignment.allow_late and not auto_submitted:
                raise ValueError("The submission deadline has passed and late submissions are not allowed.")

        # Check if already submitted (update instead of create). The lock makes a
        # double-tap wait, then find the first row instead of inserting a second.
        await lock_row(self.db, User, student_id)
        existing = await self._get_submission(assignment_id, student_id)
        if existing:
            if existing.status == SubmissionStatus.GRADED.value:
                raise ValueError("This assignment has already been evaluated and graded. Submissions can no longer be modified.")
            # Allow resubmission for pending submissions – update content
            existing.content = data.content
            existing.submission_type = data.submission_type
            existing.status = SubmissionStatus.PENDING.value
            existing.auto_submitted = auto_submitted
            existing.score = None
            existing.feedback = None
            existing.graded_by_id = None
            existing.graded_at = None
            existing.submitted_at = datetime.now(timezone.utc)
            await auto_mark_mcq(assignment, existing)
            await self.db.flush()
            return existing

        submission = Submission(
            assignment_id=assignment_id,
            student_id=student_id,
            submission_type=data.submission_type,
            content=data.content,
            status=SubmissionStatus.PENDING.value,
            auto_submitted=auto_submitted,
        )
        self.db.add(submission)
        await self.db.flush()
        submission = await self._reload(submission.id)
        await auto_mark_mcq(assignment, submission)
        await self.db.flush()
        return submission

    async def save_file(
        self,
        assignment_id: int,
        student_id: int,
        file_bytes: bytes,
        filename: str,
        *,
        auto_submitted: bool = False,
    ) -> Submission:
        """Save a file submission and create/update the Submission record."""
        assignment = await self.db.get(Assignment, assignment_id)
        if not assignment:
            raise ValueError("Assignment not found.")
        if assignment.status == "closed":
            raise ValueError("This assignment is closed for submissions.")
        if assignment.status != "published":
            raise ValueError("Assignment is not yet published.")

        if assignment.deadline:
            now = datetime.now(timezone.utc)
            dl = assignment.deadline if assignment.deadline.tzinfo else assignment.deadline.replace(tzinfo=timezone.utc)
            if now > dl and not assignment.allow_late and not auto_submitted:
                raise ValueError("The submission deadline has passed and late submissions are not allowed.")

        # Check graded lock BEFORE writing anything to disk
        await lock_row(self.db, User, student_id)
        existing = await self._get_submission(assignment_id, student_id)
        if existing and existing.status == SubmissionStatus.GRADED.value:
            raise ValueError("This assignment has already been evaluated and graded. Submissions can no longer be modified.")

        # Persist file to disk
        SUBMISSIONS_DIR.mkdir(parents=True, exist_ok=True)
        original_name = Path(filename or "submission.bin").name
        safe_display_name = re.sub(r'[\r\n";/\\]', "_", original_name).strip() or "submission.bin"
        safe_name_part = re.sub(r"[^A-Za-z0-9_.-]", "_", original_name) or "submission.bin"
        
        # Block dangerous executable files
        ext = Path(safe_name_part).suffix.lower()
        if ext in {".exe", ".bat", ".cmd", ".sh", ".bash", ".msi", ".dll", ".scr", ".vbs", ".ps1", ".com", ".pyw"}:
            raise ValueError(f"File extension '{ext}' is prohibited for security reasons.")
            
        safe_name = f"{assignment_id}_{student_id}_{safe_name_part}"
        file_path = SUBMISSIONS_DIR / safe_name
        file_path.write_bytes(file_bytes)

        if existing:
            existing.submission_type = "file"
            existing.file_path = str(file_path)
            existing.file_name = safe_display_name
            existing.content = None
            existing.status = SubmissionStatus.PENDING.value
            existing.auto_submitted = auto_submitted
            existing.score = None
            existing.feedback = None
            existing.graded_by_id = None
            existing.graded_at = None
            existing.submitted_at = datetime.now(timezone.utc)
            await self.db.flush()
            return existing

        submission = Submission(
            assignment_id=assignment_id,
            student_id=student_id,
            submission_type="file",
            file_path=str(file_path),
            file_name=safe_display_name,
            status=SubmissionStatus.PENDING.value,
            auto_submitted=auto_submitted,
        )
        self.db.add(submission)
        await self.db.flush()
        return await self._reload(submission.id)

    async def list_submissions(self, assignment_id: int) -> List[Submission]:
        """List all submissions for an assignment (prof/TA view)."""
        result = await self.db.execute(
            select(Submission)
            .options(
                selectinload(Submission.student),
                selectinload(Submission.graded_by),
            )
            .where(Submission.assignment_id == assignment_id)
            .order_by(Submission.submitted_at.desc())
        )
        return list(result.scalars().all())

    async def get_submission(self, submission_id: int) -> Submission:
        return await self._reload(submission_id)

    async def get_my_submission(self, assignment_id: int, student_id: int) -> Optional[Submission]:
        """Get a student's own submission."""
        return await self._get_submission(assignment_id, student_id)

    async def grade_submission(
        self,
        submission_id: int,
        data: SubmissionGrade,
        grader_id: int,
    ) -> Submission:
        """Save grade and feedback. Triggers analytics refresh."""
        result = await self.db.execute(
            select(Submission)
            .options(selectinload(Submission.student), selectinload(Submission.graded_by))
            .where(Submission.id == submission_id)
            .execution_options(populate_existing=True)
            .with_for_update()
        )
        submission = result.scalar_one_or_none()
        if not submission:
            raise ValueError("Submission not found.")

        expected = _normalize_utc(data.expected_graded_at)
        current = _normalize_utc(submission.graded_at)
        if expected != current:
            raise GradeConflictError(
                "This submission was updated by another grader. Reload it to review the latest mark and feedback."
            )

        assignment = await self.db.get(Assignment, submission.assignment_id)
        if not assignment:
            raise ValueError("Assignment not found.")
        validate_grade_score(data.score, float(assignment.max_marks or 0))

        prev_score = submission.score
        submission.score = data.score
        submission.feedback = data.feedback
        submission.status = SubmissionStatus.GRADED.value
        submission.graded_by_id = grader_id
        submission.graded_at = datetime.now(timezone.utc)

        # Clear needs_review flag upon human grading confirmation and record grade history
        metadata = {}
        if submission.evaluation_metadata:
            try:
                metadata = json.loads(submission.evaluation_metadata)
            except Exception:
                metadata = {}
        history = list(metadata.get("grade_history") or [])
        history.append({
            "previous_score": prev_score,
            "score": data.score,
            "graded_by_id": grader_id,
            "graded_at": submission.graded_at.isoformat(),
            "source": "manual",
        })
        metadata["grade_history"] = history
        if data.rubric_levels is not None:
            await self._record_rubric_levels(metadata, assignment, data.rubric_levels)
        metadata["needs_review"] = False
        metadata["triage_reasons"] = []
        submission.evaluation_metadata = json.dumps(metadata)

        await self.db.flush()

        # Trigger live analytics recomputation
        await self._recompute_analytics(submission.assignment_id)

        return submission

    # ── Private helpers ───────────────────────────────

    async def _record_rubric_levels(self, metadata: dict, assignment: Assignment, levels: dict) -> None:
        """Keep the grader's level per criterion, in the shape AI grading uses, so the student's
        breakdown and the course's rubric analytics read both the same way."""
        if not levels:
            if metadata.pop("rubric_levels", None):
                metadata.pop("criteria_evaluations", None)
            return
        rubric = await self.db.scalar(select(Rubric).where(Rubric.assignment_id == assignment.id))
        criteria = {c.name: c for c in rubric.criteria} if rubric else {}
        evaluations = []
        for name, level in levels.items():
            if name not in criteria or level not in RUBRIC_LEVEL_CREDIT:
                raise HTTPException(status_code=422, detail=f"'{name}: {level}' is not in this rubric.")
        for name, criterion in criteria.items():
            if name not in levels:
                continue
            max_score = criterion.weight / 100.0 * float(assignment.max_marks or 0)
            evaluations.append({
                "criterion_name": name,
                "weight": criterion.weight,
                "max_score": round(max_score, 2),
                "score_awarded": round(max_score * RUBRIC_LEVEL_CREDIT[levels[name]], 2),
                "rationale": levels[name].capitalize(),
            })
        metadata["rubric_levels"] = levels
        metadata["criteria_evaluations"] = evaluations

    async def _get_submission(self, assignment_id: int, student_id: int) -> Optional[Submission]:
        result = await self.db.execute(
            select(Submission)
            .options(selectinload(Submission.student), selectinload(Submission.graded_by))
            .where(
                Submission.assignment_id == assignment_id,
                Submission.student_id == student_id,
            )
            .order_by(Submission.submitted_at.desc(), Submission.id.desc())
            .limit(1)
        )
        return result.scalars().first()

    async def _reload(self, submission_id: int) -> Submission:
        result = await self.db.execute(
            select(Submission)
            .options(selectinload(Submission.student), selectinload(Submission.graded_by))
            .where(Submission.id == submission_id)
        )
        submission = result.scalar_one_or_none()
        if not submission:
            raise ValueError("Submission not found.")
        return submission

    async def _recompute_analytics(self, assignment_id: int) -> None:
        """Pull real scores from DB and refresh the course analytics snapshot."""
        try:
            from sqlalchemy import text
            result = await self.db.execute(
                text("SELECT course_id FROM assignments WHERE id = :aid"),
                {"aid": assignment_id},
            )
            row = result.fetchone()
            if not row:
                return
            course_id = row[0]

            from app.services.analytics_service import AnalyticsService
            from app.services.cache_service import cache_delete
            analytics_svc = AnalyticsService(self.db)
            async with self.db.begin_nested():
                await analytics_svc.compute_analytics_from_db(course_id)
            await cache_delete(f"analytics:{course_id}")
        except Exception as e:
            print(f"[ANALYTICS] Recompute failed: {e}")
