"""P3 M3 & M10 — Bureaux, mandats, historique, audit et archivage."""

from modules.P3_M3_M10_bureaux_audit.routers import (
    archive_router,
    audit_router,
    club_mandates_router,
    history_router,
    mandates_router,
)

__all__ = [
    "club_mandates_router",
    "mandates_router",
    "history_router",
    "audit_router",
    "archive_router",
]
