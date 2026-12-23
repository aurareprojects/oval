# TODO — Mirror (ex-Oval, ex-Island)

Dernière version publiée : **1.2.110** (21/12) ; Android 191 et Mac local non publiés, voir « Où on en est (21/12 soir) ». Ce que fait l'app : `FONCTIONNALITES.md`. Cette to-do est celle de Mirror seulement ; celle de RAW et du site est dans `../raw/TODO.md`.




## 📍 Où on en est (23/12 midi)

- **Liaison Mac ↔ téléphone perdue quand l'IP du Mac change** (cause du bouton « appareils » absent, Spotify compris) : le téléphone gardait l'ancienne adresse sans rien dire. Corrigé : `MacFinder` cherche le Mac en Bonjour (`_island._tcp`) et ne retient l'adresse que si l'empreinte de la clé est celle de l'appairage. Vu sur le S25 (reconnecté tout seul), Android 206+.
- **Service d'accessibilité coupé** (cause de « pas d'îlot sur l'écran verrouillé », il retombe en fenêtre ordinaire) : le « Forcer l'arrêt » d'Andy le tue, Android le laisse « crashed » sans le relancer. Ajouté `AccessAlert` : message « L'îlot est coupé » à l'ouverture de Mirror (Réactiver / Plus tard / Plus me le dire) + notification toutes les 3 min tant qu'il est coupé. Vu sur le S25 après un `am force-stop`.
- Pas fait : barres vues bouger avec Spotify mais écran verrouillé et Mac pas revus par Andy ; la bascule Spotify Connect marche d'après lui. Le bouton « Fermer » de la notification ne coupe que la liaison (jamais l'accessibilité) : bon à garder.

## 📍 Où on en est (21/12 nuit), reprendre ici d'abord

Tout est **poussé et installé** (Mac + S25, Android ~205) ; rien publié (pas de `release.sh`). L'Oppo (Reno 6, ColorOS 13) a l'ancien APK, à remettre à jour quand il est branché.

**Fait ce soir (à essayer par Andy)** :
- Android : scan de QR dans l'appli (« Connecter mon Mac »), saisie manuelle en repli, accueil / appairage refaits, assistant « Dernière étape » (notifications, batterie, accessibilité guidée), pilule toujours centrée, appairage corrigé côté Mac (plus de « code refusé », plus de doublons, liste à jour), fenêtre d'appairage sombre. Essayé sur l'Oppo : appairé, îlot affiché, centré.
- **Badge Lossless** : Apple Music annonce toujours le codec « mp4a-latm » ; on lit maintenant le **débit** (≥ 700 kb/s = Lossless, Hi-Res si > 48 kHz ou > 16 bits). Vu sur le S25 (aussi sur une station). Hi-Res jamais vu. Badge HiFi Deezer vu. Trace dans le journal Android `MirrorBadge`.
- **Logo Deezer 2023** (cœur violet sur noir, tracé Wikimedia, `DeezerLogo.swift` / `.java`) ; espace avant la puce après « HiFi ».
- **Fichiers Mac ↔ téléphone passés en expérimental, éteints par défaut** (réglage `files` sur le Mac, `exp.files` sur Android ; l'entrée « Mirror (Mac) » du menu Partager est désactivée tant que c'est éteint). Il faut l'allumer des deux côtés.
- **On ne touche plus rien hors des plateformes gérées** (Apple Music, Deezer, Spotify, autres lecteurs de musique) tant que « Vidéos et sites » (Expérimental) est éteint : plus de pause de YouTube / navigateur, plus d'écoute d'Ableton / DaVinci / RAW, plus de message « Ableton, pas concerné » (`OneAtATime.silenceOthers`, `SoundWatch.listens`, `Audio.unaffected`).
- **Fermeture de Mirror** : musique en route → fondu + jauge dans l'îlot + pause, puis Mirror se ferme (`applicationShouldTerminate`, `quitGently`) ; les autres sons (YouTube) ne sont jamais mis en pause, leur volume remonte doucement (`swellToFull`). Avant, la pause de sécurité tombait sur YouTube.
- Mac : îlot du téléphone **en pause** reste visible (comme la musique du Mac), plus de pavé noir (`playbackChanged`). Fondu de pause au micro 0,25 s. Liste « À suivre » : le défilement ne redessine plus tout l'îlot (`QueueScrollState`, `ScrollReader`) ; glitch du dégradé du haut non reproduit.
- Téléphone : la page **Agenda n'existe que si le calendrier du Mac est allumé** (message `agenda` avec `on`) ; **sans aucune page, glisser de côté sur le lecteur change de titre**, comme sur le Mac.
- **Audit ressources** : `docs/AUDIT-RESSOURCES.md` (Mac 0,8 % CPU / 97 Mo ; S25 écran éteint ~0,2 % / 138 Mo PSS ; minuteurs du Mac avec tolérance ; barres de la pilule à 30 i/s). Le branchement audio permanent du Mac sous 100 % de volume est voulu, pas touché.

**À faire / à vérifier (demain)** :
1. **Mesure batterie du S25** : le débrancher (≥ 80 %), l'utiliser 3-4 h avec Mirror relié, rebrancher, puis `adb shell dumpsys batterystats --charged app.aurare.island` (stats remises à zéro le 21/12 vers 18:20). Vérifier aussi `dumpsys gfxinfo` pendant la lecture.
2. **Bosse de volume à la reprise de la lecture** (après pause au micro) : cause non trouvée ; j'ai corrigé l'ordre de prise de relais des branchements (double volume) et ajouté au journal (`~/Library/Logs/Island.log`) les lignes « branchement … créé / refait ». À la prochaine bosse : lire le journal autour de l'heure.
3. Essayer la fermeture douce de Mirror avec de la musique et avec YouTube ; le glissé de côté sans page ; la page Agenda éteinte ; Ableton plus annoncé.
4. Jamais vu : badge Hi-Res ; badge Lossless sur l'Oppo ; musique du Mac dans l'îlot de l'Oppo ; une vraie mise à jour de l'APK garde-t-elle l'accessibilité sur ColorOS (un `adb install` la coupe).
5. Suite du chantier : « Android = même appli que le Mac », gros nettoyage (fichiers > 400 lignes, `web/remote.js` 1350 lignes), **autres plateformes** (Spotify en entier, Tidal, YouTube Music), Google Play.
6. **Spotify / YouTube Music / Tidal (22/12, décision d'Andy : le plus possible SANS API Spotify, on voit après)** : fait = cœur (like) de Spotify sur Android par le bouton spécial de la session (`PhoneWatch.LIKE`, l'état se lit dans le NOM de l'action), logo Tidal du Mac pour un titre du téléphone. Spotify sur le Mac avait déjà : lecteur, like (base locale), mélange, répétition, ouvrir l'album / l'artiste. **Pas faisable sans l'API web de Spotify : « À suivre » et recherche** (mode développeur = compte Premium + 5 utilisateurs ; accès ouvert à tous ≈ 250 000 utilisateurs d'après les forums). Idée sans API, à décider avec Andy : un panneau « Précédemment » seul pour Spotify (réécoute par `play track "spotify:track:ID"`, le lien est déjà lu en AppleScript). À essayer demain sur les deux téléphones : Spotify et Tidal / YouTube Music jouent-ils, cœur, mélange, titre et pochette ?
**Règles apprises ce soir** : ne JAMAIS relancer Mirror ni toucher à son Mac / téléphone pendant qu'il teste (ça lui coupe YouTube et la musique) sans le prévenir ; le `adb install` fait sauter l'accessibilité sur l'Oppo.

## 📍 Où on en est (21/12 soir), reprendre ici

**État** : dernière version publiée = **1.2.110**. Depuis, tout est **poussé mais pas publié** (pas de `release.sh`) : Android 191 (le S25 la prend seul depuis le Mac), Mac installé en local dans /Applications. Rien n'est publié tant qu'Andy n'a pas essayé.

**Décisions d'Andy du 21/12 (à ne pas rediscuter)** : détail dans `docs/DECOUPAGE.md`.
- **De base, Mirror est un lecteur + une télécommande** (+ le pont Mac ↔ téléphone pour Apple Music, Deezer, puis les autres services). Tout le reste est **expérimental, éteint par défaut, et son droit n'est demandé qu'en l'allumant** : notifications, calendrier, vidéos / sites / vocaux, activités du téléphone (appel, minuteur, torche, trajet, écouteurs), îlot flottant sur le téléphone, remplacer volume et luminosité du Mac.
- **Un seul APK pour les essais : `dist/Mirror.apk`** (édition complète). `dist/Mirror-Play.apk` (édition sans accessibilité ni installation, `sh android/build.sh play`) ne sert qu'à Google Play, plus tard. Ne pas l'installer sur le S25 sans prévenir : Android coupe alors le service d'accessibilité (réactivé à la main le 21/12).
- Tout est reparti de zéro (une fois, `edition.reset`), sauf le calage de la pilule d'Andy (livré en défaut dans `Experiments.nudge`).
- Pause au micro et « une seule musique à la fois » restent **de base** (j'avais eu tort de les classer expérimentales). Le calendrier est **expérimental**.

### Chantier suivant, dans cet ordre (demande d'Andy du 21/12 soir : « tout propre, simple, le même sur Mac et Android »)
1. ✅ **FAIT 21/12 (Android 192, poussé, installé sur le S25, vu en images)** — **Réglages du téléphone : en-tête figé.** Retirer la fonction « la pilule remonte derrière la caméra quand on défile » (marche mal : `dockPill`, `slotSeen`, seuil .9 dans `web/remote.js`). À la place : tout le haut (logo, pilule, jusqu'aux onglets de sélection) reste **figé**, et le contenu défile **dessous**, avec un petit **dégradé** qui apparaît au bord (comme ailleurs dans l'app). Vérifier sur le S25.
2. (**21/12 : lignes « bientôt » retirées**, pages Concentration et Écran verrouillé supprimées, avec l'accord d'Andy ; reste le rangement par catégories, page par page ; code mort `soon` à retirer de `SettingsUI.swift`) **Grand ménage des réglages, Mac d'abord.** Pour chaque réglage du Mac : utile ? sinon → Expérimental (ou supprimé après accord). Ranger par catégories claires, une page à la fois, avec captures. Rien n'est retiré sans accord d'Andy.
3. **Android = la même appli que le Mac.** Mêmes pages, mêmes rubriques, mêmes cartes arrondies, mêmes interrupteurs, mêmes textes, même design ; seule différence : la barre d'onglets en haut au lieu de la barre à gauche. N'ajouter côté Android que ce qui n'a de sens que là (position de la pilule, autorisations, Samsung, service d'accessibilité) et inversement. Proposition à valider : **une seule description des réglages** (`design/settings.json`, comme `design/tokens.json`) d'où sortent la page SwiftUI et la page web, pour qu'ils ne divergent plus. Aujourd'hui les pages web du téléphone (`web/remote.html`) sont écrites à la main et diffèrent (`PREFERENCES.md`, `docs/REGLAGES.md` : inventaire).
4. **Gros nettoyage du code**, une fois 2 et 3 faits : découpage (fichiers > 400 lignes : `PhoneWatch`, `NotifCard`, `MainActivity`, `PhoneQueue`…), doublons Mac / Android, code mort (`NotifsView`, `LiveCard.NOTIFS`, `Island.allowed`…), **sécurité** (les huit points de `docs/SECURITE.md` ; relire `Certificate.swift` et la mise à jour du Mac, non lus), **batterie** (mesurer une journée sur batterie, `dumpsys batterystats`, réveils inutiles : `Live.start` / `MicWatch` tournent même éteints), **permissions** (`docs/PERMISSIONS.md`), **RAM**, légèreté. Preuves : `parity/run.sh` (émulateur), tests, mesures chiffrées avant / après.
5. **Ensuite** : autres plateformes (Spotify en entier, Tidal, YouTube Music), préparation Google Play (compte, déclarations, vérification des développeurs : dates à confirmer), post Reddit.

### Fait le 21/12 en fin d'après-midi (Android 198, Mac installé en local, tout poussé, rien publié)
- Réglages identiques Mac / téléphone (pages Son, Alertes, Lecture, Expérimental en cartes ; 24 réglages du Mac pilotables), page Alertes renommée, haut figé. Allègement : −260 Ko d'APK, code mort retiré. **Batterie** : les écouteurs système des activités (lampe, caméra, écouteurs, charge) ne tournent plus si les activités sont éteintes (`Live.sync`). Barres violettes sans pochette. Sécurité : envoi de fichier unique, extras de dév limités à l'émulateur.
- **Reste** : `design/settings.json` (une seule description des réglages) pas fait ; découpage des fichiers > 400 lignes pas fait (risque de régression sans appareil) ; mesure batterie sur une journée ; sécurité 1 et 2 (empreinte à vérifier, confirmation du lien d'appairage) ; pochette vide dans l'îlot du téléphone, glissé « laggy » du Mac, volume « de base » : non traités ; permissions / Google Play.

### Suite du soir (Android 199, Mac installé en local)
- Fait : l'îlot du Mac s'efface sur un écran couvert par une vidéo / app en plein écran (`watchCover`, **à essayer** : YouTube plein écran sur l'écran externe et sur le MacBook) ; pochette vide de l'îlot du téléphone (cause probable : la pochette déjà reçue n'était pas réappliquée à un nouvel objet `Now`, **à confirmer en usage**) ; sécurité : points 2 et 5 traités.
- Toujours ouvert : glissé « laggy » (la commande « suivant » part en AppleScript, non mesuré), volume « de base » à décider, `design/settings.json`, découpage > 400 lignes, mesure batterie d'une journée, sécurité 1, permissions / Google Play, vidéo plein écran sur le téléphone.

- **Pilule des réglages du téléphone (Android 204)** : j'avais retiré par erreur la descente de la pilule sous le logo (doublon avec celle de la caméra). Remise comme avant (`dockPill` : la vraie descend sous le logo à l'ouverture, remonte à la fermeture), mais **sans** remontée au défilement (l'en-tête est figé, sa place est toujours à l'écran). **À vérifier sur le S25** : une seule pilule à la fois, animation de descente à l'ouverture des réglages. Je n'ai pas pu le voir (téléphone verrouillé pendant mon essai).

### Albums de la recherche : singles retirés (21/12 soir)
- Les « albums » de la recherche contenaient des singles (Apple : « Titre - Single », 1 piste ; Deezer : `record_type` single) : filtrés sur Mac et Android, on demande plus de résultats (20-25) pour garder 8 vrais albums. Vérifié à l'API : Apple et Deezer étaient touchés. Les EP restent.

### Dernier lot du 21/12 (Android 202, Mac installé)
- Fait : `design/settings.json` (une seule liste des réglages pilotés par le téléphone → `PhonePrefs.swift`, page du téléphone, traductions ; `python3 design/gen.py`) ; liste « À suivre » : la fenêtre épouse la file (bug vu par Andy : 3 titres, 5 lignes de place), Mac + Android ; découpage : `PhoneHandoff` (sorti de `PhoneQueue`, 973 → 730), `Dots`, liste des notifications récentes retirée (`NotifCard` 856 → 781).
- Restent > 400 lignes : `PhoneQueue` 730, `NotifCard` 781, `RemoteService` ~820, `LiveCard` 679, `MediaPlayers.swift` 584, etc. (découpe sans risque seulement par blocs autonomes ; à refaire avec l'émulateur pour la preuve).

### Idée d'Andy (21/12) : FAIT le soir, à essayer
- ✅ **Recherche d'artistes** (Mac + Android, Deezer + Apple Music ; repère `album:a<numéro>`, `Search.isArtist`, `PhoneQueue.artists`) : 1 à 2 artistes en ronds à la suite des albums, un toucher lance leur station (Deezer : mix de leur titre le plus écouté ; Apple : 30 de leurs titres dans le désordre). **À vérifier** : la photo des artistes Apple (pochette de leur premier album), les homonymes. Demande d'origine : **Recherche d'artistes** (Deezer, Apple Music) : en plus des morceaux et albums, une rangée d'**artistes en ronds** (comme Apple Music), façon liste d'albums ; un toucher lance **une station liée à l'artiste**. Mac et Android, même animation.

### Fait le 21/12 après-midi (Android 195, tout poussé, rien publié)
- En-tête des réglages du téléphone figé (logo, pilule, onglets), dégradé depuis le noir. Mac : lignes « bientôt » et pages Concentration / Écran verrouillé retirées, page Général en cartes (Application, Affichage, Cacher l'îlot, Activité, Comportement, Gestes). Android : page Notifications de l'îlot (`NotifsView`, `LiveCard.NOTIFS`) supprimée. Sécurité : extras de développement limités à l'émulateur.
- **Pas fait / pas vérifié** : le Mac n'a pas été relancé avec la nouvelle page Général (build et tests seulement) ; rangement des autres pages Mac (Lecture, Son, Alertes) ; réglages du téléphone = même appli que le Mac (`design/settings.json` pas commencé) ; découpage des fichiers > 400 lignes ; batterie (mesure d'une journée) ; sécurité points 1, 2, 3, 5.

- ✅ **FAIT (Mac, 21/12 soir, à essayer)** `IslandController.watchCover` : l'îlot s'efface sur tout écran entièrement couvert par la fenêtre d'une autre app (vidéo plein écran, jeu), réglage « Cacher l'îlot › En plein écran ». Pas fait : le cas de l'écran à encoche (le plein écran macOS y reste sous l'encoche), le téléphone. Demande d'origine : **Vidéo en plein écran** (Andy, 21/12) : l'îlot doit disparaître quand une vidéo passe en plein écran, **sur n'importe quel écran** (aujourd'hui seulement « Cacher en plein écran » = apps en plein écran, `hideInFullscreen` ; vérifier le cas d'une vidéo de navigateur / YouTube / QuickTime sur l'écran à encoche et sur les écrans externes, et sur le téléphone).

### Restes et bugs notés le 21/12 (à reprendre avec le chantier ci-dessus)
- **Placeholder violet** : quand rien n'a encore joué (première ouverture seulement ; ensuite on garde le dernier morceau joué), barres et pochette **violettes** (pas orange). Fait dans la page de réglages du téléphone (`#8b5cf6`) ; **reste** : pilule native Android (`BarsView`, `IslandBase`) et îlot du Mac (`Parts`, `ExpandedContent`).
- **Pochette vide** dans l'îlot du téléphone alors qu'une musique joue : cause non cherchée.
- **Changement de morceau par glissé « laggy »** sur le Mac : seuil abaissé de 60 à 40 (non mesuré). Comparer avec le bouton « suivant » : si lui aussi est lent, c'est la commande AppleScript, pas le geste.
- **Volume au clavier du Mac** : « remplacer volume et luminosité » est expérimental (Accessibilité) ; Andy l'a allumé pour lui, mais l'autorisation Accessibilité saute après une mise à jour (la retirer puis la remettre dans Réglages Système). **Décider** : le volume revient-il « de base » ?
- **Appairage d'un téléphone déjà connu** : la liste des appareils du Mac les nomme « Téléphone 1 » jusqu'à leur prochaine connexion. Côté téléphone, « Appareils » ne montre que le Mac.
- **Pas essayé** : installation neuve sur un téléphone vierge (onboarding), l'Oppo (Play Protect), le type du service au premier plan (`connectedDevice` au lieu de `mediaPlayback`), la page Appareils (liste + « Oublier » un par un) et la page Expérimental du Mac en vrai, le Mac sur une installation neuve (pas de droit demandé hors Automatisation et Réseau local ?).
- **À faire par Andy** : sauvegarder `~/Library/Application Support/Island/android.keystore` + `android.pass` hors du Mac (perdue = plus aucune mise à jour possible).
- **Leçons** : lancer `sh tests/run.sh` (il cherche les clés en double de `TrEnglish.swift`, plantage en boucle le 21/12) **et ouvrir l'app** avant d'installer sur le Mac d'Andy ; ne rien taper sur son téléphone sans prévenir (il s'en sert) ; `parity/run.sh` écrase `parity/out/` si l'émulateur est éteint : ne pas l'ajouter au commit.

## (avant) Où on en est (21/12 midi) : 1.2.110 en ligne

**Le produit** : une télécommande pour Apple Music et Deezer (les apps sans Spotify Connect), sur Mac et Android. Le reste (notifications, agenda, activités) est venu parce qu'un îlot « gère tout », mais il ne doit jamais gêner la télécommande. Andy s'est demandé s'il s'éparpillait : la décision à prendre au retour, voir « Cadre » ci-dessous.

**Fait aujourd'hui** (1.2.103 → 1.2.110) : pochette agrandie en morphing (Mac + Android), historique avec premier / dernier / mix / album, logos des plateformes (YouTube, Apple Music, Deezer dessinés, pareils partout), nom de l'appareil, sites inconnus des navigateurs ignorés, notifications : plus hautes sur Mac (3-4 lignes), **plus de page « Notifications » sur le téléphone** (le volet d'Android garde l'historique, comme sur iPhone), photo de la personne + logo de l'app dans son coin (Mac), Instagram : la personne en titre. Cause trouvée de « HiFi absent » et « îlot pas cliquable » : Samsung coupe le service d'accessibilité.

### Découpage « de base / expérimental » (21/12 après-midi, Android 189) : voir `docs/DECOUPAGE.md`, section « Fait »
Édition Play minimale + édition complète avec onglet Expérimental, tout éteint par défaut sur Android et Mac, pilule d'Andy en réglage par défaut. **À tester par Andy** : installer `android/island-play.apk` sur l'autre téléphone (installation neuve, appairage, onboarding), activer une fonction expérimentale avec `island.apk`, relancer le Mac avec la nouvelle version. Pas de release faite.

### À faire ensuite (demandes d'Andy, 21/12 après-midi)
- **Réglages identiques Mac / téléphone** : mêmes pages, mêmes réglages, mêmes endroits, même allure ; épurer les deux (même la page Notifications : vérifier ce qui est encore d'actualité). Audit à faire, une page à la fois.
- **Volume** : « remplacer volume et luminosité » est expérimental (droit d'Accessibilité) ; Andy l'a rallumé pour lui. Décider avec lui si le volume doit revenir « de base » (jauge dans l'îlot via les touches).
- **Changement de morceau par glissé** : ressenti plus lent (seuil abaissé de 60 à 40, non mesuré) ; si le bouton « suivant » est aussi lent, la cause est la commande au lecteur (AppleScript), pas le geste.

### Avancé plus tôt le 21/12 (rien publié)
- Point 1 : permissions triées (14 → 10, `docs/PERMISSIONS.md` avec le guide d'installation d'un testeur). **Reste** : page d'accueil qui explique chaque droit avant de le demander (à faire avec le téléphone), décider des deux permissions d'installation, sauvegarder la clé de signature, Google Play / vérification des développeurs (dates à confirmer).
- Point 2 : avertissement « Android a coupé l'îlot » + bouton « Réactiver » en haut du lecteur du téléphone (`accessLost`, `muteAccessWarn`). À essayer sur le S25 en coupant le service.
- Point 4 : audit lu (`docs/SECURITE.md`), une faille corrigée (extra `url` ouvert à toute appli), huit points à trancher. Pas lus : `Certificate.swift`, mise à jour du Mac.
- À vérifier avec le téléphone avant de publier : que les icônes d'apps et « ouvrir l'app d'une notification » marchent encore sans `QUERY_ALL_PACKAGES`.

### À faire d'abord, dans cet ordre (Andy : « quand je reviens, on lance tout le reste »)
1. **Autorisations et distribution de la bêta (bloquant)** : sur l'Oppo Reno 6 l'APK ne s'installe pas (Play Protect, 24 h passées) ; sur le S25, avertissement « beaucoup de droits ». Un testeur ne peut pas l'installer = pas de bêta. À faire : (a) lister chaque permission du manifeste (`android/AndroidManifest.xml`) et ce qui casse si on la retire : `QUERY_ALL_PACKAGES`, `REQUEST_INSTALL_PACKAGES`, `UPDATE_PACKAGES_WITHOUT_USER_ACTION`, `SYSTEM_ALERT_WINDOW`, `ACCESS_LOCAL_NETWORK`, `NEARBY_WIFI_DEVICES`, service d'accessibilité, accès aux notifications ; ne garder que le strict nécessaire ; (b) une page d'accueil qui explique chaque droit avant de le demander ; (c) le guide d'installation d'un testeur (Play Protect : « Installer quand même », réglages ColorOS de l'Oppo) ; (d) étudier Google Play (compte développeur, déclaration de l'accessibilité, risque de refus) et la vérification des développeurs annoncée par Google (dates à vérifier) ; (e) une clé de signature stable.
2. **Service d'accessibilité coupé par Samsung** : détecter qu'il est coupé et le dire dans l'îlot / l'app avec un bouton « Réactiver » (cause du HiFi Deezer absent et de l'îlot pas cliquable le 21/12).
3. **Batterie** : jamais mesurée. Mesurer sur une journée sur batterie (`dumpsys batterystats`, `--reset` au débranchement), Mirror seul ; chercher les réveils inutiles (écoute des sessions média, accessibilité, socket Mac) ; viser « invisible dans les réglages de batterie ».
4. **Sécurité** : pas d'audit fait. Existe : PIN à 6 chiffres 10 min avec limite d'essais, jetons hachés (SHA-256), certificat à installer. À vérifier : chiffrement du lien Mac ↔ téléphone, ce que reçoit un appareil appairé (fichiers, notifications, agenda), le serveur local du Mac (qui peut s'y connecter sur le Wi-Fi), le stockage des jetons, les `exported` du manifeste, les entrées JSON non fiables, l'installation de mises à jour par l'app. Rapport + corrections.
5. **Notifications (suite)** : recensement app par app sur le S25 (Instagram, Beeper, Messages, Revolut : bannière d'Android masquée ? notification gardée dans le volet ? doublons ?) ; la bannière d'Android peut apparaître un instant avant la mise de côté (`takeFromPanel`, 1,5 s) ; geste unique pour ouvrir les notifications sur le Mac ; « Tout effacer » efface aussi le volet d'Android ; page de réglages « Notifications » synchronisée (quelles apps Mirror remplace) ; mode « Remplacer l'affichage d'Android » : tout remis comme avant à la coupure (et à la désinstallation : ce qui est masqué doit retomber seul) ; même présentation Mac et Android (photo + logo, nom, message dessous).
6. **Badges** : Lossless d'Apple Music sur le téléphone pas testé (Spotify jouait en même temps) ; Deezer HiFi OK quand le service tourne.
7. **Bugs connus** : barre de progression des vidéos web fausse (dépend du site) ; « Mac… » tronqué à côté de Lossless sur Android ; liste lente sur Mac avant la 1.2.108 (à reconfirmer) ; bannière d'Android visible un instant.
8. **Audit de fin de chantier** (demande d'Andy) : doublons de composants, animations, parité Mac / Android, code mort (par exemple `NotifsView` et `LiveCard.NOTIFS` ne servent plus sur le téléphone : à retirer ou à réutiliser).
9. Ensuite : Spotify / Tidal / YouTube Music ; post Reddit.

### Cadre (à trancher avec Andy)
Proposition : **le cœur = télécommande (lecteur, file, volume, appareil) + notifications du téléphone sur le Mac** ; le reste (activités, agenda, torche, micro, enregistrement d'écran…) est « en plus », coupable par défaut dans les réglages, et ne passe jamais avant le cœur dans la file des tâches. Rien n'est retiré sans son accord.


## 1.2.110 (21/12)
- Notifications : le téléphone n'a plus de page à gauche (le volet d'Android fait l'historique, comme sur iPhone) ; l'îlot montre la notification qui arrive, Android la garde dans son volet (mise de côté 1,5 s, `takeFromPanel`) ; Mac : la photo de la personne avec le logo de l'app dans son coin ; Instagram : la personne = titre, « Instagram · compte » dessous, message en dessous.
- Limite vue : la bannière d'Android peut encore apparaître un instant avant d'être mise de côté. Recensement app par app (Beeper, Messages, Revolut) pas fait ; geste d'ouverture des notifs sur Mac à revoir.

## 1.2.109 (21/12)
- Fait : logo Deezer dessiné, le même sur le Mac et le téléphone (plus l'icône verte du bêta) ; page des notifications plus haute (3-4 lignes, Mac et Android) ; logos des apps sur les notifications Android.
- À essayer sur le S25 : la page des notifications (hauteur, logos, toucher une ligne).
- **Cause trouvée (21/12, sur le S25)** : Samsung avait coupé le service d'accessibilité de Mirror (`enabled_accessibility_services` = null) : plus de HiFi Deezer (lu à l'écran), îlot pas cliquable. Réactivé : logo Deezer, HiFi et nom du téléphone s'affichent. À faire : prévenir dans l'îlot / l'app quand le service est coupé. Lossless Apple Music sur le téléphone : pas testé (Spotify jouait en même temps).
- Îlot pas toujours cliquable : pas reproduit.

## Où on en est : reprendre ici

**Mise à jour du 18/12 au soir : 1.2.102 en ligne.** Ce soir : lot B presque entier (torche + intensité, micro et caméra en témoin, batterie et carte des écouteurs sur Mac et Android, enregistreur d'écran, Maps flèche, singles Deezer → mix, liste « Précédemment », marges du Mac). **Reprendre par « Lot B bis » et « Retours d'Andy du 18/12 au soir » ci-dessous** : page Notifications synchronisée (grosse), quel appareil sort le son, B5 (sons d'apps, vocaux) et D3 (importants), transitions homogènes (sortie, Mac, composant partagé), placeholder de recherche, « Déconnectés » derrière la caméra, Apple Music sans badge sur le Mac, Instagram, shuffle / repeat sur Deezer. Rien du lot C / D n'est codé (voir `docs/REGLAGES.md`). Le téléphone d'Andy reste en débogage USB.

État au 17/12 au soir, 1.2.89 en ligne (bandeau notifications ◂ lecteur ▸ agenda ▸ activités), **lots A et A bis faits**, suite = lots B, C, D à la suite (une version par lot, D1 en dernier et coupé par défaut). Une partie de B1 est déjà là (aperçus, `LiveCard`) : reste l'appel et l'enregistrement à essayer en vrai, l'intensité de la torche, et B2 avec Maps en vrai. Les quatre chantiers d'avant sont faits (Ableton 1.2.82, parité Apple Music / Deezer 1.2.83, rangement 1.2.84, téléphone dans l'îlot 1.2.85). Andy a essayé la torche : elle apparaît.

**Suite : la liste d'Andy du 17/12 au soir, ci-dessous, à valider AVANT Spotify / Tidal / YouTube Music.** Sa raison : « si l'utilisation au quotidien bloque les gens sur leur interface Android, ça peut bloquer tout le reste ». Une version par lot, testée sur l'émulateur, publiée et poussée sans redemander. Il a un Samsung (One UI) : ce qui dépend de One UI ne se valide pas sur l'émulateur Pixel, le dire et lui donner le test à faire.

**Le téléphone d'Andy en débogage USB** : il propose de le brancher pendant toute la session (17/12). Commencer par `adb devices` ; s'il est là, essayer dessus A1, A2, B1 à B4 (`adb -s <série>`, à côté de l'émulateur), sinon le lui demander. C'est son vrai téléphone : pas de `pm clear` ni de désinstallation de Mirror (appairage, réglages), noter tout réglage Android avant de le changer et le remettre, ne lire ni notifs ni messages au-delà de ce que le test demande, pas d'appel vers quelqu'un sans lui. `parity/run.sh` et les scripts de démo restent sur l'émulateur.

### Lot A : ne jamais gêner au quotidien (en premier)
- [x] A1. (1.2.86, vérifié sur le S25 d'Andy : la fenêtre restait touchable pendant la fermeture, un toucher ou un défilement dans l'app le rouvrait) **Bug** : îlot ouvert avec une app ouverte en dessous (n'importe laquelle) → il ne veut pas se refermer, le morphing ne se termine pas. Reproduire sur l'émulateur avec une vraie app derrière (toucher dehors, geste retour, glisser vers le haut, touches de volume pendant l'animation). Pistes : `IslandMotion` (`setExpanded`, `tighten`), `IslandVolume` (`aside`, `moveWindow`), `IslandService.checkShade`.
- [x] A2. (1.2.86, réglages de Mirror › Lecture › « Remplacer l'affichage d'Android », aller-retour vérifié sur le S25 ; reste : appel et enregistrement d'écran, pas recensés) **Pas de doublon avec One UI** : torche, appel, minuteur… s'affichent dans Mirror ET dans One UI (Now Bar, pastilles, notifs). Il faut un écran « Remplacer l'affichage d'Android » qui règle ça en un clic ou au plus près, avec l'accord de la personne (le guidage par accessibilité existe déjà : `IslandService.startGuide`). D'abord recenser ce que One UI affiche pour chaque cas et ce qui peut le masquer. Désactiver dans Mirror = tout remettre comme avant (noter l'état d'origine avant de toucher). Désinstallation : Android n'exécute aucun code d'une app qu'on désinstalle, donc préférer ce qui tombe tout seul avec l'app ; pour le reste, bouton « Remettre comme avant » et le dire.

### Lot A bis : retours d'Andy après essai de la 1.2.86, faits en 1.2.87
- [x] L'îlot ne veut toujours pas se fermer par moments, y compris sans aucune app ouverte.
- [x] Le geste qui ferme l'îlot fait aussi défiler l'app derrière (feed Insta) : il doit être avalé.
- [x] Ouvrir / fermer l'îlot fait sauter la pochette entre Apple Music et Deezer.
- [x] Lossless : redétecter et remettre à jour dès qu'on repasse en Wi-Fi.
- [x] « Remplacer l'affichage d'Android » : un chargement dans la pilule pendant que ça se fait tout seul.
- [x] Minuteur Samsung : le temps restant ne s'affiche pas à droite.
- [x] Toucher la pilule ouvre NOTRE aperçu (pas l'app officielle) : minuteur (pause, stop), navigation, torche (éteindre et rallumer). Avance une partie de B1 / B2.
- [x] Pendant un enregistrement d'écran, toucher la pilule part sur l'enregistrement : on ne peut plus ouvrir l'îlot.

### Lot B : ouvrir l'îlot sur ce qui se passe
- [ ] B1. (torche et intensité faites en 1.2.92, essayées sur le S25 ; reste appel et enregistrement en vrai) Une vue ouverte par activité, de la même famille que le lecteur : **appel** (qui, durée, raccrocher, micro coupé, haut-parleur, via les boutons de la notification), **torche** (éteindre, intensité si le téléphone le permet : `turnOnTorchWithStrengthLevel`), **minuteur / chrono** (pause, arrêt), **enregistrement** (arrêter).
- [ ] B2. **Google Maps en temps réel** : flèche de la manœuvre (droite, gauche…), distance, rue, arrivée ; fermé = flèche + distance, ouvert = l'instruction, « Ouvrir Maps », « Quitter ». Source : la notification de navigation (grande icône, textes, actions). À essayer avec Maps en vrai (1.2.85 n'a été testé qu'avec une fausse notif).
- [ ] B3. (1.2.94 : `Live.earLevel` lit `getBatteryLevel` par réflexion quand des écouteurs Bluetooth se connectent, autorisation « appareils à proximité » demandée à l'ouverture de l'appli ; **jamais essayé avec de vrais écouteurs** ; Mac pas fait ; reste à voir : gauche / droite / boîtier, Galaxy Buds) **Batterie des écouteurs** (Andy y tient, c'est dans la démo du site). Essayer dans l'ordre : annonce `BATTERY_LEVEL_CHANGED` / `BluetoothDevice` avec `BLUETOOTH_CONNECT`, événements HFP, puis protocole des Galaxy Buds. Niveau global probable ; gauche / droite / boîtier selon le modèle.
- [x] B4. (1.2.93, vu sur le S25 pour la caméra ; micro à essayer) **Micro (et caméra) en cours d'utilisation** : un simple témoin dans la pilule (micro orange, caméra verte), sans page ni bouton « Couper » (Andy 17/12 : pour la caméra, ça se passe sous nos yeux, les réglages n'ont pas de sens ; toucher ouvre le lecteur). Doublon avec le point vert d'Android : à régler avec « Remplacer l'affichage d'Android » si on trouve comment. Avant :  Android dit qu'un micro enregistre sans permission (`MicWatch` le fait déjà) et qu'une caméra est prise (`CameraManager.AvailabilityCallback`), sans dire quelle app. Couper : essayer l'action de la notif, sinon l'interrupteur micro / caméra d'Android 12+.

- [ ] B5. **Messages vocaux écoutés dans une app du téléphone** (Instagram, WhatsApp…, n'importe quelle app) : aujourd'hui rien dans l'îlot. Règle voulue par Andy (17/12) : si une musique joue sur l'ordi, elle reste le lecteur principal et on n'affiche pas Instagram dans l'îlot du Mac, et la musique du Mac n'est pas coupée. Sur le téléphone seulement, le temps du vocal : le logo de l'app avec le son qui bouge, et au toucher les options d'un message vocal (pause, vitesse, fermer). Sur le Mac, le vocal ne se lit pas ; si la musique du Mac est en pause, le vocal peut prendre la place. À faire pour toute app qui fait du son, pas cas par cas (voir `PhoneWatch`, `SourceChooser`, `MicWatch`) ; plusieurs cas à lister avant de coder (musique du Mac qui joue / en pause / rien, vocal sur le téléphone, vidéo).

### Lot B bis : retours d'Andy du 17/12 tard, à faire dans cet ordre
- [x] Mac : plus de marge entre le bouton lecture et les pilules des pages (la même qu'entre la barre de progression et lecture), un peu plus de marge sous les pilules (1.2.95, `Theme.pagedExtraHeight`, vérifié par `--snapshot player`).
- [x] Enregistrement d'écran pendant une navigation : la page mélangeait les deux (flèche de Maps, texte et durée de l'enregistreur). L'enregistreur Samsung passe maintenant avant le trajet (`LiveRules`, testé) ; à revérifier en vrai avec les deux en même temps.
- [x] Volume avec l'îlot ouvert sur le lecteur : la jauge doit remplacer le logo de qualité comme sur le Mac ; une activité en cours (micro, caméra, torche…) la bloquait (`IslandVolume.canGauge`). À vérifier en vrai.
- [x] Écouteurs : le nom était caché derrière la caméra et trop court (pilule plus large, 4 s).
- [x] (1.2.96 : icône AirPods à gauche des commandes, grisée quand le son vu joue sur l'autre appareil, carte avec le nom et la batterie ; Android vérifié sur le S25 avec les HUAWEI FreeBuds SE 2 (100 %) ; Mac vérifié sur image de test seulement, lecture réelle par `system_profiler` jamais essayée avec de vrais écouteurs ; gauche / droite / boîtier seulement si l'appareil les donne) **Écouteurs, icône + batterie (très important, Mac ET Android, même icône)** : une icône AirPods à l'opposé du bouton « sur quel appareil ça joue » du lecteur, visible quand des écouteurs sont connectés ; un toucher ouvre une petite pilule (comme « Lecture depuis ») avec leur batterie (gauche / droite / boîtier selon le modèle). La batterie n'est pas arrivée avec les HUAWEI de l'essai : essayer les autres chemins (annonce `BATTERY_LEVEL_CHANGED`, événements HFP, GATT service batterie).
- [~] (1.2.96 : fondu + flou à l'entrée dans la pilule Android, `LiveView.blurIn` ; reste : la sortie, les bannières du Mac, et un seul composant partagé) **Transitions homogènes (très important)** : quand la pilule change (micro, écouteurs, torche, charge…), aucun fondu ni flou : un seul composant de transition (fondu + flou, comme partout ailleurs) réutilisé par toutes les activités, Mac et Android.
- [~] (1.2.96 : la vraie flèche de la notification de Maps est dessinée dans la pilule ; pas vu en vrai : le choix Maps / Waze a bloqué mon lancement automatique ; Waze n'est pas écouté) **Maps** : la flèche de la manœuvre (tourner à droite) n'est pas dessinée dans la pilule, seulement « 120 m » ; et le texte ne doit pas passer derrière la caméra (faire comme pour les écouteurs). Andy a vu que le reste marche.
- [ ] **Page « Notifications » dans les réglages du Mac et du téléphone, la même et synchronisée** : liste des apps détectées sur le téléphone, choisir lesquelles Mirror remplace dans One UI (aujourd'hui Beeper, Instagram… s'affichent en plus de l'îlot), en un ou plusieurs clics, comme « Remplacer l'affichage d'Android ». Voir ce qui existe déjà (`OneUi`, `NotifsView`).
- [ ] **D3 (important) et B5 (important)** : voir leurs lignes plus bas.

- [x] Passer la lecture d'un appareil à l'autre (« Lecture depuis » / Continuer ici) : la lumière d'attente d'un mix pendant que ça charge (1.2.96, Mac `handoffStarted`, Android `handoffStart`) ; à essayer en vrai.

- [x] Mac : la barre de recherche monte presque à la place des pilules, la même marge que sous la barre de progression (1.2.97, `Theme.queueTrim`, vérifié par `--snapshot queue`). Android : à regarder si la même chose se voit.
- [ ] **Singles dans les résultats de recherche** (Andy, 18/12) : les résultats « album » épinglés contiennent aussi des singles ; en lancer un fait chercher « en boucle » (lumière d'attente longue) parce qu'il n'y a pas d'autres titres à mettre derrière. Deux pistes : (1) reconnaître le single (Apple : `collectionName` finit par « - Single » ou 1 titre ; Deezer : `record_type` = `single`) et lancer tout de suite une station (Apple) ou un mix (Deezer) à la place de l'album ; (2) une icône qui distingue un single d'un album dans la liste. Le code qui complète un single avec d'autres titres de l'artiste existe déjà (`MusicLaunch.run`, `PhoneQueue`) : mesurer d'abord où ça attend. À reproduire avec Apple Music et Deezer, Mac et téléphone.

- [x] **Single lancé depuis les résultats d'albums : « suivant » ne marche plus** (Andy, 18/12) : sur Apple Music (téléphone), lancer un résultat « album » qui est un single ne mettait que ce titre dans la file ; rien derrière. Corrigé en 1.2.98 (`PhoneQueue.launch`, branche `album:`) : d'autres titres de l'artiste derrière, comme pour un titre seul. **Pas reproduit** : Andy était peut-être sur Deezer (téléphone) ou avait une liaison cassée par la mise à jour du téléphone ; à lui de dire quelle app. Le chemin Deezer (`DeezerPilot.launch`, `Search.firstDeezerTrack`) n'a pas été relu.
- [ ] **Montrer quel appareil sort le son** (Andy, 18/12) : on contrôle depuis le Mac et le téléphone mais on ne sait pas d'où sort le son. Proposition : une mention discrète sous le titre (à côté de la qualité, ou à sa place quand il n'y en a pas) : « Sur ce téléphone · HUAWEI FreeBuds SE 2 » / « Sur le Mac · haut-parleurs ». Android a déjà `Output` (sortie du téléphone) et `now.mac` ; le Mac a besoin du nom de sa sortie audio. À faire sur les deux, avec la même mention.

- [x] Mac : les barres et la progression restaient blanches pour un morceau qui joue sur le téléphone (la couleur de la pochette n'était calculée que pour les morceaux du Mac) ; corrigé en 1.2.99 (`RemoteServer+Socket`, `phone_now` et `phone_art`). À revoir en vrai.

- [~] Mac : le logo de la source à côté de « HiFi » manquait pour un morceau du téléphone (1.2.100 : on prend le logo de la même app sur le Mac, Deezer / Apple Music / Spotify). Si l'app n'est pas installée sur le Mac, toujours rien : le plus propre serait que le téléphone envoie lui-même l'icône de son app, comme il envoie la pochette (`phone_art`). À vérifier en vrai ; Android a déjà le logo de la source Mac (`fetchAppIcon`).

### Retours d'Andy du 18/12 au soir (faits en 1.2.101 sauf mention)
- [x] Single lancé depuis la recherche : Deezer (Mac et téléphone) lance le mix du titre quand l'album n'a qu'un titre (`Search.firstDeezerTrack`, `PhoneQueue.deezerSingle`) ; Apple Music complétait déjà avec des titres de l'artiste. **À essayer en vrai** (Deezer surtout) : « suivant » après un single.
- [x] La liste grandit quand « Précédemment » existe (file courte) pour qu'on voie l'historique en remontant, Mac et Android. Pas progressif au doigt : la fenêtre prend d'un coup la hauteur de 5 lignes.
- [x] Durée totale du morceau à droite de la barre au lieu du temps restant en négatif (Mac et Android).
- [x] Un titre long se raccourcit avant de pousser l'étoile / le cœur (Mac, `layoutPriority`). Android : à vérifier.
- [x] Volume avec l'îlot ouvert sur le lecteur du téléphone en pause : la barre d'Android reprenait la main (`RemoteService.volumeKey`) ; maintenant la jauge reste à nous.
- [ ] **Volume Android, suite** : (pas de pourcentage : voulu) pas fluide comme sur le Mac (animation de l'icône). Après une pression, la barre One UI revient : à reprendre sur le téléphone avec de la musique qui joue.
- [ ] **Apple Music sur le Mac** : un morceau lossless n'a ni logo Apple Music ni badge « Lossless », ni étoile de favori (Andy, 18/12) ; sur le téléphone, pas de badge lossless non plus. Piste : le morceau vient d'une source sans `favorite` ni `bundleID` d'Apple Music (lecture par le système plutôt que par Music) ; à reproduire avec le morceau en cours (`MediaPlayers+Read`, `badge`).
- [ ] **Vidéo Instagram** : l'îlot garde un vieux morceau en pause (« 10 h ») au lieu du logo d'Instagram qui joue ; à voir avec B5 (sons d'apps : n'importe quelle app qui fait du son).

- [ ] **Shuffle et repeat absents sur le téléphone** (Andy, 18/12, Deezer en pause) : Android ne les montre que si l'app déclare une action « shuffle » / « repeat » dans sa session média (`PhoneWatch`, ligne 516) ; Deezer ne la déclare pas toujours (seulement en lecture ?). À regarder avec Deezer en lecture puis en pause ; sinon, les montrer quand même et passer par les touches média ou l'intent de l'app.

- [~] Écouteurs déconnectés : la pilule Android réapparaît avec « Déconnectés » en rouge (1.2.102, fondu + flou) ; pas essayé en vrai, et rien de tel sur le Mac. Andy voulait « quelque chose de stylé » : l'animation reste à soigner (icône qui se barre, par exemple).

- [ ] **Recherche : le placeholder (squelette de chargement) déborde à gauche** de la barre de recherche et des pochettes : mêmes marges que le vrai contenu (`SearchSkeleton` Android, équivalent Mac). Andy : « sinon la recherche marche ».
- [ ] **« Déconnectés » passe derrière la caméra** : trouver un mot plus court, ou l'icône seule barrée (1.2.102). Les écouteurs se connectent bien et la batterie s'affiche (essayé par Andy sur ses HUAWEI).
- [x] Volume : pas de pourcentage sur mobile, décision d'Andy (18/12) : c'est une info en trop. La ligne « pourcentage » plus haut est donc retirée ; reste seulement la fluidité (animation de l'icône) et la barre One UI qui peut revenir.
- [ ] « Précédemment » (liste qui grandit) : Andy n'a pas encore pu l'essayer.

### Retours d'Andy du 18/12 matin (1.2.103)
- [x] **Pochette agrandie** : toucher la pochette du lecteur ouvert la met en grand au milieu (titre, artiste, barre et boutons dessous), la toucher encore la rend. Mac (`IslandModel.bigCover`, `IslandScreen.bigCover`) et Android (`IslandViews.toggleBigCover`). Fermée avec la liste « À suivre » ouverte ou à la fermeture de l'îlot. Vu en image Mac (carré et 16:9) et sur l'émulateur. Le clic sur la pochette n'ouvre donc plus l'album : c'est le titre qui le fait. **À faire : même chose pour les cartes d'activité (réveil, minuteur…), pas regardé.**
- [x] **« Précédemment » : mix et album** : balayer un titre déjà écouté montre aussi « Lancer le mix » et « Lancer l'album » (Mac `HistoryRow`, Android `UpNextRows`).
- [x] **Titre ajouté « en suivant » depuis « Précédemment », puis « suivant » : rien ne jouait** : sur Deezer (téléphone), quand sa file n'a plus de titre derrière celui qui joue (un single, un mix lancé par adresse), « suivant » ne bougeait pas et notre titre n'était jamais lancé (`PhoneQueue.next`). Cause trouvée par lecture du code, **pas reproduite** sur le téléphone : à essayer en vrai (Deezer, puis Apple Music).
- [x] **L'îlot ne s'ouvre plus par moments** (pilule visible, le toucher passe à l'app derrière) : la fenêtre est intouchable pendant la fermeture ; si la fin de l'animation ne venait jamais, elle le restait. Maintenant limité à 1 s (`closeSafety`, `touchFlag`), et la fenêtre dépasse de 12 dp sous la pilule pour la viser plus facilement. Boucle fermer / rouvrir vérifiée 4 fois sur l'émulateur ; la cause exacte sur le S25 n'est pas confirmée : à surveiller.
- [x] **Pochette agrandie en morphing (Andy, 18/12)** : Mac = ressort `Theme.open` ; Android = `IslandViews.toggleBigCover` (la pochette grandit depuis sa place, le reste glisse, la hauteur suit le même ressort), **filmé sur le S25** (1.2.104). Mac : marges sous les commandes vérifiées identiques en petit et en grand (`bigCoverGap`). Reste à voir en vrai : la fluidité sur le Mac, et les cartes d'activité.
- [ ] **Sons d'apps avec le vrai logo (Andy, 18/12)** : un audio d'Instagram, Twitter, un média… montré avec **le logo de l'app** (pas une pochette), et **sans zoom possible** sur ce logo (Mac et Android). Le zoom est déjà coupé quand il n'y a pas d'image (`coverBig`, `toggleBigCover`) ; reste à afficher le logo : va avec B5. Les miniatures YouTube (16:9) se zooment déjà comme les pochettes : à vérifier en vrai.
- [ ] **Audit de fin de chantier (demandé par Andy, 18/12)** : doublons de composants entre écrans, animations (tout en morphing), Mac contre Android ; règle écrite dans `CLAUDE.md`.
- [ ] **Joué depuis le téléphone en Wi-Fi : n'apparaît pas sur Apple Music (Mac)** : pas compris ce qui manquait (pastille / appareil connecté ?) : à préciser avec Andy.

### Idée d'Andy (18/12) : actions du quotidien dans les notifications, comme un vrai Dynamic Island
- [ ] **Actions par app sur une notification** : quand la notif vient de Gmail (puis chaque app courante) : supprimer, archiver, marquer comme non lu, fermer, ouvrir le mail ; pour un code de connexion, montrer le code et le copier en un toucher (attention à la vie privée : ne rien lire au-delà de ce que la notification montre déjà). Pour les messages : répondre (existe déjà), marquer comme lu, etc. Source : les boutons (`actions`) que la notification expose, déclenchés depuis `NotifCard` ; voir ce que Gmail déclare. Plan à faire avec Andy avant de coder : dresser la liste des petites actions du quotidien que l'îlot d'un iPhone offre et qui manquent ici.
- [ ] **Deux musiques en même temps** (Andy l'a vu en passant) : le lecteur a lancé deux sons à la fois, « bizarre » ; pas reproduit, à noter avec `OneAtATime` / `SoundWatch` si ça revient.

### 1.2.105 (18/12, enchaîné) : à essayer par Andy
- [x] **D'où sort le son** : mention discrète à côté de la qualité, Mac et Android (« Sur le Mac · sortie », « Sur ce téléphone · écouteurs » ; le téléphone envoie sa sortie au Mac dans `phone_state.output`).
- [x] **« Déconnectés »** : icône d'écouteurs barrée, sans mot (il passait derrière la caméra). Android seulement : rien de tel sur le Mac.
- [x] **Placeholder de recherche** (Android) aligné sur les vraies lignes.
- [x] **Mélange / répétition Deezer** gardés affichés en pause une fois vus en lecture (Android). La commande, elle, n'agit qu'en lecture : Android n'offre pas d'autre moyen.
- [x] **Apple Music lu par le système sur le Mac** : le badge Lossless suit aussi le réglage de Music (`systemTrack`). Pas reproduit : à voir en vrai (étoile et logo non traités).
- [x] **Logo de la plateforme** : une vidéo reconnue sur YouTube dans un navigateur (Dia, Chrome, Safari) montre le logo YouTube (carré rouge dessiné, `PlatformLogo`) à la place de celui du navigateur, Mac et Android. **Seul YouTube est détecté** : Instagram & co demandent l'adresse de la page (non donnée par macOS) ; pistes : lecture de l'onglet par Accessibilité (`PagePause`) ou AppleScript de Chrome / Safari. Aucun zoom sur un logo (déjà en place).
- [x] Le trou entre l'icône de l'app et le texte sur Android (étiquette vide) est supprimé.

### 1.2.106 (18/12) : retours d'Andy sur la ligne source
- [x] Le **nom de l'appareil** (« MacBook Pro d'Andy », « Galaxy S25 ») à côté de la qualité, au lieu de la sortie audio ; un point (2,5 pt) avec le même écart des deux côtés ; tronqué par « … ». Mac et Android.
- [x] Le **logo de l'app ou du site est toujours affiché sur le Mac** (avant, seulement avec une qualité) : YouTube si reconnu, sinon l'app (Dia…). Tous les logos au même gabarit (14, marge intérieure de 16 % comme une icône d'app).
- [ ] **Barre de progression des vidéos web (YouTube, Instagram…)** : durée et temps viennent de ce que la page déclare à macOS ; beaucoup de sites ne les mettent pas à jour. Pas corrigé. Piste : ne pas montrer la barre quand la durée est inconnue, ou relire le temps réel par l'onglet. Musique (Music, Spotify, Deezer) : lue de l'app, à vérifier.

### 1.2.107 (18/12) : retours d'Andy après essai de la 1.2.106
- [x] **Un site inconnu dans un navigateur (Instagram dans Dia…) n'affiche aucun logo** (plus celui du navigateur) ; seul YouTube est reconnu. Mac (`IslandModel.isBrowser`) et Android (`PlatformLogo.isBrowser`). Avis donné à Andy : ne montrer que ce qu'on sait nommer.
- [x] **Logos identiques partout** : Apple Music = fond blanc, note noire (l'icône du Mac, embarquée dans l'appli Android) ; YouTube = carré blanc, bouton rouge, triangle blanc, dessiné pareil des deux côtés.
- [x] **Point entre la qualité et l'appareil sur Android** (il n'avait aucune taille) : vu sur le S25.
- [x] **Relâcher un balayage à fond hors de l'îlot ne ferme plus la file ni l'îlot** : il attend que la souris y repasse (`releasedOutside`). Mac, pas essayé en vrai.
- [x] **Lenteur de la file sur le Mac** : mesure faite (échantillon) : Mirror relisait tous les processus audio à chaque mouvement de coreaudiod, plusieurs fois par seconde avec une page chargée (Instagram) ; maintenant au plus une relecture toutes les 0,3 s (`AudioOutputs.listener`). Mesure à refaire en vrai.
- [x] **Coins de la pochette agrandie (Android)** : le rayon suit le morphing (le zoom le déformait) et la pochette n'est plus rognée par sa ligne (`clipChildren`).
- [ ] « Mac… » tronqué sur Android à côté de « Lossless » : place limitée par l'étoile et les barres.

### 1.2.108 (18/12) : derniers retours avant /clear
- [x] **« En premier » sur le titre juste à la suite** : permis tant qu'il n'a pas la pastille (ça la lui met) ; grisé seulement s'il est en tête ET épinglé (Mac `UpNextRow`, Android `UpNextRows`). Le balayage à fond suit la même règle.
- [x] **Un site inconnu dans un navigateur ne prend plus le lecteur** : on garde la musique d'avant (peut-être en pause). Mac : navigateurs sauf YouTube reconnu (`MediaPlayers.refresh`) ; Android : Chrome, Firefox, Samsung Internet, Brave, Edge, Opera ignorés comme lecteur (`PhoneWatch.isBrowser`). Les apps nommées (Beeper, vocaux…) gardent leur logo. Les sons d'apps eux-mêmes restent au chantier B5.
- [x] **Lenteur de la liste sur le Mac** : cause trouvée : `historyHere` (triée à chaque appel) était lue à chaque mouvement de souris et à chaque image par la hauteur de l'îlot (`queueHeight`), depuis que « Précédemment » agrandit la liste (1.2.101). Maintenant gardée en cache tant que l'historique et la source ne changent pas. À confirmer par Andy.
- [x] **Plus de changement de titre en glissant sur la pochette (Mac)** : un glissé de côté change de page partout, pochette comprise. Reste le réglage « glisser pour passer » (Maj + molette) : à supprimer aussi si Andy veut.

### Lot C : réglages partout
- [ ] C1. (inventaire fait : `docs/REGLAGES.md`, quatre questions à trancher avec Andy avant de coder) **Mêmes réglages sur le Mac et sur Android, synchronisés, modifiables des deux côtés** (Andy a dit « Windows » en dictant : compris comme Android). Faire l'inventaire des réglages, dire lesquels n'ont de sens que d'un côté. Premier cas : le volume « Décibel » (blanc, orange, rouge tout en haut) n'existe que sur le Mac et ne s'active pas depuis le téléphone. À voir avec : seuil différent quand des écouteurs sont branchés.
- [ ] C2. (Android n'autorise pas de dessiner sur l'AOD Samsung : proposer un écran de veille `DreamService` pendant la charge, voir `docs/REGLAGES.md`) **Mode Always On Display**, en option, coupé par défaut.

### Lot D : musique
- [ ] D1. **Like multi-plateforme** : liker sur l'une = liké sur les autres, en vérifiant d'abord que le like n'existe pas déjà (pas de doublon).
- [ ] D2. **Montrer la version likée** : une radio ou un mix joue une autre version d'un titre déjà liké → dans l'îlot, le cœur est plein, et liker ne crée pas de second like. Même moteur de rapprochement des titres que D1. Attention aux remix / live : ne pas les confondre avec l'original.
- [ ] D3. **Détection de l'app de musique ouverte à l'écran** : existe déjà pour Deezer et Apple Music, Mac et Android, seulement quand rien ne joue (`MediaPlayers.appOpened`, `IslandService.noteApp`). Vérifier en vrai, puis en faire une liste d'apps extensible (YouTube, YouTube Music, Tidal, Spotify).
- [ ] D4. **Play / pause d'Ableton, DaVinci, RAW** depuis l'îlot du Mac et depuis le téléphone. Faisable en principe : Mirror envoie déjà Espace à Ableton (`OneAtATime.stopStudio`) et entend s'ils jouent (`SoundWatch`). Pièges : Espace est une bascule, un champ de texte ouvert le reçoit, Ableton repart du marqueur (Maj+Espace continue).

### Ensuite seulement
5. **Spotify, Tidal, YouTube Music** : exactement les mêmes fonctionnalités partout, Mac et Android.
6. **Post sur Reddit** pour avoir des avis.
7. Plus tard : la drop zone dans l'animation du site (pas obligé), titres épinglés (maquette d'abord).

Tester l'Android sans le téléphone : AVD `Pixel_10` (`~/Library/Android/sdk/emulator/emulator -avd Pixel_10 -port 5554 -no-window -no-audio`), activer `app.aurare.island/.IslandService` en accessibilité (le remettre à `null` puis l'activer après chaque install), `am start -n app.aurare.island/.MainActivity --es demo mac --ez playing true`, toucher en 540,72 pour ouvrir l'îlot, secousse par `adb emu sensor set acceleration 30:5:5`. Appel : `adb emu gsm call 5551234` puis `adb emu gsm accept 5551234`. Les builds de test patchés se restaurent avant de commiter.

## À tester par Andy

1.2.91 (fins d'activité) :
- [ ] Minuteur qui sonne : l'îlot s'ouvre tout seul sur « Minuteur terminé » avec Arrêter / Redémarrer (essayé sur le S25 avec un minuteur de 10 s : Arrêter coupe la sonnerie). Ça marche en touchant les boutons de la bannière de l'Horloge à ta place ; si One UI change cette bannière, Arrêter ouvre l'Horloge. Réveil : même carte, pas essayé.
- [ ] Fin de trajet Maps : « Arrivé » dans la pilule pendant 5 s si la notification disparaît à destination (texte « arrivé » ou moins de 150 m). Pas essayé avec un vrai trajet.
- [ ] Mac : les pilules du bas ne collent plus au lecteur (l'îlot ouvert est 10 pt plus haut).
- Idée suivante, pas faite : un mot de fin pour les autres activités (appel terminé avec sa durée, enregistrement sauvegardé), à voir au lot B.

1.2.90 (Mac comme Android, retours du 17/12) :
- [ ] **Mac** : îlot ouvert, glisser à deux doigts (ou à la souris) de côté : notifications ◂ lecteur ▸ agenda, l'îlot ne s'élargit plus, plus de geste au bord ; au bout, ça s'étire et rebondit. Sur la pochette, glisser change toujours de morceau. Ça n'a été vu qu'en images (snapshots), pas au trackpad : me dire si la détection du glissé est bonne.
- [ ] Android : rebond au bout du bandeau ; annuler une activité (minuteur…) → la page s'efface et le lecteur revient en glissant ; boutons qui s'enfoncent à l'appui ; torche : le bouton change de couleur en douceur.
- [ ] Enregistrement : Annuler (rouge) / Pause / Arrêter (blanc), dans cet ordre. Annuler ferme l'îlot pour que la confirmation d'Android en bas de l'écran soit à portée d'un seul toucher (je ne peux pas la valider à ta place). Pas essayé en vrai.
- [ ] Trajet Maps : la ligne d'arrivée (sous-texte de la notification) s'ajoute sous la rue. À vérifier en vrai : distance, rue, heure d'arrivée.

1.2.89 (bandeau) :
- [ ] Îlot ouvert : cloche (notifications) à gauche, lecteur au centre, agenda à droite ; avec un minuteur ou la torche, leur page vient après l'agenda. Chaque glissé suit le doigt, les pilules du bas s'étirent.
- [ ] « Annuler » du minuteur en rouge ; torche : « Allumer » teinté, « Éteindre » plein.
- [ ] Le chrono du minuteur n'a plus 1 s de retard sur celui de l'Horloge.
- [ ] Lossless : Apple Music en 4G puis Wi-Fi, morceau suivant → le badge revient. Sinon : Mirror › Lecture › « Voir ce que permet l'app qui joue » et me copier le bloc « Infos de l'état / de la session ».

1.2.88 (aperçus) :
- [ ] Plusieurs choses en cours : glisser de côté suit le doigt, la bulle change de hauteur, les pilules en bas s'étirent.
- [ ] Un trajet Maps : « Quitter la navigation » tient dans son bouton (texte qui rétrécit, vu seulement avec des textes d'essai).
- [ ] Le temps de la pilule et celui de l'Horloge changent en même temps.

1.2.87 (lot A bis) :
- [ ] Îlot ouvert sur Insta, glisser en dehors → il se ferme, le feed ne bouge pas. Îlot ouvert, rentrer à l'accueil → il se ferme.
- [ ] Ouvrir et fermer l'îlot plusieurs fois, rien en lecture → la pochette ne change pas.
- [ ] Minuteur → le temps dans la pilule ; toucher → Annuler / Pause. Torche → toucher → éteindre, rallumer.
- [ ] Passer de la 4G au Wi-Fi avec Apple Music → « Lossless » revient (pas essayé ; Apple peut attendre le morceau suivant).

1.2.86 (lot A) :
- [ ] Îlot ouvert sur une app, toucher dehors et continuer tout de suite à scroller → il se referme et reste fermé.
- [ ] Mirror › Lecture › « Remplacer l'affichage d'Android » → allume la torche, lance un minuteur : plus de pastille One UI. Désactive : tout revient.
- [ ] Même chose pendant un appel et pendant un enregistrement d'écran : me dire si One UI double encore (pas pu l'essayer).
- [ ] Un trajet Maps avec l'option activée : la pastille One UI ne doit plus être là (interrupteur vérifié, pas un vrai trajet).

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


## CPU (21/12 nuit) : FAIT
- Mac : le sondage du micro tournait toutes les 0,3 s même sans réglage qui s'en serve (≈6-9 % au repos) ; maintenant arrêt immédiat si rien ne l'utilise et 1,5 s : ≈2 % au repos. La barre de progression se redessine 2 fois par seconde (au lieu de 4) et plus du tout en pause.
- À vérifier par Andy : Activity Monitor, îlot ouvert pendant une lecture ; si > 8 %, relancer `sample` (le reste est le coût de SwiftUI).


## Suite du 21/12 nuit : FAIT, à vérifier
- CPU : boucle audio du tap sans collections Swift (≈2 % mesuré, Music en lecture). Andy voyait 3 à 20 % : à revérifier ; si ça oscille encore, c'est autre chose (relancer `sample` pendant un pic).
- « Précédemment » : en remontant dans Up Next, la fenêtre s'agrandit pour montrer jusqu'à 5 titres déjà joués (Mac). Pas encore sur Android.
- Volume du téléphone (touches et télécommande) : de 10 % en 10 % comme le Mac (Android 205).

- CPU (suite) : pics à 20-30 % venaient de la lecture des entrées audio (micro) à chaque rafale d'événements du son : regroupée en une par seconde, propriétaires des processus gardés en mémoire, filet de sécurité toutes les 5 s. Mesuré 40 s : 1,1-1,5 % sans pic.
- « Précédemment » agrandit aussi la fenêtre sur Android (206), à vérifier.

- Recherche d'artiste (21/12 nuit) : les artistes (ronds) ont leur propre rangée AU-DESSUS des albums, Mac + Android 209 ; la fenêtre grandit d'une rangée quand les deux sont là. Flèche « revenir » du téléphone : pleine dès 6 dp de défilement (elle était semi-transparente en début de course). À vérifier.

## Fin de soirée 21/12 : ce qui est fait / à vérifier / laissé
- Glissé « suivant / précédent » (Mac) : les ordres à Music et Spotify partent dans le processus (NSAppleScript, ≈ 20 ms) au lieu d'un `osascript` lancé à chaque geste (≈ 200 ms mesurés) ; repli sur `osascript` si ça échoue. À vérifier : glisser sur l'îlot, le titre doit changer plus vite.
- Vidéo plein écran sur le téléphone : l'îlot s'efface quand l'écran passe à l'horizontale (hors écran verrouillé). Une vidéo plein écran en portrait n'est pas détectée (Android ne dit pas si une app est en immersif). À vérifier avec une vidéo.
- Laissé volontairement : découpe des gros fichiers (NotifCard, PhoneQueue, LiveCard, RemoteService, MediaPlayers) : risque de casser ce qui marche, à faire seulement avec un banc de non-régression ; sécurité point 1 (empreinte à comparer si l'adresse est tapée à la main) : le QR code reste la voie sûre, rien changé ; batterie d'une journée : à mesurer par Andy (`adb shell dumpsys batterystats --reset` le matin, `dumpsys batterystats app.aurare.island` le soir).
- Volume de base ou expérimental : `replaceHud` (remplacer volume et luminosité du Mac) reste expérimental.

## Gros fichiers (21/12 après-midi) : découpe faite, sans changer le comportement
Mac : MediaPlayers (602 → 483, micro et source du système en extensions), IslandModel (554 → 415, NowPlaying et IslandScreen dans leurs fichiers), IslandModel+Queue (482 → 384, « Précédemment » dans IslandModel+History), ExpandedContent (471 → 288, les pièces dans ExpandedControls). Android : RemoteService 836 → 775 (volume du téléphone dans PhoneVolume), PhoneQueue 801 → 639 (recherche dans PhoneSearch), NotifCard 781 → 699 (lien avec le Mac dans NotifMac). Restent > 500 : web/remote.js (1350, traductions et pages ; sert aussi à la démo, non touché), RemoteService, PhoneQueue, NotifCard, LiveCard, MainActivity, IslandViews, PhoneWatch. Compilation, tests Mac et Android, protocole : OK.

## Après-midi du 21/12, suite : fait (à vérifier)
- Sécurité point 1 : empreinte du Mac à comparer quand l'adresse est tapée à la main (voir docs/SECURITE.md). À essayer : « Oublier le Mac » sur le téléphone, taper l'adresse à la main, comparer.
- Téléphone : lecture / pause en fondu (volume du média qui descend en 0,3 s puis rendu ; part de zéro et remonte en 0,35 s à la lecture), aussi quand on lance un titre, un album ou un mix depuis la liste. Jamais essayé en vrai (rien ne jouait sur le téléphone).
- Mac : un titre / album / mix lancé depuis la liste ou la recherche part de zéro et monte en 0,4 s (bug « le son monte fort d'un coup »). À vérifier en lançant depuis « À suivre » et la recherche, avec Mirror dans le chemin du son.
- Batterie : minuteries de la page du téléphone (aiguille de progression, pilule, ping) arrêtées quand la page est cachée ; accéléromètre (secouer) seulement îlot ouvert (déjà) ; aucun wakelock ni alarme dans le code. Mesure sur une journée : toujours à faire par toi (`adb shell dumpsys batterystats --reset` le matin, `dumpsys batterystats app.aurare.island` le soir). Mac : 1 à 2 % de processeur en lecture, ~0 fermé.
- Gros fichiers : MainActivity 566 → 442 (PairScreen), LiveCard 679 → 640 (TorchBar).

- Micro : la pause revenait 2-3 s trop tard à cause de mon regroupement des événements (1 s + 0,3 s) ; le premier événement d'une rafale est maintenant traité tout de suite (puis au plus une lecture toutes les 0,5 s). À vérifier : ouvrir le micro, la musique doit baisser presque aussitôt.
- Raccourci de recherche (Réglages › Général › Raccourcis) : fait, `Sources/Island/Shortcut.swift`. Essayé : l'îlot s'ouvre sur « À suivre » (`--args --search`) ; le raccourci lui-même (touche pressée) n'a pas pu être simulé ici, et le curseur dans le champ n'est pas vérifié à l'œil. À essayer : choisir un raccourci, taper, chercher.
- Audit complet : demandé à 16 h, fait (docs/AUDIT-21-12.md).

## 21/12 soir — Scanner le QR code dans l'appli Android
- Fait : bouton « Scanner le QR code du Mac » sur l'écran de connexion (`ScanActivity`, Camera2 + ZXing core 3.5.3 dans `android/lib/`, sha1 vérifié) ; le QR `island://…` rouvre l'écran rempli. Permission caméra, seulement pendant le scan.
- À vérifier : sur l'Oppo (écran verrouillé pendant mes essais, non testé à l'écran) et le S25 : permission caméra, aperçu droit, lecture du QR de Préférences → Téléphone.

## 21/12 soir — « Dernière étape » (autorisations guidées, Android)
- Fait (non vu à l'écran) : après l'appairage, écran `SetupScreen` : notifications, rester actif en arrière-plan (batterie), accessibilité (îlot). Un seul bouton « Continuer » ouvre la bonne page ; au retour, on enchaîne ; à la fin la télécommande s'ouvre. « Plus tard » le saute.
- À vérifier sur l'Oppo : la page d'accessibilité s'ouvre-t-elle directement sur Mirror (`ACCESSIBILITY_DETAILS_SETTINGS`) ou sur la liste ?

## Spotify par l'API officielle (22/12)
- Fait (pas encore essayé) : `SpotifyAPI.swift` (connexion PKCE, Client ID `c4c5781a…`, redirection `http://127.0.0.1:8888/callback`, jeton dans le Trousseau, 429 respecté), carte « Spotify » dans Expérimental, file en lecture seule, recherche, ajout à la fin, lancement d'album / artiste / titre. Éteint tant que le compte n'est pas relié.
- À essayer par Andy : installer, Réglages → Expérimental → Connecter Spotify, jouer un titre Spotify, ouvrir « À suivre » et chercher. Compte Premium requis ; mode « Personal » : lui + 5 personnes max.
- Pas fait : téléphone (RemoteServer+Queue), « Précédemment » pour Spotify, YouTube Music, Tidal.
- (22/12 soir) Spotify : connexion partagée Mac ↔ téléphone (`spotify_auth`), file/recherche/ajout/lancement sur Mac et Android (`SpotifyWeb.java`), « En dernier » en blanc + tirage jusqu'au bout (irisé), pas de logo Apple sur le Lossless de Spotify. Impossible avec l'API : « En premier », retirer, réordonner. Lossless Android = réglage manuel (Spotify ne le dit pas).
- À retenir : l'avertissement Samsung « accès complet » (service d'accessibilité) fait peur ; à traiter avant d'ouvrir aux autres (édition Play, ou réduire la portée).
- (22/12 13:20) Fermeture coincée : cause trouvée (le SIGTERM de `pkill` appelait `terminate` DANS un bloc de la file principale : la fermeture douce attendait des blocs de cette même file, jamais exécutés). Corrigé (`RunLoop.main.perform`), à confirmer à la prochaine installation avec de la musique en lecture.
- **(22/12 après-midi, état pour reprendre)** Tout est poussé (dernier commit : « plus de bouton Vider, listes de lecture dans la recherche, lancement sur un appareil quand aucun n'est actif »), mais **PAS installé** sur le Mac ni le S25 : installer d'abord (`./build.sh` relance Mirror ; `adb -s RFGYB2ZJ1ZV install -r android/island.apk`). Audit Apple Music/Deezer vs Spotify fait : tout est au même niveau sauf « En premier », retirer, déplacer, vider (API). Bouton Vider masqué (il ne pouvait rien faire).
  - **Bug ouvert 1 : bouton des appareils (Spotify Connect) « ne fait rien »** pour Andy, sur Mac et téléphone. Aucune ligne « Spotify Connect : demande vers … » dans `~/Library/Logs/Island.log` après son clic : la demande ne part pas (`DeviceMenu.connect`, `viaSpotify` peut-être faux ; vérifier aussi `spotify.activeType`, logcat `MirrorSpotify`). Lui faire cliquer une fois puis lire les journaux.
  - **Bug ouvert 2 : pause du micro lente (3-4 s au lieu de 0,5 s)**, toutes plateformes. Le journal montre micro → fondu → pause en ≈ 1 s mais le son s'arrête 2-3 s plus tard : `branchement false` au début du fondu (nouvelle prise par app créée pendant le fondu ; première descente attend 8×30 ms, prise muette jusqu'à « landed » ; régression possible de mon changement d'ordre du gain dans `AppVolume.apply`). Mesure : ligne « fondu fini, pause envoyée … ms ».
  - À confirmer : la fermeture ne se coince plus (musique en lecture) ; « Précédemment » pour Spotify (`historyPick` → `findSongs`, non vérifié) ; recherche de listes de lecture ; lancement sans appareil actif ; glissé / tirage sur le S25 ; badge Lossless (la valeur 5 de `audio.play_bitrate_enumeration` = sans perte n'est pas vérifiée).
  - Idée en attente (sans réponse d'Andy) : « supprimer » = masquer le titre dans Mirror et sauter quand Spotify y arrive (limites : bref son, Mirror doit tourner, doublons ambigus). Oppo Reno 6 : ancien APK. Reste : mesure de batterie S25, badge Hi-Res, avertissement d'accessibilité avant l'ouverture au public.
