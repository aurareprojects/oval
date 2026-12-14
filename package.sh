#!/bin/sh
# Fabrique dist/Island.dmg à donner à quelqu'un : l'app Mac (puces Apple et Intel), qui
# contient l'appli Android (le téléphone la télécharge en scannant le QR code).
set -e
cd "$(dirname "$0")"
sh android/build.sh
./build.sh --tous                          # installe aussi la nouvelle version ici
rm -rf dist && mkdir -p dist/dmg
ditto /Applications/Island.app dist/dmg/Island.app
ln -s /Applications dist/dmg/Applications
cp "Lisez-moi.txt" dist/dmg/
hdiutil create -quiet -volname Island -srcfolder dist/dmg -ov -format UDZO dist/Island.dmg
cp android/island.apk dist/Island.apk      # au cas où : envoyer l'appli directement
rm -rf dist/dmg
echo "dist/Island.dmg et dist/Island.apk prêts"
