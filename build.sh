#!/bin/sh
# Compile Island.app, remplace la version installée dans Applications et la relance.
# Usage : ./build.sh
set -e
cd "$(dirname "$0")"
# « ./build.sh --tous » : pour les Mac à puce Apple ET Intel (à donner à quelqu'un).
ARCHS="-arch $(uname -m)"
swift build -c release
BINARY="$(swift build -c release --show-bin-path)/Island"
if [ "$1" = "--tous" ]; then
  ARCHS="-arch arm64 -arch x86_64"
  swift build -c release --triple x86_64-apple-macosx14.0 --scratch-path .build-x86
  INTEL="$(swift build -c release --triple x86_64-apple-macosx14.0 --scratch-path .build-x86 --show-bin-path)/Island"
fi
rm -rf Island.app
mkdir -p Island.app/Contents/MacOS
if [ -n "$INTEL" ]; then
  lipo -create "$BINARY" "$INTEL" -output Island.app/Contents/MacOS/Island
else
  cp "$BINARY" Island.app/Contents/MacOS/Island
fi
cp Info.plist Island.app/Contents/Info.plist
mkdir -p Island.app/Contents/Resources
cp web/* Island.app/Contents/Resources/
cp Island.icns Island.app/Contents/Resources/   # dessinée par icon.swift
# Appli Android (voir android/build.sh), proposée au téléphone si elle est là.
if [ -f android/island.apk ]; then
  cp android/island.apk Island.app/Contents/Resources/
  cp android/VERSION Island.app/Contents/Resources/android.version
fi

# Lecteur de la source système (voir SystemSource.swift), avec sa licence BSD.
V=vendor/mediaremote-adapter
R=Island.app/Contents/Resources
mkdir -p $R/MediaRemoteAdapter.framework
cp $V/bin/mediaremote-adapter.pl $R/
cp $V/LICENSE $R/mediaremote-adapter-LICENSE
clang $ARCHS -dynamiclib -fobjc-arc -fvisibility=default -O2 -I$V/include -I$V/src \
  $V/src/adapter/*.m $V/src/private/MediaRemote.m $V/src/utility/*.m \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -o $R/MediaRemoteAdapter.framework/MediaRemoteAdapter
# File d'attente de l'app qui joue (voir queue/QueueBridge.m).
clang $ARCHS -dynamiclib -fobjc-arc -O2 queue/QueueBridge.m -framework Foundation -o $R/IslandQueue.dylib

# Certificat créé sur ce Mac s'il est là : macOS garde alors les autorisations
# (Accessibilité, Calendrier…) d'une version à l'autre. Sinon, signature anonyme.
ID="Island (signature locale)"
security find-identity -p codesigning | grep -q "$ID" || ID=-
codesign --force --sign "$ID" $R/MediaRemoteAdapter.framework/MediaRemoteAdapter
codesign --force --sign "$ID" $R/IslandQueue.dylib
codesign --force --sign "$ID" Island.app
pkill -x Island 2>/dev/null || true
while pgrep -x Island >/dev/null; do sleep 0.2; done   # sinon « open » rate la relance
# La version « installée », celle qui s'ouvre au démarrage du Mac.
rm -rf /Applications/Island.app
ditto Island.app /Applications/Island.app
rm -rf Island.app
open /Applications/Island.app
