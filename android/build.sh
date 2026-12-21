#!/bin/sh
# Fabrique android/island.apk avec les outils Android du Mac (sans Gradle).
set -e
cd "$(dirname "$0")"
SDK="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
TOOLS="$SDK/build-tools/36.1.0"
JAR="$SDK/platforms/android-36/android.jar"
# « sh build.sh » : édition complète (island.apk) ; « sh build.sh play » : édition Play (island-play.apk), voir ../docs/DECOUPAGE.md.
EDITION="${1:-full}"
if [ "$EDITION" = play ]; then MANIFEST=AndroidManifest.play.xml; APK=island-play.apk; OUT=build-play; else MANIFEST=AndroidManifest.xml; APK=island.apk; OUT=build; fi
KEYS="$HOME/Library/Application Support/Island"
rm -rf "$OUT" && mkdir -p "$OUT/gen" "$OUT/classes" "$KEYS"
# Aucun certificat dans l'appli : la même sert à tout le monde.
cp -R res "$OUT/res"
# La page des réglages voyage dans l'appli : elle s'ouvre aussi quand le Mac est injoignable (4G, Mac éteint).
mkdir -p "$OUT/assets"
cp fonts/inter.ttf "$OUT/assets/inter.ttf"
for f in remote.html remote.css remote.js wordmark.png icon-192.png manifest.webmanifest; do cp "../web/$f" "$OUT/assets/$f"; done
"$TOOLS/aapt2" compile --dir "$OUT/res" -o "$OUT/res.zip"
"$TOOLS/aapt2" link -o "$OUT/base.apk" -I "$JAR" -A "$OUT/assets" --manifest "$MANIFEST" "$OUT/res.zip" \
  --java "$OUT/gen" --version-code "$(cat VERSION)" --version-name "0.$(cat VERSION)" --replace-version --min-sdk-version 30 --target-sdk-version 36
javac -nowarn -source 11 -target 11 -classpath "$JAR:lib/zxing-core-3.5.3.jar" -d "$OUT/classes" \
  src/app/aurare/island/*.java src/com/apple/android/music/playback/queue/*.java "$OUT/gen/app/aurare/island/R.java"
"$TOOLS/d8" --lib "$JAR" --min-api 30 --output "$OUT" $(find "$OUT/classes" -name '*.class') lib/zxing-core-3.5.3.jar
(cd "$OUT" && zip -q base.apk classes.dex)
"$TOOLS/zipalign" -f 4 "$OUT/base.apk" "$OUT/aligned.apk"
# La clé de signature reste sur ce Mac (hors du code). Sans elle, plus de mise à jour.
if [ ! -f "$KEYS/android.keystore" ]; then
  umask 077
  openssl rand -hex 16 > "$KEYS/android.pass"
  keytool -genkeypair -keystore "$KEYS/android.keystore" -storepass:file "$KEYS/android.pass" \
    -keypass:file "$KEYS/android.pass" -alias island -keyalg RSA -keysize 2048 -validity 9000 -dname "CN=Island"
fi
"$TOOLS/apksigner" sign --ks "$KEYS/android.keystore" --ks-pass "file:$KEYS/android.pass" --out "$APK" "$OUT/aligned.apk"
rm -f "$APK.idsig"
echo "android/$APK prêt"
