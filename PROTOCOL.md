# Protocole Oval, version 1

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
  s'ouvre par le QR code, qui contient `http://<ip>:<port>/#pin=123456&key=<empreinte>`.
- PIN à 6 chiffres, valable 10 minutes, une seule fois, 5 essais. L'hôte rend un jeton aléatoire
  (32 octets) que le téléphone garde.
- L'hôte refuse les adresses hors réseau local et tout message avant `auth` ou `pair`.
- TLS avec une autorité créée par le Mac, limitée aux adresses locales, dont la
  clé est effacée aussitôt (voir `Certificate.swift`).
- **Appli Android** : elle n'embarque aucun certificat. Elle retient l'**empreinte** du Mac
  (SHA-256 de sa clé publique, en hexadécimal) et n'accepte ensuite que lui. L'empreinte
  vient du QR code (`key`) ; adresse tapée à la main : retenue à la première connexion.
  La clé du Mac ne change pas quand son adresse change.
  La page de la télécommande passe par un relais dans l'appli (`http://127.0.0.1:8766` et
  `ws://127.0.0.1:8767`, sur le téléphone seulement) qui chiffre et vérifie l'empreinte.
- **Navigateur** : il faut installer le certificat de l'autorité, téléchargé en http
  (à faire sur son propre Wi-Fi).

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
`back` (vraiment le titre d'avant, `previous` pouvant seulement rembobiner),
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
        "favoritePending": true,        // à la place de "favorite" : en cours de lecture, bouton grisé
        "app": { "name": "Spotify", "bundle": "com.spotify.client" }
      },
      "volume": 0.6,                     // volume de l'ordinateur
      "can": ["toggle", "next", "previous", "seek", "volume"]
    }

Envoyé après `welcome`, à chaque changement, et toutes les 5 s pendant la lecture.
Entre deux, la télécommande calcule `position + rate × temps écoulé depuis la réception`
(les horloges des deux appareils n'ont pas besoin d'être réglées pareil).

## File d'attente (celle de l'app qui joue)

| Téléphone → hôte | champs | effet |
|---|---|---|
| `queue_get` | | relit la file |
| `queue_play` | `key` | joue ce titre |
| `queue_move` | `key`, `after` | place `key` juste après `after` (`current` = en premier) |
| `search` | `q` | cherche dans la bibliothèque et dans tout Apple Music |
| `queue_add` | `key`, `last` | ajoute un résultat : juste après le titre en cours, ou (`last`) après les titres ajoutés à la main |

L'hôte envoie `queue` `{ app, current, canMove, canPlay, items: [{ key, title, artist, art, manual }] }`
au changement de titre, après chaque demande, et quand un `volume_get` révèle que la file a
changé sur l'ordinateur. `manual` : le titre a été ajouté ou déplacé à la main. `items` ne contient pas le titre en cours.
Les `key` sont ceux de l'app ; l'hôte n'accepte que ceux de la dernière file envoyée.

Spotify ne donne pas la suite (en aléatoire, elle n'existe que dans sa mémoire) : sa liste est
toujours vide, et la télécommande cache « À suivre » quand `media.app.bundle` est Spotify.

`canAdd` (dans `queue`) : vrai quand c'est Music qui joue, seule à recevoir des titres.
Réponses : `search` `{ q, items: [{ key, title, artist, art, liked }] }` (`art` : adresse chez Apple,
à charger sans jeton) et `added` `{ title, last, ok }`. La recherche envoie le texte tapé à Apple.

## Reconnexion

La télécommande réessaie après 1, 2, 4 puis 8 s au maximum, et tout de suite
quand la page redevient visible. Sans `pong` pendant 30 s, elle repart de zéro.

## Pochettes et qualité

- `GET https://<mac>:8766/art/<art>?k=<jeton>` : pochette JPEG (300 px) d'un titre de la file, 404 sinon.
- Passer d'un appareil à l'autre (bouton à droite des commandes, sur les deux lecteurs) : Mac → téléphone par
  le Mac se tait d'abord (un seul appareil par compte de musique), envoie `handoff_to_phone` (avec le numéro Apple du titre dans `id`), le téléphone lance le titre puis répond `handoff_result` (raté : le Mac reprend). Depuis le téléphone, `handoff_ask` demande la même chose. Dans les deux sens on reste dans la même app (Deezer → Deezer), ouverte au besoin ; l'autre seulement si elle n'est pas installée ;
  téléphone → Mac par `handoff_to_mac`, que le Mac peut réclamer avec `handoff_pull`.
- `handoff_to_mac` (téléphone → Mac) : `title`, `artist`, `position` (s). Le Mac cherche le titre chez Apple, le joue juste après le titre en cours et se cale.
- `phone_state` (téléphone → Mac) : `playing`, `title`, `artist`, `position` (s), `duration` (s), `app`. Envoyé à la connexion, à chaque changement de titre ou de lecture/pause et après un saut dans le titre ; `phone_art` suit avec la pochette. Le lecteur est toujours celui de l'appareil qui joue : quand le téléphone joue et pas le Mac, l'îlot du Mac montre ce morceau, et ses boutons envoient `phone_command`. Il n'y a pas de bascule à la main. La liste « À suivre » du Mac suit aussi : `phone_queue` vers le téléphone, qui répond `phone_queue_state` ou `phone_search`. `badge` est la qualité lue dans l'app du téléphone (Apple Music la donne, Deezer non).
- `agenda` (Mac → téléphone) : `events` = liste de `{title, time, color (#RRGGBB), past}`, envoyée à la connexion et à chaque changement.
- `state.media.from` : `{kind, name}` d'où ça joue quand l'app le dit (« la playlist », « A-List Pop »). Le téléphone s'en sert pour « Reprendre ici ». Deezer ajoute `path` (« playlist/123 ») : toucher la pochette ou le titre sur le téléphone ouvre cette playlist dans son Deezer.
- `state.media.pages` : `{album, artist}` les pages Deezer du titre en cours (« album/123 », « artist/456 »), pour les mêmes clics que sur le Mac.
- `state.media.output` : le nom de la sortie du son du Mac (« Quantum 2626 »), relu toutes les 5 s.
- `state.media.badge` : `lossless`, `hires` ou `atmos`, seulement si Music le dit.

## Volume (15/12/2026)

`state.volume` est celui de Music ou Spotify quand l'un d'eux joue, sinon celui du Mac ;
`state.volumeOf` le nomme. `command volume` règle le même.

## Les autres sources (14/12/2026)

`state` porte `sources` : `[{"bundle":"…","name":"…"}]`, les lectures en pause qu'on
sait relancer (Music, Spotify, Deezer, navigateur). La télécommande demande
`{"type":"source_play","bundle":"…"}` ; l'hôte n'accepte qu'un `bundle` de sa liste.

## Icônes des sources (14/12/2026)

`GET https://<mac>:8766/appicon/<bundle>?k=<jeton>` : icône PNG (144 px) de l'app qui joue
ou d'une app de `sources` ; 404 pour toute autre.

`command` `toggle`, `play` et `pause` passent par un fondu (0,3 s), comme sur le Mac.

## Titre précédent (14/12/2026)

`queue` porte `previous` `{ title, artist, art }` ou `null` : le dernier titre joué avant
celui-ci, retenu par l'hôte (macOS ne donne que la suite). La télécommande s'en sert, avec
`items[0]`, pour faire glisser la pochette et le titre voisins.

## Réglages du téléphone (14/12/2026)

- `welcome` porte `version` : la version d'Oval sur l'ordinateur.
- `update_check` : l'hôte cherche une mise à jour (et l'installe s'il y en a une, puis redémarre),
  et répond `{"type":"update","message":"…"}`.
- `forget` : l'hôte oublie le jeton de ce téléphone et ferme ses connexions.
- Dans l'appli Android, la page parle à l'appli par `window.OvalApp` : `info()` (JSON
  `{ build, notifications, localNetwork }`), `openSettings()`, `update()`, `forget()`.
  Absent (navigateur, ancienne appli) : ces rubriques sont cachées.

## Modes et téléphones (16/12/2026)

L'îlot est un utilitaire : le **lecteur** est le premier de ses « modes » (ensuite : fichiers, calendrier, notifications).
- `mode` (hôte → télécommande) : `{ mode: "player" | "files" }`, envoyé à la connexion et à chaque changement. Une télécommande qui ne connaît pas un mode reste sur le lecteur.
- `phones` (hôte → télécommande) : `{ phones: [{ name }] }`, les téléphones branchés (le Mac s'en sert pour « envoyer à… »).
- `auth` porte maintenant aussi `name` (facultatif), comme `pair`, pour que le Mac connaisse le nom de chaque téléphone.

## Transfert de fichiers (16/12/2026)

Du Mac vers le téléphone, sans nuage : on glisse un fichier sur la pilule du Mac.
1. Le Mac garde le fichier (liste fermée en mémoire) et envoie `file_offer` `{ id, name, size, mime }` aux téléphones branchés ; `mode` passe à `files` le temps du transfert.
2. Le téléphone télécharge `GET https://<mac>:8766/file/<id>?k=<jeton>` (même empreinte épinglée et même jeton que les pochettes) et l'enregistre dans Téléchargements.
3. Il répond `file_status` `{ id, state: "receiving" | "done" | "failed" | "cancelled", bytes? }` (le Mac peut annuler avec `file_cancel` `{ id }`, le téléphone avec `cancelled`) ; le Mac l'affiche dans la pilule.
Limites : 1 Go par fichier, 5 offres gardées. Un dossier déposé sur la pilule est compressé en .zip par le Mac, puis envoyé comme un fichier. Avec plusieurs téléphones branchés, la carte les montre en colonnes : le fichier ne part qu'à celui sous lequel on le dépose (l'offre n'est envoyée qu'à lui).

**Téléphone → Mac** (menu « Partager » d'Android → Mirror) : `POST https://<mac>:8766/upload?k=<jeton>`, en-tête `X-Name` (nom du fichier, encodé en %), corps = les octets, `Content-Length` obligatoire. Le Mac l'écrit dans Téléchargements (nom rendu unique), répond `200 ok` (ou 401, 413, 400), et montre l'arrivée dans la pilule (notification repliée, carte « Reçu » avec « Afficher »). Aucun message JSON : tout passe par ce POST.

## Mode ordinateur (abandonné le 15/12/2026)

Le téléphone qui passait ses titres Deezer / Apple Music au Mac (`phone_play`, `phone_debug`) a été
retiré du code. Il reste dans la branche git `archive-deezer-spotify` (étiquette `before-apple-only`).

## Apparence (15/12/2026)

`state` porte `look` : `{ bars: "mono" | "colored" | "gradient", favorite, shuffle, repeat, copy, wave }`
(booléens : ce que le Mac montre). L'îlot flottant du téléphone s'en sert pour avoir la même allure.

## Tous les messages (généré)

<!-- MESSAGES:BEGIN (généré par protocol/check.py --write depuis protocol/messages.json : ne pas modifier ici) -->
### Télécommande → hôte

| type | champs | rôle |
|---|---|---|
| `phone_volume` | `value` | le volume de la musique du téléphone a changé (0 à 1), le Mac le montre quand c'est le téléphone qui joue |
| `search_text` | `q` | ce qui est tapé dans la recherche de l'îlot du téléphone, pour le retrouver sur le Mac ("" : effacée) |
| `pair` | `pin, name` | premier branchement |
| `auth` | `token, name?` | branchements suivants |
| `command` | `id, action, value?` | agir sur la lecture (voir les actions) |
| `artwork_get` | `artworkId` | demander une pochette |
| `ping` |  | toutes les 15 s |
| `phone_state` | `playing, title, artist, position, duration, app, badge, output` | ce que joue le téléphone, pour que le Mac l'affiche (et puisse le reprendre) |
| `handoff_to_mac` | `title, artist, position, app` | Reprendre sur le Mac : le titre du téléphone continue sur le Mac, à la même seconde |
| `handoff_result` | `ok` | réponse à handoff_to_phone : le titre joue sur le téléphone, ou pas (le Mac reprend) |
| `phone_art` | `title, data` | la pochette de ce que joue le téléphone (JPEG en base64), pour le lecteur du Mac |
| `phone_queue_state` | `items, canPlay, canMove` | la file « À suivre » du téléphone, pour la liste du Mac (items : key, title, artist, manual, data = pochette JPEG en base64) |
| `phone_search` | `q, items` | résultats d'une recherche faite dans l'app du téléphone, demandée par le Mac |
| `handoff_ask` |  | « continuer sur ce téléphone », demandé depuis le téléphone : le Mac répond par handoff_to_phone |
| `queue_get` |  | relire la file |
| `queue_play` | `key` | jouer ce titre |
| `queue_move` | `key, after` | placer key juste après after |
| `queue_launch` | `key, kind` | lancer tout de suite le mix (kind = mix) ou l'album (kind = album) d'un résultat de recherche ou d'un titre de la file (Deezer ; Apple Music, où le mix = le titre puis d'autres titres de l'artiste) |
| `queue_remove` | `key` | retirer ce titre de la file (Deezer, Apple Music) |
| `queue_clear` |  | retirer de la file les titres ajoutés ou remontés à la main, le reste continue (Deezer, Apple Music) |
| `phone_notif` | `app, conv, lines, icon, key, reply` | une notification du téléphone, à montrer dans l'îlot du Mac (lines : from + text ; key : son repère ; reply : on peut y répondre) |
| `notif_remove` | `keys` | ces notifications ont été effacées sur le téléphone : le Mac les retire de sa liste |
| `phone_mic` | `on` | une app du téléphone se sert de son micro (vocal, dictée, appel) : le Mac met sa musique en pause, puis la relance |
| `queue_add` | `key, last` | ajouter un résultat de recherche |
| `search` | `q` | chercher dans Apple Music |
| `volume_get` |  | valeurs fraîches (volume, file) |
| `source_play` | `bundle` | relancer une autre source en pause |
| `update_check` |  | l'hôte cherche et installe sa mise à jour |
| `forget` |  | oublier ce téléphone |
| `file_status` | `id, state, bytes?` | où en est la réception d'un fichier : receiving, done, failed, cancelled |
| `prefs_get` |  | demander les quelques réglages de l'ordinateur modifiables depuis le téléphone |
| `prefs_set` | `key, value` | changer un de ces réglages (liste fermée, côté hôte) |
| `spotify_auth` | `refresh, force?` | le compte Spotify relié sur le téléphone (jeton de renouvellement) : le Mac l'adopte s'il n'a pas le sien, ou toujours si force ; vide + force : déconnecté |

### Hôte → télécommande

| type | champs | rôle |
|---|---|---|
| `search_text` | `q` | la recherche en cours (tapée sur le Mac ou un autre téléphone), à retrouver dans l'îlot |
| `handoff_to_phone` | `title, artist, id, position, playing, app` | continuer ce titre sur le téléphone, à cette seconde (app : deezer ou apple, celle à préférer) |
| `phone_command` | `action, value` | commander ce que joue le téléphone depuis le lecteur du Mac : toggle, next, previous, seek (value en secondes) |
| `phone_queue` | `op, key, after, kind, q, last, force` | la liste « À suivre » du Mac quand c'est le téléphone qui joue : op = queue_get, queue_play, queue_move, queue_remove, queue_clear, queue_add, queue_launch ou search |
| `handoff_pull` |  | le Mac veut reprendre ce que joue le téléphone : le téléphone répond par handoff_to_mac |
| `welcome` | `host, token?, version` | connexion acceptée |
| `state` | `media, volume, can, look, sources` | ce qui joue |
| `phones` | `phones` | les téléphones branchés en ce moment (liste de {name}) |
| `mode` | `mode` | ce que l'hôte veut montrer : player (défaut) ou files (transfert, phase 6) |
| `mac_notif` | `app, conv, lines, icon` | une notification du Mac, à montrer dans l'îlot du téléphone |
| `notif_remove` | `keys` | ces notifications du téléphone ont été effacées sur le Mac : le téléphone les efface aussi |
| `notif_reply` | `key, text` | une réponse tapée sur le Mac, à envoyer par le bouton « Répondre » de cette notification du téléphone |
| `agenda` | `events` | les évènements du jour (title, time, color, past), pour la page Agenda du téléphone |
| `queue` | `app, current, items, canAdd, canMove, canPlay, previous` | la file |
| `search` | `q, items` | résultats de recherche |
| `added` | `title, last, ok` | résultat d'un ajout |
| `artwork` | `artworkId, mime, data` | une pochette |
| `ack` | `id, ok, error?` | réponse à une commande |
| `pong` |  | réponse à ping |
| `update` | `message` | réponse à update_check |
| `error` | `code` | bad_version, bad_pin, unauthorized, bad_message |
| `file_offer` | `id, name, size, mime` | un fichier à télécharger (GET /file/<id>?k=<jeton>) |
| `file_cancel` | `id` | l'hôte annule l'envoi d'un fichier |
| `prefs` | `values` | ces réglages et leur valeur |
| `spotify_auth` | `refresh` | le compte Spotify relié sur le Mac : le téléphone l'adopte (vide : déconnecté), une seule connexion pour les deux appareils |

`command.action` : `play`, `pause`, `toggle`, `next`, `previous`, `back`, `seek`, `volume`, `shuffle`, `repeat`, `favorite`
<!-- MESSAGES:END -->
