"""Vérifie que le Mac et Android parlent le protocole de protocol/messages.json.

    python3 protocol/check.py          # rapport (code de sortie 1 s'il y a une erreur)
    python3 protocol/check.py --write  # réécrit le tableau des messages dans PROTOCOL.md

android : send = l'appli envoie / handle = l'appli traite / unused = pas encore branché sur Android (écart connu)
          settings = géré par la page de réglages (WebView) / handled-by-link = traité hors du `switch` / ignored = sans effet voulu
"""
import glob, json, os, re, sys

ROOT = os.path.join(os.path.dirname(__file__), "..")
read = lambda p: open(os.path.join(ROOT, p), encoding="utf-8").read()
spec = json.load(open(os.path.join(ROOT, "protocol/messages.json"), encoding="utf-8"))
mac = "".join(read(f) for f in sorted(glob.glob("Sources/Island/RemoteServer*.swift")))
android = "\n".join(read("android/src/app/aurare/island/" + f) for f in os.listdir(os.path.join(ROOT, "android/src/app/aurare/island")) if f.endswith(".java"))
remote_service = read("android/src/app/aurare/island/RemoteService.java")

def region(text, start, end):
    i = text.index(start)
    j = text.index(end, i)
    return text[i:j]

# Ce que le Mac traite : les `case` du grand switch des messages (de « ping » à « default »)
mac_in = set(re.findall(r'"([a-z_]+)"', region(mac, 'case "ping"', "default:")))
mac_in |= set(re.findall(r'case "([a-z_]+)"', region(mac, 'case "ping"', "default:")))
mac_out = set(re.findall(r'"type": "([a-z_]+)"', mac))
# Ce qu'Android envoie / traite
android_out = set(re.findall(r'(?:send|sendMac)\("([a-z_]+)"', android)) | set(re.findall(r'put\("type", "([a-z_]+)"', android))
android_in = set(re.findall(r'case "([a-z_]+)"', region(remote_service, 'case "state"', "default")))
mac_actions = set(re.findall(r'case "([a-z]+)"', region(mac, 'private func perform', "\n    }\n")) ) if "private func perform" in mac else set()
mac_actions |= set(re.findall(r'case "([a-z]+)"', region(mac, 'case "toggle"', 'default'))) if 'case "toggle"' in mac else set()

errors, gaps = [], []
declared_to = {m["type"]: m for m in spec["to_host"]}
declared_from = {m["type"]: m for m in spec["from_host"]}

for t, m in declared_to.items():
    # « before-switch » : traité avant le grand switch (appairage), on cherche juste le mot
    ok_mac = (f'"{t}"' in mac) if m.get("mac") == "before-switch" else (t in mac_in)
    if not ok_mac: errors.append(f"Mac : ne traite pas « {t} » (déclaré vers l'hôte)")
    st = m["android"]
    if st == "send" and t not in android_out: errors.append(f"Android : n'envoie pas « {t} » (déclaré)")
    if st == "unused": gaps.append(f"Android n'utilise pas encore « {t} » ({m['role']})")
for t, m in declared_from.items():
    if t not in mac_out: errors.append(f"Mac : n'envoie jamais « {t} » (déclaré depuis l'hôte)")
    if m["android"] == "handle" and t not in android_in: errors.append(f"Android : ne traite pas « {t} » (déclaré)")
for t in sorted(android_out - set(declared_to)):
    errors.append(f"Android : envoie « {t} » qui n'est pas dans protocol/messages.json (le Mac l'ignore)")
for t in sorted(mac_out - set(declared_from) - {"welcome"}):
    errors.append(f"Mac : envoie « {t} » qui n'est pas dans protocol/messages.json")
for t in sorted(android_in - set(declared_from)):
    errors.append(f"Android : traite « {t} » qui n'est pas dans protocol/messages.json")
for a in spec["actions"]:
    if f'"{a}"' not in mac: errors.append(f"Mac : l'action « {a} » n'existe pas")

if "--write" in sys.argv:
    def table(items, title):
        rows = [f"| `{m['type']}` | {('`' + m['fields'] + '`') if m['fields'] else ''} | {m['role']} |" for m in items]
        return f"### {title}\n\n| type | champs | rôle |\n|---|---|---|\n" + "\n".join(rows)
    block = ("<!-- MESSAGES:BEGIN (généré par protocol/check.py --write depuis protocol/messages.json : ne pas modifier ici) -->\n"
             + table(spec["to_host"], "Télécommande → hôte") + "\n\n" + table(spec["from_host"], "Hôte → télécommande")
             + "\n\n`command.action` : " + ", ".join(f"`{a}`" for a in spec["actions"]) + "\n<!-- MESSAGES:END -->")
    path = os.path.join(ROOT, "PROTOCOL.md")
    text = open(path, encoding="utf-8").read()
    if "<!-- MESSAGES:BEGIN" in text:
        text = re.sub(r"<!-- MESSAGES:BEGIN.*?<!-- MESSAGES:END -->", block, text, flags=re.S)
    else:
        text = text.rstrip() + "\n\n## Tous les messages (généré)\n\n" + block + "\n"
    open(path, "w", encoding="utf-8").write(text)
    print("PROTOCOL.md mis à jour")

print(f"Messages vers l'hôte : {len(spec['to_host'])}, depuis l'hôte : {len(spec['from_host'])}, actions : {len(spec['actions'])}")
for g in gaps: print("  écart connu :", g)
for e in errors: print("  ERREUR :", e)
print("OK : le Mac et Android sont d'accord." if not errors else f"{len(errors)} erreur(s).")
sys.exit(1 if errors else 0)
