from sqlalchemy import (
    Column,
    DateTime,
    ForeignKey,
    Integer,
    LargeBinary,
    MetaData,
    String,
    Table,
    Uuid,
)

metadata = MetaData()
accounts = Table(
    "accounts",
    metadata,
    Column("id", Uuid, primary_key=True),
    Column("email", String(254), unique=True, nullable=False),
    Column("password_hash", String(255), nullable=False),
    Column("created_at", DateTime(timezone=True), nullable=False),
)
sessions = Table(
    "access_sessions",
    metadata,
    Column("token_digest", LargeBinary(32), primary_key=True),
    Column("account_id", Uuid, ForeignKey("accounts.id", ondelete="CASCADE"), nullable=False, index=True),
    Column("expires_at", DateTime(timezone=True), nullable=False, index=True),
)
rate_limits = Table(
    "auth_rate_limits",
    metadata,
    Column("key_digest", LargeBinary(32), primary_key=True),
    Column("expires_at", DateTime(timezone=True), primary_key=True, index=True),
    Column("attempts", Integer, nullable=False),
)
