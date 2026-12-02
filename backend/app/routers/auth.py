"""Authentication for the smart-farm API.

Accounts and sessions live in memory so the routers run without a database.
Replace ``_USERS_BY_EMAIL``, ``_USERS_BY_ID`` and ``_TOKENS`` with your
persistence layer and a signed token (JWT) when deploying for real.
"""

from __future__ import annotations

import hashlib
import secrets
from datetime import datetime, timedelta, timezone
from typing import Dict, Optional
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from pydantic import BaseModel, Field

router = APIRouter(prefix="/auth", tags=["auth"])

TOKEN_TTL = timedelta(hours=12)
_PASSWORD_ITERATIONS = 260_000
_bearer = HTTPBearer(auto_error=False)


class UserPublic(BaseModel):
    """A user as returned to clients (never includes credentials)."""

    id: str
    email: str
    full_name: str
    created_at: datetime


class RegisterRequest(BaseModel):
    email: str = Field(..., min_length=3, max_length=254)
    password: str = Field(..., min_length=8, max_length=128)
    full_name: str = Field(..., min_length=1, max_length=120)


class LoginRequest(BaseModel):
    email: str = Field(..., min_length=3, max_length=254)
    password: str = Field(..., min_length=1, max_length=128)


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_at: datetime
    user: UserPublic


class _UserRecord(BaseModel):
    id: str
    email: str
    full_name: str
    password_hash: str
    password_salt: str
    created_at: datetime

    def public(self) -> UserPublic:
        return UserPublic(
            id=self.id,
            email=self.email,
            full_name=self.full_name,
            created_at=self.created_at,
        )


class _TokenRecord(BaseModel):
    user_id: str
    expires_at: datetime


_USERS_BY_EMAIL: Dict[str, _UserRecord] = {}
_USERS_BY_ID: Dict[str, _UserRecord] = {}
_TOKENS: Dict[str, _TokenRecord] = {}


def _normalise_email(email: str) -> str:
    cleaned = email.strip().lower()
    local, _, domain = cleaned.partition("@")
    if not local or "." not in domain:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Enter a valid email address.",
        )
    return cleaned


def _hash_password(password: str, salt: str) -> str:
    return hashlib.pbkdf2_hmac(
        "sha256",
        password.encode("utf-8"),
        bytes.fromhex(salt),
        _PASSWORD_ITERATIONS,
    ).hex()


def _issue_token(user: _UserRecord) -> TokenResponse:
    token = secrets.token_urlsafe(32)
    expires_at = datetime.now(timezone.utc) + TOKEN_TTL
    _TOKENS[token] = _TokenRecord(user_id=user.id, expires_at=expires_at)
    return TokenResponse(
        access_token=token,
        expires_at=expires_at,
        user=user.public(),
    )


def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(_bearer),
) -> UserPublic:
    """Resolve the bearer token on the request to the signed-in user."""

    unauthorised = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Not authenticated.",
        headers={"WWW-Authenticate": "Bearer"},
    )
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise unauthorised

    token = credentials.credentials
    record = _TOKENS.get(token)
    if record is None:
        raise unauthorised
    if record.expires_at <= datetime.now(timezone.utc):
        _TOKENS.pop(token, None)
        raise unauthorised

    user = _USERS_BY_ID.get(record.user_id)
    if user is None:
        _TOKENS.pop(token, None)
        raise unauthorised
    return user.public()


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(payload: RegisterRequest) -> TokenResponse:
    """Create an account and return a bearer token for it."""

    email = _normalise_email(payload.email)
    if email in _USERS_BY_EMAIL:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An account with this email already exists.",
        )

    salt = secrets.token_hex(16)
    user = _UserRecord(
        id=str(uuid4()),
        email=email,
        full_name=payload.full_name.strip(),
        password_hash=_hash_password(payload.password, salt),
        password_salt=salt,
        created_at=datetime.now(timezone.utc),
    )
    _USERS_BY_EMAIL[email] = user
    _USERS_BY_ID[user.id] = user
    return _issue_token(user)


@router.post("/login", response_model=TokenResponse)
def login(payload: LoginRequest) -> TokenResponse:
    """Exchange email and password for a bearer token."""

    email = _normalise_email(payload.email)
    user = _USERS_BY_EMAIL.get(email)
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password.",
        )

    candidate = _hash_password(payload.password, user.password_salt)
    if not secrets.compare_digest(candidate, user.password_hash):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Incorrect email or password.",
        )
    return _issue_token(user)


@router.get("/me", response_model=UserPublic)
def read_current_user(current_user: UserPublic = Depends(get_current_user)) -> UserPublic:
    """Return the signed-in user's profile."""

    return current_user


@router.post("/logout", status_code=status.HTTP_204_NO_CONTENT)
def logout(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(_bearer),
    current_user: UserPublic = Depends(get_current_user),
) -> None:
    """Revoke the bearer token used for this request."""

    if credentials is not None:
        _TOKENS.pop(credentials.credentials, None)
