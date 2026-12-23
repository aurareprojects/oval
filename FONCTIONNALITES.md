# Mirror : tout ce que fait l'app

Du point de vue de la personne qui s'en sert. À mettre à jour à chaque fonctionnalité ajoutée, changée ou retirée (dans le même commit). État au 17/12/2026, version 1.2.85.

## De base et expérimental (depuis le 21/12)
- De base, Mirror est un lecteur et une télécommande : le lecteur de l'îlot du Mac, la télécommande sur le téléphone, le pont entre la musique du Mac et celle du téléphone (Apple Music, Deezer, puis les autres services), les fichiers entre les deux. Aucun accès spécial n'est demandé : sur Android seulement le réseau local et les notifications du service, sur Mac l'Automatisation et le Réseau local. — En test
- Expérimental, éteint au départ, chaque droit n'étant demandé qu'au moment d'allumer la fonction (Mac : pages Notifications, Calendrier, Barres de macOS, Son ; Android : Réglages › Expérimental) : notifications dans l'îlot, agenda, activités du téléphone (appel, minuteur, torche, trajet, écouteurs), vidéos / vocaux / autres apps, îlot flottant sur le téléphone, remplacer volume et luminosité du Mac, une seule musique à la fois. — En test
- Deux éditions Android : « Play » (sans service d'accessibilité ni installation de mises à jour) et complète (avec l'onglet Expérimental). — En test

- Mirror ne s'occupe que des lecteurs de musique (Apple Music, Deezer, Spotify et les autres) : tant que « Vidéos et sites » (Expérimental) est éteint, il ne met jamais en pause ni n'écoute YouTube, un navigateur, Ableton, DaVinci ou RAW. — En test
- Les fichiers entre le Mac et le téléphone sont expérimentaux : éteints au départ, à allumer sur les deux appareils (Mac : Expérimental › Fichiers ; téléphone : Réglages › Expérimental › Fichiers). — En test

## Sur le Mac
- Un îlot par écran : autour de l'encoche du MacBook, en pilule sur les autres écrans.
- Fermé : pochette et barres audio. Au survol : le lecteur (lecture, pause, suivant, précédent, barre de temps, favori, mélange, répétition).
- « Lecture depuis … » : la playlist, l'album ou le mix en cours. Qualité du son (Lossless, Hi-Res, Atmos, HiFi), avec l'icône de l'app qui joue devant.
- Clic sur le titre : l'album ou la playlist dans l'app qui joue. Clic sur l'artiste : sa page. Clic sur la pochette : elle grandit au milieu du lecteur (titre et artiste dessous, tout le reste suit) ; un second clic la rend.
- « À suivre » : voir la file, jouer un titre, réordonner, chercher et ajouter, swipe pour supprimer, swipe jusqu'au bout pour remonter en haut, vider la file (d'abord les titres ajoutés à la main, puis toute la suite).
- Pages de côté, au trackpad à deux doigts (ou en glissant à la souris) : notifications à gauche, lecteur, calendrier du jour à droite (clic sur un évènement : Calendrier) ; l'îlot garde sa taille, des pilules en bas disent où on est (une cloche pour les notifications), et au bout ça rebondit en s'étirant. Plus de geste au bord de l'îlot. Même chose sur Android. En test.
- Page des notifications du Mac (à gauche du lecteur) : 3 à 4 lignes visibles, la photo de la personne avec le logo de l'app dans son coin (sinon l'icône de l'app), le nom, l'app, le message dessous. — En test
- Notifications de messages dans l'îlot : empilées (premier message, « n autres », dernier), réponse depuis l'îlot.
- Glisser un fichier sur l'îlot : il part sur le téléphone, en Wi-Fi, sans cloud.
- Alertes : batterie, AirPods, volume, luminosité. Volume général pour les cartes son à molette.
- Une seule musique à la fois : la dernière lancée gagne, fondus, reprise après une vidéo, pause quand le micro s'ouvre ou quand on lance autre chose. Un son du système ou d'un utilitaire (Réglages, CleanMyMac…) ne compte pas : il ne coupe rien, Ableton compris.
- Préférences (dont la langue, français / anglais), icône dans la barre des menus, mises à jour automatiques.

## Sur le téléphone (Android)
- La même pilule, autour de la caméra, par-dessus les autres apps ; ouverte, le geste retour la referme. Elle montre ce que joue le Mac ou le téléphone.
- Le même lecteur et la même « À suivre » (file, recherche, ajout, réorganisation, swipes), pour Apple Music et Deezer.
- Recherche : toucher un titre lance sa radio ; le glisser (ou « + ») le met à la suite. Les albums défilent avec des flèches sur les bords. La recherche est gardée dix minutes si on referme l'îlot, et c'est la même sur le Mac et sur le téléphone.
- Lancer un album directement depuis la recherche (Apple Music et Deezer, Mac et Android). En test.
- Secouer le téléphone, îlot ouvert : le lecteur laisse sa place à « Envoyer au Mac » (photos ou fichiers), secouer encore le ramène. En ligne.
- Îlot ouvert, les touches de volume montrent la jauge à la place de la qualité (Mac et Android). En test.
- Sur le téléphone, toucher un événement de l'agenda l'ouvre dans le calendrier par défaut, toucher une notification ouvre son app. En test.
- Qualité « HiFi » de Deezer sur le téléphone, lue sur l'écran de Deezer. En test.
- Sur Android, îlot ouvert : un bandeau de pages sous le doigt : notifications ◂ lecteur ▸ agenda ▸ ce qui est en cours (minuteur, torche, trajet…), dans la même bulle, avec rebond au bout. En test.
- Lancer la lecture avec le son à zéro le remonte à 10 % (Mac et Android). En test.
- « Précédemment » : en remontant la liste « À suivre », les titres déjà écoutés de la source qui joue. Toucher : le réécouter depuis son album. « + » ou swipe : le remettre en dernier ou en premier (Mac et Android). En test.
- Pendant qu'un mix ou un album se lance, le titre du lecteur devient une lumière irisée. En test.
- Depuis une notification de message venue de l'autre appareil, ouvrir l'app du même nom sur celui-ci. En test.
- Toucher le titre : l'album ou la playlist dans Deezer / Apple Music. Toucher l'artiste : sa page. Toucher la pochette : elle grandit au milieu du lecteur, un second toucher la rend.
- Passer la musique du Mac au téléphone et inversement, au même endroit du morceau ; choix de l'appareil.
- Boutons de volume pour le son du Mac ; quand c'est le téléphone qui joue, les touches de volume du Mac règlent le téléphone (avec les alertes de volume de Mirror activées). La barre de volume Android passe au-dessus de l'îlot.
- Notifications : la notification qui arrive s'affiche dans l'îlot, Android la garde dans son volet (comme sur iPhone : pas de page « Notifications » à gauche sur le téléphone) ; Instagram : la personne en titre, « Instagram · ton compte » dessous. — En test
- Logos des plateformes dessinés et identiques sur le Mac et le téléphone (YouTube, Apple Music, Deezer) ; badge HiFi de Deezer (lu à l'écran, demande le service d'accessibilité actif). — En test
- Notifications synchronisées avec le Mac, agenda du jour, fichiers reçus du Mac.
- Pause quand le micro du téléphone s'ouvre ou quand une vidéo joue avec le son.
- Ce qui se passe sur le téléphone s'affiche dans la pilule, comme sur un iPhone : appel et sa durée, minuteur, chrono, enregistrement, distance du GPS, partage de connexion, lampe torche ; un toucher ouvre l'îlot sur un aperçu avec les boutons (pause ou annuler un minuteur, éteindre et rallumer la torche, et son intensité par crans si le téléphone la règle) ; micro ou caméra utilisés (simple témoin orange ou vert, sans page) ; et quelques secondes : charge, silencieux ou vibreur, écouteurs branchés (avec leur batterie si Android la connaît). En test.
- Écouteurs Bluetooth : à la déconnexion, la pilule Android le dit un instant (« Déconnectés », en test, à raccourcir). Branchés : une icône AirPods à gauche des commandes du lecteur (Mac et Android), qui ouvre une carte avec leur nom et leur batterie quand l'appareil la donne (gauche, droite, boîtier sur Mac). Grisée quand le son vu joue sur l'autre appareil. En test.
- Passer la lecture du Mac au téléphone ou l'inverse montre la même lumière d'attente qu'un mix qui se prépare. En test.
- Samsung : « Remplacer l'affichage d'Android », un interrupteur qui enlève les pastilles de One UI en double avec l'îlot (torche, minuteur, chrono, Maps, lecteur) et remet tout comme avant quand on le désactive. En test.
- Téléphone : si Android (Samsung surtout) coupe tout seul le service d'accessibilité, un avertissement « Android a coupé l'îlot de Mirror » avec un bouton « Réactiver » apparaît en haut du lecteur. — En test
- Téléphone : si le service d'accessibilité est coupé (Samsung, ou « Forcer l'arrêt »), un message « L'îlot est coupé » (Réactiver / Plus tard / Plus me le dire) s'affiche à l'ouverture de Mirror, et une notification le rappelle toutes les 3 minutes. — En test
- Téléphone : si le Mac change d'adresse sur le Wi-Fi (la box en redonne une autre), le téléphone le retrouve tout seul par Bonjour, sans réappairer ; seul le Mac appairé est accepté (même clé). — En test
- Appairage avec le Mac sur le Wi-Fi ; mise à jour automatique de l'appli depuis le Mac.

## Apps de musique
- Ouvrir Deezer ou Apple Music quand rien ne joue : l'îlot passe sur cette app (Mac et Android).
- Apple Music et Deezer : tout.
- Spotify (en test, compte Premium relié dans Réglages → Expérimental → Connecter Spotify ; une seule connexion, partagée entre le Mac et le téléphone) : lecture, like, « À suivre » (lue de Spotify, rafraîchie toutes les 8 s liste ouverte), toucher une ligne pour la jouer (saute jusque-là), recherche titres / albums / artistes / listes de lecture, « En dernier » (blanc, irisé au bout du tirage) avec pastille des titres ajoutés, lancer un album / une liste / un mix (même sans appareil actif), bouton des appareils = bascule Spotify Connect Mac ↔ téléphone, Lossless sans logo Apple (réglage manuel sur Android). Impossible avec l'API de Spotify : « En premier », retirer, réordonner, vider la file (boutons masqués).
- Tidal, YouTube Music : à venir.

## Site
- aurare.app/mirror : présentation et téléchargement, avec une démo faite du vrai code de l'îlot (régénérée à chaque release par `web-demo.sh`).

- La durée totale du morceau est à droite de la barre de progression (plus le temps restant en négatif), sur Mac et Android. En test.
- Une liste « À suivre » courte grandit quand il y a un « Précédemment » à voir au-dessus. Sur Mac, la barre de recherche monte presque à la place des pilules des pages. En test.
- Un single trouvé dans les résultats d'albums de Deezer lance le mix de son titre (plus d'album d'un seul titre sans suite). En test.
- Mac : un morceau qui joue sur le téléphone colore les barres avec sa pochette et montre le logo de l'app (si elle est installée sur le Mac). En test.
- Réglages : les mêmes pages sur le Mac et le téléphone (Général, Lecture, Son, Alertes, Appareils, Expérimental, À propos) ; le haut des réglages du téléphone reste figé et les pages défilent dessous. Le téléphone pilote une vingtaine de réglages du Mac. — En test
- Recherche d'un artiste : ses pastilles rondes (photo et nom) forment une rangée au-dessus des albums, un toucher lance sa station (Apple Music) ou son mix (Deezer) ; les singles ne sont plus pris pour des albums. Mac et Android. En test.
- « Précédemment » : en remontant la liste, la fenêtre grandit au fil du défilement (5 titres au plus) et redescend en revenant sur « À suivre » ; une file courte garde sa taille. Mac et Android. En test.
- Mac : l'îlot s'efface quand une vidéo ou une app couvre tout l'écran ; téléphone : il s'efface à l'horizontale. En test.
- Volume du téléphone (touches, télécommande) : de 10 % en 10 %, comme sur le Mac. En test.
- Téléphone : lecture et pause en fondu, comme sur le Mac ; un titre, un album ou un mix lancé depuis la liste démarre en fondu sur les deux (plus de saut de volume). En test.
- Appairage à la main : le téléphone montre l'empreinte du Mac, à comparer avec celle de la fenêtre « Téléphone » du Mac. En test.
- Mac : un raccourci clavier (Réglages › Général › Raccourcis, vide au départ) ouvre l'îlot sur la recherche de « À suivre », curseur dedans, depuis n'importe quelle app, sur l'écran où est la souris. Aucun droit à demander. Mac seulement (pas de clavier sur le téléphone). En test.

## Détails du 21/12 (nuit)
- Qualité : Lossless / Hi-Res reconnus au débit publié par Apple Music (le codec annoncé ne dit rien), HiFi pour Deezer ; logo de Deezer = le cœur violet sur noir de 2023. — En test
- Mac : le morceau du téléphone en pause reste affiché dans l'îlot (comme celui du Mac), puis s'efface au bout du délai de repos. — En test
- Mac : fermer Mirror avec de la musique en route la met en pause en douceur (fondu et petite jauge dans l'îlot) ; les autres sons ne sont pas touchés, leur volume remonte doucement. — En test
- Téléphone : la page Agenda n'existe que si le calendrier du Mac est allumé ; sans aucune page, glisser de côté sur le lecteur change de titre (comme sur le Mac). — En test
- Android : scanner le QR du Mac dans l'appli, ou saisir l'adresse à la main ; une étape finale guide les autorisations. — En test

## Android : première connexion (21/12)
- Bouton « Connecter mon Mac » : scan du QR code du Mac dans l'appli (lecture même sur écran très lumineux), connexion directe ; saisie de l'adresse à la main en secours.
- Écran « Dernière étape » : notifications, rester actif en arrière-plan, accessibilité (îlot), un bouton, retour automatique dans l'appli.
- La pilule est toujours centrée sur l'écran, quelle que soit la position de la caméra.
- Mac : un téléphone qui se reconnecte garde une seule fiche ; liste des téléphones à jour tout de suite ; nouvelle fenêtre d'appairage.
