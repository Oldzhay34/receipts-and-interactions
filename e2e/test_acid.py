"""ACID end to end: writes that belong together are committed together or not at all.

A Unit of Work whose repository fails half-way through a request stands in for a crash; the
request must answer 500 and the database must look exactly as before the request.
"""

from __future__ import annotations

from collections.abc import Callable
from typing import Any

from app.repositories.sqlalchemy import SqlAlchemyUnitOfWork
from sqlalchemy.orm import Session, sessionmaker

from e2e.journey import Journey
from e2e.test_user_journey import TINY_QUERY, rows_of


class SimulatedCrash(RuntimeError):
    pass


def failing_uow(
    factory: sessionmaker[Session], repository: str, method: str
) -> Callable[[], SqlAlchemyUnitOfWork]:
    """Unit of Work factory whose ``repository.method`` raises after the earlier writes of the
    request were already staged in the transaction."""

    class FailingUnitOfWork(SqlAlchemyUnitOfWork):
        def __enter__(self) -> FailingUnitOfWork:
            super().__enter__()

            def crash(*_args: Any, **_kwargs: Any) -> Any:
                raise SimulatedCrash(f"{repository}.{method}")

            setattr(getattr(self, repository), method, crash)
            return self

    return lambda: FailingUnitOfWork(factory)


def test_account_deletion_is_all_or_nothing(
    make_client: Any, tiny_provider: Any, session_factory: sessionmaker[Session]
) -> None:
    healthy = make_client(tiny_provider)
    user = Journey(healthy, "atomic@example.com")
    user.register()
    user.login()
    user.rate(104, 5)
    user.favorite(104)
    assert user.user_id is not None
    before = rows_of(session_factory, user.user_id)
    assert before == {"users": 1, "ratings": 1, "favorites": 1, "user_profiles": 1}

    # ratings and favourites are already deleted inside the transaction when the profile
    # delete fails: nothing of it may reach the database
    broken = make_client(
        tiny_provider,
        uow_factory=failing_uow(session_factory, "profiles", "delete_for_user"),
        raise_server_exceptions=False,
    )
    assert broken.delete("/me", headers=user.headers).status_code == 500
    assert rows_of(session_factory, user.user_id) == before

    user.delete_account()  # the healthy app finishes the job in one commit
    assert rows_of(session_factory, user.user_id) == {
        "users": 0,
        "ratings": 0,
        "favorites": 0,
        "user_profiles": 0,
    }


def test_a_rating_and_its_profile_update_are_one_transaction(
    make_client: Any, tiny_provider: Any, session_factory: sessionmaker[Session]
) -> None:
    healthy = make_client(tiny_provider)
    user = Journey(healthy, "rating@example.com")
    user.register()
    user.login()
    user.rate(101, 5)
    assert user.user_id is not None
    before = rows_of(session_factory, user.user_id)
    ranking_before = user.recommend(TINY_QUERY)["recommendations"]

    broken = make_client(
        tiny_provider,
        uow_factory=failing_uow(session_factory, "profiles", "upsert"),
        raise_server_exceptions=False,
    )
    response = broken.post("/ratings", json={"recipe_id": 104, "rating": 5}, headers=user.headers)
    assert response.status_code == 500
    assert rows_of(session_factory, user.user_id) == before  # the rating was rolled back
    assert user.history()["total"] == 1
    assert user.recommend(TINY_QUERY)["recommendations"] == ranking_before


def test_deleting_a_rating_and_its_profile_update_are_one_transaction(
    make_client: Any, tiny_provider: Any, session_factory: sessionmaker[Session]
) -> None:
    healthy = make_client(tiny_provider)
    user = Journey(healthy, "unrate@example.com")
    user.register()
    user.login()
    user.rate(104, 5)
    user.rate(105, 5)
    assert user.user_id is not None
    before = rows_of(session_factory, user.user_id)

    broken = make_client(
        tiny_provider,
        uow_factory=failing_uow(session_factory, "profiles", "upsert"),
        raise_server_exceptions=False,
    )
    assert broken.delete("/ratings/104", headers=user.headers).status_code == 500
    assert rows_of(session_factory, user.user_id) == before
    assert user.recipe(104)["user_rating"] == 5
