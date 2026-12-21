# Audit des ressources (21/12) : première passe

## Mesuré
| | Mac (M1 Pro, sortie PreSonus 26 voies) | Android (Galaxy S25, écran éteint, sur USB) |
|---|---|---|
| CPU au repos | 0,8 % d'un cœur, ~19 réveils/s (`top`) | ~0,2 % d'un cœur (2 à 3 ticks par 30 s) |
| Mémoire | 97 Mo | 138 Mo PSS (39 Mo de tas natif, 10 Mo de tas Java) |
| Fils | 5 | 33 |

## Trouvé
- **Mac : un branchement audio (« tap » + moteur de lecture) reste ouvert en permanence** quand le volume de Mirror est sous 100 % et que la sortie n'a pas de volume système (ici l'interface PreSonus, volume Mirror à 30 %). C'est voulu (le volume logiciel passe par là) mais ça coûte : un fil audio actif, `AppVolume.sweep()` chaque seconde, et du travail dans `coreaudiod` (1,8 % de CPU ; le code note 7 à 13 % d'un cœur sur une carte à 26 voies). Piste : lâcher le branchement général quand plus rien ne joue depuis N secondes et le reprendre au démarrage de la lecture (risque : un à-coup au départ, à écouter).
- **Mac : minuteurs permanents** : fenêtres plein écran (2 s), sortie audio (5 s), micro (5 s), bannières (30 s), serveur (30 s). Chacun est léger ; ensemble ils expliquent une partie des réveils. Piste : regrouper (une seule horloge à 5 s) et leur donner de la tolérance.
- **Android** : pas de WakeLock, pas d'alarme, pas de WifiLock. La liaison avec le Mac envoie un ping toutes les 12 s, mais ces minuteurs Java s'arrêtent quand le téléphone dort (ils ne le réveillent pas) : le coût réel vient des paquets du Mac. Animation infinie : seulement les barres de la pilule pendant la lecture (60 images/s, voir `BarsView`) ; piste : 30 images/s.
- Écran gardé allumé tant que l'îlot est déplié (`setKeepScreenOn`) : voulu.

## Pas encore mesuré (il faut le téléphone débranché)
Le S25 est sur USB : Android ne compte pas la batterie utilisée par appli pendant la charge. Protocole : débrancher le S25 (batterie ≥ 80 %), l'utiliser normalement 3 à 4 h avec Mirror relié au Mac, rebrancher, puis `adb shell dumpsys batterystats --charged app.aurare.island` (les statistiques ont été remises à zéro le 21/12 à 18:2x).
Aussi à mesurer : image par image de la pilule pendant la lecture (`dumpsys gfxinfo app.aurare.island`).

## Corrigé le 21/12 (soir)
- Mac : les cinq minuteurs permanents ont maintenant de la tolérance (le système regroupe leurs réveils). Mesure à refaire.
- Android : les barres de la pilule tournent à 30 images/s au lieu de 60.
- **Pas touché, volontairement : le branchement audio permanent du Mac.** Le code le garde exprès sous 100 % : « sinon un son qui démarre passerait à plein volume ». Le lâcher au repos risquerait un fort à-coup de volume à la reprise de la lecture. À ne rouvrir que si on trouve un moyen sûr (par exemple le reprendre avant la première image de son).
