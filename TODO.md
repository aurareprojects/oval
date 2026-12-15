# TODO — Oval (ex-Island)

Version installée : 1.0.11. Cette liste est celle d'Oval seulement ; celle de RAW est dans `rawbyaurare/TODO.md`.

## À tester par Andy
- [ ] **Îlot : les pages suivent le doigt en direct** (15/12, installé) : trackpad et souris, aimant à la fin, résistance aux bords. Le glissé sur la pochette change toujours de titre (sans suivre en direct).
- [ ] **Carte son branchée en pleine lecture** : les branchements son sont refaits (journal « sortie changée »), plus de saccades.
- [x] **Mode ordinateur** (15/12, essayé par Andy, marche : choisir un titre / suivant / précédent / play sur le téléphone, le Mac joue ; la PAUSE depuis le téléphone ne marche pas (Deezer = un appareil à la fois, relance le Mac) : abandonnée, pause par la télécommande Oval ou le Mac ; petit bruit du téléphone à chaque appui, non résolu ; appli Android build 24, la ligne « Téléphone : … » du journal est du débogage à retirer) — ancien texte : : Réglages du téléphone → « Deezer joué sur l'ordinateur » (demande l'accès aux notifications ; sur Android récent : Infos de l'appli → ⋮ → Autoriser les réglages restreints d'abord). Lancer un titre dans Deezer sur le téléphone : il se met en pause, le Mac joue le même titre à la même seconde. À regarder : le petit bruit au démarrage, le bon titre trouvé, le retour du téléphone si le Mac échoue.
- [ ] **Glisser à la souris** (15/12, non publié, compilé mais pas installé) : clic et glisser de côté change de page ; sur la pochette, titre suivant / précédent. Ne doit pas gêner la barre de progression ni les clics sur les boutons.
- [ ] Réveil après veille (le son qui saccadait, corrigé).
- [ ] Clic sur un évènement → ouvre Calendrier.
- [ ] Télécommande 1.0.11 sur son vrai téléphone.
- [ ] Installation chez son ami.

## À faire
000. **Îlot flottant sur Android à la place de la télécommande** (idée d'Andy 15/12) : l'appli ne montre plus que les réglages ; un îlot comme celui du Mac, par-dessus tout, qui se déplie en télécommande flottante. Voir la discussion : plan en phases à valider.
00. **Télécommande : jouer un album ou une playlist** (demande d'Andy 15/12) : la recherche ne sait que chercher des titres et les mettre à la suite ; il veut aussi chercher / lancer un album ou une playlist entière (et ne pas devoir retaper l'album en cours). À étudier : Deezer (`deezer.pageSearch` renvoie aussi albums et playlists) et Apple Music (recherche iTunes `entity=album`) ; lancer = remplacer la file.
0. **MIS DE CÔTÉ le 15/12 (décision d'Andy)** : tout le mode ordinateur (Deezer et Apple Music, `PhoneWatch.AVAILABLE`, `RemoteServer.handoffEnabled`, ligne des réglages en commentaire dans `web/remote.html`) : ces apps n'aiment pas être pilotées par-derrière (risque pour le compte, tweaks). Code gardé. Ancien texte : **Mode ordinateur pour Apple Music** (15/12, installé, pas encore essayé ; appli Android build 26) : même principe que Deezer ; à essayer, la raison d'un échec est dans `~/Library/Logs/Island.log` (« Mode ordinateur (Apple Music) »). À retirer plus tard : lignes de débogage « Téléphone : … ».
1. **Deezer du téléphone → l'ordi** : fait en essai (mode ordinateur, ci-dessus). Pas de Deezer Connect pour le Mac. Si ça marche : couper le volume du téléphone pendant le mode pour cacher le bruit, puis d'autres sources (Spotify, Apple Music).
2. Panneau de notifications au glissement (macOS ne donne pas les notifications des autres apps : à étudier).
3. Réglage de langue.
4. Préférences grisées « Bientôt » : Concentration, écran verrouillé, fichiers, météo, vue mois (voir `PREFERENCES.md`).
5. Mettre à jour le README (daté : phases, « Island.app », « À suivre »).

## Rappels
- Sauvegarder le certificat local « Island (signature locale) » et `android.keystore` / `android.pass` (`~/Library/Application Support/Island/`).
- Publier : git propre, `./release.sh X.Y.Z`, puis `gh release edit` ; demander avant.
- Ne jamais appeler `MRMediaRemoteSetOverriddenNowPlayingApplication`.

## Idée : renommer l'app « Mirror »
Andy (15/12) : l'app reflète ce qui se passe sur l'ordi, dans les deux sens (médias du Mac → téléphone et inverse). À décider avant de renommer : nom du paquet Android, nom sur le Mac, icône, textes.
