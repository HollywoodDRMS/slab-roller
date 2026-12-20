"""Diagnostics: downloads every booster-pack picture the Tycoon uses and measures it
(background colour, how much of the picture the pack fills, shape), then makes contact sheets.
Usage: python3 tools/pack_image_report.py index.json outdir"""
import io
import json
import os
import sys
import time
import urllib.request

from PIL import Image, ImageDraw, ImageChops

HEADERS = {"User-Agent": "SlabRoller/1.0 (github.com/HollywoodDRMS/slab-roller)"}


def get(url):
    for attempt in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=HEADERS), timeout=30) as r:
                return r.read()
        except Exception:
            time.sleep(1 + attempt)
    return None


def measure(im):
    im = im.convert("RGBA")
    w, h = im.size
    px = im.load()
    corners = [px[2, 2], px[w - 3, 2], px[2, h - 3], px[w - 3, h - 3]]
    transparent = all(c[3] < 20 for c in corners)
    white = all(c[0] > 235 and c[1] > 235 and c[2] > 235 and c[3] > 200 for c in corners)
    rgb = im.convert("RGB")
    if transparent:
        box = im.split()[3].point(lambda a: 255 if a > 20 else 0).getbbox()
    else:
        bg = Image.new("RGB", (w, h), tuple(int(sum(c[i] for c in corners) / 4) for i in range(3)))
        diff = ImageChops.difference(rgb, bg).convert("L").point(lambda v: 255 if v > 28 else 0)
        box = diff.getbbox()
    box = box or (0, 0, w, h)
    bw, bh = box[2] - box[0], box[3] - box[1]
    return {
        "size": [w, h],
        "background": "transparent" if transparent else "white" if white else "other",
        "corner": list(corners[0][:3]),
        "fill_w": round(bw / w, 2), "fill_h": round(bh / h, 2),
        "fill": round(bw * bh / (w * h), 2),
        "shape": round(bw / max(bh, 1), 2),
        "box": list(box),
    }


def main(index_path, out):
    os.makedirs(out, exist_ok=True)
    sets = json.load(open(index_path))["sets"]
    rows = []
    for s in sets:
        for p in s.get("products", []):
            if p.get("kind") != "pack" or not p.get("image"):
                continue
            url = p["image"].replace("_200w", "_in_1000x1000")
            data = get(url) or get(p["image"])
            if not data:
                rows.append({"set": s["name"], "game": s["game"], "url": url, "error": "download failed"})
                continue
            try:
                im = Image.open(io.BytesIO(data))
                m = measure(im)
            except Exception as e:
                rows.append({"set": s["name"], "game": s["game"], "url": url, "error": str(e)})
                continue
            m.update({"set": s["name"], "game": s["game"], "url": url})
            rows.append(m)
            th = im.convert("RGB")
            th.thumbnail((160, 160))
            m["thumb"] = th
    json.dump([{k: v for k, v in r.items() if k != "thumb"} for r in rows], open(f"{out}/report.json", "w"), indent=1)

    ok = [r for r in rows if "thumb" in r]
    # contact sheets, 8 x 6 per sheet, with the measured box drawn in red
    per = 48
    for n in range(0, len(ok), per):
        sheet = Image.new("RGB", (8 * 180, 6 * 210), (40, 40, 40))
        d = ImageDraw.Draw(sheet)
        for i, r in enumerate(ok[n:n + per]):
            x, y = (i % 8) * 180, (i // 8) * 210
            t = r["thumb"]
            sheet.paste(t, (x + 10, y + 10))
            sx, sy = t.size[0] / r["size"][0], t.size[1] / r["size"][1]
            b = r["box"]
            d.rectangle([x + 10 + b[0] * sx, y + 10 + b[1] * sy, x + 10 + b[2] * sx, y + 10 + b[3] * sy], outline=(255, 60, 60))
            d.text((x + 10, y + 172), f"{r['set'][:24]}", fill=(255, 255, 255))
            d.text((x + 10, y + 186), f"{r['background']} fill {r['fill']} {r['size'][0]}x{r['size'][1]}", fill=(255, 220, 120))
        sheet.save(f"{out}/sheet{n // per}.jpg", quality=80)

    summary = {}
    for r in ok:
        summary.setdefault(r["background"], 0)
        summary[r["background"]] += 1
    small = [r for r in ok if r["fill"] < 0.45]
    print("backgrounds:", summary, "| small (fills < 45%):", len(small), "| failed:", len(rows) - len(ok))
    for r in sorted(small, key=lambda r: r["fill"])[:30]:
        print(f"  {r['fill']:.2f} {r['background']:<11} {r['game']:<10} {r['set']}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
