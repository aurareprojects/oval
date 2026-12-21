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

# --- Les réglages que le téléphone pilote : design/settings.json ------------------------------------------------
import re
s = json.load(open(os.path.join(os.path.dirname(__file__), "settings.json"), encoding="utf-8"))

def esc(text): return text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

def region(text, name, body):
    pat = re.compile(r"(<!-- GEN:%s \(design/settings.json\) -->\n).*?(<!-- /GEN -->)" % name, re.S)
    assert pat.search(text), name
    return pat.sub(lambda m: m.group(1) + body + m.group(2), text)

def cards_html(page):
    out = ""
    for card in page["cards"]:
        out += '    <h3>%s</h3>\n    <div class="group">\n' % esc(card["title"])
        for row in card["rows"]:
            out += '    <button class="line pref" data-pref="%s"><span>%s</span><i class="sw"><u></u></i></button>\n' % (row["key"], esc(row["title"]))
        out += "    </div>\n"
    if page.get("hint"): out += '    <p class="hint">%s</p>\n' % esc(page["hint"])
    return out

html_path = os.path.join(root, "web/remote.html")
html = open(html_path, encoding="utf-8").read()
for name, page in s["pages"].items():
    html = region(html, name, cards_html(page))
open(html_path, "w", encoding="utf-8").write(html)

keys, en = [], {}
def q(x): return json.dumps(x, ensure_ascii=False)
for page in s["pages"].values():
    if page.get("hint") and page.get("hintEn"): en[page["hint"]] = page["hintEn"]
    for card in page["cards"]:
        en[card["title"]] = card["en"]
        for row in card["rows"]:
            keys.append(row["key"]); en[row["title"]] = row["en"]
js_path = os.path.join(root, "web/remote.js")
js = open(js_path, encoding="utf-8").read()
block = "// GEN:en (design/settings.json)\nObject.assign(EN, {\n" + "".join("  %s: %s,\n" % (q(k), q(v)) for k, v in en.items()) + "});\n// /GEN"
js = re.sub(r"// GEN:en \(design/settings.json\)\n.*?// /GEN", lambda m: block, js, flags=re.S)
open(js_path, "w", encoding="utf-8").write(js)

swift_path = os.path.join(root, "Sources/Island/PhonePrefs.swift")
open(swift_path, "w", encoding="utf-8").write(
    "// GÉNÉRÉ par design/gen.py depuis design/settings.json : ne pas modifier à la main.\n"
    "// Les réglages du Mac que le téléphone peut lire et changer (message prefs_get / prefs_set), et eux seuls.\n\n"
    "enum PhonePrefs {\n    static let paths: [String: ReferenceWritableKeyPath<Settings, Bool>] = [\n"
    + "".join('        "%s": \\.%s,\n' % (k, k) for k in keys) + "    ]\n}\n")
print("réglages du téléphone écrits :", len(keys))
