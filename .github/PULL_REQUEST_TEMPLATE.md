## Description

<!-- Décrivez brièvement les changements de votre branche feature/Pn-module -->

## Membre et module

- Membre : `P1` / `P2` / `P3` / `P4` / `P5` / `P6`
- Module(s) : `M1`..`M10`
- Branche source : `feature/Pn-...` -> cible : `develop` (ou `main` pour release)

## Relecture croisée assignée

- [ ] P1 relit P4 et P5
- [ ] P3 relit P2 et P6
- [ ] P2 relit P3
- [ ] P4 relit P6
- [ ] P5 relit P1

## Vérifications

- [ ] Scripts SQL numérotés, idempotents et conformes aux conventions (`snake_case`, `id_<table>`, `fk_<table>_<ref>`, `idx_<table>_<colonne>`)
- [ ] Jeu d'essai et tests d'acceptation exécutés et validés
- [ ] Documentation du module mise à jour dans `docs/Pn_.../`
