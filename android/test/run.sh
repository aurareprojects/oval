#!/bin/sh
# Tests des règles pures (sans Android) : compile et lance les tests sur le JVM du Mac.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
javac -d "$out" src/app/aurare/island/SourceChooser.java src/app/aurare/island/QueueStart.java test/*.java
java -cp "$out" app.aurare.island.SourceChooserTest
java -cp "$out" app.aurare.island.QueueStartTest
