#!/bin/sh
# Tests des règles pures (sans Android) : compile et lance les tests sur le JVM du Mac.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
javac -d "$out" src/app/aurare/island/SourceChooser.java src/app/aurare/island/QueueStart.java src/app/aurare/island/AlbumStart.java src/app/aurare/island/LiveRules.java test/*.java
java -cp "$out" app.aurare.island.SourceChooserTest
java -cp "$out" app.aurare.island.QueueStartTest
java -cp "$out" app.aurare.island.AlbumStartTest
java -cp "$out" app.aurare.island.LiveRulesTest
