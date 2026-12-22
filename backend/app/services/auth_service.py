"""ProfessorOS – Authentication service (login, register, lockout, tokens)."""

import asyncio
from datetime import datetime, timedelta, timezone
from typing import Optional, Tuple

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.config import get_settings
from app.core.security import (
    create_access_token,
    create_email_token,
    create_refresh_token,
    decode_token,
    hash_password,
    verify_password,
)
from app.models.user import User
from app.services.email_service import (
    send_password_reset_email,
    send_verification_email,
    send_welcome_email,
)
from app.services.registration_policy import registration_flags


class AuthService:
    """Handles all authentication logic."""

    def __init__(self, db: AsyncSession):
        self.db = db
        self.settings = get_settings()

    async def register(
        self, email: str, full_name: str, password: str, role: str = "student"
    ) -> Tuple[User, Optional[str], bool]:
        """
        Register a new user. Returns (user, verification_token, needs_approval).
        Raises ValueError if email already exists.
        """
        existing = await self.db.execute(
            select(User).where(User.email == email.lower())
        )
        if existing.scalar_one_or_none():
            raise ValueError("An account with this email already exists.")

        flags = registration_flags(role)
        needs_approval = flags["needs_approval"]

        user = User(
            email=email.lower(),
            full_name=full_name,
            hashed_password=hash_password(password),
            role=role,
            is_verified=flags["is_verified"],
            is_active=True,
            is_approved=not needs_approval,
        )
        self.db.add(user)
        await self.db.flush()

        token: Optional[str] = None
        if not flags["is_verified"]:
            token = create_email_token(user.email, purpose="verify")
            verify_url = f"{self.settings.FRONTEND_URL}/auth/verify-email?token={token}"
            await asyncio.to_thread(send_verification_email, user.email, user.full_name, verify_url)

        return user, token, needs_approval

    async def login(self, email: str, password: str) -> Tuple[str, str]:
        """
        Authenticate user. Returns (access_token, refresh_token).
        Raises ValueError with descriptive messages for all failure cases.
        """
        user = await self._get_user_by_email(email)
        if not user:
            raise ValueError("Invalid email or password.")

        # Check verification first – no point in counting attempts for unverified users
        if not user.is_verified:
            raise ValueError("UNVERIFIED:Please verify your email before signing in.")

        # Check account suspension
        if not user.is_active:
            raise ValueError("Your account has been suspended. Contact your administrator.")

        # Check admin approval (professors / TAs)
        if not user.is_approved:
            raise ValueError("Your account is pending admin approval. You will be notified once approved.")

        # Check lockout
        if user.locked_until and user.locked_until > datetime.now(timezone.utc):
            remaining = (user.locked_until - datetime.now(timezone.utc)).seconds
            minutes = remaining // 60
            seconds = remaining % 60
            raise ValueError(
                f"Account is temporarily locked. Try again in {minutes}:{seconds:02d}."
            )

        # Verify password
        is_valid = await asyncio.to_thread(verify_password, password, user.hashed_password)
        if not is_valid:
            user.failed_attempts += 1
            if user.failed_attempts >= self.settings.MAX_LOGIN_ATTEMPTS:
                user.locked_until = datetime.now(timezone.utc) + timedelta(
                    minutes=self.settings.LOCKOUT_DURATION_MINUTES
                )
                user.failed_attempts = 0
                await self.db.commit()  # the error below rolls the request back; the lock must survive it
                raise ValueError(
                    f"Too many failed attempts. Account locked for {self.settings.LOCKOUT_DURATION_MINUTES} minutes."
                )
            await self.db.commit()  # keep the count although this request ends in an error
            remaining_attempts = self.settings.MAX_LOGIN_ATTEMPTS - user.failed_attempts
            raise ValueError(
                f"Incorrect password. {remaining_attempts} attempt(s) remaining."
            )

        # Success – reset counters
        user.failed_attempts = 0
        user.locked_until = None
        await self.db.flush()

        access_token = create_access_token(user.id, user.role)
        refresh_token = create_refresh_token(user.id)
        return access_token, refresh_token

    async def refresh(self, refresh_token: str) -> str:
        """Issue a new access token from a valid refresh token."""
        payload = decode_token(refresh_token)
        if not payload or payload.get("type") != "refresh":
            raise ValueError("Invalid or expired refresh token.")

        jti = payload.get("jti")
        if jti:
            from app.services.cache_service import is_token_blacklisted
            if await is_token_blacklisted(jti):
                raise ValueError("Refresh token has been revoked.")

        try:
            user_id = int(payload["sub"])
        except (KeyError, TypeError, ValueError) as exc:
            raise ValueError("Invalid or expired refresh token.") from exc

        user = await self.db.get(User, user_id)
        if not user or not user.is_active:
            raise ValueError("User not found or account suspended.")
        if not getattr(user, "is_verified", True) or not getattr(user, "is_approved", True):
            raise ValueError("Account is not verified or pending approval.")

        token_valid_after = getattr(user, "token_valid_after", None)
        if token_valid_after and payload.get("iat"):
            raw_iat = payload["iat"]
            iat_dt = (
                datetime.fromtimestamp(raw_iat, tz=timezone.utc)
                if isinstance(raw_iat, (int, float))
                else raw_iat
            )
            if iat_dt < token_valid_after.replace(microsecond=0):
                raise ValueError("Session has been revoked. Please sign in again.")

        return create_access_token(user.id, user.role)

    async def verify_email(self, token: str) -> User:
        """Verify a user's email using the token from the verification link."""
        payload = decode_token(token)
        if not payload or payload.get("type") != "verify":
            raise ValueError("Invalid or expired verification link.")

        user = await self._get_user_by_email(payload["sub"])
        if not user:
            raise ValueError("User not found.")

        if user.is_verified:
            return user

        user.is_verified = True
        await self.db.flush()

        await asyncio.to_thread(send_welcome_email, user.email, user.full_name, user.role)
        return user

    async def forgot_password(self, email: str) -> Optional[str]:
        """Generate a password reset token (returns None if user not found, for security)."""
        user = await self._get_user_by_email(email)
        if not user:
            return None  # Don't reveal whether email exists

        token = create_email_token(user.email, purpose="reset")
        reset_url = f"{self.settings.FRONTEND_URL}/auth/reset-password?token={token}"
        await asyncio.to_thread(send_password_reset_email, user.email, user.full_name, reset_url)

        return token

    async def reset_password(self, token: str, new_password: str) -> User:
        """Reset password using a valid reset token."""
        payload = decode_token(token)
        if not payload or payload.get("type") != "reset":
            raise ValueError("Invalid or expired reset link.")

        jti = payload.get("jti")
        from app.services.cache_service import is_token_blacklisted, blacklist_token
        if jti and await is_token_blacklisted(jti):
            raise ValueError("This reset link has already been used.")

        user = await self._get_user_by_email(payload["sub"])
        if not user:
            raise ValueError("User not found.")

        # Reject if token was issued before the user's latest token invalidation / password reset
        iat = payload.get("iat")
        if iat is not None and user.token_valid_after is not None:
            token_issued_at = datetime.fromtimestamp(iat, tz=timezone.utc)
            if token_issued_at < user.token_valid_after:
                raise ValueError("This reset link has expired or has already been used.")

        user.hashed_password = hash_password(new_password)
        user.failed_attempts = 0
        user.locked_until = None
        user.token_valid_after = datetime.now(timezone.utc)
        if jti:
            import time
            exp = payload.get("exp")
            remaining_ttl = int(exp - time.time()) if exp else 86400
            await blacklist_token(jti, ttl_seconds=max(remaining_ttl, 60))
        await self.db.flush()
        return user

    async def resend_verification(self, email: str) -> str:
        """Resend verification email. Returns the token."""
        user = await self._get_user_by_email(email)
        if not user:
            raise ValueError("No account found with this email.")
        if user.is_verified:
            raise ValueError("Email is already verified.")

        token = create_email_token(user.email, purpose="verify")
        verify_url = f"{self.settings.FRONTEND_URL}/auth/verify-email?token={token}"
        await asyncio.to_thread(send_verification_email, user.email, user.full_name, verify_url)
        return token

    async def revoke_all_sessions(self, user_id: int) -> None:
        """Sign out from all devices by invalidating all tokens issued prior to now."""
        user = await self.db.get(User, user_id)
        if user:
            now = datetime.now(timezone.utc)
            user.updated_at = now
            user.token_valid_after = now
            await self.db.flush()

    # ── Private helpers ───────────────────────────────

    async def _get_user_by_email(self, email: str) -> Optional[User]:
        result = await self.db.execute(
            select(User).where(User.email == email.lower())
        )
        return result.scalar_one_or_none()
