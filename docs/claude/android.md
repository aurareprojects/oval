# Android (Java sans Gradle, `android/src/app/aurare/island/`)

`Island` et `UpNext` sont découpées en étages : une chaîne de classes, chacune étend la précédente.
Les champs sont tous dans la classe `…Base`, avec la liste (`abstract`) de ce que les étages du dessus fournissent.
On ne crée que `Island` et `UpNext`. Une nouvelle méthode va dans l'étage de son sujet ; si un étage plus bas doit l'appeler, l'ajouter aux `abstract` de la base.

## L'îlot (`Island`)
| Étage | Fichier | Sujet |
|---|---|---|
| 1 | `IslandBase` | champs, constructeur |
| 2 | `IslandLink` | ce qui arrive du Mac et du téléphone, ce qu'on leur dit, quelle source on montre |
| 3 | `IslandCards` | carte « Fichier », arrivée de la fenêtre, icône de la source |
| 4 | `IslandVolume` | s'effacer, volume, se cacher, trou de la caméra |
| 5 | `IslandViews` | construction des vues et gestes |
| 6 | `IslandDraw` | dessiner ce qui joue, carte de notification |
| 7 | `IslandMotion` | ouvrir / fermer, taille de la fenêtre, clavier |
| 8 | `Island` | messages de la file, choix de l'appareil, boutons du lecteur |

## « À suivre » (`UpNext`)
| Étage | Fichier | Sujet |
|---|---|---|
| 1 | `UpNextBase` | champs, construction de la page |
| 2 | `UpNextHistory` | « Précédemment », cartes d'albums |
| 3 | `UpNextData` | recherche, file qui arrive, ajouts montrés tout de suite |
| 4 | `UpNextRows` | dessin de la liste et d'une ligne, balayages |
| 5 | `UpNext` | déplacer, épingler, pochettes, poignée |

Dessins à la main : `GlyphDrawable`, `SearchGlyph`, `ChevronDrawable`.

## Le reste
| Sujet | Fichiers |
|---|---|
| Services Android | `IslandService` (accessibilité : la fenêtre), `RemoteService` (liaison avec le Mac), `SystemReceiver`, `MainActivity` (réglages, appairage, démos) |
| Liaison | `Link`, `Tunnel`, `Pin`, `MacFinder` (retrouve le Mac par Bonjour si son IP change, accepté seulement avec la même empreinte) |
| Service d'accessibilité coupé | `AccessAlert` (message à l'ouverture + notification) ; cause et diagnostic : mémoire `project-mirror-link-access-2312`, `dumpsys accessibility` (Bound / Crashed) |
| Lecteurs du téléphone | `PhoneWatch` (qui joue, commandes), `PhoneQueue` (file, recherche, lancer, Apple Music et Deezer), `QueueStart`, `AlbumStart`, `LastPlayed`, `CoverFind`, `Output`, `MicWatch` |
| Quelle source montrer | `SourceChooser` (règles pures, testées) |
| Fichiers | `DropZone`, `Shake`, `FileSender`, `FileReceiver`, `FilePreview`, `ShareActivity`, `SendActivity` |
| Notifications, agenda | `NotifCard`, `NotifsView`, `AgendaView` ; les pages côte à côte (notifications, lecteur, agenda, activités) : `LiveCard` |
| Appel, minuteur, torche… dans la pilule | `Live` (écoute), `LiveRules` (tri, testé), `LiveView` (dessin) ; inventaire : `docs/TELEPHONE.md` |
| Petites vues | `BarsView`, `ProgressView`, `VolumeGauge`, `CoverSwap`, `LaunchShimmer`, `SearchSkeleton`, `Shine`, `Spring` |
| Tailles, textes | `Tokens` (généré), `Type`, `Tr` |
| Divers | `Now`, `Updater`, `CrashLog` |

## Vérifier
- `sh android/build.sh`, `sh android/test/run.sh`, `python3 protocol/check.py`.
- Allure : `sh parity/run.sh` avant et après (émulateur `emulator-5554`). Après une installation, le premier passage est souvent faux (app froide) : le relancer.
