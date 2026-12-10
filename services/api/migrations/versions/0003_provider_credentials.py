"""Add account-scoped encrypted provider credentials."""

import sqlalchemy as sa
from alembic import op

revision = "0003_provider_credentials"
down_revision = "0002_chat"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "provider_credentials",
        sa.Column(
            "account_id",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            primary_key=True,
        ),
        sa.Column("provider", sa.String(16), primary_key=True),
        sa.Column("revision", sa.Uuid(), nullable=False),
        sa.Column("sealed", sa.LargeBinary(), nullable=False),
        sa.CheckConstraint(
            "provider IN ('gemini', 'openrouter')",
            name="ck_provider_credentials_provider",
        ),
    )


def downgrade() -> None:
    op.drop_table("provider_credentials")
