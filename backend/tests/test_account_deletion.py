"""DELETE /me removes the account and every related row, and only those."""

from __future__ import annotations

from app.models import Favorite, Rating, User, UserProfile
from fastapi.testclient import TestClient
from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session, sessionmaker

from .conftest import bearer, register


def _seed(factory: sessionmaker[Session], user_id: int, n: int) -> None:
    with factory() as s, s.begin():
        for r in range(1, n + 1):
            s.add(Rating(user_id=user_id, recipe_id=r, rating=r % 5 + 1))
            s.add(Favorite(user_id=user_id, recipe_id=r))
        s.add(UserProfile(user_id=user_id, vector=b"\x01" * 8))


def _rows(factory: sessionmaker[Session], model: type, user_id: int) -> int:
    with factory() as s:
        return s.scalar(select(func.count()).select_from(model).where(model.user_id == user_id))


def test_delete_me_cascades_and_spares_other_users(
    client: TestClient, session_factory: sessionmaker[Session]
) -> None:
    a = register(client, email="a@example.com")
    b = register(client, email="b@example.com")
    ida, idb = a["user"]["id"], b["user"]["id"]
    _seed(session_factory, ida, 3)
    _seed(session_factory, idb, 2)

    r = client.delete("/me", headers=bearer(a["tokens"]["access_token"]))
    assert r.status_code == 204

    with session_factory() as s:
        assert s.get(User, ida) is None
        assert s.get(User, idb) is not None
    for model in (Rating, Favorite, UserProfile):
        assert _rows(session_factory, model, ida) == 0
    assert [_rows(session_factory, m, idb) for m in (Rating, Favorite, UserProfile)] == [2, 2, 1]

    # the deleted account's tokens no longer work, and the email can be registered again
    assert client.get("/me", headers=bearer(a["tokens"]["access_token"])).status_code == 401
    old_refresh = {"refresh_token": a["tokens"]["refresh_token"]}
    assert client.post("/auth/refresh", json=old_refresh).status_code == 401
    register(client, email="a@example.com")


def test_deleted_account_tokens_never_open_a_new_account(client: TestClient) -> None:
    """The newest account is deleted and a new one registers: it must get a NEW id, otherwise
    the deleted account's (still unexpired) tokens would authenticate as the new user."""
    old = register(client, email="old@example.com")
    assert client.delete("/me", headers=bearer(old["tokens"]["access_token"])).status_code == 204
    new = register(client, email="new@example.com")
    assert new["user"]["id"] != old["user"]["id"]
    assert client.get("/me", headers=bearer(old["tokens"]["access_token"])).status_code == 401
    old_refresh = {"refresh_token": old["tokens"]["refresh_token"]}
    assert client.post("/auth/refresh", json=old_refresh).status_code == 401


def test_delete_me_requires_authentication(client: TestClient) -> None:
    assert client.delete("/me").status_code == 401


def test_database_foreign_keys_cascade_too(session_factory: sessionmaker[Session]) -> None:
    """Second line of defence: ON DELETE CASCADE is enforced by the database (SQLite pragma)."""
    with session_factory() as s, s.begin():
        s.add(User(id=5, email="c@example.com", password_hash="h", display_name="C"))
    _seed(session_factory, 5, 2)
    with session_factory() as s, s.begin():
        s.execute(delete(User).where(User.id == 5))  # bulk delete: no ORM cascade involved
    assert [_rows(session_factory, m, 5) for m in (Rating, Favorite, UserProfile)] == [0, 0, 0]
