"""Idempotent bootstrap for the initial ADMIN account."""

from core.config import get_settings
from core.database import get_pool
from core.security import hash_password


def ensure_initial_admin() -> None:
    """Create the initial ADMIN account if no ADMIN user exists yet."""
    settings = get_settings()
    pool = get_pool()
    with pool.connection() as conn:
        exists = conn.execute(
            """
            SELECT 1
            FROM utilisateur u
            JOIN role r ON r.id_role = u.id_role
            WHERE r.code = 'ADMIN'
            LIMIT 1
            """
        ).fetchone()
        if exists:
            return

        password_hash = hash_password(settings.INIT_ADMIN_PASSWORD)
        conn.execute(
            "CALL sp_creer_utilisateur(%s, %s, %s, %s, %s, %s, NULL)",
            (
                settings.INIT_ADMIN_LOGIN,
                password_hash,
                settings.INIT_ADMIN_EMAIL,
                "ADMIN",
                None,
                None,
            ),
        )
        conn.commit()


if __name__ == "__main__":
    ensure_initial_admin()
    print("Initial ADMIN account verified.")
