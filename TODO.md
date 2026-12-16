# TODO — Oval (ex-Island)

Version installée : 1.0.11. Cette liste est celle d'Oval seulement ; celle de RAW est dans `rawbyaurare/TODO.md`.

## À tester par Andy (15/12, tout est installé d'un coup)
- [ ] **Renommage Mirror** (nom affiché seulement : Mac, appli Android, logo « mirror »). L'icône est encore celle d'Oval. Le nom du fichier `Oval.app` et l'identifiant ne changent pas.
- [ ] **Îlot flottant Android** : activer « Oval, îlot » dans Accessibilité (réglages de Mirror → « Îlot au-dessus de la barre d'état »), sinon l'îlot reste sous la barre d'état et ne reçoit pas les touchers près de la caméra. Toucher = déplier ; glisser vers le haut = replier ; glisser de côté = page « À suivre » (Mac seulement : file, toucher pour jouer, poignée pour réordonner, champ pour chercher et ajouter). Montre aussi ce que joue le téléphone (accès aux notifications). Allure : celle du Mac (barre, étoile, mélange…, selon les réglages du Mac).
- [ ] **Appli Android = réglages seulement** (une fois reliée au Mac).
- [ ] **Mac : « À suivre » au survol du bas de l'îlot** (Music seulement) : clic = jouer, flèche = jouer ensuite. Pastilles de pages plus grosses.
- [ ] **Deezer et Spotify retirés du code** (branche `archive-deezer-spotify`). Une source Spotify / Deezer s'affiche encore par le système (contrôles de base). Vérifier Apple Music : lecture, pause, favori, mélange, répétition, pochette, « À suivre ».
- [ ] Îlot : pages qui suivent le doigt (trackpad et souris) ; carte son branchée en pleine lecture ; réveil après veille ; clic sur un évènement → Calendrier ; installation chez son ami.

## À faire
1. Îlot Android : test sur un vrai téléphone (Samsung) : position autour de la caméra, batterie, démarrage au boot (le service d'accessibilité relance la liaison).
2. Mac : glisser pour réordonner dans « À suivre » (il n'y a que clic et « jouer ensuite »). Pastilles de pages : éventuellement en haut de l'îlot (à voir).
3. Télécommande : jouer un album ou une playlist (chercher / lancer, pas seulement des titres).
4. Nouvelle icône Mirror (l'icône est un ovale), et décider du renommage complet (fichier `.app`, identifiant).
5. Panneau de notifications au glissement (macOS ne donne pas les notifications des autres apps).
6. Réglage de langue ; préférences grisées « Bientôt » (voir `PREFERENCES.md`).
7. README : encore daté (phases) ; la recherche Apple utilise aussi la recherche publique de Deezer pour classer les résultats (à garder ou non).

## Rappels
- Sauvegarder le certificat local « Island (signature locale) » et `android.keystore` / `android.pass` (`~/Library/Application Support/Island/`).
- Publier : git propre, `./release.sh X.Y.Z`, puis `gh release edit` ; demander avant.
- Ne jamais appeler `MRMediaRemoteSetOverriddenNowPlayingApplication`.

## Idées d'Andy (15/12)
- Toucher « Sur le Mac » dans l'îlot Android : le Mac se met en pause, et ~2-3 s après la même musique reprend sur Apple Music du téléphone, au même endroit (titre + position). Nécessite : un message `handoff` dans PROTOCOL.md (titre, id, position), lancement côté téléphone via le lien Apple Music (position à caler à la main, pas toujours exacte).
- Toutes les notifications dans l'îlot / masquer le Now Bar Samsung : gros chantier, masquer l'UI Samsung probablement impossible.
- Recherche dans l'îlot (Mac + Android), même chose des deux côtés : la barre au-dessus de « À suivre », ou qui la remplace quand on tape ; glisser un résultat dans « À suivre ». (Plan à valider avant de coder.)

## Idée d'Andy (16/12) : « AirDrop Android ↔ Mac » (après le lecteur)
- Glisser-déposer un fichier dans la pilule du Mac → il arrive sur le téléphone, en Wi-Fi local, sans cloud (comme Blip).
- Sur le téléphone, la pilule s'ouvre en mode « fichier » (pas en mode lecteur), comme elle le fait déjà pour d'autres contenus.
- Demande un audit / une restructuration du code avant : l'îlot doit accueillir plusieurs « modes » (lecteur, calendrier, fichiers…) au lieu d'un seul. Voir ce que `PROTOCOL.md` doit porter (transfert de fichiers, progression, refus).
- Priorité actuelle : finir le lecteur (recherche sur le Mac, bascule Mac ↔ téléphone), puis l'audit, puis ça.

- (16/12) AirDrop Mac → téléphone construit (voir docs/AUDIT.md §9) ; reste : téléphone → Mac, bouton « Ouvrir », plusieurs téléphones au choix.

## Plus tard

- [ ] Android : à l’ouverture de l’appli Mirror, la vraie pilule glisse depuis le haut de l’écran pour se poser sous le nom « Mirror » ; quand on quitte l’appli, elle repart de sous « Mirror » vers sa place en haut du téléphone. La pilule elle-même, pas une copie (demandé le 16/12).

- [ ] Renommer le dossier `rawbyaurare` en `aurare` : c’est le studio, avec ses projets dedans (RAW, Mirror…), pas seulement RAW (demandé le 16/12). Touche les chemins : `web-demo.sh`, la mémoire de Claude, les worktrees.
- [ ] Notifications de messages (Beeper, WhatsApp, Insta…), demandé le 16/12 pour le 17/12 : cliquer ouvre la bonne application, sur le Mac comme sur le téléphone ; détecter si l’app est installée sur le Mac (sinon le dire ou proposer autre chose). Ou bien ouvrir la conversation en grand dans l’îlot, pour tout lire et répondre sans changer d’app. À réfléchir puis proposer.
