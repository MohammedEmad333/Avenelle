"""Validate proposed Android handoffs. The server never executes a device action."""

import re
from typing import Annotated, Literal
from urllib.parse import urlsplit
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field, StringConstraints, field_validator

from avenelle.auth import owner_for_session, session_digest, throttle

router = APIRouter(prefix="/v1/actions", tags=["actions"])
Digest = Annotated[bytes, Depends(session_digest)]
Component = Annotated[
    str, StringConstraints(pattern=r"^[A-Za-z0-9_.]+/[A-Za-z0-9_.$]+$", max_length=256)
]
Url = Annotated[str, StringConstraints(min_length=9, max_length=2048)]
HOST = re.compile(r"[A-Za-z0-9](?:[A-Za-z0-9.-]*[A-Za-z0-9])?")


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)


class OpenApp(Strict):
    action: Literal["apps.open"]
    target: Component


class OpenUrl(Strict):
    action: Literal["web.open"]
    target: Url

    @field_validator("target")
    @classmethod
    def validate_target(cls, value: str) -> str:
        if (
            not value.startswith("https://")
            or not value.isascii()
            or any(
                character.isspace() or ord(character) < 32 or ord(character) == 127
                for character in value
            )
            or "\\" in value
        ):
            raise ValueError("Invalid HTTPS destination")
        parsed = urlsplit(value)
        if (
            not parsed.hostname
            or not HOST.fullmatch(parsed.hostname)
            or parsed.port not in (None, 443)
            or parsed.username is not None
            or "%" in parsed.netloc
        ):
            raise ValueError("Invalid HTTPS authority")
        return value


Handoff = Annotated[OpenApp | OpenUrl, Field(discriminator="action")]


class ValidatedHandoff(BaseModel):
    account: UUID
    proposal: Handoff


@router.post("/validate", response_model=ValidatedHandoff)
def validate_handoff(
    proposal: Handoff, request: Request, digest: Digest
) -> ValidatedHandoff:
    owner = owner_for_session(request.app.state.engine, digest).id
    throttle(request, "validate_action", str(owner), 120, 60)
    if isinstance(proposal, OpenApp) and ".." in proposal.target:
        raise HTTPException(422, "Invalid launcher target")
    return ValidatedHandoff(account=owner, proposal=proposal)
