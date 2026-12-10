from enum import StrEnum
from typing import Annotated, Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator
from sqlalchemy import delete, func, insert, select, update

from avenelle.auth import owner_for_session, session_digest, throttle
from avenelle.chat_schema import conversations
from avenelle.memory_schema import memories, memory_operations, memory_settings
from avenelle.memory_store import (
    MAX_OPERATIONS,
    active_records,
    purge_expired,
    records,
    save,
    settings,
    tombstone,
    view,
)

router = APIRouter(prefix="/v1/memory", tags=["memory"])
Digest = Annotated[bytes, Depends(session_digest)]
Content = Annotated[
    str, StringConstraints(strip_whitespace=True, min_length=1, max_length=300)
]
Revision = Annotated[int, Field(strict=True, ge=0, le=2**53 - 1)]


class Category(StrEnum):
    COMMUNICATION = "communication"
    INTEREST = "interest"
    PROJECT = "project"
    LEARNING = "learning"
    FACT = "fact"
    TASK = "task"


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid")


class Preferences(Strict):
    enabled: bool = Field(strict=True)
    sync_enabled: bool = Field(strict=True)


class MemoryInput(Strict):
    content: Content
    category: Category
    retention_days: Annotated[int, Field(ge=1, le=365)] = 90


class Edit(MemoryInput):
    revision: Annotated[int, Field(strict=True, ge=1, le=2**53 - 1)]


class Proposal(Strict):
    cue: Literal["concise", "examples", "brief_ar"]


class Review(Strict):
    approve: bool = Field(strict=True)
    revision: Revision
    value: MemoryInput | None = None


class ConversationPreference(Strict):
    enabled: bool = Field(strict=True)


class Operation(Strict):
    id: UUID
    memory_id: UUID
    revision: Revision
    value: MemoryInput | None = None

    @model_validator(mode="after")
    def valid_delete(self):
        if self.value is None and self.revision == 0:
            raise ValueError("A deletion requires a revision")
        return self


class SyncInput(Strict):
    epoch: UUID
    after: Revision = 0
    operation: Operation | None = None


class State(Preferences):
    epoch: UUID | None
    cursor: int


class MemoryView(BaseModel):
    id: UUID
    content: str | None
    category: Category
    state: Literal["approved", "proposed", "rejected", "deleted"]
    source: Literal["user", "mock_proposal"]
    created_at: str
    updated_at: str
    expires_at: str
    revision: int


class Page(BaseModel):
    cursor: int
    changes: list[MemoryView]


def serialize(record):
    return {
        key: val.isoformat() if key.endswith("_at") else val
        for key, val in record.items()
    }


def owner(request, digest):
    return owner_for_session(request.app.state.engine, digest).id


def require_active(request, config):
    if not config["enabled"] or not config["sync_enabled"]:
        raise HTTPException(403, "Cloud memory is disabled")
    return vault(request)


def vault(request):
    value = request.app.state.memory_vault
    if value is None:
        raise HTTPException(503, "Cloud memory storage is unavailable")
    return value


def owned_record(connection, account, ident):
    row = (
        connection.execute(records(connection, account).where(memories.c.id == ident))
        .mappings()
        .one_or_none()
    )
    if row is None:
        raise HTTPException(404, "Memory not found")
    return row


def preferences_view(config):
    return {key: config[key] for key in ("enabled", "sync_enabled", "cursor", "epoch")}


@router.get("/settings", response_model=State)
def get_preferences(request: Request, digest: Digest):
    account = owner(request, digest)
    with request.app.state.engine.connect() as connection:
        return preferences_view(settings(connection, account))


@router.put("/settings", response_model=State)
def set_preferences(values: Preferences, request: Request, digest: Digest):
    account = owner(request, digest)
    if values.sync_enabled:
        vault(request)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        changes = values.model_dump()
        connection.execute(
            update(memory_settings)
            .where(memory_settings.c.owner == account)
            .values(**changes)
        )
        return preferences_view(config | changes)


@router.get("", response_model=list[MemoryView])
def browse(
    request: Request,
    digest: Digest,
    q: Annotated[str, Query(max_length=100)] = "",
    category: Category | None = None,
    state: Literal["approved", "proposed"] = "approved",
):
    account = owner(request, digest)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        cipher = require_active(request, config)
        now = connection.scalar(select(func.now()))
        purge_expired(connection, account, config, now)
        result = []
        for row in active_records(connection, account, now):
            if row["state"] == state and (
                category is None or row["category"] == category
            ):
                item = view(cipher, account, row)
                if q.casefold() in item["content"].casefold():
                    result.append(serialize(item))
        return result


@router.get("/export", response_model=list[MemoryView])
def export(request: Request, digest: Digest):
    account = owner(request, digest)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        now = connection.scalar(select(func.now()))
        purge_expired(connection, account, config, now)
        rows = active_records(connection, account, now)
        return [serialize(view(vault(request), account, row)) for row in rows]


def change(request, account, ident, revision, values, *, proposal=False):
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        cipher = require_active(request, config)
        now = connection.scalar(select(func.now()))
        purge_expired(connection, account, config, now)
        return serialize(
            save(
                connection,
                account,
                config,
                cipher,
                ident,
                revision,
                values,
                now,
                proposal=proposal,
            )
        )


@router.post("", status_code=201, response_model=MemoryView)
def create(values: MemoryInput, request: Request, digest: Digest):
    return change(request, owner(request, digest), uuid4(), 0, values)


@router.patch("/{memory_id}", response_model=MemoryView)
def edit(memory_id: UUID, values: Edit, request: Request, digest: Digest):
    return change(request, owner(request, digest), memory_id, values.revision, values)


@router.post("/proposals", status_code=201, response_model=MemoryView)
def propose(values: Proposal, request: Request, digest: Digest):
    account = owner(request, digest)
    item = request.app.state.proposal_engine.propose(values.cue)
    if item is None:
        raise HTTPException(422, "Unsupported proposal")
    category, content = item
    result = MemoryInput(category=category, content=content, retention_days=7)
    return change(request, account, uuid4(), 0, result, proposal=True)


@router.post("/proposals/{memory_id}/review", response_model=MemoryView)
def review(memory_id: UUID, values: Review, request: Request, digest: Digest):
    account = owner(request, digest)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        cipher = require_active(request, config)
        now = connection.scalar(select(func.now()))
        purge_expired(connection, account, config, now)
        row = owned_record(connection, account, memory_id)
        if row["state"] != "proposed" or row["revision"] != values.revision:
            raise HTTPException(409, "Memory revision conflict")
        if values.approve:
            edited = values.value or MemoryInput(
                content=cipher.open(account, row), category=row["category"]
            )
            return serialize(
                save(
                    connection,
                    account,
                    config,
                    cipher,
                    memory_id,
                    values.revision,
                    edited,
                    now,
                    approve=True,
                )
            )
        tombstone(connection, account, memory_id, config, now, "rejected")
        return serialize(
            view(cipher, account, owned_record(connection, account, memory_id))
        )


def remove(connection, account, config, ident, revision, now):
    row = owned_record(connection, account, ident)
    if row["revision"] != revision or row["state"] not in ("approved", "proposed"):
        raise HTTPException(409, "Memory revision conflict")
    tombstone(connection, account, ident, config, now, "deleted")


@router.delete("/{memory_id}", status_code=204)
def delete_one(
    memory_id: UUID,
    revision: Annotated[int, Query(ge=1, le=2**53 - 1)],
    request: Request,
    digest: Digest,
):
    account = owner(request, digest)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        remove(
            connection,
            account,
            config,
            memory_id,
            revision,
            connection.scalar(select(func.now())),
        )
    return Response(status_code=204)


@router.delete("", response_model=State)
def clear(request: Request, digest: Digest):
    account = owner(request, digest)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        connection.execute(delete(memories).where(memories.c.owner == account))
        connection.execute(
            delete(memory_operations).where(memory_operations.c.owner == account)
        )
        changes = {"epoch": uuid4(), "cursor": 0}
        connection.execute(
            update(memory_settings)
            .where(memory_settings.c.owner == account)
            .values(**changes)
        )
        return preferences_view(config | changes)


@router.get("/conversations/{conversation}", response_model=ConversationPreference)
def get_conversation_preference(conversation: UUID, request: Request, digest: Digest):
    account = owner(request, digest)
    with request.app.state.engine.connect() as connection:
        value = connection.scalar(
            select(conversations.c.memory_enabled).where(
                conversations.c.id == conversation,
                conversations.c.account_id == account,
            )
        )
        if value is None:
            raise HTTPException(404, "Conversation not found")
    return {"enabled": value}


@router.put("/conversations/{conversation}", response_model=ConversationPreference)
def conversation_preference(
    conversation: UUID, values: ConversationPreference, request: Request, digest: Digest
):
    account = owner(request, digest)
    with request.app.state.engine.begin() as connection:
        result = connection.execute(
            update(conversations)
            .where(
                conversations.c.id == conversation,
                conversations.c.account_id == account,
            )
            .values(memory_enabled=values.enabled)
        )
        if not result.rowcount:
            raise HTTPException(404, "Conversation not found")
    return values


@router.post("/sync", response_model=Page)
def sync(values: SyncInput, request: Request, digest: Digest):
    account = owner(request, digest)
    throttle(request, "memory_sync", str(account), 240, 120)
    with request.app.state.engine.begin() as connection:
        config = settings(connection, account, lock=True)
        cipher = require_active(request, config)
        if values.epoch != config["epoch"] or values.after > config["cursor"]:
            raise HTTPException(409, "Memory synchronization reset required")
        now = connection.scalar(select(func.now()))
        purge_expired(connection, account, config, now)
        operation = values.operation
        if operation is not None:
            statement = select(memory_operations.c.digest).where(
                memory_operations.c.owner == account,
                memory_operations.c.id == operation.id,
            )
            previous = connection.scalar(statement)
            fingerprint = cipher.fingerprint(operation.model_dump_json())
            if previous is not None:
                if previous != fingerprint:
                    raise HTTPException(409, "Memory operation conflict")
            else:
                count = connection.scalar(
                    select(func.count())
                    .select_from(memory_operations)
                    .where(
                        memory_operations.c.owner == account,
                    )
                )
                if count >= MAX_OPERATIONS:
                    raise HTTPException(429, "Memory operation limit reached")
                if operation.value is None:
                    remove(
                        connection,
                        account,
                        config,
                        operation.memory_id,
                        operation.revision,
                        now,
                    )
                else:
                    save(
                        connection,
                        account,
                        config,
                        cipher,
                        operation.memory_id,
                        operation.revision,
                        operation.value,
                        now,
                    )
                connection.execute(
                    insert(memory_operations).values(
                        owner=account, id=operation.id, digest=fingerprint
                    )
                )
        page = (
            connection.execute(
                records(connection, account)
                .where(memories.c.revision > values.after)
                .order_by(memories.c.revision)
                .limit(100)
            )
            .mappings()
            .all()
        )
        return {
            "cursor": page[-1]["revision"] if page else config["cursor"],
            "changes": [serialize(view(cipher, account, row)) for row in page],
        }
