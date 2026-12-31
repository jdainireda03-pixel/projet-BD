"""Modèles Pydantic v2 pour le module P5 (alignés sur les colonnes SQL snake_case UTC)."""

from datetime import datetime, timezone
from typing import Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

RoomState = Literal["DISPONIBLE", "MAINTENANCE"]
ReservationStatus = Literal["EN_ATTENTE", "ACCEPTEE", "REFUSEE", "ANNULEE"]
ValidationDecision = Literal["VALIDEE", "REFUSEE", "MODIFICATION"]


def to_utc_naive(dt: datetime) -> datetime:
    """Normalise un datetime (aware ou naive) en TIMESTAMP UTC naïf pour PostgreSQL 15."""
    if dt.tzinfo is not None:
        return dt.astimezone(timezone.utc).replace(tzinfo=None)
    return dt


class BatimentCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    nom: str = Field(..., min_length=1, max_length=100)
    code: str | None = Field(default=None, max_length=20)


class RoomCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    nom: str = Field(..., min_length=1, max_length=80)
    id_batiment: int = Field(..., gt=0)
    capacite: int = Field(..., gt=0)
    equipements: list[str] = Field(default_factory=list)
    etat: RoomState = "DISPONIBLE"


class RoomUpdate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    nom: str | None = Field(default=None, min_length=1, max_length=80)
    id_batiment: int | None = Field(default=None, gt=0)
    capacite: int | None = Field(default=None, gt=0)
    equipements: list[str] | None = None
    etat: RoomState | None = None


class UnavailabilityCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    debut: datetime
    fin: datetime
    motif: str = Field(..., min_length=2, max_length=150)

    @field_validator("debut", "fin", mode="after")
    @classmethod
    def normalize_utc(cls, value: datetime) -> datetime:
        return to_utc_naive(value)

    @model_validator(mode="after")
    def validate_dates(self) -> "UnavailabilityCreate":
        if self.fin <= self.debut:
            raise ValueError("La date de fin doit être postérieure à la date de début.")
        return self


class ReservationCreate(BaseModel):
    id_activite: int = Field(..., gt=0)
    id_salle: int = Field(..., gt=0)
    debut: datetime
    fin: datetime
    demande_par: int | None = Field(default=None, gt=0)

    @field_validator("debut", "fin", mode="after")
    @classmethod
    def normalize_utc(cls, value: datetime) -> datetime:
        return to_utc_naive(value)

    @model_validator(mode="after")
    def validate_dates(self) -> "ReservationCreate":
        if self.fin <= self.debut:
            raise ValueError("La date de fin doit être postérieure à la date de début.")
        return self


class ReservationAction(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    traite_par: int | None = Field(default=None, gt=0)
    motif: str | None = Field(default=None, max_length=500)


class ValidationDecisionCreate(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)

    decision: ValidationDecision
    commentaire: str | None = Field(default=None, max_length=2000)
    id_validateur: int | None = Field(default=None, gt=0)

    @model_validator(mode="after")
    def require_comment_on_refusal(self) -> "ValidationDecisionCreate":
        if self.decision == "REFUSEE" and not (self.commentaire and self.commentaire.strip()):
            raise ValueError("Un commentaire justificatif est obligatoire en cas de refus (RG2).")
        return self


class ValidationExamineRequest(BaseModel):
    id_validateur: int | None = Field(default=None, gt=0)


class NotificationReadAll(BaseModel):
    id_utilisateur: int = Field(..., gt=0)
