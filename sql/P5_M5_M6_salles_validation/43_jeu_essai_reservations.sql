-- =============================================================================
-- P5 | Module : M5/M6 - Jeu d'essai salles, réservations, validation & notifs
-- Fichier : 43_jeu_essai_reservations.sql
-- SGBD    : PostgreSQL 15
-- Contenu :
--   - 3 bâtiments (P, A, S)
--   - 12 salles (capacités 25 à 300, équipements JSONB, 1 salle en MAINTENANCE)
--   - 4 indisponibilités planifiées ancrées sur la semaine/le mois courants
--   - 80 réservations réparties autour de la semaine courante (ACCEPTEE,
--     EN_ATTENTE, REFUSEE, ANNULEE) dont conflits volontaires :
--       * 4 réservations EN_ATTENTE chevauchant une ACCEPTEE (à tester côté RVE/admin)
--       * 3 réservations REFUSEE suite à un conflit horaire (RG5)
--       * 3 réservations REFUSEE suite à une capacité insuffisante (RG4)
--   - Exemples de décisions RVE (validation) et de notifications (lues / non lues)
-- Rejouable : oui (idempotent — aucune duplication en cas de ré-exécution)
-- =============================================================================

BEGIN;

-- -----------------------------------------------------------------------------
-- 1. Bâtiments (3)
-- -----------------------------------------------------------------------------
INSERT INTO batiment (nom, code) VALUES
    ('Bâtiment Principal',       'P'),
    ('Annexe Pédagogique',       'A'),
    ('Espace Sport et Culture',  'S')
ON CONFLICT (code) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 2. Salles (12 salles — 11 DISPONIBLE + 1 MAINTENANCE)
-- -----------------------------------------------------------------------------
INSERT INTO salle (nom, id_batiment, capacite, equipements, etat)
SELECT v.nom, b.id_batiment, v.capacite, v.equipements::jsonb, v.etat
FROM (VALUES
    ('Amphi Ibn Sina',        'P', 300, '["projecteur","sono","micro_sans_fil","visio","climatisation"]', 'DISPONIBLE'),
    ('Amphi Al Khawarizmi',   'P', 220, '["projecteur","sono","micro_sans_fil","climatisation"]',         'DISPONIBLE'),
    ('Salle P101 Conférence', 'P', 100, '["projecteur","ecran_geant","climatisation","wifi"]',            'DISPONIBLE'),
    ('Salle P102 Séminaire',  'P',  60, '["projecteur","tableau_blanc","wifi"]',                          'DISPONIBLE'),
    ('Salle P204 Réunion',    'P',  30, '["ecran_tv","visio","tableau_blanc"]',                           'DISPONIBLE'),
    ('Salle Info A10',        'A',  40, '["pc_40","projecteur","reseau_fibre","climatisation"]',          'DISPONIBLE'),
    ('Salle Info A12',        'A',  35, '["pc_35","projecteur","reseau_fibre"]',                          'DISPONIBLE'),
    ('Atelier FabLab A20',    'A',  45, '["imprimante_3d","fer_soudure","projecteur","etablis"]',         'DISPONIBLE'),
    ('Salle A205 TD',         'A',  50, '["tableau_blanc","projecteur"]',                                 'MAINTENANCE'),
    ('Salle Polyvalente S1',  'S', 180, '["scene","sono","eclairage_scene","projecteur"]',                'DISPONIBLE'),
    ('Studio Musique S2',     'S',  25, '["sono","isolation_acoustique","pupitres"]',                     'DISPONIBLE'),
    ('Hall d''Exposition S3', 'S', 250, '["panneaux_expo","wifi","prises_electriques"]',                  'DISPONIBLE')
) AS v(nom, code_bat, capacite, equipements, etat)
JOIN batiment b ON b.code = v.code_bat
ON CONFLICT (id_batiment, nom) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 3. Indisponibilités planifiées (ancrées sur la semaine / mois courants UTC)
-- -----------------------------------------------------------------------------
INSERT INTO indisponibilite_salle (id_salle, debut, fin, motif)
SELECT
    s.id_salle,
    (date_trunc('week', now() AT TIME ZONE 'UTC') + v.debut_offset)::timestamp,
    (date_trunc('week', now() AT TIME ZONE 'UTC') + v.fin_offset)::timestamp,
    v.motif
FROM (VALUES
    ('Amphi Ibn Sina',       INTERVAL '3 days 08:00',  INTERVAL '3 days 18:00',  'Examens blancs S2'),
    ('Amphi Al Khawarizmi',  INTERVAL '10 days 08:00', INTERVAL '12 days 18:00', 'Session examens semestriels'),
    ('Salle A205 TD',        INTERVAL '0 days 08:00',  INTERVAL '30 days 18:00', 'Rénovation climatisation et peinture'),
    ('Salle Polyvalente S1', INTERVAL '4 days 08:00',  INTERVAL '4 days 18:00',  'Maintenance électrique générale')
) AS v(salle_nom, debut_offset, fin_offset, motif)
JOIN salle s ON s.nom = v.salle_nom
WHERE NOT EXISTS (
    SELECT 1 FROM indisponibilite_salle i
    WHERE i.id_salle = s.id_salle
      AND i.motif = v.motif
);

-- -----------------------------------------------------------------------------
-- 4. Prérequis minimaux & génération idempotente des 80 réservations
-- -----------------------------------------------------------------------------
DO $$
DECLARE
    v_role_rve   INT;
    v_role_admin INT;
    v_role_pres  INT;
    v_rve_id     INT;
    v_adm_id     INT;
    v_pres_id    INT;
    v_club_id    INT;
    v_type_id    INT;
    v_base_week  TIMESTAMP := date_trunc('week', now() AT TIME ZONE 'UTC')::timestamp;
    v_i          INT;
    v_debut      TIMESTAMP;
    v_fin        TIMESTAMP;
    v_salle_ids  INT[];
    v_act_ids    INT[];
    v_salle_id   INT;
    v_act_id     INT;
    v_motif      TEXT;
    v_nb_exist   INT;
BEGIN
    SELECT id_role INTO v_role_rve   FROM role WHERE code = 'RVE';
    SELECT id_role INTO v_role_admin FROM role WHERE code = 'ADMINISTRATION';
    SELECT id_role INTO v_role_pres  FROM role WHERE code = 'PRESIDENT';

    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('rve_demo_p5', '$2b$12$demoHashP5RveOnlyNotForProductionUse00000000000', 'rve.p5@enset.ma', v_role_rve, true)
    ON CONFLICT (login) DO NOTHING;

    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('admin_salles_p5', '$2b$12$demoHashP5AdminOnlyNotForProductionUse0000000000', 'salles.p5@enset.ma', v_role_admin, true)
    ON CONFLICT (login) DO NOTHING;

    INSERT INTO utilisateur (login, mot_de_passe_hash, email, id_role, actif)
    VALUES ('president_p5', '$2b$12$demoHashP5PresOnlyNotForProductionUse00000000000', 'pres.p5@enset.ma', v_role_pres, true)
    ON CONFLICT (login) DO NOTHING;

    SELECT id_utilisateur INTO v_rve_id  FROM utilisateur WHERE login = 'rve_demo_p5';
    SELECT id_utilisateur INTO v_adm_id  FROM utilisateur WHERE login = 'admin_salles_p5';
    SELECT id_utilisateur INTO v_pres_id FROM utilisateur WHERE login = 'president_p5';

    INSERT INTO club (nom, sigle, domaine, etat, email_contact)
    VALUES ('Club Robotique & IA ENSET', 'CRIA_P5', 'Technique', 'ACTIF', 'cria@enset.ma')
    ON CONFLICT (nom) DO NOTHING;

    INSERT INTO type_activite (libelle) VALUES
        ('Conférence'),
        ('Atelier'),
        ('Compétition'),
        ('Culturelle')
    ON CONFLICT (libelle) DO NOTHING;

    SELECT id_club INTO v_club_id FROM club ORDER BY id_club LIMIT 1;
    SELECT id_type INTO v_type_id FROM type_activite ORDER BY id_type LIMIT 1;

    -- Assurer au moins 20 activités pour supporter les 80 réservations variées
    SELECT COUNT(*) INTO v_nb_exist FROM activite;
    IF v_nb_exist < 20 THEN
        FOR v_i IN 1..(20 - v_nb_exist) LOOP
            INSERT INTO activite (
                id_club, id_type, titre, description, objectifs,
                date_debut, date_fin, nb_participants_prevus, budget_prevu,
                etat, cree_par, soumise_le
            ) VALUES (
                v_club_id,
                v_type_id,
                format('Activité P5 #%s — %s', v_i,
                    CASE (v_i % 4)
                        WHEN 0 THEN 'Conférence Tech'
                        WHEN 1 THEN 'Atelier Pratique'
                        WHEN 2 THEN 'Hackathon / Compétition'
                        ELSE 'Rencontre Culturelle'
                    END
                ),
                'Activité générée par le jeu d''essai P5 (salles, réservations, planning et file RVE).',
                'Valider le cycle complet de réservation et validation RVE.',
                v_base_week + make_interval(days => (v_i % 14), hours => 9 + ((v_i % 2) * 5)),
                v_base_week + make_interval(days => (v_i % 14), hours => 11 + ((v_i % 2) * 5)),
                CASE (v_i % 4)
                    WHEN 0 THEN 120
                    WHEN 1 THEN 30
                    WHEN 2 THEN 80
                    ELSE 20
                END,
                (1000 + v_i * 250)::NUMERIC(10, 2),
                CASE
                    WHEN v_i <= 8  THEN 'VALIDEE'
                    WHEN v_i <= 14 THEN 'SOUMISE'
                    WHEN v_i <= 17 THEN 'EN_EXAMEN'
                    ELSE 'BROUILLON'
                END,
                v_pres_id,
                CASE
                    WHEN v_i <= 17 THEN (now() AT TIME ZONE 'UTC') - make_interval(days => (18 - v_i))
                    ELSE NULL
                END
            );
        END LOOP;
    END IF;

    SELECT COUNT(*) INTO v_nb_exist FROM reservation;
    IF v_nb_exist >= 80 THEN
        RAISE NOTICE 'Jeu d''essai P5 déjà chargé (% réservations présentes) — aucune insertion.', v_nb_exist;
        RETURN;
    END IF;

    SELECT array_agg(id_salle ORDER BY id_salle)
    INTO v_salle_ids
    FROM salle
    WHERE etat = 'DISPONIBLE';

    SELECT array_agg(id_activite ORDER BY id_activite)
    INTO v_act_ids
    FROM activite
    WHERE etat NOT IN ('ANNULEE', 'REFUSEE', 'ARCHIVEE');

    -- 5a. 56 réservations ACCEPTEE (garanties sans chevauchement ni indisponibilité)
    FOR v_i IN 1..56 LOOP
        v_salle_id := v_salle_ids[1 + ((v_i - 1) % array_length(v_salle_ids, 1))];
        v_act_id   := v_act_ids[1 + ((v_i - 1) % array_length(v_act_ids, 1))];

        v_debut := v_base_week
            + make_interval(days => ((v_i - 1) / array_length(v_salle_ids, 1)) * 7 + ((v_i - 1) % 5))
            + make_interval(hours => 9 + CASE WHEN (v_i % 2 = 0) THEN 5 ELSE 0 END);
        v_fin := v_debut + INTERVAL '2 hours';

        WHILE EXISTS (
            SELECT 1 FROM indisponibilite_salle i
            WHERE i.id_salle = v_salle_id
              AND tsrange(i.debut, i.fin) && tsrange(v_debut, v_fin)
        ) OR EXISTS (
            SELECT 1 FROM reservation r
            WHERE r.id_salle = v_salle_id
              AND r.statut = 'ACCEPTEE'
              AND tsrange(r.debut, r.fin) && tsrange(v_debut, v_fin)
        ) LOOP
            v_debut := v_debut + INTERVAL '7 days';
            v_fin   := v_debut + INTERVAL '2 hours';
        END LOOP;

        INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par, traite_par, traite_le)
        VALUES (
            v_salle_id, v_act_id, v_debut, v_fin, 'ACCEPTEE',
            v_pres_id, v_adm_id, v_debut - INTERVAL '2 days'
        );
    END LOOP;

    -- 5b. 12 réservations EN_ATTENTE dont 4 CONFLITS VOLONTAIRES avec des ACCEPTEE
    FOR v_i IN 1..12 LOOP
        v_salle_id := v_salle_ids[1 + ((v_i - 1) % array_length(v_salle_ids, 1))];
        v_act_id   := v_act_ids[1 + ((v_i + 3) % array_length(v_act_ids, 1))];

        IF v_i <= 4 THEN
            SELECT r.id_salle, r.debut, r.fin
            INTO v_salle_id, v_debut, v_fin
            FROM reservation r
            WHERE r.statut = 'ACCEPTEE'
            ORDER BY r.id_reservation
            OFFSET (v_i - 1) LIMIT 1;
        ELSE
            v_debut := v_base_week + make_interval(days => (v_i % 6) + 7, hours => 10 + (v_i % 3) * 2);
            v_fin   := v_debut + INTERVAL '2 hours';
        END IF;

        INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
        VALUES (v_salle_id, v_act_id, v_debut, v_fin, 'EN_ATTENTE', v_pres_id);
    END LOOP;

    -- 5c. 6 réservations REFUSEE (3 conflits horaires RG5 + 3 capacités RG4)
    FOR v_i IN 1..6 LOOP
        v_salle_id := v_salle_ids[1 + (v_i % array_length(v_salle_ids, 1))];
        v_act_id   := v_act_ids[1 + ((v_i + 5) % array_length(v_act_ids, 1))];

        IF v_i <= 3 THEN
            SELECT r.id_salle, r.debut, r.fin
            INTO v_salle_id, v_debut, v_fin
            FROM reservation r
            WHERE r.statut = 'ACCEPTEE'
            ORDER BY r.id_reservation
            OFFSET (v_i + 4) LIMIT 1;
            v_motif := 'Conflit horaire : salle déjà réservée sur ce créneau (RG5).';
        ELSE
            v_debut := v_base_week + make_interval(days => v_i * 2, hours => 14);
            v_fin   := v_debut + INTERVAL '3 hours';
            v_motif := 'Capacité de la salle insuffisante pour le public prévu (RG4).';
        END IF;

        INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, motif_refus, demande_par, traite_par, traite_le)
        VALUES (
            v_salle_id, v_act_id, v_debut, v_fin, 'REFUSEE',
            v_motif, v_pres_id, v_adm_id, v_debut - INTERVAL '1 day'
        );
    END LOOP;

    -- 5d. 6 réservations ANNULEE
    FOR v_i IN 1..6 LOOP
        v_salle_id := v_salle_ids[1 + ((v_i + 2) % array_length(v_salle_ids, 1))];
        v_act_id   := v_act_ids[1 + ((v_i + 7) % array_length(v_act_ids, 1))];
        v_debut    := v_base_week + make_interval(days => v_i * 3, hours => 9);
        v_fin      := v_debut + INTERVAL '2 hours';

        INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, motif_refus, demande_par, traite_par, traite_le)
        VALUES (
            v_salle_id, v_act_id, v_debut, v_fin, 'ANNULEE',
            'Annulation par le club organisateur.', v_pres_id, v_pres_id, v_debut - INTERVAL '1 day'
        );
    END LOOP;

    -- 6. Exemples de validations RVE & notifications (si tables vides)
    IF NOT EXISTS (SELECT 1 FROM validation) THEN
        INSERT INTO validation (id_activite, id_validateur, decision, commentaire, date_decision)
        SELECT a.id_activite, v_rve_id, 'VALIDEE', 'Dossier complet, budget cohérent et salle adaptée.', now() AT TIME ZONE 'UTC' - INTERVAL '3 days'
        FROM activite a
        WHERE a.etat = 'VALIDEE'
        ORDER BY a.id_activite
        LIMIT 3;

        INSERT INTO validation (id_activite, id_validateur, decision, commentaire, date_decision)
        SELECT a.id_activite, v_rve_id, 'MODIFICATION', 'Merci de préciser la liste des intervenants et le plan de sécurité.', now() AT TIME ZONE 'UTC' - INTERVAL '2 days'
        FROM activite a
        WHERE a.etat = 'SOUMISE'
        ORDER BY a.id_activite
        LIMIT 1;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM notification) THEN
        INSERT INTO notification (id_utilisateur, titre, message, lien, lu, cree_le) VALUES
            (v_pres_id, 'Activité validée par la RVE', 'Votre activité a été validée. Vous pouvez finaliser la logistique.', 'validation', true,  now() AT TIME ZONE 'UTC' - INTERVAL '3 days'),
            (v_pres_id, 'Réservation acceptée',       'La salle Amphi Ibn Sina est confirmée pour votre événement.', 'reservations', false, now() AT TIME ZONE 'UTC' - INTERVAL '1 day'),
            (v_pres_id, 'Conflit horaire détecté',    'Une demande en attente chevauche un créneau déjà accepté (RG5).', 'reservations', false, now() AT TIME ZONE 'UTC' - INTERVAL '6 hours'),
            (v_rve_id,  'Activités en file RVE',      'Des activités soumises attendent votre décision dans la file RVE.', 'validation', false, now() AT TIME ZONE 'UTC' - INTERVAL '2 hours');
    END IF;

    RAISE NOTICE 'Jeu d''essai P5 chargé : 3 bâtiments, 12 salles, 80 réservations.';
END
$$;

COMMIT;
