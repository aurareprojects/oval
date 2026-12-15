# TODO — Oval (ex-Island)

Version installée : 1.0.11. Cette liste est celle d'Oval seulement ; celle de RAW est dans `rawbyaurare/TODO.md`.

## À tester par Andy
- [ ] **Glisser à la souris** (15/12, non publié, compilé mais pas installé) : clic et glisser de côté change de page ; sur la pochette, titre suivant / précédent. Ne doit pas gêner la barre de progression ni les clics sur les boutons.
- [ ] Réveil après veille (le son qui saccadait, corrigé).
- [ ] Clic sur un évènement → ouvre Calendrier.
- [ ] Télécommande 1.0.11 sur son vrai téléphone.
- [ ] Installation chez son ami.

## À faire
1. **Deezer du téléphone → l'ordi** (à discuter) : d'abord voir si Deezer propose de choisir le Mac comme sortie ; sinon bouton « Jouer sur l'ordi » (pause du Deezer du téléphone via l'accès aux notifications), plutôt qu'automatique ; même Wi-Fi.
2. Panneau de notifications au glissement (macOS ne donne pas les notifications des autres apps : à étudier).
3. Réglage de langue.
4. Préférences grisées « Bientôt » : Concentration, écran verrouillé, fichiers, météo, vue mois (voir `PREFERENCES.md`).
5. Mettre à jour le README (daté : phases, « Island.app », « À suivre »).

## Rappels
- Sauvegarder le certificat local « Island (signature locale) » et `android.keystore` / `android.pass` (`~/Library/Application Support/Island/`).
- Publier : git propre, `./release.sh X.Y.Z`, puis `gh release edit` ; demander avant.
- Ne jamais appeler `MRMediaRemoteSetOverriddenNowPlayingApplication`.
