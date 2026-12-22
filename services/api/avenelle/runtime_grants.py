"""Least-privilege grants for the API's runtime database role.

Migrations run as the schema owner. Afterwards the owner grants the runtime
role only what the API needs (docs/security/permissions-and-privacy.md):

    python -m avenelle.runtime_grants avenelle_app

The database settings come from the environment, as for Alembic. Re-running it
is safe; it only grants.
"""

import re
import sys

from sqlalchemy.engine import Connection

from avenelle.config import DatabaseSettings
from avenelle.database import make_engine

ROLE = re.compile(r"[a-z_][a-z0-9_]{0,62}")
RUNTIME_GRANTS = (
    "GRANT USAGE ON SCHEMA public TO {role}",
    "GRANT SELECT, INSERT ON accounts TO {role}",
    "GRANT UPDATE (address) ON accounts TO {role}",
    "GRANT SELECT, INSERT, DELETE ON access_sessions TO {role}",
    "GRANT SELECT, INSERT, UPDATE, DELETE ON device_sessions TO {role}",
    "GRANT SELECT, INSERT, UPDATE, DELETE ON auth_rate_limits TO {role}",
    "GRANT SELECT ON alembic_version TO {role}",
    "GRANT SELECT, INSERT, UPDATE ON conversations, generations TO {role}",
    "GRANT SELECT, INSERT ON messages TO {role}",
    (
        "GRANT SELECT, INSERT, UPDATE, DELETE ON provider_credentials, "
        "google_billing_checks, voice_sessions, memories, memory_operations, "
        "memory_settings TO {role}"
    ),
)


def grant_runtime(connection: Connection, role: str) -> None:
    if not ROLE.fullmatch(role):
        raise ValueError("Runtime role must be a plain lowercase identifier")
    for statement in RUNTIME_GRANTS:
        connection.exec_driver_sql(statement.format(role=role))


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 1:
        print("Usage: python -m avenelle.runtime_grants ROLE", file=sys.stderr)
        return 2
    engine = make_engine(DatabaseSettings.from_env())
    try:
        with engine.begin() as connection:
            grant_runtime(connection, args[0])
    finally:
        engine.dispose()
    print(f"Granted runtime access to {args[0]}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
