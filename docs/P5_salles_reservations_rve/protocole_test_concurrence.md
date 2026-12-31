# Protocole de test de concurrence — Module P5 (M5 : Réservations)

**Objectif :** Démontrer qu'entre **deux transactions simultanées** visant à accepter deux réservations qui se chevauchent sur la même salle et le même créneau :
1. **Exactement une** transaction réussit (`statut = 'ACCEPTEE'`).
2. **La seconde** est bloquée et reçoit une erreur claire (`SQLSTATE 23P01` `exclusion_violation` ou `40001` `serialization_failure`, exposée en **HTTP `409 Conflict`** par l'API).
3. Aucun état incohérent n'est persisté en base (**RG5**).

---

## Mécanismes de protection vérifiés

| Couche | Mécanisme | Rôle |
| :--- | :--- | :--- |
| Schéma SQL | `EXCLUDE USING gist (id_salle WITH =, tsrange(debut, fin) WITH &&) WHERE (statut = 'ACCEPTEE')` (`ex_no_overlap`) | Dernier rempart inviolable côté PostgreSQL |
| Procédure PL/pgSQL | Verrou de ligne `SELECT ... FROM salle WHERE id_salle = ... FOR UPDATE` dans `sp_traiter_reservation` | Sérialise les tentatives concurrentes sur une même salle |
| Transaction API | `SET TRANSACTION ISOLATION LEVEL SERIALIZABLE` (`get_serializable_db`) | Isolation stricte sur `PATCH /reservations/{id}/accept` |
| Gestion d'erreurs | `SQLSTATE 23P01 / 40001 / 40P01 → HTTP 409 Conflict` | Message explicite renvoyé au client |

---

## 1. Protocole manuel (2 terminaux `psql`)

### Préparation (1 seule fois)
Dans un terminal, créer deux réservations `EN_ATTENTE` qui se chevauchent sur la même salle :

```sql
-- Remplacer <ID_SALLE>, <ID_ACT_1>, <ID_ACT_2>, <ID_USER> par des valeurs valides
INSERT INTO reservation (id_salle, id_activite, debut, fin, statut, demande_par)
VALUES
  (1, 1, '2027-01-15 10:00:00', '2027-01-15 12:00:00', 'EN_ATTENTE', 1),
  (1, 2, '2027-01-15 10:30:00', '2027-01-15 12:30:00', 'EN_ATTENTE', 1)
RETURNING id_reservation;
-- Exemple obtenu : res_A = 81, res_B = 82
```

### Déroulement synchronisé

| Étape | Terminal 1 (`Session A`) | Terminal 2 (`Session B`) |
| :--- | :--- | :--- |
| 1 | `BEGIN ISOLATION LEVEL SERIALIZABLE;` | `BEGIN ISOLATION LEVEL SERIALIZABLE;` |
| 2 | `CALL sp_traiter_reservation(81, true, 1, NULL);` *(réussit et prend le verrou `FOR UPDATE` sur la salle)* | — |
| 3 | *(ne pas encore faire `COMMIT`)* | `CALL sp_traiter_reservation(82, true, 1, NULL);` *(se met immédiatement en attente du verrou de la salle)* |
| 4 | `COMMIT;` *(valide #81 en `ACCEPTEE` et libère le verrou)* | *(se débloque instantanément et lève `ERROR: Conflit de réservation ... SQLSTATE 23P01`)* |
| 5 | — | `ROLLBACK;` |

### Requête de contrôle final
```sql
SELECT id_reservation, id_salle, debut, fin, statut
FROM reservation
WHERE id_reservation IN (81, 82)
ORDER BY id_reservation;
```

**Résultat attendu :**
- `#81` → `statut = 'ACCEPTEE'`
- `#82` → `statut = 'EN_ATTENTE'` (la transaction concurrente a été annulée sans corrompre la base)

### Nettoyage
```sql
DELETE FROM reservation WHERE id_reservation IN (81, 82);
```

---

## 2. Protocole automatisé (Python / `psycopg 3`)

Le script `tests/P5_M5_M6_salles_rve/test_concurrence.py` ouvre **2 connexions indépendantes** synchronisées via une barrière (`threading.Barrier(2)`) et exécute `sp_traiter_reservation` en parallèle dans deux transactions `SERIALIZABLE`.

```bash
python tests/P5_M5_M6_salles_rve/test_concurrence.py
```

**Sortie attendue :**
```text
[INFO] Salle=1, réservations concurrentes=#81 et #82
  - Session-A: OK
  - Session-B: CONFLICT (23P01: Conflit de réservation : la salle "..." est déjà réservée sur le créneau ...)
[SUCCES] Exactement 1 session a réussi et 1 a reçu une erreur de conflit claire.
```

---

## 3. Vérification des bornes consécutives

Deux réservations **consécutives** (ex. `10:00 → 12:00` puis `12:00 → 14:00`) **doivent toutes les deux être acceptées**, car `tsrange(debut, fin)` utilise l'intervalle semi-ouvert `'[)'` (fin exclue).

---

## 4. Preuves `EXPLAIN ANALYZE` — Volumétrie 10 080 réservations (PostgreSQL 15.20)

Script rejouable : `tests/P5_M5_M6_salles_rve/benchmark_10k.sql` (exécuté dans `BEGIN ... ROLLBACK` sur 10 080 réservations dont 512 `EN_ATTENTE`, après `ANALYZE reservation;`).

| Requête | Sans index (`Seq Scan` forcé) | Avec index P5 | Gain |
| :--- | :--- | :--- | :--- |
| Chevauchement GiST (`id_salle = 5`, `ACCEPTEE`, `tsrange &&`) | `0.980 ms` (`10 080` lignes filtrées) | **`0.039 ms`** (`Bitmap Index Scan on ex_no_overlap`) | **×25,1** |
| File `EN_ATTENTE` triée par `debut` | `1.032 ms` (`9 568` lignes filtrées) | **`0.254 ms`** (`Bitmap Index Scan on idx_reservation_en_attente`) | **×4,1** |

### Résultat du test d'intégration croisée (`P1 + P2 + P4 + P5`)
- **P1 (`01_`, `02_`, `test_m1_sql.sql`)** : **OK**
- **P2 (`10_`, `11_`)** : **OK**
- **P4 (`30_activites.sql` avec `trg_activite_etat`)** : **OK** (3 anomalies détectées côté P4 à remonter à l'équipe : `etat_bilan` absent dans `31_bilan.sql`, `b.id_bilan` absent dans `32_calendrier_vues.sql`, `id_type` NULL dans `33_jeu_essai_activites.sql`)
- **P5 (`40_`–`43_`, `test_m5_m6_sql.sql` 19/19 dont triggers RG4 & rôle `app_rw`)** : **OK** (compatible avec `trg_activite_etat` de P4)
- **Tests d'intégration HTTP réels (`test_integration_api.py`, zéro mock)** : **OK** (401/403/409/422/200, triggers RG4, protection IDOR `/notifications`)
- **Test de concurrence 2 threads (`test_concurrence.py` / `app_rw` / `SERIALIZABLE`)** : **1 succès / 1 conflit `40001`**

