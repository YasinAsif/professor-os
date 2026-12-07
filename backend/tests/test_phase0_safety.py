"""Test Phase 0 Safety: Production settings validation & token expiration."""

import pytest
from types import SimpleNamespace
from app.config.settings import Settings


def test_production_rejects_default_postgres_password():
    """Production must refuse startup if DATABASE_URL uses postgres:postgres default credentials."""
    with pytest.raises(ValueError, match="DATABASE_URL"):
        Settings(
            ENVIRONMENT="production",
            JWT_SECRET_KEY="x" * 64,
            DATABASE_URL="postgresql+asyncpg://postgres:postgres@localhost:5432/professor_os",
        )


def test_production_rejects_debug_true():
    """Production must refuse startup if DEBUG=True."""
    with pytest.raises(ValueError, match="DEBUG"):
        Settings(
            ENVIRONMENT="production",
            JWT_SECRET_KEY="x" * 64,
            DATABASE_URL="postgresql+asyncpg://app_user:strong_pass_12345@db.railway.internal:5432/railway",
            DEBUG=True,
        )


def test_production_rejects_weak_initial_admin_password():
    """Production must refuse startup if INITIAL_ADMIN_PASSWORD is set but weak (< 12 chars)."""
    with pytest.raises(ValueError, match="INITIAL_ADMIN_PASSWORD"):
        Settings(
            ENVIRONMENT="production",
            DEBUG=False,
            JWT_SECRET_KEY="x" * 64,
            DATABASE_URL="postgresql+asyncpg://app_user:strong_pass_12345@db.railway.internal:5432/railway",
            INITIAL_ADMIN_PASSWORD="weak",
        )


def test_default_access_token_expire_is_60_minutes():
    """Access token default expiration must be 60 minutes."""
    settings = Settings(
        JWT_SECRET_KEY="x" * 64,
        DATABASE_URL="postgresql+asyncpg://app_user:strong_pass_12345@db.railway.internal:5432/railway",
    )
    assert settings.ACCESS_TOKEN_EXPIRE_MINUTES == 60


@pytest.mark.asyncio
async def test_initial_admin_bootstrap_never_resets_an_existing_account(monkeypatch):
    from unittest.mock import AsyncMock, Mock
    from app.services.admin_bootstrap import ensure_initial_admin

    existing = SimpleNamespace(email="admin@school.edu", role="teacher", hashed_password="existing-hash")
    session = SimpleNamespace(
        execute=AsyncMock(return_value=SimpleNamespace(scalar_one_or_none=lambda: existing)),
        add=Mock(), commit=AsyncMock(), flush=AsyncMock(),
    )
    created = await ensure_initial_admin(session, "admin@school.edu", "VeryStrongOneTimePassword!", "development")
    assert created is False
    assert existing.hashed_password == "existing-hash"
    assert existing.role == "teacher"
    session.commit.assert_not_awaited()


@pytest.mark.asyncio
async def test_initial_admin_bootstrap_is_disabled_without_explicit_credentials():
    from unittest.mock import AsyncMock, Mock
    from app.services.admin_bootstrap import ensure_initial_admin

    session = SimpleNamespace(execute=AsyncMock(), add=Mock(), commit=AsyncMock())
    assert await ensure_initial_admin(session, "", "", "development") is False
    session.execute.assert_not_awaited()


@pytest.mark.asyncio
async def test_initial_admin_bootstrap_creates_only_in_nonproduction(monkeypatch):
    from unittest.mock import AsyncMock, Mock
    from app.services.admin_bootstrap import ensure_initial_admin

    session = SimpleNamespace(execute=AsyncMock(), add=Mock(), commit=AsyncMock())
    assert await ensure_initial_admin(session, "admin@school.edu", "VeryStrongOneTimePassword!", "production") is False
    session.execute.assert_not_awaited()


@pytest.mark.asyncio
async def test_initial_admin_bootstrap_creates_configured_account_once():
    from unittest.mock import AsyncMock, Mock
    from app.services.admin_bootstrap import ensure_initial_admin

    session = SimpleNamespace(
        execute=AsyncMock(return_value=SimpleNamespace(scalar_one_or_none=lambda: None)),
        add=Mock(), commit=AsyncMock(),
    )
    created = await ensure_initial_admin(
        session, " Admin@School.edu ", "VeryStrongOneTimePassword!", "development"
    )
    assert created is True
    user = session.add.call_args.args[0]
    assert user.email == "admin@school.edu"
    assert user.role == "admin"
    assert user.hashed_password != "VeryStrongOneTimePassword!"
    session.commit.assert_awaited_once()


@pytest.mark.asyncio
async def test_application_startup_never_runs_demo_database_cleanup(monkeypatch):
    import asyncio
    from unittest.mock import AsyncMock
    from app.main import app, lifespan
    from app.services import exam_monitor
    from scripts import cleanup_demo_db

    cleanup = AsyncMock()

    async def wait_for_shutdown(**kwargs):
        await asyncio.Event().wait()

    monkeypatch.delenv("TESTING", raising=False)
    monkeypatch.setattr(cleanup_demo_db, "run_demo_cleanup", cleanup)
    monkeypatch.setattr(exam_monitor, "run_exam_monitor_daemon", wait_for_shutdown)
    monkeypatch.setattr("app.main.engine", SimpleNamespace(dispose=AsyncMock()))

    async with lifespan(app):
        pass

    cleanup.assert_not_awaited()
