# Découpage « de base » / « expérimental » (étape 1 : classement, 21/12/2026)

Décision d'Andy (21/12) : **de base, Mirror n'est qu'un lecteur et une télécommande.** Tout ce qui lit les notifications, l'agenda, l'écran ou les autres applis est « expérimental » : éteint, **jamais demandé** tant que la personne ne l'active pas (une phrase dit ce que ça lit). Sur Android, deux fabrications : **Play** (minimale : ces services n'existent pas dans le fichier de l'appli, donc rien à déclarer à Google) et **complète** (téléchargée depuis le Mac, comme aujourd'hui).

## Le socle (de base, aucun droit spécial)
| Fonction | Mac | Android | Droit |
|---|---|---|---|
| Lecteur de l'îlot (lecture, file, recherche, pochette, qualité) pour Apple Music / Deezer / Spotify | `MediaPlayers`, `DeezerPilot`, `MusicLaunch` | — | macOS : **Automatisation** (Music, Spotify) ; Deezer sans droit |
| Télécommande sur le téléphone (lecteur, « À suivre », volume du Mac) | `RemoteServer*` | `MainActivity` + page `web/remote.*`, `RemoteService`, `Tunnel` | Mac : **Réseau local** ; Android : internet, réseau local (Android 17), service au premier plan (garde le lien), notification du service |
| Appairage par QR / code | `PairingWindow` | `MainActivity` | caméra non utilisée (le QR s'ouvre avec l'appli photo) |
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
| **Fichiers Mac ↔ téléphone** (décidé 21/12 nuit) | `RemoteServer+Files`, `FilesCard`, réglage `files` | `ShareActivity` (entrée du menu Partager activée seulement si `exp.files`), `FileSender`, `FileReceiver` | **éteint** (les deux côtés) |
| Mise à jour de l'appli depuis le Mac | `Updates` | `Updater` (**installer des applis**) | actif ; **Play : absente** (Google Play s'en charge) |

## Ce que l'étape 2 en tire (fabrication de l'APK)
- **Play** : sans `IslandService`, `PhoneWatch`, `SYSTEM_ALERT_WINDOW`, `REQUEST_INSTALL_PACKAGES`, `UPDATE_PACKAGES_WITHOUT_USER_ACTION`, `BLUETOOTH_CONNECT`. Reste : internet, état du réseau, réseau local, service au premier plan, notifications de Mirror.
- **Complète** : tout, mais **chaque fonction est éteinte tant que la personne ne l'a pas activée** dans « Fonctions expérimentales », et c'est là que le droit est demandé.
- Le code partagé doit tolérer l'absence de ces services (`IslandService.instance == null`, `PhoneWatch` absent) : à vérifier classe par classe.

## Décisions d'Andy (21/12)
1. **Le pont Mac ↔ téléphone (« comme Connect ») reste dans l'édition Play.** Android ne dit ce qui joue sur le téléphone qu'à une appli qui a l'accès aux notifications : `PhoneWatch` reste donc déclaré en Play, mais **ne lit que les lecteurs de musique**, et le droit n'est demandé qu'au moment où la personne active « Pont avec le téléphone » (jamais à l'installation). Les notifications elles-mêmes restent expérimentales. Risque Google Play : cet accès est examiné ; justification : sans lui, aucun appareil de ce type ne sait ce qui joue (à relire dans la règle Play en vigueur avant d'envoyer).
2. Type du service au premier plan : à moi de choisir (`connectedDevice` visé, testé sur le S25).
3. **Tout repart de zéro** (nouvelle installation et mises à jour : les réglages expérimentaux repartent éteints), sauf le calage de la pilule, qui devient un réglage par défaut livré avec l'appli (valeurs d'Andy) pour le retrouver.

## Fait (étape 2, 21/12)
- `sh android/build.sh play` fabrique `android/island-play.apk` (manifeste `AndroidManifest.play.xml`, dérivé du complet) : 6 droits (internet, état du réseau, réseau local, service au premier plan, notifications de Mirror), plus le service d'accès aux notifications. Pas d'accessibilité, pas de fenêtre par-dessus les apps, pas d'installation de mises à jour, pas de Bluetooth.
- `Edition.full(ctx)` reconnaît l'édition au manifeste ; la vérification de mise à jour et la demande Bluetooth ne se font qu'en édition complète.
- Reste de l'étape 2 : que tout le code tolère l'absence de `IslandService` (jamais testé), type du service au premier plan, `PhoneWatch` limité aux lecteurs tant que « Notifications » est éteint.

## Fait (étapes 2 à 4, 21/12, version Android 189)
- **Édition Play** (`sh android/build.sh play` → `island-play.apk`) : internet, état du réseau, réseau local, service au premier plan, notifications de Mirror + l'accès aux notifications **pour le pont uniquement** (`Experiments.followed` : Apple Music, Deezer, Spotify, Tidal, YouTube Music, Amazon Music, SoundCloud). Pas de service d'accessibilité, pas de fenêtre par-dessus les apps, pas d'installation, pas de Bluetooth. Essayée sur le S25 : installe, reste connectée au Mac, aucun onglet « Expérimental ».
- **Édition complète** : onglet Réglages › **Expérimental** (notifications dans l'îlot, activités du téléphone, vidéos / vocaux / autres apps, îlot au-dessus de la barre d'état, îlot par-dessus les apps, position de la pilule, Samsung). Tout éteint au départ ; l'accès aux notifications s'ouvre quand on allume une de ces lignes ; la permission Bluetooth quand on allume les activités.
- **Remise à zéro** : une fois, à la première ouverture de cette version (`edition.reset`), Android et Mac. **Pilule** : tes valeurs (x 1, y 4, largeur −16, hauteur −4) sont le réglage par défaut livré (`Experiments.nudge`) ; « Remettre par défaut » y revient.
- **Accueil** : à la première ouverture, deux phrases avant les demandes Android (réseau local, notifications), puis la demande ; rien si tout est déjà accordé.
- **Mac** : éteints par défaut notifications, fermer la bannière, calendrier, remplacer volume / luminosité, une seule musique à la fois, pause au micro ; chaque page concernée porte « Expérimental, éteint par défaut ». Le Mac ne demande plus aucun droit au premier lancement hors Automatisation et Réseau local (à vérifier sur un Mac neuf).
- **Pas fait / à vérifier** : le Mac n'a pas été relancé avec la nouvelle version (build seulement) ; installation neuve sur un téléphone vierge (j'ai gardé ton appairage) ; le type du service au premier plan reste `mediaPlayback` (le passage à `connectedDevice` demande d'essayer la lecture longue, non fait) ; la page d'accueil sur le Mac pour un premier lancement n'est pas refaite ; l'Oppo n'est pas branché ; `Notifs`, `Agenda` et `OneAtATime` du Mac vérifiés par la lecture seulement.

## Suite du 21/12 après-midi (Android 190)
- **Mac : une page « Expérimental »** (`ExperimentalPage.swift`) regroupe : autres sources (vidéos et sites : YouTube, navigateurs), notifications + bannière, calendrier, une seule musique à la fois, pause au micro, remplacer volume et luminosité. De base l'îlot du Mac ne montre que les apps de musique (`IslandModel.isMusicApp`) ; `otherSources` allume le reste. Cause de « je vois toujours YouTube » : l'app lancée était l'ancienne version.
- **Téléphone : la page Expérimental montre aussi ces réglages du Mac** (liés : `prefs_set`, `otherSources`, `calendar`, `replaceHud` ajoutés à la liste), dans les deux éditions ; les groupes propres à Android (notifications, activités, îlot) n'apparaissent que dans l'édition complète.
- **Îlot collant** : en défilant les réglages du téléphone, l'emplacement de la pilule reste collé en haut (`#liveSlot` sticky). À voir en vrai.
- **Un seul APK à donner pour les essais : `dist/Mirror.apk`** (l'édition complète : rien de sensible n'est demandé à l'installation, tout est éteint tant qu'on n'allume pas). `dist/Mirror-Play.apk` ne sert que pour Google Play, plus tard.

## Corrections du 21/12 soir (Android 191)
- **Pause au micro et « une seule musique à la fois » reviennent dans le socle** (allumées par défaut, page Son, Mac et téléphone) : elles marchent sans droit pour Music / Spotify / Deezer ; seule la pause d'une page web demande l'Accessibilité et s'en passe sans. Mon classement était faux.
- **Calendrier : seulement dans Expérimental** (Mac et téléphone) ; la page « Calendrier » n'existe plus, ses réglages s'affichent sous l'interrupteur quand il est allumé.
- **Appareils (Mac)** : liste des téléphones appairés (nom gardé avec le jeton, `phoneNames`), « Oublier » un par un, « Oublier tous » seulement s'il y en a plusieurs.
- **Îlot du téléphone dans les réglages** : retourne derrière la caméra dès qu'on défile (plus de collage dans la page).
- **Placeholder** : barres et pochette violettes quand rien n'a encore joué (page de réglages du téléphone). Reste : la pilule native Android et le Mac, à passer en violet aussi.
- **Cause de « l'îlot a disparu du téléphone »** : l'installation de l'édition Play (sans service d'accessibilité) a fait désactiver le service par Android ; réactivé par `adb settings` le 21/12. Ne jamais tester l'édition Play sur le S25 sans prévenir : la remettre coûte ce réglage.
