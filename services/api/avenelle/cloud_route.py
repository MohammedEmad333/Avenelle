"""Per-request authorization of the free-tier text routes (Gemini and Groq).

A cloud route exists only for one request: it needs the caller's stored
credential for the model's provider, billing evidence for that key, an
allowlisted free model, and the caller's explicit cloud consent. For Gemini the
evidence is a Google check reporting no billing, or the owner's attestation
while Google has not reported billing. For Groq it is the owner's attestation
that the key's account is on the free plan.
"""

from collections.abc import Mapping
from datetime import UTC, datetime, timedelta
from uuid import UUID

from cryptography.exceptions import InvalidTag
from sqlalchemy import select
from sqlalchemy.engine import Engine

from avenelle.inference import Provider, RouteDenied
from avenelle.provider_adapters import (
    FREE_MODELS,
    ApprovedTextProvider,
    DiscoveredModel,
    Eligibility,
    TextAdapter,
    free_model_provider,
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
    adapters: Mapping[str, TextAdapter] | None = None,
) -> Provider:
    provider = free_model_provider(model)
    if not allow_cloud or vault is None or provider is None:
        raise RouteDenied
    with engine.connect() as connection:
        row = connection.execute(
            select(
                credentials.c.revision,
                credentials.c.sealed,
                credentials.c.free_tier_attested,
                credentials.c.billing_status,
            ).where(owned_credential(owner, provider))
        ).one_or_none()
    if row is None or not gemini_key_eligible(
        row.free_tier_attested is True, row.billing_status
    ):
        # Groq has no billing check, so its rule reduces to the attestation.
        raise RouteDenied
    try:
        key = vault.unseal(owner, provider, row.revision, row.sealed)
    except (InvalidTag, UnicodeDecodeError, ValueError):
        raise RouteDenied from None
    now = datetime.now(UTC)
    evidence = Eligibility(
        owner=str(owner),
        credential_revision=str(row.revision),
        provider=provider,
        model=model,
        capability="text",
        checked_at=now,
        expires_at=now + EVIDENCE_TTL,
        billing_verified=True,
        privacy_approved=True,
        zero_price=True,
    )
    return ApprovedTextProvider(
        (adapters or {}).get(provider) or TextAdapter(provider),
        key,
        str(owner),
        str(row.revision),
        DiscoveredModel(model, FREE_MODELS[provider][model], False),
        evidence,
    )
