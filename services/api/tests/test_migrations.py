from uuid import uuid4

from alembic import command
from alembic.config import Config
from sqlalchemy import func, insert, inspect, select

from avenelle.chat_schema import metadata
from avenelle.config import DatabaseSettings
from avenelle.database import make_engine
from avenelle.schema import accounts


def test_upgrade_downgrade_and_model_drift(database_env: None) -> None:
    config = Config("alembic.ini")
    expected_tables = set(metadata.tables)
    engine = make_engine(DatabaseSettings.from_env())
    try:
        command.downgrade(config, "base")
        assert expected_tables.isdisjoint(inspect(engine).get_table_names())
        command.upgrade(config, "head")
        assert expected_tables <= set(inspect(engine).get_table_names())
        command.check(config)
        command.downgrade(config, "base")
        assert expected_tables.isdisjoint(inspect(engine).get_table_names())
        command.upgrade(config, "head")
        assert expected_tables <= set(inspect(engine).get_table_names())
    finally:
        engine.dispose()


def test_chat_rollback_preserves_accounts(database_env: None) -> None:
    config = Config("alembic.ini")
    engine = make_engine(DatabaseSettings.from_env())
    try:
        command.upgrade(config, "head")
        owner = uuid4()
        with engine.begin() as connection:
            connection.execute(
                insert(accounts).values(
                    id=owner,
                    email=f"{owner}@example.com",
                    password_hash="synthetic",
                    created_at=func.now(),
                )
            )
        command.downgrade(config, "0001_accounts_sessions")
        assert "messages" not in inspect(engine).get_table_names()
        with engine.connect() as connection:
            assert (
                connection.scalar(select(accounts.c.id).where(accounts.c.id == owner))
                == owner
            )
        command.upgrade(config, "head")
        assert "messages" in inspect(engine).get_table_names()
    finally:
        engine.dispose()
