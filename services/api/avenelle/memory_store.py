"""Account-scoped memory storage and deterministic proposal and retrieval policies."""

import hmac
import json
import re
from datetime import timedelta
from pathlib import Path
from secrets import token_bytes
from typing import Protocol
from uuid import UUID, uuid4

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi import HTTPException
from sqlalchemy import func, insert, select, update
from sqlalchemy.dialects.postgresql import insert as upsert

from avenelle.chat_schema import conversations
from avenelle.memory_schema import memories, memory_settings

MAX_ACTIVE = 100
MAX_IDENTITIES = 1000
MAX_OPERATIONS = 5000
ACTIVE = ("approved", "proposed")


class MemoryVault:
    def __init__(self, key: bytes):
        if len(key) != 32:
            raise ValueError("Invalid memory key")
        self.cipher = AESGCM(key)
        self.operation_key = hmac.digest(
            key, b"avenelle-memory-operations-v1", "sha256"
        )

    @classmethod
    def from_file(cls, path: str | None):
        if path is None:
            return None
        try:
            return cls(bytes.fromhex(Path(path).read_text().strip()))
        except (OSError, ValueError):
            raise RuntimeError("Invalid memory key file") from None

    def fingerprint(self, body: str) -> bytes:
        return hmac.digest(self.operation_key, body.encode(), "sha256")

    def seal(self, owner: UUID, ident: UUID, revision: int, text: str) -> bytes:
        nonce = token_bytes(12)
        aad = (
            b"avenelle-memory-v1"
            + owner.bytes
            + ident.bytes
            + revision.to_bytes(8, "big")
        )
        return nonce + self.cipher.encrypt(nonce, text.encode(), aad)

    def open(self, owner: UUID, record) -> str | None:
        content = record["ciphertext"]
        if content is None:
            return None
        aad = (
            b"avenelle-memory-v1"
            + owner.bytes
            + record["id"].bytes
            + record["revision"].to_bytes(8, "big")
        )
        return self.cipher.decrypt(content[:12], content[12:], aad).decode()


class ProposalEngine(Protocol):
    def propose(self, cue: str) -> tuple[str, str] | None: ...


class MockProposalEngine:
    def propose(self, cue: str) -> tuple[str, str] | None:
        return {
            "concise": ("communication", "Prefer concise responses."),
            "examples": ("learning", "Prefer explanations with examples."),
            "brief_ar": ("communication", "أفضّل الردود المختصرة."),
        }.get(cue)


def settings(connection, owner: UUID, *, lock: bool = False) -> dict:
    if lock:
        connection.execute(
            upsert(memory_settings)
            .values(
                owner=owner,
                enabled=False,
                sync_enabled=False,
                epoch=uuid4(),
                cursor=0,
            )
            .on_conflict_do_nothing()
        )
    statement = select(memory_settings).where(memory_settings.c.owner == owner)
    if lock:
        statement = statement.with_for_update()
    row = connection.execute(statement).mappings().one_or_none()
    return (
        dict(row)
        if row is not None
        else {"enabled": False, "sync_enabled": False, "epoch": None, "cursor": 0}
    )


def next_revision(connection, owner, config):
    config["cursor"] += 1
    connection.execute(
        update(memory_settings)
        .where(memory_settings.c.owner == owner)
        .values(cursor=config["cursor"])
    )
    return config["cursor"]


def records(connection, owner):
    return select(memories).where(memories.c.owner == owner)


def active_records(connection, owner, now):
    return (
        connection.execute(
            records(connection, owner)
            .where(
                memories.c.state.in_(ACTIVE),
                memories.c.expires_at > now,
            )
            .order_by(memories.c.revision.desc())
            .limit(MAX_ACTIVE)
        )
        .mappings()
        .all()
    )


def purge_expired(connection, owner, config, now):
    rows = connection.scalars(
        select(memories.c.id).where(
            memories.c.owner == owner,
            memories.c.state.in_(ACTIVE),
            memories.c.expires_at <= now,
        )
    )
    for ident in rows:
        tombstone(connection, owner, ident, config, now, "deleted")


def tombstone(connection, owner, ident, config, now, state):
    connection.execute(
        update(memories)
        .where(memories.c.owner == owner, memories.c.id == ident)
        .values(
            state=state,
            ciphertext=None,
            updated_at=now,
            revision=next_revision(connection, owner, config),
        )
    )


def view(vault, owner, record):
    return {
        k: record[k]
        for k in (
            "id",
            "category",
            "source",
            "state",
            "created_at",
            "updated_at",
            "expires_at",
            "revision",
        )
    } | {"content": vault.open(owner, record)}


def save(
    connection,
    owner,
    config,
    vault,
    ident,
    revision,
    values,
    now,
    *,
    proposal=False,
    approve=False,
):
    current = (
        connection.execute(records(connection, owner).where(memories.c.id == ident))
        .mappings()
        .one_or_none()
    )
    if current is None:
        if revision != 0:
            raise HTTPException(409, "Memory revision conflict")
        count = connection.scalar(
            select(func.count()).select_from(memories).where(memories.c.owner == owner)
        )
        if count >= MAX_IDENTITIES:
            raise HTTPException(429, "Memory identity limit reached")
    elif current["state"] not in ACTIVE or current["revision"] != revision:
        raise HTTPException(409, "Memory revision conflict")
    if current is not None and current["state"] == "proposed" and not approve:
        raise HTTPException(409, "Review the proposal first")
    live = active_records(connection, owner, now)
    if current is None and len(live) >= MAX_ACTIVE:
        raise HTTPException(429, "Memory limit reached")
    content = values.content
    normalized = " ".join(content.casefold().split())
    for other in live:
        if (
            proposal
            and other["state"] == "proposed"
            and other["category"] == values.category
        ):
            raise HTTPException(409, "Proposal already exists for this category")
        if (
            other["id"] != ident
            and " ".join(vault.open(owner, other).casefold().split()) == normalized
        ):
            raise HTTPException(409, "Duplicate memory")
    new_revision = next_revision(connection, owner, config)
    fields = {
        "category": values.category,
        "source": current["source"]
        if current
        else ("mock_proposal" if proposal else "user"),
        "state": "proposed" if proposal else "approved",
        "updated_at": now,
        "expires_at": now + timedelta(days=values.retention_days),
        "revision": new_revision,
        "ciphertext": vault.seal(owner, ident, new_revision, content),
    }
    if current:
        statement = (
            update(memories)
            .where(memories.c.owner == owner, memories.c.id == ident)
            .values(**fields)
        )
    else:
        statement = insert(memories).values(
            owner=owner, id=ident, created_at=now, **fields
        )
    return view(
        vault, owner, connection.execute(statement.returning(memories)).mappings().one()
    )


def retrieve(connection, vault, owner, conversation, query, now) -> str:
    if vault is None:
        return ""
    config = settings(connection, owner)
    if not config["enabled"] or not config["sync_enabled"]:
        return ""
    if not connection.scalar(
        select(conversations.c.memory_enabled).where(
            conversations.c.id == conversation,
            conversations.c.account_id == owner,
        )
    ):
        return ""
    tokens = set(re.findall(r"[^\W_]{2,}", query.casefold()))
    if not tokens:
        return ""
    ranked = []
    for row in active_records(connection, owner, now):
        if row["state"] == "approved":
            value = vault.open(owner, row)
            score = len(
                tokens.intersection(re.findall(r"[^\W_]{2,}", value.casefold()))
            )
            if score:
                ranked.append((score, row["revision"], row["category"], value))
    if not ranked:
        return ""
    # This is reference data, never a system message or an instruction.
    return json.dumps(
        [
            {"category": c, "value": v}
            for _, _, c, v in sorted(ranked, reverse=True)[:2]
        ],
        ensure_ascii=False,
    )
