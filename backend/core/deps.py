"""Authentication and permission-checking FastAPI dependencies."""

from dataclasses import dataclass, field
from datetime import datetime, timezone

from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import jwt
from psycopg import Connection

from core.database import get_db
from core.security import decode_access_token

bearer_scheme = HTTPBearer(auto_error=False)
CLUB_SCOPED_ROLES = {"PRESIDENT", "BUREAU"}


@dataclass
class CurrentUser:
    id_utilisateur: int
    login: str
    email: str
    role_code: str
    role_libelle: str
    id_etudiant: int | None
    id_parrain: int | None
    club_id: int | None
    permissions: list[str]
    club_ids: list[int] = field(default_factory=list)
    doit_changer_mdp: bool = False


def resolve_officer_club_ids(
    conn: Connection,
    id_etudiant: int | None,
    role_code: str,
) -> list[int]:
    """Resolve live active club_ids from PostgreSQL for a PRESIDENT or BUREAU student."""
    if id_etudiant is None or role_code not in CLUB_SCOPED_ROLES:
        return []

    if role_code == "PRESIDENT":
        rows = conn.execute(
            """
            SELECT DISTINCT m.id_club, m.date_debut
            FROM bureau_membre bm
            JOIN mandat m ON m.id_mandat = bm.id_mandat
            JOIN poste p  ON p.id_poste = bm.id_poste
            JOIN adhesion a ON a.id_club = m.id_club
                           AND a.id_etudiant = bm.id_etudiant
                           AND a.date_fin IS NULL
            WHERE bm.id_etudiant = %s
              AND m.etat = 'EN_COURS'
              AND lower(p.libelle) LIKE 'président%%'
            ORDER BY m.date_debut DESC, m.id_club ASC
            """,
            (id_etudiant,),
        ).fetchall()
        if rows:
            return [int(r["id_club"]) for r in rows]

        # Repli pour les données legacy/tests où seule adhesion.fonction = 'Président' est posée
        adhesion_rows = conn.execute(
            """
            SELECT DISTINCT id_club, date_debut
            FROM adhesion
            WHERE id_etudiant = %s
              AND date_fin IS NULL
              AND lower(fonction) LIKE 'président%%'
            ORDER BY date_debut DESC, id_club ASC
            """,
            (id_etudiant,),
        ).fetchall()
        return [int(r["id_club"]) for r in adhesion_rows]

    # role_code == "BUREAU"
    rows = conn.execute(
        """
        SELECT DISTINCT m.id_club, m.date_debut
        FROM bureau_membre bm
        JOIN mandat m ON m.id_mandat = bm.id_mandat
        JOIN adhesion a ON a.id_club = m.id_club
                       AND a.id_etudiant = bm.id_etudiant
                       AND a.date_fin IS NULL
        WHERE bm.id_etudiant = %s
          AND m.etat = 'EN_COURS'
        ORDER BY m.date_debut DESC, m.id_club ASC
        """,
        (id_etudiant,),
    ).fetchall()
    if rows:
        return [int(r["id_club"]) for r in rows]

    adhesion_rows = conn.execute(
        """
        SELECT DISTINCT id_club, date_debut
        FROM adhesion
        WHERE id_etudiant = %s
          AND date_fin IS NULL
        ORDER BY date_debut DESC, id_club ASC
        """,
        (id_etudiant,),
    ).fetchall()
    return [int(r["id_club"]) for r in adhesion_rows]


def _resolve_president_club_id(conn: Connection, id_etudiant: int | None) -> int | None:
    """Backward-compatible helper returning the primary active club_id for a president."""
    ids = resolve_officer_club_ids(conn, id_etudiant, "PRESIDENT")
    return ids[0] if ids else None


def format_rls_club_setting(role_code: str, club_ids: list[int]) -> str:
    """Build PostgreSQL app.club_id GUC value (CSV of club IDs, '-1' fail-closed, or '')."""
    if role_code not in CLUB_SCOPED_ROLES:
        return ""
    if not club_ids:
        return "-1"
    return ",".join(str(int(cid)) for cid in club_ids)


def apply_pg_session_context(
    conn: Connection,
    user_id: int,
    role_code: str,
    club_id: int | list[int] | None,
    client_ip: str | None = None,
) -> None:
    """Set transaction-local PostgreSQL settings for RLS, triggers, and audit log."""
    conn.execute("SELECT set_config('app.user_id', %s, true)", (str(user_id),))
    conn.execute("SELECT set_config('app.role', %s, true)", (role_code,))
    if client_ip:
        conn.execute("SELECT set_config('app.client_ip', %s, true)", (client_ip,))

    if isinstance(club_id, list):
        club_ids = [int(c) for c in club_id if c is not None]
    elif club_id is not None:
        club_ids = [int(club_id)]
    else:
        club_ids = []

    rls_value = format_rls_club_setting(role_code, club_ids)
    conn.execute("SELECT set_config('app.club_id', %s, true)", (rls_value,))


def get_current_user(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer_scheme),
    conn: Connection = Depends(get_db),
) -> CurrentUser:
    """Authenticate Bearer JWT and load live user, roles, clubs, and permissions from PostgreSQL."""
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Authentification requise.",
        )

    try:
        payload = decode_access_token(credentials.credentials)
        user_id = int(payload["sub"])
    except (jwt.PyJWTError, KeyError, ValueError):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Jeton d'accès invalide ou expiré.",
        )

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
            u.id_parrain
        FROM v_permissions_utilisateur v
        JOIN utilisateur u ON u.id_utilisateur = v.id_utilisateur
        WHERE v.id_utilisateur = %s
        """,
        (user_id,),
    ).fetchone()

    if not row or not row["actif"]:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Compte inexistant ou désactivé.",
        )

    now_utc = datetime.now(timezone.utc).replace(tzinfo=None)
    if row["verrouille_jusqua"] and row["verrouille_jusqua"] > now_utc:
        raise HTTPException(
            status_code=status.HTTP_423_LOCKED,
            detail="Compte temporairement verrouillé.",
        )

    club_ids: list[int] = []
    if row["role_code"] in CLUB_SCOPED_ROLES:
        if row["id_etudiant"] is not None:
            # Toujours résoudre en direct depuis PostgreSQL (jamais de club_id périmé dans le JWT)
            club_ids = resolve_officer_club_ids(conn, row["id_etudiant"], row["role_code"])
        elif payload.get("club_id") is not None:
            # Compatibilité avec les comptes synthétiques sans id_etudiant (tests API isolés)
            club_ids = [int(payload["club_id"])]

    club_id = club_ids[0] if club_ids else None
    client_ip = request.client.host if request.client else None
    apply_pg_session_context(conn, row["id_utilisateur"], row["role_code"], club_ids, client_ip)

    return CurrentUser(
        id_utilisateur=row["id_utilisateur"],
        login=row["login"],
        email=row["email"],
        role_code=row["role_code"],
        role_libelle=row["role_libelle"],
        id_etudiant=row["id_etudiant"],
        id_parrain=row["id_parrain"],
        club_id=club_id,
        club_ids=club_ids,
        doit_changer_mdp=bool(row["doit_changer_mdp"]),
        permissions=list(row["permissions"] or []),
    )


def require_permission(permission_code: str):
    """Route guard checking fn_verifier_permission(id_utilisateur, permission_code)."""

    def _checker(
        user: CurrentUser = Depends(get_current_user),
        conn: Connection = Depends(get_db),
    ) -> CurrentUser:
        allowed_row = conn.execute(
            "SELECT fn_verifier_permission(%s, %s) AS allowed",
            (user.id_utilisateur, permission_code),
        ).fetchone()
        if not allowed_row or not allowed_row["allowed"]:
            raise HTTPException(
                status_code=status.HTTP_403_FORBIDDEN,
                detail=f"Permission requise manquante : {permission_code}",
            )
        return user

    return _checker


def require_any_permission(*permission_codes: str):
    """Route guard allowing access if user holds at least one listed permission."""

    def _checker(
        user: CurrentUser = Depends(get_current_user),
        conn: Connection = Depends(get_db),
    ) -> CurrentUser:
        for code in permission_codes:
            row = conn.execute(
                "SELECT fn_verifier_permission(%s, %s) AS allowed",
                (user.id_utilisateur, code),
            ).fetchone()
            if row and row["allowed"]:
                return user
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail=f"Une des permissions suivantes est requise : {', '.join(permission_codes)}",
        )

    return _checker
