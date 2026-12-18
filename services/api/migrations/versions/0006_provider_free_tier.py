"""Bind the owner's free-tier billing attestation to each credential revision."""

import sqlalchemy as sa
from alembic import op

revision = "0006_provider_free_tier"
down_revision = "0005_memory"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column(
        "provider_credentials",
        sa.Column(
            "free_tier_attested",
            sa.Boolean(),
            nullable=False,
            server_default=sa.false(),
        ),
    )


def downgrade() -> None:
    op.drop_column("provider_credentials", "free_tier_attested")
