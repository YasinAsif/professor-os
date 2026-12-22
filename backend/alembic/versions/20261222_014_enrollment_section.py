"""student's class within a combined course offering

Revision ID: 20261222_014
Revises: 20261222_013
Create Date: 2026-12-22

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "20261222_014"
down_revision: Union[str, Sequence[str], None] = "20261222_013"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    inspector = sa.inspect(op.get_bind())
    if not inspector.has_table("enrollments"):
        return
    if "section" not in {c["name"] for c in inspector.get_columns("enrollments")}:
        op.add_column("enrollments", sa.Column("section", sa.String(50), nullable=True))


def downgrade() -> None:
    op.drop_column("enrollments", "section")
