# Livrables P6 — Documents officiels (M8), Tableau de bord (M9), Qualité & Documentation

Ce dossier regroupe l'ensemble des livrables de documentation, de maquettage, de recette qualité et le guide utilisateur officiel de l'application de gestion des activités parauniversitaires de l'**ENSET Mohammedia**.

## Sommaire des livrables documentaires

| Livrable | Fichier | Contenu |
| :--- | :--- | :--- |
| **Guide Utilisateur illustré (PDF officiel)** | [Guide_Utilisateur.pdf](Guide_Utilisateur.pdf) | Manuel complet à destination des utilisateurs finaux (7 rôles), illustré par 16 captures réelles de l'application et les 6 modèles PDF officiels, avec page de garde conforme au modèle ENSET Mohammedia (SGBDR/SQL). |
| **Sources LaTeX du Guide Utilisateur** | [guide_utilisateur/guide_utilisateur.tex](guide_utilisateur/guide_utilisateur.tex) | Code source LaTeX compilable (`pdflatex`) + ressources d'en-tête institutionnelles (`guide_utilisateur/assets/`). |
| **Maquettes UI & Modèles de documents (M8/M9)** | [01_maquettes_et_modeles.md](01_maquettes_et_modeles.md) | Charte graphique ENSET (`#004B87`), wireframes et captures d'écran de l'application, spécifications détaillées et rendus réels des 6 gabarits PDF officiels + exports CSV/XLSX. |
| **Plan & Rapport de Tests, Benchmarks & Qualité** | [02_plan_et_rapport_tests.md](02_plan_et_rapport_tests.md) | Stratégie de test globale M1–M10, résultats réels (7/7 suites SQL, 39/39 tests API/E2E, concurrence P5), benchmarks 10 000+ lignes (`EXPLAIN ANALYZE` < 60 ms), traçabilité RG1–RG9 et registre des 14 anomalies résolues. |
| **Captures d'écran & Rendus PDF** | `assets/screenshots/` et `assets/pdf_samples/` | 16 captures d'écran desktop (`1440×900`) et 6 exemples PDF officiels (`TRO`, `AFF`, `AUT`, `FIC`, `ATT`) accompagnés de leurs aperçus PNG 160 DPI. |

## Livrables techniques associés (SQL, Backend, Frontend & Tests)

- **SQL (M8 & M9) :** `sql/P6_M8_M9_stats_global/50_stats_vues.sql`, `99_jeu_essai_complet.sql`.
- **Backend FastAPI :** `backend/modules/P6_M8_M9_docs_dashboard/pdf_service.py` et `routers.py`.
- **Interface React complète (M1–M10) :** `frontend/src/`.
- **Tests & Benchmarks P6 :** `tests/P6_M8_M9_docs_dashboard/test_m8_m9_sql.sql`, `test_m8_m9_api.py`, `test_business_logic_e2e.py`, `benchmark_10k_dashboard.sql`.

## Recompiler le Guide Utilisateur LaTeX

Depuis le dossier `docs/P6_documents_dashboard_qualite/guide_utilisateur/` (avec TeX Live installé) :

```powershell
pdflatex -interaction=nonstopmode guide_utilisateur.tex
pdflatex -interaction=nonstopmode guide_utilisateur.tex
Copy-Item -Force guide_utilisateur.pdf ..\Guide_Utilisateur.pdf
```
