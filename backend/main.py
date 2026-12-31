"""Application FastAPI unifiée (P1 à P6) — Couche API complète pour PostgreSQL 15."""

from contextlib import asynccontextmanager
from fastapi import Depends, FastAPI, Request, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse
from fastapi.staticfiles import StaticFiles

from core.config import get_settings
from core.database import close_pool, get_pool
from core.deps import CurrentUser, format_rls_club_setting, get_current_user
from core.errors import register_exception_handlers
from core.seed_admin import ensure_initial_admin

from modules.P1_M1_auth import (
    auth_router,
    permissions_router,
    roles_router,
    users_router,
)
from modules.P2_M2_clubs.routers import (
    ade as p2_ade,
    clubs as p2_clubs,
    sponsors as p2_sponsors,
    students as p2_students,
)
from modules.P3_M3_M10_bureaux_audit import (
    archive_router,
    audit_router,
    club_mandates_router,
    history_router,
    mandates_router,
)
from modules.P4_M4_M7_activites import (
    activities_router,
    calendar_router,
)
from modules.P5_M5_M6_salles_rve import auth as p5_auth
from modules.P5_M5_M6_salles_rve.routers import (
    notifications as p5_notifications,
    reservations as p5_reservations,
    rooms as p5_rooms,
    validation as p5_validation,
)
from modules.P6_M8_M9_docs_dashboard import (
    dashboard_router,
    documents_router,
)

# En mode unifié, P5 n'accepte plus X-User-Id : seul le JWT Bearer P1 fait foi.
p5_auth.ALLOW_LEGACY_X_USER_ID = False


async def _bind_p5_jwt_context(
    request: Request,
    user: CurrentUser = Depends(get_current_user),
):
    """Bridge P1 JWT identity & PostgreSQL RLS session context into P5's request ContextVars."""
    tok_uid = p5_auth.set_jwt_user_context(user.id_utilisateur)
    client_ip = request.client.host if request.client else None
    club_setting = format_rls_club_setting(user.role_code, user.club_ids)
    tok_ctx = p5_auth.set_jwt_session_context(
        user.id_utilisateur,
        user.role_code,
        club_setting,
        client_ip,
    )
    try:
        yield user
    finally:
        p5_auth.reset_jwt_session_context(tok_ctx)
        p5_auth.reset_jwt_user_context(tok_uid)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    settings = get_settings()
    settings.upload_path.mkdir(parents=True, exist_ok=True)
    try:
        ensure_initial_admin()
    except Exception:
        # La base peut ne pas encore être initialisée lors d'un import de test statique.
        pass
    yield
    close_pool()


settings = get_settings()

app = FastAPI(
    title="API Gestion des Activités Parauniversitaires — ENSET",
    description="API unifiée PostgreSQL 15 / FastAPI (Modules M1 à M10 : P1–P6).",
    version="1.0.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=settings.cors_origins_list,
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["Content-Disposition", "X-Document-Reference"],
)

register_exception_handlers(app)

# P1 — Authentification & RBAC (M1)
app.include_router(auth_router)
app.include_router(users_router)
app.include_router(roles_router)
app.include_router(permissions_router)

# P2 — Clubs, Membres, ADE & Parrains (M2)
app.include_router(p2_clubs.router, prefix="/clubs", tags=["clubs"])
app.include_router(p2_students.router, prefix="/students", tags=["students"])
app.include_router(p2_ade.router, prefix="/ade", tags=["ade"])
app.include_router(p2_sponsors.router, prefix="/sponsors", tags=["sponsors"])

# P3 — Bureaux, Mandats, Historique, Audit & Archivage (M3, M10)
app.include_router(club_mandates_router)
app.include_router(mandates_router)
app.include_router(history_router)
app.include_router(audit_router)
app.include_router(archive_router)

# P4 — Activités, Calendrier, Bilans & Présences (M4, M7)
app.include_router(activities_router)
app.include_router(calendar_router)

# P5 — Salles, Réservations, Validation RVE & Notifications (M5, M6) avec JWT P1
p5_deps = [Depends(_bind_p5_jwt_context)]
app.include_router(p5_rooms.router, prefix="/rooms", tags=["rooms"], dependencies=p5_deps)
app.include_router(p5_reservations.router, prefix="/reservations", tags=["reservations"], dependencies=p5_deps)
app.include_router(p5_validation.router, prefix="/validation", tags=["validation"], dependencies=p5_deps)
app.include_router(p5_notifications.router, prefix="/notifications", tags=["notifications"], dependencies=p5_deps)

# P6 — Documents PDF & Tableau de bord analytique (M8, M9)
app.include_router(documents_router)
app.include_router(dashboard_router)

# Fichiers téléversés (photos, pièces jointes)
settings.upload_path.mkdir(parents=True, exist_ok=True)
app.mount("/uploads", StaticFiles(directory=str(settings.upload_path)), name="uploads")


@app.get("/health", tags=["health"])
def health(_request: Request) -> JSONResponse:
    """Vérifie la disponibilité de l'API et de PostgreSQL."""
    try:
        with get_pool().connection() as conn:
            row = conn.execute("SELECT current_database() AS db").fetchone()
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={
                "status": "ok",
                "database": "connected",
                "db_name": row["db"] if row else settings.POSTGRES_DB,
            },
        )
    except Exception as exc:  # noqa: BLE001
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content={"status": "error", "database": "unreachable", "detail": str(exc)},
        )
