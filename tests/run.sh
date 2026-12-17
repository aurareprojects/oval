#!/bin/sh
# Tests des règles pures du Mac : compile les fichiers sans dépendance avec leurs tests, et les lance.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
swiftc -o "$out/tests" Sources/Island/SoundRules.swift tests/main.swift
"$out/tests"
