#!/bin/sh
# Met à jour la démo de aurare.app/mirror avec l'île telle qu'elle est dans le code (≈ 5 min) :
#   sh web-demo.sh          dessine les états dans le dossier du site
#   sh web-demo.sh --push   … puis les commite et les pousse (le site se redéploie tout seul)
# C'est l'app qui se dessine (Sources/Island/Parts.swift) : icônes, marges, arrondis, textes. La page ne fait qu'animer.
# Les pochettes viennent du dossier ASSETS, gardé hors de ce dépôt public.
set -e
cd "$(dirname "$0")"
SITE="${SITE:-$(cd ../site && pwd)}"
ASSETS="${ASSETS:-$(cd ../raw && pwd)/.workbench/mirror-page/assets}"
[ -d "$ASSETS" ] || { echo "Dossier des images introuvable : $ASSETS"; exit 1; }
swift build -c release
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
ISLAND_LANG=en "$(swift build -c release --show-bin-path)/Island" --parts "$ASSETS" "$TMP/island"
[ -s "$TMP/island/parts.json" ] || { echo "Rien n'a été dessiné"; exit 1; }
rm -rf "$SITE/public/mirror-demo/island"
mv "$TMP/island" "$SITE/public/mirror-demo/island"
echo "Démo à jour dans $SITE/public/mirror-demo/island"
if [ "$1" = "--push" ]; then
  cd "$SITE"
  # seulement si le site n'a rien d'autre en attente d'être poussé : on ne publie pas un travail en cours
  git fetch -q origin main
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || { echo "Le site a des commits pas poussés : images prêtes, à pousser à la main."; exit 0; }
  git add public/mirror-demo/island
  if git diff --cached --quiet -- public/mirror-demo/island; then echo "Rien n'a changé."; exit 0; fi
  git commit -qm "Site : la démo de /mirror suit la dernière version de Mirror" -- public/mirror-demo/island
  git push origin HEAD:main
fi
