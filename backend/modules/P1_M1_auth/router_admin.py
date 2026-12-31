"""M1 Admin RBAC router: /users, /roles, /permissions (ADMIN only)."""

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from psycopg import Connection

from core.deps import CurrentUser, require_permission
from core.database import get_db
from core.security import hash_password
from modules.P1_M1_auth.schemas import (
    PermissionCreate,
    PermissionOut,
    RoleCreate,
    RoleOut,
    RolePermissionsUpdate,
    UserCreate,
    UserProfile,
    UserUpdate,
)

users_router = APIRouter(prefix="/users", tags=["users"])
roles_router = APIRouter(prefix="/roles", tags=["roles"])
permissions_router = APIRouter(prefix="/permissions", tags=["permissions"])


def _fetch_user_profile(conn: Connection, user_id: int) -> UserProfile:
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
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"Utilisateur introuvable : {user_id}",
        )
    return UserProfile(
        id_utilisateur=row["id_utilisateur"],
        login=row["login"],
        email=row["email"],
        role_code=row["role_code"],
        role_libelle=row["role_libelle"],
        id_etudiant=row["id_etudiant"],
        id_parrain=row["id_parrain"],
        club_id=None,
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


@users_router.get("", response_model=list[UserProfile])
def list_users(
    role: str | None = Query(None),
    actif: bool | None = Query(None),
    q: str | None = Query(None),
    _admin: CurrentUser = Depends(require_permission("USER_GERER")),
    conn: Connection = Depends(get_db),
) -> list[UserProfile]:
    conditions: list[str] = []
    params: list = []
    if role:
        conditions.append("v.role_code = %s")
        params.append(role.upper())
    if actif is not None:
        conditions.append("v.actif = %s")
        params.append(actif)
    if q:
        conditions.append(
            "(v.login ILIKE %s OR v.email ILIKE %s OR COALESCE(e.nom, '') ILIKE %s OR COALESCE(e.prenom, '') ILIKE %s OR COALESCE(e.cne_massar, '') ILIKE %s)"
        )
        params.extend([f"%{q}%"] * 5)

    where_sql = ("WHERE " + " AND ".join(conditions)) if conditions else ""
    rows = conn.execute(
        f"""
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
            e.nom         AS etudiant_nom,
            e.prenom      AS etudiant_prenom,
            e.cne_massar  AS etudiant_cne,
            e.filiere     AS etudiant_filiere,
            e.annee_etude AS etudiant_annee
        FROM v_permissions_utilisateur v
        JOIN utilisateur u ON u.id_utilisateur = v.id_utilisateur
        LEFT JOIN etudiant e ON e.id_etudiant = u.id_etudiant
        {where_sql}
        ORDER BY v.id_utilisateur ASC
        """,
        params,
    ).fetchall()
    return [
        UserProfile(
            id_utilisateur=r["id_utilisateur"],
            login=r["login"],
            email=r["email"],
            role_code=r["role_code"],
            role_libelle=r["role_libelle"],
            id_etudiant=r["id_etudiant"],
            id_parrain=r["id_parrain"],
            club_id=None,
            actif=r["actif"],
            doit_changer_mdp=bool(r["doit_changer_mdp"]),
            derniere_connexion=r["derniere_connexion"],
            verrouille_jusqua=r["verrouille_jusqua"],
            etudiant_nom=r["etudiant_nom"],
            etudiant_prenom=r["etudiant_prenom"],
            etudiant_cne=r["etudiant_cne"],
            etudiant_filiere=r["etudiant_filiere"],
            etudiant_annee=r["etudiant_annee"],
            permissions=list(r["permissions"] or []),
        )
        for r in rows
    ]


@users_router.post("", response_model=UserProfile, status_code=status.HTTP_201_CREATED)
def create_user(
    payload: UserCreate,
    _admin: CurrentUser = Depends(require_permission("USER_GERER")),
    conn: Connection = Depends(get_db),
) -> UserProfile:
    pw_hash = hash_password(payload.password)
    out = conn.execute(
        "CALL sp_creer_utilisateur(%s, %s, %s, %s, %s, %s, NULL)",
        (
            payload.login.strip(),
            pw_hash,
            payload.email.strip(),
            payload.role_code,
            payload.id_etudiant,
            payload.id_parrain,
        ),
    ).fetchone()
    return _fetch_user_profile(conn, out["p_id_utilisateur"])


@users_router.get("/{user_id}", response_model=UserProfile)
def get_user(
    user_id: int,
    _admin: CurrentUser = Depends(require_permission("USER_GERER")),
    conn: Connection = Depends(get_db),
) -> UserProfile:
    return _fetch_user_profile(conn, user_id)


@users_router.patch("/{user_id}", response_model=UserProfile)
def update_user(
    user_id: int,
    payload: UserUpdate,
    admin: CurrentUser = Depends(require_permission("USER_GERER")),
    conn: Connection = Depends(get_db),
) -> UserProfile:
    target = _fetch_user_profile(conn, user_id)

    if user_id == admin.id_utilisateur and payload.actif is False:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Vous ne pouvez pas désactiver votre propre compte administrateur.",
        )

    if (
        payload.role_code is not None
        and target.id_etudiant is not None
        and payload.role_code in {"ETUDIANT", "BUREAU", "PRESIDENT"}
        and payload.role_code != target.role_code
    ):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Le rôle d'un étudiant (Étudiant, Bureau, Président) évolue automatiquement selon ses mandats de club.",
        )

    sets: list[str] = []
    params: list = []
    if payload.email is not None:
        sets.append("email = %s")
        params.append(payload.email.strip())
    if payload.role_code is not None:
        role_row = conn.execute(
            "SELECT id_role FROM role WHERE code = %s",
            (payload.role_code,),
        ).fetchone()
        if not role_row:
            raise HTTPException(status_code=422, detail=f"Rôle inconnu : {payload.role_code}")
        sets.append("id_role = %s")
        params.append(role_row["id_role"])
    if payload.actif is not None:
        sets.append("actif = %s")
        params.append(payload.actif)
    if payload.unlock:
        sets.append("tentatives_echec = 0")
        sets.append("verrouille_jusqua = NULL")

    if sets:
        conn.execute(
            f"UPDATE utilisateur SET {', '.join(sets)} WHERE id_utilisateur = %s",
            [*params, user_id],
        )
        if payload.actif is False:
            conn.execute(
                "UPDATE session_token SET utilise = true WHERE id_utilisateur = %s AND utilise = false",
                (user_id,),
            )

    return _fetch_user_profile(conn, user_id)


@users_router.post("/{user_id}/reset-initial-password", response_model=dict[str, str])
def reset_user_initial_password(
    user_id: int,
    _admin: CurrentUser = Depends(require_permission("USER_GERER")),
    conn: Connection = Depends(get_db),
) -> dict[str, str]:
    """Réinitialise le mot de passe d'un étudiant (ENSET@<CNE>) ou d'un parrain et impose le changement."""
    row = conn.execute(
        """
        SELECT u.id_utilisateur, u.id_etudiant, u.id_parrain, e.cne_massar
        FROM utilisateur u
        LEFT JOIN etudiant e ON e.id_etudiant = u.id_etudiant
        WHERE u.id_utilisateur = %s
        """,
        (user_id,),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Utilisateur introuvable : {user_id}")

    if row["id_etudiant"] is not None and row["cne_massar"]:
        temp_password = f"ENSET@{row['cne_massar'].strip()}"
    elif row["id_parrain"] is not None:
        temp_password = "ENSET@Parrain"
    else:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Réinitialisation par défaut disponible uniquement pour les comptes étudiant et parrain.",
        )

    conn.execute(
        """
        UPDATE utilisateur
        SET mot_de_passe_hash = %s,
            doit_changer_mdp = true,
            tentatives_echec = 0,
            verrouille_jusqua = NULL
        WHERE id_utilisateur = %s
        """,
        (hash_password(temp_password), user_id),
    )
    conn.execute(
        "UPDATE session_token SET utilise = true WHERE id_utilisateur = %s AND utilise = false",
        (user_id,),
    )
    return {
        "message": "Mot de passe initial réinitialisé. Un changement sera demandé à la prochaine connexion.",
    }


@users_router.delete("/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
def deactivate_user(
    user_id: int,
    admin: CurrentUser = Depends(require_permission("USER_GERER")),
    conn: Connection = Depends(get_db),
) -> Response:
    if user_id == admin.id_utilisateur:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Vous ne pouvez pas désactiver votre propre compte administrateur.",
        )
    row = conn.execute(
        "UPDATE utilisateur SET actif = false WHERE id_utilisateur = %s RETURNING id_utilisateur",
        (user_id,),
    ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail=f"Utilisateur introuvable : {user_id}")
    conn.execute(
        "UPDATE session_token SET utilise = true WHERE id_utilisateur = %s AND utilise = false",
        (user_id,),
    )
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# ---------------------------------------------------------------------------
# Roles & Permissions Matrix
# ---------------------------------------------------------------------------

def _fetch_roles(conn: Connection) -> list[RoleOut]:
    rows = conn.execute(
        """
        SELECT
            r.id_role,
            r.code,
            r.libelle,
            COALESCE(
                array_agg(p.code ORDER BY p.code) FILTER (WHERE p.code IS NOT NULL),
                ARRAY[]::VARCHAR[]
            ) AS permissions
        FROM role r
        LEFT JOIN role_permission rp ON rp.id_role = r.id_role
        LEFT JOIN permission p ON p.id_permission = rp.id_permission
        GROUP BY r.id_role, r.code, r.libelle
        ORDER BY r.id_role ASC
        """
    ).fetchall()
    return [
        RoleOut(
            id_role=r["id_role"],
            code=r["code"],
            libelle=r["libelle"],
            permissions=list(r["permissions"] or []),
        )
        for r in rows
    ]


@roles_router.get("", response_model=list[RoleOut])
def list_roles(
    _admin: CurrentUser = Depends(require_permission("ROLE_GERER")),
    conn: Connection = Depends(get_db),
) -> list[RoleOut]:
    return _fetch_roles(conn)


@roles_router.post("", response_model=RoleOut, status_code=status.HTTP_201_CREATED)
def create_role(
    payload: RoleCreate,
    _admin: CurrentUser = Depends(require_permission("ROLE_GERER")),
    conn: Connection = Depends(get_db),
) -> RoleOut:
    row = conn.execute(
        "INSERT INTO role (code, libelle) VALUES (%s, %s) RETURNING id_role, code, libelle",
        (payload.code, payload.libelle.strip()),
    ).fetchone()
    return RoleOut(**row, permissions=[])


@roles_router.put("/{role_id}/permissions", response_model=RoleOut)
def set_role_permissions(
    role_id: int,
    payload: RolePermissionsUpdate,
    _admin: CurrentUser = Depends(require_permission("ROLE_GERER")),
    conn: Connection = Depends(get_db),
) -> RoleOut:
    role_row = conn.execute(
        "SELECT id_role, code, libelle FROM role WHERE id_role = %s",
        (role_id,),
    ).fetchone()
    if not role_row:
        raise HTTPException(status_code=404, detail=f"Rôle introuvable : {role_id}")

    codes = list(dict.fromkeys(c.strip().upper() for c in payload.permission_codes if c.strip()))
    if role_row["code"] == "ADMIN" and not {"USER_GERER", "ROLE_GERER"}.issubset(set(codes)):
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
            detail="Le rôle Administrateur doit conserver les droits de gestion des utilisateurs et des rôles.",
        )
    perm_rows = []
    if codes:
        perm_rows = conn.execute(
            "SELECT id_permission, code FROM permission WHERE code = ANY(%s)",
            (codes,),
        ).fetchall()
        found_codes = {r["code"] for r in perm_rows}
        missing = sorted(set(codes) - found_codes)
        if missing:
            raise HTTPException(
                status_code=422,
                detail=f"Permissions inconnues : {', '.join(missing)}",
            )

    conn.execute("DELETE FROM role_permission WHERE id_role = %s", (role_id,))
    for pr in perm_rows:
        conn.execute(
            "INSERT INTO role_permission (id_role, id_permission) VALUES (%s, %s)",
            (role_id, pr["id_permission"]),
        )

    return RoleOut(
        id_role=role_row["id_role"],
        code=role_row["code"],
        libelle=role_row["libelle"],
        permissions=sorted(r["code"] for r in perm_rows),
    )


@permissions_router.get("", response_model=list[PermissionOut])
def list_permissions(
    _admin: CurrentUser = Depends(require_permission("ROLE_GERER")),
    conn: Connection = Depends(get_db),
) -> list[PermissionOut]:
    rows = conn.execute(
        "SELECT id_permission, code, description FROM permission ORDER BY code ASC"
    ).fetchall()
    return [PermissionOut(**r) for r in rows]


@permissions_router.post("", response_model=PermissionOut, status_code=status.HTTP_201_CREATED)
def create_permission(
    payload: PermissionCreate,
    _admin: CurrentUser = Depends(require_permission("ROLE_GERER")),
    conn: Connection = Depends(get_db),
) -> PermissionOut:
    row = conn.execute(
        """
        INSERT INTO permission (code, description)
        VALUES (%s, %s)
        RETURNING id_permission, code, description
        """,
        (payload.code.strip().upper(), payload.description),
    ).fetchone()
    return PermissionOut(**row)
