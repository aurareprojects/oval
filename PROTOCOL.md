# Protocole Island, version 1

Entre l'ordinateur (**hôte** : Mac, plus tard Windows) et une **télécommande** (téléphone).
Messages JSON en UTF-8 sur WebSocket, réseau local seulement.
- `http://<ip>:8765/` : installation et certificat seulement
- `https://<ip>:8766/` : la télécommande (application installable)
- `wss://<ip>:8767/` : les messages, chiffrés

## Enveloppe

    { "v": 1, "type": "<type>", ... }

- `v` : version majeure. Une version inconnue reçoit `error` `bad_version`, puis fermeture.
- Un champ inconnu est ignoré : on peut en ajouter sans changer de version.
- Temps en **secondes** (décimales), volume de **0 à 1**.

## Découverte et appairage (phases 4 et 5)

- Annonce Bonjour `_island._tcp`, TXT : `v=1`, `name=<nom de l'ordi>`, `id=<uuid de l'hôte>`.
  Utile à une future app native. **Une page web ne sait pas lire Bonjour** : la PWA
  s'ouvre par le QR code, qui contient `http://<ip>:<port>/#pin=123456`.
- PIN à 6 chiffres, valable 10 minutes, une seule fois, 5 essais. L'hôte rend un jeton aléatoire
  (32 octets) que le téléphone garde.
- L'hôte refuse les adresses hors réseau local et tout message avant `auth` ou `pair`.
- TLS avec une autorité créée par le Mac, limitée aux adresses locales, dont la
  clé est effacée aussitôt (voir `Certificate.swift`). Le certificat se télécharge
  en http : à faire sur son propre Wi-Fi.

## Télécommande → hôte

| type | champs | rôle |
|---|---|---|
| `pair` | `pin`, `name` | premier branchement |
| `auth` | `token` | branchements suivants |
| `command` | `id`, `action`, `value?` | agir sur la lecture |
| `artwork_get` | `artworkId` | demander une pochette |
| `ping` | | toutes les 15 s |

`action` : `play`, `pause`, `toggle`, `next`, `previous`,
`seek` (`value` = position en s), `volume` (`value` = 0 à 1),
`shuffle`, `repeat`, `favorite` (bascules ; Music et Spotify seulement, voir `can`).

## Hôte → télécommande

| type | champs |
|---|---|
| `welcome` | `host` `{ id, name, os }`, `token` (après `pair` seulement) |
| `state` | voir ci-dessous |
| `artwork` | `artworkId`, `mime`, `data` (base64) |
| `ack` | `id`, `ok`, `error?` |
| `pong` | |
| `error` | `code` : `bad_version`, `bad_pin`, `unauthorized`, `bad_message` |

### `state`

    {
      "v": 1, "type": "state",
      "media": {                         // null : rien ne joue
        "title": "…", "artist": "…", "album": "…",
        "duration": 214.0,               // null : direct
        "position": 42.0,                // au moment de l'envoi
        "rate": 1.0,                     // 0 : en pause
        "artworkId": "a1b2",             // absent : pas de pochette
        "wide": false,                   // miniature 16:9
        "shuffle": false, "repeat": "off", "favorite": true, "quality": "96 kHz",   // si disponibles
        "app": { "name": "Spotify" }
      },
      "volume": 0.6,                     // volume de l'ordinateur
      "can": ["toggle", "next", "previous", "seek", "volume"]
    }

Envoyé après `welcome`, à chaque changement, et toutes les 5 s pendant la lecture.
Entre deux, la télécommande calcule `position + rate × temps écoulé depuis la réception`
(les horloges des deux appareils n'ont pas besoin d'être réglées pareil).

## Bibliothèque et file d'attente

| Téléphone → hôte | champs | réponse |
|---|---|---|
| `playlists` | | `playlists` `{ items: [{ id, name }] }` |
| `playlist` | `playlist` (id) | `tracks` `{ context: "playlist", items }` |
| `search` | `query` | `tracks` `{ context: "search", items }` |
| `play_list` | `index` | joue la dernière liste reçue à partir de ce titre |
| `queue_add` | `song` (id), `first?` | ajoute à la file |
| `queue_jump`, `queue_top`, `queue_remove` | `index` | |
| `queue_clear` | | |

`items` de `tracks` et `queue` : `{ id, title, artist, album }`. L'hôte envoie
`queue` `{ source, items }` à chaque changement : `island` = file modifiable,
`mac` = suite de la playlist jouée par Music (lecture seule, vide en aléatoire).

## Reconnexion

La télécommande réessaie après 1, 2, 4 puis 8 s au maximum, et tout de suite
quand la page redevient visible. Sans `pong` pendant 30 s, elle repart de zéro.

## Ajouts du 14/12/2026

- `GET https://<mac>:8766/art/<databaseID>?k=<jeton>` : pochette JPEG (300 px), 404 sinon.
- `tracks` porte un numéro `list` ; `play_list` renvoie `{list, index, shuffle?}`.
- `playlists` et `groups` portent `art` (titre dont on affiche la pochette).

## Ajouts du 14/12/2026 (suite)

- `welcome.boot` : change à chaque lancement du Mac (les numéros de liste gardés ne valent plus).
- `GET /art/p/<playlist>?k=<jeton>` : pochette d'une playlist.
- `state.media.badge` : `lossless` ou `hires`, seulement si Music le dit.
- `share {url}` (lien music.apple.com) : le Mac répond `shared {text}`.
- `queue_add` ne coupe plus une autre source (YouTube) : le titre attend dans la file.

## File, listes et accueil (14/12/2026)

- `queue_move {from, to}` ; `queue_list {list, first?}` : toute une liste à la file.
- `recent` → `recent {items}` : les albums ajoutés en dernier (d'après les numéros de Music).
- `playlist {playlist, reverse?}`.

## Volume (15/12/2026)

`state.volume` est celui de Music ou Spotify quand l'un d'eux joue, sinon celui du Mac ;
`state.volumeOf` le nomme. `command volume` règle le même.
