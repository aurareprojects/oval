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

Sur `aurare.app/mirror`, l’île n’est pas dessinée en web : ce sont des images que l’app fait d’elle-même (`Parts.swift`, états dans `PartsStates.swift`), animées par la page (`rawbyaurare/components/landing/mirror/`). `release.sh` les refait et les pousse à chaque version ; à la main : `sh web-demo.sh --push`.

- `FONCTIONNALITES.md` : tout ce que fait l’app, à mettre à jour dans le même commit que la fonctionnalité. `TODO.md` : où on en est, à lire en début de session.

## Règle (Andy, 17/12)
Toute fonction se fait sur **toutes les plateformes** : Mac et Android, Deezer et Apple Music (et les suivantes). Si une plateforme ne le permet pas, le dire avant de livrer.
