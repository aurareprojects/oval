"""Écrit Tokens.swift (Mac) et Tokens.java (Android) depuis design/tokens.json. À relancer après un changement."""
import json, os

root = os.path.join(os.path.dirname(__file__), "..")
t = json.load(open(os.path.join(os.path.dirname(__file__), "tokens.json"), encoding="utf-8"))
scale = t["phoneScale"]
lst, txt = t["list"], t["text"]

def swift_name(k): return k
swift = ["// GÉNÉRÉ par design/gen.py depuis design/tokens.json : ne pas modifier à la main.",
         "import CoreGraphics", "", "enum Tokens {"]
for k, v in lst.items():
    swift.append(f"    static let {k}: CGFloat = {v}")
for k, v in t["motion"].items():
    swift.append(f"    static let {k}: Double = {v}")
for k, v in txt.items():
    swift.append(f'    static let {k} = "{v}"')
swift.append("}")
open(os.path.join(root, "Sources/Island/Tokens.swift"), "w", encoding="utf-8").write("\n".join(swift) + "\n")

java = ["package app.aurare.island;", "",
        "/** GÉNÉRÉ par design/gen.py depuis design/tokens.json : ne pas modifier à la main. Tailles en dp / sp. */",
        "final class Tokens {", f"    static final float SCALE = {scale}f;   // le téléphone : les valeurs du Mac, un peu plus grandes"]
for k, v in lst.items():
    name = ''.join('_' + c if c.isupper() else c for c in k).upper()
    if k == "press":
        java.append(f"    static final float {name} = {v}f;")
    else:
        java.append(f"    static final float {name} = {round(v * scale, 2)}f;")
for k, v in t["motion"].items():    # des durées en secondes : pas d'échelle
    name = ''.join('_' + c if c.isupper() else c for c in k).upper()
    java.append(f"    static final float {name} = {v}f;")
for k, v in txt.items():
    name = ''.join('_' + c if c.isupper() else c for c in k).upper()
    java.append(f'    static final String {name} = "{v}";')
java.append("}")
open(os.path.join(root, "android/src/app/aurare/island/Tokens.java"), "w", encoding="utf-8").write("\n".join(java) + "\n")
print("Tokens.swift et Tokens.java écrits")
