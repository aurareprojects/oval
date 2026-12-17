# TODO — Mirror (ex-Oval, ex-Island)

Dernière version : **1.2.47** (17/12). Ce que fait l'app : `FONCTIONNALITES.md`. Cette to-do est celle de Mirror seulement ; celle de RAW et du site est dans `../raw/TODO.md`.

## Où on en est : reprendre ici

**Go d'Andy le 17/12 : attaquer tout ce qui reste (bugs et retours ci-dessous, puis « À faire », et la démo de /mirror dans `../site/TODO.md`).** Ordre proposé : file bloquée en première place, réglages de volume, Mix / Station et Album ; puis flicker, swipe et qualité sur Android ; puis le reste.

### À tester par Andy (publié dans la nuit du 16 au 17/12, pas essayé sur un vrai appareil)
- [ ] Téléphone : toucher la pochette ou le titre → album (ou la playlist d'où ça joue) dans Deezer / Apple Music ; toucher l'artiste → sa page. Une playlist Apple Music jouée sur le Mac n'a pas de lien : ça ouvre l'album. (1.2.46)
- [ ] Téléphone : les pochettes s'affichent dans les résultats de recherche. (1.2.46)
- [ ] Téléphone : boutons de volume avec l'îlot ouvert → la barre Android passe par-dessus, l'îlot reste ouvert, opaque et entier. (1.2.47)
- [ ] Mac + téléphone : swipe à droite jusqu'au bout sur un titre de « À suivre » → il remonte en haut. (1.2.44)

### Bugs et retours d'Andy (17/12, notés depuis son téléphone) : à attaquer en premier
- [ ] **Clignotement de l'îlot sur Android** : il reste des flickers par moments, pilule fermée, ouverte, ou déployée avec la file d'attente, notamment quand la barre de volume Android s'ouvre sur le côté (bouton de volume), quelle que soit l'app en cours. La 1.2.47 ne suffit pas.
- [ ] **Bascule en direct à l'ouverture d'une app de musique** : dès qu'on ouvre Deezer ou Apple Music, le contenu en haut de l'îlot doit passer dessus, pour montrer qu'il est lié et synchronisé avec ce qui se passe.
- [ ] **Swipe à fond vers la droite dans « À suivre », sur Android** : ça bloque, il ne se passe pas ce qui se passe sur Mac (le titre remonte en haut). C'est censé être le même composant : trouver pourquoi ils diffèrent. (fait en 1.2.44, ne marche pas sur Android)
- [ ] **Qualité en retard sur Android** (Deezer et Apple Music) : au début de la lecture on voit le logo de l'app à la place de la pastille « Lossless » (avec la vague d'Apple Music) ou « HiFi » (Deezer), qui n'arrive que plus tard ou par moments. Elle doit être comme sur Mac, tout de suite. Voir aussi « pas de HiFi » plus bas.
- [ ] **Garder l'icône de la source devant la qualité**, sur Mac et sur Android : [icône Apple Music ou Deezer] puis « Lossless » / « HiFi », pour toujours savoir d'où ça joue.
- [ ] **Glisser un titre pour le réordonner dans la file** : le fond gris de la ligne n'est pas élégant, il n'a pas de border radius, et il vient coller la poubelle ou les quatre boutons selon le côté ouvert (vu avec la poubelle ouverte ; sans doute pareil à gauche, mais la poignée part à droite). À redessiner, Mac et Android.
- [ ] **File d'attente : un titre reste bloqué en première place.** Andy ajoute un morceau à la file (il arrive bien, avec sa pastille), le glisse en premier : il redescend tout seul en deuxième. Un autre morceau, qu'il n'a pas ajouté, reste collé en première place quoi qu'il essaie.
- [ ] **Android : toucher le logo ou « On this phone » ouvre encore les réglages de volume d'Android**, ça ne doit pas. Ça semble dépendre de ce qui joue : regarder aussi le cas d'une app de lecture pas intégrée.
- [ ] **Historique d'écoute dans l'îlot** (Deezer et Apple Music, Mac et Android) : en scrollant la liste « À suivre », on remonte aux titres déjà écoutés (« Précédemment »), pour réécouter un son ou le remettre dans la file. À voir en même temps : « À suivre » irait peut-être mieux après la barre de recherche (Andy n'est pas sûr : montrer les deux). (17/12)
- [ ] **Apple Music : le bouton « Mix / Station » ne marche plus, le bouton « Album » non plus.** Vérifier les deux aussi avec Deezer, sur Mac et Android.

### À faire
1. **Android : le geste retour** (glisser depuis le bord gauche ou droit de l'écran) doit fermer l'îlot ; aujourd'hui il est ignoré. (17/12)
2. **Deezer sur le téléphone : pas de « HiFi »**, seulement le cœur Deezer, et rien non plus sur le Mac quand ça joue sur le téléphone. Cause : `PhoneWatch.badge()` ne lit la qualité que d'Apple Music, Deezer ne la publie pas dans sa session média. Chercher une autre source (réglages ou notification de Deezer, Accessibilité, qualité du Deezer du Mac). (17/12)
3. **Notifications de messages** (Beeper, WhatsApp, Insta…) : cliquer ouvre la bonne application, sur le Mac comme sur le téléphone ; détecter si l'app est installée sur le Mac. Ou bien la conversation en grand dans l'îlot, pour lire et répondre sans changer d'app. À réfléchir puis proposer. (16/12)
4. Télécommande : lancer un album ou une playlist depuis la recherche, pas seulement des titres.
5. « AirDrop » : Mac → téléphone est fait ; reste téléphone → Mac, bouton « Ouvrir », choix entre plusieurs téléphones (`docs/AUDIT.md` §9).
6. Spotify, puis Tidal et YouTube Music (grisés « Bientôt » sur aurare.app/mirror).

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
