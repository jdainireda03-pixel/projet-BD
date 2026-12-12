# Modèle Conceptuel (MCD) et Modèle Logique (MLD en 3FN)

**Module :** Conception globale (P1) — SGBD cible : PostgreSQL 15

---

## 1. Modèle Conceptuel de Données (MCD)

```mermaid
erDiagram
    ROLE ||--o{ ROLE_PERMISSION : possede
    PERMISSION ||--o{ ROLE_PERMISSION : est_attribuee
    ROLE ||--o{ UTILISATEUR : detient
    UTILISATEUR ||--o{ SESSION_TOKEN : ouvre
    UTILISATEUR ||--o{ RESET_TOKEN : demande

    ETUDIANT ||--o| UTILISATEUR : correspond
    PARRAIN ||--o| UTILISATEUR : correspond

    ETUDIANT ||--o{ ADHESION : effectue
    CLUB ||--o{ ADHESION : recoit
    ADE ||--o{ ADE_MEMBRE : regroupe
    ETUDIANT ||--o{ ADE_MEMBRE : participe
    PARRAIN ||--o{ PARRAINAGE : parraine
    CLUB ||--o{ PARRAINAGE : est_parraine
    ADE ||--o{ PARRAINAGE : est_parraine

    CLUB ||--o{ MANDAT : possede
    MANDAT ||--o{ BUREAU_MEMBRE : compose
    POSTE ||--o{ BUREAU_MEMBRE : occupe
    ETUDIANT ||--o{ BUREAU_MEMBRE : exerce

    CLUB ||--o{ ACTIVITE : organise
    TYPE_ACTIVITE ||--o{ ACTIVITE : categorise
    UTILISATEUR ||--o{ ACTIVITE : cree
    ACTIVITE ||--o{ ACTIVITE_INTERVENANT : accueille
    INTERVENANT ||--o{ ACTIVITE_INTERVENANT : intervient
    ACTIVITE ||--o| BILAN : produit
    ACTIVITE ||--o{ PRESENCE : enregistre
    ETUDIANT ||--o{ PRESENCE : assiste
    ACTIVITE ||--o{ ACTIVITE_FICHIER : attache

    BATIMENT ||--o{ SALLE : contient
    SALLE ||--o{ INDISPONIBILITE_SALLE : subit
    SALLE ||--o{ RESERVATION : fait_objet
    ACTIVITE ||--o{ RESERVATION : necessite
    ACTIVITE ||--o{ VALIDATION : recoit
    UTILISATEUR ||--o{ VALIDATION : decide
    UTILISATEUR ||--o{ NOTIFICATION : recoit

    ACTIVITE ||--o{ DOCUMENT_GENERE : concerne
    CLUB ||--o{ DOCUMENT_GENERE : concerne
    UTILISATEUR ||--o{ DOCUMENT_GENERE : genere
```

---

## 2. Modèle Logique de Données (MLD en 3FN)

### Justification de la normalisation (3FN)

1. **1FN (Première Forme Normale)** : Toutes les tables ont une clé primaire identifiée (`id_<table>` ou clé composite), chaque colonne est atomique (les associations N-N `role_permission`, `activite_intervenant`, `bureau_membre`, `presence`, `ade_membre` sont décomposées en tables d'association dédiées).
2. **2FN (Deuxième Forme Normale)** : Dans toutes les tables à clé composite (`role_permission`, `ade_membre`, `bureau_membre`, `activite_intervenant`, `presence`, `transition_etat`), chaque attribut non-clé dépend de l'intégralité de la clé primaire (ex. `present` dépend de `(id_activite, id_etudiant)`).
3. **3FN (Troisième Forme Normale)** : Aucun attribut non-clé ne dépend transitivement d'un autre attribut non-clé :
   - Les référentiels `role`, `permission`, `poste`, `type_activite`, `batiment`, `modele_document` sont externalisés.
   - Le bilan (`bilan`) est séparé en relation 1-1 (`id_activite` PK/FK) afin de ne stocker les données post-réalisation que lorsqu'elles existent (RG8).
   - Les données figées d'archivage (`audit.archive_activite`) et le journal d'audit (`audit.journal_audit`) constituent des instantanés historiques volontairement dénormalisés dans le schéma `audit` pour préserver l'intégrité historique après clôture/suppression.

### Relations du MLD (schéma `public` et schéma `audit`)

- **M1 — Authentification & Droits (P1)**
  - `role` (**id_role**, code, libelle)
  - `permission` (**id_permission**, code, description)
  - `role_permission` (**#id_role**, **#id_permission**)
  - `utilisateur` (**id_utilisateur**, login, mot_de_passe_hash, email, #id_role, #id_etudiant, #id_parrain, actif, derniere_connexion, tentatives_echec, verrouille_jusqua, cree_le)
  - `session_token` (**id_session**, token_hash, #id_utilisateur, expire_le, utilise, cree_le)
  - `reset_token` (**id_reset**, token_hash, #id_utilisateur, expire_le, utilise, cree_le)
- **M2 — Clubs, Membres, ADE, Parrains (P2)**
  - `etudiant` (**id_etudiant**, cne_massar, nom, prenom, filiere, annee_etude, email, telephone, photo_path, date_naissance, actif)
  - `club` (**id_club**, nom, sigle, logo_path, domaine, description, date_creation, etat, email_contact)
  - `adhesion` (**id_adhesion**, #id_etudiant, #id_club, fonction, date_debut, date_fin)
  - `ade` (**id_ade**, nom, annee_univ, date_debut, date_fin)
  - `ade_membre` (**#id_ade**, **#id_etudiant**, fonction, **date_debut**, date_fin)
  - `parrain` (**id_parrain**, nom, prenom, civilite, fonction, departement, email, telephone, photo_path)
  - `parrainage` (**id_parrainage**, #id_parrain, #id_club, #id_ade, date_debut, date_fin)
- **M3 & M10 — Bureaux, Historique & Audit (P3)**
  - `mandat` (**id_mandat**, #id_club, annee_univ, date_debut, date_fin, etat)
  - `poste` (**id_poste**, libelle, ordre, obligatoire)
  - `bureau_membre` (**#id_mandat**, **#id_poste**, #id_etudiant)
  - `audit.journal_audit` (**id_audit**, table_nom, operation, cle_ligne, ancienne_valeur, nouvelle_valeur, id_utilisateur, date_op, adresse_ip)
  - `audit.archive_activite` (**id_archive**, id_activite, club_nom, titre, date_debut, date_fin, bilan_resume, date_archivage)
- **M4 & M7 — Activités, Calendrier & Bilans (P4)**
  - `type_activite` (**id_type**, libelle)
  - `activite` (**id_activite**, #id_club, #id_type, titre, description, objectifs, date_debut, date_fin, nb_participants_prevus, budget_prevu, etat, #cree_par, cree_le, soumise_le)
  - `intervenant` (**id_intervenant**, nom, qualite, organisme, contact)
  - `activite_intervenant` (**#id_activite**, **#id_intervenant**)
  - `bilan` (**#id_activite**, nb_participants_reels, budget_reel, synthese, points_forts, difficultes, prix_obtenus, note_satisfaction, #saisi_par, saisi_le)
  - `presence` (**#id_activite**, **#id_etudiant**, present)
  - `activite_fichier` (**id_fichier**, #id_activite, type, chemin)
  - `transition_etat` (**etat_source**, **etat_cible**, **role_autorise**)
- **M5 & M6 — Salles, Réservations & Validation RVE (P5)**
  - `batiment` (**id_batiment**, nom, code)
  - `salle` (**id_salle**, nom, #id_batiment, capacite, equipements, etat)
  - `indisponibilite_salle` (**id_indisponibilite**, #id_salle, debut, fin, motif)
  - `reservation` (**id_reservation**, #id_salle, #id_activite, debut, fin, statut, motif_refus, #demande_par, #traite_par, traite_le)
  - `validation` (**id_validation**, #id_activite, #id_validateur, decision, commentaire, date_decision)
  - `notification` (**id_notification**, #id_utilisateur, titre, message, lien, lu, cree_le)
- **M8 & M9 — Documents & Statistiques (P6)**
  - `modele_document` (**id_modele**, type, nom_fichier_modele, version)
  - `document_genere` (**id_document**, type, #id_activite, #id_club, chemin, hash_sha256, #genere_par, genere_le, numero_reference)

---

## 3. Ordre de création des tables dans `01_schema.sql`

1. Schémas (`public`, `audit`) et extensions (`btree_gist`, `pgcrypto`)
2. Référentiels indépendants : `role`, `permission`, `role_permission`, `etudiant`, `club`, `ade`, `parrain`, `poste`, `type_activite`, `intervenant`, `transition_etat`, `batiment`, `modele_document`
3. Comptes et tokens : `utilisateur`, `session_token`, `reset_token`
4. Associations M2/M3 : `adhesion`, `ade_membre`, `parrainage`, `mandat`, `bureau_membre`
5. Activités et bilans (M4/M7) : `activite`, `activite_intervenant`, `bilan`, `presence`, `activite_fichier`
6. Salles, réservations, validation et notifications (M5/M6) : `salle`, `indisponibilite_salle`, `reservation`, `validation`, `notification`
7. Documents (M8) : `seq_ref_document`, `document_genere`
8. Audit et archivage (M10) : `audit.journal_audit`, `audit.archive_activite`
