#!/bin/sh
# Planche de parité Mac / Android (voir parity/README.md).
cd "$(dirname "$0")/.." || exit 1
OUT=parity/out
mkdir -p "$OUT"
ADB="$HOME/Library/Android/sdk/platform-tools/adb"
e() { "$ADB" -s "${DEV:-emulator-5554}" "$@"; }

echo "Mac…"
for st in player paused queue swipe; do
  .build/release/Island --snapshot "$st" "$OUT/mac-$st.png" || exit 1
done

echo "Android…"
e shell settings put secure enabled_accessibility_services app.aurare.island/.IslandService
e shell settings put secure accessibility_enabled 1
e shell am force-stop app.aurare.island
e shell settings put secure enabled_accessibility_services app.aurare.island/.IslandService
shot() { e exec-out screencap -p > "$OUT/android-$1.png"; }
demo() { # $1 = playing true/false
  e shell am force-stop app.aurare.island
  e shell settings put secure enabled_accessibility_services app.aurare.island/.IslandService
  e shell am start -n app.aurare.island/.MainActivity --es demo mac --ez playing "$1" >/dev/null
  sleep 5
  e shell input tap 540 63; sleep 2     # déplie l'îlot
}
demo true;  shot player
e shell input swipe 540 300 540 800 250; sleep 2;  shot queue
e shell input swipe 400 1040 800 1040 300; sleep 1; shot swipe
# pause : on appuie sur le bouton lecture/pause de l'îlot déplié
demo true;  e shell input tap 540 533; sleep 1; shot paused

python3 parity/sheet.py
