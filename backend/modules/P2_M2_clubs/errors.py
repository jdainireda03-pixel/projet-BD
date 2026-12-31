"""Gestion centralisée des erreurs PostgreSQL -> réponses HTTP."""

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from psycopg import Error as PsycopgError

# Code SQLSTATE -> statut HTTP
SQLSTATE_TO_STATUS = {
    "23505": 409,  # unique_violation (doublon)
    "23503": 409,  # foreign_key_violation (élément encore référencé)
    "23514": 422,  # check_violation (règle métier levée par une procédure)
    "23502": 422,  # not_null_violation
    "22001": 422,  # string_data_right_truncation
    "22P02": 422,  # invalid_text_representation
    "22P04": 422,  # bad_copy_file_format (CSV invalide)
    "P0002": 404,  # no_data_found (élément introuvable dans une procédure)
    "02000": 404,
}

DEFAULT_MESSAGES = {
    409: "Conflit : la ressource existe déjà ou elle est encore référencée.",
    422: "Données invalides.",
    404: "Ressource introuvable.",
}


async def psycopg_exception_handler(_request: Request, exc: PsycopgError) -> JSONResponse:
    status = SQLSTATE_TO_STATUS.get(exc.sqlstate or "", 500)
    if status == 500:
        message = "Erreur interne de la base de données."
    else:
        message = (
            (exc.diag.message_primary if exc.diag else None)
            or DEFAULT_MESSAGES[status]
        )
    return JSONResponse(status_code=status, content={"detail": message})


def register_error_handlers(app: FastAPI) -> None:
    app.add_exception_handler(PsycopgError, psycopg_exception_handler)
