from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from app.schemas.submission import SubmissionGrade
from app.services.submission_service import SubmissionService, GradeConflictError


@pytest.mark.asyncio
async def test_grade_submission_rejects_a_stale_editor_without_overwriting():
    saved_at = datetime(2026, 12, 1, tzinfo=timezone.utc)
    submission = SimpleNamespace(
        id=17, assignment_id=4, score=6.0, feedback="First grader", status="graded",
        graded_by_id=9, graded_at=saved_at, evaluation_metadata="{}",
    )
    result = SimpleNamespace(scalar_one_or_none=lambda: submission)
    db = SimpleNamespace(
        execute=AsyncMock(return_value=result),
        get=AsyncMock(return_value=SimpleNamespace(max_marks=10)),
        flush=AsyncMock(),
    )
    service = SubmissionService(db)
    service._recompute_analytics = AsyncMock()

    with pytest.raises(GradeConflictError):
        await service.grade_submission(
            17,
            SubmissionGrade(score=8, feedback="Stale grader", expected_graded_at=None),
            grader_id=10,
        )

    assert submission.score == 6.0
    assert submission.feedback == "First grader"
    assert submission.graded_by_id == 9
    db.flush.assert_not_awaited()


@pytest.mark.asyncio
async def test_grade_submission_accepts_matching_pending_version():
    submission = SimpleNamespace(
        id=18, assignment_id=4, score=None, feedback=None, status="pending",
        graded_by_id=None, graded_at=None, evaluation_metadata="{}",
    )
    result = SimpleNamespace(scalar_one_or_none=lambda: submission)
    db = SimpleNamespace(
        execute=AsyncMock(return_value=result),
        get=AsyncMock(return_value=SimpleNamespace(max_marks=10)),
        flush=AsyncMock(),
    )
    service = SubmissionService(db)
    service._recompute_analytics = AsyncMock()

    saved = await service.grade_submission(
        18,
        SubmissionGrade(score=8, feedback="Reviewed", expected_graded_at=None),
        grader_id=10,
    )

    assert saved is submission
    assert submission.score == 8
    assert submission.status == "graded"
    assert submission.graded_by_id == 10
    assert submission.graded_at is not None
    db.flush.assert_awaited_once()


@pytest.mark.asyncio
async def test_grade_submission_accepts_naive_db_timestamp_matching_aware_utc_client():
    # PostgreSQL TIMESTAMP WITHOUT TIME ZONE returns naive UTC; clients send ISO ...Z.
    saved_at_naive = datetime(2026, 12, 1, 12, 30, 0)
    client_aware = datetime(2026, 12, 1, 12, 30, 0, tzinfo=timezone.utc)
    submission = SimpleNamespace(
        id=19, assignment_id=4, score=6.0, feedback="Initial", status="graded",
        graded_by_id=9, graded_at=saved_at_naive, evaluation_metadata="{}",
    )
    result = SimpleNamespace(scalar_one_or_none=lambda: submission)
    db = SimpleNamespace(
        execute=AsyncMock(return_value=result),
        get=AsyncMock(return_value=SimpleNamespace(max_marks=10)),
        flush=AsyncMock(),
    )
    service = SubmissionService(db)
    service._recompute_analytics = AsyncMock()

    saved = await service.grade_submission(
        19,
        SubmissionGrade(score=9, feedback="Updated", expected_graded_at=client_aware),
        grader_id=10,
    )

    assert saved is submission
    assert submission.score == 9
    assert submission.feedback == "Updated"
    db.flush.assert_awaited_once()
