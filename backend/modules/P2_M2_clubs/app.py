"""Application FastAPI autonome du module P2 (M2).

Lancement depuis le dossier backend/ :
    uvicorn modules.P2_M2_clubs.app:app --reload --port 8000

P1 peut aussi monter les routeurs dans l'application principale :
    from modules.P2_M2_clubs.routers import ade, clubs, sponsors, students
    app.include_router(clubs.router, prefix="/clubs", tags=["clubs"])
    ...
"""

from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from .config import settings
from .db import close_pool
from .errors import register_error_handlers
from .routers import ade, clubs, sponsors, students


@asynccontextmanager
async def lifespan(_app: FastAPI):
    yield
    close_pool()


app = FastAPI(
    title="P2 — M2 Clubs, membres, ADE et marraines/parrains",
    version="1.0.0",
    lifespan=lifespan,
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=list(settings.cors_origins),
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

register_error_handlers(app)

app.include_router(clubs.router, prefix="/clubs", tags=["clubs"])
app.include_router(students.router, prefix="/students", tags=["students"])
app.include_router(ade.router, prefix="/ade", tags=["ade"])
app.include_router(sponsors.router, prefix="/sponsors", tags=["sponsors"])


@app.get("/health", tags=["health"])
def health() -> dict[str, str]:
    return {"status": "ok"}
