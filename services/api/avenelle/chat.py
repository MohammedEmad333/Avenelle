import asyncio
import json
import logging
from collections.abc import AsyncIterator
from datetime import datetime
from typing import Annotated
from uuid import UUID, uuid4

from anyio import CancelScope, move_on_after, to_thread
from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, ConfigDict, Field, StringConstraints
from sqlalchemy import func, insert, select, update
from sqlalchemy.engine import Engine

from avenelle import chat_store, cloud_route
from avenelle.auth import (
    ErrorResponse,
    owner_for_session,
    session_digest,
    session_responses,
)
from avenelle.chat_schema import conversations, generations, messages
from avenelle.chat_store import Turn
from avenelle.inference import (
    Capability,
    PromptMessage,
    Provider,
    RequestPolicy,
    RouteDenied,
    Style,
    Target,
    Tone,
)
from avenelle.provider_adapters import ProviderFailure, free_model_provider

logger = logging.getLogger(__name__)
# Overload, rate limit and timeout failures that are worth retrying later.
BUSY_FAILURES = frozenset(
    {"provider_unavailable", "provider_quota", "provider_timeout"}
)
router = APIRouter(
    prefix="/v1/chat",
    tags=["chat"],
    responses={
        **session_responses,
        404: {
            "model": ErrorResponse,
            "description": "Conversation or generation not found",
        },
        422: {"model": ErrorResponse, "description": "Invalid request"},
    },
)
Digest = Annotated[bytes, Depends(session_digest)]
Limit = Annotated[int, Query(ge=1, le=100)]


class ConversationInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    title: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)
    ]


class Conversation(BaseModel):
    id: UUID
    title: str
    updated_at: datetime


class Message(BaseModel):
    id: int
    role: str
    text: str
    created_at: datetime


class TurnInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    id: UUID
    message: Annotated[
        str, StringConstraints(strip_whitespace=True, min_length=1, max_length=4000)
    ]
    model: Annotated[str, StringConstraints(max_length=80)] = "avenelle-mock"
    target: Target = Target.MOCK
    tone: Tone = Tone.BALANCED
    allow_cloud: bool = False
    allow_memory: bool = Field(default=False, strict=True)
    voice_session: UUID | None = None
    retry: bool = Field(default=False, strict=True)
    # A second free-tier model, from another provider, to answer when the first
    # one is busy. Sending it is the user's consent to that provider too.
    backup_model: Annotated[str, StringConstraints(max_length=80)] | None = None


class Usage(BaseModel):
    requests: int
    input_chars: int
    output_chars: int
    cost_micros: int


@router.get("/models")
def models(request: Request, digest: Digest) -> list[Capability]:
    owner_for_session(request.app.state.engine, digest)
    return request.app.state.models.capabilities()


@router.get("/usage")
def current_usage(request: Request, digest: Digest) -> Usage:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    with engine.connect() as connection:
        return Usage.model_validate(
            chat_store.usage(
                connection, owner.id, connection.scalar(select(func.now()))
            )
        )


@router.post("/conversations", status_code=201)
def create_conversation(
    data: ConversationInput, request: Request, digest: Digest
) -> Conversation:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    with engine.begin() as connection:
        record = (
            connection.execute(
                insert(conversations)
                .values(
                    id=uuid4(),
                    account_id=owner.id,
                    title=data.title,
                    updated_at=func.now(),
                )
                .returning(
                    conversations.c.id,
                    conversations.c.title,
                    conversations.c.updated_at,
                )
            )
            .mappings()
            .one()
        )
    return Conversation.model_validate(record)


@router.get("/conversations")
def list_conversations(
    request: Request,
    digest: Digest,
    limit: Limit = 50,
    offset: Annotated[int, Query(ge=0, le=10000)] = 0,
) -> list[Conversation]:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    with engine.connect() as connection:
        records = connection.execute(
            select(
                conversations.c.id, conversations.c.title, conversations.c.updated_at
            )
            .where(conversations.c.account_id == owner.id)
            .order_by(conversations.c.updated_at.desc(), conversations.c.id)
            .offset(offset)
            .limit(limit)
        ).mappings()
        return [Conversation.model_validate(record) for record in records]


@router.get("/conversations/{conversation}/messages")
def history(
    conversation: UUID,
    request: Request,
    digest: Digest,
    limit: Limit = 50,
    before: Annotated[int | None, Query(ge=1)] = None,
) -> list[Message]:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    with engine.connect() as connection:
        chat_store.require_conversation(connection, owner.id, conversation)
        statement = select(
            messages.c.id, messages.c.role, messages.c.text, messages.c.created_at
        ).where(messages.c.conversation_id == conversation)
        if before is not None:
            statement = statement.where(messages.c.id < before)
        records = connection.execute(
            statement.order_by(messages.c.id.desc()).limit(limit)
        ).mappings()
        return list(reversed([Message.model_validate(record) for record in records]))


def event(kind: str, data: dict[str, str]) -> str:
    return f"event: {kind}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"


async def stream_turn(
    engine: Engine,
    turn: Turn,
    provider: Provider,
    prompt: tuple[PromptMessage, ...],
    style: Style,
    backup: Provider | None = None,
) -> AsyncIterator[str]:
    deadline = asyncio.get_running_loop().time() + chat_store.GENERATION_SECONDS
    stream = None
    pending = None
    status = "cancelled"
    answer = ""
    busy = False
    model = None
    try:
        yield event("started", {"id": str(turn.id), "model": provider.capability.model})
        stream = provider.stream(prompt, style)
        while await to_thread.run_sync(chat_store.active, engine, turn):
            if pending is None:
                pending = asyncio.ensure_future(anext(stream))
            remaining = deadline - asyncio.get_running_loop().time()
            if remaining <= 0:
                status = "timeout"
                break
            completed, _ = await asyncio.wait({pending}, timeout=min(0.25, remaining))
            if not completed:
                continue
            try:
                chunk = pending.result()
            except StopAsyncIteration:
                status = "completed" if answer else "failed"
                break
            except ProviderFailure as failure:
                if backup is None or answer or str(failure) not in BUSY_FAILURES:
                    raise
                # The first provider was busy before any text: switch once.
                pending = None
                with move_on_after(1):
                    await stream.aclose()
                model = backup.capability.model
                stream = backup.stream(prompt, style)
                backup = None
                yield event("provider", {"model": model})
                continue
            pending = None
            if len(answer) + len(chunk) > provider.capability.max_output_chars:
                status = "failed"
                break
            if chunk and await to_thread.run_sync(chat_store.active, engine, turn):
                answer += chunk
                yield event("delta", {"text": chunk})
    except ProviderFailure as failure:
        logger.warning("Chat generation failed")
        status = "failed"
        busy = not answer and str(failure) in BUSY_FAILURES
    except Exception:  # noqa: BLE001 - Raw provider errors can contain private data.
        logger.warning("Chat generation failed")
        status = "failed"
    finally:
        with CancelScope(shield=True):
            if pending is not None and not pending.done():
                pending.cancel()
            if pending is not None:
                completed, _ = await asyncio.wait({pending}, timeout=1)
                if completed:
                    await asyncio.gather(pending, return_exceptions=True)
            if stream is not None and (pending is None or pending.done()):
                with move_on_after(1):
                    try:
                        await stream.aclose()
                    except Exception:  # noqa: BLE001 - Provider cleanup errors stay private.
                        logger.warning("Chat provider cleanup failed")
            try:
                status = await to_thread.run_sync(
                    chat_store.finish, engine, turn, status, answer, model
                )
            except Exception:  # noqa: BLE001 - Avoid exposing database or conversation content.
                logger.warning("Chat generation finalization failed")
                status = "failed"
    if status in {"completed", "cancelled"}:
        yield event("done", {"status": status})
    elif status == "timeout":
        yield event("error", {"code": "timeout"})
    else:
        yield event("error", {"code": "provider_busy" if busy else "generation_failed"})


@router.post(
    "/conversations/{conversation}/generations",
    response_class=StreamingResponse,
    openapi_extra={
        "x-sse-events": {
            "started": {"id": "UUID", "model": "model identifier"},
            "provider": {"model": "backup model that answers instead"},
            "delta": {"text": "plain text fragment"},
            "done": {"status": ["completed", "cancelled"]},
            "error": {"code": ["timeout", "provider_busy", "generation_failed"]},
        }
    },
    responses={
        200: {
            "content": {"text/event-stream": {"schema": {"type": "string"}}},
            "description": "SSE with started, delta and terminal done or error events.",
        },
        403: {
            "model": ErrorResponse,
            "description": "Model or route is disallowed by policy",
        },
        409: {
            "model": ErrorResponse,
            "description": "Duplicate ID, active generation or nothing to retry",
        },
        429: {"model": ErrorResponse, "description": "Daily generation limit reached"},
    },
)
def generate(
    conversation: UUID, data: TurnInput, request: Request, digest: Digest
) -> StreamingResponse:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    if data.voice_session is not None and data.target == Target.DEVICE:
        # Voice turns send the on-device transcript as text: the mock provider,
        # or a consented free cloud model, may answer. Audio never leaves Android.
        raise HTTPException(403, "Voice routing is unavailable")
    if data.backup_model is not None and data.target != Target.CLOUD:
        raise HTTPException(403, "A backup model needs a cloud model")
    if data.target == Target.CLOUD and data.allow_memory and not data.allow_cloud:
        # Memory reaches a cloud model only together with that turn's cloud consent.
        raise HTTPException(403, "Memory is unavailable for cloud models")
    state = request.app.state
    try:
        if data.target == Target.CLOUD:
            provider = cloud_route.resolve(
                engine,
                state.credential_vault,
                owner.id,
                data.model,
                allow_cloud=data.allow_cloud,
                adapters=state.cloud_adapters,
            )
        else:
            provider = state.models.route(
                data.model, data.target, RequestPolicy(data.allow_cloud)
            )
    except RouteDenied:
        raise HTTPException(403, "Model or route is unavailable") from None
    backup = None
    if data.backup_model is not None:
        if free_model_provider(data.backup_model) in {
            None,
            free_model_provider(data.model),
        }:
            raise HTTPException(403, "Model or route is unavailable")
        try:
            backup = cloud_route.resolve(
                engine,
                state.credential_vault,
                owner.id,
                data.backup_model,
                allow_cloud=data.allow_cloud,
                adapters=state.cloud_adapters,
            )
        except RouteDenied:
            # Without an eligible backup key, nothing is sent to that provider.
            backup = None
    turn = Turn(owner.id, conversation, data.id, digest, data.voice_session)
    prompt = chat_store.reserve(
        engine,
        turn,
        provider.capability,
        data.message,
        memory_vault=request.app.state.memory_vault if data.allow_memory else None,
        retry=data.retry,
    )
    return StreamingResponse(
        stream_turn(
            engine,
            turn,
            provider,
            prompt,
            Style(data.tone, owner.address),
            backup,
        ),
        media_type="text/event-stream",
        headers={"X-Accel-Buffering": "no", "Cache-Control": "no-store"},
    )


@router.delete(
    "/conversations/{conversation}/generations/{generation}", status_code=204
)
def cancel(
    conversation: UUID, generation: UUID, request: Request, digest: Digest
) -> Response:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    turn = Turn(owner.id, conversation, generation, digest)
    with engine.begin() as connection:
        chat_store.require_conversation(connection, owner.id, conversation)
        if connection.scalar(select(generations.c.id).where(turn.predicate())) is None:
            raise HTTPException(404, "Generation not found")
        connection.execute(
            update(generations)
            .where(turn.predicate(), generations.c.status == "running")
            .values(status="cancelled")
        )
    return Response(status_code=204)
