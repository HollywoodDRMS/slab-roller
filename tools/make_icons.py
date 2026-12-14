"""Draws the app icons: the classic one plus alternates (pink, gold, holo, midnight).
Writes each as an app icon set and a small preview image set in Resources/Assets.xcassets.
Run: python3 tools/make_icons.py
"""
import json
import math
import os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..", "Resources", "Assets.xcassets")
S = 2048  # drawn at 2x, saved at 1024


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def vertical(size, top, mid, bottom, split=0.45):
    img = Image.new("RGB", (size, size))
    px = img.load()
    for y in range(size):
        t = y / (size - 1)
        c = lerp(top, mid, t / split) if t < split else lerp(mid, bottom, (t - split) / (1 - split))
        for x in range(size):
            px[x, y] = c
    return img


def rainbow(w, h):
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            t = (x / w * 0.6 + y / h * 0.8) * math.pi * 2
            r = int(150 + 105 * math.sin(t))
            g = int(150 + 105 * math.sin(t + 2.1))
            b = int(150 + 105 * math.sin(t + 4.2))
            px[x, y] = (r, g, b)
    return img


def heart(d, cx, cy, r, fill):
    pts = []
    for i in range(200):
        t = i / 200 * 2 * math.pi
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((cx + x * r / 17, cy - y * r / 17))
    d.polygon(pts, fill=fill)


def star(d, cx, cy, r, fill):
    pts = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        rr = r if i % 2 == 0 else r * 0.45
        pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a)))
    d.polygon(pts, fill=fill)


def icon(style):
    bg = vertical(S, style["bg"][0], style["bg"][1], style["bg"][2])
    shadow = Image.new("L", (S, S), 0)
    sd = ImageDraw.Draw(shadow)
    # slab outline box (same proportions as the classic icon)
    x0, y0, x1, y1 = 524, 300, 1524, 1800
    sd.rounded_rectangle((x0 + 40, y0 + 60, x1 + 40, y1 + 60), radius=110, fill=170)
    shadow = shadow.filter(ImageFilter.GaussianBlur(40))
    bg.paste((0, 0, 0), (0, 0), shadow)
    d = ImageDraw.Draw(bg)
    d.rounded_rectangle((x0, y0, x1, y1), radius=110, fill=style["case_edge"])
    d.rounded_rectangle((x0 + 36, y0 + 36, x1 - 36, y1 - 36), radius=84, fill=style["case"])
    # label
    lx0, ly0, lx1, ly1 = x0 + 80, y0 + 80, x1 - 80, y0 + 340
    d.rounded_rectangle((lx0, ly0, lx1, ly1), radius=26, fill=style["label_edge"])
    d.rounded_rectangle((lx0 + 22, ly0 + 22, lx1 - 22, ly1 - 22), radius=12, fill=style["label"])
    d.rectangle((lx0 + 60, ly0 + 80, lx0 + 520, ly0 + 112), fill=style["ink"])
    d.rectangle((lx0 + 60, ly0 + 140, lx0 + 420, ly0 + 172), fill=style["ink2"])
    d.rectangle((lx1 - 160, ly0 + 60, lx1 - 60, ly0 + 200), fill=style["ink"])
    # window and card
    wx0, wy0, wx1, wy1 = x0 + 80, y0 + 390, x1 - 80, y1 - 80
    d.rounded_rectangle((wx0, wy0, wx1, wy1), radius=26, fill=(16, 17, 19))
    cx0, cy0, cx1, cy1 = wx0 + 70, wy0 + 60, wx1 - 70, wy1 - 60
    d.rounded_rectangle((cx0, cy0, cx1, cy1), radius=40, fill=style["card_edge"])
    if style.get("holo"):
        art = rainbow(cx1 - cx0 - 80, cy1 - cy0 - 80)
        mask = Image.new("L", art.size, 0)
        ImageDraw.Draw(mask).rounded_rectangle((0, 0, art.size[0], art.size[1]), radius=28, fill=255)
        bg.paste(art, (cx0 + 40, cy0 + 40), mask)
    else:
        d.rounded_rectangle((cx0 + 40, cy0 + 40, cx1 - 40, cy1 - 40), radius=28, fill=style["card"])
    mx, my = (cx0 + cx1) // 2, (cy0 + cy1) // 2
    mark = style["mark"]
    if mark == "heart":
        heart(d, mx, my + 10, 220, style["mark_color"])
    elif mark == "star":
        star(d, mx, my, 230, style["mark_color"])
    else:
        d.ellipse((mx - 190, my - 190, mx + 190, my + 190), outline=style["mark_color"], width=52)
    return bg.resize((1024, 1024), Image.LANCZOS)


STYLES = {
    "Pink": dict(bg=[(255, 214, 233), (240, 120, 180), (150, 20, 85)], case_edge=(232, 190, 210), case=(250, 228, 238),
                 label_edge=(236, 64, 140), label=(255, 255, 255), ink=(120, 30, 70), ink2=(200, 110, 150),
                 card_edge=(255, 190, 220), card=(255, 105, 175), mark="heart", mark_color=(255, 255, 255)),
    "Gold": dict(bg=[(40, 32, 10), (12, 10, 4), (0, 0, 0)], case_edge=(150, 120, 50), case=(214, 184, 100),
                 label_edge=(224, 176, 52), label=(255, 250, 235), ink=(40, 30, 10), ink2=(120, 100, 60),
                 card_edge=(255, 226, 140), card=(196, 140, 30), mark="star", mark_color=(255, 240, 190)),
    "Holo": dict(bg=[(30, 34, 70), (12, 14, 32), (2, 2, 8)], case_edge=(160, 170, 190), case=(205, 212, 225),
                 label_edge=(120, 90, 240), label=(255, 255, 255), ink=(30, 30, 40), ink2=(100, 100, 120),
                 card_edge=(230, 230, 255), card=(200, 200, 255), mark="ring", mark_color=(255, 255, 255), holo=True),
    "Midnight": dict(bg=[(44, 20, 88), (14, 10, 36), (2, 2, 10)], case_edge=(110, 100, 150), case=(160, 150, 200),
                     label_edge=(150, 90, 255), label=(240, 236, 255), ink=(30, 20, 60), ink2=(110, 100, 150),
                     card_edge=(190, 150, 255), card=(90, 40, 170), mark="ring", mark_color=(255, 214, 90)),
}


def write_set(folder, filename, img, kind):
    os.makedirs(folder, exist_ok=True)
    img.save(os.path.join(folder, filename))
    if kind == "icon":
        contents = {"images": [{"filename": filename, "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                    "info": {"author": "xcode", "version": 1}}
    else:
        contents = {"images": [{"filename": filename, "idiom": "universal"}], "info": {"author": "xcode", "version": 1}}
    with open(os.path.join(folder, "Contents.json"), "w") as f:
        json.dump(contents, f)


def main():
    classic = Image.open(os.path.join(ROOT, "AppIcon.appiconset", "icon.png")).convert("RGB")
    write_set(os.path.join(ROOT, "IconPreview-Classic.imageset"), "preview.png", classic.resize((240, 240), Image.LANCZOS), "image")
    for name, style in STYLES.items():
        img = icon(style)
        write_set(os.path.join(ROOT, f"AppIcon-{name}.appiconset"), "icon.png", img, "icon")
        write_set(os.path.join(ROOT, f"IconPreview-{name}.imageset"), "preview.png", img.resize((240, 240), Image.LANCZOS), "image")
        print("made", name)


if __name__ == "__main__":
    main()
