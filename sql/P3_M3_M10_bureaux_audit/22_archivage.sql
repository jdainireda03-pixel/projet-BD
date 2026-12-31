-- P3 | M10 : archivage des activités et historique métier
-- L'année désigne l'année civile de date_debut.
CREATE INDEX IF NOT EXISTS idx_activite_etat_date_debut ON activite (etat, date_debut);

CREATE OR REPLACE PROCEDURE sp_archiver_activites(p_annee integer)
LANGUAGE plpgsql AS $$
DECLARE
    a           record;
    v_prev_role text;
BEGIN
    IF p_annee IS NULL OR p_annee < 1 OR p_annee > 9998 THEN
        RAISE EXCEPTION 'Année invalide' USING ERRCODE = '22023';
    END IF;

    v_prev_role := current_setting('app.role', true);
    PERFORM set_config('app.role', 'RVE', true);

    FOR a IN
        SELECT ac.*, c.nom AS club_nom, t.libelle AS type_libelle
        FROM activite ac JOIN club c ON c.id_club = ac.id_club
        JOIN type_activite t ON t.id_type = ac.id_type
        WHERE ac.etat = 'CLOTUREE'
          AND ac.date_debut >= make_date(p_annee, 1, 1)
          AND ac.date_debut < make_date(p_annee + 1, 1, 1)
        ORDER BY ac.id_activite FOR UPDATE OF ac
    LOOP
        INSERT INTO audit.archive_activite
            (id_activite, club_nom, titre, date_debut, date_fin, bilan_resume)
        SELECT a.id_activite, a.club_nom, a.titre, a.date_debut, a.date_fin,
            jsonb_build_object('id_club', a.id_club, 'id_type', a.id_type,
                'type', a.type_libelle, 'nb_participants', coalesce(b.nb_participants_reels, a.nb_participants_prevus),
                'bilan', CASE WHEN b.id_activite IS NULL THEN NULL ELSE to_jsonb(b) END)
        FROM (SELECT 1) AS singleton LEFT JOIN bilan b ON b.id_activite = a.id_activite
        ON CONFLICT (id_activite) DO NOTHING;

        UPDATE activite SET etat = 'ARCHIVEE' WHERE id_activite = a.id_activite;
    END LOOP;

    PERFORM set_config('app.role', COALESCE(v_prev_role, ''), true);
END $$;

-- Les lignes archivées proviennent de la copie figée, même si le club est renommé.
CREATE OR REPLACE VIEW v_historique_activites WITH (security_invoker = true) AS
SELECT a.id_activite, a.id_club, c.nom AS club_nom,
       extract(year FROM a.date_debut)::integer AS annee,
       a.id_type, t.libelle AS type, a.titre, a.date_debut, a.date_fin, a.etat,
       coalesce(b.nb_participants_reels, a.nb_participants_prevus) AS participants
FROM activite a JOIN club c ON c.id_club = a.id_club
JOIN type_activite t ON t.id_type = a.id_type
LEFT JOIN bilan b ON b.id_activite = a.id_activite
WHERE a.etat <> 'ARCHIVEE'
UNION ALL
SELECT ar.id_activite, (ar.bilan_resume->>'id_club')::integer, ar.club_nom,
       extract(year FROM ar.date_debut)::integer,
       (ar.bilan_resume->>'id_type')::integer, ar.bilan_resume->>'type',
       ar.titre, ar.date_debut, ar.date_fin, 'ARCHIVEE'::varchar(20),
       (ar.bilan_resume->>'nb_participants')::integer
FROM audit.archive_activite ar;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        GRANT SELECT ON v_historique_activites TO app_rw;
        GRANT EXECUTE ON PROCEDURE sp_archiver_activites(integer) TO app_rw;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        GRANT SELECT ON v_historique_activites TO app_ro;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_admin') THEN
        GRANT SELECT ON v_historique_activites TO app_admin;
        GRANT EXECUTE ON PROCEDURE sp_archiver_activites(integer) TO app_admin;
    END IF;
END
$$;
