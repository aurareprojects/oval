# Découpage « de base » / « expérimental » (étape 1 : classement, 21/12/2026)

Décision d'Andy (21/12) : **de base, Mirror n'est qu'un lecteur et une télécommande.** Tout ce qui lit les notifications, l'agenda, l'écran ou les autres applis est « expérimental » : éteint, **jamais demandé** tant que la personne ne l'active pas (une phrase dit ce que ça lit). Sur Android, deux fabrications : **Play** (minimale : ces services n'existent pas dans le fichier de l'appli, donc rien à déclarer à Google) et **complète** (téléchargée depuis le Mac, comme aujourd'hui).

## Le socle (de base, aucun droit spécial)
| Fonction | Mac | Android | Droit |
|---|---|---|---|
| Lecteur de l'îlot (lecture, file, recherche, pochette, qualité) pour Apple Music / Deezer / Spotify | `MediaPlayers`, `DeezerPilot`, `MusicLaunch` | — | macOS : **Automatisation** (Music, Spotify) ; Deezer sans droit |
| Télécommande sur le téléphone (lecteur, « À suivre », volume du Mac) | `RemoteServer*` | `MainActivity` + page `web/remote.*`, `RemoteService`, `Tunnel` | Mac : **Réseau local** ; Android : internet, réseau local (Android 17), service au premier plan (garde le lien), notification du service |
| Appairage par QR / code | `PairingWindow` | `MainActivity` | caméra non utilisée (le QR s'ouvre avec l'appli photo) |
| Fichiers Mac ↔ téléphone | `RemoteServer+Files`, `FilesCard` | `ShareActivity`, `FileSender`, `FileReceiver` | aucun (le menu « Partager » d'Android) |
| Langue, aspect du lecteur, préférences | `Settings*` | `web/remote.*` | aucun |

## Expérimental (éteint par défaut, activable une par une)
| Fonction | Mac (droit macOS) | Android (droit / service) | Aujourd'hui par défaut |
|---|---|---|---|
| Notifications dans l'îlot | `BannerWatch`, `Notifs` (**Accessibilité**) | `PhoneWatch` (**accès aux notifications**), `NotifCard` | **allumée** (`notifications`, `closeBanners`) → à éteindre |
| Agenda | `Agenda` (**Calendrier**) | `AgendaView` | **allumé** et demande l'accès au lancement (`calendar`) → à éteindre |
| Îlot flottant sur le téléphone (pilule, volume, ouvrir par-dessus les apps) | — | `IslandService` (**accessibilité**), `SYSTEM_ALERT_WINDOW`, `IslandVolume` | présent dès l'appairage |
| Le téléphone qui joue dans l'îlot du Mac, passer la musique d'un appareil à l'autre | `RemoteServer+Handoff` | `PhoneWatch`, `PhoneQueue`, `SourceChooser` (**accès aux notifications**) | actif |
| Activités du téléphone (appel, minuteur, torche, micro, caméra, enregistrement d'écran, Maps, partage de connexion) | — | `Live*`, `MicWatch` (accès aux notifications pour la plupart) | actif |
| Écouteurs (nom, batterie) | `AudioOutputs` (rien de plus) | `Live.earLevel` (**appareils à proximité** / Bluetooth) | actif |
| « Remplacer l'affichage d'Android », badge HiFi Deezer lu à l'écran | — | `OneUi`, `IslandService.startGuide` (**accessibilité**) | actif |
| Remplacer volume et luminosité de macOS, touches | `HudKeys` (**Accessibilité**, tap clavier) | — | **allumé** (`replaceHud`) → à éteindre |
| Une seule musique à la fois, pause au micro, pause d'une page web | `OneAtATime`, `PagePause`, `SoundWatch` (**Accessibilité**, micro) | `RemoteService` | **allumé** (`oneAtATime`, `pauseOnMic`) → à éteindre |
| Volume d'une app, fondus (« audiophile ») | `AppVolume` (**audio du système, micro**) | — | éteint déjà |
| Favori Spotify, boutons Deezer, ouvrir une source | `DeezerButtons`, `OpenSource`, `MediaPlayers+Read` (**Accessibilité**) | — | actif si accordé |
| Mise à jour de l'appli depuis le Mac | `Updates` | `Updater` (**installer des applis**) | actif ; **Play : absente** (Google Play s'en charge) |

## Ce que l'étape 2 en tire (fabrication de l'APK)
- **Play** : sans `IslandService`, `PhoneWatch`, `SYSTEM_ALERT_WINDOW`, `REQUEST_INSTALL_PACKAGES`, `UPDATE_PACKAGES_WITHOUT_USER_ACTION`, `BLUETOOTH_CONNECT`. Reste : internet, état du réseau, réseau local, service au premier plan, notifications de Mirror.
- **Complète** : tout, mais **chaque fonction est éteinte tant que la personne ne l'a pas activée** dans « Fonctions expérimentales », et c'est là que le droit est demandé.
- Le code partagé doit tolérer l'absence de ces services (`IslandService.instance == null`, `PhoneWatch` absent) : à vérifier classe par classe.

## Points à trancher avant de coder
1. Sans l'accès aux notifications, le téléphone ne dit plus ce qui joue sur lui : en version Play, la télécommande ne pilote que le Mac (la « sortie » du son vers le téléphone disparaît). Accepté ?
2. Le service au premier plan de type `mediaPlayback` : Google Play demande de justifier ce type ; le type `connectedDevice` convient mieux à « lien avec le Mac » (à tester sur le S25).
3. Mac : éteindre par défaut notifications, agenda, volume/luminosité, une seule musique à la fois, pause au micro. Pour ceux qui sont déjà installés, garder leur réglage actuel (on ne touche qu'aux nouvelles installations).
