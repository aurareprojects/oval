# TODO — Mirror (ex-Oval, ex-Island)

Dernière version : **1.2.85** (17/12). Ce que fait l'app : `FONCTIONNALITES.md`. Cette to-do est celle de Mirror seulement ; celle de RAW et du site est dans `../raw/TODO.md`.

## Où on en est : reprendre ici

État au 17/12 au soir, 1.2.85 en ligne, rien en cours. **Les points 1 à 4 sont faits** (session du 17/12) ; la suite est le point 5, après les essais d'Andy.

1. [x] (1.2.82) **Un son système ne doit jamais couper Ableton** (ni DaVinci, ni Logic). Vu dans `~/Library/Logs/Island.log` le 17/12 à 17:39:48Z : `com.apple.settings.Storage : du son` pendant une seconde (CleanMyMac ouvert) → `affiché`, `démarre`, puis `com.apple.settings.Storage démarre : com.ableton.live arrêté (Espace)`. Un son du système ou d'un utilitaire n'est pas une lecture : ni affiché comme source, ni pause d'une autre app, ni touche envoyée. Couvrir par un test.
2. [x] (1.2.83, relevé dans `docs/PARITE.md`) **Toutes les fonctionnalités vérifiées sur Apple Music ET Deezer**, Mac et Android. Partir de `FONCTIONNALITES.md`, une ligne par fonction × app : lecture / pause, suivant / précédent, barre, favori, mélange, répétition, qualité, pochette, ouvrir album / artiste, file (voir, ajouter, déplacer, en premier, retirer, vider), recherche (titres, albums, synchro Mac-téléphone), historique, volume, changement d'appareil. Corriger ce qui ne marche pas ou diffère ; finir par la liste de ce qui n'a pas pu être testé seul. Attention : ne pas perturber la musique ou les sessions d'Andy sur ce Mac.
3. [x] (1.2.84 ; carte dans `CLAUDE.md` + `docs/claude/`) **Ranger tout le projet Mirror** : découper le code en composants lisibles (Mac, Android, web ; commencer par les plus gros : `Island.java`, `UpNext.java`, puis les gros `.swift`), et faire une **carte des fichiers** comme celle de RAW (`../raw/CLAUDE.md` : index court « sujet → fichiers » dans le `CLAUDE.md` de Mirror, détails dans `docs/claude/`). Découpage sans changement de comportement : builds, tests et `protocol/check.py` verts, îlot comparé avant / après. Les points restants de `docs/AUDIT.md` vont avec.
4. [x] (1.2.85 ; inventaire et limites dans `docs/TELEPHONE.md`) **Tout ce qui se passe sur le téléphone passe par l'îlot**, comme la Dynamic Island native d'un iPhone. Exemples donnés par Andy : lampe torche allumée, appel téléphonique en cours. D'abord faire l'inventaire (appels, torche, minuteur / chrono, charge, silencieux / vibreur, partage de connexion, enregistrement d'écran ou vocal, navigation GPS, écouteurs Bluetooth…), regarder ce que l'îlot fait déjà et ce qu'Android permet vraiment, puis les faire un par un, testés sur l'émulateur. Dire honnêtement ce qu'Android ne permet pas.

Ensuite seulement :
5. **Spotify, Tidal, YouTube Music** : exactement les mêmes fonctionnalités partout, Mac et Android.
6. **Post sur Reddit** pour avoir des avis.
7. Plus tard : la drop zone dans l'animation du site (pas obligé), titres épinglés (maquette d'abord).

Tester l'Android sans le téléphone : AVD `Pixel_10` (`~/Library/Android/sdk/emulator/emulator -avd Pixel_10 -port 5554 -no-window -no-audio`), activer `app.aurare.island/.IslandService` en accessibilité (le remettre à `null` puis l'activer après chaque install), `am start -n app.aurare.island/.MainActivity --es demo mac --ez playing true`, toucher en 540,72 pour ouvrir l'îlot, secousse par `adb emu sensor set acceleration 30:5:5`. Les builds de test patchés se restaurent avant de commiter.

## À tester par Andy

1.2.85 (le téléphone dans l'îlot, voir `docs/TELEPHONE.md`) :
- [ ] Allumer la lampe torche → torche jaune dans l'îlot ; toucher → elle s'éteint.
- [ ] Appeler quelqu'un → téléphone vert et la durée ; toucher → l'appel.
- [ ] Lancer un minuteur dans Horloge → le temps restant en orange. Puis un chrono.
- [ ] Lancer un trajet dans Maps → flèche bleue et distance.
- [ ] Brancher le chargeur, passer en vibreur, connecter les écouteurs → petit message de 2-3 s.
- [ ] Partage de connexion, dictaphone, enregistrement d'écran : jamais essayés.

1.2.84 (rangement : rien ne doit avoir changé) :
- [ ] Une journée d'usage normal, Mac et téléphone. Tout ce qui te paraît différent est un bug.

1.2.83 (rien n'a pu être lancé en vrai, voir `docs/PARITE.md`) :
- [ ] Téléphone, Apple Music puis Deezer : dans « Précédemment », toucher un titre du milieu d'un album → il joue, suivi de la suite de l'album (avant : ça repartait à la piste 1).

1.2.82 :
- [ ] Ableton joue, lancer une analyse CleanMyMac ou ouvrir Réglages > Stockage : Ableton continue, l'îlot ne change pas de source. Puis lancer une vidéo YouTube : Ableton s'arrête comme avant.

1.2.81 :
- [ ] Téléphone : le lecteur ne passe plus tout seul d'Apple Music à Deezer (les deux en pause, laisser vivre).
- [x] Téléphone : drop zone au contour qui brille ; secouer une deuxième fois → le lecteur revient. (validé par Andy le 17/12)

1.2.80 :
- [ ] Téléphone : faire une recherche, clavier ouvert, glisser vers le haut en partant des pochettes d'albums → les résultats défilent.

Vu par Andy, pas reproduit (mis de côté le 17/12) : dans la file d'attente, parfois un morceau qu'on n'a pas touché reste à une place inattendue ou remonte tout seul (vu avec Apple Music sur le téléphone, sans doute pareil avec Deezer). À reprendre quand on a une façon de le refaire.

1.2.79 :
- [ ] Téléphone : toucher un événement de l'agenda → Google Agenda (ou le calendrier par défaut) ; toucher une notif → son app.
- [ ] Téléphone : îlot ouvert, secouer → le lecteur laisse sa place à « Envoyer au Mac ».
- [ ] Téléphone : îlot ouvert sur le lecteur, touches de volume → jauge à la place de « Lossless ».

1.2.78 :
- [ ] Pause, baisser le son à zéro, play → ça repart à 10 % (Mac, puis téléphone). Avec du son, même faible : rien ne change.
- [ ] Agenda du téléphone : le jour à gauche, les événements en couleur à droite, comme sur le Mac.

1.2.76 (le téléphone : pas essayé sur un vrai appareil) :
- [ ] YouTube joue, ouvrir le micro (dictée), lancer Deezer, fermer le micro → Deezer reste, YouTube ne repart pas.
- [ ] Recherche Deezer en cours, une vidéo se lance → cliquer un résultat le lance quand même chez Deezer.
- [ ] Téléphone : vidéo ou musique sur le Mac, scroller Insta avec du son → les boutons de volume règlent le téléphone, rien ne se met en pause.
- [ ] (1.2.77, vu bon sur émulateur) Téléphone : îlot ouvert, glisser le lecteur vers la droite → les notifications prennent sa place dans la même bulle ; vers la gauche → agenda ; geste inverse → retour.

1.2.75 :
- [ ] Balayer un titre (ou « + ») vers la file : il y apparaît au moment du ✓, sans attendre. Mac et téléphone.

1.2.74 (premiers points testés par Andy le 17/12, bons) :
- [ ] Îlot sur les deux écrans : ouvrir « À suivre » sur l'un, bouger la souris, défiler, chercher → rien ne se referme ; ouvrir celui de l'autre écran referme le premier.
- [ ] « À suivre » défilé jusqu'en bas, avec le rebond : le titre ne saute plus.
- [ ] Lancer un album, puis toucher un titre de « Précédemment » → il joue depuis son album, l'ancien album a disparu de la file.
- [ ] « Vider » sans aucun titre ajouté à la main → toute la suite part (Deezer peut la re-remplir avec ses recommandations).
- [ ] « Précédemment » ne montre que la source qui joue (l'historique d'avant cette version repart de zéro) ; une ligne se balaye vers « En premier » / « En dernier », sur Mac et téléphone.

1.2.73 :
- [ ] Play / pause : la waveform monte et retombe en fondu, pareil sur le Mac, l'îlot du téléphone et la pilule dans l'appli.
- [ ] Musique sur le téléphone : touches de volume du Mac → le téléphone monte et baisse ; boutons du téléphone → la jauge s'affiche sur le Mac.
- [ ] Taper une recherche sur le Mac, fermer, ouvrir l'îlot du téléphone → elle y est (et dans l'autre sens).
- [ ] Recherche sur le téléphone : toutes les pochettes arrivent, y compris deux titres du même album.
- [ ] Quitter Mirror sur le téléphone : plus de clignotement quand la pilule arrive en haut.

Après l'audit du 17/12 (1.2.71, 1.2.72) :
- [ ] Musique qui joue sur le téléphone, îlot du Mac ouvert : pause, lecture, puis glisser pour passer au suivant → c'est le téléphone qui obéit, rien ne part sur le Mac.
- [ ] Recherche sur Apple Music, fermer l'îlot, lancer Deezer, rouvrir → les résultats se refont chez Deezer, un clic lance le bon morceau.
- [ ] Deezer : quitter Deezer pendant que « À suivre » est ouvert, puis repasser sur Apple Music → la liste continue de se mettre à jour.
- [ ] Albums de la recherche : flèches des deux côtés, aimant seulement au lâcher (Mac au trackpad, puis téléphone).
- [ ] Mirror ouverte sur le téléphone, swipe vers le haut pour quitter → la pilule remonte dès le début du geste, et elle descend avec la bonne pochette en revenant.
Validé par Andy le 17/12 : titre en premier dans la file, Mix et Album avec Apple Music, plus de « On this phone », « Lossless » dès le début, icône devant la qualité.
- [ ] Notif d'un message : sur le Mac, ouvrir la ligne d'une notif du téléphone → bouton « Ouvrir dans WhatsApp » (seulement si l'app du même nom est installée) ; sur le téléphone, toucher une notif venue du Mac → ouvre l'app du même nom. (1.2.56)
- [ ] « AirDrop », jamais essayé de bout en bout : téléphone → Mac (Partager → Mirror, le fichier arrive dans Téléchargements), bouton « Ouvrir » sur le téléphone, Mac → téléphone en glissant sur la pilule.
- [ ] Téléphone, îlot ouvert : volume → la barre Android est devant du début à la fin, y compris quand elle s'en va. (1.2.59)
- [ ] Téléphone, îlot ouvert et Mac relié : secouer → « Envoyer au Mac », « + », Galerie ou Fichiers. L'écran est vu sur l'émulateur, la secousse pas essayée. (1.2.59)
- [ ] HiFi Deezer : ouvrir Deezer sur son lecteur quelques secondes, puis regarder l'îlot (téléphone et Mac) : « HiFi » doit apparaître et rester. Pas essayé avec Deezer. (1.2.59)
- [ ] « À suivre » reste collé en haut quand on scrolle ; en remontant ça s'aimante sur « À suivre », le geste d'après entre dans « Précédemment », qui se colle en haut à son tour. Vu sur l'émulateur, pas essayé sur le Mac au trackpad. (1.2.58)
- [ ] Vocal Beeper qui joue sur le téléphone : pause puis lecture depuis le Mac ne doit plus lancer Apple Music (le bouton ne vise que l'app affichée ; si elle a fermé son lecteur, rien ne part). Pas reproduit en vrai. (1.2.58)
- [ ] Recherche : les albums en cartes carrées en première ligne, défilables de côté, ▶ pour lancer. Et la recherche doit être aussi rapide qu'avant les albums. (1.2.57)
- [ ] Lancer un mix ou un album : le titre et l'artiste du player laissent place à une lumière irisée le temps que ça charge. (1.2.57)
- [ ] Historique : écouter deux ou trois titres (15 s minimum chacun), ouvrir la liste et remonter → « Précédemment ». Toucher un titre le rejoue, « + » le remet dans la file. Vu en images, la relecture pas essayée en vrai. (1.2.57)
- [ ] Rien ne joue, ouvrir Deezer puis Apple Music (sur le Mac, puis sur le téléphone) : l'îlot passe sur le morceau de l'app ouverte. Pas essayé en vrai. (1.2.54)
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

- [ ] **Titres épinglés** : une troisième section dans la liste, avec « Précédemment » et « À suivre » : « Épinglés », les titres qu'on a envie de rejouer souvent en ce moment, quelle que soit la plateforme. Le geste pour épingler est à trouver (les balayages sont déjà chargés) : faire une maquette et la montrer à Andy avant de coder. (17/12)

### À faire
0. **Audit « état périmé » entre Mac et téléphone** (Andy, 17/12) : après une reconnexion ou un changement d'appareil, vérifier tout ce qui peut repartir d'une valeur gardée en mémoire au lieu de la vraie (le volume était un cas, corrigé en 1.2.62) : titre et position, lecture/pause, file, like, sortie du son, badge de qualité, source affichée.
1. ~~Recherche : lancer une playlist~~ fait en 1.2.60 pour Deezer (cartes « Playlist » après les albums), **pas encore lancé en vrai : à essayer** sur le Mac et sur le téléphone. Apple Music n'a pas de recherche de playlists sans compte développeur.
2. Spotify, puis Tidal et YouTube Music (grisés « Bientôt » sur aurare.app/mirror).

### Plus tard
- Page aurare.app/mirror : l'îlot Android dans la démo, avec le vrai code.
- Google Play ; installation refusée (« app non installée ») sur un Oppo à comprendre.
- Préférences grisées « Bientôt » (`PREFERENCES.md`) ; README encore daté.

## Rappels
- Publier sans demander tant qu'on est en bêta : tests, commit, `nice ./release.sh X.Y.Z` (arbre propre ; met aussi à jour la démo du site), puis `git push origin HEAD:main`.
- Toute fonction se fait sur **toutes les plateformes** : Mac **et** Android, Deezer **et** Apple Music (et les suivantes).
- Toute modif d'interface : Mac **et** Android. Protocole : `PROTOCOL.md` avant le code.
- Sauvegarder le certificat local « Island (signature locale) » et `android.keystore` / `android.pass` (`~/Library/Application Support/Island/`).
- Ne jamais appeler `MRMediaRemoteSetOverriddenNowPlayingApplication`.


## Idée notée (Andy, 17/12), ne pas commencer sans son go
- [ ] **Mirror hors du même Wi-Fi** (téléphone en 4G, Mac en Wi-Fi) : en Wi-Fi rien ne change ; sinon les deux apps passent par un petit relais Cloudflare (Workers + Durable Objects), chiffré de bout en bout avec la clé de l'appairage actuel, sans compte Google. Photos et fichiers en Wi-Fi seulement au début. **Condition d'Andy : aucun coût sans qu'il le sache** : plan gratuit sans carte bancaire (la limite coupe, elle ne facture pas), passage au payant seulement sur sa décision.
