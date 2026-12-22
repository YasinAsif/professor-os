"""how a quiz counts: normal, extra or practice

Revision ID: 20261222_015
Revises: 20261222_014
Create Date: 2026-12-22

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "20261222_015"
down_revision: Union[str, Sequence[str], None] = "20261222_014"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    inspector = sa.inspect(op.get_bind())
    if not inspector.has_table("assignments"):
        return
    if "counting" not in {c["name"] for c in inspector.get_columns("assignments")}:
        op.add_column(
            "assignments",
            sa.Column("counting", sa.String(16), nullable=False, server_default="normal"),
        )


def downgrade() -> None:
    op.drop_column("assignments", "counting")
