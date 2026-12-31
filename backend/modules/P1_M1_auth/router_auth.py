"""M1 Authentication router: login, refresh, logout, forgot/reset password, profile."""

from datetime import datetime, timedelta, timezone
import logging

from fastapi import APIRouter, Depends, HTTPException, Request, status
from psycopg import Connection

from core.config import get_settings
from core.database import get_db
from core.deps import (
    CLUB_SCOPED_ROLES,
    CurrentUser,
    apply_pg_session_context,
    get_current_user,
    resolve_officer_club_ids,
)
from core.rate_limit import enforce_login_rate_limit
from core.security import (
    create_access_token,
    generate_opaque_token,
    hash_password,
    hash_token,
    verify_password,
)
from modules.P1_M1_auth.schemas import (
    ChangePasswordRequest,
    ForgotPasswordRequest,
    LoginRequest,
    RefreshRequest,
    ResetPasswordRequest,
    TokenResponse,
    UserProfile,
)

logger = logging.getLogger(__name__)
router = APIRouter(prefix="/auth", tags=["auth"])


def _build_user_profile(conn: Connection, user_id: int) -> tuple[UserProfile, dict]:
    row = conn.execute(
        """
        SELECT
            v.id_utilisateur,
            v.login,
            v.email,
            v.role_code,
            v.role_libelle,
            v.actif,
            v.verrouille_jusqua,
            v.permissions,
            v.doit_changer_mdp,
            u.id_etudiant,
            u.id_parrain,
            u.derniere_connexion,
            u.mot_de_passe_hash,
            e.nom         AS etudiant_nom,
            e.prenom      AS etudiant_prenom,
            e.cne_massar  AS etudiant_cne,
            e.filiere     AS etudiant_filiere,
            e.annee_etude AS etudiant_annee
        FROM v_permissions_utilisateur v
        JOIN utilisateur u ON u.id_utilisateur = v.id_utilisateur
        LEFT JOIN etudiant e ON e.id_etudiant = u.id_etudiant
        WHERE v.id_utilisateur = %s
        """,
        (user_id,),
    ).fetchone()
    if not row:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Identifiants invalides.",
        )

    club_ids: list[int] = []
    if row["role_code"] in CLUB_SCOPED_ROLES:
        club_ids = resolve_officer_club_ids(conn, row["id_etudiant"], row["role_code"])
    club_id = club_ids[0] if club_ids else None

    profile = UserProfile(
        id_utilisateur=row["id_utilisateur"],
        login=row["login"],
        email=row["email"],
        role_code=row["role_code"],
        role_libelle=row["role_libelle"],
        id_etudiant=row["id_etudiant"],
        id_parrain=row["id_parrain"],
        club_id=club_id,
        club_ids=club_ids,
        actif=row["actif"],
        doit_changer_mdp=bool(row["doit_changer_mdp"]),
        derniere_connexion=row["derniere_connexion"],
        verrouille_jusqua=row["verrouille_jusqua"],
        etudiant_nom=row["etudiant_nom"],
        etudiant_prenom=row["etudiant_prenom"],
        etudiant_cne=row["etudiant_cne"],
        etudiant_filiere=row["etudiant_filiere"],
        etudiant_annee=row["etudiant_annee"],
        permissions=list(row["permissions"] or []),
    )
    return profile, row


def _issue_tokens(conn: Connection, profile: UserProfile) -> TokenResponse:
    settings = get_settings()
    access_token = create_access_token(
        user_id=profile.id_utilisateur,
        role_code=profile.role_code,
        club_id=profile.club_id,
    )
    raw_refresh = generate_opaque_token()
    refresh_hash = hash_token(raw_refresh)
    expire_le = datetime.now(timezone.utc).replace(tzinfo=None) + timedelta(
        days=settings.REFRESH_EXPIRES_DAYS
    )
    conn.execute(
        """
        INSERT INTO session_token (token_hash, id_utilisateur, expire_le, utilise)
        VALUES (%s, %s, %s, false)
        """,
        (refresh_hash, profile.id_utilisateur, expire_le),
    )
    return TokenResponse(
        access_token=access_token,
        refresh_token=raw_refresh,
        token_type="bearer",
        expires_in=settings.JWT_EXPIRES_MINUTES * 60,
        user=profile,
    )


@router.post("/login", response_model=TokenResponse, dependencies=[Depends(enforce_login_rate_limit)])
def login(
    payload: LoginRequest,
    request: Request,
    conn: Connection = Depends(get_db),
) -> TokenResponse:
    identifier = payload.login.strip()
    user_row = conn.execute(
        """
        SELECT id_utilisateur, mot_de_passe_hash, actif, verrouille_jusqua
        FROM utilisateur
        WHERE lower(login) = lower(%s) OR lower(email) = lower(%s)
        ORDER BY (lower(login) = lower(%s)) DESC, id_utilisateur ASC
        LIMIT 1
        """,
        (identifier, identifier, identifier),
    ).fetchone()

    if not user_row:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Identifiant ou mot de passe incorrect.",
        )

    if not user_row["actif"]:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Compte désactivé. Contactez un administrateur.",
        )

    now_utc = datetime.now(timezone.utc).replace(tzinfo=None)
    if user_row["verrouille_jusqua"] and user_row["verrouille_jusqua"] > now_utc:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail="Compte temporairement verrouillé suite à plusieurs échecs.",
        )

    if not verify_password(payload.password, user_row["mot_de_passe_hash"]):
        conn.execute("CALL sp_verrouiller_compte(%s, 15)", (user_row["id_utilisateur"],))
        conn.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Identifiant ou mot de passe incorrect.",
        )

    client_ip = request.client.host if request.client else None
    conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_row["id_utilisateur"]),))
    if client_ip:
        conn.execute("SELECT set_config('app.client_ip', %s, true)", (client_ip,))

    conn.execute(
        """
        UPDATE utilisateur
        SET tentatives_echec = 0,
            verrouille_jusqua = NULL,
            derniere_connexion = (now() AT TIME ZONE 'UTC')
        WHERE id_utilisateur = %s
        """,
        (user_row["id_utilisateur"],),
    )

    profile, _ = _build_user_profile(conn, user_row["id_utilisateur"])
    apply_pg_session_context(conn, profile.id_utilisateur, profile.role_code, profile.club_ids, client_ip)
    return _issue_tokens(conn, profile)


@router.post("/refresh", response_model=TokenResponse)
def refresh_token(
    payload: RefreshRequest,
    conn: Connection = Depends(get_db),
) -> TokenResponse:
    token_digest = hash_token(payload.refresh_token)
    now_utc = datetime.now(timezone.utc).replace(tzinfo=None)

    session = conn.execute(
        """
        SELECT id_session, id_utilisateur, expire_le, utilise
        FROM session_token
        WHERE token_hash = %s
        FOR UPDATE
        """,
        (token_digest,),
    ).fetchone()

    if not session or session["utilise"] or session["expire_le"] <= now_utc:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Refresh token invalide ou expiré.",
        )

    conn.execute(
        "UPDATE session_token SET utilise = true WHERE id_session = %s",
        (session["id_session"],),
    )

    profile, _ = _build_user_profile(conn, session["id_utilisateur"])
    if not profile.actif:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Compte désactivé.",
        )
    if profile.verrouille_jusqua and profile.verrouille_jusqua > now_utc:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail="Compte temporairement verrouillé.",
        )
    return _issue_tokens(conn, profile)


@router.post("/logout", status_code=status.HTTP_200_OK)
def logout(
    payload: RefreshRequest,
    conn: Connection = Depends(get_db),
) -> dict[str, str]:
    token_digest = hash_token(payload.refresh_token)
    conn.execute(
        "UPDATE session_token SET utilise = true WHERE token_hash = %s",
        (token_digest,),
    )
    return {"message": "Déconnexion effectuée."}


@router.post("/forgot-password", status_code=status.HTTP_200_OK)
def forgot_password(
    payload: ForgotPasswordRequest,
    conn: Connection = Depends(get_db),
) -> dict[str, str]:
    settings = get_settings()
    user_row = conn.execute(
        "SELECT id_utilisateur, actif FROM utilisateur WHERE lower(email) = lower(%s)",
        (payload.email.strip(),),
    ).fetchone()

    if user_row and user_row["actif"]:
        raw_reset = generate_opaque_token()
        reset_digest = hash_token(raw_reset)
        expire_le = datetime.now(timezone.utc).replace(tzinfo=None) + timedelta(
            minutes=settings.RESET_TOKEN_EXPIRES_MINUTES
        )
        conn.execute(
            """
            INSERT INTO reset_token (token_hash, id_utilisateur, expire_le, utilise)
            VALUES (%s, %s, %s, false)
            """,
            (reset_digest, user_row["id_utilisateur"], expire_le),
        )
        logger.info("Reset token généré pour utilisateur #%s", user_row["id_utilisateur"])

    return {
        "message": "Si l'adresse e-mail existe, un lien de réinitialisation a été envoyé."
    }


@router.post("/reset-password", status_code=status.HTTP_200_OK)
def reset_password(
    payload: ResetPasswordRequest,
    conn: Connection = Depends(get_db),
) -> dict[str, str]:
    token_digest = hash_token(payload.token)
    now_utc = datetime.now(timezone.utc).replace(tzinfo=None)

    reset_row = conn.execute(
        """
        SELECT id_reset, id_utilisateur, expire_le, utilise
        FROM reset_token
        WHERE token_hash = %s
        FOR UPDATE
        """,
        (token_digest,),
    ).fetchone()

    if not reset_row or reset_row["utilise"] or reset_row["expire_le"] <= now_utc:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Jeton de réinitialisation invalide ou expiré.",
        )

    new_hash = hash_password(payload.new_password)
    conn.execute("SELECT set_config('app.user_id', %s, true)", (str(reset_row["id_utilisateur"]),))
    conn.execute(
        """
        UPDATE utilisateur
        SET mot_de_passe_hash = %s,
            doit_changer_mdp = false,
            tentatives_echec = 0,
            verrouille_jusqua = NULL
        WHERE id_utilisateur = %s
        """,
        (new_hash, reset_row["id_utilisateur"]),
    )
    conn.execute(
        "UPDATE reset_token SET utilise = true WHERE id_reset = %s",
        (reset_row["id_reset"],),
    )
    conn.execute(
        "UPDATE session_token SET utilise = true WHERE id_utilisateur = %s AND utilise = false",
        (reset_row["id_utilisateur"],),
    )
    return {"message": "Mot de passe réinitialisé avec succès."}


@router.get("/me", response_model=UserProfile)
def get_me(
    user: CurrentUser = Depends(get_current_user),
    conn: Connection = Depends(get_db),
) -> UserProfile:
    profile, _ = _build_user_profile(conn, user.id_utilisateur)
    return profile


@router.post("/change-password", status_code=status.HTTP_200_OK)
def change_password(
    payload: ChangePasswordRequest,
    user: CurrentUser = Depends(get_current_user),
    conn: Connection = Depends(get_db),
) -> dict[str, str]:
    row = conn.execute(
        "SELECT mot_de_passe_hash FROM utilisateur WHERE id_utilisateur = %s",
        (user.id_utilisateur,),
    ).fetchone()
    if not row or not verify_password(payload.current_password, row["mot_de_passe_hash"]):
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Mot de passe actuel incorrect.",
        )
    if payload.new_password == payload.current_password:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Le nouveau mot de passe doit être différent du mot de passe actuel.",
        )
    conn.execute(
        "UPDATE utilisateur SET mot_de_passe_hash = %s, doit_changer_mdp = false WHERE id_utilisateur = %s",
        (hash_password(payload.new_password), user.id_utilisateur),
    )
    return {"message": "Mot de passe mis à jour."}
