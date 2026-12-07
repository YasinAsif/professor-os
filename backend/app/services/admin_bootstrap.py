"""One-time, explicitly configured administrator bootstrap."""

from sqlalchemy import select

from app.core.security import hash_password
from app.models.user import User, UserRole


async def ensure_initial_admin(session, email: str, password: str, environment: str) -> bool:
    """Create the configured administrator once; never mutate an existing user.

    Returns True only when a new admin was added. Empty credentials and production
    startup are intentionally no-ops; provision production access out of band.
    """
    normalized_email = (email or "").strip().lower()
    if not normalized_email or not password or environment.lower() in {"production", "prod"}:
        return False

    result = await session.execute(select(User).where(User.email == normalized_email))
    if result.scalar_one_or_none() is not None:
        return False

    session.add(User(
        email=normalized_email,
        full_name="System Administrator",
        hashed_password=hash_password(password),
        role=UserRole.ADMIN.value,
        is_active=True,
        is_verified=True,
        is_approved=True,
    ))
    await session.commit()
    return True
