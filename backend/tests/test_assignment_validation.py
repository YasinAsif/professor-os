import pytest

from app.models.course import CLO
from app.schemas.assignment import AssignmentCreate, AssignmentUpdate


def test_default_clo_uses_the_current_clo_model_contract():
    clo = CLO(
        course_id=7,
        code="CLO-1",
        description="Understand and apply core course concepts and methodologies.",
    )

    assert clo.course_id == 7
    assert clo.code == "CLO-1"


def test_assignment_create_rejects_invalid_attempt_values():
    with pytest.raises(ValueError):
        AssignmentCreate(title="Exam", type="mcq", max_attempts=0)

    with pytest.raises(ValueError):
        AssignmentCreate(title="Exam", type="mcq", time_limit_minutes=-1)


def test_assignment_update_rejects_invalid_attempt_values():
    with pytest.raises(ValueError):
        AssignmentUpdate(max_attempts=0)

    with pytest.raises(ValueError):
        AssignmentUpdate(time_limit_minutes=-1)

from datetime import datetime, timedelta, timezone


def test_assignment_create_rejects_a_past_deadline():
    with pytest.raises(ValueError, match="deadline cannot be in the past"):
        AssignmentCreate(
            title="Past deadline",
            type="text",
            deadline=datetime.now(timezone.utc) - timedelta(days=1),
        )


def test_assignment_update_rejects_a_past_deadline():
    with pytest.raises(ValueError, match="deadline cannot be in the past"):
        AssignmentUpdate(
            deadline=datetime.now(timezone.utc) - timedelta(days=1),
        )


def test_assignment_deadline_accepts_none_or_future():
    future = datetime.now(timezone.utc) + timedelta(days=1)
    assert AssignmentCreate(title="Open", type="text", deadline=None).deadline is None
    assert AssignmentUpdate(deadline=future).deadline == future


def test_assignment_deadline_compares_instants_across_timezone_offsets():
    pakistan = timezone(timedelta(hours=5))
    past_in_pakistan = datetime.now(timezone.utc).astimezone(pakistan) - timedelta(minutes=5)
    future_in_pakistan = datetime.now(timezone.utc).astimezone(pakistan) + timedelta(minutes=5)

    with pytest.raises(ValueError, match="deadline cannot be in the past"):
        AssignmentUpdate(deadline=past_in_pakistan)

    assert AssignmentUpdate(deadline=future_in_pakistan).deadline == future_in_pakistan


def test_naive_assignment_deadlines_are_interpreted_as_utc():
    with pytest.raises(ValueError, match="deadline cannot be in the past"):
        AssignmentUpdate(deadline=datetime.now(timezone.utc).replace(tzinfo=None) - timedelta(minutes=5))
