# TODO — Mirror (ex-Oval, ex-Island)

Dernière version : **1.2.58** (17/12). Ce que fait l'app : `FONCTIONNALITES.md`. Cette to-do est celle de Mirror seulement ; celle de RAW et du site est dans `../raw/TODO.md`.

## Où on en est : reprendre ici

**Go d'Andy le 17/12 : attaquer tout ce qui reste (bugs et retours ci-dessous, puis « À faire », et la démo de /mirror dans `../site/TODO.md`).** Ordre proposé : file bloquée en première place, réglages de volume, Mix / Station et Album ; puis flicker, swipe et qualité sur Android ; puis le reste.

### À tester par Andy (pas essayé sur un vrai téléphone)
Validé par Andy le 17/12 : titre en premier dans la file, Mix et Album avec Apple Music, plus de « On this phone », « Lossless » dès le début, icône devant la qualité.
- [ ] Notif d'un message : sur le Mac, ouvrir la ligne d'une notif du téléphone → bouton « Ouvrir dans WhatsApp » (seulement si l'app du même nom est installée) ; sur le téléphone, toucher une notif venue du Mac → ouvre l'app du même nom. (1.2.56)
- [ ] « AirDrop », jamais essayé de bout en bout : téléphone → Mac (Partager → Mirror, le fichier arrive dans Téléchargements), bouton « Ouvrir » sur le téléphone, Mac → téléphone en glissant sur la pilule.
- [ ] « À suivre » reste collé en haut quand on scrolle ; en remontant ça s'aimante sur « À suivre », le geste d'après entre dans « Précédemment », qui se colle en haut à son tour. Vu sur l'émulateur, pas essayé sur le Mac au trackpad. (1.2.58)
- [ ] Vocal Beeper qui joue sur le téléphone : pause puis lecture depuis le Mac ne doit plus lancer Apple Music (le bouton ne vise que l'app affichée ; si elle a fermé son lecteur, rien ne part). Pas reproduit en vrai. (1.2.58)
- [ ] Recherche : les albums en cartes carrées en première ligne, défilables de côté, ▶ pour lancer. Et la recherche doit être aussi rapide qu'avant les albums. (1.2.57)
- [ ] Lancer un mix ou un album : le titre et l'artiste du player laissent place à une lumière irisée le temps que ça charge. (1.2.57)
- [ ] Historique : écouter deux ou trois titres (15 s minimum chacun), ouvrir la liste et remonter → « Précédemment ». Toucher un titre le rejoue, « + » le remet dans la file. Vu en images, la relecture pas essayée en vrai. (1.2.57)
- [ ] Rien ne joue, ouvrir Deezer puis Apple Music (sur le Mac, puis sur le téléphone) : l'îlot passe sur le morceau de l'app ouverte. Pas essayé en vrai. (1.2.54)
- [ ] Téléphone, îlot ouvert : appuyer sur le volume plusieurs fois → aucun clignotement. Cause trouvée sur sa vidéo et reproduite sur l'émulateur (39 images vides avant, 0 après). (1.2.53)
- [ ] Téléphone, en réorganisant la file : une notif arrive → rien ne bouge, elle s'affiche une fois l'îlot refermé. (1.2.53)
- [ ] Téléphone, îlot ouvert : geste retour depuis un bord → l'îlot se ferme, l'app derrière ne bouge pas. Testé sur l'émulateur. (1.2.52)
- [ ] Recherche (« Benson Boone ») : toutes les pochettes dès la première fois. (1.2.51)
- [ ] Mix ou album : cinq lignes de chargement, pas de vide noir. (1.2.51)
- [ ] Glisser une ligne par sa poignée : fond gris arrondi, sans corbeille ni boutons autour, même si elle était ouverte. (1.2.51)
- [ ] Téléphone : toucher la pochette ou le titre → album (ou la playlist d'où ça joue) dans Deezer / Apple Music ; toucher l'artiste → sa page. Une playlist Apple Music jouée sur le Mac n'a pas de lien : ça ouvre l'album. (1.2.46)
- [ ] Téléphone : les pochettes s'affichent dans les résultats de recherche. (1.2.46)
- [ ] Téléphone : boutons de volume avec l'îlot ouvert → la barre Android passe par-dessus, l'îlot reste ouvert, opaque et entier. (1.2.47)
- [ ] Mac + téléphone : swipe à droite jusqu'au bout sur un titre de « À suivre » → il remonte en haut. (1.2.44)

### Bugs et retours d'Andy (17/12, notés depuis son téléphone) : à attaquer en premier
- [ ] **Volume, îlot ouvert** : la barre Android passe encore derrière, puis devant, et en partant repasse derrière avant de glisser. Elle doit être devant du début à la fin. (17/12)
- [ ] **Envoyer au Mac depuis l'îlot** : secouer le téléphone, îlot ouvert (même sur le player) → zone d'envoi avec un « + », puis Galerie ou Fichiers. (17/12)
- [ ] **HiFi Deezer** : Deezer l'écrit sur la pochette de son lecteur et dans « Sortie audio » (« Haute fidélité - Wi-Fi ») : le lire là. (17/12)

- [ ] **Titres épinglés** : une troisième section dans la liste, avec « Précédemment » et « À suivre » : « Épinglés », les titres qu'on a envie de rejouer souvent en ce moment, quelle que soit la plateforme. Le geste pour épingler est à trouver (les balayages sont déjà chargés) : faire une maquette et la montrer à Andy avant de coder. (17/12)

### À faire
1. **Deezer sur le téléphone : pas de « HiFi »**, seulement le cœur Deezer, et rien non plus sur le Mac quand ça joue sur le téléphone. Cause : `PhoneWatch.badge()` ne lit la qualité que d'Apple Music, Deezer ne la publie pas dans sa session média. Chercher une autre source (réglages ou notification de Deezer, Accessibilité, qualité du Deezer du Mac). (17/12) Deezer ne le donne ni dans sa session ni dans sa notification : il faut voir si « HiFi » est écrit sur l'écran de son lecteur (capture d'Andy), sinon ce n'est pas lisible.
2. Recherche : lancer une playlist (les albums sont faits en 1.2.55). Deezer a une recherche de playlists ouverte ; Apple Music n'en a pas sans compte développeur.
3. Spotify, puis Tidal et YouTube Music (grisés « Bientôt » sur aurare.app/mirror).

### Plus tard
- Page aurare.app/mirror : l'îlot Android dans la démo, avec le vrai code.
- Google Play ; installation refusée (« app non installée ») sur un Oppo à comprendre.
- Android : à l'ouverture de l'appli Mirror, la vraie pilule glisse se poser sous le nom « Mirror », et remonte à sa place quand on quitte.
- Préférences grisées « Bientôt » (`PREFERENCES.md`) ; README encore daté.

## Rappels
- Publier sans demander tant qu'on est en bêta : tests, commit, `nice ./release.sh X.Y.Z` (arbre propre ; met aussi à jour la démo du site), puis `git push origin HEAD:main`.
- Toute fonction se fait sur **toutes les plateformes** : Mac **et** Android, Deezer **et** Apple Music (et les suivantes).
- Toute modif d'interface : Mac **et** Android. Protocole : `PROTOCOL.md` avant le code.
- Sauvegarder le certificat local « Island (signature locale) » et `android.keystore` / `android.pass` (`~/Library/Application Support/Island/`).
- Ne jamais appeler `MRMediaRemoteSetOverriddenNowPlayingApplication`.
