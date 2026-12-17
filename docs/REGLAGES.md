# Réglages Mac / Android : inventaire (17/12/2026, lot C1)

Ce qui est déjà partagé, ce qui n'a de sens que d'un côté, et ce qui reste à décider. Rien n'est codé de nouveau ici : c'est la base pour le faire.

## Déjà partagé
- **Aspect du lecteur** (barres, favori, shuffle, repeat, copier, onde) : réglé sur le Mac, envoyé au téléphone (message `look`, `IslandLink`), gardé dans `look.*`. Sens unique Mac → téléphone.
- **8 réglages du Mac modifiables depuis le téléphone** (`prefs_get` / `prefs_set`, liste fermée `RemoteServer.phonePrefs`) : un seul morceau à la fois, reprise auto, pause au micro, notifications, fermer les bannières, son du calendrier, carillon, couleur du calendrier. Sens téléphone → Mac.
- **Langue** : chacun la sienne (`Tr.choice` sur le Mac, `lang` sur Android).

## Seulement Android (aucun équivalent sur le Mac)
Activités du téléphone dans la pilule (`live.island`), notifications dans l'îlot (`notifs.island`), « Remplacer l'affichage d'Android » (`replace.system`), position de la pilule (`nudge.*`), teinte (`tint`).

## Seulement Mac (aucun sens sur le téléphone)
Dock, plein écran / Mission Control / capture, écran choisi, encoche simulée, largeur / hauteur d'encoche, survol, remplacer le volume et la luminosité de macOS, calendrier (délai, agendas).

## Qui a un équivalent des deux côtés, mais pas relié
| Réglage | Mac | Android |
|---|---|---|
| Qualité Deezer (Hi-Fi) | `audiophile` (autre usage : le son du Mac) | `deezer.hifi` |
| Durée des messages brefs (charge, écouteurs) | `batteryDuration`, `connectivityDuration` | fixe, 2,6 s (`Live.FLASH_MS`) |
| Batterie, écouteurs : afficher oui / non | `battery`, `connectivity` | toujours montrés |
| Volume « Décibel » (blanc, orange, rouge) | existe | n'existe pas, ne s'active pas depuis le téléphone |

## À décider avec Andy avant de coder
1. **Qui gagne à la première connexion** : proposition : le Mac (il est l'hôte), puis chaque changement passe dans les deux sens, le dernier gagne.
2. **Quels réglages relier** : proposition : aspect du lecteur (dans les deux sens), Hi-Fi Deezer, durée des messages brefs, charge / écouteurs oui-non. Le reste reste d'un seul côté, grisé ou absent de l'autre.
3. **Où les montrer sur le Mac** : une page « Téléphone » existe déjà (connecter, oublier) ; les réglages d'Android pourraient s'y ajouter, avec le téléphone branché seulement.
4. **« Décibel » sur Android** : seuil différent avec des écouteurs branchés (idée d'Andy), jauge qui change de couleur comme sur le Mac.

## Faisable ou pas, noté pour la suite
- **C2, Always On Display** : Android ne laisse pas une app dessiner sur l'AOD d'un Samsung. Ce qui existe : un écran de veille (`DreamService`) pendant la charge. À proposer à Andy plutôt qu'un vrai AOD, et à lui dire.
- **D1, D2, likes entre plateformes** : il faut les accès de chaque service (Deezer, Apple Music) pour liker et vérifier un doublon ; pas faisable sans ces clés, à voir plateforme par plateforme.
