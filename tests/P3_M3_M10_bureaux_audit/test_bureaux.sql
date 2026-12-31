-- Tests d'acceptation P3. Exécuter après 01, 20 et 22. Aucun jeu d'essai n'est conservé.
BEGIN;
DO $$
DECLARE
    suffixe text := md5(clock_timestamp()::text || random()::text);
    c integer;
    e integer;
    autre integer;
    p integer;
    m integer;
    nouveau integer;
    u integer;
    t integer;
    ac integer;
    an integer := extract(year FROM current_date)::integer;
BEGIN
    INSERT INTO club (nom, domaine) VALUES ('Test P3 ' || suffixe, 'Technique') RETURNING id_club INTO c;
    INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
    VALUES ('P3-' || substr(suffixe, 1, 20), 'Test', 'Membre', 'Informatique', 1,
            'p3.' || suffixe || '@example.invalid') RETURNING id_etudiant INTO e;
    INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email)
    VALUES ('Q3-' || substr(suffixe, 1, 20), 'Test', 'Autre', 'Informatique', 1,
            'q3.' || suffixe || '@example.invalid') RETURNING id_etudiant INTO autre;
    INSERT INTO adhesion (id_etudiant, id_club, date_debut) VALUES (e, c, current_date - 20);
    INSERT INTO mandat (id_club, annee_univ, date_debut, date_fin)
    VALUES (c, an::text || '-' || (an + 1)::text, current_date - 10, current_date + 10)
    RETURNING id_mandat INTO m;
    SELECT id_poste INTO p FROM poste WHERE libelle = 'Président';
    IF p IS NULL THEN RAISE EXCEPTION 'Poste Président absent'; END IF;

    BEGIN
        INSERT INTO mandat (id_club, annee_univ, date_debut, date_fin)
        VALUES (c, an::text || '-' || (an + 1)::text, current_date, current_date + 5);
        RAISE EXCEPTION 'Un second mandat chevauchant a été accepté';
    EXCEPTION WHEN exclusion_violation THEN NULL;
    END;
    BEGIN
        INSERT INTO bureau_membre VALUES (m, p, autre);
        RAISE EXCEPTION 'Un non-adhérent a été accepté';
    EXCEPTION WHEN check_violation THEN NULL;
    END;
    INSERT INTO bureau_membre VALUES (m, p, e);
    IF NOT EXISTS (SELECT 1 FROM adhesion WHERE id_club = c AND id_etudiant = e AND fonction = 'Président') THEN
        RAISE EXCEPTION 'La fonction du président n’a pas été mise à jour';
    END IF;
    BEGIN
        INSERT INTO bureau_membre VALUES (m, p, e);
        RAISE EXCEPTION 'Un poste en double a été accepté';
    EXCEPTION WHEN unique_violation THEN NULL;
    END;
    CALL sp_ouvrir_mandat(c, current_date + 1, current_date + 30, nouveau);
    IF nouveau IS NULL OR NOT EXISTS (SELECT 1 FROM mandat WHERE id_mandat = m AND etat = 'TERMINE') THEN
        RAISE EXCEPTION 'Le remplacement du mandat a échoué';
    END IF;

    -- Le schéma exige un utilisateur préexistant pour créer une activité.
    SELECT id_utilisateur INTO u FROM utilisateur ORDER BY id_utilisateur LIMIT 1;
    IF u IS NULL THEN
        RAISE NOTICE 'Test archivage ignoré : aucun utilisateur de référence';
    ELSE
        INSERT INTO type_activite (libelle) VALUES ('Test P3 ' || suffixe) RETURNING id_type INTO t;
        INSERT INTO activite (id_club, id_type, titre, date_debut, date_fin, nb_participants_prevus, etat, cree_par)
        VALUES (c, t, 'Activité P3', make_date(an, 1, 2)::timestamp, make_date(an, 1, 3)::timestamp,
                10, 'CLOTUREE', u) RETURNING id_activite INTO ac;
        CALL sp_archiver_activites(an);
        CALL sp_archiver_activites(an);
        IF (SELECT count(*) FROM audit.archive_activite WHERE id_activite = ac) <> 1
           OR NOT EXISTS (SELECT 1 FROM activite WHERE id_activite = ac AND etat = 'ARCHIVEE')
           OR (SELECT count(*) FROM v_historique_activites WHERE id_activite = ac) <> 1 THEN
            RAISE EXCEPTION 'L’archivage idempotent a échoué';
        END IF;
    END IF;
END $$;
ROLLBACK;
