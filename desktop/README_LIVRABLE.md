# Guide du Livrable Windows — ENSET Vie Étudiante

**Application de Gestion des Activités Parauniversitaires (Projet SGBDR — ENSET Mohammedia)**

Installateur Windows 10/11 autonome (**aucun prérequis** : pas besoin de Docker, Python, Node.js ni PostgreSQL).

---

## 1. Installation & Lancement

1. Double-cliquez sur **`ENSET-VieEtudiante-Setup.exe`** (aucun droit administrateur requis).
2. Si Windows SmartScreen affiche *« Windows a protégé votre ordinateur »* (exécutable non signé pour projet académique), cliquez sur **Informations complémentaires → Exécuter quand même**.
3. Suivez l'assistant d'installation puis lancez **ENSET Vie Étudiante** depuis le Bureau ou le menu Démarrer.
4. Au **premier lancement** (~10 à 15 s), l'application initialise automatiquement PostgreSQL 15 en local (`127.0.0.1:5433`), charge le schéma complet (M1–M10) et le jeu de démonstration, puis s'ouvre dans sa **fenêtre Windows dédiée** (Microsoft Edge WebView2, intégrée à Windows 10/11).
5. La fermeture de la fenêtre arrête proprement l'API locale et PostgreSQL.
   *(Astuce : si WebView2 est absent sur un très ancien poste Windows 10, l'application bascule automatiquement vers le navigateur par défaut avec une icône dans la zone de notification. Le mode navigateur peut aussi être forcé avec `--browser`.)*

---

## 2. Comptes de démonstration pré-chargés

| Identifiant | Mot de passe | Rôle |
| :--- | :--- | :--- |
| `admin` | `Admin@2026!` | Administrateur système |
| `rve_demo` | `Demo@2026!` | Responsable de la Vie Étudiante |
| `admin_salles` | `Demo@2026!` | Administration / Gestion des salles |
| `president_csr` | `Demo@2026!` | Président de club (`CSR`) |
| `bureau_csr` | `Demo@2026!` | Membre de bureau (`CSR`) |
| `etudiant_demo` | `Demo@2026!` | Étudiant |
| `parrain_demo` | `Demo@2026!` | Marraine / Parrain |

---

## 3. Réinitialisation & Données locales

- Pour repartir sur le jeu de démonstration d'origine : utilisez le menu Démarrer → **ENSET Vie Étudiante → Réinitialiser la base de démo**.
- Toutes les données locales sont stockées dans **`%LOCALAPPDATA%\ENSET-VieEtudiante\`** (`pgdata/`, `uploads/`, `webview/`, `logs/`).
- La désinstallation via Windows propose de conserver ou de supprimer ces données locales.

---

## 4. Reconstruire l'installateur (développeurs)

- **Via GitHub Actions (recommandé)** : onglet *Actions* → **Build Windows Installer (.exe)** → *Run workflow* (ou pousser un tag `v1.0.0`), puis télécharger l'artefact `ENSET-VieEtudiante-Setup-Windows-x64`.
- **Sur un PC Windows** (PowerShell + Python 3.12 + Node 22 + Inno Setup 6) :
  ```powershell
  .\desktop\build_windows.ps1
  ```
