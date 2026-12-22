import pytest
from httpx import AsyncClient, ASGITransport
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker, AsyncSession
from app.main import app
from app.core.security import hash_password
from app.models.user import User
from app.db.base import get_db

PROFESSOR_EMAIL = "dr.tariq@professoros.edu.pk"
PROFESSOR_PASSWORD = "professor123"


@pytest.fixture
async def auth_client(monkeypatch):
    """App client backed by in-memory SQLite and an in-memory token blacklist."""
    from app.models.course import Course, Enrollment

    sqlite_engine = create_async_engine("sqlite+aiosqlite:///:memory:")
    async with sqlite_engine.begin() as conn:
        await conn.run_sync(User.__table__.create, checkfirst=True)
        await conn.run_sync(Course.__table__.create, checkfirst=True)
        await conn.run_sync(Enrollment.__table__.create, checkfirst=True)
    session_factory = async_sessionmaker(sqlite_engine, expire_on_commit=False, class_=AsyncSession)

    prof = User(
        id=1,
        email=PROFESSOR_EMAIL,
        full_name="Dr Tariq",
        hashed_password=hash_password(PROFESSOR_PASSWORD),
        role="professor",
        is_verified=True,
        is_active=True,
        is_approved=True,
    )
    async with session_factory() as session:
        session.add(prof)
        await session.commit()

    async def override_get_db():
        async with session_factory() as session:
            try:
                yield session
                await session.commit()
            except Exception:
                await session.rollback()
                raise

    app.dependency_overrides[get_db] = override_get_db

    # In-memory blacklist store for Redis-free test execution
    revoked_tokens = set()

    async def mock_blacklist(jti, ttl_seconds=3600, **kwargs):
        revoked_tokens.add(jti)
        return True

    async def mock_is_blacklisted(jti, **kwargs):
        return jti in revoked_tokens

    import app.services.cache_service as cs
    monkeypatch.setattr(cs, "blacklist_token", mock_blacklist)
    monkeypatch.setattr(cs, "is_token_blacklisted", mock_is_blacklisted)

    try:
        async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
            yield client
    finally:
        app.dependency_overrides.pop(get_db, None)
        await sqlite_engine.dispose()


async def _login(client):
    res = await client.post(
        "/api/v1/auth/login",
        json={"email": PROFESSOR_EMAIL, "password": PROFESSOR_PASSWORD},
    )
    assert res.status_code == 200, res.text
    return res.json()


def _bearer(tokens):
    return {"Authorization": f"Bearer {tokens['access_token']}"}


@pytest.mark.asyncio
async def test_logout_revokes_token_and_rejects_subsequent_calls(auth_client):
    """Item 6: Verify that logging out invalidates the token and prevents further access in default suite."""
    client = auth_client
    # 1. Login to obtain access token
    headers = _bearer(await _login(client))

    # 2. Token should be valid for authenticated requests
    res_me = await client.get("/api/v1/users/me", headers=headers)
    assert res_me.status_code == 200

    # 3. Call logout
    res_logout = await client.post("/api/v1/auth/logout", headers=headers)
    assert res_logout.status_code == 200
    assert res_logout.json()["message"] == "Logged out successfully."

    # 4. Same token should now be rejected as revoked (401)
    res_me_after = await client.get("/api/v1/users/me", headers=headers)
    assert res_me_after.status_code == 401
    assert "revoked" in res_me_after.json()["detail"].lower()


@pytest.mark.asyncio
async def test_logout_signs_out_only_this_device(auth_client):
    """Logout on one device leaves other devices and a kept biometric token working."""
    client = auth_client
    device_a = await _login(client)
    device_b = await _login(client)

    # Device A logs out and keeps its refresh token for biometric sign-in.
    res = await client.post("/api/v1/auth/logout", headers=_bearer(device_a))
    assert res.status_code == 200

    # Device B is still signed in.
    res_b = await client.get("/api/v1/users/me", headers=_bearer(device_b))
    assert res_b.status_code == 200

    # Device A's kept refresh token still works (biometric sign-in after logout).
    res_refresh = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": device_a["refresh_token"]}
    )
    assert res_refresh.status_code == 200, res_refresh.text


@pytest.mark.asyncio
async def test_logout_revokes_sent_refresh_token(auth_client):
    """A refresh token sent with logout cannot mint new access tokens afterwards."""
    client = auth_client
    tokens = await _login(client)

    res = await client.post(
        "/api/v1/auth/logout",
        headers=_bearer(tokens),
        json={"refresh_token": tokens["refresh_token"]},
    )
    assert res.status_code == 200

    res_refresh = await client.post(
        "/api/v1/auth/refresh", json={"refresh_token": tokens["refresh_token"]}
    )
    assert res_refresh.status_code == 401


@pytest.mark.asyncio
async def test_logout_ignores_another_users_refresh_token(auth_client):
    """Logout must not revoke a refresh token that belongs to a different user."""
    import app.services.cache_service as cs
    from app.core.security import create_refresh_token, decode_token

    client = auth_client
    tokens = await _login(client)
    other_users_refresh = create_refresh_token(999)

    res = await client.post(
        "/api/v1/auth/logout",
        headers=_bearer(tokens),
        json={"refresh_token": other_users_refresh},
    )
    assert res.status_code == 200
    assert not await cs.is_token_blacklisted(decode_token(other_users_refresh)["jti"])


@pytest.mark.asyncio
async def test_serve_flutter_path_traversal_blocked():
    """Verify that path traversal attempts to sensitive files are blocked with 403."""
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        res = await client.get("/../../backend/.env")
        assert res.status_code in (403, 404)
        if res.status_code == 403:
            assert res.json()["detail"] == "Access denied."
