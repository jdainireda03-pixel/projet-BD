-- =============================================================================
-- P4 | Module : M4/M7 - Jeu d'essai des activités, intervenants, bilans & présences
-- Fichier : 33_jeu_essai_activites.sql
-- Contenu : 60 activités sur deux années (2025-2026), tous états P1 représentés,
--           intervenants, bilans (REALISEE/CLOTUREE) et présences.
-- Rejouable : oui (idempotent).
-- =============================================================================

DO $$
DECLARE
    v_user_id   INT;
    v_role_pres INT;
    v_club_ids  INT[];
    v_type_ids  INT[];
    v_etud_ids  INT[];
    v_gs        INT;
    v_debut     TIMESTAMP;
    v_fin       TIMESTAMP;
    v_etat      VARCHAR(20);
    v_act_id    INT;
    v_inter_1   INT;
    v_inter_2   INT;
BEGIN
    -- 1. S'assurer qu'au moins un utilisateur de référence existe
    SELECT id_utilisateur INTO v_user_id FROM utilisateur ORDER BY id_utilisateur LIMIT 1;
    IF v_user_id IS NULL THEN
        SELECT id_role INTO v_role_pres FROM role WHERE code = 'PRESIDENT';
        INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
        VALUES ('p4_seed_pres', '$2b$12$demoHashP4SeedOnlyNotForProd0000000000000000000', 'p4.seed@enset.ma', v_role_pres, true)
        ON CONFLICT (login) DO NOTHING;
        SELECT id_utilisateur INTO v_user_id FROM utilisateur WHERE login = 'p4_seed_pres';
    END IF;

    -- 2. S'assurer que des clubs actifs et types d'activités existent
    INSERT INTO type_activite (libelle) VALUES
        ('Conférence'), ('Atelier'), ('Compétition'), ('Sortie'), ('Culturelle'), ('Sportive'), ('Caritative')
    ON CONFLICT (libelle) DO NOTHING;

    SELECT array_agg(id_club ORDER BY id_club) INTO v_club_ids FROM club WHERE etat = 'ACTIF';
    IF v_club_ids IS NULL OR array_length(v_club_ids, 1) = 0 THEN
        INSERT INTO club (nom, sigle, domaine, etat)
        VALUES ('Club Seed P4', 'P4SEED', 'Technique', 'ACTIF')
        ON CONFLICT (nom) DO NOTHING;
        SELECT array_agg(id_club ORDER BY id_club) INTO v_club_ids FROM club WHERE etat = 'ACTIF';
    END IF;

    SELECT array_agg(id_type ORDER BY id_type) INTO v_type_ids FROM type_activite;
    SELECT array_agg(id_etudiant ORDER BY id_etudiant) INTO v_etud_ids FROM etudiant WHERE actif = true;

    -- 3. Nettoyage idempotent des anciennes lignes Seed P4 si présentes
    IF EXISTS (SELECT 1 FROM activite WHERE titre LIKE 'Seed P4 #%') THEN
        RETURN;
    END IF;

    PERFORM set_config('app.role', 'ADMIN', true);

    FOR v_gs IN 1..60 LOOP
        v_debut := TIMESTAMP '2025-01-10 09:00:00' + ((v_gs - 1) * INTERVAL '12 days');
        v_fin   := v_debut + INTERVAL '2 hours';
        v_etat  := (ARRAY[
            'BROUILLON', 'SOUMISE', 'EN_EXAMEN', 'VALIDEE',
            'REFUSEE', 'REALISEE', 'CLOTUREE', 'ANNULEE'
        ])[1 + ((v_gs - 1) % 8)];

        INSERT INTO activite (
            id_club, id_type, titre, description, objectifs,
            date_debut, date_fin, nb_participants_prevus, budget_prevu,
            etat, cree_par, soumise_le
        ) VALUES (
            v_club_ids[1 + ((v_gs - 1) % array_length(v_club_ids, 1))],
            v_type_ids[1 + ((v_gs - 1) % array_length(v_type_ids, 1))],
            format('Seed P4 #%s (%s)', v_gs, EXTRACT(YEAR FROM v_debut)::INT),
            'Activité générée par le jeu d''essai P4.',
            'Objectif pédagogique et associatif.',
            v_debut,
            v_fin,
            20 + ((v_gs * 5) % 80),
            ROUND((300.00 + ((v_gs * 75) % 1500))::NUMERIC, 2),
            CASE WHEN v_etat = 'CLOTUREE' THEN 'REALISEE' ELSE v_etat END,
            v_user_id,
            CASE WHEN v_etat <> 'BROUILLON' THEN v_debut - INTERVAL '7 days' ELSE NULL END
        ) RETURNING id_activite INTO v_act_id;

        -- Bilans pour les activités REALISEE et CLOTUREE (saisi en REALISEE avant clôture)
        IF v_etat IN ('REALISEE', 'CLOTUREE') THEN
            INSERT INTO bilan (
                id_activite, nb_participants_reels, budget_reel,
                synthese, points_forts, difficultes, prix_obtenus,
                note_satisfaction, saisi_par
            ) VALUES (
                v_act_id,
                25 + (v_gs % 60),
                ROUND((280.00 + ((v_gs * 65) % 1400))::NUMERIC, 2),
                'Déroulement satisfaisant avec forte implication des étudiants.',
                'Organisation fluide et bonne participation.',
                'Contraintes logistiques mineures.',
                CASE WHEN v_gs % 3 = 0 THEN 'Prix de l''innovation étudiante' ELSE NULL END,
                ROUND((7.0 + ((v_gs % 30) / 10.0))::NUMERIC, 1),
                v_user_id
            ) ON CONFLICT (id_activite) DO NOTHING;

            -- Feuille de présence sur les premiers étudiants disponibles
            IF v_etud_ids IS NOT NULL AND array_length(v_etud_ids, 1) >= 5 THEN
                FOR k IN 1..5 LOOP
                    INSERT INTO presence (id_activite, id_etudiant, present)
                    VALUES (
                        v_act_id,
                        v_etud_ids[1 + ((v_gs + k) % array_length(v_etud_ids, 1))],
                        (k % 4 <> 0)
                    ) ON CONFLICT DO NOTHING;
                END LOOP;
            END IF;

            IF v_etat = 'CLOTUREE' THEN
                UPDATE activite SET etat = 'CLOTUREE' WHERE id_activite = v_act_id;
            END IF;
        END IF;
    END LOOP;

    -- 4. Intervenants de démonstration
    INSERT INTO intervenant (nom, qualite, organisme, contact)
    SELECT 'Dr. Nadia El Fassi', 'Experte IA', 'ENSET Mohammadia', 'n.elfassi@enset.ma'
    WHERE NOT EXISTS (SELECT 1 FROM intervenant WHERE nom = 'Dr. Nadia El Fassi');

    INSERT INTO intervenant (nom, qualite, organisme, contact)
    SELECT 'M. Omar Benjelloun', 'Architecte Cloud', 'Maroc Tech', 'o.benjelloun@maroctech.ma'
    WHERE NOT EXISTS (SELECT 1 FROM intervenant WHERE nom = 'M. Omar Benjelloun');

    SELECT id_intervenant INTO v_inter_1 FROM intervenant ORDER BY id_intervenant LIMIT 1;
    SELECT id_intervenant INTO v_inter_2 FROM intervenant ORDER BY id_intervenant DESC LIMIT 1;

    INSERT INTO activite_intervenant (id_activite, id_intervenant)
    SELECT id_activite, v_inter_1
    FROM activite
    WHERE titre LIKE 'Seed P4 #%'
    ORDER BY id_activite
    LIMIT 10
    ON CONFLICT DO NOTHING;

    IF v_inter_2 IS NOT NULL AND v_inter_2 <> v_inter_1 THEN
        INSERT INTO activite_intervenant (id_activite, id_intervenant)
        SELECT id_activite, v_inter_2
        FROM activite
        WHERE titre LIKE 'Seed P4 #%'
        ORDER BY id_activite DESC
        LIMIT 8
        ON CONFLICT DO NOTHING;
    END IF;
END
$$;
