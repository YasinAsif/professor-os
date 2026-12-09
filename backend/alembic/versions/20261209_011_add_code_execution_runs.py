"""add_code_execution_runs

Revision ID: 20261209_011
Revises: 20261104_010
Create Date: 2026-12-09 21:40:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = "20261209_011"
down_revision: Union[str, Sequence[str], None] = "20261104_010"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "code_execution_runs",
        sa.Column("id", sa.Integer(), autoincrement=True, nullable=False),
        sa.Column("assignment_id", sa.Integer(), nullable=True),
        sa.Column("user_id", sa.Integer(), nullable=False),
        sa.Column("attempt_id", sa.Integer(), nullable=True),
        sa.Column("submission_id", sa.Integer(), nullable=True),
        sa.Column("question_index", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("language", sa.String(length=32), nullable=False),
        sa.Column("provider", sa.String(length=32), nullable=False),
        sa.Column("execution_profile", sa.String(length=32), nullable=False, server_default="standard"),
        sa.Column("run_mode", sa.String(length=32), nullable=False),
        sa.Column("status", sa.String(length=32), nullable=False),
        sa.Column("passed_cases", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("total_cases", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("execution_time_ms", sa.Integer(), nullable=True),
        sa.Column("memory_kb", sa.Integer(), nullable=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.ForeignKeyConstraint(["assignment_id"], ["assignments.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.ForeignKeyConstraint(["attempt_id"], ["exam_attempts.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(["submission_id"], ["submissions.id"], ondelete="SET NULL"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index("ix_code_execution_runs_assignment_id", "code_execution_runs", ["assignment_id"])
    op.create_index("ix_code_execution_runs_user_id", "code_execution_runs", ["user_id"])
    op.create_index("ix_code_execution_runs_submission_id", "code_execution_runs", ["submission_id"])
    op.create_index(
        "ix_code_exec_assignment_user_created",
        "code_execution_runs",
        ["assignment_id", "user_id", "created_at"],
    )


def downgrade() -> None:
    op.drop_index("ix_code_exec_assignment_user_created", table_name="code_execution_runs")
    op.drop_index("ix_code_execution_runs_submission_id", table_name="code_execution_runs")
    op.drop_index("ix_code_execution_runs_user_id", table_name="code_execution_runs")
    op.drop_index("ix_code_execution_runs_assignment_id", table_name="code_execution_runs")
    op.drop_table("code_execution_runs")
