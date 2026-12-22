"""ProfessorOS – Analytics endpoints (M-07)."""

from datetime import datetime, timezone
import asyncio
from typing import Annotated, Optional

from fastapi import APIRouter, Depends, HTTPException, Response, Query
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.auth_guards import verify_course_staff_access
from app.core.dependencies import get_current_user, require_roles
from app.db.base import get_db
from app.models.course import DEFAULT_AT_RISK_THRESHOLD, same_semester
from app.models.user import User
from app.schemas.analytics import (
    AnalyticsDashboardResponse, AtRiskStudentResponse,
    CloAttainmentItem, CohortTrendPoint, DistributionBucket,
)
from app.services.analytics_service import (
    AnalyticsService, compute_hec_grade, compute_student_course_grade,
)
from app.services.cache_service import cache_get, cache_set
from app.services.course_service import CourseService

router = APIRouter(tags=["Analytics"])


@router.get("/courses/{course_id}/analytics", response_model=AnalyticsDashboardResponse)
async def get_analytics(
    course_id: int,
    user: Annotated[User, Depends(get_current_user)],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Get full analytics dashboard for a course (Redis-cached, 5-min TTL). Staff only."""
    caller_role = getattr(user.role, "value", user.role)
    if caller_role == "student":
        raise HTTPException(
            status_code=403,
            detail="Analytics dashboard is restricted to course instructors and administrators.",
        )

    cache_key = f"analytics:{course_id}"

    # Verify staff access (admin, course professor owner, or enrolled course TA)
    await verify_course_staff_access(db, course_id, user, allow_ta=True)
    from app.models.course import Course
    course = await db.get(Course, course_id)
    if not course:
        raise HTTPException(status_code=404, detail="Course not found.")

    # Try cache first
    cached = await cache_get(cache_key)
    if cached is not None:
        return AnalyticsDashboardResponse(**cached)

    # Compute from real DB data
    analytics_svc = AnalyticsService(db)
    snapshot = await analytics_svc.compute_analytics_from_db(course_id)

    # At-risk records fetched first; enriched after student component scores load
    at_risk_records = await analytics_svc.get_at_risk_students(course_id)

    # Build distribution
    distribution = []
    if snapshot and snapshot.dist_buckets:
        for label, count in snapshot.dist_buckets.items():
            distribution.append(DistributionBucket(label=label, count=count))

    overall = snapshot.mean if snapshot else 0.0
    hec_grade, hec_label = compute_hec_grade(overall)

    # Build cohort trend from real graded submissions per assignment
    cohort_trend: list[CohortTrendPoint] = []
    try:
        from sqlalchemy import text
        trend_result = await db.execute(
            text(
                "SELECT a.id, a.title, "
                "AVG(CASE WHEN a.max_marks > 0 THEN (s.score / a.max_marks) * 100.0 ELSE s.score END), "
                "MAX(s.graded_at) "
                "FROM submissions s "
                "JOIN assignments a ON a.id = s.assignment_id "
                "WHERE a.course_id = :cid AND s.status = 'graded' AND s.score IS NOT NULL "
                "GROUP BY a.id, a.title ORDER BY MAX(s.graded_at) ASC"
            ),
            {"cid": course_id},
        )
        for row in trend_result.fetchall():
            cohort_trend.append(CohortTrendPoint(
                assignment_id=row[0],
                assignment_title=row[1],
                average_score=round(float(row[2]), 2),
                date=row[3],
            ))
    except Exception:
        pass

    # Compute unified cohort breakdown: Midterm (/20), Final (/50), Internal (/30), Total (/100)
    midterm_score = 0.0
    final_score = 0.0
    internal_score = 0.0
    total_score = 0.0
    assignments: list = []
    subs_by_student: dict[int, list] = {}
    subs_by_assignment: dict[int, list] = {}
    student_grades_map: dict[int, dict] = {}
    try:
        from sqlalchemy import select
        from app.models.assignment import Assignment
        from app.models.submission import Submission

        assign_res = await db.execute(
            select(Assignment).where(
                Assignment.course_id == course_id,
                Assignment.status != "draft",
                Assignment.counting != "practice",
            )
        )
        assignments = list(assign_res.scalars().all())
        aids = [a.id for a in assignments]
        if aids:
            subs_res = await db.execute(
                select(Submission).where(
                    Submission.assignment_id.in_(aids),
                    Submission.status == "graded",
                    Submission.score.is_not(None),
                )
            )
            for s in subs_res.scalars().all():
                subs_by_student.setdefault(s.student_id, []).append(s)
                subs_by_assignment.setdefault(s.assignment_id, []).append(s)

            # Missed work counts as zero here too, so teachers see the grade students see.
            handed_in: dict[int, set] = {}
            for sid, aid in await db.execute(
                select(Submission.student_id, Submission.assignment_id).where(Submission.assignment_id.in_(aids))
            ):
                handed_in.setdefault(sid, set()).add(aid)
            student_grades_map = {
                sid: compute_student_course_grade(assignments, s_list, submitted_ids=handed_in.get(sid, set()))
                for sid, s_list in subs_by_student.items()
            }
            grades = [g for g in student_grades_map.values() if g["current_percentage"] is not None]
            if grades:
                n_stu = len(grades)
                # A student whose exam is not marked yet has no mark, not a zero.
                midterms = [g["midterm_score"] for g in grades if g["midterm_graded"]]
                finals = [g["final_score"] for g in grades if g["final_graded"]]
                midterm_score = round(sum(midterms) / len(midterms), 1) if midterms else 0.0
                final_score = round(sum(finals) / len(finals), 1) if finals else 0.0
                internal_score = round(sum(g["internal_score"] for g in grades) / n_stu, 1)
                total_score = round(sum(g["total_score"] for g in grades) / n_stu, 1)
    except Exception:
        pass

    at_risk = []
    for r in at_risk_records:
        stu_grade = student_grades_map.get(r.student_id)
        stu_subs = subs_by_student.get(r.student_id, [])
        at_risk.append(
            AtRiskStudentResponse(
                student_id=r.student_id,
                student_name=r.student.full_name if r.student else f"Student #{r.student_id}",
                student_email=r.student.email if r.student else "",
                average_score=r.average_score,
                last_submission=r.last_submission,
                reason=r.reason,
                detected_at=r.detected_at,
                midterm_score=stu_grade["midterm_score"] if stu_grade else None,
                final_score=stu_grade["final_score"] if stu_grade else None,
                internal_score=stu_grade["internal_score"] if stu_grade else None,
                total_score=stu_grade["total_score"] if stu_grade else None,
                graded_assignments=len({s.assignment_id for s in stu_subs}),
            )
        )

    clo_attainment: list[CloAttainmentItem] = []
    try:
        from sqlalchemy import select
        from app.models.assignment import assignment_clo_table
        from app.models.course import CLO

        clos_res = await db.execute(
            select(CLO).where(CLO.course_id == course_id).order_by(CLO.code.asc(), CLO.id.asc())
        )
        clos = list(clos_res.scalars().all())
        assign_map = {a.id: a for a in assignments}
        aids_all = list(assign_map.keys())
        clo_to_aids: dict[int, list[int]] = {}
        if clos and aids_all:
            links_res = await db.execute(
                select(
                    assignment_clo_table.c.clo_id,
                    assignment_clo_table.c.assignment_id,
                ).where(assignment_clo_table.c.assignment_id.in_(aids_all))
            )
            for clo_id_row, aid_row in links_res.all():
                clo_to_aids.setdefault(clo_id_row, []).append(aid_row)

        for clo in clos:
            linked_aids = clo_to_aids.get(clo.id, [])
            pcts: list[float] = []
            for aid_item in linked_aids:
                a_obj = assign_map.get(aid_item)
                max_m = float(getattr(a_obj, "max_marks", None) or 100.0)
                if max_m <= 0:
                    max_m = 100.0
                for sub in subs_by_assignment.get(aid_item, []):
                    score_val = float(sub.score or 0.0)
                    pcts.append(min(100.0, max(0.0, (score_val / max_m) * 100.0)))
            avg_pct = round(sum(pcts) / len(pcts), 1) if pcts else 0.0
            pass_pct = (
                round(sum(1 for p in pcts if p >= 50.0) / len(pcts) * 100.0, 1)
                if pcts
                else 0.0
            )
            clo_attainment.append(
                CloAttainmentItem(
                    clo_id=clo.id,
                    clo_code=clo.code,
                    clo_description=clo.description,
                    assignment_count=len(linked_aids),
                    graded_submissions=len(pcts),
                    average_pct=avg_pct,
                    passing_pct=pass_pct,
                )
            )
    except Exception:
        pass

    response = AnalyticsDashboardResponse(
        course_id=course_id,
        semester=course.semester,
        total_students=snapshot.total_students if snapshot else 0,
        enrolled_students=sum(1 for e in course.enrollments if e.role == "student"),
        midterm_graded=any(g["midterm_graded"] for g in student_grades_map.values()),
        final_graded=any(g["final_graded"] for g in student_grades_map.values()),
        mean=snapshot.mean if snapshot else 0.0,
        median=snapshot.median if snapshot else 0.0,
        std_dev=snapshot.std_dev if snapshot else 0.0,
        distribution=distribution,
        criterion_scores=snapshot.criterion_scores if snapshot and snapshot.criterion_scores else {},
        hec_grade=hec_grade if snapshot and snapshot.total_students > 0 else "—",
        hec_grade_label=hec_label if snapshot and snapshot.total_students > 0 else "No data yet",
        overall_score=overall,
        cohort_trend=cohort_trend,
        at_risk_students=at_risk,
        at_risk_threshold=float(getattr(course, "at_risk_threshold", None) or DEFAULT_AT_RISK_THRESHOLD),
        quiz_weight=course.quiz_weight,
        assignment_weight=course.assignment_weight,
        midterm_weight=course.midterm_weight,
        final_weight=course.final_weight,
        midterm_score=midterm_score,
        final_score=final_score,
        internal_score=internal_score,
        total_score=total_score,
        clo_attainment=clo_attainment,
        computed_at=snapshot.computed_at if snapshot else None,
    )

    # Cache the response
    await cache_set(cache_key, response.model_dump())
    return response


@router.post("/courses/{course_id}/analytics/refresh")
async def refresh_analytics(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    threshold: Optional[float] = None,
):
    """Force recompute analytics for a course from real submission data."""
    course_svc = CourseService(db)
    try:
        course = await course_svc.verify_course_management_access(course_id, user)
    except (ValueError, PermissionError) as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    if threshold is not None:
        if threshold < 0 or threshold > 100:
            raise HTTPException(status_code=422, detail="Threshold must be between 0 and 100.")
        course.at_risk_threshold = float(threshold)
        await db.flush()
    from app.services.cache_service import cache_delete
    await cache_delete(f"analytics:{course_id}")
    await cache_delete(f"course:{course_id}")
    analytics_svc = AnalyticsService(db)
    await analytics_svc.compute_analytics_from_db(course_id)
    await db.commit()
    return {"message": "Analytics refreshed from live submission data."}



@router.get("/courses/{course_id}/analytics/at-risk", response_model=list[AtRiskStudentResponse])
async def get_at_risk(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    course_svc = CourseService(db)
    try:
        await course_svc.verify_course_management_access(course_id, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc

    svc = AnalyticsService(db)
    records = await svc.get_at_risk_students(course_id)
    return [
        AtRiskStudentResponse(
            student_id=r.student_id,
            student_name=r.student.full_name if r.student else "Unknown",
            student_email=r.student.email if r.student else "",
            average_score=r.average_score,
            last_submission=r.last_submission,
            reason=r.reason,
            detected_at=r.detected_at,
        )
        for r in records
    ]


@router.get("/courses/{course_id}/analytics/pdf")
async def export_analytics_pdf(
    course_id: int,
    user: Annotated[User, Depends(require_roles("professor", "admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
):
    """Generate and export a beautiful HEC compliance & cohort analytics report PDF."""
    course_svc = CourseService(db)
    try:
        course = await course_svc.verify_course_management_access(course_id, user)
    except PermissionError as exc:
        raise HTTPException(status_code=403, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=404, detail=str(exc)) from exc

    analytics_svc = AnalyticsService(db)
    snapshot = await analytics_svc.get_latest_snapshot(course_id)
    if not snapshot:
        snapshot = await analytics_svc.compute_analytics_from_db(course_id)

    import html as html_lib
    at_risk_records = await analytics_svc.get_at_risk_students(course_id)
    hec_grade, hec_label = compute_hec_grade(snapshot.mean)
    enrolled_count = sum(1 for e in course.enrollments if e.role == "student")
    c_title = html_lib.escape(course.title or "")
    c_code = html_lib.escape(course.code or "")
    c_semester = html_lib.escape(course.semester or "")

    html_content = f"""<!DOCTYPE html>
<html>
<head>
    <meta charset="utf-8">
    <title>HEC Cohort Analytics Report – {c_title}</title>
    <style>
        @page {{
            size: A4;
            margin: 20mm;
            @bottom-right {{
                content: counter(page);
                font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif;
                font-size: 9pt;
                color: #718096;
            }}
        }}
        body {{
            font-family: 'Helvetica Neue', Helvetica, Arial, sans-serif;
            color: #2D3748;
            line-height: 1.5;
            margin: 0;
        }}
        .header {{
            border-bottom: 2px solid #4F46E5;
            padding-bottom: 15px;
            margin-bottom: 25px;
        }}
        .header h1 {{
            font-size: 22pt;
            color: #4F46E5;
            margin: 0 0 5px 0;
        }}
        .header h2 {{
            font-size: 14pt;
            color: #718096;
            margin: 0;
            font-weight: normal;
        }}
        .meta-grid {{
            display: table;
            width: 100%;
            margin-bottom: 30px;
            border-collapse: collapse;
        }}
        .meta-row {{
            display: table-row;
        }}
        .meta-cell {{
            display: table-cell;
            width: 25%;
            padding: 15px 10px;
            background-color: #F8FAFC;
            border: 1px solid #E2E8F0;
            text-align: center;
        }}
        .meta-cell .label {{
            font-size: 8pt;
            color: #64748B;
            text-transform: uppercase;
            margin-bottom: 6px;
            font-weight: bold;
            letter-spacing: 0.5px;
        }}
        .meta-cell .value {{
            font-size: 14pt;
            color: #0F172A;
            font-weight: bold;
        }}
        .section {{
            margin-bottom: 30px;
        }}
        .section h3 {{
            font-size: 13pt;
            border-bottom: 1px solid #E2E8F0;
            padding-bottom: 6px;
            margin-top: 0;
            margin-bottom: 15px;
            color: #4F46E5;
        }}
        table {{
            width: 100%;
            border-collapse: collapse;
            margin-bottom: 20px;
        }}
        th {{
            background-color: #F1F5F9;
            color: #475569;
            font-weight: bold;
            text-align: left;
            padding: 10px;
            font-size: 9pt;
            border-bottom: 2px solid #CBD5E1;
            text-transform: uppercase;
            letter-spacing: 0.5px;
        }}
        td {{
            padding: 10px;
            font-size: 9.5pt;
            border-bottom: 1px solid #E2E8F0;
        }}
        .badge {{
            display: inline-block;
            padding: 3px 8px;
            border-radius: 4px;
            font-size: 8pt;
            font-weight: bold;
            text-transform: uppercase;
        }}
        .badge-danger {{ background-color: #FEE2E2; color: #991B1B; }}
    </style>
</head>
<body>
    <div class="header">
        <h1>HEC Cohort Analytics & Compliance Report</h1>
        <h2>Course: {c_code} – {c_title} ({c_semester})</h2>
    </div>
    
    <div class="meta-grid">
        <div class="meta-row">
            <div class="meta-cell">
                <div class="label">HEC Compliance Grade</div>
                <div class="value">{hec_grade} ({hec_label})</div>
            </div>
            <div class="meta-cell">
                <div class="label">Cohort Average</div>
                <div class="value">{snapshot.mean}%</div>
            </div>
            <div class="meta-cell">
                <div class="label">Median Score</div>
                <div class="value">{snapshot.median}%</div>
            </div>
            <div class="meta-cell">
                <div class="label">Total Enrolled</div>
                <div class="value">{enrolled_count}</div>
            </div>
        </div>
    </div>

    <div class="section">
        <h3>HEC Standard Mark Distribution</h3>
        <table>
            <thead>
                <tr>
                    <th>Grade/Score Range</th>
                    <th>Student Count</th>
                </tr>
            </thead>
            <tbody>"""
    if snapshot.dist_buckets:
        for bucket, count in snapshot.dist_buckets.items():
            html_content += f"""
                <tr>
                    <td>{bucket}%</td>
                    <td>{count}</td>
                </tr>"""
    html_content += f"""
            </tbody>
        </table>
    </div>

    <div class="section">
        <h3>HEC Assessment Criteria Performance</h3>
        <table>
            <thead>
                <tr>
                    <th>Assessment Area / Criterion</th>
                    <th>Average Score</th>
                </tr>
            </thead>
            <tbody>"""
    criteria = snapshot.criterion_scores if snapshot and snapshot.criterion_scores else {}
    if not criteria:
        html_content += """
            <tr>
                <td colspan="2" style="text-align: center; color: #64748B; padding: 15px;">No rubric criteria evaluations recorded yet for this cohort.</td>
            </tr>"""
    else:
        for c_name, c_score in criteria.items():
            html_content += f"""
                <tr>
                    <td>{html_lib.escape(str(c_name))}</td>
                    <td>{c_score}%</td>
                </tr>"""
    html_content += f"""
            </tbody>
        </table>
    </div>

    <div class="section">
        <h3>At-Risk Students Identification</h3>
        <table>
            <thead>
                <tr>
                    <th>Student Name</th>
                    <th>Email</th>
                    <th>Average Score</th>
                    <th>Flags / Risk Reason</th>
                </tr>
            </thead>
            <tbody>"""
    if not at_risk_records:
        html_content += """
            <tr>
                <td colspan="4" style="text-align: center; color: #64748B; padding: 20px;">No at-risk students identified. Status is optimal.</td>
            </tr>"""
    else:
        for r in at_risk_records:
            s_name = html_lib.escape(r.student.full_name if r.student else f"Student #{r.student_id}")
            s_email = html_lib.escape(r.student.email if r.student else "")
            r_reason = html_lib.escape(r.reason or "")
            html_content += f"""
                <tr>
                    <td>{s_name}</td>
                    <td>{s_email}</td>
                    <td>{r.average_score}%</td>
                    <td><span class="badge badge-danger">{r_reason}</span></td>
                </tr>"""
    html_content += """
            </tbody>
        </table>
    </div>
</body>
</html>"""

    clean_code = "".join(c if c.isalnum() or c in "-_" else "_" for c in (course.code or "course"))
    pdf_bytes = await asyncio.to_thread(_render_report_pdf, html_content)
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f"attachment; filename=HEC_Report_{clean_code}.pdf"},
    )


def _render_report_pdf(html: str) -> bytes:
    """WeasyPrint gives the best layout but needs system libraries that plain Azure App
    Service and Windows lack; PyMuPDF then renders the same HTML with simpler styling."""
    try:
        from weasyprint import HTML

        return HTML(string=html).write_pdf()
    except Exception:
        import io

        import fitz

        buffer = io.BytesIO()
        page = fitz.paper_rect("a4")
        area = page + (56, 56, -56, -56)
        story = fitz.Story(html=html)
        writer = fitz.DocumentWriter(buffer)
        more = True
        while more:
            device = writer.begin_page(page)
            more, _ = story.place(area)
            story.draw(device)
            writer.end_page()
        writer.close()
        return buffer.getvalue()


@router.get("/courses/master/{master_course_id}/parity")
async def get_master_course_parity(
    master_course_id: int,
    user: Annotated[User, Depends(require_roles("admin"))],
    db: Annotated[AsyncSession, Depends(get_db)],
    semester: Optional[str] = Query(None),
):
    """Admin only: Compare mean, median, HEC grade, and at-risk counts across sections of a MasterCourse."""
    from sqlalchemy import func, select
    from sqlalchemy.orm import selectinload
    from app.models.course import Course, Enrollment, MasterCourse

    mc = await db.get(MasterCourse, master_course_id)
    if not mc:
        raise HTTPException(status_code=404, detail="Master course not found.")

    stmt = (
        select(Course)
        .options(selectinload(Course.professor))
        .where(
            Course.master_course_id == master_course_id,
            Course.is_archived.isnot(True),
        )
        .order_by(Course.semester.desc(), Course.section.asc())
    )
    if semester and semester.strip():
        stmt = stmt.where(same_semester(Course.semester, semester))

    sec_res = await db.execute(stmt)
    offerings = list(sec_res.scalars().unique().all())

    analytics_svc = AnalyticsService(db)
    sections_payload = []
    means_with_data = []

    for c in offerings:
        snap = await analytics_svc.get_latest_snapshot(c.id)
        if not snap:
            snap = await analytics_svc.compute_analytics_from_db(c.id)
        at_risk = await analytics_svc.get_at_risk_students(c.id)

        stu_cnt_res = await db.execute(
            select(func.count(Enrollment.id)).where(
                Enrollment.course_id == c.id,
                Enrollment.role == "student",
            )
        )
        enrolled_students = int(stu_cnt_res.scalar() or 0)
        mean_val = round(float(snap.mean or 0.0), 2) if snap else 0.0
        median_val = round(float(snap.median or 0.0), 2) if snap else 0.0
        has_data = bool(snap and snap.total_students > 0)
        if has_data:
            means_with_data.append(mean_val)

        sections_payload.append({
            "course_id": c.id,
            "section": c.section,
            "departments": c.departments,
            "semester": c.semester,
            "professor_id": c.professor_id,
            "professor_name": c.professor.full_name if c.professor else "Instructor",
            "enrolled_students": enrolled_students,
            "graded_students": snap.total_students if snap else 0,
            "mean": mean_val,
            "median": median_val,
            "hec_grade": snap.hec_grade if has_data else "—",
            "at_risk_count": len(at_risk),
        })

    max_mean_spread = (
        round(max(means_with_data) - min(means_with_data), 2)
        if len(means_with_data) >= 2
        else 0.0
    )
    return {
        "master_course_id": mc.id,
        "code": mc.code,
        "title": mc.title,
        "semester": semester,
        "sections": sections_payload,
        "max_mean_spread": max_mean_spread,
        "parity_warning": len(means_with_data) >= 2 and max_mean_spread > 15.0,
    }
