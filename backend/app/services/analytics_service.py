"""ProfessorOS – Analytics service (grade stats, at-risk detection, HEC grade)."""

import math
import statistics
from datetime import datetime, timedelta, timezone
from typing import Dict, List, Optional

from sqlalchemy import delete, select
from sqlalchemy.orm import selectinload
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.analytics import AnalyticsSnapshot, AtRiskRecord
from app.models.course import Course, Enrollment


# HEC quality rating of a whole class. Students are graded with STUDENT_GRADES instead.
HEC_GRADES = {
    "W": {"min": 80, "label": "World Class"},
    "X": {"min": 60, "label": "Acceptable"},
    "Y": {"min": 40, "label": "Needs Improvement"},
    "Z": {"min": 0, "label": "Below Standard"},
}


def compute_hec_grade(average_score: float) -> tuple:
    """Returns (grade_letter, label) based on average score."""
    for grade, info in HEC_GRADES.items():
        if average_score >= info["min"]:
            return grade, info["label"]
    return "Z", "Below Standard"


# University grading key for undergraduate programs: lowest %, letter, grade point.
STUDENT_GRADES = (
    (85, "A", 4.00), (80, "A-", 3.66), (75, "B+", 3.33), (70, "B", 3.00), (67, "B-", 2.66),
    (64, "C+", 2.33), (60, "C", 2.00), (57, "C-", 1.66), (54, "D+", 1.33), (50, "D", 1.00),
    (0, "F", 0.00),
)


def compute_student_grade(percentage: float) -> tuple[str, float]:
    """Letter and grade point, from the percentage rounded to a whole mark (84.5 counts as 85)."""
    whole = math.floor(percentage + 0.5)  # round() would send 84.5 to 84
    return next((letter, point) for lowest, letter, point in STUDENT_GRADES if whole >= lowest)


def _best_replacements(quizzes: List[tuple], extras: List[tuple]) -> List[tuple]:
    """Which extra quiz should stand in for which normal quiz to help the student most.

    `quizzes` are (id, fraction, weight) and `extras` are (id, fraction). Each extra replaces
    at most one quiz, and only for a gain. Returns (quiz_id, extra_id, marks_gained).
    """
    extras = sorted(extras, key=lambda e: -e[1])
    # best[k]: the most marks gained using the k strongest extras. The strongest extra
    # belongs on the heaviest replaced quiz, so going by weight finds the true best.
    best: List[tuple] = [(0.0, ())]
    for quiz_id, pct, weight in sorted(quizzes, key=lambda q: -q[2]):
        longer = [
            (total + (extras[k][1] - pct) * weight,
             pairs + ((quiz_id, extras[k][0], (extras[k][1] - pct) * weight),))
            for k, (total, pairs) in enumerate(best) if k < len(extras)
        ]
        best = [
            max((option for option in (keep, swap) if option), key=lambda option: option[0])
            for keep, swap in zip(best + [None], [None] + longer)
            if keep or swap
        ]
    return [pair for pair in max(best, key=lambda option: option[0])[1] if pair[2] > 1e-9]


def compute_student_course_grade(
    assignments,
    submissions,
    *,
    submitted_ids: Optional[set] = None,
    now: Optional[datetime] = None,
    midterm_weight: float = 20.0,
    final_weight: float = 50.0,
    internal_cap: float = 30.0,
) -> dict:
    """Single unified HEC course grade calculator.

    Produces Midterm (/20), Final (/50), Internal (/30), Total (/100),
    letter grade, grade point and pass status from graded submissions.

    `total_score` is marks collected out of 100. `current_percentage` is the grade so
    far: marks collected out of `graded_weight`, the course marks decided up to now, so
    an ungraded final does not read as a zero. The letter and pass status follow it.
    With `submitted_ids` (everything the student handed in, graded or not), work whose
    deadline passed without a submission counts as zero.
    A practice quiz never counts. An extra quiz replaces a weaker normal quiz when that
    helps the student, so skipping it or doing badly in it costs nothing.
    """
    now = now or datetime.now(timezone.utc)

    def _missed(a) -> bool:
        if submitted_ids is None or getattr(a, "id", None) in submitted_ids:
            return False
        if getattr(getattr(a, "status", None), "value", getattr(a, "status", None)) == "closed":
            return True
        deadline = getattr(a, "deadline", None)
        if deadline is None or getattr(a, "allow_late", False):
            return False
        if deadline.tzinfo is None:
            deadline = deadline.replace(tzinfo=timezone.utc)
        return deadline < now

    latest_sub_by_aid = {}
    for s in submissions:
        status_val = getattr(getattr(s, "status", None), "value", getattr(s, "status", None))
        if status_val != "graded" or getattr(s, "score", None) is None:
            continue
        aid = getattr(s, "assignment_id", None)
        if aid is None:
            continue
        prev = latest_sub_by_aid.get(aid)
        if prev is None:
            latest_sub_by_aid[aid] = s
        else:
            prev_ts = getattr(prev, "submitted_at", None) or datetime.min.replace(tzinfo=timezone.utc)
            cur_ts = getattr(s, "submitted_at", None) or datetime.min.replace(tzinfo=timezone.utc)
            if prev_ts.tzinfo is None:
                prev_ts = prev_ts.replace(tzinfo=timezone.utc)
            if cur_ts.tzinfo is None:
                cur_ts = cur_ts.replace(tzinfo=timezone.utc)
            if (cur_ts, getattr(s, "id", 0) or 0) >= (prev_ts, getattr(prev, "id", 0) or 0):
                latest_sub_by_aid[aid] = s

    midterm_score = 0.0
    final_score = 0.0
    weighted_internal_sum = 0.0
    weighted_internal_budget = 0.0
    unweighted_internal_pcts: List[float] = []
    quizzes: List[tuple] = []
    extras: List[tuple] = []
    midterm_decided = final_decided = False

    for a in assignments:
        aid = getattr(a, "id", None)
        sub = latest_sub_by_aid.get(aid)
        counting = getattr(a, "counting", None)
        if counting == "practice" or (counting == "extra" and sub is None):
            continue
        if sub is None and not _missed(a):
            continue
        max_m = float(getattr(a, "max_marks", None) or 100.0)
        if max_m <= 0:
            max_m = 100.0
        earned = float(getattr(sub, "score", 0.0) or 0.0)
        pct = min(1.0, max(0.0, earned / max_m))
        cat = (getattr(a, "category", None) or "assignment").lower()

        if counting == "extra":
            extras.append((aid, pct))
        elif cat == "midterm":
            midterm_decided = True
            midterm_score = max(midterm_score, round(pct * midterm_weight, 1))
        elif cat == "final":
            final_decided = True
            final_score = max(final_score, round(pct * final_weight, 1))
        else:
            w = float(getattr(a, "weightage", None) or 0.0)
            if cat == "quiz":
                quizzes.append((aid, pct, w))
            if w > 0:
                weighted_internal_sum += pct * w
                weighted_internal_budget += w
            else:
                unweighted_internal_pcts.append(pct)

    remaining_budget = max(0.0, internal_cap - weighted_internal_budget)
    if unweighted_internal_pcts:
        internal_raw = weighted_internal_sum + (
            (sum(unweighted_internal_pcts) / len(unweighted_internal_pcts)) * remaining_budget
        )
    else:
        internal_raw = weighted_internal_sum

    # Quizzes without a weightage share what is left of the internal marks equally.
    shared = remaining_budget / len(unweighted_internal_pcts) if unweighted_internal_pcts else 0.0
    replaced = _best_replacements([(qid, pct, w or shared) for qid, pct, w in quizzes], extras)
    internal_raw += sum(gain for _, _, gain in replaced)

    internal_raw = min(internal_raw, internal_cap)
    internal_score = round(internal_raw, 1)
    total_score = round(midterm_score + final_score + internal_score, 1)

    internal_decided = internal_cap if unweighted_internal_pcts else min(weighted_internal_budget, internal_cap)
    graded_weight = (
        (midterm_weight if midterm_decided else 0.0)
        + (final_weight if final_decided else 0.0)
        + internal_decided
    )
    current_percentage = (
        min(100.0, round((midterm_score + final_score + internal_raw) / graded_weight * 100.0, 1)) if graded_weight > 0 else None
    )
    letter_grade, grade_point = (
        compute_student_grade(current_percentage) if current_percentage is not None else ("N/A", None)
    )
    return {
        "midterm_score": midterm_score,
        "final_score": final_score,
        "internal_score": internal_score,
        "total_score": total_score,
        "letter_grade": letter_grade,
        "grade_point": grade_point,
        "is_passing": letter_grade not in ("N/A", "F"),
        "midterm_graded": midterm_decided,
        "final_graded": final_decided,
        "graded_weight": round(graded_weight, 1),
        "current_percentage": current_percentage,
        "replaced_quizzes": {quiz_id: extra_id for quiz_id, extra_id, _ in replaced},
    }


class AnalyticsService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def compute_analytics(
        self,
        course_id: int,
        scores: List[float],
        *,
        total_students_override: Optional[int] = None,
        criterion_scores: Optional[Dict[str, float]] = None,
    ) -> AnalyticsSnapshot:
        """Compute and store analytics snapshot from a list of scores."""
        # Keep snapshots append-only so concurrent refreshes cannot erase the
        # last known result before a replacement is committed. Readers use the
        # newest computed_at value.
        if not scores:
            snapshot = AnalyticsSnapshot(
                course_id=course_id, mean=0, median=0, std_dev=0,
                total_students=total_students_override or 0,
                dist_buckets={}, criterion_scores=criterion_scores or {},
                hec_grade=None,
            )
            self.db.add(snapshot)
            await self.db.flush()
            return snapshot

        mean = statistics.mean(scores)
        median = statistics.median(scores)
        std_dev = statistics.stdev(scores) if len(scores) > 1 else 0.0

        # Distribution buckets
        buckets = {"0-20": 0, "21-40": 0, "41-60": 0, "61-80": 0, "81-100": 0}
        for score in scores:
            if score <= 20:
                buckets["0-20"] += 1
            elif score <= 40:
                buckets["21-40"] += 1
            elif score <= 60:
                buckets["41-60"] += 1
            elif score <= 80:
                buckets["61-80"] += 1
            else:
                buckets["81-100"] += 1

        grade, label = compute_hec_grade(mean)

        snapshot = AnalyticsSnapshot(
            course_id=course_id, mean=round(mean, 2), median=round(median, 2),
            std_dev=round(std_dev, 2),
            total_students=total_students_override if total_students_override is not None else len(scores),
            dist_buckets=buckets, criterion_scores=criterion_scores or {}, hec_grade=grade,
        )
        self.db.add(snapshot)
        await self.db.flush()
        return snapshot

    async def get_latest_snapshot(self, course_id: int) -> Optional[AnalyticsSnapshot]:
        result = await self.db.execute(
            select(AnalyticsSnapshot)
            .where(AnalyticsSnapshot.course_id == course_id)
            .order_by(AnalyticsSnapshot.computed_at.desc())
            .limit(1)
        )
        return result.scalar_one_or_none()

    async def detect_at_risk_students(
        self, course_id: int, threshold: float,
        student_scores: Dict[int, float],
        *,
        reason_overrides: Optional[Dict[int, str]] = None,
    ) -> List[AtRiskRecord]:
        """Flag students below the at-risk threshold."""
        records = []
        # Reconcile the complete course set first so recovered students do not
        # retain stale warnings from a previous analytics run.
        await self.db.execute(
            delete(AtRiskRecord).where(AtRiskRecord.course_id == course_id)
        )
        for student_id, avg_score in student_scores.items():
            reasons = []
            if reason_overrides and student_id in reason_overrides:
                reasons.append(reason_overrides[student_id])
            elif avg_score < threshold:
                reasons.append("Low Average")
            if reasons:
                record = AtRiskRecord(
                    course_id=course_id, student_id=student_id,
                    reason=", ".join(reasons), average_score=avg_score,
                )
                self.db.add(record)
                records.append(record)
        await self.db.flush()
        return records

    async def get_at_risk_students(self, course_id: int) -> List[AtRiskRecord]:
        result = await self.db.execute(
            select(AtRiskRecord)
            .options(selectinload(AtRiskRecord.student))
            .where(AtRiskRecord.course_id == course_id)
            .order_by(AtRiskRecord.detected_at.desc())
        )
        all_records = result.scalars().all()
        seen_students = set()
        deduped = []
        for r in all_records:
            if r.student_id not in seen_students:
                seen_students.add(r.student_id)
                deduped.append(r)
        return deduped

    async def compute_analytics_from_db(self, course_id: int) -> Optional[AnalyticsSnapshot]:
        """Compute analytics from actual graded submission scores stored in the DB, normalized by max_marks."""
        import json
        from sqlalchemy import text
        score_result = await self.db.execute(
            text(
                "SELECT s.score, a.max_marks, s.student_id, s.evaluation_metadata FROM submissions s "
                "JOIN assignments a ON a.id = s.assignment_id "
                "WHERE a.course_id = :cid AND s.status = 'graded' AND s.score IS NOT NULL "
                "AND a.counting = 'normal'"  # an optional quiz must not pull an average down
            ),
            {"cid": course_id},
        )
        rows = score_result.fetchall()
        student_scores_map: Dict[int, List[float]] = {}
        criterion_pcts: Dict[str, List[float]] = {}
        for r in rows:
            raw_score = float(r[0])
            max_m = float(r[1]) if r[1] and float(r[1]) > 0 else 100.0
            pct = min(100.0, max(0.0, (raw_score / max_m) * 100.0))
            sid = int(r[2])
            student_scores_map.setdefault(sid, []).append(pct)
            raw_meta = r[3] if len(r) > 3 else None
            if raw_meta:
                try:
                    meta = json.loads(raw_meta) if isinstance(raw_meta, str) else raw_meta
                    for ce in (meta.get("criteria_evaluations") or []):
                        c_name = ce.get("criterion_name") or ce.get("name")
                        c_max = float(ce.get("max_score") or 0)
                        c_awarded = float(ce.get("score_awarded") or 0)
                        if c_name and c_max > 0:
                            criterion_pcts.setdefault(c_name, []).append(
                                min(100.0, max(0.0, (c_awarded / c_max) * 100.0))
                            )
                except Exception:
                    pass

        aggregated_criteria = {
            name: round(statistics.mean(vals), 1)
            for name, vals in criterion_pcts.items()
            if vals
        }

        # One average per student, so the class figures count people and not marked papers.
        student_scores = {
            sid: round(statistics.mean(pct_list), 2)
            for sid, pct_list in student_scores_map.items()
        }

        snapshot = await self.compute_analytics(
            course_id,
            list(student_scores.values()),
            criterion_scores=aggregated_criteria,
        )

        from app.models.course import Course, DEFAULT_AT_RISK_THRESHOLD
        from app.models.assignment import Assignment
        from app.models.submission import Submission
        course = await self.db.get(Course, course_id)
        threshold = (course.at_risk_threshold if course else None) or DEFAULT_AT_RISK_THRESHOLD

        # Also flag enrolled students with 0 graded submissions when at least one
        # published assignment deadline has already passed.
        reason_overrides: Dict[int, str] = {}
        try:
            now = datetime.now(timezone.utc)
            past_res = await self.db.execute(
                select(Assignment.id).where(
                    Assignment.course_id == course_id,
                    Assignment.status != "draft",
                    Assignment.counting == "normal",
                    Assignment.deadline.is_not(None),
                    Assignment.deadline < now,
                ).limit(1)
            )
            has_past_deadline = (
                hasattr(past_res, "scalar_one_or_none")
                and past_res.scalar_one_or_none() is not None
            )
            if has_past_deadline:
                enroll_res = await self.db.execute(
                    select(Enrollment.user_id).where(
                        Enrollment.course_id == course_id,
                        Enrollment.role == "student",
                    )
                )
                if hasattr(enroll_res, "scalars"):
                    # Work that is only waiting to be marked is not low participation.
                    waiting_res = await self.db.execute(
                        select(Submission.student_id)
                        .join(Assignment, Assignment.id == Submission.assignment_id)
                        .where(Assignment.course_id == course_id)
                    )
                    submitted_sids = set(waiting_res.scalars().all())
                    for enrolled_sid in enroll_res.scalars().all():
                        if enrolled_sid not in student_scores and enrolled_sid not in submitted_sids:
                            student_scores[enrolled_sid] = 0.0
                            reason_overrides[enrolled_sid] = "No Submissions / Low Participation"
        except Exception:
            pass

        if student_scores:
            if reason_overrides:
                await self.detect_at_risk_students(
                    course_id, threshold, student_scores, reason_overrides=reason_overrides
                )
            else:
                await self.detect_at_risk_students(course_id, threshold, student_scores)

        return snapshot

