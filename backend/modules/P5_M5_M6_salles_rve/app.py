"""Application FastAPI autonome du module P5 (M5/M6) — 100% dynamique sur PostgreSQL 15.

Lancement depuis le dossier backend/ :
    uvicorn modules.P5_M5_M6_salles_rve.app:app --reload --port 8000
"""

from contextlib import asynccontextmanager

from fastapi import FastAPI, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from .config import settings
from .db import close_pool, get_pool
from .errors import register_error_handlers
from .routers import notifications, reservations, rooms, validation


@asynccontextmanager
async def lifespan(_app: FastAPI):
    yield
    close_pool()


app = FastAPI(
    title="P5 — M5/M6 Salles, réservations, validation RVE et notifications",
    version="2.0.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=list(settings.cors_origins),
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["Content-Disposition"],
)

register_error_handlers(app)

app.include_router(rooms.router, prefix="/rooms", tags=["rooms"])
app.include_router(reservations.router, prefix="/reservations", tags=["reservations"])
app.include_router(validation.router, prefix="/validation", tags=["validation"])
app.include_router(notifications.router, prefix="/notifications", tags=["notifications"])


@app.get("/health", tags=["health"])
def health() -> JSONResponse:
    """Vérifie la disponibilité réelle de PostgreSQL (SELECT 1)."""
    try:
        with get_pool().connection() as conn:
            row = conn.execute("SELECT current_database() AS db, version() AS version").fetchone()
        return JSONResponse(
            status_code=status.HTTP_200_OK,
            content={
                "status": "ok",
                "database": "connected",
                "db_name": row["db"] if row else settings.db_name,
                "module": "P5_M5_M6",
            },
        )
    except Exception as exc:  # noqa: BLE001
        return JSONResponse(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            content={
                "status": "error",
                "database": "unreachable",
                "detail": str(exc),
                "module": "P5_M5_M6",
            },
        )
