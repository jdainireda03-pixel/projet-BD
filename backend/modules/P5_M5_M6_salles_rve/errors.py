"""Gestion centralisée des erreurs PostgreSQL -> codes HTTP (alignée avec P2)."""

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from psycopg import Error as PsycopgError

SQLSTATE_TO_STATUS = {
    "23P01": 409,  # exclusion_violation (chevauchement salle ex_no_overlap / indisponibilité)
    "40001": 409,  # serialization_failure (course concurrente en SERIALIZABLE)
    "40P01": 409,  # deadlock_detected (interblocage concurrent)
    "23505": 409,  # unique_violation (doublon)
    "23503": 409,  # foreign_key_violation (référence encore utilisée)
    "42501": 403,  # insufficient_privilege (rôle non autorisé pour la décision RVE)
    "23514": 422,  # check_violation (RG2, RG4, statut invalide, commentaire refus manquant)
    "23502": 422,  # not_null_violation
    "22023": 422,  # invalid_parameter_value (créneau invalide, décision inconnue)
    "22001": 422,  # string_data_right_truncation
    "22P02": 422,  # invalid_text_representation
    "P0002": 404,  # no_data_found (ressource introuvable dans une procédure)
    "02000": 404,
}

DEFAULT_MESSAGES = {
    409: "Conflit : chevauchement de réservation, transaction concurrente ou ressource déjà utilisée.",
    403: "Droits insuffisants pour effectuer cette action.",
    422: "Données invalides ou règle métier non respectée.",
    404: "Ressource introuvable.",
}


async def psycopg_exception_handler(_request: Request, exc: PsycopgError) -> JSONResponse:
    code = exc.sqlstate or ""
    status = SQLSTATE_TO_STATUS.get(code, 500)
    if status == 500:
        message = "Erreur interne de la base de données."
    else:
        message = (
            (exc.diag.message_primary if exc.diag else None)
            or DEFAULT_MESSAGES[status]
        )
    return JSONResponse(
        status_code=status,
        content={"detail": message, "sqlstate": code or None},
    )


def register_error_handlers(app: FastAPI) -> None:
    app.add_exception_handler(PsycopgError, psycopg_exception_handler)
