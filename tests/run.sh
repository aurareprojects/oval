#!/bin/sh
# Tests des règles pures du Mac : compile les fichiers sans dépendance avec leurs tests, et les lance.
set -e
cd "$(dirname "$0")/.."
out=$(mktemp -d)
swiftc -o "$out/tests" Sources/Island/SoundRules.swift tests/main.swift
"$out/tests"
# Une clé en double dans le dictionnaire anglais fait planter l'app au premier texte affiché (21/12).
python3 - <<'PY'
import re, collections, sys
s = open("Sources/Island/TrEnglish.swift").read()
keys = re.findall(r'"((?:[^"\\]|\\.)*)"\s*:\s*"(?:[^"\\]|\\.)*"', s)
dups = [k for k, n in collections.Counter(keys).items() if n > 1]
if dups:
    print("TrEnglish : clés en double :", dups); sys.exit(1)
print("TrEnglish : aucune clé en double")
PY
