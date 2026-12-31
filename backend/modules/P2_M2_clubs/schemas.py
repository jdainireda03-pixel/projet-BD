"""Modèles Pydantic (validation des entrées et sérialisation des sorties)."""

import re
from datetime import date
from typing import Generic, Literal, TypeVar

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator

EMAIL_RE = re.compile(r"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$")


def _validate_email(value: str | None) -> str | None:
    if value is None:
        return None
    value = value.strip()
    if not EMAIL_RE.match(value):
        raise ValueError("Format d'email invalide")
    return value


def _not_blank(value: str) -> str:
    value = value.strip()
    if not value:
        raise ValueError("Champ obligatoire")
    return value


T = TypeVar("T")


class Page(BaseModel, Generic[T]):
    items: list[T]
    total: int
    page: int
    limit: int


# ---------------------------------------------------------------------------
# Clubs
# ---------------------------------------------------------------------------
class ClubBase(BaseModel):
    nom: str = Field(min_length=1, max_length=120)
    sigle: str | None = Field(default=None, max_length=20)
    logo_path: str | None = Field(default=None, max_length=255)
    domaine: str = Field(min_length=1, max_length=60)
    description: str | None = None
    date_creation: date | None = None
    etat: Literal["ACTIF", "SUSPENDU", "DISSOUS"] = "ACTIF"
    email_contact: str | None = Field(default=None, max_length=150)

    @field_validator("nom", "domaine")
    @classmethod
    def _strip_required(cls, value: str) -> str:
        return _not_blank(value)

    @field_validator("email_contact")
    @classmethod
    def _email(cls, value: str | None) -> str | None:
        return _validate_email(value)


class ClubCreate(ClubBase):
    pass


class ClubUpdate(BaseModel):
    nom: str | None = Field(default=None, min_length=1, max_length=120)
    sigle: str | None = Field(default=None, max_length=20)
    logo_path: str | None = Field(default=None, max_length=255)
    domaine: str | None = Field(default=None, min_length=1, max_length=60)
    description: str | None = None
    date_creation: date | None = None
    etat: Literal["ACTIF", "SUSPENDU", "DISSOUS"] | None = None
    email_contact: str | None = Field(default=None, max_length=150)

    @field_validator("nom", "domaine")
    @classmethod
    def _strip_required(cls, value: str | None) -> str | None:
        return None if value is None else _not_blank(value)

    @field_validator("email_contact")
    @classmethod
    def _email(cls, value: str | None) -> str | None:
        return _validate_email(value)


class ClubOut(ClubBase):
    model_config = ConfigDict(from_attributes=True)

    id_club: int
    effectif: int = 0


# ---------------------------------------------------------------------------
# Membres (adhésions)
# ---------------------------------------------------------------------------
class MemberAdd(BaseModel):
    id_etudiant: int = Field(gt=0)
    fonction: str | None = Field(default=None, max_length=60)
    date_debut: date | None = None


class MemberLeave(BaseModel):
    date_fin: date | None = None


class MemberOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id_adhesion: int
    id_etudiant: int
    cne_massar: str
    nom: str
    prenom: str
    filiere: str
    annee_etude: int
    email: str
    photo_path: str | None = None
    fonction: str
    date_debut: date
    date_fin: date | None = None
    actif: bool | None = None


class AdhesionOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id_adhesion: int
    id_etudiant: int
    id_club: int
    fonction: str
    date_debut: date
    date_fin: date | None = None


# ---------------------------------------------------------------------------
# Étudiants
# ---------------------------------------------------------------------------
class StudentBase(BaseModel):
    cne_massar: str = Field(min_length=1, max_length=30)
    nom: str = Field(min_length=1, max_length=100)
    prenom: str = Field(min_length=1, max_length=100)
    filiere: str = Field(min_length=1, max_length=100)
    annee_etude: int = Field(ge=1, le=5)
    email: str = Field(min_length=1, max_length=150)
    telephone: str | None = Field(default=None, max_length=30)
    date_naissance: date | None = None
    photo_path: str | None = Field(default=None, max_length=255)

    @field_validator("cne_massar", "nom", "prenom", "filiere")
    @classmethod
    def _strip_required(cls, value: str) -> str:
        return _not_blank(value)

    @field_validator("email")
    @classmethod
    def _email(cls, value: str) -> str:
        return _validate_email(value) or ""


class StudentCreate(StudentBase):
    pass


class StudentUpdate(BaseModel):
    cne_massar: str | None = Field(default=None, min_length=1, max_length=30)
    nom: str | None = Field(default=None, min_length=1, max_length=100)
    prenom: str | None = Field(default=None, min_length=1, max_length=100)
    filiere: str | None = Field(default=None, min_length=1, max_length=100)
    annee_etude: int | None = Field(default=None, ge=1, le=5)
    email: str | None = Field(default=None, min_length=1, max_length=150)
    telephone: str | None = Field(default=None, max_length=30)
    date_naissance: date | None = None
    photo_path: str | None = Field(default=None, max_length=255)
    actif: bool | None = None

    @field_validator("cne_massar", "nom", "prenom", "filiere")
    @classmethod
    def _strip_required(cls, value: str | None) -> str | None:
        return None if value is None else _not_blank(value)

    @field_validator("email")
    @classmethod
    def _email(cls, value: str | None) -> str | None:
        return _validate_email(value)


class StudentOut(StudentBase):
    model_config = ConfigDict(from_attributes=True)

    id_etudiant: int
    actif: bool = True
    role_code: str | None = None
    compte_actif: bool | None = None
    clubs_actifs: list[str] = Field(default_factory=list)


class ImportLine(BaseModel):
    id_ligne: int | None = None
    cne_massar: str | None = None
    email: str | None = None
    statut: Literal["IMPORTEE", "REJETEE"]
    motif: str | None = None


class ImportResult(BaseModel):
    total: int
    inseres: int
    rejetes: int
    lignes: list[ImportLine]


# ---------------------------------------------------------------------------
# ADE
# ---------------------------------------------------------------------------
class AdeBase(BaseModel):
    nom: str = Field(min_length=1, max_length=120)
    annee_univ: str = Field(pattern=r"^\d{4}-\d{4}$")
    date_debut: date
    date_fin: date

    @field_validator("nom")
    @classmethod
    def _strip_required(cls, value: str) -> str:
        return _not_blank(value)

    @model_validator(mode="after")
    def _check_dates(self) -> "AdeBase":
        if self.date_fin <= self.date_debut:
            raise ValueError("date_fin doit être postérieure à date_debut")
        return self


class AdeCreate(AdeBase):
    pass


class AdeUpdate(BaseModel):
    nom: str | None = Field(default=None, min_length=1, max_length=120)
    annee_univ: str | None = Field(default=None, pattern=r"^\d{4}-\d{4}$")
    date_debut: date | None = None
    date_fin: date | None = None

    @field_validator("nom")
    @classmethod
    def _strip_required(cls, value: str | None) -> str | None:
        return None if value is None else _not_blank(value)

    @model_validator(mode="after")
    def _check_dates(self) -> "AdeUpdate":
        if (
            self.date_debut is not None
            and self.date_fin is not None
            and self.date_fin <= self.date_debut
        ):
            raise ValueError("date_fin doit être postérieure à date_debut")
        return self


class AdeOut(AdeBase):
    model_config = ConfigDict(from_attributes=True)

    id_ade: int
    nb_membres: int = 0


class AdeMemberOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id_ade: int
    id_etudiant: int
    cne_massar: str
    nom: str
    prenom: str
    filiere: str
    annee_etude: int
    email: str
    photo_path: str | None = None
    fonction: str
    date_debut: date
    date_fin: date | None = None


# ---------------------------------------------------------------------------
# Marraines / parrains
# ---------------------------------------------------------------------------
class SponsorBase(BaseModel):
    nom: str = Field(min_length=1, max_length=100)
    prenom: str = Field(min_length=1, max_length=100)
    civilite: Literal["Mme", "M."] | None = None
    fonction: str | None = Field(default=None, max_length=100)
    departement: str | None = Field(default=None, max_length=100)
    email: str = Field(min_length=1, max_length=150)
    telephone: str | None = Field(default=None, max_length=30)
    photo_path: str | None = Field(default=None, max_length=255)

    @field_validator("nom", "prenom")
    @classmethod
    def _strip_required(cls, value: str) -> str:
        return _not_blank(value)

    @field_validator("email")
    @classmethod
    def _email(cls, value: str) -> str:
        return _validate_email(value) or ""


class SponsorCreate(SponsorBase):
    pass


class SponsorUpdate(BaseModel):
    nom: str | None = Field(default=None, min_length=1, max_length=100)
    prenom: str | None = Field(default=None, min_length=1, max_length=100)
    civilite: Literal["Mme", "M."] | None = None
    fonction: str | None = Field(default=None, max_length=100)
    departement: str | None = Field(default=None, max_length=100)
    email: str | None = Field(default=None, min_length=1, max_length=150)
    telephone: str | None = Field(default=None, max_length=30)
    photo_path: str | None = Field(default=None, max_length=255)

    @field_validator("nom", "prenom")
    @classmethod
    def _strip_required(cls, value: str | None) -> str | None:
        return None if value is None else _not_blank(value)

    @field_validator("email")
    @classmethod
    def _email(cls, value: str | None) -> str | None:
        return _validate_email(value)


class SponsorOut(SponsorBase):
    model_config = ConfigDict(from_attributes=True)

    id_parrain: int


class AdeMemberCreate(BaseModel):
    id_etudiant: int = Field(gt=0)
    fonction: str = Field(min_length=1, max_length=80)
    date_debut: date
    date_fin: date | None = None

    @field_validator("fonction")
    @classmethod
    def _strip_fonction(cls, value: str) -> str:
        return _not_blank(value)

    @model_validator(mode="after")
    def _check_dates(self) -> "AdeMemberCreate":
        if self.date_fin is not None and self.date_fin < self.date_debut:
            raise ValueError("date_fin doit être >= date_debut")
        return self


class AdeMemberUpdate(BaseModel):
    fonction: str | None = Field(default=None, min_length=1, max_length=80)
    date_fin: date | None = None

    @field_validator("fonction")
    @classmethod
    def _strip_fonction(cls, value: str | None) -> str | None:
        return None if value is None else _not_blank(value)


class SponsorshipCreate(BaseModel):
    id_parrain: int = Field(gt=0)
    id_club: int | None = Field(default=None, gt=0)
    id_ade: int | None = Field(default=None, gt=0)
    date_debut: date
    date_fin: date | None = None

    @model_validator(mode="after")
    def _check_target_and_dates(self) -> "SponsorshipCreate":
        if (self.id_club is None) == (self.id_ade is None):
            raise ValueError("Un parrainage doit viser exactement un club OU un bureau ADE.")
        if self.date_fin is not None and self.date_fin < self.date_debut:
            raise ValueError("date_fin doit être >= date_debut")
        return self


class SponsorshipUpdate(BaseModel):
    date_fin: date | None = None


class SponsorshipOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id_parrainage: int
    id_parrain: int
    id_club: int | None = None
    id_ade: int | None = None
    club_nom: str | None = None
    ade_nom: str | None = None
    date_debut: date
    date_fin: date | None = None

