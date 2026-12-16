#!/bin/sh
# Publie une version : « ./release.sh 1.0.1 ». Les Mirror déjà installés se mettent à jour seuls.
set -e
cd "$(dirname "$0")"
VERSION="$1"
[ -n "$VERSION" ] || { echo "usage : ./release.sh 1.0.1"; exit 1; }
# Sans ce certificat, les apps installées refuseraient la mise à jour.
security find-identity -p codesigning | grep -q "Island (signature locale)" || { echo "Certificat de signature absent : ne rien publier."; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Des changements ne sont pas enregistrés (git)."; exit 1; }
# Une phrase en double dans les traductions fait planter l'app en anglais : ne rien publier.
python3 -I -c 'import re, sys
keys = re.findall(r"\"((?:[^\"\\]|\\.)*)\"\s*:\s*\"(?:[^\"\\]|\\.)*\"", open("Sources/Island/TrEnglish.swift").read())
twice = sorted({k for k in keys if keys.count(k) > 1})
sys.exit("Traductions en double : " + ", ".join(twice) if twice else 0)'
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Info.plist
# L'appli Android ne change de numéro que si elle a changé.
LAST="$(git describe --tags --match 'v*' --abbrev=0 2>/dev/null || true)"
if [ -n "$LAST" ] && ! git diff --quiet "$LAST" -- android/src android/res android/AndroidManifest.xml; then
  echo $(($(cat android/VERSION) + 1)) > android/VERSION
fi
./package.sh
# L'archive de mise à jour garde l'ancien nom : les versions déjà installées cherchent « Oval.app » dedans.
ditto /Applications/Mirror.app dist/zip/Oval.app
ditto -c -k --keepParent dist/zip/Oval.app dist/Oval.zip
rm -rf dist/zip
git diff --quiet || git commit -qam "Version $VERSION"
git tag "v$VERSION"
gh release create "v$VERSION" --repo aurareprojects/oval --title "Mirror $VERSION" --notes "Mirror $VERSION" \
  dist/Oval.zip dist/Mirror.dmg dist/Mirror.apk
echo "Version $VERSION publiée."

# La démo de aurare.app/mirror montre ce dessin : on la remet à jour (une panne ici ne défait pas la version).
sh web-demo.sh --push || echo "⚠️  Démo du site pas mise à jour : relancer « sh web-demo.sh --push »."
