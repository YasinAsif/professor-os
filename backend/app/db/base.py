"""ProfessorOS – Database engine, session factory, and base model."""

from sqlalchemy.ext.asyncio import (
    AsyncSession,
    async_sessionmaker,
    create_async_engine,
)
from sqlalchemy.orm import DeclarativeBase

from app.core.config import get_settings

settings = get_settings()

_is_sqlite = settings.DATABASE_URL.startswith("sqlite")
_engine_kwargs = {"echo": settings.DEBUG, "pool_pre_ping": True}
if not _is_sqlite:
    _engine_kwargs["pool_size"] = getattr(settings, "DB_POOL_SIZE", 20)
    _engine_kwargs["max_overflow"] = getattr(settings, "DB_MAX_OVERFLOW", 10)
    _engine_kwargs["pool_timeout"] = getattr(settings, "DB_POOL_TIMEOUT", 30)
    if "postgresql" in settings.DATABASE_URL:
        _engine_kwargs.setdefault("connect_args", {})
        _engine_kwargs["connect_args"].setdefault("server_settings", {
            "lock_timeout": "10000",
            "statement_timeout": "30000",
        })
        _engine_kwargs["connect_args"].setdefault("timeout", 10)

engine = create_async_engine(settings.DATABASE_URL, **_engine_kwargs)

async_session = async_sessionmaker(
    engine,
    class_=AsyncSession,
    expire_on_commit=False,
)
async_session_factory = async_session


class Base(DeclarativeBase):
    """Base class for all SQLAlchemy models."""
    pass


async def lock_row(db: AsyncSession, model, row_id: int) -> None:
    """Hold a row lock until this transaction ends (SELECT ... FOR UPDATE).

    Use before a "check, then insert" rule that spans several rows, so two requests
    for the same row run one after the other and the second re-checks after the first
    committed (Postgres READ COMMITTED). SQLite skips FOR UPDATE; it serializes writes.
    """
    from sqlalchemy import select

    await db.execute(select(model.id).where(model.id == row_id).with_for_update())


async def get_db():
    """Yield an async database session per request."""
    async with async_session() as session:
        try:
            yield session
            await session.commit()
        except Exception:
            await session.rollback()
            raise
        finally:
            await session.close()
