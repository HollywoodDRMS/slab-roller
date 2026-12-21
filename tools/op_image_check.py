"""Which picture does the app show for One Piece manga, SP and alt-art cards?
For each such card: TCGplayer's picture next to Bandai's numbered versions (base, _p1 to _p6).
Writes sheets and a list of which Bandai versions exist."""
import io, json, sys, os, urllib.request
from PIL import Image, ImageDraw

sets_dir, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)

def get(url):
    try:
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "Mozilla/5.0"}), timeout=20) as r:
            return r.read()
    except Exception:
        return None

def tile(data, w=150, h=210):
    im = Image.new("RGB", (w, h), (40, 40, 40))
    if data:
        try:
            p = Image.open(io.BytesIO(data)).convert("RGB"); p.thumbnail((w, h)); im.paste(p, ((w - p.width) // 2, (h - p.height) // 2))
        except Exception:
            pass
    return im

picked = []
index = json.load(open(os.path.join(sets_dir, "index.json")))
for s in index["sets"]:
    if s["game"] != "onepiece":
        continue
    d = json.load(open(os.path.join(sets_dir, s["id"] + ".json")))
    for c in d["cards"]:
        n = c[1].lower()
        if "manga" in n:
            picked.append((d["code"], c))
# a few SP / super alt / plain alt arts to compare
for s in index["sets"][:0]:
    pass
report = []
rows = []
for code, c in picked:
    number = c[2].upper()
    imgs = [("tcgplayer", get(c[5].replace("_200w", "_in_1000x1000")) or get(c[5]))]
    found = []
    for suf in ["", "_p1", "_p2", "_p3", "_p4", "_p5", "_p6"]:
        data = get(f"https://en.onepiece-cardgame.com/images/cardlist/card/{number}{suf}.png")
        imgs.append((number + suf, data))
        if data: found.append(suf or "base")
    report.append({"set": code, "name": c[1], "number": number, "bandai": found})
    rows.append((f"{code} {c[1][:40]}", imgs))
    print(code, c[1], number, found, flush=True)

json.dump(report, open(os.path.join(out, "op_manga.json"), "w"), indent=1)
W, H, label = 150, 210, 18
per = 8
for i in range(0, len(rows), per):
    chunk = rows[i:i + per]
    sheet = Image.new("RGB", (8 * W, len(chunk) * (H + label * 2)), (15, 15, 15))
    dr = ImageDraw.Draw(sheet)
    for r, (title, imgs) in enumerate(chunk):
        y = r * (H + label * 2)
        dr.text((4, y + 2), title, fill=(255, 255, 255))
        for k, (name, data) in enumerate(imgs):
            sheet.paste(tile(data), (k * W, y + label))
            dr.text((k * W + 4, y + label + H + 2), name if data else name + " (none)", fill=(200, 200, 120) if data else (150, 80, 80))
    sheet.save(os.path.join(out, f"manga{i // per}.jpg"), quality=80)
