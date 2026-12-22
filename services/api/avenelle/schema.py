from sqlalchemy import (
    Boolean,
    CheckConstraint,
    Column,
    DateTime,
    ForeignKey,
    Integer,
    LargeBinary,
    MetaData,
    String,
    Table,
    Uuid,
    false,
)

metadata = MetaData()
accounts = Table(
    "accounts",
    metadata,
    Column("id", Uuid, primary_key=True),
    Column("email", String(254), unique=True, nullable=False),
    Column("password_hash", String(255), nullable=False),
    Column("created_at", DateTime(timezone=True), nullable=False),
    Column("address", String(16), nullable=False, server_default="unspecified"),
    CheckConstraint(
        "address IN ('unspecified', 'male', 'female')",
        name="ck_accounts_address",
    ),
)
# "Remember this device": a long-lived refresh token, rotated on every use.
device_sessions = Table(
    "device_sessions",
    metadata,
    Column("id", Uuid, primary_key=True),
    Column(
        "account_id",
        Uuid,
        ForeignKey("accounts.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    ),
    Column("token_digest", LargeBinary(32), unique=True, nullable=False),
    # The digest this one replaced; presenting it again revokes the device.
    Column("previous_digest", LargeBinary(32), unique=True),
    Column("created_at", DateTime(timezone=True), nullable=False),
    Column("expires_at", DateTime(timezone=True), nullable=False, index=True),
    Column("absolute_expires_at", DateTime(timezone=True), nullable=False),
)
sessions = Table(
    "access_sessions",
    metadata,
    Column("token_digest", LargeBinary(32), primary_key=True),
    Column(
        "account_id",
        Uuid,
        ForeignKey("accounts.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    ),
    Column("expires_at", DateTime(timezone=True), nullable=False, index=True),
    Column(
        "device_session_id",
        Uuid,
        ForeignKey("device_sessions.id", ondelete="CASCADE"),
        index=True,
    ),
)
rate_limits = Table(
    "auth_rate_limits",
    metadata,
    Column("key_digest", LargeBinary(32), primary_key=True),
    Column("expires_at", DateTime(timezone=True), primary_key=True, index=True),
    Column("attempts", Integer, nullable=False),
)

provider_credentials = Table(
    "provider_credentials",
    metadata,
    Column(
        "account_id",
        Uuid,
        ForeignKey("accounts.id", ondelete="CASCADE"),
        primary_key=True,
    ),
    Column("provider", String(16), primary_key=True),
    Column("revision", Uuid, nullable=False),
    Column("sealed", LargeBinary, nullable=False),
    Column("free_tier_attested", Boolean, nullable=False, server_default=false()),
    Column("billing_status", String(8)),
    Column("billing_checked_at", DateTime(timezone=True)),
    CheckConstraint(
        "provider IN ('gemini', 'openrouter', 'groq')",
        name="ck_provider_credentials_provider",
    ),
    CheckConstraint(
        "billing_status IS NULL OR billing_status IN ('free', 'billed')",
        name="ck_provider_credentials_billing_status",
    ),
)
google_billing_checks = Table(
    "google_billing_checks",
    metadata,
    Column("state_digest", LargeBinary(32), primary_key=True),
    Column(
        "account_id",
        Uuid,
        ForeignKey("accounts.id", ondelete="CASCADE"),
        nullable=False,
    ),
    Column("credential_revision", Uuid, nullable=False),
    Column("verifier", String(128), nullable=False),
    Column("expires_at", DateTime(timezone=True), nullable=False),
)
