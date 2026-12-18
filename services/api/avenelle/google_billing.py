"""Verify through Google OAuth that a stored Gemini key's project has no billing.

The owner signs in to Google in a browser. The callback exchanges the code for a
short-lived access token, looks up the project that owns the stored key, and reads
that project's billing information. Tokens are used once and never stored.
"""

import asyncio
import logging
import re
from base64 import urlsafe_b64encode
from dataclasses import dataclass, field
from datetime import timedelta
from hashlib import sha256
from html import escape
from pathlib import Path
from secrets import token_urlsafe
from typing import Annotated, Literal
from urllib.parse import urlencode, urlsplit
from uuid import UUID

import httpx2
from anyio import to_thread
from cryptography.exceptions import InvalidTag
from fastapi import APIRouter, Depends, HTTPException, Query, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel
from sqlalchemy import delete, func, insert, select, update
from sqlalchemy.engine import Engine

from avenelle.auth import owner_for_session, session_digest, throttle
from avenelle.provider_credentials import CredentialVault, owned_credential
from avenelle.schema import google_billing_checks as checks
from avenelle.schema import provider_credentials as credentials

AUTH_URL = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN_URL = "https://oauth2.googleapis.com/token"
LOOKUP_URL = "https://apikeys.googleapis.com/v2/keys:lookupKey"
BILLING_URL = "https://cloudbilling.googleapis.com/v1/projects/{}/billingInfo"
SCOPES = (
    "https://www.googleapis.com/auth/cloud-platform.read-only",
    "https://www.googleapis.com/auth/cloud-billing.readonly",
)
CALLBACK_PATH = "/v1/providers/gemini/billing/callback"
CHECK_TTL = timedelta(minutes=10)
MAX_RESPONSE_BYTES = 64_000
PARENT = re.compile(r"projects/([0-9]{1,20})/locations/global")
PROJECT_ID = re.compile(r"[a-z][a-z0-9-]{4,28}[a-z0-9]|[0-9]{1,20}")

router = APIRouter(prefix="/v1/providers/gemini/billing", tags=["providers"])
Digest = Annotated[bytes, Depends(session_digest)]


class BillingCheckFailure(Exception):
    """Carries only a short code; vendor bodies never leave this module."""


@dataclass(frozen=True)
class GoogleOAuthSettings:
    client_id: str
    client_secret: str = field(repr=False)
    redirect_uri: str

    @classmethod
    def from_env(cls, secret_file: str | None, public_url: str | None):
        if not secret_file or not public_url:
            return None
        try:
            lines = Path(secret_file).read_text().split()
        except OSError:
            raise RuntimeError("Invalid Google OAuth client file") from None
        if len(lines) != 2 or not lines[0].endswith(".apps.googleusercontent.com"):
            raise RuntimeError("Invalid Google OAuth client file")
        base = urlsplit(public_url)
        local = base.scheme == "http" and base.hostname in ("127.0.0.1", "localhost")
        if (
            (base.scheme != "https" and not local)
            or not base.hostname
            or base.path not in ("", "/")
            or base.query
            or base.fragment
            or base.username
        ):
            raise RuntimeError("AVENELLE_PUBLIC_API_URL must be an HTTPS origin")
        origin = f"{base.scheme}://{base.netloc}"
        return cls(lines[0], lines[1], origin + CALLBACK_PATH)


class BillingCheckStart(BaseModel):
    authorization_url: str
    expires_in: int


def challenge(verifier: str) -> str:
    return urlsafe_b64encode(sha256(verifier.encode()).digest()).decode().rstrip("=")


def state_digest(state: str) -> bytes:
    return sha256(b"avenelle-google-billing-v1\0" + state.encode()).digest()


@router.post("/checks", response_model=BillingCheckStart, status_code=201)
def start(request: Request, digest: Digest) -> BillingCheckStart:
    state = request.app.state
    owner = owner_for_session(state.engine, digest).id
    settings: GoogleOAuthSettings | None = state.google_oauth
    if settings is None or state.credential_vault is None:
        raise HTTPException(503, "Google billing verification is disabled")
    throttle(request, "google_billing_check", str(owner), 30, 5)
    with state.engine.begin() as connection:
        revision = connection.scalar(
            select(credentials.c.revision).where(owned_credential(owner, "gemini"))
        )
        if revision is None:
            raise HTTPException(409, "Save a Gemini key first")
        now = connection.scalar(select(func.now()))
        connection.execute(
            delete(checks).where(
                (checks.c.account_id == owner) | (checks.c.expires_at <= now)
            )
        )
        oauth_state = token_urlsafe(32)
        verifier = token_urlsafe(64)
        connection.execute(
            insert(checks).values(
                state_digest=state_digest(oauth_state),
                account_id=owner,
                credential_revision=revision,
                verifier=verifier,
                expires_at=now + CHECK_TTL,
            )
        )
    query = urlencode(
        {
            "client_id": settings.client_id,
            "redirect_uri": settings.redirect_uri,
            "response_type": "code",
            "scope": " ".join(SCOPES),
            "state": oauth_state,
            "code_challenge": challenge(verifier),
            "code_challenge_method": "S256",
            "access_type": "online",
            "prompt": "consent",
        }
    )
    return BillingCheckStart(
        authorization_url=f"{AUTH_URL}?{query}",
        expires_in=int(CHECK_TTL.total_seconds()),
    )


def client(transport: httpx2.AsyncBaseTransport | None) -> httpx2.AsyncClient:
    return httpx2.AsyncClient(
        timeout=httpx2.Timeout(8, connect=4),
        follow_redirects=False,
        trust_env=False,
        transport=transport,
    )


async def fetch_json(http: httpx2.AsyncClient, request: httpx2.Request) -> dict:
    try:
        async with asyncio.timeout(10):
            response = await http.send(request, stream=True)
            try:
                if response.status_code in (401, 403):
                    raise BillingCheckFailure("google_permission_denied")
                if response.status_code == 404:
                    raise BillingCheckFailure("google_key_not_found")
                if response.status_code != 200:
                    raise BillingCheckFailure("google_unavailable")
                raw = bytearray()
                async for chunk in response.aiter_bytes():
                    raw.extend(chunk)
                    if len(raw) > MAX_RESPONSE_BYTES:
                        raise BillingCheckFailure("google_invalid_response")
            finally:
                await response.aclose()
        data = httpx2.Response(200, content=bytes(raw)).json()
    except (TimeoutError, httpx2.HTTPError):
        raise BillingCheckFailure("google_unavailable") from None
    except ValueError:
        raise BillingCheckFailure("google_invalid_response") from None
    if not isinstance(data, dict):
        raise BillingCheckFailure("google_invalid_response")
    return data


async def verify(
    settings: GoogleOAuthSettings,
    code: str,
    verifier: str,
    api_key: str,
    transport: httpx2.AsyncBaseTransport | None = None,
) -> Literal["free", "billed"]:
    async with client(transport) as http:
        token = await fetch_json(
            http,
            http.build_request(
                "POST",
                TOKEN_URL,
                data={
                    "code": code,
                    "client_id": settings.client_id,
                    "client_secret": settings.client_secret,
                    "redirect_uri": settings.redirect_uri,
                    "grant_type": "authorization_code",
                    "code_verifier": verifier,
                },
            ),
        )
        access = token.get("access_token")
        granted = token.get("scope")
        if (
            not isinstance(access, str)
            or not access
            or not isinstance(granted, str)
            or not set(SCOPES) <= set(granted.split())
        ):
            raise BillingCheckFailure("google_scope_missing")
        bearer = {"Authorization": f"Bearer {access}"}
        # lookupKey takes the key as a query parameter; it travels only to Google
        # over TLS, and this client never logs request URLs.
        found = await fetch_json(
            http,
            http.build_request(
                "GET", LOOKUP_URL, params={"keyString": api_key}, headers=bearer
            ),
        )
        parent = found.get("parent")
        match = PARENT.fullmatch(parent) if isinstance(parent, str) else None
        if match is None:
            raise BillingCheckFailure("google_invalid_response")
        number = match.group(1)
        billing = await fetch_json(
            http, http.build_request("GET", BILLING_URL.format(number), headers=bearer)
        )
    project = billing.get("projectId")
    enabled = billing.get("billingEnabled", False)
    account = billing.get("billingAccountName", "")
    if (
        not isinstance(project, str)
        or not PROJECT_ID.fullmatch(project)
        or billing.get("name") != f"projects/{project}/billingInfo"
        or (project.isdecimal() and project != number)
        or type(enabled) is not bool
        or not isinstance(account, str)
    ):
        raise BillingCheckFailure("google_invalid_response")
    return "billed" if enabled or account else "free"


def consume(engine: Engine, state: str):
    with engine.begin() as connection:
        return connection.execute(
            delete(checks)
            .where(
                checks.c.state_digest == state_digest(state),
                checks.c.expires_at > func.now(),
            )
            .returning(
                checks.c.account_id, checks.c.credential_revision, checks.c.verifier
            )
        ).one_or_none()


def stored_key(
    engine: Engine, vault: CredentialVault, owner: UUID, revision: UUID
) -> str:
    with engine.connect() as connection:
        sealed = connection.scalar(
            select(credentials.c.sealed).where(
                owned_credential(owner, "gemini"), credentials.c.revision == revision
            )
        )
    if sealed is None:
        raise BillingCheckFailure("credential_changed")
    try:
        return vault.unseal(owner, "gemini", revision, sealed)
    except (InvalidTag, UnicodeDecodeError, ValueError):
        raise BillingCheckFailure("credential_changed") from None


def record(engine: Engine, owner: UUID, revision: UUID, status: str) -> None:
    values = {"billing_status": status, "billing_checked_at": func.now()}
    if status == "billed":
        # A billed project can incur charges, so the attestation no longer holds.
        values["free_tier_attested"] = False
    with engine.begin() as connection:
        changed = connection.execute(
            update(credentials)
            .where(
                owned_credential(owner, "gemini"), credentials.c.revision == revision
            )
            .values(**values)
        ).rowcount
    if changed != 1:
        raise BillingCheckFailure("credential_changed")


MESSAGES = {
    "free": "Google confirmed this key's project has no billing. Return to Avenelle.",
    "billed": "Google reports billing on this key's project, so Gemini is now off. Return to Avenelle.",
    "denied": "Google sign-in was cancelled. Return to Avenelle to try again.",
    "expired": "This verification link expired. Start again from Avenelle.",
    "failed": "Google could not verify this key. Return to Avenelle to try again.",
}


def page(outcome: str, status_code: int = 200) -> HTMLResponse:
    body = (
        "<!doctype html><meta charset=utf-8>"
        '<meta name=viewport content="width=device-width,initial-scale=1">'
        f"<title>Avenelle</title><p>{escape(MESSAGES[outcome])}</p>"
    )
    return HTMLResponse(
        body,
        status_code=status_code,
        headers={
            "Cache-Control": "no-store",
            "Content-Security-Policy": "default-src 'none'",
            "Referrer-Policy": "no-referrer",
        },
    )


@router.get("/callback", response_class=HTMLResponse, include_in_schema=False)
async def callback(
    request: Request,
    state: Annotated[str, Query(max_length=128)] = "",
    code: Annotated[str, Query(max_length=2048)] = "",
    error: Annotated[str, Query(max_length=128)] = "",
) -> HTMLResponse:
    app_state = request.app.state
    settings: GoogleOAuthSettings | None = app_state.google_oauth
    vault: CredentialVault | None = app_state.credential_vault
    if settings is None or vault is None or not state:
        return page("expired", 400)
    check = await to_thread.run_sync(consume, app_state.engine, state)
    if check is None:
        return page("expired", 400)
    if error or not code:
        return page("denied", 400)
    owner, revision = check.account_id, check.credential_revision
    try:
        key = await to_thread.run_sync(
            stored_key, app_state.engine, vault, owner, revision
        )
        status = await verify(
            settings, code, check.verifier, key, app_state.google_transport
        )
        await to_thread.run_sync(record, app_state.engine, owner, revision, status)
    except BillingCheckFailure:
        return page("failed", 502)
    return page(status)


class RedactCallbackQuery(logging.Filter):
    """Keep Google's one-time code and state out of server access logs."""

    def filter(self, record: logging.LogRecord) -> bool:
        args = record.args
        if (
            isinstance(args, tuple)
            and len(args) >= 3
            and isinstance(args[2], str)
            and args[2].startswith(CALLBACK_PATH + "?")
        ):
            record.args = (*args[:2], CALLBACK_PATH + "?[redacted]", *args[3:])
        return True
