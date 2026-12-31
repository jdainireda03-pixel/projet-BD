# Maquettes de l'Interface & Modèles Officiels de Documents PDF (Modules M8 & M9)

**Projet :** Application de gestion des activités parauniversitaires — ENSET Mohammedia  
**Module responsable :** P6 — Documents officiels (M8), Tableau de bord analytique (M9), Qualité & Tests  
**Date :** Année universitaire 2026/2027  

---

## 1. Charte graphique & système de design

L'interface web (React + TypeScript + Tailwind CSS) et l'ensemble des documents PDF institutionnels (ReportLab) partagent une identité visuelle unifiée construite autour de l'emblème officiel de l'**ENSET Mohammedia (Université Hassan II de Casablanca)**.

### 1.1 Palette de couleurs institutionnelle

| Rôle visuel | Nom du jeton | Code HEX | Utilisation principale |
| :--- | :--- | :--- | :--- |
| Primaire institutionnel | `ENSET Blue` | `#004B87` | En-têtes PDF, boutons principaux, éléments actifs de navigation, graphiques |
| Primaire accent / survol | `ENSET Deep` | `#003865` | États de survol, barres d'emphase, titres institutionnels |
| Teinte claire | `ENSET Tint` | `#EBF3FA` | Badges d'état actifs, surbrillance de ligne, fonds de focus |
| Surface principale | `Canvas Cool` | `#F5F7FA` | Arrière-plan général de l'espace de travail |
| Surface carte | `Surface White` | `#FFFFFF` | Cartes KPI, tableaux, modales et formulaires |
| Bordure subtile | `Border Slate` | `#E2E8F0` | Séparateurs fins, encadrés de tableaux et grilles |
| Encre principale | `Ink Primary` | `#0F172A` | Titres, valeurs chiffrées, textes de lecture |
| Encre secondaire | `Ink Muted` | `#64748B` | Métadonnées, sous-titres, pieds de page |
| Succès / Validé | `Emerald` | `#059669` | Activités validées/réalisées, réservations acceptées, comptes actifs |
| Attention / En examen | `Amber` | `#D97706` | Activités soumises/en examen, réservations en attente |
| Alerte / Refus | `Rose` | `#DC2626` | Activités refusées, comptes désactivés, actions critiques |

### 1.2 Typographie & ergonomie

- **Interface web :** police sans-serif géométrique (`Plus Jakarta Sans` / `Inter`) avec alignement tabulaire (`tabular-nums`) sur l'ensemble des indicateurs KPI, budgets en MAD et compteurs de participation.
- **Documents PDF :** police vectorielle `Helvetica` / `Helvetica-Bold` (encodage complet des caractères accentués français), marges normalisées à `15 mm`, bandeau institutionnel fixe de `28 mm` et pied de page à trois zones sans chevauchement.
- **Navigation adaptative par rôle :** le menu latéral affiche exclusivement les espaces autorisés au profil connecté (`ADMIN`, `RVE`, `ADMINISTRATION`, `PRESIDENT`, `BUREAU`, `ETUDIANT`, `PARRAIN`), évitant toute friction ou lien mort.

---

## 2. Architecture & Maquettes des écrans applicatifs

### 2.1 Maquette structurelle du Tableau de bord analytique (M9)

```text
+------------------------------------------------------------------------------------+
| [LOGO ENSET]  |  Tableau de bord analytique            [Année: Toutes v] [Actual.] |
|  Activités    |  Pilotage de la vie associative        [Export CSV] [Export XLSX]  |
|  Parauniv.    +--------------------------------------------------------------------+
|               | +----------------+ +----------------+ +----------------+ +-------+ |
|  Tableau bord | | Clubs actifs   | | Étudiants      | | Activités      | | Taux  | |
|  Validation   | |      9         | |     120        | |      60        | | 42.9% | |
|  Clubs        | +----------------+ +----------------+ +----------------+ +-------+ |
|  Étudiants    |                                                                    |
|  ADE/Parrains | +----------------------------------------+ +---------------------+ |
|  Activités    | | Évolution mensuelle des activités      | | Répartition / type  | |
|  Calendrier   | |  █  ▄  █  ▆  █  ▅  █  ▇  ▆  █  ▄  █   | |   (Diagramme)       | |
|  Salles       | |  Jan Fév Mar Avr Mai Jun ... Déc       | |   Conf., Atelier... | |
|  Documents    | +----------------------------------------+ +---------------------+ |
|  Historique   |                                                                    |
|  Admin        | +----------------------------------------------------------------+ |
|               | | Classement — Top 5 des clubs les plus actifs                   | |
|  [Mon profil] | | #1  Club ...        | Activités | Participants | Satisfaction  | |
|  [Déconnexion]| +----------------------------------------------------------------+ |
+------------------------------------------------------------------------------------+
```

![Tableau de bord analytique ENSET](assets/screenshots/02_tableau_de_bord.png)

### 2.2 Maquettes réalisées des principaux parcours (M1 à M10)

| Module | Écran | Rôles principaux | Capture réelle |
| :--- | :--- | :--- | :--- |
| **M1** | Connexion & identité institutionnelle | Tous | [01_connexion.png](assets/screenshots/01_connexion.png) |
| **M1** | Changement obligatoire de mot de passe (1er accès `ENSET@CNE`) | Étudiants / Parrains | [14_premier_acces_mdp.png](assets/screenshots/14_premier_acces_mdp.png) |
| **M1** | Administration des comptes, filtres & matrice RBAC | `ADMIN` | [13_administration.png](assets/screenshots/13_administration.png) |
| **M1** | Espace personnel & profil étudiant simplifié | `ETUDIANT` | [15_profil_etudiant.png](assets/screenshots/15_profil_etudiant.png) |
| **M2** | Catalogue des clubs & fiche détaillée | Tous | [04_clubs_liste.png](assets/screenshots/04_clubs_liste.png) |
| **M2** | Annuaire étudiants (rôles dynamiques, filtre Actifs/Désactivés, import CSV) | `ADMIN`, `RVE`, `PRESIDENT`, `BUREAU` | [06_etudiants.png](assets/screenshots/06_etudiants.png) |
| **M2** | Bureau ADE & Parrains institutionnels | Tous (édition staff) | [07_ade_parrains.png](assets/screenshots/07_ade_parrains.png) |
| **M3** | Mandats et composition du bureau d'un club | `ADMIN`, `RVE`, `PRESIDENT` | [05_club_bureau.png](assets/screenshots/05_club_bureau.png) |
| **M4 / M7** | Liste des activités & fiche détaillée (workflow, intervenants, bilan, présences) | Tous (actions par rôle) | [08_activites.png](assets/screenshots/08_activites.png) / [08b_activite_detail.png](assets/screenshots/08b_activite_detail.png) |
| **M4 / M5** | Calendrier mensuel global des activités | Tous | [09_calendrier.png](assets/screenshots/09_calendrier.png) |
| **M5** | Salles, créneaux & réservations (anti-chevauchement) | Tous (`ADMINISTRATION` décide) | [10_salles_reservations.png](assets/screenshots/10_salles_reservations.png) |
| **M6** | File de validation RVE & décisions motivées | `RVE`, `ADMIN` | [03_validation_rve.png](assets/screenshots/03_validation_rve.png) |
| **M8** | Centre de génération & historique des documents PDF | Tous (portée contrôlée) | [11_documents_pdf.png](assets/screenshots/11_documents_pdf.png) |
| **M10** | Historique multi-années, archivage & journal d'audit | `ADMIN`, `RVE` | [12_historique_audit.png](assets/screenshots/12_historique_audit.png) |

#### Aperçu visuel de quelques écrans clés

| Connexion | Premier accès sécurisé |
| :---: | :---: |
| ![Connexion](assets/screenshots/01_connexion.png) | ![Premier accès](assets/screenshots/14_premier_acces_mdp.png) |

| Annuaire étudiants & rôles dynamiques | Centre de documents PDF |
| :---: | :---: |
| ![Étudiants](assets/screenshots/06_etudiants.png) | ![Documents PDF](assets/screenshots/11_documents_pdf.png) |

---

## 3. Spécification des 6 Modèles Officiels de Documents PDF (Module M8)

### 3.1 Gabarit institutionnel commun & traçabilité

Chaque document PDF généré côté serveur (FastAPI + ReportLab + Pillow) respecte un socle commun strict :

1. **Format physique :** A4 portrait (`210 × 297 mm`), marges horizontales `15 mm`.
2. **Bandeau d'en-tête (`28 mm` en `#004B87`) :** titre en gras blanc (`14 pt`), sous-titre contextuel (`9 pt`), logo du club (encadré blanc arrondi `18 × 18 mm`) ou logo officiel blanc de l'ENSET Mohammedia (`40 × 16,5 mm`).
3. **Pied de page normalisé (`14 mm`) :** filet gris `#D4D4D8`, puis trois zones alignées sans chevauchement (libellé tronqué dynamiquement via `stringWidth` à gauche, référence officielle centrée `Réf. : <PREFIX>-<YYYY>-<NNNN>`, pagination `Page X/Y` à droite).
4. **Référencement séquentiel atomique :** alloué en base par `CALL sp_enregistrer_document(...)` avec verrouillage par type et année (`TRO`, `AFF`, `AUT`, `FIC`, `ATT`).
5. **Empreinte d'intégrité :** calculée en `SHA-256` sur les octets binaires exacts du PDF final puis enregistrée dans `document_genere.hash_sha256`. Le fichier est conservé de manière immuable sous `uploads/documents/<type>/` et retéléchargeable par son identifiant via `GET /documents/{id}/download`.

### 3.2 Matrice synthétique des 6 modèles PDF

| # | Modèle | Route API | Source SQL | Préfixe réf. | Règles d'accès & d'éligibilité |
| :---: | :--- | :--- | :--- | :---: | :--- |
| 1 | **Trombinoscope Club** | `GET /documents/trombinoscope/club/{id}` | `fn_donnees_trombinoscope(id)` | `TRO` | 12 cartes/page (grille `3×4`). `PRESIDENT`/`BUREAU` limités à leur(s) club(s). |
| 2 | **Trombinoscope ADE** | `GET /documents/trombinoscope/ade` | `ade` + `ade_membre` + `etudiant` | `TRO` | 12 cartes/page (grille `3×4`). Dernier mandat ADE ou `id_ade` spécifié. |
| 3 | **Affiche A4 d'activité** | `GET /documents/poster/{id}` | `fn_donnees_affiche(id)` | `AFF` | Tous les rôles autorisés (`PRESIDENT`/`BUREAU` sur leur club). |
| 4 | **Autorisation officielle** | `GET /documents/authorization/{id}` | `fn_donnees_affiche(id)` + `validation` | `AUT` | Interdit à `ETUDIANT`/`PARRAIN`. Activité obligatoirement `VALIDEE`, `REALISEE` ou `CLOTUREE`. |
| 5 | **Feuille de présence** | `GET /documents/attendance/{id}` | `presence` (ou `v_membres_actifs_club`) | `FIC` | Interdit à `ETUDIANT`/`PARRAIN`. Pagination automatique `25 lignes/page`. |
| 6 | **Attestation de participation** | `GET /documents/certificate/{act}/{etud}` | `fn_donnees_affiche` + `etudiant` + `presence` | `ATT` | Activité `VALIDEE`/`REALISEE`/`CLOTUREE`, étudiant non absent. Un `ETUDIANT` ne télécharge que la sienne. |

---

### 3.3 Modèle 1 — Trombinoscope Club (12 photos / page)

**Structure de mise en page :**
```text
+---------------------------------------------------------------+
| [BLEU #004B87]  Trombinoscope — <Nom du club>    [LOGO ENSET] |
|                 Sigle : <SIGLE> | Effectif actif : N membre(s)|
+---------------------------------------------------------------+
| +---------------+   +---------------+   +---------------+     |
| |   [ Photo ]   |   |   [ Photo ]   |   |   [ Photo ]   |     |
| |  Prénom Nom   |   |  Prénom Nom   |   |  Prénom Nom   |     |
| |   Fonction    |   |   Fonction    |   |   Fonction    |     |
| | Filière (nA)  |   | Filière (nA)  |   | Filière (nA)  |     |
| +---------------+   +---------------+   +---------------+     |
|                    (4 lignes × 3 colonnes = 12/page)          |
+---------------------------------------------------------------+
| ENSET Mohammedia — Tromb...    Réf. : TRO-2026-0006   Page 1/2|
+---------------------------------------------------------------+
```

- **Traitement d'images :** redimensionnement proportionnel Pillow (`240×240 px`, JPEG qualité `90`) ; repli automatique élégant sur un carré d'initiales en cas de photo non renseignée.
- **Tri métier :** membres du bureau en tête (par ordre hiérarchique), suivis des adhérents actifs par ordre alphabétique.

![Rendu réel — Trombinoscope Club](assets/pdf_samples/sample_trombinoscope.png)

---

### 3.4 Modèle 2 — Trombinoscope Bureau ADE

Reprend la même grille normalisée `3 × 4` (12 cartes par page) appliquée aux membres du mandat de l'Association des Étudiants (`ade_membre`), avec mention de l'année universitaire et des responsabilités de chaque membre.

![Rendu réel — Trombinoscope ADE](assets/pdf_samples/sample_trombinoscope_ade.png)

---

### 3.5 Modèle 3 — Affiche A4 d'activité

**Structure :**
- En-tête identitaire aux couleurs du club organisateur et type d'activité.
- Titre principal (`20 pt` gras) suivi d'un encadré synthétique (`#F4F4F5`) regroupant date/horaire, salle et bâtiment attribués, public attendu et intervenants confirmés.
- Sections structurées *Présentation* et *Objectifs* avec retour à la ligne automatique contrôlé (`86` caractères/ligne).
- Contact e-mail du club organisateur en bas de page.

![Rendu réel — Affiche d'activité](assets/pdf_samples/sample_affiche.png)

---

### 3.6 Modèle 4 — Autorisation officielle d'activité (RVE)

**Structure :**
- Référence officielle mise en exergue en bleu ENSET (`AUT-YYYY-NNNN`).
- Fiche récapitulative complète : numéro et intitulé de l'activité, club organisateur, type, statut, créneau, salle réservée, effectif prévu, budget prévisionnel en MAD et décision du Responsable de la Vie Étudiante (validateur, horodatage et motif/commentaire).
- Double cadre de signature réglementaire : *Signature Président du Club* (gauche) et *Visa Responsable Vie Étudiante* (droite).

![Rendu réel — Autorisation officielle](assets/pdf_samples/sample_autorisation.png)

---

### 3.7 Modèle 5 — Feuille de présence / émargement

**Structure :**
- Tableau structuré en 4 colonnes : `CNE / Massar`, `Nom & Prénom`, `Filière`, `Présence / Émargement`.
- Deux modes automatiques :
  - **Avant l'activité (feuille vierge imprimable) :** charge les membres actifs du club (`v_membres_actifs_club`) avec case à cocher et ligne de signature `[  ] ___________`.
  - **Après pointage :** affiche les statuts enregistrés (`Présent(e)` / `Absent(e)`).
- Pagination automatique stricte à `25 lignes par page`.

![Rendu réel — Feuille de présence](assets/pdf_samples/sample_presence.png)

---

### 3.8 Modèle 6 — Attestation de participation

**Structure :**
- Cadre cérémoniel centré sur page A4 avec référence officielle en coin supérieur droit (`ATT-YYYY-NNNN`).
- Formule institutionnelle nominative (*« Le Responsable de la Vie Étudiante atteste que l'étudiant(e) ... »*), identité complète, CNE/Massar, filière et niveau d'étude, intitulé exact de l'activité, club organisateur et dates.
- Lieu et date d'émission (*« Fait à Mohammedia, le JJ/MM/AAAA »*).

![Rendu réel — Attestation de participation](assets/pdf_samples/sample_attestation.png)

---

## 4. Modèles d'exports analytiques (Module M9)

Outre les six gabarits PDF, le tableau de bord fournit deux exports directs des indicateurs calculés en base :

| Format | Route API | Encodage / Structure |
| :--- | :--- | :--- |
| **CSV** | `GET /dashboard/export/csv?annee_univ=...` | UTF-8 avec BOM (`utf-8-sig`) pour ouverture directe sans défaut d'accents dans Microsoft Excel. |
| **Excel (.xlsx)** | `GET /dashboard/export/xlsx?annee_univ=...` | Classeur `openpyxl` structuré en **4 onglets** : `KPI_Global`, `Classement_Clubs`, `Rollup_Annuel`, `Stats_Mensuelles`, avec en-têtes colorés ENSET `#004B87`. |
