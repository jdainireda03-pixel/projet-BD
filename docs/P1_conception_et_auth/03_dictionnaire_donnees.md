# Dictionnaire de Données Complet

**Conventions :** `snake_case`, PK `id_<table>`, FK `fk_<table>_<ref>`, Index `idx_<table>_<colonne>`, montants `NUMERIC(10,2)`, dates `TIMESTAMP` (UTC).

---

## Schéma `public` — Module M1 (P1)

### `role`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_role` | `SERIAL` | `PRIMARY KEY` | Identifiant unique du rôle |
| `code` | `VARCHAR(30)` | `UNIQUE NOT NULL`, `CHECK IN ('ADMIN','RVE','ADMINISTRATION','PRESIDENT','BUREAU','ETUDIANT','PARRAIN')` | Code technique du rôle |
| `libelle` | `VARCHAR(100)` | `NOT NULL` | Libellé lisible du rôle |

### `permission`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_permission` | `SERIAL` | `PRIMARY KEY` | Identifiant unique de permission |
| `code` | `VARCHAR(60)` | `UNIQUE NOT NULL` | Code permission (ex. `ACTIVITE_VALIDER`, `SALLE_GERER`) |
| `description` | `TEXT` | | Description de la permission |

### `role_permission`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_role` | `INT` | `FK -> role(id_role) ON DELETE CASCADE` | Rôle associé |
| `id_permission` | `INT` | `FK -> permission(id_permission) ON DELETE CASCADE` | Permission associée |
| *(PK composite)* | | `PRIMARY KEY (id_role, id_permission)` | Unicité rôle/permission |

### `utilisateur`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_utilisateur` | `SERIAL` | `PRIMARY KEY` | Identifiant utilisateur |
| `login` | `VARCHAR(60)` | `UNIQUE NOT NULL` | Identifiant de connexion |
| `mot_de_passe_hash` | `VARCHAR(255)` | `NOT NULL` | Empreinte bcrypt/argon2 (jamais exposée en clair) |
| `email` | `VARCHAR(150)` | `UNIQUE NOT NULL` | Adresse e-mail institutionnelle |
| `id_role` | `INT` | `NOT NULL FK -> role(id_role)` | Rôle attribué |
| `id_etudiant` | `INT` | `NULL FK -> etudiant(id_etudiant)` | Étudiant lié (si applicable) |
| `id_parrain` | `INT` | `NULL FK -> parrain(id_parrain)` | Parrain lié (si applicable) |
| `actif` | `BOOLEAN` | `NOT NULL DEFAULT true` | Statut actif/inactif du compte |
| `derniere_connexion` | `TIMESTAMP` | `NULL` | Date/heure UTC de dernière connexion |
| `tentatives_echec` | `INT` | `NOT NULL DEFAULT 0 CHECK (>= 0)` | Compteur d'échecs successifs |
| `verrouille_jusqua` | `TIMESTAMP` | `NULL` | Date/heure UTC de fin de verrouillage |
| `cree_le` | `TIMESTAMP` | `NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')` | Date de création UTC |

### `session_token` & `reset_token`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_session` / `id_reset` | `SERIAL` | `PRIMARY KEY` | Identifiant du jeton |
| `token_hash` | `VARCHAR(255)` | `UNIQUE NOT NULL` | Empreinte SHA-256 du refresh/reset token |
| `id_utilisateur` | `INT` | `NOT NULL FK -> utilisateur(id_utilisateur) ON DELETE CASCADE` | Utilisateur propriétaire |
| `expire_le` | `TIMESTAMP` | `NOT NULL` | Date d'expiration UTC |
| `utilise` | `BOOLEAN` | `NOT NULL DEFAULT false` | Indique si le jeton a été consommé/révoqué |
| `cree_le` | `TIMESTAMP` | `NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')` | Date de création UTC |

---

## Schéma `public` — Module M2 (P2)

### `etudiant`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_etudiant` | `SERIAL` | `PRIMARY KEY` | Identifiant étudiant |
| `cne_massar` | `VARCHAR(30)` | `UNIQUE NOT NULL` | Code CNE / Massar unique |
| `nom` | `VARCHAR(100)` | `NOT NULL` | Nom de famille |
| `prenom` | `VARCHAR(100)` | `NOT NULL` | Prénom |
| `filiere` | `VARCHAR(100)` | `NOT NULL` | Filière d'ingénierie |
| `annee_etude` | `INT` | `NOT NULL CHECK (annee_etude BETWEEN 1 AND 5)` | Année d'étude (1..5) |
| `email` | `VARCHAR(150)` | `UNIQUE NOT NULL` | E-mail de l'étudiant |
| `telephone` | `VARCHAR(30)` | `NULL` | Numéro de téléphone |
| `photo_path` | `VARCHAR(255)` | `NULL` | Chemin de la photo (trombinoscope) |
| `date_naissance` | `DATE` | `NULL` | Date de naissance |
| `actif` | `BOOLEAN` | `NOT NULL DEFAULT true` | Suppression logique (RG1) |

### `club`
| Colonne | Type | Contraintes | Description |
| :--- | :--- | :--- | :--- |
| `id_club` | `SERIAL` | `PRIMARY KEY` | Identifiant club |
| `nom` | `VARCHAR(120)` | `UNIQUE NOT NULL` | Nom officiel du club |
| `sigle` | `VARCHAR(20)` | `UNIQUE` | Acronyme / sigle |
| `logo_path` | `VARCHAR(255)` | `NULL` | Chemin du logo |
| `domaine` | `VARCHAR(60)` | `NOT NULL` | Domaine (Technique, Culturel, Sportif, Social, etc.) |
| `description` | `TEXT` | `NULL` | Présentation du club |
| `date_creation` | `DATE` | `NULL` | Date de création |
| `etat` | `VARCHAR(20)` | `NOT NULL DEFAULT 'ACTIF' CHECK IN ('ACTIF','SUSPENDU','DISSOUS')` | État du club |
| `email_contact` | `VARCHAR(150)` | `NULL` | E-mail de contact |

### `adhesion`, `ade`, `ade_membre`, `parrain`, `parrainage`
- `adhesion` : `id_adhesion SERIAL PK`, `id_etudiant INT FK`, `id_club INT FK`, `fonction VARCHAR(60)`, `date_debut DATE NOT NULL`, `date_fin DATE NULL`, `CHECK (date_fin IS NULL OR date_fin >= date_debut)`, `UNIQUE (id_etudiant, id_club, date_debut)`.
- `ade` : `id_ade SERIAL PK`, `nom VARCHAR(120) NOT NULL`, `annee_univ VARCHAR(9) NOT NULL`, `date_debut DATE NOT NULL`, `date_fin DATE NOT NULL`.
- `ade_membre` : `id_ade INT FK`, `id_etudiant INT FK`, `fonction VARCHAR(80) NOT NULL`, `date_debut DATE NOT NULL`, `date_fin DATE NULL`, `PK (id_ade, id_etudiant, date_debut)`.
- `parrain` : `id_parrain SERIAL PK`, `nom VARCHAR(100) NOT NULL`, `prenom VARCHAR(100) NOT NULL`, `civilite VARCHAR(10) CHECK IN ('Mme','M.')`, `fonction VARCHAR(100)`, `departement VARCHAR(100)`, `email VARCHAR(150) UNIQUE NOT NULL`, `telephone VARCHAR(30)`, `photo_path VARCHAR(255)`.
- `parrainage` : `id_parrainage SERIAL PK`, `id_parrain INT FK`, `id_club INT FK NULL`, `id_ade INT FK NULL`, `date_debut DATE NOT NULL`, `date_fin DATE NULL`, `CHECK (num_nonnulls(id_club, id_ade) = 1)`.

---

## Schéma `public` & `audit` — Modules M3 & M10 (P3)

- `mandat` : `id_mandat SERIAL PK`, `id_club INT FK`, `annee_univ VARCHAR(9) NOT NULL`, `date_debut DATE NOT NULL`, `date_fin DATE NOT NULL`, `CHECK (date_fin > date_debut)`, `etat VARCHAR(20) CHECK IN ('EN_COURS','TERMINE','ANNULE')`.
- `poste` : `id_poste SERIAL PK`, `libelle VARCHAR(80) UNIQUE NOT NULL`, `ordre INT NOT NULL`, `obligatoire BOOLEAN NOT NULL DEFAULT false`.
- `bureau_membre` : `id_mandat INT FK`, `id_poste INT FK`, `id_etudiant INT FK`, `PK (id_mandat, id_poste)`, `UNIQUE (id_mandat, id_etudiant)`.
- `audit.journal_audit` : `id_audit BIGSERIAL PK`, `table_nom VARCHAR(100) NOT NULL`, `operation VARCHAR(10) CHECK IN ('INSERT','UPDATE','DELETE')`, `cle_ligne TEXT NOT NULL`, `ancienne_valeur JSONB`, `nouvelle_valeur JSONB`, `id_utilisateur INT`, `date_op TIMESTAMP NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')`, `adresse_ip INET`.
- `audit.archive_activite` : `id_archive SERIAL PK`, `id_activite INT UNIQUE NOT NULL`, `club_nom VARCHAR(120) NOT NULL`, `titre VARCHAR(200) NOT NULL`, `date_debut TIMESTAMP NOT NULL`, `date_fin TIMESTAMP NOT NULL`, `bilan_resume JSONB`, `date_archivage TIMESTAMP NOT NULL DEFAULT (now() AT TIME ZONE 'UTC')`.

---

## Schéma `public` — Modules M4 & M7 (P4)

- `type_activite` : `id_type SERIAL PK`, `libelle VARCHAR(60) UNIQUE NOT NULL`.
- `activite` : `id_activite SERIAL PK`, `id_club INT FK NOT NULL`, `id_type INT FK NOT NULL`, `titre VARCHAR(200) NOT NULL`, `description TEXT`, `objectifs TEXT`, `date_debut TIMESTAMP NOT NULL`, `date_fin TIMESTAMP NOT NULL`, `CHECK (date_fin > date_debut)`, `nb_participants_prevus INT NOT NULL CHECK (> 0)`, `budget_prevu NUMERIC(10,2) NOT NULL CHECK (>= 0)`, `etat VARCHAR(20) CHECK IN ('BROUILLON','SOUMISE','EN_EXAMEN','VALIDEE','REFUSEE','REALISEE','CLOTUREE','ANNULEE','ARCHIVEE')`, `cree_par INT FK NOT NULL`, `cree_le TIMESTAMP NOT NULL`, `soumise_le TIMESTAMP`.
- `intervenant` : `id_intervenant SERIAL PK`, `nom VARCHAR(120) NOT NULL`, `qualite VARCHAR(120)`, `organisme VARCHAR(150)`, `contact VARCHAR(150)`.
- `activite_intervenant` : `id_activite INT FK`, `id_intervenant INT FK`, `PK (id_activite, id_intervenant)`.
- `bilan` : `id_activite INT PK/FK`, `nb_participants_reels INT CHECK (>= 0)`, `budget_reel NUMERIC(10,2) CHECK (>= 0)`, `synthese TEXT`, `points_forts TEXT`, `difficultes TEXT`, `prix_obtenus TEXT`, `note_satisfaction NUMERIC(3,1) CHECK (BETWEEN 0 AND 10)`, `saisi_par INT FK NOT NULL`, `saisi_le TIMESTAMP NOT NULL`.
- `presence` : `id_activite INT FK`, `id_etudiant INT FK`, `present BOOLEAN NOT NULL DEFAULT true`, `PK (id_activite, id_etudiant)`.
- `activite_fichier` : `id_fichier SERIAL PK`, `id_activite INT FK`, `type VARCHAR(20) CHECK IN ('PHOTO','FICHE','AUTRE')`, `chemin VARCHAR(255) NOT NULL`.
- `transition_etat` : `etat_source VARCHAR(20)`, `etat_cible VARCHAR(20)`, `role_autorise VARCHAR(30)`, `PK (etat_source, etat_cible, role_autorise)`.

---

## Schéma `public` — Modules M5 & M6 (P5)

- `batiment` : `id_batiment SERIAL PK`, `nom VARCHAR(100) UNIQUE NOT NULL`, `code VARCHAR(20) UNIQUE`.
- `salle` : `id_salle SERIAL PK`, `nom VARCHAR(80) NOT NULL`, `id_batiment INT FK NOT NULL`, `capacite INT NOT NULL CHECK (> 0)`, `equipements JSONB`, `etat VARCHAR(20) CHECK IN ('DISPONIBLE','MAINTENANCE')`, `UNIQUE (id_batiment, nom)`.
- `indisponibilite_salle` : `id_indisponibilite SERIAL PK`, `id_salle INT FK NOT NULL`, `debut TIMESTAMP NOT NULL`, `fin TIMESTAMP NOT NULL`, `CHECK (fin > debut)`, `motif VARCHAR(150) NOT NULL`.
- `reservation` : `id_reservation SERIAL PK`, `id_salle INT FK NOT NULL`, `id_activite INT FK NOT NULL`, `debut TIMESTAMP NOT NULL`, `fin TIMESTAMP NOT NULL`, `CHECK (fin > debut)`, `statut VARCHAR(20) CHECK IN ('EN_ATTENTE','ACCEPTEE','REFUSEE','ANNULEE')`, `motif_refus TEXT`, `demande_par INT FK NOT NULL`, `traite_par INT FK NULL`, `traite_le TIMESTAMP NULL`.
- `validation` : `id_validation SERIAL PK`, `id_activite INT FK NOT NULL`, `id_validateur INT FK NOT NULL`, `decision VARCHAR(20) CHECK IN ('VALIDEE','REFUSEE','MODIFICATION')`, `commentaire TEXT`, `date_decision TIMESTAMP NOT NULL`, `CHECK (decision <> 'REFUSEE' OR commentaire IS NOT NULL)`.
- `notification` : `id_notification SERIAL PK`, `id_utilisateur INT FK NOT NULL`, `titre VARCHAR(150) NOT NULL`, `message TEXT NOT NULL`, `lien VARCHAR(255)`, `lu BOOLEAN NOT NULL DEFAULT false`, `cree_le TIMESTAMP NOT NULL`.

---

## Schéma `public` — Modules M8 & M9 (P6)

- `modele_document` : `id_modele SERIAL PK`, `type VARCHAR(30) CHECK IN ('AFFICHE','AUTORISATION','FICHE_ACTIVITE','ATTESTATION','BILAN')`, `nom_fichier_modele VARCHAR(255) NOT NULL`, `version VARCHAR(20) NOT NULL`.
- `document_genere` : `id_document SERIAL PK`, `type VARCHAR(30) CHECK IN ('AFFICHE','AUTORISATION','FICHE_ACTIVITE','ATTESTATION','BILAN','TROMBINOSCOPE')`, `id_activite INT FK NULL`, `id_club INT FK NULL`, `chemin VARCHAR(255) NOT NULL`, `hash_sha256 CHAR(64) NOT NULL`, `genere_par INT FK NOT NULL`, `genere_le TIMESTAMP NOT NULL`, `numero_reference VARCHAR(40) UNIQUE NOT NULL`.
- Séquence `seq_ref_document` pour la numérotation des références (`AUT-2026-0001`, etc.).
