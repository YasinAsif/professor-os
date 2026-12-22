"""Regression tests for Professor & Student persona audit fixes."""

import json
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import AsyncMock

import pytest

from app.api.v1.assignments import _sanitize_mcq_description
from app.api.v1.exams import ViolationRequest, _sanitize_exam_description_for_student, record_violation
from app.api.v1.submissions import _to_response
from app.schemas.analytics import AnalyticsDashboardResponse, StudentCourseGradeSummary
from app.services.analytics_service import AnalyticsService
from app.services.grading_pipeline import (
    _fallback_rubric_evaluation,
    extract_teacher_reference_answer,
)


def test_sanitizer_strips_nested_part_reference_answers_for_assignments_and_exams():
    raw = json.dumps({
        "teacher_reference_answer": "SECRET TOP",
        "questions": [
            {
                "question": "Q1",
                "reference_answer": "SECRET Q1",
                "parts": [
                    {
                        "part": "a",
                        "question": "Explain normalization",
                        "marks": 5,
                        "reference_answer": "SECRET PART A",
                        "ground_truth": "SECRET GT",
                    }
                ],
            }
        ],
    })
    for fn in (_sanitize_mcq_description, _sanitize_exam_description_for_student):
        cleaned = json.loads(fn(raw))
        assert "teacher_reference_answer" not in cleaned
        q = cleaned["questions"][0]
        assert "reference_answer" not in q
        part = q["parts"][0]
        assert "reference_answer" not in part
        assert "ground_truth" not in part
        assert part["question"] == "Explain normalization"

    plain = "Solve Q1.\n<teacher_reference_answer>Hidden key</teacher_reference_answer>\nAnswer: B"
    cleaned_plain = _sanitize_exam_description_for_student(plain)
    assert "Hidden key" not in cleaned_plain
    assert "Answer: B" not in cleaned_plain


def test_to_response_redacts_student_results_when_hidden_and_exposes_retake():
    sub = SimpleNamespace(
        id=1,
        assignment_id=2,
        student_id=3,
        student=SimpleNamespace(full_name="Ali", email="ali@edu.pk"),
        graded_by=None,
        submission_type="text",
        content="My answer",
        file_name=None,
        status="graded",
        score=88.0,
        feedback="Great work",
        graded_by_id=9,
        submitted_at=datetime.now(timezone.utc),
        graded_at=datetime.now(timezone.utc),
        auto_submitted=False,
        evaluation_metadata=json.dumps({"total_score": 88.0}),
    )
    hidden_assign = SimpleNamespace(show_results_after=False)
    student = SimpleNamespace(role="student")
    prof = SimpleNamespace(role="professor")

    student_resp = _to_response(
        sub, requesting_user=student, assignment=hidden_assign, retake_granted=True
    )
    assert student_resp.score is None
    assert student_resp.evaluation_metadata is None
    assert "published" in (student_resp.feedback or "").lower()
    assert student_resp.can_retake is True
    assert student_resp.retake_granted is True

    prof_resp = _to_response(sub, requesting_user=prof, assignment=hidden_assign)
    assert prof_resp.score == 88.0
    assert prof_resp.feedback == "Great work"


def test_violation_request_accepts_fullscreen_exit_timeout():
    req = ViolationRequest(type="fullscreen_exit_timeout", details="Grace expired")
    assert req.type == "fullscreen_exit_timeout"


@pytest.mark.asyncio
async def test_record_violation_respects_reviewed_strike_baseline():
    attempt = SimpleNamespace(
        id=42,
        assignment_id=5,
        student_id=7,
        submitted_at=None,
        tab_switch_count=4,
        reviewed_strike_baseline=4,
        is_flagged=False,
        flag_reason=None,
    )
    assignment = SimpleNamespace(
        id=5,
        strike_limit_flag=3,
        strike_limit_autosubmit=5,
    )
    db = SimpleNamespace(
        execute=AsyncMock(
            side_effect=[
                SimpleNamespace(scalar_one_or_none=lambda: attempt),
                SimpleNamespace(scalar_one_or_none=lambda: None),
            ]
        ),
        add=lambda obj: None,
        flush=AsyncMock(),
        commit=AsyncMock(),
    )
    res = await record_violation(attempt, assignment, "tab_switch", "Brief switch", db)
    assert attempt.tab_switch_count == 5
    # Effective strikes = 5 - 4 = 1 (< 3 flag, < 5 autosubmit)
    assert res["is_flagged"] is False
    assert res["auto_closed"] is False


def test_fallback_grader_marks_needs_review_and_extracts_part_label():
    prompt = json.dumps({
        "questions": [
            {
                "question": "Q1",
                "parts": [{"part_label": "b", "question": "Define ACID", "marks": 5, "reference_answer": "Atomicity"}],
            }
        ]
    })
    extracted = extract_teacher_reference_answer(prompt)
    assert "Part (b)" in extracted

    eval_result = _fallback_rubric_evaluation(
        assignment_title="Quiz 1",
        assignment_prompt=prompt,
        max_marks=10.0,
        rubric_criteria=[],
        student_submission_content="Atomicity consistency isolation durability explain ACID properties clearly.",
    )
    assert eval_result.needs_review is True
    assert "llm_fallback_used" in eval_result.review_reasons


def test_analytics_schemas_and_distinct_student_count():
    summary = StudentCourseGradeSummary(
        course_id=1,
        midterm_score=16.0,
        final_score=40.0,
        internal_score=24.0,
        total_score=80.0,
        letter_grade="A-",
        is_passing=True,
    )
    assert summary.letter_grade == "A-"
    assert summary.is_passing is True

    dash = AnalyticsDashboardResponse(
        course_id=1,
        total_students=10,
        mean=75.0,
        median=75.0,
        std_dev=5.0,
        distribution=[],
        criterion_scores={"Accuracy": 82.5},
        overall_score=75.0,
        cohort_trend=[],
        at_risk_students=[],
        at_risk_threshold=45.0,
        quiz_weight=10,
        assignment_weight=20,
        midterm_weight=20,
        final_weight=50,
    )
    assert dash.at_risk_threshold == 45.0


@pytest.mark.asyncio
async def test_compute_analytics_uses_distinct_student_count_and_criterion_scores():
    added = []
    db = SimpleNamespace(add=lambda obj: added.append(obj), flush=AsyncMock())
    svc = AnalyticsService(db)
    snap = await svc.compute_analytics(
        course_id=1,
        scores=[80.0, 90.0, 70.0, 85.0],
        total_students_override=2,
        criterion_scores={"Clarity": 88.0},
    )
    assert snap.total_students == 2
    assert snap.criterion_scores == {"Clarity": 88.0}
