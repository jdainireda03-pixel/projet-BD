# Acteurs et Règles de Gestion (RG1 à RG9)

**Module :** Conception globale & M1 (P1) — Projet SGBDR ENSET Casablanca

---

## 1. Liste des acteurs et rôles

Les 7 rôles applicatifs définis dans la table `role` sont :

| Code rôle | Libellé | Périmètre et responsabilités principales |
| :--- | :--- | :--- |
| `ADMIN` | Administrateur système | Gestion des utilisateurs, rôles, permissions, matrice d'accès, journal d'audit. |
| `RVE` | Responsable de la Vie Étudiante | File de validation des activités (`SOUMISE` / `EN_EXAMEN`), validation/refus/demande de modification, archivage annuel, audit, statistiques. |
| `ADMINISTRATION` | Administration / Gestion des salles | Gestion des bâtiments, salles, indisponibilités (travaux, examens), traitement des réservations de salles, consultation des tableaux de bord et documents. |
| `PRESIDENT` | Président de club | Gestion de son club uniquement (membres, adhésions, proposition d'activités, demande de réservation de salle, suivi des bilans et présences, documents du club). |
| `BUREAU` | Membre de bureau (délégué) | Consultation des informations du club, participation à la préparation/soumission des activités et saisie des présences/bilans selon permissions déléguées. |
| `ETUDIANT` | Étudiant | Consultation du catalogue des clubs, calendrier public, demande d'adhésion, participation aux activités, téléchargement d'attestations personnelles. |
| `PARRAIN` | Marraine / Parrain | Consultation des clubs ou de l'ADE parrainés, suivi des activités associées. |

---

## 2. Règles de gestion (RG1 à RG9)

- **RG1 — Adhésion et statut du club** : Un étudiant ne peut adhérer qu'à un club dont l'état est `ACTIF` (refus si `SUSPENDU` ou `DISSOUS`). Une adhésion ouverte identique (`id_etudiant`, `id_club`, `date_fin IS NULL`) ou à la même `date_debut` est interdite. La suppression physique d'un étudiant ayant un historique est interdite (suppression logique uniquement).
- **RG2 — Soumission et validation par la RVE** : Seul un `PRESIDENT` (ou délégué autorisé) d'un club `ACTIF` peut soumettre une activité complète (champs obligatoires, budget et lieu/réservation renseignés). La RVE ne peut prendre une décision (`VALIDEE`, `REFUSEE`, `MODIFICATION`) que si l'activité est à l'état `SOUMISE` ou `EN_EXAMEN`. Tout refus impose un commentaire non nul ; l'état, la trace `validation` et la `notification` sont enregistrés atomiquement.
- **RG3 — Unicité du mandat actif et intégrité du bureau** : Un club ne peut posséder qu'un seul mandat `EN_COURS` sur des dates qui se chevauchent (contrainte d'exclusion GiST). Seul un adhérent actif du club concerné peut être affecté à un poste du bureau ; un poste ne peut avoir qu'un titulaire par mandat, et le président du mandat est marqué comme « président » dans l'adhésion.
- **RG4 — Capacité et disponibilité des salles** : Lors d'une demande de réservation pour une activité, la capacité de la salle (`salle.capacite`) doit être supérieure ou égale au nombre de participants prévus (`activite.nb_participants_prevus`), la salle doit être `DISPONIBLE` (non en `MAINTENANCE`) et ne doit pas être couverte par une `indisponibilite_salle` sur le créneau demandé.
- **RG5 — Non-chevauchement des réservations acceptées** : Deux réservations `ACCEPTEE` pour une même salle ne peuvent jamais se chevaucher dans le temps (contrainte d'exclusion GiST `ex_no_overlap` + gestion transactionnelle concurrente en `SERIALIZABLE` / verrou de ligne). L'annulation d'une activité libère automatiquement ses réservations.
- **RG6 — Cycle de vie strict des activités** : Toute transition d'état sur `activite` doit figurer dans la table de référence `transition_etat` (ex. `BROUILLON` -> `CLOTUREE` interdit) et respecter le rôle autorisé. Les dates doivent vérifier `date_fin > date_debut`.
- **RG7 — Cloisonnement des droits, sécurité et traçabilité (Audit)** : Un `PRESIDENT` ne peut lire ni modifier les données d'un autre club (contrôle API + Row Level Security PostgreSQL via `current_setting('app.club_id')`). Après 5 tentatives de connexion infructueuses, le compte est verrouillé (`sp_verrouiller_compte`). Toutes les opérations critiques (`INSERT`, `UPDATE`, `DELETE` sur `club`, `adhesion`, `mandat`, `activite`, `reservation`, `validation`, `utilisateur`) sont tracées dans `audit.journal_audit`.
- **RG8 — Condition de saisie du bilan** : La saisie d'un `bilan` est strictement interdite tant que l'activité n'est pas passée à l'état `REALISEE`.
- **RG9 — Verrouillage des activités clôturées et archivage** : Une activité passée à l'état `CLOTUREE` est verrouillée en modification (bilan et données métier figés). L'archivage (`sp_archiver_activites`) copie les activités `CLOTUREE` vers `audit.archive_activite` de manière idempotente puis passe leur état à `ARCHIVEE`.
