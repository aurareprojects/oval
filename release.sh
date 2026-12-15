#!/bin/sh
# Publie une version : « ./release.sh 1.0.1 ». Les Oval déjà installés se mettent à jour seuls.
set -e
cd "$(dirname "$0")"
VERSION="$1"
[ -n "$VERSION" ] || { echo "usage : ./release.sh 1.0.1"; exit 1; }
# Sans ce certificat, les apps installées refuseraient la mise à jour.
security find-identity -p codesigning | grep -q "Island (signature locale)" || { echo "Certificat de signature absent : ne rien publier."; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Des changements ne sont pas enregistrés (git)."; exit 1; }
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" Info.plist
# L'appli Android ne change de numéro que si elle a changé.
LAST="$(git describe --tags --match 'v*' --abbrev=0 2>/dev/null || true)"
if [ -n "$LAST" ] && ! git diff --quiet "$LAST" -- android/src android/res android/AndroidManifest.xml; then
  echo $(($(cat android/VERSION) + 1)) > android/VERSION
fi
./package.sh
ditto -c -k --keepParent /Applications/Oval.app dist/Oval.zip
git diff --quiet || git commit -qam "Version $VERSION"
git tag "v$VERSION"
gh release create "v$VERSION" --repo aurareprojects/oval --title "Mirror $VERSION" --notes "Mirror $VERSION" \
  dist/Oval.zip dist/Oval.dmg dist/Oval.apk
echo "Version $VERSION publiée."
