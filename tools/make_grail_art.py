"""Draws our own card faces for the grails (there are no free pictures of these cards).
Each is an original design: a foil frame, an element emblem, the card's name, and its last sale.
Writes Resources/Grails/<id>.png. Run: python3 tools/make_grail_art.py
"""
import json
import math
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(__file__)
OUT = os.path.join(HERE, "..", "Resources", "Grails")
W, H = 734, 1024
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
COLORS = {"Lightning": ((255, 214, 64), (120, 80, 0)), "Fire": ((255, 110, 50), (110, 20, 0)),
          "Water": ((80, 160, 255), (10, 40, 110)), "Psychic": ((200, 120, 255), (60, 10, 100)),
          "Grass": ((110, 220, 110), (10, 70, 20)), "Colorless": ((250, 215, 110), (80, 60, 10))}


def font(size):
    return ImageFont.truetype(FONT, size)


def drop(cx, cy, r, tilt=0.0):
    """A teardrop with its point at the top, as a list of points"""
    pts = [(0.0, -1.0)]
    for i in range(41):
        a = math.radians(-28 + 236 * i / 40)
        pts.append((0.58 * math.cos(a), 0.36 + 0.58 * math.sin(a)))
    out = []
    for x, y in pts:
        xr = x * math.cos(tilt) - y * math.sin(tilt)
        yr = x * math.sin(tilt) + y * math.cos(tilt)
        out.append((cx + xr * r, cy + yr * r))
    return out


def emblem(d, kind, cx, cy, r, fill):
    if kind == "Lightning":
        pts = [(0.15, -1), (-0.55, 0.12), (-0.05, 0.12), (-0.2, 1), (0.55, -0.15), (0.05, -0.15), (0.3, -1)]
        d.polygon([(cx + x * r, cy + y * r) for x, y in pts], fill=fill)
    elif kind == "Fire":
        # three flames: two small leaning ones behind a big one, with a bright core
        d.polygon(drop(cx - r * 0.38, cy + r * 0.18, r * 0.62, -0.45), fill=fill)
        d.polygon(drop(cx + r * 0.38, cy + r * 0.18, r * 0.62, 0.45), fill=fill)
        d.polygon(drop(cx, cy, r * 0.95), fill=fill)
        d.polygon(drop(cx, cy + r * 0.3, r * 0.45), fill=(255, 230, 150))
    elif kind == "Water":
        d.polygon(drop(cx, cy, r * 0.95), fill=fill)
        d.ellipse((cx - r * 0.32, cy + r * 0.05, cx - r * 0.12, cy + r * 0.32), fill=(220, 240, 255))
    elif kind == "Grass":
        d.polygon(drop(cx, cy, r * 0.95, 0.6), fill=fill)
        d.line([(cx - r * 0.45, cy + r * 0.6), (cx + r * 0.35, cy - r * 0.35)], fill=(20, 90, 30), width=10)
    else:
        pts = []
        for i in range(10):
            a = -math.pi / 2 + i * math.pi / 5
            rr = r if i % 2 == 0 else r * 0.45
            pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
        d.polygon(pts, fill=fill)


def wrap(text, f, width, draw):
    words, lines, line = text.split(), [], ""
    for w in words:
        test = (line + " " + w).strip()
        if draw.textlength(test, font=f) <= width:
            line = test
        else:
            lines.append(line)
            line = w
    if line:
        lines.append(line)
    return lines


def card(c):
    light, dark = COLORS.get(c["type"], ((230, 200, 120), (60, 40, 10)))
    img = Image.new("RGB", (W, H), (12, 12, 18))
    px = img.load()
    for y in range(H):
        for x in range(W):
            t = math.hypot(x - W / 2, y - H * 0.42) / (H * 0.7)
            k = max(0, 1 - t)
            px[x, y] = tuple(int(12 + (dark[i] - 12) * k * 0.9) for i in range(3))
    glow = Image.new("RGB", (W, H), (0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((W / 2 - 230, H * 0.42 - 230, W / 2 + 230, H * 0.42 + 230), fill=light)
    glow = glow.filter(ImageFilter.GaussianBlur(90))
    img = Image.blend(img, Image.composite(glow, img, Image.new("L", (W, H), 110)), 0.6)
    d = ImageDraw.Draw(img)
    # gold frame
    for i, col in enumerate([(120, 90, 20), (250, 215, 110), (180, 140, 40)]):
        d.rounded_rectangle((10 + i * 6, 10 + i * 6, W - 10 - i * 6, H - 10 - i * 6), radius=34 - i * 4, outline=col, width=6)
    # emblem
    emblem(d, c["type"], W / 2, H * 0.40, 190, light)
    d.ellipse((W / 2 - 250, H * 0.40 - 250, W / 2 + 250, H * 0.40 + 250), outline=(250, 215, 110), width=5)
    # top line
    d.text((W / 2, 70), "GRAIL" if c.get("grade") is not None else "HIGH END", font=font(40), fill=(250, 215, 110), anchor="mm")
    # name
    f = font(50)
    lines = wrap(c["name"], f, W - 120, d)
    y = H * 0.70
    for line in lines[:3]:
        d.text((W / 2, y), line, font=f, fill=(255, 255, 255), anchor="mm")
        y += 60
    d.text((W / 2, y + 6), f'{c["set"]}', font=font(26), fill=(210, 210, 220), anchor="mm")
    # last sale banner
    d.rounded_rectangle((70, H - 130, W - 70, H - 60), radius=20, fill=(250, 215, 110))
    label = f'Sold ${c["price"]:,} · {c["sold"]}' if c.get("grade") is not None else f'Raw ${c["price"]:,.0f}'
    d.text((W / 2, H - 95), label, font=font(28), fill=(30, 20, 0), anchor="mm")
    return img


def main():
    os.makedirs(OUT, exist_ok=True)
    data = json.load(open(os.path.join(HERE, "grails.json")))
    data["cards"] += json.load(open(os.path.join(HERE, "highend.json")))["cards"]
    for c in data["cards"]:
        # every grail gets one, so there's always a picture even if the real one can't be found
        card(c).resize((480, 670), Image.LANCZOS).save(os.path.join(OUT, c["id"] + ".jpg"), quality=82, optimize=True)
    print("drew", len(data["cards"]), "grail cards")


if __name__ == "__main__":
    main()
