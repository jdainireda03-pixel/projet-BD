# Conventions de contribution et workflow Git

## 1. Workflow Git

- **`main`** : réservée aux versions stables. Aucun push direct (bloqué par le hook `pre-push` et la protection de branche GitHub).
- **`develop`** : branche d'intégration.
- **`feature/Pn-module`** : chaque contributeur doit créer sa propre branche à partir de `develop` (ex. `feature/P1-auth`, `feature/P2-clubs`, `feature/P3-bureaux-audit`, `feature/P4-activites`, `feature/P5-salles-validation`, `feature/P6-documents-dashboard`).
- Fusion par **Pull Request** relue par le binôme assigné.

### Activation des règles Git locales (obligatoire après clone)

```bash
git config core.hooksPath .githooks
```

Ce hook empêche tout `git push` direct vers `main`. Pour travailler sur votre tâche :

```bash
git checkout develop
git pull origin develop
git checkout -b feature/Pn-module
git push -u origin feature/Pn-module
```

### Relecture croisée

- **P1** relit **P4** et **P5**
- **P3** relit **P2** et **P6**
- **P2** relit **P3**
- **P4** relit **P6**
- **P5** relit **P1**

### Format des messages de commit (recommandé)

```text
<type>(Pn-module): description courte

Exemples :
feat(P2-M2): add club and adhesion tables with constraints
fix(P5-M5): handle concurrent room reservation conflict
docs(P1-conception): add MLD in 3NF and data dictionary
```

---

## 2. Conventions SQL (PostgreSQL 15)

- **Nommage** : `snake_case` partout.
- **Clés primaires** : `id_<table>` (ex. `id_club`, `id_activite`).
- **Clés étrangères** : `fk_<table>_<ref>` (ex. `fk_adhesion_etudiant`).
- **Index** : `idx_<table>_<colonne>` (ex. `idx_adhesion_club`).
- **Scripts numérotés et rejouables** (`01_`, `02_`, `10_`, `20_`, ..., `99_`).
- **Modification du schéma de base** : tout changement de schéma passe par **P1**.
- **Types standards** :
  - Montants : `NUMERIC(10,2)`
  - Dates/heures : `TIMESTAMP` (UTC)
  - États : texte `VARCHAR` avec contrainte `CHECK` ou table de référence.

---

## 3. Livrables obligatoires par membre

Chaque membre livre pour son module :
1. Scripts SQL (tables, contraintes, index, vues, fonctions/procédures/déclencheurs)
2. Jeu d'essai de son module
3. Endpoints API
4. Écrans de l'interface
5. Tests d'acceptation (SQL + API)
6. Section de documentation dans `docs/Pn_.../`
