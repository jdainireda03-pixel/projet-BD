-- =============================================================================
-- P1 | Réinitialisation complète de la base (schémas public et audit)
-- Fichier : reset_db.sql
-- Attention : Supprime toutes les données avant ré-exécution de 01_schema.sql
--             et 02_roles_grants.sql via scripts/db/init_db.sh.
-- =============================================================================

DROP SCHEMA IF EXISTS audit CASCADE;
DROP SCHEMA IF EXISTS public CASCADE;

CREATE SCHEMA public;
CREATE SCHEMA audit;
