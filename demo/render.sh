#!/bin/sh
# Refilme la démo de aurare.app/mirror avec le code actuel de l'app (≈ 10 min).
#   sh demo/render.sh
# L'app joue elle-même le scénario de Sources/Island/Demo.swift, au ralenti, hors écran.
# Les vidéos arrivent dans le dossier du site (rawbyaurare/public/mirror-demo) : il reste à les commiter et pousser là-bas.
# Les pochettes, icônes et photos viennent du dossier ASSETS, gardé hors de ce dépôt public.
# Le curseur de la page est réglé sur ce scénario : si les temps ou les boutons bougent,
# ajuster aussi rawbyaurare/components/landing/mirror/MirrorStage.tsx.
set -e
cd "$(dirname "$0")/.."
SITE="${SITE:-$(cd ../rawbyaurare && pwd)}"
ASSETS="${ASSETS:-$SITE/.workbench/mirror-page/assets}"
[ -d "$ASSETS" ] || { echo "Dossier des images introuvable : $ASSETS"; exit 1; }
swift build -c release
BIN="$(swift build -c release --show-bin-path)/Island"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
for v in notch pill; do
  ISLAND_LANG=en DEMO_SPEED=0.25 "$BIN" --demo "$ASSETS" "$TMP/$v" $v
  ffmpeg -y -loglevel error -framerate 30 -i "$TMP/$v/%05d.jpg" -c:v libx264 -preset slow -crf 24 -pix_fmt yuv420p -movflags +faststart -an "$TMP/mac-$v.mp4"
  rm -rf "$TMP/$v"
done
mv "$TMP/mac-notch.mp4" "$TMP/mac-pill.mp4" "$SITE/public/mirror-demo/"
echo "Vidéos à jour dans $SITE/public/mirror-demo"
