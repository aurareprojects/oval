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

Sans l'appli : menu pilule > « Connecter mon téléphone », scanner (même Wi-Fi), suivre la page :
certificat une seule fois, puis « Ajouter à l'écran d'accueil ». Trois onglets :
lecture, à suivre, bibliothèque. Si la page ne s'ouvre pas sur Android : Réglages >
Applis > Chrome > Autorisations > « Appareils à proximité ».

- **File d'attente** : exacte pour ce qui est lancé depuis le téléphone (Island
  enchaîne lui-même, petit blanc possible entre deux titres). Titres de la
  bibliothèque seulement, pas le catalogue complet.
- **Adresse du Mac** : si elle change, le certificat change aussi. La fixer dans
  les réglages de la box (bail DHCP réservé).

## Demandé, pas encore fait (14/12/2026)

- Interface du téléphone façon Apple Music (iOS 27) : pochettes des titres et albums,
  photos d'artistes, lecteur plein écran.
- Glisser un titre vers la droite : ajouter à la file ; plus loin : jouer ensuite.
- File d'attente fiable (elle se perd si on change de morceau côté Mac).
- Essai « mode miroir » : choisir dans l'Apple Music natif du téléphone, le Mac joue.
