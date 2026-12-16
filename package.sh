#!/bin/sh
# Fabrique dist/Mirror.dmg à donner à quelqu'un : l'app Mac (puces Apple et Intel), qui
# contient l'appli Android (le téléphone la télécharge en scannant le QR code).
set -e
cd "$(dirname "$0")"
# L'outil qui met en page la fenêtre du DMG (dmgbuild, licence MIT), installé une fois ici.
[ -x .tools/bin/dmgbuild ] || { python3 -m venv .tools && .tools/bin/pip install -q dmgbuild; }
sh android/build.sh
./build.sh --tous                          # installe aussi la nouvelle version ici
rm -rf dist && mkdir -p dist
# Le fond en deux tailles (écran normal et Retina) dans un seul fichier.
tiffutil -cathidpicheck design/dmg.png design/dmg@2x.png -out dist/fond.tiff 2>/dev/null
.tools/bin/dmgbuild -s design/dmg.py -D fond=dist/fond.tiff Mirror dist/Mirror.dmg >/dev/null
rm dist/fond.tiff
cp android/island.apk dist/Mirror.apk    # au cas où : envoyer l'appli directement
echo "dist/Mirror.dmg et dist/Mirror.apk prêts"
