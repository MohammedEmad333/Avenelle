"""Record Google-verified billing state per Gemini credential revision."""

import sqlalchemy as sa
from alembic import op

revision = "0007_google_billing_check"
down_revision = "0006_provider_free_tier"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("provider_credentials", sa.Column("billing_status", sa.String(8)))
    op.add_column(
        "provider_credentials",
        sa.Column("billing_checked_at", sa.DateTime(timezone=True)),
    )
    op.create_check_constraint(
        "ck_provider_credentials_billing_status",
        "provider_credentials",
        "billing_status IS NULL OR billing_status IN ('free', 'billed')",
    )
    op.create_table(
        "google_billing_checks",
        sa.Column("state_digest", sa.LargeBinary(32), primary_key=True),
        sa.Column(
            "account_id",
            sa.Uuid(),
            sa.ForeignKey("accounts.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("credential_revision", sa.Uuid(), nullable=False),
        sa.Column("verifier", sa.String(128), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
    )


def downgrade() -> None:
    op.drop_table("google_billing_checks")
    op.drop_constraint("ck_provider_credentials_billing_status", "provider_credentials")
    op.drop_column("provider_credentials", "billing_checked_at")
    op.drop_column("provider_credentials", "billing_status")
