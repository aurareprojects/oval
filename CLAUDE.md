# Mirror

Réponds en français. Andy veut pouvoir modifier le code lui-même : simple et commenté.
Voir README.md (fichiers, limites, phases) et PROTOCOL.md (à changer avant le code).
Clean-room vis-à-vis d'Alcove. Une seule question à la fois.
Montrer un résultat visible à la fin de chaque phase avant de continuer.

## Règles de l'audit (16/12, voir docs/AUDIT.md)
- Tout changement d'allure touche le Mac ET Android ; les tailles et textes communs vivent dans `design/tokens.json` (`python3 design/gen.py`).
- Un message du protocole se déclare d'abord dans `protocol/messages.json`, puis `python3 protocol/check.py --write`.
- Preuve visuelle : `sh parity/run.sh` avant et après ; règles pures testées par `sh android/test/run.sh`.
- Pas de fichier de plus de 400 lignes sans raison : Mac en extensions (`RemoteServer+*.swift`, `IslandModel+Queue.swift`), Android une classe par rôle.

## Démo du site

`aurare.app/mirror` montre l’app filmée par elle-même (`Sources/Island/Demo.swift`). Après une version qui change l’allure de l’île : `sh demo/render.sh`, puis commiter et pousser `public/mirror-demo/` dans `rawbyaurare`.
