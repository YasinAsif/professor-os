from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from app.models.course import DEFAULT_AT_RISK_THRESHOLD
from app.schemas.analytics import AnalyticsDashboardResponse
from app.schemas.course import CourseCreate
from app.services.analytics_service import AnalyticsService


@pytest.mark.asyncio
async def test_at_risk_detection_reconciles_recovered_students():
    db = SimpleNamespace(execute=AsyncMock(), add=lambda record: None, flush=AsyncMock())
    service = AnalyticsService(db)

    records = await service.detect_at_risk_students(
        course_id=4,
        threshold=50,
        student_scores={10: 75, 11: 25},
    )

    assert len(records) == 1
    assert records[0].student_id == 11
    assert db.execute.await_count == 1
    db.flush.assert_awaited_once()


@pytest.mark.parametrize(
    ("course", "expected"),
    [
        (None, DEFAULT_AT_RISK_THRESHOLD),  # course row missing: was 50 before
        (SimpleNamespace(at_risk_threshold=None), DEFAULT_AT_RISK_THRESHOLD),
        (SimpleNamespace(at_risk_threshold=45.0), 45.0),
    ],
)
@pytest.mark.asyncio
async def test_recompute_uses_one_at_risk_default(course, expected):
    rows = SimpleNamespace(fetchall=lambda: [(30.0, 100.0, 7, None)])
    db = SimpleNamespace(execute=AsyncMock(return_value=rows), get=AsyncMock(return_value=course))
    service = AnalyticsService(db)
    service.compute_analytics = AsyncMock(return_value="snapshot")
    service.detect_at_risk_students = AsyncMock()

    assert await service.compute_analytics_from_db(4) == "snapshot"

    service.detect_at_risk_students.assert_awaited_once_with(4, expected, {7: 30.0})


def test_at_risk_default_is_the_same_everywhere():
    assert DEFAULT_AT_RISK_THRESHOLD == 40.0
    assert CourseCreate.model_fields["at_risk_threshold"].default == DEFAULT_AT_RISK_THRESHOLD
    assert AnalyticsDashboardResponse.model_fields["at_risk_threshold"].default == DEFAULT_AT_RISK_THRESHOLD
