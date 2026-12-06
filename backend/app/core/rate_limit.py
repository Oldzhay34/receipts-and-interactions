"""In-process sliding-window rate limiter (login brute-force protection).

Simple by design: state lives in this process only. With several API workers each worker counts
separately; a shared store (e.g. Redis) would be needed then (documented in the decisions).
"""

from __future__ import annotations

import threading
import time
from collections import defaultdict, deque
from collections.abc import Callable

from app.core.errors import RateLimitedError


class SlidingWindowRateLimiter:
    """At most ``max_attempts`` FAILED attempts per key within ``window_seconds``."""

    def __init__(
        self,
        max_attempts: int,
        window_seconds: int,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.max_attempts = max_attempts
        self.window_seconds = window_seconds
        self._clock = clock
        self._failures: dict[str, deque[float]] = defaultdict(deque)
        self._lock = threading.Lock()

    def _prune(self, key: str, now: float) -> deque[float]:
        q = self._failures[key]
        while q and now - q[0] >= self.window_seconds:
            q.popleft()
        return q

    def check(self, key: str) -> None:
        """Raise :class:`RateLimitedError` if ``key`` is currently blocked."""
        with self._lock:
            now = self._clock()
            q = self._prune(key, now)
            if len(q) >= self.max_attempts:
                retry = int(self.window_seconds - (now - q[0])) + 1
                raise RateLimitedError("too many login attempts, try again later", retry)

    def record_failure(self, key: str) -> None:
        with self._lock:
            now = self._clock()
            self._prune(key, now).append(now)

    def reset(self, key: str) -> None:
        with self._lock:
            self._failures.pop(key, None)
