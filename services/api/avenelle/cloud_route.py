"""Per-request authorization of the Gemini free-tier text route.

A cloud route exists only for one request: it needs the caller's stored Gemini
credential, billing evidence for that key (a Google check reporting no billing,
or the owner's attestation while Google has not reported billing), an
allowlisted free model, and the caller's explicit cloud consent.
"""

from datetime import UTC, datetime, timedelta
from uuid import UUID

from cryptography.exceptions import InvalidTag
from sqlalchemy import select
from sqlalchemy.engine import Engine

from avenelle.inference import Provider, RouteDenied
from avenelle.provider_adapters import (
    GEMINI_FREE_MODELS,
    ApprovedTextProvider,
    DiscoveredModel,
    Eligibility,
    TextAdapter,
    gemini_key_eligible,
)
from avenelle.provider_credentials import CredentialVault, owned_credential
from avenelle.schema import provider_credentials as credentials

EVIDENCE_TTL = timedelta(minutes=5)


def resolve(
    engine: Engine,
    vault: CredentialVault | None,
    owner: UUID,
    model: str,
    *,
    allow_cloud: bool,
    adapter: TextAdapter | None = None,
) -> Provider:
    if not allow_cloud or vault is None or model not in GEMINI_FREE_MODELS:
        raise RouteDenied
    with engine.connect() as connection:
        row = connection.execute(
            select(
                credentials.c.revision,
                credentials.c.sealed,
                credentials.c.free_tier_attested,
                credentials.c.billing_status,
            ).where(owned_credential(owner, "gemini"))
        ).one_or_none()
    if row is None or not gemini_key_eligible(
        row.free_tier_attested is True, row.billing_status
    ):
        raise RouteDenied
    try:
        key = vault.unseal(owner, "gemini", row.revision, row.sealed)
    except (InvalidTag, UnicodeDecodeError, ValueError):
        raise RouteDenied from None
    now = datetime.now(UTC)
    evidence = Eligibility(
        owner=str(owner),
        credential_revision=str(row.revision),
        provider="gemini",
        model=model,
        capability="text",
        checked_at=now,
        expires_at=now + EVIDENCE_TTL,
        billing_verified=True,
        privacy_approved=True,
        zero_price=True,
    )
    return ApprovedTextProvider(
        adapter or TextAdapter("gemini"),
        key,
        str(owner),
        str(row.revision),
        DiscoveredModel(model, GEMINI_FREE_MODELS[model], False),
        evidence,
    )
