# Mac (Swift, `Sources/Island/`)

Les grosses classes sont réparties en extensions, un fichier par rôle (`Classe+Role.swift`).

| Sujet | Fichiers |
|---|---|
| Démarrage, menus, mises à jour | `main.swift`, `AppDelegate`, `Updates` |
| La fenêtre : une par écran, souris, survol, défilement | `IslandController`, `IslandWindow` |
| L'état de l'îlot | `IslandModel` (état), `+Commands` (lecture, pause, suivant, favori, barre), `+Queue` (file, recherche, historique), `+QueueGestures` (balayer, glisser une ligne) |
| Le dessin | `IslandView`, `ExpandedContent` (lecteur ouvert), `UpNextPanel` (la liste), `UpNextRows` (ses lignes), `UpNextAlbums` (cartes d'albums), `NotchShape`, `TrackSwap`, `LosslessWave`, `Notice` |
| Tailles, couleurs, textes | `Tokens` (généré par `design/gen.py`), `Theme`, `Tr`, `TrEnglish` |
| Qui joue | `MediaPlayers` (arbitrage), `+Read` (AppleScript Music / Spotify), `+Album`, `SystemSource`, `NowQueue`, `LocalSources`, `Sources` (autres sources en pause), `LastPlayed` |
| Une seule musique à la fois | `OneAtATime` (qui coupe qui), `SoundWatch` (apps qu'on n'entend que), `SoundRules` (**ce qui compte comme une lecture, règles pures testées**), `AudioOutputs`, `PagePause` (navigateurs) |
| Volume, son | `AppVolume` (fondus, volume par app), `Tap` (branchement Core Audio), `Audio`, `AudioQuality`, `OutputChoice`, `HudKeys` |
| Deezer | `DeezerPilot`, `DeezerLink`, `DeezerButtons`, `DeezerHeart`, `DeezerCover`, `web/deezer-bridge.js` |
| Spotify | `SpotifyLikes` |
| Recherche, lancer un album | `Search`, `Search+Albums`, `MusicLaunch`, `ArtFetch` |
| Ouvrir l'album ou l'artiste | `OpenSource` |
| Le téléphone | `RemoteServer` puis `+Pairing`, `+Socket` (messages), `+State`, `+Queue`, `+Handoff` (passer la musique), `+Files` (fichiers), `PairingWindow`, `Certificate`, `Modes` |
| Notifications, agenda, batterie | `Notifs`, `BannerWatch`, `OpenChat`, `Agenda`, `CalendarColumn`, `Battery` |
| Fichiers glissés | `FilesCard` |
| Préférences | `SettingsWindow` (la fenêtre), `SettingsPages` (les pages), `SettingsUI` (les briques), `Settings` (les valeurs) |
| Images de design et démo du site | `Snapshot`, `Parts`, `PartsStates` |

## Vérifier
- `sh tests/run.sh` : règles pures du Mac (un fichier sans dépendance + son test).
- `swift build -c release`.
- Preuve « rien n'a bougé à l'écran » : `ISLAND_LANG=en .build/release/Island --parts ../raw/.workbench/mirror-page/assets <dossier>` avant et après (3 min), puis comparer les PNG octet par octet. Les états `search-*` bougent seuls (curseur) : faire deux rendus « avant » et ignorer ce qui diffère entre eux.
