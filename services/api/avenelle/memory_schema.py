from sqlalchemy import (
    BigInteger,
    Boolean,
    CheckConstraint,
    Column,
    DateTime,
    ForeignKey,
    Index,
    LargeBinary,
    String,
    Table,
    Uuid,
)

from avenelle.schema import metadata

memory_settings = Table(
    "memory_settings",
    metadata,
    Column(
        "owner", Uuid, ForeignKey("accounts.id", ondelete="CASCADE"), primary_key=True
    ),
    Column("enabled", Boolean, nullable=False),
    Column("sync_enabled", Boolean, nullable=False),
    Column("epoch", Uuid, nullable=False),
    Column("cursor", BigInteger, nullable=False),
)

memories = Table(
    "memories",
    metadata,
    Column(
        "owner", Uuid, ForeignKey("accounts.id", ondelete="CASCADE"), primary_key=True
    ),
    Column("id", Uuid, primary_key=True),
    Column("category", String(24), nullable=False),
    Column("source", String(16), nullable=False),
    Column("state", String(12), nullable=False),
    Column("ciphertext", LargeBinary),
    Column("created_at", DateTime(timezone=True), nullable=False),
    Column("updated_at", DateTime(timezone=True), nullable=False),
    Column("expires_at", DateTime(timezone=True), nullable=False),
    Column("revision", BigInteger, nullable=False),
    CheckConstraint(
        "revision > 0 AND expires_at >= created_at", name="ck_memory_revision_retention"
    ),
    CheckConstraint(
        "category IN ('communication', 'interest', 'project', 'learning', 'fact', 'task')",
        name="ck_memory_category",
    ),
    CheckConstraint("source IN ('user', 'mock_proposal')", name="ck_memory_source"),
    CheckConstraint(
        "(state IN ('approved', 'proposed') AND ciphertext IS NOT NULL) OR "
        "(state IN ('deleted', 'rejected') AND ciphertext IS NULL)",
        name="ck_memory_state",
    ),
)
Index("ix_memories_owner_revision", memories.c.owner, memories.c.revision)

memory_operations = Table(
    "memory_operations",
    metadata,
    Column(
        "owner", Uuid, ForeignKey("accounts.id", ondelete="CASCADE"), primary_key=True
    ),
    Column("id", Uuid, primary_key=True),
    Column("digest", LargeBinary(32), nullable=False),
)
