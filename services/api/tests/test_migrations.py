from alembic import command
from alembic.config import Config
from sqlalchemy import inspect

from avenelle.config import DatabaseSettings
from avenelle.database import make_engine
from avenelle.schema import metadata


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
