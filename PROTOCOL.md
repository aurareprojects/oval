# Protocole Island, version 1 (brouillon, rien n'est encore codé)

Entre l'ordinateur (**hôte** : Mac, plus tard Windows) et une **télécommande** (téléphone).
WebSocket sur le réseau local, messages JSON en UTF-8, chemin `/ws`.

## Enveloppe

    { "v": 1, "type": "<type>", ... }

- `v` : version majeure. Une version inconnue reçoit `error` `bad_version`, puis fermeture.
- Un champ inconnu est ignoré : on peut en ajouter sans changer de version.
- Temps en **secondes** (décimales), volume de **0 à 1**.

## Découverte et appairage (phases 4 et 5)

- Annonce Bonjour `_island._tcp`, TXT : `v=1`, `name=<nom de l'ordi>`, `id=<uuid de l'hôte>`.
  Utile à une future app native. **Une page web ne sait pas lire Bonjour** : la PWA
  s'ouvre par le QR code, qui contient `http://<ip>:<port>/#pin=123456`.
- PIN à 6 chiffres, valable 2 minutes, 5 essais. L'hôte rend un jeton aléatoire
  (32 octets) que le téléphone garde.
- L'hôte refuse les adresses hors réseau local et tout message avant `auth` ou `pair`.
- Limite connue : sans TLS, quelqu'un sur le même Wi-Fi pourrait lire le jeton.

## Télécommande → hôte

| type | champs | rôle |
|---|---|---|
| `pair` | `pin`, `name` | premier branchement |
| `auth` | `token` | branchements suivants |
| `command` | `id`, `action`, `value?` | agir sur la lecture |
| `artwork_get` | `artworkId` | demander une pochette |
| `ping` | | toutes les 15 s |

`action` : `play`, `pause`, `toggle`, `next`, `previous`,
`seek` (`value` = position en s), `volume` (`value` = 0 à 1).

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
        "artworkId": "a1b2",             // null : pas de pochette
        "app": { "id": "com.spotify.client", "name": "Spotify" }
      },
      "volume": 0.6,                     // volume de l'ordinateur
      "can": ["toggle", "next", "previous", "seek", "volume"]
    }

Envoyé après `welcome`, à chaque changement, et toutes les 5 s pendant la lecture.
Entre deux, la télécommande calcule `position + rate × temps écoulé depuis la réception`
(les horloges des deux appareils n'ont pas besoin d'être réglées pareil).

## Reconnexion

La télécommande réessaie après 1, 2, 4 puis 8 s au maximum, et tout de suite
quand la page redevient visible. Sans `pong` pendant 30 s, elle repart de zéro.
