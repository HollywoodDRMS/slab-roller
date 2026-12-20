"""Runs the same pack-picture cleaning as PackArt.swift on every pack picture and makes
before/after sheets on the app's dark background, to check nothing gets damaged.
Usage: python3 tools/pack_clean_preview.py index.json outdir"""
import io
import json
import os
import sys
from collections import deque

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(__file__))
from pack_image_report import get  # noqa: E402

HARD, SOFT, BAND, LINE = 12, 40, 0.03, 0.97


def clean(src):
    im = src.convert("RGBA")
    scale = min(1, 900 / max(im.size))
    w, h = max(1, int(im.size[0] * scale)), max(1, int(im.size[1] * scale))
    im = im.resize((w, h), Image.LANCZOS)
    px = im.load()

    def blank(x, y):
        r, g, b, a = px[x, y]
        return a < 20 or min(r, g, b) >= 235

    # 1. trim whole rows and columns that are (almost) all white or see-through
    def col_blank(x): return sum(blank(x, y) for y in range(h)) >= LINE * h
    def row_blank(y): return sum(blank(x, y) for x in range(w)) >= LINE * w
    left, right, top, bottom = 0, w - 1, 0, h - 1
    while left < right and col_blank(left): left += 1
    while right > left and col_blank(right): right -= 1
    while top < bottom and row_blank(top): top += 1
    while bottom > top and row_blank(bottom): bottom -= 1
    trimmed = (left, top, right, bottom) != (0, 0, w - 1, h - 1)
    im = im.crop((left, top, right + 1, bottom + 1))
    w, h = im.size
    px = im.load()

    # 2. clear pure-white specks touching the edge, only within a thin band
    band = max(2, int(min(w, h) * BAND))

    def dist(x, y):
        r, g, b, a = px[x, y]
        return 0 if a < 20 else 255 - min(r, g, b)

    def in_band(x, y): return x < band or y < band or x >= w - band or y >= h - band
    gone = set()
    q = deque()
    for x in range(w):
        for y in (0, h - 1):
            if dist(x, y) <= HARD and (x, y) not in gone: gone.add((x, y)); q.append((x, y))
    for y in range(h):
        for x in (0, w - 1):
            if dist(x, y) <= HARD and (x, y) not in gone: gone.add((x, y)); q.append((x, y))
    while q:
        x, y = q.popleft()
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in gone and in_band(nx, ny) and dist(nx, ny) <= HARD:
                gone.add((nx, ny)); q.append((nx, ny))
    for (x, y) in gone:
        px[x, y] = (0, 0, 0, 0)
    for (x, y) in list(gone):
        for nx, ny in ((x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in gone:
                d = dist(nx, ny)
                if d < SOFT:
                    r, g, b, a = px[nx, ny]
                    px[nx, ny] = (r, g, b, int(a * max(0.0, (d - HARD) / (SOFT - HARD))))
    changed = trimmed or len(gone) > 0
    box = im.split()[3].point(lambda v: 255 if v > 24 else 0).getbbox()
    if not box:
        return src.convert("RGBA"), False
    return im.crop(box), changed


def main(index_path, out):
    os.makedirs(out, exist_ok=True)
    sets = json.load(open(index_path))["sets"]
    items = []
    for s in sets:
        for p in s.get("products", []):
            if p.get("kind") == "pack" and p.get("image"):
                data = get(p["image"].replace("_200w", "_in_1000x1000")) or get(p["image"])
                if data:
                    items.append((s["name"], Image.open(io.BytesIO(data))))
    cleaned = [(n, im, *clean(im)) for n, im in items]
    touched = [c for c in cleaned if c[3]]
    print(f"{len(items)} packs, {len(touched)} cleaned")
    # sheets: before (left) and after (right) in a 150x220 cell, on the app background, cleaned ones first
    order = touched + [c for c in cleaned if not c[3]]
    per = 24
    for n in range(0, len(order), per):
        sheet = Image.new("RGB", (6 * 240, 4 * 260), (14, 31, 26))
        d = ImageDraw.Draw(sheet)
        for i, (name, before, after, changed) in enumerate(order[n:n + per]):
            x, y = (i % 6) * 240, (i // 6) * 260
            for j, pic in enumerate((before.convert("RGBA"), after)):
                t = pic.copy()
                t.thumbnail((105, 200))
                cell = Image.new("RGBA", (110, 210), (20, 42, 35, 255))
                cell.alpha_composite(t, ((110 - t.size[0]) // 2, (210 - t.size[1]) // 2))
                sheet.paste(cell.convert("RGB"), (x + 8 + j * 114, y + 8))
            d.text((x + 8, y + 222), name[:30], fill=(255, 255, 255))
            d.text((x + 8, y + 238), "cleaned" if changed else "left as is", fill=(120, 230, 160) if changed else (200, 200, 200))
        sheet.save(f"{out}/clean{n // per}.jpg", quality=82)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
