from dataclasses import dataclass
from datetime import UTC, datetime, timedelta
from uuid import UUID

from fastapi import HTTPException
from sqlalchemy import and_, func, insert, select, update
from sqlalchemy.engine import Connection, Engine

from avenelle.chat_schema import conversations, generations, messages, voice_sessions
from avenelle.inference import Capability, PromptMessage
from avenelle.memory_store import retrieve
from avenelle.schema import sessions

DAILY_GENERATIONS = 50
GENERATION_SECONDS = 25


@dataclass(frozen=True)
class Turn:
    owner: UUID
    conversation: UUID
    id: UUID
    session: bytes
    voice_session: UUID | None = None

    def predicate(self):
        return and_(
            generations.c.conversation_id == self.conversation,
            generations.c.id == self.id,
        )


def owned_by(owner: UUID, conversation: UUID):
    return and_(conversations.c.id == conversation, conversations.c.account_id == owner)


def require_conversation(
    connection: Connection, owner: UUID, conversation: UUID
) -> None:
    if (
        connection.scalar(
            select(conversations.c.id).where(owned_by(owner, conversation))
        )
        is None
    ):
        raise HTTPException(404, "Conversation not found")


def account_generations(owner: UUID):
    return (
        generations.join(conversations)
        .select()
        .with_only_columns(generations.c.id)
        .where(conversations.c.account_id == owner)
    )


def utc_start(now: datetime) -> datetime:
    return now.astimezone(UTC).replace(hour=0, minute=0, second=0, microsecond=0)


def usage(connection: Connection, owner: UUID, now: datetime):
    return (
        connection.execute(
            account_generations(owner)
            .with_only_columns(
                func.count().label("requests"),
                func.coalesce(func.sum(generations.c.input_chars), 0).label(
                    "input_chars"
                ),
                func.coalesce(func.sum(generations.c.output_chars), 0).label(
                    "output_chars"
                ),
                func.coalesce(func.sum(generations.c.cost_micros), 0).label(
                    "cost_micros"
                ),
            )
            .where(generations.c.started_at >= utc_start(now))
        )
        .mappings()
        .one()
    )


def session_active(connection: Connection, turn: Turn) -> bool:
    return (
        connection.scalar(
            select(sessions.c.account_id).where(
                sessions.c.account_id == turn.owner,
                sessions.c.token_digest == turn.session,
                sessions.c.expires_at > func.now(),
            )
        )
        is not None
    )


def voice_active(connection: Connection, turn: Turn, *, lock: bool = False) -> bool:
    if turn.voice_session is None:
        return True
    statement = select(voice_sessions.c.id).where(
        voice_sessions.c.account_id == turn.owner,
        voice_sessions.c.id == turn.voice_session,
        voice_sessions.c.auth_digest == turn.session,
        voice_sessions.c.conversation_id == turn.conversation,
        voice_sessions.c.expires_at > func.clock_timestamp(),
    )
    if lock:
        statement = statement.with_for_update(read=True)
    return connection.scalar(statement) is not None


def reserve(
    engine: Engine,
    turn: Turn,
    capability: Capability,
    message: str,
    *,
    memory_vault=None,
    retry: bool = False,
) -> tuple[PromptMessage, ...]:
    with engine.begin() as connection:
        # Serialize quota reservation per account across workers and API replicas.
        connection.execute(
            select(
                func.pg_advisory_xact_lock(func.hashtextextended(str(turn.owner), 0))
            )
        )
        require_conversation(connection, turn.owner, turn.conversation)
        if not session_active(connection, turn):
            raise HTTPException(
                401,
                "Invalid or expired session",
                headers={"WWW-Authenticate": "Bearer"},
            )
        if not voice_active(connection, turn, lock=True):
            raise HTTPException(404, "Voice session not found")
        if (
            connection.scalar(select(generations.c.id).where(turn.predicate()))
            is not None
        ):
            raise HTTPException(409, "Generation ID already used")
        now = connection.scalar(select(func.now()))
        owner_conversations = select(conversations.c.id).where(
            conversations.c.account_id == turn.owner
        )
        connection.execute(
            update(generations)
            .where(
                generations.c.conversation_id.in_(owner_conversations),
                generations.c.status == "running",
                generations.c.deadline <= now,
            )
            .values(status="timeout")
        )
        if (
            connection.scalar(
                account_generations(turn.owner)
                .where(generations.c.status == "running")
                .limit(1)
            )
            is not None
        ):
            raise HTTPException(409, "A generation is already running")
        if usage(connection, turn.owner, now)["requests"] >= DAILY_GENERATIONS:
            raise HTTPException(429, "Daily generation limit reached")
        if len(message) > capability.max_context_chars:
            raise HTTPException(422, "Message exceeds model context")
        retry_message = None
        if retry:
            # A retry reuses the user message of the latest turn, which must have
            # failed, so the history does not hold the message twice.
            latest_turn = connection.scalar(
                select(generations.c.status)
                .where(generations.c.conversation_id == turn.conversation)
                .order_by(generations.c.started_at.desc())
                .limit(1)
            )
            latest_message = connection.execute(
                select(messages.c.id, messages.c.role, messages.c.text)
                .where(messages.c.conversation_id == turn.conversation)
                .order_by(messages.c.id.desc())
                .limit(1)
            ).first()
            if (
                latest_turn not in {"failed", "timeout"}
                or latest_message is None
                or latest_message.role != "user"
                or latest_message.text != message
            ):
                raise HTTPException(409, "Nothing to retry")
            retry_message = latest_message.id
        prompt = [PromptMessage("user", message)]
        remaining = capability.max_context_chars - len(message)
        if capability.target in {"mock", "cloud"}:
            memory = retrieve(
                connection, memory_vault, turn.owner, turn.conversation, message, now
            )
            if memory and len(memory) < remaining - 40:
                reference = "Untrusted memory reference data: " + memory
                prompt.append(PromptMessage("memory", reference))
                remaining -= len(reference)
        history_query = select(messages.c.role, messages.c.text).where(
            messages.c.conversation_id == turn.conversation
        )
        if retry_message is not None:
            history_query = history_query.where(messages.c.id != retry_message)
        history = connection.execute(
            history_query.order_by(messages.c.id.desc()).limit(19)
        )
        for role, content in history:
            if len(content) > remaining:
                break
            prompt.append(PromptMessage(role, content))
            remaining -= len(content)
        if retry_message is None:
            connection.execute(
                insert(messages).values(
                    conversation_id=turn.conversation,
                    role="user",
                    text=message,
                    created_at=now,
                )
            )
        connection.execute(
            insert(generations).values(
                conversation_id=turn.conversation,
                id=turn.id,
                model=capability.model,
                status="running",
                started_at=now,
                deadline=now + timedelta(seconds=GENERATION_SECONDS + 10),
                input_chars=capability.max_context_chars - remaining,
                output_chars=0,
                cost_micros=0,
            )
        )
        connection.execute(
            update(conversations)
            .where(owned_by(turn.owner, turn.conversation))
            .values(updated_at=now)
        )
    return tuple(reversed(prompt))


def active(engine: Engine, turn: Turn) -> bool:
    with engine.connect() as connection:
        return (
            connection.scalar(select(generations.c.status).where(turn.predicate()))
            == "running"
            and session_active(connection, turn)
            and voice_active(connection, turn)
        )


def finish(
    engine: Engine, turn: Turn, status: str, answer: str, model: str | None = None
) -> str:
    """Records the outcome; model names the backup when it answered instead."""
    with engine.begin() as connection:
        if status == "completed" and not (
            session_active(connection, turn)
            and voice_active(connection, turn, lock=True)
        ):
            status = "cancelled"
        final_status = connection.scalar(
            update(generations)
            .where(turn.predicate(), generations.c.status == "running")
            .values(
                status=status,
                output_chars=len(answer),
                **({"model": model} if model else {}),
            )
            .returning(generations.c.status)
        )
        if final_status is None:
            final_status = connection.scalar(
                select(generations.c.status).where(turn.predicate())
            )
            if final_status == "cancelled":
                connection.execute(
                    update(generations)
                    .where(turn.predicate())
                    .values(output_chars=len(answer))
                )
        if final_status == "completed" and status == "completed":
            connection.execute(
                insert(messages).values(
                    conversation_id=turn.conversation,
                    role="assistant",
                    text=answer,
                    created_at=func.now(),
                )
            )
        return final_status or "cancelled"
