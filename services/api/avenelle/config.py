from dataclasses import dataclass, field
from os import environ
from pathlib import Path

from sqlalchemy.engine import URL, make_url
from sqlalchemy.exc import ArgumentError


@dataclass(frozen=True)
class DatabaseSettings:
    url: URL = field(repr=False)
    ssl_root_cert: Path | None = None

    @classmethod
    def from_env(cls) -> "DatabaseSettings":
        environment = environ.get("AVENELLE_ENV", "development")
        if environment not in {"development", "production"}:
            raise RuntimeError("AVENELLE_ENV must be development or production")
        try:
            url = make_url(environ.get("AVENELLE_DATABASE_URL", ""))
        except (ArgumentError, ValueError):
            raise RuntimeError(
                "AVENELLE_DATABASE_URL must be a PostgreSQL URL"
            ) from None
        if (
            url.drivername != "postgresql+psycopg"
            or not url.database
            or not url.username
        ):
            raise RuntimeError(
                "AVENELLE_DATABASE_URL requires postgresql+psycopg, a database and a user"
            )

        if environment == "development":
            return cls(url)

        if not url.host or url.host.startswith("/") or not url.password or url.query:
            raise RuntimeError(
                "Production database requires a TLS hostname, credentials and a URL without query options"
            )
        ca_path = environ.get("AVENELLE_DB_SSL_ROOT_CERT")
        if (
            not ca_path
            or not Path(ca_path).is_file()
            or not Path(ca_path).stat().st_size
        ):
            raise RuntimeError("AVENELLE_DB_SSL_ROOT_CERT must point to a CA bundle")
        return cls(url, Path(ca_path))


@dataclass(frozen=True)
class Settings:
    database: DatabaseSettings
    rate_limit_secret: bytes = field(repr=False)
    session_ttl_seconds: int
    registration_enabled: bool

    @classmethod
    def from_env(cls) -> "Settings":
        database = DatabaseSettings.from_env()
        try:
            secret = bytes.fromhex(environ.get("AVENELLE_RATE_LIMIT_SECRET", ""))
        except ValueError:
            raise RuntimeError(
                "AVENELLE_RATE_LIMIT_SECRET must contain 32 random bytes in hex"
            ) from None
        if len(secret) != 32:
            raise RuntimeError(
                "AVENELLE_RATE_LIMIT_SECRET must contain 32 random bytes in hex"
            )
        try:
            ttl = int(environ.get("AVENELLE_SESSION_TTL_SECONDS", "900"))
        except ValueError:
            raise RuntimeError(
                "AVENELLE_SESSION_TTL_SECONDS must be an integer"
            ) from None
        if not 60 <= ttl <= 900:
            raise RuntimeError(
                "AVENELLE_SESSION_TTL_SECONDS must be between 60 and 900"
            )
        return cls(
            database,
            secret,
            ttl,
            registration_enabled=environ.get("AVENELLE_ENV") != "production",
        )
