# Oval

Un îlot façon Dynamic Oval pour Mac (puis Windows), avec télécommande sur téléphone.

## Volume général

Avec une carte son à molette, macOS n'a plus de volume. Les touches du clavier et le
curseur du téléphone règlent alors **le volume général de Oval** (`AppVolume.swift`,
« tap » Core Audio, macOS 14.2+), appliqué à tout le Mac. Ableton, Logic, DaVinci et
les applis d'appel restent en direct. Oval reste branché tant qu'un son est ouvert,
même à 100 % (se brancher en pleine lecture fait un clic), et se retire 30 s après le
silence ; si elle quitte, le son repart tel quel vers la carte. Première fois : macOS demande à
enregistrer le son du Mac et le micro (la carte est aussi un micro) ; rien n'est
enregistré.

## Lancer

    ./build.sh            # met à jour /Applications/Island.app et la relance
    ./android/build.sh    # appli du téléphone ; augmenter android/VERSION pour la publier

Les outils en ligne de commande d'Apple suffisent. Pour quitter : l'icône pilule
dans la barre des menus. `open /Applications/Island.app --args --expanded` démarre déplié.
Quitter Alcove pendant les essais : il passe par-dessus.

## Fichiers (`Sources/Island/`)

| Fichier | Rôle |
|---|---|
| `Theme.swift` | **tailles, coins, ressorts, couleur** : commencer ici |
| `IslandView.swift` | l'îlot : forme, pochette, barres audio |
| `ExpandedContent.swift` | titre, progression, boutons |
| `IslandModel.swift` | ce qui joue et les commandes |
| `MediaPlayers.swift` | choix de la source ; Apple Music et Spotify (AppleScript) |
| `RemoteServer.swift`, `PairingWindow.swift`, `web/remote.html` | télécommande téléphone |
| `SystemSource.swift` | la source active du système (`vendor/mediaremote-adapter`, BSD-3) |
| `Settings.swift`, `SettingsWindow.swift` | préférences |
| `IslandController.swift` | la fenêtre, la souris, l'écran |
| `NotchShape.swift` | la silhouette noire |

## Choix et limites

- Pas de `@State` ni `#Preview` : ils demandent Xcode complet.
- Design : on suit l'allure d'Alcove (natif Apple). Clean-room : uniquement ce qui
  se voit à l'écran, ni son code ni ses images. Le design Aurare attendra.
- Now playing (phase 3) : sur macOS 27.2, MediaRemote répond via `osascript`
  (titre, artiste, durée, position, app ; testé le 13/12/2026, sans la pochette).
  Piste pour la pochette et les commandes : `ungive/mediaremote-adapter`
  (BSD-3, à revérifier avant de l'intégrer). The Boring Notch est en GPL-3 :
  s'en inspirer, ne pas copier son code.

## Phases

- [x] 1. Projet + `PROTOCOL.md`
- [x] 2. Îlot replié / étendu animé (contenu de démo)
- [x] 3. Now playing + contrôles : source active du système, extras pour Music et Spotify
- [x] 4. Serveur WebSocket local + Bonjour
- [x] 5. Appairage (QR/PIN) + sécurité
- [x] 6. PWA téléphone
- [ ] 7. Calendrier (EventKit)
- [ ] 8. Réglages, HUD volume/luminosité
- [ ] 9. Windows
- [ ] 10. (Option) lecteur sur téléphone / MusicKit

## Téléphone

**Appli Android** (`android/`) : volume par les boutons, lecteur dans les notifications,
certificat inclus, mise à jour à l'ouverture depuis le Mac. L'APK se télécharge sur la
page du QR code. La clé de signature est dans `~/Library/Application Support/Island/`.

Sans l'appli : menu pilule > Préférences > Téléphone > « Connecter un téléphone », scanner (même Wi-Fi), suivre la page :
certificat une seule fois, puis « Ajouter à l'écran d'accueil ». Si la page ne s'ouvre pas sur
Android : Réglages > Applis > Chrome > Autorisations > « Appareils à proximité ».

- **Adresse du Mac** : si elle change, le certificat change aussi. La fixer dans
  les réglages de la box (bail DHCP réservé).

## Télécommande

Un seul écran : le lecteur, avec « À suivre » en glissant vers le haut. `web/remote.html`,
`web/remote.css`, `web/remote.js`. La télécommande suit ce qui joue sur le Mac, quelle que soit
l'app ; elle ne parcourt aucune bibliothèque.

**La file** vient de macOS (`queue/QueueBridge.m`, fonctions privées de MediaRemote, chargées dans
`/usr/bin/perl`) : Music la donne et accepte qu'on la réordonne. Les autres apps ne la donnent
pas forcément. Les pochettes viennent aussi de macOS.

La version d'avant (bibliothèque, recherche, playlists, partage) : étiquette git `avant-lecteur-seul`.

## Une seule musique à la fois

La dernière lancée gagne (`Sources/Island/OneAtATime.swift`, réglage dans Préférences → Général).
Journal : `~/Library/Logs/Island.log`.

Music, Spotify et Deezer sont mis en pause directement. Pour le reste (YouTube dans
le navigateur, un fichier en aperçu…), macOS ne permet pas de viser l'app : Oval
coupe son son aussitôt (`AppVolume.swift`), puis, dans un navigateur, appuie sur le
bouton « Pause » de la page (`PagePause.swift`, accès Accessibilité, onglet affiché
seulement). Sans bouton trouvé, l'app reste muette jusqu'à ce qu'on la mette en
pause ou qu'on la relance.

Les autres sources en pause apparaissent à côté du nom de l'app (icônes dans l'îlot,
pastilles sur le téléphone) : un clic les reprend. Une musique coupée par une vidéo
repart seule 4 s après la fin ou la pause de la vidéo (réglable). Avec une carte son
à molette, les touches volume du clavier règlent l'app qui joue, barre dans l'îlot,
par crans de 10 %. À 0 % la lecture se met en pause, en remontant elle repart.

Chaque coupure et chaque reprise se fait en fondu. RAW, QuickTime, Aperçu, le Finder
et VLC ne s'annoncent pas à macOS : Oval écoute leur niveau (`SoundWatch.swift`).
Du son coupe la musique ; moins d'une seconde de silence et elle repart (vidéos comprises).

## Plusieurs écrans

Une fenêtre par écran (`IslandController.swift`) : vraie encoche sur le MacBook (toujours), pilule façon
iPhone ailleurs (tailles dans `Theme.swift`). Préférences → Général : écrans et forme.

## Chercher et ajouter depuis le téléphone

Miniatures YouTube : le navigateur n'en donne qu'une toute petite. Oval cherche la vidéo sur
YouTube (même titre et même chaîne) pour afficher la grande ; le titre est donc envoyé à YouTube.

Dans la file (quand Music joue) : un champ de recherche couvre ta bibliothèque, likes d'abord, et
tout Apple Music. Le texte cherché est envoyé à Apple et à Deezer (dont la recherche, publique, trouve et classe mieux). Balayer une ligne vers la droite propose « En premier » ou « En dernier ».

## Lecture sur un autre appareil

Une app qui joue ailleurs (Spotify Connect sur le téléphone, une enceinte…) annonce « lecture » sans
sortir de son sur le Mac. Oval ne l'affiche pas : il garde ce qui joue vraiment ici, et bascule
dès que le son sort du Mac. La règle vaut pour toutes les apps (`LocalSources.swift`). Les boutons de
volume du téléphone restent au téléphone quand le Mac n'a rien. Spotify ne donne pas sa file à
macOS : « À suivre » ne marche qu'avec Apple Music.

## Deezer

Oval ne ferme ni ne relance Deezer. Il se branche sur l'app ouverte (`DeezerLink.swift`) :
il ouvre son inspecteur (signal SIGUSR1), y pose `web/deezer-bridge.js`, puis le referme,
le tout en moins d'une seconde. Il reste une prise locale
(`~/Library/Application Support/Island/deezer.sock`, réservée à ton compte) qui n'accepte
que les appels de `web/deezer-page.js` : file, ajout, aléatoire, répétition, favori.

Si une mise à jour de Deezer ferme l'inspecteur, ou si le réglage « Deezer : file d'attente
et ajout » est coupé, Oval lit et presse seulement les boutons du lecteur par
l'Accessibilité (`DeezerButtons.swift`). La grande pochette vient alors de la recherche
publique de Deezer (`DeezerCover.swift`).

## Spotify : « Lecture depuis »

L'adresse de la playlist ou de l'album en cours est lue dans `list_player_play_request`
(dossier du compte Spotify), le nom d'une playlist dans sa base locale.

## Spotify : pas de « À suivre »

Spotify n'écrit pas la suite sur le disque (en aléatoire, elle n'existe que dans sa mémoire ;
cherché dans tous ses fichiers) : la télécommande cache la liste.

## Le like de Spotify

Spotify n'offre ni l'action « liker » ni l'état du like. Oval lit l'état dans sa base locale
(`SpotifyLikes.swift`, LevelDB, en lecture seule) et presse ⌥⇧B dans Spotify (Accessibilité).
Le raccourci ajoute ET retire : on relit toujours avant de presser. Si une mise à jour de
Spotify change sa base, le cœur disparaît (rien n'est pressé à l'aveugle) ou reste vide.

## Donner Oval à quelqu’un

`./package.sh` fabrique `dist/Island.dmg` (Mac à puce Apple et Intel, macOS 14+, avec l’appli Android
dedans) et `dist/Island.apk`. Sans compte développeur : voir `Lisez-moi.txt`, joint au DMG.

## Publier une version

`./release.sh 1.0.1` construit, étiquette et publie sur GitHub (`aurareprojects/oval`). Les Oval installés
se mettent à jour seuls (voir `Updates.swift`) et le téléphone suit par le Mac. **À sauvegarder** :
le certificat « Island (signature locale) » du trousseau et `~/Library/Application Support/Island/android.keystore`
(+ `android.pass`). Sans eux, plus de mise à jour possible chez personne.
