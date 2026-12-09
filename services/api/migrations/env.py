from alembic import context

from avenelle.chat_schema import metadata
from avenelle.config import DatabaseSettings
from avenelle.database import make_engine


def run_migrations() -> None:
    if context.is_offline_mode():
        context.configure(dialect_name="postgresql", target_metadata=metadata)
        with context.begin_transaction():
            context.run_migrations()
        return

    engine = make_engine(DatabaseSettings.from_env())
    try:
        with engine.connect() as connection:
            context.configure(connection=connection, target_metadata=metadata)
            with context.begin_transaction():
                context.run_migrations()
    finally:
        engine.dispose()


run_migrations()
