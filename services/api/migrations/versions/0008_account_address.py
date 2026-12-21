"""Store how each account wants Avenelle to address it in gendered languages."""

import sqlalchemy as sa
from alembic import op

revision = "0008_account_address"
down_revision = "0007_google_billing_check"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "accounts",
        sa.Column(
            "address",
            sa.String(16),
            nullable=False,
            server_default="unspecified",
        ),
    )
    op.create_check_constraint(
        "ck_accounts_address",
        "accounts",
        "address IN ('unspecified', 'male', 'female')",
    )


def downgrade() -> None:
    op.drop_constraint("ck_accounts_address", "accounts", type_="check")
    op.drop_column("accounts", "address")
