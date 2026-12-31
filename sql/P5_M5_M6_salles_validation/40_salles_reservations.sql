-- =============================================================================
-- P5 | Module : M5 (Salles et réservations)
-- Fichier : 40_salles_reservations.sql
-- SGBD    : PostgreSQL 15
-- Description :
--   - Tables (idempotentes, alignées avec P1 01_schema.sql) :
--       batiment, salle, indisponibilite_salle, reservation
--   - Contrainte d'exclusion GiST anti-chevauchement : ex_no_overlap (RG5)
--   - Index de performance (dont index partiel statut = 'EN_ATTENTE')
--   - Fonction : fn_salles_libres(debut, fin, capacite_min)
--   - Procédures transactionnelles :
--       sp_demander_reservation, sp_traiter_reservation, sp_annuler_reservation
--   - Vues : v_planning_salle, v_taux_occupation_salle
--   - Droits PostgreSQL : app_rw, app_ro, app_admin
-- Rejouable : oui (CREATE IF NOT EXISTS, CREATE OR REPLACE, DO $$ guards)
-- =============================================================================

CREATE EXTENSION IF NOT EXISTS btree_gist;

-- -----------------------------------------------------------------------------
-- 1. Tables (alignées strictement sur 01_schema.sql de P1)
-- -----------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS batiment (
    id_batiment SERIAL,
    nom         VARCHAR(100) NOT NULL,
    code        VARCHAR(20),
    CONSTRAINT pk_batiment PRIMARY KEY (id_batiment),
    CONSTRAINT uq_batiment_nom UNIQUE (nom),
    CONSTRAINT uq_batiment_code UNIQUE (code)
);

CREATE TABLE IF NOT EXISTS salle (
    id_salle    SERIAL,
    nom         VARCHAR(80) NOT NULL,
    id_batiment INT         NOT NULL,
    capacite    INT         NOT NULL,
    equipements JSONB       NOT NULL DEFAULT '[]'::jsonb,
    etat        VARCHAR(20) NOT NULL DEFAULT 'DISPONIBLE',
    CONSTRAINT pk_salle PRIMARY KEY (id_salle),
    CONSTRAINT fk_salle_batiment FOREIGN KEY (id_batiment)
        REFERENCES batiment (id_batiment),
    CONSTRAINT uq_salle_batiment_nom UNIQUE (id_batiment, nom),
    CONSTRAINT chk_salle_capacite CHECK (capacite > 0),
    CONSTRAINT chk_salle_etat CHECK (etat IN ('DISPONIBLE', 'MAINTENANCE'))
);

CREATE TABLE IF NOT EXISTS indisponibilite_salle (
    id_indisponibilite SERIAL,
    id_salle           INT          NOT NULL,
    debut              TIMESTAMP    NOT NULL,
    fin                TIMESTAMP    NOT NULL,
    motif              VARCHAR(150) NOT NULL,
    CONSTRAINT pk_indisponibilite_salle PRIMARY KEY (id_indisponibilite),
    CONSTRAINT fk_indisponibilite_salle FOREIGN KEY (id_salle)
        REFERENCES salle (id_salle) ON DELETE CASCADE,
    CONSTRAINT chk_indisponibilite_dates CHECK (fin > debut)
);

CREATE TABLE IF NOT EXISTS reservation (
    id_reservation SERIAL,
    id_salle       INT         NOT NULL,
    id_activite    INT         NOT NULL,
    debut          TIMESTAMP   NOT NULL,
    fin            TIMESTAMP   NOT NULL,
    statut         VARCHAR(20) NOT NULL DEFAULT 'EN_ATTENTE',
    motif_refus    TEXT,
    demande_par    INT         NOT NULL,
    traite_par     INT,
    traite_le      TIMESTAMP,
    CONSTRAINT pk_reservation PRIMARY KEY (id_reservation),
    CONSTRAINT fk_reservation_salle FOREIGN KEY (id_salle)
        REFERENCES salle (id_salle),
    CONSTRAINT fk_reservation_activite FOREIGN KEY (id_activite)
        REFERENCES activite (id_activite) ON DELETE CASCADE,
    CONSTRAINT fk_reservation_demande_par FOREIGN KEY (demande_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT fk_reservation_traite_par FOREIGN KEY (traite_par)
        REFERENCES utilisateur (id_utilisateur),
    CONSTRAINT chk_reservation_dates CHECK (fin > debut),
    CONSTRAINT chk_reservation_statut CHECK (statut IN ('EN_ATTENTE', 'ACCEPTEE', 'REFUSEE', 'ANNULEE'))
);

-- -----------------------------------------------------------------------------
-- 2. Contrainte d'exclusion anti-chevauchement GiST (RG5)
--    Deux réservations ACCEPTEE sur la même salle ne peuvent jamais se chevaucher.
--    Note : tsrange(debut, fin) utilise la borne par défaut '[)' (début inclus, fin exclue),
--           ce qui autorise deux réservations consécutives (ex. 10h-12h puis 12h-14h).
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint c
        JOIN pg_class t ON t.oid = c.conrelid
        JOIN pg_namespace n ON n.oid = t.relnamespace
        WHERE c.conname = 'ex_no_overlap'
          AND t.relname = 'reservation'
          AND n.nspname = 'public'
    ) THEN
        ALTER TABLE reservation
            ADD CONSTRAINT ex_no_overlap
            EXCLUDE USING gist (
                id_salle WITH =,
                tsrange(debut, fin) WITH &&
            )
            WHERE (statut = 'ACCEPTEE');
    END IF;
END
$$;

-- -----------------------------------------------------------------------------
-- 3. Index de performance
-- -----------------------------------------------------------------------------

CREATE INDEX IF NOT EXISTS idx_salle_batiment
    ON salle (id_batiment);

CREATE INDEX IF NOT EXISTS idx_indisponibilite_salle_periode
    ON indisponibilite_salle (id_salle, debut, fin);

CREATE INDEX IF NOT EXISTS idx_indisponibilite_salle_gist
    ON indisponibilite_salle USING gist (id_salle, tsrange(debut, fin));

CREATE INDEX IF NOT EXISTS idx_reservation_salle_debut
    ON reservation (id_salle, debut);

CREATE INDEX IF NOT EXISTS idx_reservation_activite
    ON reservation (id_activite);

-- Index partiel dédié à la file des réservations en attente de traitement
CREATE INDEX IF NOT EXISTS idx_reservation_en_attente
    ON reservation (debut, id_salle)
    WHERE statut = 'EN_ATTENTE';

-- -----------------------------------------------------------------------------
-- 3b. Déclencheurs d'intégrité RG4 côté PostgreSQL (inviolables même via psql/Adminer)
--     - trg_salle_update_guard : interdit le passage en MAINTENANCE ou la réduction
--       de capacité si des réservations ACCEPTEE futures sont impactées (SQLSTATE 23P01).
--     - trg_indisponibilite_no_overlap : interdit une indisponibilité chevauchant
--       une réservation ACCEPTEE existante (SQLSTATE 23P01).
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_trg_salle_update_guard()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_nb_impactees INT;
    v_max_part     INT;
BEGIN
    IF NEW.etat = 'MAINTENANCE' AND OLD.etat <> 'MAINTENANCE' THEN
        SELECT COUNT(*)::INT
        INTO v_nb_impactees
        FROM reservation r
        WHERE r.id_salle = NEW.id_salle
          AND r.statut = 'ACCEPTEE'
          AND r.fin > (now() AT TIME ZONE 'UTC');

        IF v_nb_impactees > 0 THEN
            RAISE EXCEPTION 'Impossible de passer "%" en MAINTENANCE : % réservation(s) ACCEPTEE à venir existent (RG4).',
                NEW.nom, v_nb_impactees
                USING ERRCODE = '23P01';
        END IF;
    END IF;

    IF NEW.capacite < OLD.capacite THEN
        SELECT COUNT(*)::INT, MAX(a.nb_participants_prevus)
        INTO v_nb_impactees, v_max_part
        FROM reservation r
        JOIN activite a ON a.id_activite = r.id_activite
        WHERE r.id_salle = NEW.id_salle
          AND r.statut = 'ACCEPTEE'
          AND r.fin > (now() AT TIME ZONE 'UTC')
          AND a.nb_participants_prevus > NEW.capacite;

        IF v_nb_impactees > 0 THEN
            RAISE EXCEPTION 'Réduction de capacité impossible (% places) pour "%" : % réservation(s) ACCEPTEE à venir prévoient jusqu''à % participant(s) (RG4).',
                NEW.capacite, NEW.nom, v_nb_impactees, v_max_part
                USING ERRCODE = '23P01';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_salle_update_guard ON salle;
CREATE TRIGGER trg_salle_update_guard
    BEFORE UPDATE OF etat, capacite ON salle
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_salle_update_guard();

CREATE OR REPLACE FUNCTION fn_trg_indisponibilite_no_overlap()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_nb_conflits INT;
    v_salle_nom   VARCHAR(80);
BEGIN
    -- Verrouiller la salle pour sérialiser avec sp_traiter_reservation
    SELECT nom INTO v_salle_nom
    FROM salle
    WHERE id_salle = NEW.id_salle
    FOR UPDATE;

    SELECT COUNT(*)::INT
    INTO v_nb_conflits
    FROM reservation r
    WHERE r.id_salle = NEW.id_salle
      AND r.statut = 'ACCEPTEE'
      AND tsrange(r.debut, r.fin) && tsrange(NEW.debut, NEW.fin);

    IF v_nb_conflits > 0 THEN
        RAISE EXCEPTION 'Indisponibilité refusée sur "%" : % réservation(s) ACCEPTEE chevauchent ce créneau (RG4).',
            COALESCE(v_salle_nom, NEW.id_salle::TEXT), v_nb_conflits
            USING ERRCODE = '23P01';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_indisponibilite_no_overlap ON indisponibilite_salle;
CREATE TRIGGER trg_indisponibilite_no_overlap
    BEFORE INSERT OR UPDATE ON indisponibilite_salle
    FOR EACH ROW
    EXECUTE FUNCTION fn_trg_indisponibilite_no_overlap();

-- -----------------------------------------------------------------------------
-- 4. Fonction : fn_salles_libres(debut, fin, capacite_min)
--    Retourne les salles DISPONIBLE, de capacité >= capacite_min, sans
--    indisponibilité ni réservation ACCEPTEE chevauchant [p_debut, p_fin).
-- -----------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION fn_salles_libres(
    p_debut        TIMESTAMP,
    p_fin          TIMESTAMP,
    p_capacite_min INT DEFAULT 1
)
RETURNS TABLE (
    id_salle     INT,
    nom          VARCHAR(80),
    id_batiment  INT,
    batiment_nom VARCHAR(100),
    capacite     INT,
    equipements  JSONB,
    etat         VARCHAR(20)
)
LANGUAGE plpgsql
STABLE
AS $$
BEGIN
    IF p_debut IS NULL OR p_fin IS NULL OR p_fin <= p_debut THEN
        RAISE EXCEPTION 'Créneau invalide : la date de fin doit être strictement postérieure à la date de début.'
            USING ERRCODE = '22023';
    END IF;

    IF p_capacite_min IS NULL OR p_capacite_min < 1 THEN
        RAISE EXCEPTION 'La capacité minimale doit être un entier strictement positif.'
            USING ERRCODE = '22023';
    END IF;

    RETURN QUERY
    SELECT
        s.id_salle,
        s.nom,
        b.id_batiment,
        b.nom AS batiment_nom,
        s.capacite,
        s.equipements,
        s.etat
    FROM salle s
    JOIN batiment b ON b.id_batiment = s.id_batiment
    WHERE s.etat = 'DISPONIBLE'
      AND s.capacite >= p_capacite_min
      AND NOT EXISTS (
          SELECT 1
          FROM indisponibilite_salle i
          WHERE i.id_salle = s.id_salle
            AND tsrange(i.debut, i.fin) && tsrange(p_debut, p_fin)
      )
      AND NOT EXISTS (
          SELECT 1
          FROM reservation r
          WHERE r.id_salle = s.id_salle
            AND r.statut = 'ACCEPTEE'
            AND tsrange(r.debut, r.fin) && tsrange(p_debut, p_fin)
      )
    ORDER BY s.capacite ASC, b.nom ASC, s.nom ASC;
END;
$$;

-- -----------------------------------------------------------------------------
-- 5. Procédure : sp_demander_reservation
--    Vérifie :
--      - validité du créneau (fin > debut)
--      - existence de l'activité et de la salle
--      - salle en état DISPONIBLE (RG4)
--      - capacité salle >= nb_participants_prevus (RG4)
--      - absence d'indisponibilité sur le créneau (RG4)
--      - absence de chevauchement avec une réservation ACCEPTEE (RG5)
--    Puis insère la demande au statut EN_ATTENTE.
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_demander_reservation(
    IN  p_id_activite    INT,
    IN  p_id_salle       INT,
    IN  p_debut          TIMESTAMP,
    IN  p_fin            TIMESTAMP,
    IN  p_demande_par    INT,
    OUT p_id_reservation INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_salle          salle%ROWTYPE;
    v_participants   INT;
    v_activite_etat  VARCHAR(30);
    v_activite_tit   VARCHAR(200);
    v_conflit_indisp VARCHAR(150);
    v_conflit_res_id INT;
BEGIN
    IF p_debut IS NULL OR p_fin IS NULL OR p_fin <= p_debut THEN
        RAISE EXCEPTION 'Créneau invalide : la date de fin doit être strictement postérieure à la date de début.'
            USING ERRCODE = '22023';
    END IF;

    -- Vérifier que le demandeur existe et est actif
    PERFORM 1
    FROM utilisateur u
    WHERE u.id_utilisateur = p_demande_par
      AND u.actif = true;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Utilisateur demandeur introuvable ou inactif : %', p_demande_par
            USING ERRCODE = 'P0002';
    END IF;

    -- Vérifier l'existence de l'activité et son nombre de participants prévus
    SELECT a.nb_participants_prevus, a.etat, a.titre
    INTO v_participants, v_activite_etat, v_activite_tit
    FROM activite a
    WHERE a.id_activite = p_id_activite;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Activité introuvable : %', p_id_activite
            USING ERRCODE = 'P0002';
    END IF;

    IF v_activite_etat IN ('ANNULEE', 'REFUSEE', 'CLOTUREE', 'ARCHIVEE') THEN
        RAISE EXCEPTION 'Impossible de réserver une salle pour une activité à l''état %.', v_activite_etat
            USING ERRCODE = '23514';
    END IF;

    -- Verrouiller la ligne salle pour sérialiser les vérifications concurrentes
    SELECT *
    INTO v_salle
    FROM salle
    WHERE id_salle = p_id_salle
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Salle introuvable : %', p_id_salle
            USING ERRCODE = 'P0002';
    END IF;

    -- RG4 : état de la salle
    IF v_salle.etat <> 'DISPONIBLE' THEN
        RAISE EXCEPTION 'La salle "%" est actuellement indisponible (état : %).', v_salle.nom, v_salle.etat
            USING ERRCODE = '23514';
    END IF;

    -- RG4 : capacité suffisante
    IF v_salle.capacite < v_participants THEN
        RAISE EXCEPTION 'Capacité insuffisante : la salle "%" offre % place(s), mais % participant(s) sont prévus (RG4).',
            v_salle.nom, v_salle.capacite, v_participants
            USING ERRCODE = '23514';
    END IF;

    -- RG4 : indisponibilité planifiée (travaux, examens...)
    SELECT i.motif
    INTO v_conflit_indisp
    FROM indisponibilite_salle i
    WHERE i.id_salle = p_id_salle
      AND tsrange(i.debut, i.fin) && tsrange(p_debut, p_fin)
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'La salle "%" est indisponible sur ce créneau (motif : %).', v_salle.nom, v_conflit_indisp
            USING ERRCODE = '23P01';
    END IF;

    -- RG5 : chevauchement avec une réservation déjà acceptée
    SELECT r.id_reservation
    INTO v_conflit_res_id
    FROM reservation r
    WHERE r.id_salle = p_id_salle
      AND r.statut = 'ACCEPTEE'
      AND tsrange(r.debut, r.fin) && tsrange(p_debut, p_fin)
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'Conflit horaire : la salle "%" est déjà réservée sur ce créneau (réservation #%).',
            v_salle.nom, v_conflit_res_id
            USING ERRCODE = '23P01';
    END IF;

    INSERT INTO reservation (
        id_salle, id_activite, debut, fin, statut, demande_par
    ) VALUES (
        p_id_salle, p_id_activite, p_debut, p_fin, 'EN_ATTENTE', p_demande_par
    )
    RETURNING id_reservation INTO p_id_reservation;

    -- Notifier les gestionnaires de salles (ADMINISTRATION)
    IF to_regclass('public.notification') IS NOT NULL THEN
        INSERT INTO notification (id_utilisateur, titre, message, lien)
        SELECT u.id_utilisateur,
               'Nouvelle demande de réservation',
               format(
                   'La salle "%s" a été demandée pour "%s" (%s → %s).',
                   v_salle.nom,
                   COALESCE(v_activite_tit, 'activité #' || p_id_activite),
                   to_char(p_debut, 'YYYY-MM-DD HH24:MI'),
                   to_char(p_fin, 'YYYY-MM-DD HH24:MI')
               ),
               '/reservations'
        FROM utilisateur u
        JOIN role r ON r.id_role = u.id_role
        WHERE r.code = 'ADMINISTRATION'
          AND u.actif = true
          AND u.id_utilisateur <> p_demande_par;
    END IF;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6. Procédure : sp_traiter_reservation
--    Accepte ou refuse une demande EN_ATTENTE.
--    Concurrence :
--      - Appelée idéalement dans une transaction SERIALIZABLE (cf. API / protocole)
--      - Verrouille également la ligne salle (FOR UPDATE) et la ligne réservation
--        (FOR UPDATE) pour empêcher deux acceptations simultanées.
--      - La contrainte GiST ex_no_overlap garantit en dernier rempart l'invariant RG5
--        (lève SQLSTATE 23P01 -> HTTP 409 Conflict).
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_traiter_reservation(
    IN p_id_reservation INT,
    IN p_accepter       BOOLEAN,
    IN p_traite_par     INT DEFAULT NULL,
    IN p_motif          TEXT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_res          reservation%ROWTYPE;
    v_salle        salle%ROWTYPE;
    v_participants INT;
    v_activite_tit VARCHAR(200);
    v_indisp_motif VARCHAR(150);
    v_now          TIMESTAMP := (now() AT TIME ZONE 'UTC');
BEGIN
    IF p_accepter IS NULL THEN
        RAISE EXCEPTION 'Le paramètre p_accepter ne peut pas être NULL.'
            USING ERRCODE = '22023';
    END IF;

    IF p_traite_par IS NOT NULL THEN
        PERFORM 1 FROM utilisateur WHERE id_utilisateur = p_traite_par AND actif = true;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Utilisateur traitant introuvable ou inactif : %', p_traite_par
                USING ERRCODE = 'P0002';
        END IF;
    END IF;

    -- 1. Verrouiller la réservation
    SELECT *
    INTO v_res
    FROM reservation
    WHERE id_reservation = p_id_reservation
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Réservation introuvable : %', p_id_reservation
            USING ERRCODE = 'P0002';
    END IF;

    IF v_res.statut <> 'EN_ATTENTE' THEN
        RAISE EXCEPTION 'La réservation #% ne peut plus être traitée (statut actuel : %).',
            p_id_reservation, v_res.statut
            USING ERRCODE = '23514';
    END IF;

    -- Récupérer le titre de l'activité pour la notification éventuelle
    SELECT a.nb_participants_prevus, a.titre
    INTO v_participants, v_activite_tit
    FROM activite a
    WHERE a.id_activite = v_res.id_activite;

    IF NOT p_accepter THEN
        -- Cas REFUS
        UPDATE reservation
        SET statut      = 'REFUSEE',
            motif_refus = NULLIF(btrim(COALESCE(p_motif, '')), ''),
            traite_par  = p_traite_par,
            traite_le   = v_now
        WHERE id_reservation = p_id_reservation;

        IF to_regclass('public.notification') IS NOT NULL THEN
            INSERT INTO notification (id_utilisateur, titre, message, lien)
            VALUES (
                v_res.demande_par,
                'Réservation refusée',
                format(
                    'Votre demande de réservation #%s pour "%s" a été refusée.%s',
                    p_id_reservation,
                    COALESCE(v_activite_tit, 'activité #' || v_res.id_activite),
                    CASE
                        WHEN NULLIF(btrim(COALESCE(p_motif, '')), '') IS NOT NULL
                        THEN ' Motif : ' || btrim(p_motif)
                        ELSE ''
                    END
                ),
                '/reservations'
            );
        END IF;

        RETURN;
    END IF;

    -- 2. Cas ACCEPTATION : verrouiller la ligne salle (séquencement des courses)
    SELECT *
    INTO v_salle
    FROM salle
    WHERE id_salle = v_res.id_salle
    FOR UPDATE;

    IF v_salle.etat <> 'DISPONIBLE' THEN
        RAISE EXCEPTION 'Acceptation impossible : la salle "%" est en état %.',
            v_salle.nom, v_salle.etat
            USING ERRCODE = '23514';
    END IF;

    IF v_salle.capacite < v_participants THEN
        RAISE EXCEPTION 'Acceptation impossible : capacité insuffisante (% place(s) < % participant(s) prévus, RG4).',
            v_salle.capacite, v_participants
            USING ERRCODE = '23514';
    END IF;

    SELECT i.motif
    INTO v_indisp_motif
    FROM indisponibilite_salle i
    WHERE i.id_salle = v_res.id_salle
      AND tsrange(i.debut, i.fin) && tsrange(v_res.debut, v_res.fin)
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'Acceptation impossible : la salle "%" est indisponible sur ce créneau (motif : %).',
            v_salle.nom, v_indisp_motif
            USING ERRCODE = '23P01';
    END IF;

    -- La contrainte ex_no_overlap (GiST) rejette automatiquement tout chevauchement (SQLSTATE 23P01)
    UPDATE reservation
    SET statut      = 'ACCEPTEE',
        motif_refus = NULL,
        traite_par  = p_traite_par,
        traite_le   = v_now
    WHERE id_reservation = p_id_reservation;

    IF to_regclass('public.notification') IS NOT NULL THEN
        INSERT INTO notification (id_utilisateur, titre, message, lien)
        VALUES (
            v_res.demande_par,
            'Réservation acceptée',
            format(
                'Votre réservation #%s pour "%s" dans la salle "%s" (%s → %s) a été acceptée.',
                p_id_reservation,
                COALESCE(v_activite_tit, 'activité #' || v_res.id_activite),
                v_salle.nom,
                to_char(v_res.debut, 'YYYY-MM-DD HH24:MI'),
                to_char(v_res.fin, 'YYYY-MM-DD HH24:MI')
            ),
            '/reservations'
        );
    END IF;
EXCEPTION
    WHEN exclusion_violation THEN
        RAISE EXCEPTION 'Conflit de réservation : la salle "%" est déjà réservée sur le créneau % → % (RG5).',
            COALESCE(v_salle.nom, p_id_reservation::TEXT),
            to_char(v_res.debut, 'YYYY-MM-DD HH24:MI'),
            to_char(v_res.fin, 'YYYY-MM-DD HH24:MI')
            USING ERRCODE = '23P01';
END;
$$;

-- -----------------------------------------------------------------------------
-- 7. Procédure : sp_annuler_reservation
--    Libère une réservation EN_ATTENTE ou ACCEPTEE.
-- -----------------------------------------------------------------------------

CREATE OR REPLACE PROCEDURE sp_annuler_reservation(
    IN p_id_reservation INT,
    IN p_acteur         INT DEFAULT NULL,
    IN p_motif          TEXT DEFAULT NULL
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_res reservation%ROWTYPE;
BEGIN
    SELECT *
    INTO v_res
    FROM reservation
    WHERE id_reservation = p_id_reservation
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Réservation introuvable : %', p_id_reservation
            USING ERRCODE = 'P0002';
    END IF;

    IF v_res.statut NOT IN ('EN_ATTENTE', 'ACCEPTEE') THEN
        RAISE EXCEPTION 'Impossible d''annuler une réservation déjà au statut %.', v_res.statut
            USING ERRCODE = '23514';
    END IF;

    UPDATE reservation
    SET statut      = 'ANNULEE',
        motif_refus = COALESCE(NULLIF(btrim(COALESCE(p_motif, '')), ''), motif_refus),
        traite_par  = COALESCE(p_acteur, traite_par),
        traite_le   = (now() AT TIME ZONE 'UTC')
    WHERE id_reservation = p_id_reservation;
END;
$$;

-- -----------------------------------------------------------------------------
-- 8. Vues : v_planning_salle et v_taux_occupation_salle
-- -----------------------------------------------------------------------------

CREATE OR REPLACE VIEW v_planning_salle AS
SELECT
    'RESERVATION'::VARCHAR(20) AS type_evenement,
    r.id_reservation           AS id_reference,
    s.id_salle,
    s.nom                      AS salle_nom,
    b.id_batiment,
    b.nom                      AS batiment_nom,
    s.capacite,
    r.id_activite,
    a.titre                    AS activite_titre,
    c.id_club,
    c.nom                      AS club_nom,
    r.debut,
    r.fin,
    r.statut,
    r.motif_refus              AS motif,
    r.demande_par,
    r.traite_par,
    r.traite_le
FROM reservation r
JOIN salle s ON s.id_salle = r.id_salle
JOIN batiment b ON b.id_batiment = s.id_batiment
JOIN activite a ON a.id_activite = r.id_activite
JOIN club c ON c.id_club = a.id_club
WHERE r.statut IN ('EN_ATTENTE', 'ACCEPTEE')

UNION ALL

SELECT
    'INDISPONIBILITE'::VARCHAR(20) AS type_evenement,
    i.id_indisponibilite           AS id_reference,
    s.id_salle,
    s.nom                          AS salle_nom,
    b.id_batiment,
    b.nom                          AS batiment_nom,
    s.capacite,
    NULL::INT                      AS id_activite,
    i.motif                        AS activite_titre,
    NULL::INT                      AS id_club,
    NULL::VARCHAR(120)             AS club_nom,
    i.debut,
    i.fin,
    'INDISPONIBLE'::VARCHAR(20)    AS statut,
    i.motif,
    NULL::INT                      AS demande_par,
    NULL::INT                      AS traite_par,
    NULL::TIMESTAMP                AS traite_le
FROM indisponibilite_salle i
JOIN salle s ON s.id_salle = i.id_salle
JOIN batiment b ON b.id_batiment = s.id_batiment;

-- Base ouvrable par défaut : 22 jours ouvrés × 10 h (08:00-18:00) = 220 h / mois
CREATE OR REPLACE VIEW v_taux_occupation_salle AS
WITH reservation_par_mois AS (
    SELECT
        r.id_salle,
        date_trunc('month', gs.mois)::DATE AS mois,
        SUM(
            GREATEST(
                0,
                EXTRACT(EPOCH FROM (
                    LEAST(r.fin, gs.mois + INTERVAL '1 month')
                    - GREATEST(r.debut, gs.mois)
                )) / 3600.0
            )
        ) AS heures_reservees,
        COUNT(*) AS nb_reservations
    FROM reservation r
    CROSS JOIN LATERAL generate_series(
        date_trunc('month', r.debut),
        date_trunc('month', r.fin - INTERVAL '1 second'),
        INTERVAL '1 month'
    ) AS gs(mois)
    WHERE r.statut = 'ACCEPTEE'
    GROUP BY r.id_salle, date_trunc('month', gs.mois)::DATE
)
SELECT
    s.id_salle,
    s.nom                                                               AS salle_nom,
    b.id_batiment,
    b.nom                                                               AS batiment_nom,
    s.capacite,
    s.etat,
    rpm.mois,
    COALESCE(rpm.nb_reservations, 0)::INT                               AS nb_reservations,
    ROUND(COALESCE(rpm.heures_reservees, 0)::NUMERIC, 2)                AS heures_reservees,
    220.00::NUMERIC(6, 2)                                               AS heures_ouvrables,
    ROUND((COALESCE(rpm.heures_reservees, 0) / 220.0 * 100.0)::NUMERIC, 2) AS taux_occupation_pct
FROM salle s
JOIN batiment b ON b.id_batiment = s.id_batiment
LEFT JOIN reservation_par_mois rpm ON rpm.id_salle = s.id_salle
ORDER BY rpm.mois DESC NULLS LAST, taux_occupation_pct DESC, s.nom ASC;

-- Fonction paramétrée : retourne TOUTES les salles pour un mois donné (0.00% si aucune réservation)
CREATE OR REPLACE FUNCTION fn_taux_occupation_mois(
    p_mois DATE DEFAULT date_trunc('month', now() AT TIME ZONE 'UTC')::DATE
)
RETURNS TABLE (
    id_salle            INT,
    salle_nom           VARCHAR(80),
    id_batiment         INT,
    batiment_nom        VARCHAR(100),
    capacite            INT,
    etat                VARCHAR(20),
    mois                DATE,
    nb_reservations     INT,
    heures_reservees    NUMERIC(10, 2),
    heures_ouvrables    NUMERIC(6, 2),
    taux_occupation_pct NUMERIC(6, 2)
)
LANGUAGE sql
STABLE
AS $$
    WITH borne AS (
        SELECT
            date_trunc('month', p_mois)::TIMESTAMP AS debut_mois,
            (date_trunc('month', p_mois) + INTERVAL '1 month')::TIMESTAMP AS fin_mois
    ),
    occ AS (
        SELECT
            r.id_salle,
            COUNT(*)::INT AS nb_reservations,
            SUM(
                GREATEST(
                    0,
                    EXTRACT(EPOCH FROM (
                        LEAST(r.fin, b.fin_mois) - GREATEST(r.debut, b.debut_mois)
                    )) / 3600.0
                )
            ) AS heures_reservees
        FROM reservation r
        CROSS JOIN borne b
        WHERE r.statut = 'ACCEPTEE'
          AND r.debut < b.fin_mois
          AND r.fin > b.debut_mois
        GROUP BY r.id_salle
    )
    SELECT
        s.id_salle,
        s.nom                                                               AS salle_nom,
        bt.id_batiment,
        bt.nom                                                              AS batiment_nom,
        s.capacite,
        s.etat,
        date_trunc('month', p_mois)::DATE                                   AS mois,
        COALESCE(o.nb_reservations, 0)::INT                                 AS nb_reservations,
        ROUND(COALESCE(o.heures_reservees, 0)::NUMERIC, 2)::NUMERIC(10, 2)  AS heures_reservees,
        220.00::NUMERIC(6, 2)                                               AS heures_ouvrables,
        ROUND((COALESCE(o.heures_reservees, 0) / 220.0 * 100.0)::NUMERIC, 2)::NUMERIC(6, 2) AS taux_occupation_pct
    FROM salle s
    JOIN batiment bt ON bt.id_batiment = s.id_batiment
    LEFT JOIN occ o ON o.id_salle = s.id_salle
    ORDER BY bt.nom ASC, s.nom ASC;
$$;

-- -----------------------------------------------------------------------------
-- 9. Privilèges PostgreSQL (si les rôles P1 existent)
-- -----------------------------------------------------------------------------

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT EXECUTE ON FUNCTION fn_salles_libres(TIMESTAMP, TIMESTAMP, INT) TO app_rw;
        GRANT EXECUTE ON FUNCTION fn_taux_occupation_mois(DATE) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_demander_reservation(INT, INT, TIMESTAMP, TIMESTAMP, INT, INT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_traiter_reservation(INT, BOOLEAN, INT, TEXT) TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_annuler_reservation(INT, INT, TEXT) TO app_rw;
        GRANT SELECT ON v_planning_salle, v_taux_occupation_salle TO app_rw;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT EXECUTE ON FUNCTION fn_salles_libres(TIMESTAMP, TIMESTAMP, INT) TO app_ro;
        GRANT EXECUTE ON FUNCTION fn_taux_occupation_mois(DATE) TO app_ro;
        GRANT SELECT ON v_planning_salle, v_taux_occupation_salle TO app_ro;
    END IF;

    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT EXECUTE ON FUNCTION fn_salles_libres(TIMESTAMP, TIMESTAMP, INT) TO app_admin;
        GRANT EXECUTE ON FUNCTION fn_taux_occupation_mois(DATE) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_demander_reservation(INT, INT, TIMESTAMP, TIMESTAMP, INT, INT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_traiter_reservation(INT, BOOLEAN, INT, TEXT) TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_annuler_reservation(INT, INT, TEXT) TO app_admin;
        GRANT SELECT ON v_planning_salle, v_taux_occupation_salle TO app_admin;
    END IF;
END
$$;
