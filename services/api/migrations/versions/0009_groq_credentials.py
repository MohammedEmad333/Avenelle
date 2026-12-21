"""Allow Groq credentials for the free-plan backup route."""

from alembic import op

revision = "0009_groq_credentials"
down_revision = "0008_account_address"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.drop_constraint(
        "ck_provider_credentials_provider", "provider_credentials", type_="check"
    )
    op.create_check_constraint(
        "ck_provider_credentials_provider",
        "provider_credentials",
        "provider IN ('gemini', 'openrouter', 'groq')",
    )


def downgrade() -> None:
    op.execute("DELETE FROM provider_credentials WHERE provider = 'groq'")
    op.drop_constraint(
        "ck_provider_credentials_provider", "provider_credentials", type_="check"
    )
    op.create_check_constraint(
        "ck_provider_credentials_provider",
        "provider_credentials",
        "provider IN ('gemini', 'openrouter')",
    )
