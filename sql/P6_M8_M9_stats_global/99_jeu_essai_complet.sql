-- =============================================================================
-- P6 | Jeu d'essai global cohérent (P1 -> P6)
-- Fichier : 99_jeu_essai_complet.sql
-- Description :
--   - Comptes utilisateurs de démonstration pour les 7 rôles (bcrypt)
--   - Liaison cohérente avec les entités P2 (clubs, étudiants, parrains)
--   - Rafraîchissement des vues matérialisées P6
-- Rejouable : oui (idempotent)
-- =============================================================================

DO $$
DECLARE
    v_role_id      INT;
    v_club_csr     INT;
    v_etud_pres    INT;
    v_etud_bur     INT;
    v_etud_simple  INT;
    v_parrain_id   INT;
    v_admin_hash   TEXT := '$2b$12$e8xQ2o6lQ8k0yP7v1B2VLeC6C9O9Z4R7y7Z9N6h1J2k3l4m5n6o7q';
    v_demo_hash    TEXT;
BEGIN
    -- Hash bcrypt dynamique valide généré via pgcrypto (mot de passe : Demo@2026! / Admin@2026!)
    v_admin_hash := crypt('Admin@2026!', gen_salt('bf', 10));
    v_demo_hash  := crypt('Demo@2026!',  gen_salt('bf', 10));

    SELECT id_club INTO v_club_csr FROM club WHERE sigle = 'CSR' LIMIT 1;
    SELECT id_etudiant INTO v_etud_pres
    FROM adhesion
    WHERE id_club = v_club_csr AND date_fin IS NULL AND lower(fonction) LIKE 'président%'
    ORDER BY id_adhesion LIMIT 1;

    IF v_etud_pres IS NULL THEN
        SELECT id_etudiant INTO v_etud_pres FROM etudiant ORDER BY id_etudiant LIMIT 1;
    END IF;

    SELECT id_etudiant INTO v_etud_bur
    FROM adhesion
    WHERE id_club = v_club_csr AND date_fin IS NULL AND id_etudiant <> COALESCE(v_etud_pres, -1)
    ORDER BY id_adhesion LIMIT 1;

    SELECT id_etudiant INTO v_etud_simple
    FROM etudiant
    WHERE id_etudiant NOT IN (COALESCE(v_etud_pres, -1), COALESCE(v_etud_bur, -1))
    ORDER BY id_etudiant LIMIT 1;

    SELECT id_parrain INTO v_parrain_id FROM parrain ORDER BY id_parrain LIMIT 1;

    -- 1. Compte ADMIN
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ADMIN';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('admin', v_admin_hash, 'admin@enset-mohammedia.ma', v_role_id, true)
    ON CONFLICT (login) DO NOTHING;

    -- 2. Compte RVE
    SELECT id_role INTO v_role_id FROM role WHERE code = 'RVE';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('rve_demo', v_demo_hash, 'rve@enset-mohammedia.ma', v_role_id, true)
    ON CONFLICT (login) DO NOTHING;

    -- 3. Compte ADMINISTRATION (gestionnaire des salles)
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ADMINISTRATION';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('admin_salles', v_demo_hash, 'salles@enset-mohammedia.ma', v_role_id, true)
    ON CONFLICT (login) DO NOTHING;

    -- 4. Compte PRESIDENT (lié au président du club CSR)
    SELECT id_role INTO v_role_id FROM role WHERE code = 'PRESIDENT';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif)
    VALUES ('president_csr', v_demo_hash, 'president.csr@enset-mohammedia.ma', v_role_id, v_etud_pres, true)
    ON CONFLICT (login) DO NOTHING;

    -- 5. Compte BUREAU (délégué du club CSR)
    SELECT id_role INTO v_role_id FROM role WHERE code = 'BUREAU';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif)
    VALUES ('bureau_csr', v_demo_hash, 'bureau.csr@enset-mohammedia.ma', v_role_id, v_etud_bur, true)
    ON CONFLICT (login) DO NOTHING;

    -- 6. Compte ETUDIANT
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ETUDIANT';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif)
    VALUES ('etudiant_demo', v_demo_hash, 'etudiant.demo@enset-mohammedia.ma', v_role_id, v_etud_simple, true)
    ON CONFLICT (login) DO NOTHING;

    -- 7. Compte PARRAIN
    SELECT id_role INTO v_role_id FROM role WHERE code = 'PARRAIN';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_parrain, actif)
    VALUES ('parrain_demo', v_demo_hash, 'parrain.demo@enset-mohammedia.ma', v_role_id, v_parrain_id, true)
    ON CONFLICT (login) DO NOTHING;
END
$$;

-- Rafraîchissement initial des vues matérialisées analytiques (M9)
REFRESH MATERIALIZED VIEW mv_stats_club_annee;
REFRESH MATERIALIZED VIEW mv_stats_mensuelles;
