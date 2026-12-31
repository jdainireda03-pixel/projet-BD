"""P1 M1 Auth & RBAC module."""

from modules.P1_M1_auth.router_admin import (
    permissions_router,
    roles_router,
    users_router,
)
from modules.P1_M1_auth.router_auth import router as auth_router

__all__ = ["auth_router", "users_router", "roles_router", "permissions_router"]
