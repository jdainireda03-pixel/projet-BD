"""Schémas Pydantic pour le module P3 (M3 Bureaux/Mandats & M10 Audit/Archivage)."""

from datetime import date, datetime
from pydantic import BaseModel, Field, model_validator


class MandateCreate(BaseModel):
    date_debut: date
    date_fin: date

    @model_validator(mode="after")
    def _check_dates(self) -> "MandateCreate":
        if self.date_fin <= self.date_debut:
            raise ValueError("date_fin doit être postérieure à date_debut")
        return self


class MandateUpdate(BaseModel):
    date_debut: date
    date_fin: date

    @model_validator(mode="after")
    def _check_dates(self) -> "MandateUpdate":
        if self.date_fin <= self.date_debut:
            raise ValueError("date_fin doit être postérieure à date_debut")
        return self


class MandateMemberAssign(BaseModel):
    id_poste: int = Field(gt=0)
    id_etudiant: int = Field(gt=0)


class MandateOut(BaseModel):
    id_mandat: int
    id_club: int
    annee_univ: str
    date_debut: date
    date_fin: date
    etat: str


class ArchiveRunResult(BaseModel):
    annee: int
    archives_avant: int
    archives_apres: int
    nouvelles_archives: int
