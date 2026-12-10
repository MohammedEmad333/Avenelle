"""Store bounded voice session leases."""

import sqlalchemy as sa
from alembic import op

revision = "0004_voice_sessions"
down_revision = "0003_provider_credentials"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "voice_sessions",
        sa.Column(
            "account_id",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column(
            "conversation_id",
            sa.Uuid(),
            sa.ForeignKey("conversations.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "auth_digest",
            sa.LargeBinary(32),
            sa.ForeignKey("access_sessions.token_digest", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index("ix_voice_sessions_auth_digest", "voice_sessions", ["auth_digest"])


def downgrade() -> None:
    op.drop_table("voice_sessions")
