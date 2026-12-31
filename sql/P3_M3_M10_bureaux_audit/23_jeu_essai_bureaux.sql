-- P3 : données fictives de bureaux sur trois années universitaires.
-- Rejouable. Les noms et codes sont réservés à ce jeu d'essai.
DO $$
DECLARE
    club_id integer;
    etudiant_1 integer;
    etudiant_2 integer;
    mandat_id integer;
    president_id integer;
    secretaire_id integer;
    annee_base integer := extract(year FROM current_date)::integer
        - CASE WHEN extract(month FROM current_date) < 9 THEN 1 ELSE 0 END;
    an integer;
BEGIN
    INSERT INTO club (nom, sigle, domaine) VALUES ('Club exemple P3', 'P3-EX', 'Technique')
    ON CONFLICT (nom) DO NOTHING;
    SELECT id_club INTO club_id FROM club WHERE nom = 'Club exemple P3';

    INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email) VALUES
        ('P3-EX-001', 'Exemple', 'Alex', 'Informatique', 3, 'p3.alex@example.invalid'),
        ('P3-EX-002', 'Exemple', 'Sam', 'Informatique', 3, 'p3.sam@example.invalid')
    ON CONFLICT (cne_massar) DO NOTHING;
    SELECT id_etudiant INTO etudiant_1 FROM etudiant WHERE cne_massar = 'P3-EX-001';
    SELECT id_etudiant INTO etudiant_2 FROM etudiant WHERE cne_massar = 'P3-EX-002';

    INSERT INTO adhesion (id_etudiant, id_club, date_debut)
    VALUES (etudiant_1, club_id, make_date(annee_base - 2, 9, 1)),
           (etudiant_2, club_id, make_date(annee_base - 2, 9, 1))
    ON CONFLICT (id_etudiant, id_club, date_debut) DO NOTHING;
    SELECT id_poste INTO president_id FROM poste WHERE libelle = 'Président';
    SELECT id_poste INTO secretaire_id FROM poste WHERE libelle = 'Secrétaire général';

    FOR an IN (annee_base - 2)..annee_base LOOP
        SELECT id_mandat INTO mandat_id FROM mandat
        WHERE id_club = club_id AND date_debut = make_date(an, 9, 1)
        ORDER BY id_mandat LIMIT 1;
        IF mandat_id IS NULL THEN
            INSERT INTO mandat (id_club, annee_univ, date_debut, date_fin, etat)
            VALUES (club_id, an::text || '-' || (an + 1)::text, make_date(an, 9, 1),
                    make_date(an + 1, 8, 31), CASE WHEN an = annee_base THEN 'EN_COURS' ELSE 'TERMINE' END)
            RETURNING id_mandat INTO mandat_id;
        END IF;
        IF an < annee_base THEN
            UPDATE mandat SET etat = 'TERMINE' WHERE id_mandat = mandat_id AND etat = 'EN_COURS';
        END IF;
        INSERT INTO bureau_membre (id_mandat, id_poste, id_etudiant)
        SELECT mandat_id, x.id_poste, x.id_etudiant
        FROM (VALUES (president_id, etudiant_1), (secretaire_id, etudiant_2)) AS x(id_poste, id_etudiant)
        WHERE NOT EXISTS (SELECT 1 FROM bureau_membre bm WHERE bm.id_mandat = mandat_id AND bm.id_poste = x.id_poste)
        ON CONFLICT (id_mandat, id_poste) DO NOTHING;
    END LOOP;
END $$;
