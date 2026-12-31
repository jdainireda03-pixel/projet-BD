"""Pydantic schemas for M1 (Authentication & RBAC)."""

from datetime import datetime
from pydantic import BaseModel, EmailStr, Field


class LoginRequest(BaseModel):
    login: str = Field(min_length=1, max_length=150)
    password: str = Field(min_length=1, max_length=128)


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=10)


class ForgotPasswordRequest(BaseModel):
    email: EmailStr


class ResetPasswordRequest(BaseModel):
    token: str = Field(min_length=10)
    new_password: str = Field(min_length=8, max_length=128)


class ChangePasswordRequest(BaseModel):
    current_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class UserProfile(BaseModel):
    id_utilisateur: int
    login: str
    email: EmailStr
    role_code: str
    role_libelle: str
    id_etudiant: int | None = None
    id_parrain: int | None = None
    club_id: int | None = None
    club_ids: list[int] = Field(default_factory=list)
    actif: bool = True
    doit_changer_mdp: bool = False
    derniere_connexion: datetime | None = None
    verrouille_jusqua: datetime | None = None
    etudiant_nom: str | None = None
    etudiant_prenom: str | None = None
    etudiant_cne: str | None = None
    etudiant_filiere: str | None = None
    etudiant_annee: int | None = None
    permissions: list[str] = Field(default_factory=list)


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user: UserProfile


class UserCreate(BaseModel):
    login: str = Field(min_length=3, max_length=150)
    email: EmailStr
    password: str = Field(min_length=8, max_length=128)
    role_code: str = Field(
        pattern="^(ADMIN|RVE|ADMINISTRATION|PRESIDENT|BUREAU|ETUDIANT|PARRAIN)$"
    )
    id_etudiant: int | None = None
    id_parrain: int | None = None


class UserUpdate(BaseModel):
    email: EmailStr | None = None
    role_code: str | None = Field(
        default=None,
        pattern="^(ADMIN|RVE|ADMINISTRATION|PRESIDENT|BUREAU|ETUDIANT|PARRAIN)$",
    )
    actif: bool | None = None
    unlock: bool | None = None


class RoleCreate(BaseModel):
    code: str = Field(
        pattern="^(ADMIN|RVE|ADMINISTRATION|PRESIDENT|BUREAU|ETUDIANT|PARRAIN)$"
    )
    libelle: str = Field(min_length=2, max_length=100)


class RoleOut(BaseModel):
    id_role: int
    code: str
    libelle: str
    permissions: list[str] = Field(default_factory=list)


class PermissionCreate(BaseModel):
    code: str = Field(min_length=3, max_length=60, pattern="^[A-Z0-9_]+$")
    description: str | None = None


class PermissionOut(BaseModel):
    id_permission: int
    code: str
    description: str | None = None


class RolePermissionsUpdate(BaseModel):
    permission_codes: list[str]
