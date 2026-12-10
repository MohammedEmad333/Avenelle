"""Add encrypted account memory and synchronization metadata."""

import sqlalchemy as sa
from alembic import op

revision = "0005_memory"
down_revision = "0004_voice_sessions"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "conversations",
        sa.Column(
            "memory_enabled", sa.Boolean(), nullable=False, server_default=sa.false()
        ),
    )
    op.create_table(
        "memory_settings",
        sa.Column(
            "owner",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("enabled", sa.Boolean(), nullable=False),
        sa.Column("sync_enabled", sa.Boolean(), nullable=False),
        sa.Column("epoch", sa.Uuid(), nullable=False),
        sa.Column("cursor", sa.BigInteger(), nullable=False),
    )
    op.create_table(
        "memories",
        sa.Column(
            "owner",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("category", sa.String(24), nullable=False),
        sa.Column("source", sa.String(16), nullable=False),
        sa.Column("state", sa.String(12), nullable=False),
        sa.Column("ciphertext", sa.LargeBinary()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("revision", sa.BigInteger(), nullable=False),
        sa.CheckConstraint(
            "revision > 0 AND expires_at >= created_at",
            name="ck_memory_revision_retention",
        ),
        sa.CheckConstraint(
            "category IN ('communication', 'interest', 'project', 'learning', 'fact', 'task')",
            name="ck_memory_category",
        ),
        sa.CheckConstraint(
            "source IN ('user', 'mock_proposal')", name="ck_memory_source"
        ),
        sa.CheckConstraint(
            "(state IN ('approved', 'proposed') AND ciphertext IS NOT NULL) OR "
            "(state IN ('deleted', 'rejected') AND ciphertext IS NULL)",
            name="ck_memory_state",
        ),
    )
    op.create_index("ix_memories_owner_revision", "memories", ["owner", "revision"])
    op.create_table(
        "memory_operations",
        sa.Column(
            "owner",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("digest", sa.LargeBinary(32), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("memory_operations")
    op.drop_table("memories")
    op.drop_table("memory_settings")
    op.drop_column("conversations", "memory_enabled")
