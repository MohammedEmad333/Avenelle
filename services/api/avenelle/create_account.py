"""Create one account from the server terminal.

Production refuses public registration until email ownership can be verified.
The operator runs this on the server instead:

    python -m avenelle.create_account owner@example.com

It reads the database settings from the same environment as the API, asks for
the password twice without echoing it, and never prints or logs it. An existing
account is left unchanged.
"""

import argparse
import sys
from getpass import getpass
from uuid import uuid4

from pydantic import ValidationError
from sqlalchemy import func
from sqlalchemy.dialects.postgresql import insert

from avenelle.auth import Credentials, password_hasher
from avenelle.config import DatabaseSettings
from avenelle.database import make_engine
from avenelle.schema import accounts


def main(argv: list[str] | None = None, ask=getpass) -> int:
    parser = argparse.ArgumentParser(
        prog="python -m avenelle.create_account",
        description="Create one Avenelle account without public registration.",
    )
    parser.add_argument("email")
    args = parser.parse_args(argv)
    password = ask("Password (15 to 128 characters): ")
    if ask("Repeat the password: ") != password:
        print("The passwords do not match. Nothing was created.", file=sys.stderr)
        return 1
    try:
        data = Credentials(email=args.email, password=password)
    except ValidationError:
        print(
            "Use a valid email address and a 15 to 128 character password.",
            file=sys.stderr,
        )
        return 1
    engine = make_engine(DatabaseSettings.from_env())
    try:
        with engine.begin() as connection:
            created = connection.execute(
                insert(accounts)
                .values(
                    id=uuid4(),
                    email=data.email,
                    password_hash=password_hasher.hash(
                        data.password.get_secret_value()
                    ),
                    created_at=func.now(),
                )
                .on_conflict_do_nothing(index_elements=[accounts.c.email])
                .returning(accounts.c.id)
            ).scalar_one_or_none()
    finally:
        engine.dispose()
    if created is None:
        print(f"{data.email} already has an account. Nothing changed.", file=sys.stderr)
        return 1
    print(f"Created the account for {data.email}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
