"""Remembered devices: rotating refresh tokens linked to access sessions."""

import sqlalchemy as sa
from alembic import op

revision = "0010_device_sessions"
down_revision = "0009_groq_credentials"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "device_sessions",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column(
            "account_id",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("token_digest", sa.LargeBinary(32), nullable=False, unique=True),
        sa.Column("previous_digest", sa.LargeBinary(32), unique=True),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("absolute_expires_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_device_sessions_account_id", "device_sessions", ["account_id"])
    op.create_index("ix_device_sessions_expires_at", "device_sessions", ["expires_at"])
    op.add_column(
        "access_sessions",
        sa.Column(
            "device_session_id",
            sa.Uuid(),
            sa.ForeignKey("device_sessions.id", ondelete="CASCADE"),
        ),
    )
    op.create_index(
        "ix_access_sessions_device_session_id",
        "access_sessions",
        ["device_session_id"],
    )


def downgrade() -> None:
    op.drop_index("ix_access_sessions_device_session_id", "access_sessions")
    op.drop_column("access_sessions", "device_session_id")
    op.drop_table("device_sessions")
