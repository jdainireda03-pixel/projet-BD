"""Centralized exception handlers mapping PostgreSQL SQLSTATEs & validation errors cleanly."""

import logging

from fastapi import FastAPI, Request, status
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from psycopg import Error as PsycopgError

logger = logging.getLogger(__name__)

SQLSTATE_TO_STATUS = {
    "23P01": status.HTTP_409_CONFLICT,             # exclusion_violation
    "40001": status.HTTP_409_CONFLICT,             # serialization_failure
    "40P01": status.HTTP_409_CONFLICT,             # deadlock_detected
    "23505": status.HTTP_409_CONFLICT,             # unique_violation
    "23503": status.HTTP_409_CONFLICT,             # foreign_key_violation
    "42501": status.HTTP_403_FORBIDDEN,            # insufficient_privilege
    "23514": status.HTTP_422_UNPROCESSABLE_ENTITY, # check_violation
    "23502": status.HTTP_422_UNPROCESSABLE_ENTITY, # not_null_violation
    "22023": status.HTTP_422_UNPROCESSABLE_ENTITY, # invalid_parameter_value
    "22001": status.HTTP_422_UNPROCESSABLE_ENTITY, # string_data_right_truncation
    "22007": status.HTTP_422_UNPROCESSABLE_ENTITY, # invalid_datetime_format
    "22008": status.HTTP_422_UNPROCESSABLE_ENTITY, # datetime_field_overflow
    "22P02": status.HTTP_422_UNPROCESSABLE_ENTITY, # invalid_text_representation
    "22P04": status.HTTP_422_UNPROCESSABLE_ENTITY, # bad_copy_file_format
    "P0001": status.HTTP_422_UNPROCESSABLE_ENTITY, # raise_exception (PL/pgSQL)
    "P0002": status.HTTP_404_NOT_FOUND,            # no_data_found
    "02000": status.HTTP_404_NOT_FOUND,
}

DEFAULT_MESSAGES = {
    409: "Conflit : la ressource existe déjà, chevauche un créneau ou est encore référencée.",
    403: "Accès refusé par la politique de sécurité base de données.",
    422: "Données invalides ou règle métier non respectée.",
    404: "Ressource introuvable.",
}


def register_exception_handlers(app: FastAPI) -> None:
    """Attach consistent JSON error handlers to the FastAPI application."""

    @app.exception_handler(RequestValidationError)
    async def validation_error_handler(_: Request, exc: RequestValidationError):
        return JSONResponse(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            content={
                "error": "validation_error",
                "detail": "Données d'entrée invalides.",
                "fields": exc.errors(),
            },
        )

    @app.exception_handler(PsycopgError)
    async def psycopg_exception_handler(_: Request, exc: PsycopgError):
        code = exc.sqlstate or ""
        http_status = SQLSTATE_TO_STATUS.get(code, status.HTTP_500_INTERNAL_SERVER_ERROR)
        if http_status == 500:
            logger.exception("Erreur interne PostgreSQL (sqlstate=%s) : %s", code or "N/A", exc)
            message = "Erreur interne de la base de données."
        else:
            message = (
                (exc.diag.message_primary if exc.diag else None)
                or DEFAULT_MESSAGES.get(http_status, "Erreur base de données.")
            )
        return JSONResponse(
            status_code=http_status,
            content={"detail": message, "sqlstate": code or None},
        )
