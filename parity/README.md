# Planche de parité Mac ↔ Android

`sh parity/run.sh` photographie les mêmes états sur le Mac (mode `--snapshot`, sans fenêtre visible)
et sur l'émulateur Android (mode démo), puis assemble `parity/out/sheet.png` : Mac à gauche, Android à droite.
À lancer avant et après chaque changement d'allure : c'est la preuve que les deux restent pareils.

Prérequis : émulateur `emulator-5554` allumé, Mirror installé dessus (`sh android/build.sh` puis `adb install -r`),
`swift build -c release` fait. États : player, paused, queue, swipe.
