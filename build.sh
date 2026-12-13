#!/bin/sh
# Compile et fabrique Island.app, puis la lance.  Usage : ./build.sh
set -e
cd "$(dirname "$0")"
swift build -c release
rm -rf Island.app
mkdir -p Island.app/Contents/MacOS
cp "$(swift build -c release --show-bin-path)/Island" Island.app/Contents/MacOS/Island
cp Info.plist Island.app/Contents/Info.plist
mkdir -p Island.app/Contents/Resources
cp web/remote.html Island.app/Contents/Resources/

# Lecteur de la source système (voir SystemSource.swift), avec sa licence BSD.
V=vendor/mediaremote-adapter
R=Island.app/Contents/Resources
mkdir -p $R/MediaRemoteAdapter.framework
cp $V/bin/mediaremote-adapter.pl $R/
cp $V/LICENSE $R/mediaremote-adapter-LICENSE
clang -dynamiclib -fobjc-arc -fvisibility=default -O2 -I$V/include -I$V/src \
  $V/src/adapter/*.m $V/src/private/MediaRemote.m $V/src/utility/*.m \
  -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
  -o $R/MediaRemoteAdapter.framework/MediaRemoteAdapter
codesign --force --sign - $R/MediaRemoteAdapter.framework/MediaRemoteAdapter
codesign --force --sign - Island.app
pkill -x Island 2>/dev/null || true
while pgrep -x Island >/dev/null; do sleep 0.2; done   # sinon « open » rate la relance
open Island.app
