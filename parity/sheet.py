"""Assemble la planche : une ligne par état, Mac à gauche, Android à droite, à la même hauteur."""
from PIL import Image, ImageDraw
import os

OUT = os.path.join(os.path.dirname(__file__), "out")
STATES = ["player", "paused", "queue", "swipe"]
H = 760

def island(path, android):
    im = Image.open(path).convert("RGB")
    w, h = im.size
    if android:
        im = im.crop((60, 120, w - 60, min(h, 1750)))   # l'îlot ouvert sur le fond de l'appli
    else:
        # L'îlot du Mac fait 372 pt de large, au milieu de la fenêtre de 780 pt (images en @2x).
        im = im.crop((w // 2 - 380, 0, w // 2 + 380, min(h, 1040)))   # même hauteur pour tous les états
    return im.resize((int(im.width * H / im.height), H))

rows = []
for s in STATES:
    a, b = os.path.join(OUT, f"mac-{s}.png"), os.path.join(OUT, f"android-{s}.png")
    if os.path.exists(a) and os.path.exists(b):
        rows.append((s, island(a, False), island(b, True)))
if rows:
    gap, top = 40, 60
    cell_w = max(m.width + a.width for _, m, a in rows) + gap
    per_row = 2
    n = (len(rows) + per_row - 1) // per_row
    sheet = Image.new("RGB", (per_row * cell_w + gap, n * (H + top + gap) + gap), (24, 24, 26))
    d = ImageDraw.Draw(sheet)
    for k, (name, m, a) in enumerate(rows):
        x = gap + (k % per_row) * cell_w
        y = gap + (k // per_row) * (H + top + gap)
        d.text((x, y), f"{name} : Mac (gauche) | Android (droite)", fill=(255, 255, 255))
        sheet.paste(m, (x, y + top)); sheet.paste(a, (x + m.width, y + top))
    sheet.save(os.path.join(OUT, "sheet.png"))
    print("planche :", os.path.join(OUT, "sheet.png"), sheet.size)
