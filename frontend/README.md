# Interface Utilisateur — ENSET Mohammedia (Vie Étudiante)

Application React + TypeScript + Tailwind CSS unifiée couvrant l'ensemble des fonctionnalités du portail :

- **Authentification & Profil** : connexion, mot de passe oublié, changement de mot de passe, notifications en temps réel.
- **Tableau de bord** : indicateurs globaux, activité mensuelle, répartition par type, classement des clubs, budget comparatif, occupation des salles, filtre par année universitaire et export CSV.
- **Clubs, Membres, Bureaux, ADE & Parrains** : fiches clubs, adhésions, trombinoscope écran & PDF, mandats et bureaux, annuaire étudiant avec import CSV et photos, bureau ADE et parrainages.
- **Activités & Calendrier** : proposition d'activités, suivi du cycle de vie, intervenants, bilans, feuilles de présence, pièces jointes et calendrier mensuel.
- **Salles, Réservations & Validation** : catalogue des bâtiments et salles, indisponibilités, recherche de salles libres, réservations, planning et file de validation.
- **Documents officiels** : génération, aperçu intégré, téléchargement et impression des 6 PDF officiels.
- **Historique, Audit & Administration** : historique des activités/bureaux, archivage annuel, journal d'audit, gestion des comptes et matrice rôles/permissions.

## Lancement avec Docker (recommandé — aucune installation Node requise)

```bash
docker compose up -d --build
```

L'application complète est accessible sur **`http://localhost:5173`** (Nginx sert l'application React et redirige `/api/*` vers le conteneur FastAPI `api:8000`).

## Lancement en développement local

```bash
cd frontend
npm install
npm run dev
```

## Comptes de test (jeu d'essai `99_jeu_essai_complet.sql`)

| Identifiant | Mot de passe | Rôle |
| --- | --- | --- |
| `admin` | `Admin@2026!` | Administrateur système |
| `rve_demo` | `Demo@2026!` | Responsable de la Vie Étudiante |
| `admin_salles` | `Demo@2026!` | Administration / Gestion des salles |
| `president_csr` | `Demo@2026!` | Président du club CSR |
| `bureau_csr` | `Demo@2026!` | Membre de bureau (CSR) |
| `etudiant_demo` | `Demo@2026!` | Étudiant |
| `parrain_demo` | `Demo@2026!` | Marraine / Parrain |
