-- P3 : données de bureaux sur trois années universitaires (clubs P2 + repli si base vide).
-- Rejouable (idempotent).
DO $$
DECLARE
    v_club         RECORD;
    v_members      INT[];
    v_mandat_id    INT;
    v_president_id INT;
    v_vp_id        INT;
    v_sec_id       INT;
    v_tres_id      INT;
    v_annee_base   INT := extract(year FROM current_date)::INT
        - CASE WHEN extract(month FROM current_date) < 9 THEN 1 ELSE 0 END;
    v_an           INT;
    v_club_count   INT;
    v_fb_club      INT;
    v_fb_e1        INT;
    v_fb_e2        INT;
BEGIN
    SELECT id_poste INTO v_president_id FROM poste WHERE libelle = 'Président';
    SELECT id_poste INTO v_vp_id        FROM poste WHERE libelle = 'Vice-président';
    SELECT id_poste INTO v_sec_id       FROM poste WHERE libelle = 'Secrétaire général';
    SELECT id_poste INTO v_tres_id      FROM poste WHERE libelle = 'Trésorier';

    SELECT COUNT(*) INTO v_club_count FROM club WHERE etat = 'ACTIF';

    -- Repli minimal uniquement si aucun club P2 n'est encore chargé
    IF v_club_count = 0 THEN
        INSERT INTO club (nom, sigle, domaine) VALUES ('Club exemple P3', 'P3-EX', 'Technique')
        ON CONFLICT (nom) DO NOTHING;
        SELECT id_club INTO v_fb_club FROM club WHERE nom = 'Club exemple P3';

        INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email) VALUES
            ('P3-EX-001', 'Exemple', 'Alex', 'Informatique', 3, 'p3.alex@example.invalid'),
            ('P3-EX-002', 'Exemple', 'Sam',  'Informatique', 3, 'p3.sam@example.invalid')
        ON CONFLICT (cne_massar) DO NOTHING;
        SELECT id_etudiant INTO v_fb_e1 FROM etudiant WHERE cne_massar = 'P3-EX-001';
        SELECT id_etudiant INTO v_fb_e2 FROM etudiant WHERE cne_massar = 'P3-EX-002';

        INSERT INTO adhesion (id_etudiant, id_club, date_debut)
        VALUES (v_fb_e1, v_fb_club, make_date(v_annee_base - 2, 9, 1)),
               (v_fb_e2, v_fb_club, make_date(v_annee_base - 2, 9, 1))
        ON CONFLICT (id_etudiant, id_club, date_debut) DO NOTHING;
    END IF;

    FOR v_club IN
        SELECT id_club FROM club WHERE etat = 'ACTIF' ORDER BY id_club LIMIT 8
    LOOP
        SELECT array_agg(a.id_etudiant ORDER BY
            CASE WHEN lower(a.fonction) LIKE 'président%' THEN 0 ELSE 1 END,
            a.id_adhesion
        )
        INTO v_members
        FROM adhesion a
        JOIN etudiant e ON e.id_etudiant = a.id_etudiant AND e.actif
        WHERE a.id_club = v_club.id_club
          AND a.date_fin IS NULL;

        IF v_members IS NULL OR array_length(v_members, 1) < 2 THEN
            CONTINUE;
        END IF;

        -- S'assurer que les adhésions actives couvrent l'historique de 3 ans pour la contrainte de mandat
        UPDATE adhesion
        SET date_debut = LEAST(date_debut, make_date(v_annee_base - 2, 9, 1))
        WHERE id_club = v_club.id_club
          AND id_etudiant = ANY(v_members[1:LEAST(4, array_length(v_members, 1))])
          AND date_fin IS NULL
          AND date_debut > make_date(v_annee_base - 2, 9, 1)
          AND NOT EXISTS (
              SELECT 1 FROM adhesion a2
              WHERE a2.id_etudiant = adhesion.id_etudiant
                AND a2.id_club = adhesion.id_club
                AND a2.date_debut = make_date(v_annee_base - 2, 9, 1)
          );

        FOR v_an IN (v_annee_base - 2)..v_annee_base LOOP
            SELECT id_mandat INTO v_mandat_id FROM mandat
            WHERE id_club = v_club.id_club AND date_debut = make_date(v_an, 9, 1)
            ORDER BY id_mandat LIMIT 1;

            IF v_mandat_id IS NULL THEN
                INSERT INTO mandat (id_club, annee_univ, date_debut, date_fin, etat)
                VALUES (
                    v_club.id_club,
                    v_an::text || '-' || (v_an + 1)::text,
                    make_date(v_an, 9, 1),
                    make_date(v_an + 1, 8, 31),
                    CASE WHEN v_an = v_annee_base THEN 'EN_COURS' ELSE 'TERMINE' END
                )
                ON CONFLICT DO NOTHING
                RETURNING id_mandat INTO v_mandat_id;
            END IF;

            IF v_mandat_id IS NULL THEN
                CONTINUE;
            END IF;

            IF v_an < v_annee_base THEN
                UPDATE mandat SET etat = 'TERMINE' WHERE id_mandat = v_mandat_id AND etat = 'EN_COURS';
            END IF;

            -- Affecter jusqu'à 4 titulaires distincts selon la disponibilité
            IF v_president_id IS NOT NULL AND array_length(v_members, 1) >= 1 THEN
                INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
                VALUES (v_mandat_id, v_president_id, v_members[1])
                ON CONFLICT DO NOTHING;
            END IF;
            IF v_sec_id IS NOT NULL AND array_length(v_members, 1) >= 2 THEN
                INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
                VALUES (v_mandat_id, v_sec_id, v_members[2])
                ON CONFLICT DO NOTHING;
            END IF;
            IF v_vp_id IS NOT NULL AND array_length(v_members, 1) >= 3 THEN
                INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
                VALUES (v_mandat_id, v_vp_id, v_members[3])
                ON CONFLICT DO NOTHING;
            END IF;
            IF v_tres_id IS NOT NULL AND array_length(v_members, 1) >= 4 THEN
                INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
                VALUES (v_mandat_id, v_tres_id, v_members[4])
                ON CONFLICT DO NOTHING;
            END IF;
        END LOOP;
    END LOOP;
END $$;
