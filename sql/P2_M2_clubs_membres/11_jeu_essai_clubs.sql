-- =============================================================================
-- P2 | Module : M2 - Jeu d'essai
-- Fichier : 11_jeu_essai_clubs.sql
-- Contenu : 10 clubs (8 ACTIF, 1 SUSPENDU, 1 DISSOUS), 120 étudiants,
--           5 marraines/parrains, adhésions (actives et historiques),
--           2 bureaux ADE et parrainages (club ou ADE).
-- Script rejouable : INSERT ... ON CONFLICT / WHERE NOT EXISTS uniquement.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Clubs (10)
-- -----------------------------------------------------------------------------

INSERT INTO club (nom, sigle, domaine, description, date_creation, etat, email_contact) VALUES
('Club Scientifique et Robotique',      'CSR',  'Scientifique',   'Compétitions de robotique, ateliers Arduino et vulgarisation scientifique.', DATE '2015-10-01', 'ACTIF',    'csr@enset.ac.ma'),
('Club Culturel et Artistique',         'CCA',  'Culturel',       'Théâtre, musique, peinture et soirées culturelles.',                          DATE '2016-09-15', 'ACTIF',    'cca@enset.ac.ma'),
('Club Sportif',                        'CS',   'Sportif',        'Football, basket-ball, course et tournois inter-filières.',                   DATE '2014-11-05', 'ACTIF',    'cs@enset.ac.ma'),
('Club de Développement Durable',       'CDD',  'Environnement',  'Sensibilisation écologique, recyclage et jardins pédagogiques.',              DATE '2018-03-12', 'ACTIF',    'cdd@enset.ac.ma'),
('Club Entrepreneuriat',                'CE',   'Entrepreneuriat', 'Hackathons, rencontres avec des startups et concours de projets.',           DATE '2017-10-20', 'ACTIF',    'ce@enset.ac.ma'),
('Club Informatique et Cybersécurité',  'CIC',  'Informatique',   'Développement logiciel, compétitions de programmation et CTF.',               DATE '2019-02-01', 'ACTIF',    'cic@enset.ac.ma'),
('Club Humanitaire et Caritatif',       'CHC',  'Social',         'Collectes solidaires, maraudes et actions caritatives.',                      DATE '2016-12-01', 'ACTIF',    'chc@enset.ac.ma'),
('Club Débat et Éloquence',             'CDE',  'Culturel',       'Concours d''éloquence, débats et conférences.',                               DATE '2020-01-15', 'ACTIF',    'cde@enset.ac.ma'),
('Club Média et Presse Étudiante',      'CMPE', 'Média',          'Journal étudiant, reportages et communication des événements.',               DATE '2017-05-10', 'SUSPENDU', 'cmpe@enset.ac.ma'),
('Club Musique et Théâtre',             'CMT',  'Culturel',       'Ancien club de musique et de théâtre, dissous en 2024.',                      DATE '2013-09-01', 'DISSOUS',  'cmt@enset.ac.ma')
ON CONFLICT DO NOTHING;

-- -----------------------------------------------------------------------------
-- 2. Étudiants (120)
-- -----------------------------------------------------------------------------

INSERT INTO etudiant (cne_massar, nom, prenom, filiere, annee_etude, email, telephone, date_naissance)
SELECT
    'M1600' || lpad(gs::TEXT, 6, '0'),
    (ARRAY['Alaoui','Benali','Chraibi','Daoudi','El Amrani','Fassi','Ghali','Haddad','Idrissi','Jbara',
           'Kabbaj','Lahlou','Mansouri','Naciri','Ouazzani','Rachidi','Saidi','Tazi','Yousfi','Zerouali']
    )[((gs - 1) % 20) + 1],
    (ARRAY['Youssef','Salma','Mehdi','Aya','Omar','Sara','Anas','Nadia','Hamza','Imane',
           'Reda','Kenza','Yassine','Lina','Adam','Nour','Ayoub','Hiba','Ilyas','Rania']
    )[((gs * 3 - 1) % 20) + 1],
    (ARRAY['Génie Informatique','Génie Électrique','Génie Mécanique','Génie Civil','Management Industriel','Génie des Procédés']
    )[((gs - 1) % 6) + 1],
    (ARRAY[1, 2, 3, 5])[((gs - 1) % 4) + 1],
    'etud' || lpad((1000 + gs)::TEXT, 4, '0') || '@enset.ac.ma',
    '06' || lpad((10000000 + gs)::TEXT, 8, '0'),
    DATE '2002-01-01' + ((gs * 37) % 1500)
FROM generate_series(1, 120) AS gs
ON CONFLICT DO NOTHING;

-- -----------------------------------------------------------------------------
-- 3. Adhésions
-- -----------------------------------------------------------------------------

-- 3.1 Adhésion principale de chaque étudiant dans un club ACTIF
--     (gs % 7 = 0 : ancien membre, adhésion clôturée)
INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut, date_fin)
SELECT
    e.id_etudiant,
    c.id_club,
    CASE
        WHEN gs % 15 = 1 THEN 'Président'
        WHEN gs % 15 = 2 THEN 'Vice-président'
        WHEN gs % 15 = 3 THEN 'Trésorier'
        WHEN gs % 15 = 4 THEN 'Secrétaire'
        ELSE 'Membre'
    END,
    CASE WHEN gs % 7 = 0 THEN DATE '2024-10-01' ELSE DATE '2025-10-01' END,
    CASE WHEN gs % 7 = 0 THEN DATE '2025-06-30' ELSE NULL END
FROM generate_series(1, 120) AS gs
JOIN etudiant e ON e.cne_massar = 'M1600' || lpad(gs::TEXT, 6, '0')
JOIN club c ON c.sigle = (ARRAY['CSR','CCA','CS','CDD','CE','CIC','CHC','CDE'])[((gs - 1) % 8) + 1]
ON CONFLICT (id_etudiant, id_club, date_debut) DO NOTHING;

-- 3.2 Adhésion secondaire pour 1 étudiant sur 5 (club différent du principal)
INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut)
SELECT
    e.id_etudiant,
    c.id_club,
    'Membre',
    DATE '2025-11-01'
FROM generate_series(1, 120) AS gs
JOIN etudiant e ON e.cne_massar = 'M1600' || lpad(gs::TEXT, 6, '0')
JOIN club c ON c.sigle = (ARRAY['CSR','CCA','CS','CDD','CE','CIC','CHC','CDE'])[((gs + 2) % 8) + 1]
WHERE gs % 5 = 0
ON CONFLICT (id_etudiant, id_club, date_debut) DO NOTHING;

-- 3.3 Historique dans le club SUSPENDU (adhésions clôturées uniquement)
INSERT INTO adhesion (id_etudiant, id_club, fonction, date_debut, date_fin)
SELECT
    e.id_etudiant,
    c.id_club,
    'Membre',
    DATE '2024-09-15',
    DATE '2025-07-01'
FROM generate_series(1, 120) AS gs
JOIN etudiant e ON e.cne_massar = 'M1600' || lpad(gs::TEXT, 6, '0')
JOIN club c ON c.sigle = 'CMPE'
WHERE gs % 11 = 0
ON CONFLICT (id_etudiant, id_club, date_debut) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 4. ADE (assemblée des étudiants) et ses membres
-- -----------------------------------------------------------------------------

INSERT INTO ade (nom, annee_univ, date_debut, date_fin)
SELECT v.nom, v.annee_univ, v.date_debut, v.date_fin
FROM (VALUES
    ('Bureau ADE ENSET Mohammadia', '2024-2025', DATE '2024-09-01', DATE '2025-08-31'),
    ('Bureau ADE ENSET Mohammadia', '2025-2026', DATE '2025-09-01', DATE '2026-08-31')
) AS v(nom, annee_univ, date_debut, date_fin)
WHERE NOT EXISTS (
    SELECT 1 FROM ade a
    WHERE a.nom = v.nom AND a.annee_univ = v.annee_univ
);

-- 12 membres par ADE (étudiants 1 à 12 pour 2025-2026, 13 à 24 pour 2024-2025)
INSERT INTO ade_membre (id_ade, id_etudiant, fonction, date_debut, date_fin)
SELECT
    a.id_ade,
    e.id_etudiant,
    CASE ord
        WHEN 1 THEN 'Président'
        WHEN 2 THEN 'Vice-président'
        WHEN 3 THEN 'Trésorier'
        WHEN 4 THEN 'Secrétaire'
        ELSE 'Membre'
    END,
    a.date_debut,
    a.date_fin
FROM ade a
JOIN generate_series(1, 12) AS ord ON true
JOIN etudiant e
  ON e.cne_massar = 'M1600' || lpad(
         (CASE WHEN a.annee_univ = '2024-2025' THEN 12 ELSE 0 END + ord)::TEXT, 6, '0')
WHERE a.nom = 'Bureau ADE ENSET Mohammadia'
  AND a.annee_univ IN ('2024-2025', '2025-2026')
ON CONFLICT (id_ade, id_etudiant, date_debut) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 5. Marraines et parrains (5)
-- -----------------------------------------------------------------------------

INSERT INTO parrain (nom, prenom, civilite, fonction, departement, email, telephone) VALUES
('Bennani',    'Salma',  'Mme', 'Directrice des Ressources Humaines', 'TechMaroc',             'salma.bennani@techmaroc.ma',             '0522334455'),
('El Idrissi', 'Karim',  'M.',  'Directeur Général',                  'Banque Atlas',          'karim.elidrissi@banqueatlas.ma',         '0522334456'),
('Chraibi',    'Nadia',  'Mme', 'Responsable RSE',                    'Industrie Mohammadia',  'nadia.chraibi@industrie-mohammedia.ma',  '0523334457'),
('Amrani',     'Youssef','M.',  'Chef de département',                'Cabinet Juris',         'youssef.amrani@cabinet-juris.ma',        '0523334458'),
('Tazi',       'Leila',  'Mme', 'Présidente',                         'Fondation Savoir',      'leila.tazi@fondation-savoir.ma',         '0524334459')
ON CONFLICT (email) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 6. Parrainages : chaque parrainage vise exactement un club OU l'ADE
-- -----------------------------------------------------------------------------

INSERT INTO parrainage (id_parrain, id_club, id_ade, date_debut, date_fin)
SELECT
    p.id_parrain,
    (SELECT id_club FROM club WHERE sigle = v.club_sigle),
    (SELECT id_ade FROM ade
     WHERE nom = 'Bureau ADE ENSET Mohammadia' AND annee_univ = v.ade_annee),
    v.date_debut,
    v.date_fin
FROM (VALUES
    ('salma.bennani@techmaroc.ma',            'CSR',  NULL::TEXT,   DATE '2025-09-01', NULL::DATE),
    ('karim.elidrissi@banqueatlas.ma',        'CIC',  NULL::TEXT,   DATE '2025-09-01', NULL::DATE),
    ('nadia.chraibi@industrie-mohammedia.ma', NULL::TEXT, '2025-2026', DATE '2025-09-01', NULL::DATE),
    ('youssef.amrani@cabinet-juris.ma',       'CE',   NULL::TEXT,   DATE '2025-09-01', NULL::DATE),
    ('leila.tazi@fondation-savoir.ma',        NULL::TEXT, '2024-2025', DATE '2024-09-01', DATE '2025-08-31')
) AS v(email_parrain, club_sigle, ade_annee, date_debut, date_fin)
JOIN parrain p ON p.email = v.email_parrain
WHERE NOT EXISTS (
    SELECT 1 FROM parrainage x
    WHERE x.id_parrain = p.id_parrain
      AND x.date_debut = v.date_debut
);

-- -----------------------------------------------------------------------------
-- 7. Résumé du jeu d'essai
-- -----------------------------------------------------------------------------

SELECT
    (SELECT COUNT(*) FROM club)         AS nb_clubs,
    (SELECT COUNT(*) FROM etudiant)     AS nb_etudiants,
    (SELECT COUNT(*) FROM adhesion)     AS nb_adhesions,
    (SELECT COUNT(*) FROM ade)          AS nb_ade,
    (SELECT COUNT(*) FROM ade_membre)   AS nb_ade_membres,
    (SELECT COUNT(*) FROM parrain)      AS nb_parrains,
    (SELECT COUNT(*) FROM parrainage)   AS nb_parrainages;
