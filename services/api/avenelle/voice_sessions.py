"""Short-lived authenticated leases for hybrid text turns."""

from datetime import datetime, timedelta
from typing import Annotated
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict
from sqlalchemy import delete, func, select
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.exc import IntegrityError

from avenelle.auth import invalid_session, owner_for_session, session_digest, throttle
from avenelle.chat_schema import voice_sessions
from avenelle.chat_store import require_conversation
from avenelle.schema import sessions

router = APIRouter(prefix="/v1/voice/sessions", tags=["voice"])
Digest = Annotated[bytes, Depends(session_digest)]
VOICE_SECONDS = 300


class VoiceSessionInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    conversation_id: UUID


class VoiceLease(BaseModel):
    id: UUID
    expires_at: datetime
    expires_in: int


@router.post("", status_code=201)
def start(data: VoiceSessionInput, request: Request, digest: Digest) -> VoiceLease:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest).id
    throttle(request, "voice_session", str(owner), 40, 10)
    ident = uuid4()
    with engine.begin() as connection:
        require_conversation(connection, owner, data.conversation_id)
        now = connection.scalar(select(func.now()))
        session_expiry = connection.scalar(
            select(sessions.c.expires_at).where(
                sessions.c.account_id == owner,
                sessions.c.token_digest == digest,
                sessions.c.expires_at > now,
            )
        )
        if session_expiry is None:
            raise invalid_session()
        expires = min(now + timedelta(seconds=VOICE_SECONDS), session_expiry)
        remaining = int((expires - now).total_seconds())
        if remaining <= 0:
            raise invalid_session()
        values = {
            "id": ident,
            "conversation_id": data.conversation_id,
            "auth_digest": digest,
            "expires_at": expires,
        }
        try:
            saved = connection.scalar(
                insert(voice_sessions)
                .values(account_id=owner, **values)
                .on_conflict_do_update(
                    index_elements=[voice_sessions.c.account_id],
                    set_=values,
                    where=voice_sessions.c.expires_at <= now,
                )
                .returning(voice_sessions.c.id)
            )
        except IntegrityError as error:
            if getattr(error.orig, "sqlstate", None) == "23503":
                raise invalid_session() from None
            raise
        if saved is None:
            raise HTTPException(409, "Voice session already active")
    return VoiceLease(id=ident, expires_at=expires, expires_in=remaining)


@router.delete("/{session_id}", status_code=204)
def stop(session_id: UUID, request: Request, digest: Digest) -> Response:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest).id
    with engine.begin() as connection:
        connection.execute(
            delete(voice_sessions).where(
                voice_sessions.c.id == session_id,
                voice_sessions.c.account_id == owner,
                voice_sessions.c.auth_digest == digest,
            )
        )
    return Response(status_code=204)
