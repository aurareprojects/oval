# Audit de Mirror (Mac + Android + télécommande web) — 16/12/2026

But : un seul produit, deux (trois) habillages qui se ressemblent au pixel près, du code rangé par fonctionnalité,
zéro doublon, et une base prête pour de nouveaux modes (AirDrop, agenda, notifications). Ce document dit où on en est ;
rien n'a été modifié pour le produire.

## 1. État des lieux

| | Fichiers | Lignes | Plus gros fichiers |
|---|---|---|---|
| Mac (Swift/SwiftUI) | 37 | 6 863 | RemoteServer 644, MediaPlayers 580, IslandModel 537, SettingsWindow 501, AppVolume 454 |
| Android (Java, sans Gradle) | 11 | 3 845 | **Island 1 333**, UpNext 643, RemoteService 469, MainActivity 429, PhoneWatch 333 |
| Télécommande web (PWA) | 3 | 1 351 | remote.js 1 020 |
| Tests automatiques | — | **0** | — |

Trois clients montrent le même lecteur (Mac, Android, web). Le web est une troisième copie de l'interface (lecteur, file,
recherche, réglages) avec ses propres SVG et son propre CSS.

## 2. Écarts visibles Mac ↔ Android (relevés dans le code)

| Élément | Mac | Android | À faire |
|---|---|---|---|
| Barre de recherche | loupe + croix d'effacement, 36 pt, coins 12 | **pas de loupe, pas de croix**, 44 dp, coins 12 | reprendre le dessin du Mac (loupe, croix), même hauteur |
| Ligne de la liste | 40 pt, pochette 30, coins 7 | 54 dp, pochette 40, coins 8 | une échelle commune (rapport téléphone/Mac fixé une fois) |
| Titre de section | 11 pt semi-gras, 50 % | 13 sp medium, 60 % | même style |
| Texte « liste vide » | « Rien de prévu » | « Rien à suivre, ou X ne donne pas sa liste. » | un seul texte |
| Boutons de balayage | 30 pt, largeur de glissé 80 | 34 dp, glissé 86 | mêmes proportions |
| Bouton « revenir en haut » | 26 pt, blanc 22 % | 32 dp, gris #383838 | même dessin |
| Dégradés | 22 haut / 26 bas | 26 / 26, opacité à 20 dp | mêmes valeurs |
| Effet de clic | ressort (0,3 s, amorti 0,65), échelle 0,82 | interpolateur à dépassement, échelle 0,74 | un seul ressort (vrai ressort Android) |
| Heures | 11 pt medium, chiffres fixes, 34/38 | 12 sp mono 600, 40/44 | mêmes |
| Poignée, chevron, glyphes | SF Symbols + `QueueGlyph` | `GlyphDrawable` dessiné à la main | un seul tracé (SVG) généré pour les deux |
| Source | boutons d'icônes des autres apps | pastille « Sur le Mac » + « Reprendre ici » | décider d'un seul modèle de source |
| Absent d'Android | « Lecture depuis… », alertes (batterie, volume), agenda, pages | | à prévoir dans le cadre « modes » |
| Absent du Mac | bascule vers le téléphone (« Reprendre ici »), source téléphone | | à prévoir (protocole) |

## 3. Doublons et logique copiée trois fois

1. **Constantes de dessin** : `Theme.swift` (31 lignes), constantes éparses dans `Island.java` / `UpNext.java`, variables dans `remote.css`. Aucune source commune.
2. **Règles de la file** (« en dernier = après le bloc marqué », pastille, ordre) : `IslandModel.queueMoveLast`, `UpNext.lastIndexFor`, `remote.js`. Trois implémentations.
3. **Couleur de pochette** (`tint`) : Swift, `Now.tintOf` (Java), JS.
4. **Glyphes** (en premier, en dernier, poignée, formes de lecture) : Swift `Path`, Java `Path`, SVG du web.
5. **Format de l'heure, textes français** : recopiés dans chaque client.
6. **Messages du protocole** : `PROTOCOL.md` à la main, un `switch` dans `RemoteServer.swift`, un dans `RemoteService.java`, un dans `remote.js`. Rien ne vérifie qu'ils restent d'accord (c'est ainsi que les pastilles du téléphone ont été oubliées côté Mac).
7. **Recherche** : Deezer en plus de la recherche Apple dans `Search.swift` (décision en attente depuis le 15/12).
8. **Canal de diagnostic** : `crash.note` sert à la fois aux plantages, aux commandes refusées et à « Reprendre ici ».

## 4. Fichiers trop gros / responsabilités mélangées

- **`Island.java` (1 333 lignes)** fait seul : fenêtre et géométrie, animations (ressorts), lecteur, boutons, sources, icônes, ombre du volet, volume, gestes, « Reprendre ici », calibrage. À éclater en 6 à 7 classes.
- **`RemoteServer.swift` (644)** : HTTP, WebSocket, appairage, état, file, recherche, commandes.
- **`IslandModel.swift` (537)** : lecteur, file, recherche, agenda, alertes, pages dans un seul objet.
- `UpNext.java` (643) mélange liste, ligne, recherche, glisser, dégradés, dessins.
- Le moteur d'animation Android (`Spring`) reproduit à la main les ressorts SwiftUI : valable, mais à isoler pour être testable.

## 5. Risques

- **Aucun test** : la moindre refonte peut casser sans qu'on le voie. Il faut d'abord un filet (voir phase 0).
- Android : détours fragiles (réflexion pour `NO_MOVE_ANIMATION`, détection du volet par fenêtres d'accessibilité) à isoler et documenter.
- Android : démo (`--es demo`) et crochets de développement dans `MainActivity` / `RemoteService` à ranger dans une classe `Dev`.
- Le Mac ne peut pas être photographié automatiquement tant qu'il n'a pas d'options de lancement pour les états de design (`--queue`, `--search`…).

## 6. Structure cible

```
protocol/        messages.json (source unique) → PROTOCOL.md, vérifié par les 3 clients
design/          tokens.json (tailles, couleurs, ressorts, textes) → Theme.swift, Tokens.java, tokens.css
                 glyphs/*.svg → Path Swift, Drawable Java, <symbol> web
Mac/Sources/     Core/ (réseau, protocole)  Modes/{Player,Queue,Search,Calendar,Notices,Files}/  Shell/ (fenêtre, ressorts)
Android/src/     core/ (liaison, protocole)  modes/{player,queue,search,files}/  shell/ (fenêtre, géométrie, ressorts)  dev/
```
Un **mode** = une vue + un modèle + les messages qu'il parle. Le lecteur est le premier mode, l'AirDrop (fichiers) le suivant :
la pilule choisit son mode (lecteur, « déposer ici », réception de fichier) au lieu de supposer toujours un lecteur.

## 7. Plan en phases (un résultat visible à la fin de chaque phase)

0. **Filet** : tag git ; options de lancement du Mac pour les états de design ; script qui photographie les mêmes états sur Mac et sur l'émulateur Android et fabrique une **planche comparative** (lecteur, liste, recherche, balayage, volet, pause). *Visible : la planche « avant ».*
1. **Jetons de design communs** + correction des écarts du §2. *Visible : la planche « après », Mac et Android alignés.*
2. **Contrat de protocole** : `protocol/messages.json`, vérification automatique des trois clients, réparation des oublis trouvés. *Visible : un rapport « tous les messages sont gérés partout ».*
3. **Android rangé** : `Island.java` éclaté, logique de choix de source et de file dans des classes pures testées sur le poste, crochets de dev isolés. *Visible : mêmes images, mêmes comportements (planche identique), fichiers < 400 lignes.*
4. **Mac rangé** : `RemoteServer` et `IslandModel` éclatés par mode, tests Swift sur les règles de la file. *Visible : planche identique.*
5. **Cadre des modes** : sélection du mode par le protocole, liste des téléphones reliés. *Visible : la pilule affiche « Déposer ici » avec les téléphones.*
6. **AirDrop** (fichiers en Wi-Fi local, sans cloud) : glisser-déposer sur la pilule Mac, réception en mode fichier sur Android.
7. **Web** : décider du sort de la télécommande web (voir question ci-dessous), puis la ranger ou la retirer.

## 8. Règles à garder ensuite

- Toute modification d'un écran touche **les deux** clients dans le même commit ; la planche de parité sert de preuve.
- Une constante de dessin vit dans `design/tokens.json`, jamais en dur.
- Un message de protocole se déclare d'abord dans `protocol/messages.json`.
- Aucun fichier > 400 lignes sans raison écrite en tête.


## 9. Avancement (16/12)

- **Phase 0 faite** : `parity/run.sh` produit `parity/out/sheet.png` (Mac à gauche, Android à droite : lecteur, pause, liste, balayage). Le Mac se photographie sans fenêtre visible (`Island --snapshot <état> <fichier>`).
- **Phase 1 faite pour le lecteur et la liste** : `design/tokens.json` est la source unique (`python3 design/gen.py` écrit `Tokens.swift` et `Tokens.java`). Preuve de non-changement côté Mac : les 4 images sont identiques au pixel avant/après. Android applique le facteur 1,2 aux valeurs du Mac. Loupe et croix de la recherche ajoutées sur Android, textes de la liste unifiés.
- **Écarts restants** (planche) : pochette de remplacement (note de musique sur Mac, carré gris sur Android), en-tête du lecteur (titre/artiste/barre/boutons encore en dur des deux côtés, pas encore dans les jetons), « Lecture depuis… » absent d'Android, boutons « Sur le Mac » / « Reprendre ici » propres à Android.
- **Télécommande web** : la page de réglages d'Android *est* `web/remote.html` (chargée dans une WebView). On ne peut donc pas supprimer `web/` : on en sépare le lecteur web (à archiver) et on garde la partie réglages et appairage (à terme à refaire en vues natives, ce qui supprime la 4e technologie d'interface).
- **Phase 2 faite** : `protocol/messages.json` + `protocol/check.py` (Mac et Android d'accord) ; tableau généré dans `PROTOCOL.md`.
- **Phase 3 en cours** (Android) : sortis d'`Island.java` (1333 → 1088 lignes) : `Spring`, `BarsView`, `ProgressView`, `Handoff` (« Reprendre ici ») et `SourceChooser` (règles de choix Mac/téléphone, pures, testées par `sh android/test/run.sh`). Planche de parité inchangée. Reste : géométrie de fenêtre, icônes de source, hooks de dev (`Dev`).
- **Phase 4 faite** : `RemoteServer.swift` (644 → 253 lignes) en 5 fichiers (`+Pairing`, `+Socket`, `+Queue`, `+State`) ; `IslandModel.swift` (551 → 387) + `IslandModel+Queue.swift` (file, recherche, glisser). Les 4 images Mac de la planche sont identiques au pixel. Des `private` sont devenus internes (limite de Swift entre fichiers).
- **Phase 5 faite (socle)** : protocole d'abord (`mode`, `phones`, `auth.name` dans `messages.json` et `PROTOCOL.md`), puis Mac : `Modes.swift` (`IslandMode`, `Phone`), `model.mode`, `model.phones`, envoi aux télécommandes à la connexion et au changement. Android 57 envoie son nom à l'`auth` ; il ignore encore `mode` et `phones` (statut « unused », la phase 6 les utilise). Non testé avec un vrai téléphone.
- **Phase 6 faite (Mac → téléphone)** : protocole d'abord (`file_offer`, `file_status`, route `/file/<id>?k=`), Mac : `RemoteServer+Files.swift`, glisser-déposer sur la pilule (`FirstClickHostingView`), carte `FilesCard.swift` (« Déposer pour envoyer à… », état `files` de la planche). Android 58 : `FileReceiver.java` (téléchargement épinglé vers Téléchargements), la pilule s'ouvre sur une carte « Fichier » avec barre d'avancement. Vu en images sur l'émulateur (`--es filedemo`) ; le vrai glisser sur le Mac et le vrai téléchargement ne sont PAS testés. Mise à jour (Android 59) : cartes refaites (icône du fichier, nom coupé au milieu, jauge, pourcentage), envoi téléphone → Mac par le menu « Partager » d'Android (`ShareActivity`, `FileSender`, `POST /upload`, dossier Téléchargements du Mac, « Afficher dans le Finder »), bouton « Ouvrir » sur le téléphone. L'envoi téléphone → Mac n'est pas testé de bout en bout. Ensuite : dossiers envoyés en .zip (`ditto`), plusieurs téléphones = une colonne chacun sur la carte, le fichier ne part qu'à celui visé. Phase 7 (archiver le lecteur web) volontairement NON faite : la page de réglages d'Android est le même `remote.html`/`remote.js` (1020 lignes mêlées), trop risqué sans pouvoir tester les réglages sur le téléphone.
- **17/12 (retours d'essai)** : seule la connexion qui donne son nom est un téléphone (la page de réglages ne l'est plus), nom = celui donné au téléphone ; carte fichiers plein cadre (plus de défilement, pages ni liste dessous) ; Annuler / Fermer des deux côtés + anti-blocage 25 s ; shuffle : la file « À suivre » est relue 0,8 s et 2,5 s après le changement (Mac, téléphones, et file du téléphone Android) ; page Réglages « Qualité audio » (sortie, fréquence, profondeur, volume, Mirror dans le chemin du son, verdict) + mode audiophile (plus aucun fondu ni volume général, `AppVolume` se retire) ; outils `Island --audio` et `Island --queue`. Le shuffle n'a pas pu être vérifié en vrai (Music était en pause).
- **À faire** : fin de la phase 3 (géométrie de fenêtre d'Island.java), phases 5 à 7 (rangement Mac, cadre des modes, AirDrop, web).

- 15/12 : les réglages du téléphone voyagent dans l'appli (`assets/`, servis par `shouldInterceptRequest`) : ils s'ouvrent sans le Mac. Non testé sur un vrai téléphone appairé.

## Audit du 17/12/2026 (1.2.71 et 1.2.72)

Relu : file et recherche des deux côtés, pilotes Deezer et Apple Music, serveur et liaison du téléphone, fichiers, notifications ; planche Mac / Android ; recherche mécanique du code mort.

Corrigé :
- Bouton lecture/pause et gestes « suivant / précédent » du Mac : ils visaient le Mac quand l'îlot montrait le téléphone (`playerToggle` n'était appelé nulle part).
- Deezer qui décroche : « À suivre » restait verrouillé jusqu'au redémarrage ; une recherche pouvait charger sans fin.
- Serveur : un minuteur et un écouteur de volume de plus à chaque changement de réseau.
- Recherche gardée : ses résultats étaient utilisables après un changement d'app (numéros Apple envoyés à Deezer).
- Reconnexion : file d'il y a des heures et agenda de la veille envoyés au téléphone.
- Android : graisses de la liste et des temps, champs de saisie en Roboto au lieu d'Inter ; recherche en attente derrière les lancements.
- Doublon : « Deezer ou Apple Music ? » était écrit deux fois (îlot et télécommande), une seule fois maintenant (`IslandModel+Queue`).

Vu et pas touché (rien d'urgent) :
- `Island.java` (1 900 lignes) et `UpNext.java` (1 500) dépassent largement la règle des 400 lignes : à découper dans un chantier à part, sans autre changement en même temps.
- `deezerTrack` (Android) prend le premier résultat quand il ne trouve pas le titre exact : peut lancer une autre version.
- `PhoneQueue.handle` vise le lecteur actif du téléphone, pas forcément l'app que le Mac affiche, si deux apps de musique sont ouvertes.
- Une notification ouverte en grand ne se referme plus d'un clic (le clic ouvre son app).

## Rangement du 17/12/2026 (1.2.84)
- `Island.java` (2 005 lignes) en 8 fichiers, `UpNext.java` (1 584) en 5 + 3 dessins, gros `.swift` en extensions. Vérifié : 125 états du Mac identiques au pixel, 4 états Android identiques.
- Corrigé depuis la liste « vu et pas touché » : `deezerTrack` (1.2.83), commande de file du Mac qui visait le lecteur actif du téléphone (1.2.84).
- Restent au-dessus de 500 lignes : `PhoneQueue.java`, `RemoteService.java`, `NotifCard.java`, `MainActivity.java`, `MediaPlayers.swift`.
- Restent ouverts : une notification ouverte en grand ne se referme pas d'un clic (choix de comportement) ; archiver le lecteur web (phase 7) ; crochets de démo dans une classe `Dev`.
