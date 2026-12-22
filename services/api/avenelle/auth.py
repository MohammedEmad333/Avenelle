import hashlib
import hmac
import re
from datetime import timedelta
from secrets import token_urlsafe
from typing import Annotated, Literal
from uuid import UUID, uuid4

from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from fastapi import APIRouter, Depends, HTTPException, Request, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, ConfigDict, EmailStr, Field, SecretStr, field_validator
from sqlalchemy import delete, func, select, tuple_, update
from sqlalchemy.dialects.postgresql import insert
from sqlalchemy.engine import Engine

from avenelle.inference import Address
from avenelle.schema import accounts, device_sessions, rate_limits, sessions

router = APIRouter(prefix="/v1/auth", tags=["authentication"])
bearer = HTTPBearer(auto_error=False)
password_hasher = PasswordHasher(time_cost=2, memory_cost=19456, parallelism=1)
TOKEN_PATTERN = re.compile(r"[A-Za-z0-9_-]{43}")
RATE_WINDOW_SECONDS = 60
# A remembered device stays signed in while it is used at least monthly,
# and must sign in again with the password after 180 days.
DEVICE_IDLE = timedelta(days=30)
DEVICE_LIFETIME = timedelta(days=180)


class ErrorResponse(BaseModel):
    detail: str


class Credentials(BaseModel):
    model_config = ConfigDict(extra="forbid")

    email: EmailStr
    password: Annotated[SecretStr, Field(min_length=15, max_length=128)]

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        return value.lower()


class Login(Credentials):
    remember_device: bool = Field(default=False, strict=True)


class RefreshRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    refresh_token: SecretStr


class AccessToken(BaseModel):
    account_id: UUID
    access_token: str
    token_type: Literal["bearer"] = "bearer"
    expires_in: int
    refresh_token: str | None = Field(
        default=None,
        description="Present when the device is remembered. Rotated on every refresh.",
    )


class Account(BaseModel):
    id: UUID
    email: EmailStr
    address: Address = Address.UNSPECIFIED


class AccountUpdate(BaseModel):
    model_config = ConfigDict(extra="forbid")
    address: Address


def throttle(
    request: Request, action: str, email: str, ip_limit: int, email_limit: int
) -> None:
    state = request.app.state
    # Client address comes from the ASGI peer or Uvicorn's explicitly trusted proxy.
    host = request.client.host if request.client else "unknown"
    with state.engine.begin() as connection:
        now = connection.scalar(select(func.now()))
        seconds_left = RATE_WINDOW_SECONDS - int(now.timestamp()) % RATE_WINDOW_SECONDS
        expires_at = now.replace(microsecond=0) + timedelta(seconds=seconds_left)
        expired = (
            select(rate_limits.c.key_digest, rate_limits.c.expires_at)
            .where(rate_limits.c.expires_at <= now)
            .order_by(rate_limits.c.expires_at)
            .limit(100)
            .with_for_update(skip_locked=True)
        )
        connection.execute(
            delete(rate_limits).where(
                tuple_(rate_limits.c.key_digest, rate_limits.c.expires_at).in_(expired)
            )
        )
        allowed = True
        for scope, identifier, limit in (
            ("ip", host, ip_limit),
            ("email", email, email_limit),
        ):
            key = hmac.digest(
                state.settings.rate_limit_secret,
                f"{action}:{scope}:{identifier}".encode(),
                "sha256",
            )
            statement = (
                insert(rate_limits)
                .values(key_digest=key, expires_at=expires_at, attempts=1)
                .on_conflict_do_update(
                    index_elements=[rate_limits.c.key_digest, rate_limits.c.expires_at],
                    set_={"attempts": rate_limits.c.attempts + 1},
                    where=rate_limits.c.attempts < limit,
                )
                .returning(rate_limits.c.attempts)
            )
            if connection.scalar(statement) is None:
                allowed = False
                break

    if not allowed:
        raise HTTPException(
            429, "Too many attempts", headers={"Retry-After": str(seconds_left)}
        )


def session_digest(
    credentials: Annotated[HTTPAuthorizationCredentials | None, Depends(bearer)],
) -> bytes:
    if credentials is None or TOKEN_PATTERN.fullmatch(credentials.credentials) is None:
        raise invalid_session()
    return hashlib.sha256(credentials.credentials.encode("ascii")).digest()


def invalid_session() -> HTTPException:
    return HTTPException(
        401, "Invalid or expired session", headers={"WWW-Authenticate": "Bearer"}
    )


def owner_for_session(engine: Engine, digest: bytes) -> Account:
    statement = (
        select(accounts.c.id, accounts.c.email, accounts.c.address)
        .join(sessions, accounts.c.id == sessions.c.account_id)
        .where(sessions.c.token_digest == digest, sessions.c.expires_at > func.now())
    )
    with engine.connect() as connection:
        owner = connection.execute(statement).mappings().one_or_none()
    if owner is None:
        raise invalid_session()
    return Account.model_validate(owner)


service_errors = {
    500: {"model": ErrorResponse, "description": "Internal server error"},
    503: {"model": ErrorResponse, "description": "Database unavailable"},
}
credential_responses = {
    **service_errors,
    422: {"model": ErrorResponse, "description": "Invalid request"},
    429: {
        "model": ErrorResponse,
        "description": "Too many attempts",
        "headers": {"Retry-After": {"schema": {"type": "integer"}}},
    },
}
session_responses = {
    **service_errors,
    401: {
        "model": ErrorResponse,
        "description": "Invalid or expired session",
        "headers": {"WWW-Authenticate": {"schema": {"type": "string"}}},
    },
}


@router.post(
    "/register",
    status_code=204,
    responses={
        **credential_responses,
        403: {"model": ErrorResponse, "description": "Registration disabled"},
    },
)
def register(data: Credentials, request: Request) -> Response:
    if not request.app.state.settings.registration_enabled:
        raise HTTPException(403, "Registration disabled")
    throttle(request, "register", data.email, ip_limit=10, email_limit=5)
    password_hash = password_hasher.hash(data.password.get_secret_value())
    with request.app.state.engine.begin() as connection:
        connection.execute(
            insert(accounts)
            .values(
                id=uuid4(),
                email=data.email,
                password_hash=password_hash,
                created_at=func.now(),
            )
            .on_conflict_do_nothing(index_elements=[accounts.c.email])
        )
    return Response(status_code=204)


@router.post(
    "/login",
    responses={
        **credential_responses,
        401: {"model": ErrorResponse, "description": "Invalid credentials"},
    },
)
def login(data: Login, request: Request) -> AccessToken:
    throttle(request, "login", data.email, ip_limit=30, email_limit=10)
    state = request.app.state
    with state.engine.connect() as connection:
        account = connection.execute(
            select(accounts.c.id, accounts.c.password_hash).where(
                accounts.c.email == data.email
            )
        ).one_or_none()

    password_hash = account.password_hash if account else state.dummy_password_hash
    try:
        password_hasher.verify(password_hash, data.password.get_secret_value())
    except (InvalidHashError, VerificationError):
        raise HTTPException(401, "Invalid credentials") from None
    if account is None:
        raise HTTPException(401, "Invalid credentials")

    ttl = state.settings.session_ttl_seconds
    with state.engine.begin() as connection:
        prune_expired(connection)
        device = refresh = None
        if data.remember_device:
            device, refresh = uuid4(), token_urlsafe(32)
            connection.execute(
                insert(device_sessions).values(
                    id=device,
                    account_id=account.id,
                    token_digest=digest_of(refresh),
                    created_at=func.now(),
                    expires_at=func.now() + DEVICE_IDLE,
                    absolute_expires_at=func.now() + DEVICE_LIFETIME,
                )
            )
        token = issue_access(connection, account.id, ttl, device)
    return AccessToken(
        account_id=account.id, access_token=token, expires_in=ttl, refresh_token=refresh
    )


def digest_of(token: str) -> bytes:
    return hashlib.sha256(token.encode("ascii")).digest()


def prune_expired(connection) -> None:
    for table, key in (
        (sessions, sessions.c.token_digest),
        (device_sessions, device_sessions.c.id),
    ):
        expired = (
            select(key)
            .where(table.c.expires_at <= func.now())
            .order_by(table.c.expires_at)
            .limit(100)
        )
        connection.execute(delete(table).where(key.in_(expired)))


def issue_access(connection, account_id: UUID, ttl: int, device: UUID | None) -> str:
    token = token_urlsafe(32)
    connection.execute(
        insert(sessions).values(
            token_digest=digest_of(token),
            account_id=account_id,
            expires_at=func.now() + timedelta(seconds=ttl),
            device_session_id=device,
        )
    )
    return token


@router.post(
    "/refresh",
    responses={
        **service_errors,
        401: {"model": ErrorResponse, "description": "Invalid or expired device"},
        422: {"model": ErrorResponse, "description": "Invalid request"},
    },
)
def refresh(data: RefreshRequest, request: Request) -> AccessToken:
    """Trade a remembered device's token for a new access and device token."""
    presented = data.refresh_token.get_secret_value()
    if TOKEN_PATTERN.fullmatch(presented) is None:
        raise HTTPException(401, "Invalid or expired device")
    digest = digest_of(presented)
    ttl = request.app.state.settings.session_ttl_seconds
    with request.app.state.engine.begin() as connection:
        device = connection.execute(
            select(
                device_sessions.c.id,
                device_sessions.c.account_id,
                (device_sessions.c.expires_at > func.now()).label("idle_ok"),
                (device_sessions.c.absolute_expires_at > func.now()).label("alive"),
            )
            .where(device_sessions.c.token_digest == digest)
            .with_for_update()
        ).one_or_none()
        if device is None:
            # A replaced token came back: someone else may hold the device's
            # tokens, so the device signs out everywhere.
            connection.execute(
                delete(device_sessions).where(
                    device_sessions.c.previous_digest == digest
                )
            )
            revoked = True
        elif not (device.idle_ok and device.alive):
            connection.execute(
                delete(device_sessions).where(device_sessions.c.id == device.id)
            )
            revoked = True
        else:
            revoked = False
            rotated = token_urlsafe(32)
            connection.execute(
                update(device_sessions)
                .where(device_sessions.c.id == device.id)
                .values(
                    previous_digest=digest,
                    token_digest=digest_of(rotated),
                    expires_at=func.least(
                        func.now() + DEVICE_IDLE,
                        device_sessions.c.absolute_expires_at,
                    ),
                )
            )
            # Only the newest access token of a device stays valid.
            connection.execute(
                delete(sessions).where(sessions.c.device_session_id == device.id)
            )
            token = issue_access(connection, device.account_id, ttl, device.id)
    if revoked:
        raise HTTPException(401, "Invalid or expired device")
    return AccessToken(
        account_id=device.account_id,
        access_token=token,
        expires_in=ttl,
        refresh_token=rotated,
    )


@router.get("/me", responses=session_responses)
def me(request: Request, digest: Annotated[bytes, Depends(session_digest)]) -> Account:
    return owner_for_session(request.app.state.engine, digest)


@router.patch("/me", responses=session_responses)
def update_me(
    data: AccountUpdate,
    request: Request,
    digest: Annotated[bytes, Depends(session_digest)],
) -> Account:
    """Change how Avenelle addresses the signed-in user."""
    engine = request.app.state.engine
    owner = owner_for_session(engine, digest)
    with engine.begin() as connection:
        connection.execute(
            update(accounts)
            .where(accounts.c.id == owner.id)
            .values(address=data.address.value)
        )
    return owner.model_copy(update={"address": data.address})


@router.post("/logout", status_code=204, responses=session_responses)
def logout(
    request: Request, digest: Annotated[bytes, Depends(session_digest)]
) -> Response:
    with request.app.state.engine.begin() as connection:
        deleted = connection.execute(
            delete(sessions)
            .where(
                sessions.c.token_digest == digest, sessions.c.expires_at > func.now()
            )
            .returning(sessions.c.account_id, sessions.c.device_session_id)
        ).one_or_none()
        if deleted is not None and deleted.device_session_id is not None:
            # Signing out forgets the device too.
            connection.execute(
                delete(device_sessions).where(
                    device_sessions.c.id == deleted.device_session_id
                )
            )
    if deleted is None:
        raise invalid_session()
    return Response(status_code=204)
