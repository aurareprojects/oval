# Island

Un îlot façon Dynamic Island pour Mac (puis Windows), avec télécommande sur téléphone.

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
certificat une seule fois, puis « Ajouter à l'écran d'accueil ». Trois onglets :
lecture, à suivre, bibliothèque. Si la page ne s'ouvre pas sur Android : Réglages >
Applis > Chrome > Autorisations > « Appareils à proximité ».

- **File d'attente** : exacte pour ce qui est lancé depuis le téléphone (Island
  enchaîne lui-même, petit blanc possible entre deux titres). Titres de la
  bibliothèque seulement, pas le catalogue complet.
- **Adresse du Mac** : si elle change, le certificat change aussi. La fixer dans
  les réglages de la box (bail DHCP réservé).

## Télécommande (14/12/2026)

`web/remote.html` (structure), `web/remote.css` (apparence, couleurs en haut), `web/remote.js`
(comportement). Balayer un titre vers la droite : « Ensuite » ou « À la fin » ; un grand
balayage met directement « Ensuite ». Pochettes : `Sources/Island/Covers.swift` (Music, sinon
le catalogue d'Apple, qui reçoit alors titre et artiste ; cache dans `~/Library/Caches/Island`).

## Demandé, pas encore fait

- Photos d'artistes (aujourd'hui : pochette d'un de leurs albums), paroles.
- File d'attente plus fiable.
- Stations et catalogue Apple Music (il faudrait un compte développeur Apple).
- Miniature YouTube nette (Dia ne donne qu'une image de 150 × 83 au système).

## Partager vers Island

Apple Music sur le téléphone → appui long sur un titre ou un album → Partager → Island : le Mac
le joue depuis sa bibliothèque (sinon il ouvre la page dans Music). Le téléphone ne lit rien.
Code : `Sources/Island/SharedLink.swift` et `ShareActivity.java`.

Le « mode miroir » (lire sur le téléphone, sortir sur le Mac) a été essayé puis retiré : Apple
n'autorise qu'une lecture à la fois par compte et coupait le Mac.

## Une seule musique à la fois

La dernière lancée gagne (`Sources/Island/OneAtATime.swift`, réglage dans Préférences → Général).
Journal : `~/Library/Logs/Island.log`.

## Plusieurs écrans

Une fenêtre par écran (`IslandController.swift`) : encoche sur le MacBook, pilule façon
iPhone ailleurs (tailles dans `Theme.swift`). Préférences → Général : écrans et forme.
