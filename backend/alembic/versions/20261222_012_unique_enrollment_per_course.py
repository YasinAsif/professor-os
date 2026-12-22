"""unique enrollment per course and user

Revision ID: 20261222_012
Revises: 20261209_011
Create Date: 2026-12-22

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "20261222_012"
down_revision: Union[str, Sequence[str], None] = "20261209_011"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

CONSTRAINT = "uq_enrollments_course_user"


def upgrade() -> None:
    """One enrollment row per (course, user); concurrent joins could previously insert two."""
    bind = op.get_bind()
    inspector = sa.inspect(bind)
    if not inspector.has_table("enrollments"):
        return
    existing = {uc["name"] for uc in inspector.get_unique_constraints("enrollments")}
    if CONSTRAINT in existing:
        return

    # Keep the earliest row of any duplicate pair. Submissions and grades reference the
    # student and assignment, not the enrollment row, so no academic data is removed.
    op.execute(
        """
        DELETE FROM enrollments
        WHERE id NOT IN (
            SELECT MIN(id) FROM enrollments GROUP BY course_id, user_id
        )
        """
    )
    with op.batch_alter_table("enrollments") as batch:
        batch.create_unique_constraint(CONSTRAINT, ["course_id", "user_id"])


def downgrade() -> None:
    with op.batch_alter_table("enrollments") as batch:
        batch.drop_constraint(CONSTRAINT, type_="unique")
