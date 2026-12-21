# Mirror

Réponds en français. Andy veut pouvoir modifier le code lui-même : simple et commenté.
Voir README.md (fichiers, limites, phases) et PROTOCOL.md (à changer avant le code).
Clean-room vis-à-vis d'Alcove. Une seule question à la fois.
Montrer un résultat visible à la fin de chaque phase avant de continuer.

## Règles de l'audit (16/12, voir docs/AUDIT.md)
- Tout changement d'allure touche le Mac ET Android ; les tailles et textes communs vivent dans `design/tokens.json` (`python3 design/gen.py`).
- Un réglage du Mac que le téléphone doit pouvoir changer s'ajoute dans `design/settings.json`, puis `python3 design/gen.py` (écrit `PhonePrefs.swift`, les lignes de `web/remote.html` entre `GEN:` et leurs traductions) ; page Mac : à la main (`SettingsPages.swift`).
- Un message du protocole se déclare d'abord dans `protocol/messages.json`, puis `python3 protocol/check.py --write`.
- Preuve visuelle : `sh parity/run.sh` avant et après ; règles pures testées par `sh android/test/run.sh`.
- Pas de fichier de plus de 400 lignes sans raison : Mac en extensions (`RemoteServer+*.swift`, `IslandModel+Queue.swift`), Android une classe par rôle.

## Carte des fichiers
Ici seulement l'index. **Avant de toucher à un sujet, lire le fichier de détail**, puis aller droit aux fichiers sans scanner le projet.

| Sujet | Mac (`Sources/Island/`) | Android (`android/src/…/island/`) | Détail |
|---|---|---|---|
| Fenêtre de l'îlot, ouvrir / fermer | `IslandController`, `IslandWindow` | `IslandMotion`, `IslandVolume` | `docs/claude/mac.md`, `android.md` |
| Lecteur (dessin, boutons) | `ExpandedContent`, `IslandModel+Commands` | `IslandViews`, `IslandDraw` | idem |
| « À suivre », recherche, historique | `UpNextPanel`, `UpNextRows`, `UpNextAlbums`, `IslandModel+Queue` | `UpNext*`, `PhoneQueue` | idem |
| Qui joue | `MediaPlayers`, `SystemSource` | `PhoneWatch`, `SourceChooser` | idem |
| Une seule musique à la fois, sons ignorés | `OneAtATime`, `SoundWatch`, `SoundRules` | `RemoteService` | idem |
| Apple Music / Deezer | `MusicLaunch`, `DeezerPilot` | `PhoneQueue` | `docs/PARITE.md` |
| Liaison Mac ↔ téléphone | `RemoteServer+*` | `RemoteService`, `IslandLink` | `PROTOCOL.md` |
| Fichiers (« AirDrop ») | `RemoteServer+Files`, `FilesCard` | `DropZone`, `File*`, `IslandCards` | idem |
| Notifications, agenda | `Notifs`, `Agenda`, `CalendarColumn` | `NotifCard`, `NotifsView`, `AgendaView` | idem |
| Appel, minuteur, torche… dans l'îlot | | `Live`, `LiveRules`, `LiveView` | `docs/TELEPHONE.md` |
| Préférences | `SettingsWindow`, `SettingsPages` | `MainActivity`, `web/remote.*` | idem |
| Tests | `tests/` (`sh tests/run.sh`) | `android/test/` (`sh android/test/run.sh`) | idem |

## Démo du site

Sur `aurare.app/mirror`, l’île n’est pas dessinée en web : ce sont des images que l’app fait d’elle-même (`Parts.swift`, états dans `PartsStates.swift`), animées par la page (`../site/components/landing/mirror/`). `release.sh` les refait et les pousse à chaque version ; à la main : `sh web-demo.sh --push`.

- `FONCTIONNALITES.md` : tout ce que fait l’app, à mettre à jour dans le même commit que la fonctionnalité. `TODO.md` : où on en est, à lire en début de session.

## Règle (Andy, 17/12)
Toute fonction se fait sur **toutes les plateformes** : Mac et Android, Deezer et Apple Music (et les suivantes). Si une plateforme ne le permet pas, le dire avant de livrer.

## Règle (Andy, 18/12) : tout sur les deux, animé en morphing, sans doublon
- Toute fonction ou tout geste va sur Mac ET Android (sauf ce qui n'a aucun sens d'un côté, comme la navigation sur l'ordinateur : le dire), avec **la même animation en morphing** (ressorts `Theme.open` / `close`, fondu + flou) et la même DA : jamais deux états qui se remplacent d'un coup.
- Réutiliser les composants existants, aucun doublon. **Audit à faire à la fin de ce chantier** (composants dupliqués entre écrans, animations, Mac contre Android) pour tout nettoyer.
- Ne jamais laisser tourner l'émulateur Android ou un banc lourd après un test : il écrase le Mac d'Andy (18/12 : 545 % de CPU, tout le Mac laggait).
