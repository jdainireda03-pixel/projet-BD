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

    -- Sélectionner le vrai président de CSR (mandat EN_COURS)
    SELECT bm.id_etudiant INTO v_etud_pres
    FROM bureau_membre bm
    JOIN mandat m ON m.id_mandat = bm.id_mandat
    JOIN poste p  ON p.id_poste = bm.id_poste
    WHERE m.id_club = v_club_csr
      AND m.etat = 'EN_COURS'
      AND lower(p.libelle) LIKE 'président%'
    ORDER BY m.date_debut DESC
    LIMIT 1;

    IF v_etud_pres IS NULL THEN
        SELECT id_etudiant INTO v_etud_pres
        FROM adhesion
        WHERE id_club = v_club_csr AND date_fin IS NULL AND lower(fonction) LIKE 'président%'
        ORDER BY id_adhesion LIMIT 1;
    END IF;

    IF v_etud_pres IS NULL THEN
        SELECT id_etudiant INTO v_etud_pres FROM etudiant ORDER BY id_etudiant LIMIT 1;
    END IF;

    -- Sélectionner un vrai membre du bureau de CSR (autre que Président, mandat EN_COURS)
    SELECT bm.id_etudiant INTO v_etud_bur
    FROM bureau_membre bm
    JOIN mandat m ON m.id_mandat = bm.id_mandat
    JOIN poste p  ON p.id_poste = bm.id_poste
    WHERE m.id_club = v_club_csr
      AND m.etat = 'EN_COURS'
      AND lower(p.libelle) NOT LIKE 'président%'
      AND bm.id_etudiant <> COALESCE(v_etud_pres, -1)
    ORDER BY p.ordre ASC
    LIMIT 1;

    IF v_etud_bur IS NULL THEN
        SELECT id_etudiant INTO v_etud_bur
        FROM adhesion
        WHERE id_club = v_club_csr AND date_fin IS NULL AND id_etudiant <> COALESCE(v_etud_pres, -1)
        ORDER BY id_adhesion LIMIT 1;
    END IF;

    -- Sélectionner un étudiant actif qui n'occupe aucun poste de bureau EN_COURS
    SELECT e.id_etudiant INTO v_etud_simple
    FROM etudiant e
    WHERE e.actif = true
      AND e.id_etudiant NOT IN (COALESCE(v_etud_pres, -1), COALESCE(v_etud_bur, -1))
      AND NOT EXISTS (
          SELECT 1
          FROM bureau_membre bm
          JOIN mandat m ON m.id_mandat = bm.id_mandat
          WHERE bm.id_etudiant = e.id_etudiant
            AND m.etat = 'EN_COURS'
      )
    ORDER BY e.id_etudiant LIMIT 1;

    SELECT id_parrain INTO v_parrain_id FROM parrain ORDER BY id_parrain LIMIT 1;

    -- 0. S'assurer que tous les étudiants et parrains existants disposent d'un compte automatique
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ETUDIANT';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif, doit_changer_mdp)
    SELECT lower(btrim(e.email)),
           crypt('ENSET@' || btrim(e.cne_massar), gen_salt('bf', 8)),
           lower(btrim(e.email)),
           v_role_id,
           e.id_etudiant,
           e.actif,
           true
    FROM etudiant e
    WHERE NOT EXISTS (
        SELECT 1 FROM utilisateur u
        WHERE u.id_etudiant = e.id_etudiant
           OR lower(u.login) = lower(btrim(e.email))
           OR lower(u.email) = lower(btrim(e.email))
    );

    SELECT id_role INTO v_role_id FROM role WHERE code = 'PARRAIN';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_parrain, actif, doit_changer_mdp)
    SELECT lower(btrim(p.email)),
           crypt('ENSET@Parrain', gen_salt('bf', 8)),
           lower(btrim(p.email)),
           v_role_id,
           p.id_parrain,
           true,
           true
    FROM parrain p
    WHERE NOT EXISTS (
        SELECT 1 FROM utilisateur u
        WHERE u.id_parrain = p.id_parrain
           OR lower(u.login) = lower(btrim(p.email))
           OR lower(u.email) = lower(btrim(p.email))
    );

    -- 1. Compte ADMIN
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ADMIN';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif, doit_changer_mdp)
    VALUES ('admin', v_admin_hash, 'admin@enset-mohammedia.ma', v_role_id, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- 2. Compte RVE
    SELECT id_role INTO v_role_id FROM role WHERE code = 'RVE';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif, doit_changer_mdp)
    VALUES ('rve_demo', v_demo_hash, 'rve@enset-mohammedia.ma', v_role_id, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- 3. Compte ADMINISTRATION (gestionnaire des salles)
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ADMINISTRATION';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif, doit_changer_mdp)
    VALUES ('admin_salles', v_demo_hash, 'salles@enset-mohammedia.ma', v_role_id, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- 4. Compte PRESIDENT (lié au président du club CSR)
    SELECT id_role INTO v_role_id FROM role WHERE code = 'PRESIDENT';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif, doit_changer_mdp)
    VALUES ('president_csr', v_demo_hash, 'president.csr@enset-mohammedia.ma', v_role_id, v_etud_pres, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- 5. Compte BUREAU (délégué du club CSR)
    SELECT id_role INTO v_role_id FROM role WHERE code = 'BUREAU';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif, doit_changer_mdp)
    VALUES ('bureau_csr', v_demo_hash, 'bureau.csr@enset-mohammedia.ma', v_role_id, v_etud_bur, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- 6. Compte ETUDIANT
    SELECT id_role INTO v_role_id FROM role WHERE code = 'ETUDIANT';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_etudiant, actif, doit_changer_mdp)
    VALUES ('etudiant_demo', v_demo_hash, 'etudiant.demo@enset-mohammedia.ma', v_role_id, v_etud_simple, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- 7. Compte PARRAIN
    SELECT id_role INTO v_role_id FROM role WHERE code = 'PARRAIN';
    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, id_parrain, actif, doit_changer_mdp)
    VALUES ('parrain_demo', v_demo_hash, 'parrain.demo@enset-mohammedia.ma', v_role_id, v_parrain_id, true, false)
    ON CONFLICT (login) DO NOTHING;

    -- Synchroniser les rôles dynamiques de tous les étudiants selon leurs mandats EN_COURS
    IF to_regprocedure('fn_sync_student_role(integer)') IS NOT NULL THEN
        PERFORM fn_sync_student_role(id_etudiant) FROM etudiant;
    END IF;

    -- Enrichissement des intitulés de démonstration (remplacement des libellés techniques génériques)
    IF EXISTS (SELECT 1 FROM activite WHERE titre LIKE 'Seed P4 #%') THEN
        ALTER TABLE activite DISABLE TRIGGER trg_activite_etat;
        UPDATE activite a
        SET
            titre = (
                CASE t.libelle
                    WHEN 'Conférence' THEN (ARRAY[
                        'Conférence IA & Systèmes Distribués',
                        'Table Ronde Cybersécurité & Cloud',
                        'Forum Métiers de l''Ingénieur ENSET',
                        'Conférence Énergies Renouvelables au Maroc',
                        'Séminaire Entrepreneuriat & Innovation'
                    ])[1 + ((a.id_activite - 1) % 5)]
                    WHEN 'Atelier' THEN (ARRAY[
                        'Atelier Robotique Autonome & Capteurs',
                        'Atelier Développement Web Full-Stack',
                        'Initiation DevOps, Docker & CI/CD',
                        'Atelier Design Thinking & Prototypage',
                        'Labo Pratique Réseaux & Sécurité Linux'
                    ])[1 + ((a.id_activite - 1) % 5)]
                    WHEN 'Compétition' THEN (ARRAY[
                        'Hackathon ENSET Innovation',
                        'Challenge Robotique Inter-Écoles',
                        'Concours Algorithmique & Programmation',
                        'Défi Cybersécurité Capture The Flag',
                        'Compétition Pitch Startup Étudiante'
                    ])[1 + ((a.id_activite - 1) % 5)]
                    WHEN 'Sortie' THEN (ARRAY[
                        'Visite Industrielle Technopark Casablanca',
                        'Sortie Écologique & Reboisement Forêt Benslimane',
                        'Visite Technique Centrale Solaire & Industrie',
                        'Excursion Découverte Patrimoine & Culture',
                        'Journée d''Intégration & Cohésion Campus'
                    ])[1 + ((a.id_activite - 1) % 5)]
                    WHEN 'Culturelle' THEN (ARRAY[
                        'Soirée Théâtre & Arts de la Scène',
                        'Festival Ciné-Débat & Court-Métrage',
                        'Journée Poésie, Calligraphie & Musique',
                        'Exposition Photographie Campus ENSET',
                        'Rencontre Littéraire & Débat Citoyen'
                    ])[1 + ((a.id_activite - 1) % 5)]
                    WHEN 'Sportive' THEN (ARRAY[
                        'Tournoi Inter-Filières de Football',
                        'Championnat Campus Basket-Ball 3x3',
                        'Tournoi d''Échecs & Stratégie ENSET',
                        'Course Solidaire du Campus Mohammedia',
                        'Compétition Tennis de Table & Badminton'
                    ])[1 + ((a.id_activite - 1) % 5)]
                    ELSE (ARRAY[
                        'Campagne Solidaire Don de Sang',
                        'Collecte Hiver & Soutien Scolaire',
                        'Action Citoyenne Nettoyage Littoral',
                        'Initiative Caritative Panier Étudiant',
                        'Journée Sensibilisation Santé & Bien-être'
                    ])[1 + ((a.id_activite - 1) % 5)]
                END
            ) || ' — ' || EXTRACT(YEAR FROM a.date_debut)::INT,
            description = 'Événement parauniversitaire organisé par le club au profit des étudiants de l''ENSET Mohammedia, favorisant l''apprentissage collaboratif, l''ouverture professionnelle et la vie associative sur le campus.',
            objectifs = 'Renforcer les compétences transversales des participants, encourager l''esprit d''équipe et rayonner auprès de la communauté universitaire.'
        FROM type_activite t
        WHERE a.id_type = t.id_type
          AND a.titre LIKE 'Seed P4 #%';
        ALTER TABLE activite ENABLE TRIGGER trg_activite_etat;
    END IF;

    UPDATE intervenant
    SET organisme = 'ENSET Mohammedia'
    WHERE organisme = 'ENSET Mohammadia';
END
$$;

-- Rafraîchissement initial des vues matérialisées analytiques (M9)
REFRESH MATERIALIZED VIEW mv_stats_club_annee;
REFRESH MATERIALIZED VIEW mv_stats_mensuelles;
