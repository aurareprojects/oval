#!/bin/sh
# Refabrique les images du design à partir des pages HTML de ce dossier (avec Chrome).
# Les PNG sont gardés dans le projet : à relancer seulement si le design change.
set -e
cd "$(dirname "$0")"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
shot() {   # page, largeur, hauteur, échelle, image
  "$CHROME" --headless --disable-gpu --hide-scrollbars --allow-file-access-from-files --default-background-color=00000000 \
    --virtual-time-budget=2000 --window-size="$2,$3" --force-device-scale-factor="$4" \
    --screenshot="$PWD/$5" "file://$PWD/$1" >/dev/null 2>&1
}
shot wordmark.html 714 234 1 wordmark.png
cp wordmark.png ../web/wordmark.png
cp wordmark.png ../android/res/drawable-xxxhdpi/wordmark.png
shot dmg.html 660 460 1 dmg.png
shot dmg.html 660 460 2 dmg@2x.png
shot halo.html 390 960 2 halo.png
cp halo.png ../web/halo.png
cp halo.png ../android/res/drawable-xhdpi/halo.png
shot android-island.html 1960 880 1 android-island.png
