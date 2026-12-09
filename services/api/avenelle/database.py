from sqlalchemy import create_engine
from sqlalchemy.engine import Engine

from avenelle.config import DatabaseSettings


def make_engine(settings: DatabaseSettings) -> Engine:
    connect_args = {
        "connect_timeout": 3,
        "options": "-c statement_timeout=5000 -c lock_timeout=3000",
    }
    if settings.ssl_root_cert:
        connect_args["sslmode"] = "verify-full"
        connect_args["sslrootcert"] = str(settings.ssl_root_cert)
    return create_engine(
        settings.url,
        connect_args=connect_args,
        hide_parameters=True,
        pool_pre_ping=True,
        pool_size=5,
        max_overflow=5,
        pool_timeout=3,
    )
