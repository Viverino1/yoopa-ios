import os
import re
from functools import lru_cache

import httpx
import jwt
from fastapi import FastAPI, HTTPException, Path, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from fastapi import Depends
from pydantic import BaseModel

from sharing import sharing_routes

app = FastAPI(title="Yoopa Profile API")
bearer = HTTPBearer(auto_error=False)
user_id_pattern = r"^user_[a-zA-Z0-9_]{1,95}$"


class Profile(BaseModel):
    name: str
    imageURL: str | None
    email: str | None


@lru_cache(maxsize=1)
def clerk_jwks(issuer: str) -> jwt.PyJWKClient:
    return jwt.PyJWKClient(f"{issuer}/.well-known/jwks.json", timeout=5)


def authenticate(token: str, issuer: str) -> str:
    try:
        signing_key = clerk_jwks(issuer).get_signing_key_from_jwt(token)
        claims = jwt.decode(
            token, signing_key.key, algorithms=["RS256"], issuer=issuer,
            options={
                "require": ["exp", "iat", "iss", "nbf", "sid", "sub"],
                "verify_aud": False,
            },
            leeway=5,
        )
    except jwt.PyJWKClientConnectionError as error:
        raise HTTPException(502, "Clerk session verification unavailable") from error
    except jwt.PyJWTError as error:
        raise HTTPException(401, "Invalid Clerk session") from error

    user_id = claims["sub"]
    session_id = claims["sid"]
    authorized_parties = {
        origin.strip() for origin in os.getenv("CLERK_AUTHORIZED_PARTIES", "").split(",")
        if origin.strip()
    }
    if (
        not re.fullmatch(user_id_pattern, user_id)
        or not isinstance(session_id, str)
        or not session_id.startswith("sess_")
        or claims.get("sts", "active") != "active"
        or ("azp" in claims and claims["azp"] not in authorized_parties)
    ):
        raise HTTPException(401, "Invalid Clerk session")
    return user_id


def current_user(credentials: HTTPAuthorizationCredentials | None = Depends(bearer)) -> str:
    if credentials is None:
        raise HTTPException(401, "Clerk session required", headers={"WWW-Authenticate": "Bearer"})
    issuer = os.getenv("CLERK_ISSUER", "").rstrip("/")
    if not issuer.startswith("https://"):
        raise HTTPException(503, "Clerk session verification is not configured")
    return authenticate(credentials.credentials, issuer)


app.include_router(sharing_routes(current_user))


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.get("/profiles/{friend_id}", response_model=Profile)
def get_profile(
    response: Response,
    friend_id: str = Path(pattern=user_id_pattern),
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
) -> Profile:
    if credentials is None:
        raise HTTPException(401, "Clerk session required", headers={"WWW-Authenticate": "Bearer"})

    secret_key = os.getenv("CLERK_SECRET_KEY")
    issuer = os.getenv("CLERK_ISSUER", "").rstrip("/")
    if not secret_key or not issuer.startswith("https://"):
        raise HTTPException(503, "Clerk profile service is not configured")

    authenticate(credentials.credentials, issuer)

    try:
        result = httpx.get(
            f"https://api.clerk.com/v1/users/{friend_id}",
            headers={"Authorization": f"Bearer {secret_key}"},
            timeout=8,
        )
    except httpx.RequestError as error:
        raise HTTPException(502, "Clerk profile service unavailable") from error
    if result.status_code == 404:
        raise HTTPException(404, "Profile not found")
    if result.status_code == 429:
        raise HTTPException(429, "Try again later")
    if not result.is_success:
        raise HTTPException(502, "Clerk profile service unavailable")

    user = result.json()
    full_name = " ".join(part for part in (user.get("first_name"), user.get("last_name")) if part)
    primary_address = next(
        (
            entry.get("email_address")
            for entry in user.get("email_addresses", [])
            if entry.get("id") == user.get("primary_email_address_id")
        ),
        None,
    )
    response.headers["Cache-Control"] = "no-store"
    return Profile(
        name=full_name or user.get("username") or "Yoopa friend",
        imageURL=user.get("image_url"),
        email=primary_address,
    )
