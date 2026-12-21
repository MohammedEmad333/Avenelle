from collections.abc import AsyncIterator, Iterable
from dataclasses import dataclass
from enum import StrEnum
from typing import Protocol

from anyio import sleep


class Target(StrEnum):
    MOCK = "mock"
    CLOUD = "cloud"
    DEVICE = "device"


class Tone(StrEnum):
    BALANCED = "balanced"
    WARM = "warm"
    CONCISE = "concise"


class Address(StrEnum):
    """How the user wants to be addressed in gendered languages such as Arabic."""

    UNSPECIFIED = "unspecified"
    MALE = "male"
    FEMALE = "female"


@dataclass(frozen=True)
class Style:
    tone: Tone = Tone.BALANCED
    address: Address = Address.UNSPECIFIED


@dataclass(frozen=True)
class Capability:
    model: str
    target: Target
    max_context_chars: int
    max_output_chars: int
    maximum_cost_micros: int
    streaming_text: bool = True


@dataclass(frozen=True)
class PromptMessage:
    role: str
    text: str


@dataclass(frozen=True)
class RequestPolicy:
    allow_cloud: bool = False
    max_cost_micros: int = 0


class ProviderStream(Protocol):
    def __aiter__(self) -> AsyncIterator[str]: ...
    async def __anext__(self) -> str: ...
    async def aclose(self) -> None: ...


class Provider(Protocol):
    capability: Capability

    def stream(
        self, messages: tuple[PromptMessage, ...], style: Style
    ) -> ProviderStream: ...


class RouteDenied(Exception):
    pass


class Registry:
    def __init__(self, providers: Iterable[Provider]) -> None:
        self.providers: dict[str, Provider] = {}
        for provider in providers:
            if provider.capability.model in self.providers:
                raise ValueError("Duplicate model ID")
            self.providers[provider.capability.model] = provider

    def capabilities(self) -> list[Capability]:
        return [provider.capability for provider in self.providers.values()]

    def route(self, model: str, target: Target, policy: RequestPolicy) -> Provider:
        provider = self.providers.get(model)
        if (
            provider is None
            or provider.capability.target != target
            or not provider.capability.streaming_text
        ):
            raise RouteDenied
        if target is Target.CLOUD and not policy.allow_cloud:
            raise RouteDenied
        # This milestone disables paid inference even when a client requests a budget.
        if provider.capability.maximum_cost_micros != 0 or policy.max_cost_micros != 0:
            raise RouteDenied
        return provider


class MockProvider:
    capability = Capability("avenelle-mock", Target.MOCK, 12000, 1200, 0)

    async def stream(
        self, messages: tuple[PromptMessage, ...], style: Style
    ) -> AsyncIterator[str]:
        message = messages[-1].text
        arabic = any("\u0600" <= character <= "\u06ff" for character in message)
        if arabic:
            replies = {
                Tone.BALANCED: "خلّينا نقسّم الموضوع لخطوات. ما أول شيء بدك نشتغل عليه؟",
                Tone.WARM: "أنا معك. احكي لي أكثر عن اللي شاغل بالك، ومنبلّش بخطوة صغيرة.",
                Tone.CONCISE: "شو أول خطوة بدك نبلّش فيها؟",
            }
        else:
            replies = {
                Tone.BALANCED: "Let’s break this down into steps. What would you like to tackle first?",
                Tone.WARM: "I’m here with you. Tell me what’s on your mind, and we can start with one small step.",
                Tone.CONCISE: "What would you like to start with?",
            }
        words = replies[style.tone].split()
        for index, word in enumerate(words):
            await sleep(0.035)
            yield word if index == 0 else f" {word}"
