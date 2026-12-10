"""Account-owned credential storage and public capability status."""

from pathlib import Path
from secrets import token_bytes
from typing import Annotated, Literal
from uuid import UUID, uuid4

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict, Field, SecretStr
from sqlalchemy import delete, select
from sqlalchemy.dialects.postgresql import insert

from avenelle.auth import owner_for_session, session_digest, throttle
from avenelle.chat_store import DAILY_GENERATIONS
from avenelle.provider_adapters import ProviderName
from avenelle.schema import provider_credentials as credentials

router = APIRouter(prefix="/v1/providers", tags=["providers"])
Digest = Annotated[bytes, Depends(session_digest)]


class CredentialVault:
    def __init__(self, key: bytes) -> None:
        if len(key) != 32:
            raise ValueError("Provider credential key must be 32 bytes")
        self._cipher = AESGCM(key)

    @classmethod
    def from_file(cls, path: str | None) -> "CredentialVault | None":
        if not path:
            return None
        try:
            key = bytes.fromhex(Path(path).read_text().strip())
            return cls(key)
        except (OSError, ValueError):
            raise RuntimeError("Invalid provider credential key file") from None

    @staticmethod
    def binding(owner: UUID, provider: ProviderName, revision: UUID) -> bytes:
        return (
            b"avenelle-credential-v1\0"
            + owner.bytes
            + provider.encode()
            + b"\0"
            + revision.bytes
        )

    def seal(
        self, owner: UUID, provider: ProviderName, revision: UUID, value: str
    ) -> bytes:
        nonce = token_bytes(12)
        return nonce + self._cipher.encrypt(
            nonce, value.encode(), self.binding(owner, provider, revision)
        )

    def unseal(
        self, owner: UUID, provider: ProviderName, revision: UUID, value: bytes
    ) -> str:
        return self._cipher.decrypt(
            value[:12], value[12:], self.binding(owner, provider, revision)
        ).decode()


class CredentialInput(BaseModel):
    model_config = ConfigDict(extra="forbid")
    key: Annotated[SecretStr, Field(min_length=8, max_length=512)]


class ProviderStatus(BaseModel):
    id: Literal["mock", "gemini", "openrouter"]
    target: Literal["mock", "cloud"]
    text_streaming: bool
    model: str | None
    credential_configured: bool
    eligibility: Literal["mock", "disabled"]
    daily_requests: int | None


def owned_credential(owner: UUID, provider: ProviderName):
    return (credentials.c.account_id == owner) & (credentials.c.provider == provider)


@router.get("", response_model=list[ProviderStatus])
def status(request: Request, digest: Digest) -> list[ProviderStatus]:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest).id
    with engine.connect() as connection:
        stored = set(
            connection.scalars(
                select(credentials.c.provider).where(credentials.c.account_id == owner)
            )
        )
    return [
        ProviderStatus(
            id="mock",
            target="mock",
            text_streaming=True,
            model="avenelle-mock",
            credential_configured=False,
            eligibility="mock",
            daily_requests=DAILY_GENERATIONS,
        ),
        *[
            ProviderStatus(
                id=name,
                target="cloud",
                text_streaming=True,
                model=None,
                credential_configured=name in stored,
                eligibility="disabled",
                daily_requests=None,
            )
            for name in ("gemini", "openrouter")
        ],
    ]


@router.put("/{provider}/credential", status_code=204)
def replace(
    provider: ProviderName, data: CredentialInput, request: Request, digest: Digest
) -> Response:
    state = request.app.state
    owner = owner_for_session(state.engine, digest).id
    vault = state.credential_vault
    if vault is None:
        raise HTTPException(503, "Provider credential storage is disabled")
    throttle(request, "provider_credential", str(owner), 30, 6)
    key = data.key.get_secret_value()
    if not key.isascii() or any(not 33 <= ord(char) <= 126 for char in key):
        raise HTTPException(422, "Invalid request")
    revision = uuid4()
    sealed = vault.seal(owner, provider, revision, key)
    with state.engine.begin() as connection:
        connection.execute(
            insert(credentials)
            .values(
                account_id=owner, provider=provider, revision=revision, sealed=sealed
            )
            .on_conflict_do_update(
                index_elements=[credentials.c.account_id, credentials.c.provider],
                set_={"revision": revision, "sealed": sealed},
            )
        )
    return Response(status_code=204)


@router.delete("/{provider}/credential", status_code=204)
def revoke(provider: ProviderName, request: Request, digest: Digest) -> Response:
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest).id
    throttle(request, "provider_credential", str(owner), 30, 6)
    with engine.begin() as connection:
        connection.execute(delete(credentials).where(owned_credential(owner, provider)))
    return Response(status_code=204)
