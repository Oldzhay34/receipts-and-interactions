"""GET /me and DELETE /me (in-app account deletion)."""

from __future__ import annotations

from fastapi import APIRouter, Response, status

from app.api.deps import AuthServiceDep, CurrentUser
from app.schemas.auth import ErrorResponse, UserResponse

router = APIRouter(tags=["account"])

_UNAUTHORIZED = {401: {"model": ErrorResponse, "description": "Missing or invalid access token"}}


@router.get("/me", responses=_UNAUTHORIZED)
def read_me(user: CurrentUser) -> UserResponse:
    return UserResponse.model_validate(user)


@router.delete("/me", status_code=status.HTTP_204_NO_CONTENT, responses=_UNAUTHORIZED)
def delete_me(user: CurrentUser, service: AuthServiceDep) -> Response:
    """Delete the account and all its ratings, favorites and profile in one transaction."""
    service.delete_account(user.id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
