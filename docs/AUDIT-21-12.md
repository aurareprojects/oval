# Audit du 21/12/2026 (Mac + Android + web)

## Corrigé
- Mac : lectures du micro regroupées (premier événement immédiat), propriétaires audio en cache, boucle de `Tap` sans allocation, barre de progression au repos : CPU en lecture ≈ 1–2 % (avant 13–29 %).
- Mac : le contrôle « plein écran » (toutes les 2 s) ne lit plus la liste des fenêtres quand le réglage est éteint.
- Android : sur Android 12+, le signal « Home / récents » (`ACTION_CLOSE_SYSTEM_DIALOGS`) n'est plus envoyé aux apps : l'îlot ouvert se ferme maintenant quand une autre app prend l'écran (service d'accessibilité). Concerne l'Oppo Reno 6 si Android 12.
- Web : minuteries de la page de télécommande arrêtées quand l'onglet est caché.
- Fichiers longs découpés (Mac et Android), plus de doublon de composants.

## Vérifié, rien à changer
- `javac -Xlint:all` : seulement des dépréciations (API anciennes encore valides).
- Contextes statiques = contexte d'application (pas de fuite d'activité) ; récepteurs et rappel réseau retirés à `onDestroy`.
- Toutes les connexions HTTP ont des délais (connexion + lecture) ; aucun WakeLock ni alarme ; accéléromètre seulement îlot ouvert.
- Minuteries Mac : toutes invalidées ou à vie du processus ; aucune < 0.5 s hors rampes de volume et écoute du son (actives seulement quand utiles).

## Reste (non fait, assumé)
- `web/remote.js` (1350 lignes) non découpé ; avertissements Swift de dépréciation (`onChange(of:perform:)`).
- Batterie réelle sur une journée : à mesurer (`adb shell dumpsys batterystats --reset` le matin, `… app.aurare.island` le soir).
- Oppo Reno 6 : non branché pendant l'audit.
