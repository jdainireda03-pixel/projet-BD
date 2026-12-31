"""Simple sliding-window rate limiter for authentication endpoints."""

from collections import defaultdict, deque
import time

from fastapi import HTTPException, Request, status

from core.config import get_settings


class SlidingWindowRateLimiter:
    """In-memory per-client sliding-window rate limiter."""

    def __init__(self) -> None:
        self._hits: dict[str, deque[float]] = defaultdict(deque)

    def check(self, key: str, max_requests: int, window_seconds: int) -> None:
        now = time.monotonic()
        cutoff = now - window_seconds
        bucket = self._hits[key]
        while bucket and bucket[0] <= cutoff:
            bucket.popleft()
        if len(bucket) >= max_requests:
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Trop de tentatives de connexion. Réessayez dans une minute.",
            )
        bucket.append(now)

    def reset(self) -> None:
        self._hits.clear()


login_rate_limiter = SlidingWindowRateLimiter()


def enforce_login_rate_limit(request: Request) -> None:
    """FastAPI dependency enforcing rate limiting on POST /auth/login."""
    settings = get_settings()
    client_host = request.client.host if request.client else "unknown"
    login_rate_limiter.check(
        key=f"login:{client_host}",
        max_requests=settings.LOGIN_RATE_LIMIT_MAX,
        window_seconds=settings.LOGIN_RATE_LIMIT_WINDOW_SECONDS,
    )
