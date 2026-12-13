# Island

Un îlot façon Dynamic Island pour Mac (puis Windows), avec télécommande sur téléphone.

## Lancer

    ./build.sh

Les outils en ligne de commande d'Apple suffisent. Pour quitter : l'icône pilule
dans la barre des menus. `open Island.app --args --expanded` démarre déplié.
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

Menu pilule > « Connecter mon téléphone », puis scanner (même Wi-Fi). Si la page ne
s'ouvre pas sur Android : Réglages > Applis > Chrome > Autorisations > « Appareils à
proximité ». C'est une page web en http (pas une PWA installable : il faudrait HTTPS),
et la connexion n'est pas chiffrée : à utiliser sur un Wi-Fi de confiance. Si l'adresse
du Mac change, il faut rescanner.
