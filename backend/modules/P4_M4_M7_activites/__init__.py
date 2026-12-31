"""P4 M4 & M7 — Activités, calendrier, intervenants, bilans, présences et fichiers."""

from modules.P4_M4_M7_activites.routers import (
    activities_router,
    calendar_router,
)

__all__ = ["activities_router", "calendar_router"]
