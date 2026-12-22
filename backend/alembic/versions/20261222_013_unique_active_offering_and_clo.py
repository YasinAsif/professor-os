"""unique active course offering and unique CLO code per course

Revision ID: 20261222_013
Revises: 20261222_012
Create Date: 2026-12-22

"""
from collections import defaultdict
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "20261222_013"
down_revision: Union[str, Sequence[str], None] = "20261222_012"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

OFFERING_INDEX = "uq_courses_active_offering"
CLO_INDEX = "uq_clos_course_code"


def _with_suffix(value: str, suffix: str, max_len: int) -> str:
    return value[: max_len - len(suffix)] + suffix


def _semester(value: str) -> str:
    return " ".join((value or "").replace("-", " ").split())


def _resolve_duplicate_offerings(bind) -> None:
    """Make active offerings unique without deleting anything.

    Per duplicate group the offering holding students or assignments is kept as is. Every
    other copy is archived when empty (a double-click), or renamed to "Section A-DUP<id>"
    when it holds real work, so an administrator can find and merge it.
    """
    rows = bind.execute(sa.text(
        "SELECT id, code, section, semester FROM courses WHERE is_archived IS NOT TRUE"
    )).fetchall()
    groups = defaultdict(list)
    for row in rows:
        key = ((row.code or "").lower(), (row.section or "").lower(), _semester(row.semester).lower())
        groups[key].append(row)

    for copies in groups.values():
        if len(copies) < 2:
            continue

        def has_work(course_id: int) -> bool:
            return bool(bind.execute(sa.text(
                "SELECT EXISTS (SELECT 1 FROM enrollments WHERE course_id = :id)"
                " OR EXISTS (SELECT 1 FROM assignments WHERE course_id = :id)"
            ), {"id": course_id}).scalar())

        ranked = sorted(copies, key=lambda r: (not has_work(r.id), r.id))
        for extra in ranked[1:]:
            if has_work(extra.id):
                bind.execute(
                    sa.text("UPDATE courses SET section = :section WHERE id = :id"),
                    {"section": _with_suffix(extra.section, f"-DUP{extra.id}", 50), "id": extra.id},
                )
            else:
                bind.execute(sa.text("UPDATE courses SET is_archived = :t WHERE id = :id"),
                             {"t": True, "id": extra.id})


def upgrade() -> None:
    bind = op.get_bind()
    inspector = sa.inspect(bind)

    if inspector.has_table("courses"):
        # One stored spelling: "Spring-2026" -> "Spring 2026".
        for row in bind.execute(sa.text("SELECT id, semester FROM courses")).fetchall():
            canonical = _semester(row.semester)
            if canonical != row.semester:
                bind.execute(sa.text("UPDATE courses SET semester = :s WHERE id = :id"),
                             {"s": canonical, "id": row.id})

        # Each step is safe to repeat; IF NOT EXISTS because SQLite's inspector does not
        # report expression indexes, so a name check alone would miss a retried deploy.
        _resolve_duplicate_offerings(bind)
        op.create_index(
            OFFERING_INDEX,
            "courses",
            [sa.text("lower(code)"), sa.text("lower(section)"), sa.text("replace(lower(semester), '-', ' ')")],
            unique=True,
            if_not_exists=True,
            postgresql_where=sa.text("is_archived IS NOT TRUE"),
            sqlite_where=sa.text("is_archived IS NOT TRUE"),
        )

    if inspector.has_table("clos"):
        # Assignments link to CLOs, so duplicates are renamed ("CLO-1-DUP7"), never deleted.
        seen = set()
        for row in bind.execute(sa.text("SELECT id, course_id, code FROM clos ORDER BY id")).fetchall():
            key = (row.course_id, (row.code or "").lower())
            if key in seen:
                bind.execute(sa.text("UPDATE clos SET code = :code WHERE id = :id"),
                             {"code": _with_suffix(row.code, f"-DUP{row.id}", 20), "id": row.id})
            else:
                seen.add(key)
        op.create_index(CLO_INDEX, "clos", [sa.text("course_id"), sa.text("lower(code)")], unique=True,
                        if_not_exists=True)


def downgrade() -> None:
    op.drop_index(CLO_INDEX, table_name="clos")
    op.drop_index(OFFERING_INDEX, table_name="courses")
