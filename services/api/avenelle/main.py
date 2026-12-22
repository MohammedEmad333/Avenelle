import logging
from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager
from os import environ
from secrets import token_urlsafe

from fastapi import FastAPI, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from sqlalchemy import select, text
from sqlalchemy.exc import OperationalError, SQLAlchemyError, TimeoutError

from avenelle.actions import router as action_router
from avenelle.auth import password_hasher, router
from avenelle.chat import router as chat_router
from avenelle.chat_schema import conversations, generations, messages, voice_sessions
from avenelle.config import Settings
from avenelle.database import make_engine
from avenelle.google_billing import GoogleOAuthSettings, RedactCallbackQuery
from avenelle.google_billing import router as billing_router
from avenelle.inference import MockProvider, Registry
from avenelle.memory import router as memory_router
from avenelle.memory_body import MemoryBodyLimit
from avenelle.memory_schema import memories, memory_operations, memory_settings
from avenelle.memory_store import MemoryVault, MockProposalEngine
from avenelle.provider_adapters import TextAdapter
from avenelle.provider_credentials import CredentialVault
from avenelle.provider_credentials import router as provider_router
from avenelle.schema import (
    accounts,
    google_billing_checks,
    provider_credentials,
    rate_limits,
    sessions,
)
from avenelle.voice_sessions import router as voice_router

logger = logging.getLogger(__name__)
logging.getLogger("uvicorn.access").addFilter(RedactCallbackQuery())


API_DOC_PATHS = frozenset({"/docs", "/docs/oauth2-redirect", "/redoc", "/openapi.json"})


def hide_api_docs(app: FastAPI) -> None:
    """Production serves no interactive docs or schema; the contract is in the repo."""
    app.router.routes[:] = [
        route
        for route in app.router.routes
        if getattr(route, "path", None) not in API_DOC_PATHS
    ]


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncIterator[None]:
    settings = Settings.from_env()
    app.state.settings = settings
    if environ.get("AVENELLE_ENV") == "production":
        hide_api_docs(app)
    app.state.dummy_password_hash = password_hasher.hash(token_urlsafe(32))
    app.state.credential_vault = CredentialVault.from_file(
        environ.get("AVENELLE_PROVIDER_KEY_FILE")
    )
    app.state.memory_vault = MemoryVault.from_file(
        environ.get("AVENELLE_MEMORY_KEY_FILE")
    )
    app.state.proposal_engine = MockProposalEngine()
    engine = make_engine(settings.database)
    app.state.engine = engine
    app.state.models = Registry([MockProvider()])
    app.state.cloud_adapters = {name: TextAdapter(name) for name in ("gemini", "groq")}
    app.state.google_oauth = GoogleOAuthSettings.from_env(
        environ.get("AVENELLE_GOOGLE_OAUTH_FILE"),
        environ.get("AVENELLE_PUBLIC_API_URL"),
    )
    app.state.google_transport = None
    try:
        yield
    finally:
        engine.dispose()


app = FastAPI(
    title="Avenelle API",
    version="0.10.0",
    description="Independent backend for the Avenelle Android companion.",
    lifespan=lifespan,
)
app.include_router(router)
app.include_router(chat_router)
app.include_router(provider_router)
app.include_router(billing_router)
app.include_router(voice_router)
app.include_router(memory_router)
app.include_router(action_router)
app.add_middleware(MemoryBodyLimit)


@app.exception_handler(RequestValidationError)
async def validation_error(_: Request, __: RequestValidationError) -> JSONResponse:
    return JSONResponse({"detail": "Invalid request"}, status_code=422)


@app.middleware("http")
async def handle_errors(
    request: Request, call_next: Callable[[Request], Awaitable[Response]]
) -> Response:
    try:
        response = await call_next(request)
    except (OperationalError, TimeoutError):
        logger.warning("Database unavailable")
        response = JSONResponse({"detail": "Service unavailable"}, status_code=503)
    except Exception:  # noqa: BLE001 - Keep request failures and credentials out of server traces.
        logger.error("Unhandled request failure")
        response = JSONResponse({"detail": "Internal server error"}, status_code=500)

    if request.scope["path"].startswith(
        (
            "/v1/auth/",
            "/v1/chat/",
            "/v1/providers",
            "/v1/voice/",
            "/v1/memory",
            "/v1/actions",
        )
    ):
        response.headers["Cache-Control"] = "no-store"
    return response


@app.get("/health/live", tags=["health"])
def live() -> dict[str, str]:
    """Report that the API process is running."""
    return {"status": "alive"}


@app.get(
    "/health/ready",
    tags=["health"],
    responses={
        503: {"model": dict[str, str], "description": "Database or schema unavailable"}
    },
)
def ready(request: Request, response: Response) -> dict[str, str]:
    """Probe PostgreSQL and the authentication schema."""
    try:
        with request.app.state.engine.connect() as connection:
            revision = connection.scalar(
                text("SELECT version_num FROM alembic_version")
            )
            if revision == "0009_groq_credentials":
                for table in (
                    accounts,
                    sessions,
                    rate_limits,
                    conversations,
                    messages,
                    generations,
                    provider_credentials,
                    google_billing_checks,
                    voice_sessions,
                    memories,
                    memory_operations,
                    memory_settings,
                ):
                    connection.execute(select(table).limit(0))
                return {"status": "ready"}
    except SQLAlchemyError:
        pass
    response.status_code = 503
    return {"status": "unavailable"}
