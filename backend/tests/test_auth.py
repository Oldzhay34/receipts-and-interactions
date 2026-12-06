"""Auth endpoints: register, login (+ rate limit), refresh, /me."""

from __future__ import annotations

import logging
from datetime import UTC, datetime, timedelta

import pytest
from app.core.errors import AuthenticationError
from app.core.security import PasswordHasher, TokenService
from fastapi.testclient import TestClient

from .conftest import TEST_SECRET, FakeClock, bearer, register


def test_register_returns_user_and_tokens(client: TestClient) -> None:
    body = register(client, email="Ada@Example.COM")
    assert body["user"]["email"] == "ada@example.com"  # stored in lower case
    assert body["user"]["display_name"] == "Ada"
    assert body["tokens"]["token_type"] == "bearer"
    assert body["tokens"]["expires_in"] == 15 * 60
    assert "password" not in str(body) and "password_hash" not in body["user"]


def test_duplicate_email_is_409_case_insensitive(client: TestClient) -> None:
    register(client, email="ada@example.com")
    r = client.post(
        "/auth/register",
        json={"email": "ADA@example.com", "password": "another-pass-2", "display_name": "B"},
    )
    assert r.status_code == 409
    assert r.json() == {"detail": "email is already registered"}


@pytest.mark.parametrize(
    "payload",
    [
        {"email": "not-an-email", "password": "long-enough-1", "display_name": "A"},
        {"email": "a@example.com", "password": "short", "display_name": "A"},
        {"email": "a@example.com", "password": "long-enough-1", "display_name": ""},
    ],
)
def test_register_validates_input(client: TestClient, payload: dict) -> None:
    assert client.post("/auth/register", json=payload).status_code == 422


def test_password_is_stored_as_argon2_hash(client: TestClient, session_factory) -> None:
    register(client, password="correct-horse-1")
    from app.models import User

    with session_factory() as s:
        user = s.query(User).one()
    assert user.password_hash.startswith("$argon2id$")
    assert "correct-horse-1" not in user.password_hash
    assert PasswordHasher().verify(user.password_hash, "correct-horse-1")
    assert not PasswordHasher().verify(user.password_hash, "wrong")
    assert not PasswordHasher().verify("not-a-hash", "wrong")


def test_login_and_me(client: TestClient) -> None:
    register(client)
    r = client.post("/auth/login", json={"email": "ADA@example.com", "password": "correct-horse-1"})
    assert r.status_code == 200
    me = client.get("/me", headers=bearer(r.json()["access_token"]))
    assert me.status_code == 200
    assert me.json()["email"] == "ada@example.com"


def test_wrong_password_and_unknown_email_look_the_same(client: TestClient) -> None:
    register(client)
    a = client.post("/auth/login", json={"email": "ada@example.com", "password": "nope-nope"})
    b = client.post("/auth/login", json={"email": "who@example.com", "password": "nope-nope"})
    assert a.status_code == b.status_code == 401
    assert a.json() == b.json() == {"detail": "invalid email or password"}
    assert a.headers["WWW-Authenticate"] == "Bearer"


def test_unknown_email_costs_one_password_verification(
    client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    """No timing oracle: an unknown email still runs one (dummy) argon2 verification."""
    register(client)
    calls: list[str] = []
    real = PasswordHasher.verify

    def spy(self: PasswordHasher, password_hash: str, password: str) -> bool:
        calls.append(password_hash)
        return real(self, password_hash, password)

    monkeypatch.setattr(PasswordHasher, "verify", spy)
    client.post("/auth/login", json={"email": "who@example.com", "password": "nope-nope"})
    client.post("/auth/login", json={"email": "ada@example.com", "password": "nope-nope"})
    assert len(calls) == 2 and all(h.startswith("$argon2id$") for h in calls)


def test_created_at_is_timezone_aware(client: TestClient) -> None:
    created = register(client)["user"]["created_at"]
    assert datetime.fromisoformat(created).utcoffset() == timedelta(0)
    me = client.post(
        "/auth/login", json={"email": "ada@example.com", "password": "correct-horse-1"}
    )
    body = client.get("/me", headers=bearer(me.json()["access_token"])).json()
    assert datetime.fromisoformat(body["created_at"]).utcoffset() == timedelta(0)


def test_login_rate_limit_blocks_then_recovers(client: TestClient, clock: FakeClock) -> None:
    register(client)
    bad = {"email": "ada@example.com", "password": "wrong-pass"}
    for _ in range(3):  # login_max_attempts = 3 in the test settings
        assert client.post("/auth/login", json=bad).status_code == 401
    blocked = client.post(
        "/auth/login", json={"email": "ada@example.com", "password": "correct-horse-1"}
    )
    assert blocked.status_code == 429  # even the right password, while blocked
    assert int(blocked.headers["Retry-After"]) > 0
    # other accounts are not affected
    assert client.post("/auth/login", json={**bad, "email": "x@example.com"}).status_code == 401
    clock.t += 61  # window (60 s) has passed
    ok = client.post(
        "/auth/login", json={"email": "ada@example.com", "password": "correct-horse-1"}
    )
    assert ok.status_code == 200


def test_successful_login_resets_the_failure_count(client: TestClient) -> None:
    register(client)
    bad = {"email": "ada@example.com", "password": "wrong-pass"}
    good = {"email": "ada@example.com", "password": "correct-horse-1"}
    for _ in range(2):
        client.post("/auth/login", json=bad)
    assert client.post("/auth/login", json=good).status_code == 200
    for _ in range(2):
        assert client.post("/auth/login", json=bad).status_code == 401
    assert client.post("/auth/login", json=good).status_code == 200


def test_refresh_issues_new_tokens_and_token_types_are_enforced(client: TestClient) -> None:
    tokens = register(client)["tokens"]
    r = client.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    assert r.status_code == 200
    new = r.json()
    assert new["access_token"] != tokens["access_token"]
    assert client.get("/me", headers=bearer(new["access_token"])).status_code == 200
    # an access token is not a refresh token, and vice versa
    assert (
        client.post("/auth/refresh", json={"refresh_token": tokens["access_token"]}).status_code
        == 401
    )
    assert client.get("/me", headers=bearer(tokens["refresh_token"])).status_code == 401


@pytest.mark.parametrize("headers", [{}, bearer("garbage"), {"Authorization": "Basic abc"}])
def test_me_requires_a_valid_access_token(client: TestClient, headers: dict) -> None:
    assert client.get("/me", headers=headers).status_code == 401


def test_token_lifetimes_and_expiry() -> None:
    ttl_access, ttl_refresh = timedelta(minutes=15), timedelta(days=7)
    fresh = TokenService(TEST_SECRET, "HS256", ttl_access, ttl_refresh)
    pair = fresh.issue(42)
    assert pair.access_expires_in == 900
    assert fresh.verify(pair.access_token, "access") == 42
    # tokens issued 16 minutes ago: the access token has expired, the refresh token has not
    issued = datetime.now(UTC) - timedelta(minutes=16)
    old = TokenService(TEST_SECRET, "HS256", ttl_access, ttl_refresh, now=lambda: issued)
    old_pair = old.issue(42)
    with pytest.raises(AuthenticationError, match="expired"):
        old.verify(old_pair.access_token, "access")
    assert old.verify(old_pair.refresh_token, "refresh") == 42
    other = TokenService("y" * 40, "HS256", ttl_access, ttl_refresh)
    with pytest.raises(AuthenticationError, match="invalid"):
        other.verify(pair.access_token, "access")  # wrong signature


def test_passwords_tokens_and_emails_are_never_logged(
    client: TestClient, caplog: pytest.LogCaptureFixture
) -> None:
    caplog.set_level(logging.DEBUG)
    tokens = register(client, email="secret.person@example.com", password="pw-very-secret-9")[
        "tokens"
    ]
    client.post(
        "/auth/login", json={"email": "secret.person@example.com", "password": "wrong-secret-7"}
    )
    client.post("/auth/refresh", json={"refresh_token": tokens["refresh_token"]})
    text = caplog.text
    assert "registered" in text  # something was logged
    for secret in (
        "pw-very-secret-9",
        "wrong-secret-7",
        "secret.person",
        tokens["access_token"],
        tokens["refresh_token"],
        "$argon2",
    ):
        assert secret not in text
