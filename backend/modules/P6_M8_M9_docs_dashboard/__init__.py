"""P6 M8 & M9 — Génération de documents PDF et tableau de bord analytique."""

from modules.P6_M8_M9_docs_dashboard.routers import (
    dashboard_router,
    documents_router,
)

__all__ = ["documents_router", "dashboard_router"]
