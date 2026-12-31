"""Schémas Pydantic pour le module P4 (M4 Activités/Calendrier & M7 Bilans/Présences)."""

from datetime import datetime
from decimal import Decimal
from typing import Literal
from pydantic import BaseModel, Field, model_validator


class ActivityCreate(BaseModel):
    id_club: int = Field(gt=0)
    id_type: int = Field(gt=0)
    titre: str = Field(min_length=2, max_length=200)
    description: str | None = None
    objectifs: str | None = None
    date_debut: datetime
    date_fin: datetime
    nb_participants_prevus: int = Field(gt=0)
    budget_prevu: Decimal = Field(default=Decimal("0.00"), ge=0)

    @model_validator(mode="after")
    def _check_dates(self) -> "ActivityCreate":
        if self.date_fin <= self.date_debut:
            raise ValueError("date_fin doit être postérieure à date_debut")
        return self


class ActivityUpdate(BaseModel):
    id_type: int | None = Field(default=None, gt=0)
    titre: str | None = Field(default=None, min_length=2, max_length=200)
    description: str | None = None
    objectifs: str | None = None
    date_debut: datetime | None = None
    date_fin: datetime | None = None
    nb_participants_prevus: int | None = Field(default=None, gt=0)
    budget_prevu: Decimal | None = Field(default=None, ge=0)

    @model_validator(mode="after")
    def _check_dates(self) -> "ActivityUpdate":
        if self.date_debut and self.date_fin and self.date_fin <= self.date_debut:
            raise ValueError("date_fin doit être postérieure à date_debut")
        return self


class SpeakerCreate(BaseModel):
    nom: str = Field(min_length=2, max_length=120)
    qualite: str | None = Field(default=None, max_length=120)
    organisme: str | None = Field(default=None, max_length=150)
    contact: str | None = Field(default=None, max_length=150)


class ReportUpsert(BaseModel):
    nb_participants_reels: int | None = Field(default=None, ge=0)
    budget_reel: Decimal | None = Field(default=None, ge=0)
    synthese: str | None = None
    points_forts: str | None = None
    difficultes: str | None = None
    prix_obtenus: str | None = None
    note_satisfaction: Decimal | None = Field(default=None, ge=0, le=10)


class AttendanceEntry(BaseModel):
    id_etudiant: int = Field(gt=0)
    present: bool = True


class AttendanceBulk(BaseModel):
    entries: list[AttendanceEntry] = Field(min_length=1)


class ActivityFileType(BaseModel):
    type: Literal["PHOTO", "FICHE", "AUTRE"] = "AUTRE"
