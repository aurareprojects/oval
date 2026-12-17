# Ce qui se passe sur le téléphone, dans l'îlot (inventaire du 17/12/2026, 1.2.85)

Code : `Live` (écoute), `LiveRules` (tri, pur et testé), `LiveView` (dessin dans la pilule).
Une icône à gauche de la caméra, un compteur ou un mot à droite. Si deux choses sont en cours, l'ordre est :
appel, minuteur, chrono, enregistrement, GPS, partage de connexion, torche. Un message bref passe devant 2,6 s.
Toucher la pilule ouvre l'îlot sur un aperçu de ce qui est en cours (`LiveCard`) : compteur, boutons de la notification de l'app, « Ouvrir » ; la torche s'éteint et se rallume, avec une barre d'intensité à crans (`TorchBar`, Android 13+, `Live.torchSteps`) qui entre en douceur ; les boutons rebondissent sans être coupés (`clipChildren` coupé sur la page). Depuis la 1.2.87.
Quand un minuteur sonne, l'îlot s'ouvre sur « Minuteur terminé » (Arrêter, Redémarrer : Mirror touche les boutons de la bannière de l'Horloge via l'accessibilité). Un trajet qui se termine à destination affiche « Arrivé » 5 s. Ces fins d'activité sont `Kind.ALARM` (`LiveRules`) et `Live.removed`.
L'îlot ouvert est un bandeau de pages côte à côte qui suivent le doigt : notifications (pilule en cloche, toujours là) ◂ lecteur (départ) ▸ agenda ▸ activités en cours, dans l'ordre d'importance. La bulle change de hauteur avec elles, des pilules fixes en bas disent où on est. Le bouton principal (pause, raccrocher, stop, éteindre…) est plein, de la couleur de l'activité.
Ce que la pilule montre d'abord : appel, minuteur, chrono, enregistrement, trajet, partage de connexion, torche (cet ordre, `LiveRules.Kind`) ; un message bref (charge, vibreur, écouteurs) passe devant 2,6 s ; la roue de « Remplacer l'affichage d'Android » passe devant tout.
L'Horloge de Samsung ne déclare pas son compteur : il est lu dans la vue de son Now Bar (`Live.samsungClock`), et sa notification « résumé de groupe » est ignorée.

| Quoi | Dans l'îlot | Toucher | D'où on le sait | Essayé |
|---|---|---|---|---|
| Appel qui sonne | téléphone vert | l'appel | notification « appel » en cours | émulateur, vrai appel simulé |
| Appel en cours | téléphone vert + durée | l'appel | idem, avec son compteur | émulateur |
| Minuteur (Horloge de Google) | minuteur orange + temps restant | l'Horloge | sa notification (temps lu dans sa clé de tri) | émulateur, vraie app |
| Chrono | chrono orange + temps | l'app | notification « chrono » avec compteur | émulateur, notification de test ; **pas l'Horloge en vrai** |
| Navigation GPS | flèche bleue + distance | Maps | notification « navigation », distance lue dans son texte | émulateur, notification de test ; **pas Maps en vrai** |
| Enregistrement vocal ou d'écran | point rouge (+ durée si donnée) | l'app | notification du dictaphone ou du système | **pas essayé** |
| Partage de connexion | antenne verte | réglages réseau | annonce du système | **pas essayé** (rien à partager sur l'émulateur) |
| Lampe torche | torche jaune « On » | **l'éteint** | Android le dit directement | émulateur |
| Branché au chargeur | éclair vert + %, 2,6 s | | annonce du système | émulateur |
| Silencieux / vibreur / sonnerie | cloche + mot, 2,6 s | | annonce du système | émulateur (vibreur) |
| Écouteurs branchés | casque + nom, 2,6 s | | Android le dit directement | **pas essayé** |
| Musique, vidéo | pochette + barres | le lecteur | déjà là avant | |
| Notifications, volume, fichiers | cartes et jauge | | déjà là avant | |

## Doublons avec One UI (recensé sur un S25, One UI 9, 17/12, 1.2.86)
Option « Remplacer l'affichage d'Android », code : `OneUi`.

| Quoi | One UI montre | Comment on l'enlève |
|---|---|---|
| Lampe torche | pastille bleue dans la barre d'état | sa notification (`com.android.systemui`, tag `Flashlight`) mise en sourdine par Mirror |
| Minuteur, chrono | pastille + Now Bar | Réglages « Contenu dynamique » › Horloge, coupé par accessibilité |
| Maps | pastille + Now Bar | « Contenu dynamique » › Maps |
| Dictaphone, lecteur de musique | pastille + Now Bar | « Contenu dynamique » › Enregistreur vocal, Lecteur multimédia |
| Appel, enregistrement d'écran | pas recensés | rien pour l'instant |

La page s'ouvre par `com.samsung.settings.NowBarLiveNotificationSettings`. Ses interrupteurs ne sont pas « importants pour l'accessibilité » :
il faut `FLAG_INCLUDE_NOT_IMPORTANT_VIEWS` et écouter les changements de contenu le temps du réglage. `uiautomator dump` suspend les services
d'accessibilité : ne pas s'en servir pendant que Mirror fait le réglage.

## Ce qu'Android ne permet pas, ou mal
- **Micro ou caméra utilisés par une autre app** : Android dit qu'un micro enregistre (`MicWatch` s'en sert déjà) et qu'une caméra est prise, sans permission, mais pas par quelle app. Faisable, pas encore dans la pilule (TODO B4).
- **Face ID / empreinte, paiement sans contact** : aucune annonce aux autres apps.
- **Batterie des écouteurs Bluetooth** : pas d'API publique propre, mais plusieurs chemins non garantis existent. À essayer (TODO B3).
- **Raccrocher ou couper le micro depuis l'îlot** : possible seulement via les boutons de la notification de chaque app, ou en devenant l'app Téléphone par défaut. Pour l'instant toucher ouvre l'appel.
- **Mode Ne pas déranger / Concentration** : lisible seulement avec une autorisation spéciale de plus ; pas demandé.
- **Partage de connexion** : Android ne le promet pas aux apps ; l'annonce existe mais un constructeur peut la retirer.
- **Minuteur et chrono d'une autre marque** (Samsung, Oppo…) : ça marche si leur app déclare un compteur dans sa notification ; sinon l'icône peut manquer ou rester sans temps.
- Il faut l'accès aux notifications de Mirror pour appel, minuteur, chrono, enregistrement et GPS. Le reste marche sans.
