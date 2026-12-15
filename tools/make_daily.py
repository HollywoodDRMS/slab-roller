"""Builds daily.json: the cards that can be "card of the day" (in the app and the Home Screen widget).
- famous: the record-breaking graded cards and high-end cards that have a real picture, with their story
- chase: TCGplayer cards worth $300 or more, with who drew them and their Pokédex entry
Usage: python3 tools/make_daily.py out   (reads out/pool.json and out/facts.json, writes out/daily.json)
"""
import json
import os
import sys
import time


def main(out_dir):
    pool = json.load(open(os.path.join(out_dir, "pool.json"), encoding="utf-8"))["cards"]
    try:
        facts = json.load(open(os.path.join(out_dir, "facts.json"), encoding="utf-8"))
    except Exception:
        facts = {"artists": [], "cards": {}, "dex": [], "famous": {}}
    artists, cards, dex, famous = facts["artists"], facts["cards"], facts["dex"], facts["famous"]

    def entry(row):
        image = row[5] or ""
        e = {"id": row[0], "name": row[1], "set": row[2], "year": row[3], "price": row[4], "image": image}
        if len(row) > 8 and row[8]:
            e["grade"] = row[8]
        return e

    out_famous, out_chase = [], []
    for row in pool:
        rid = row[0]
        image = row[5] or ""
        if rid.startswith(("grail-", "high-")):
            # skip the gold placeholder designs: the card of the day needs its real picture
            if not image or image.startswith(("bundle:grail", "bundle:high")):
                continue
            e = entry(row)
            f = famous.get(rid, {})
            for k in ("story", "artist", "sold", "venue"):
                if f.get(k):
                    e[k] = f[k]
            if f.get("dex") and f["dex"] <= len(dex):
                e["pokemon"] = dex[f["dex"] - 1][0]
            out_famous.append(e)
        elif rid.startswith("tcg-") and row[4] >= 300 and image.startswith("https://"):
            e = entry(row)
            c = cards.get(rid[4:])
            if c:
                if c[0] >= 0 and c[0] < len(artists):
                    e["artist"] = artists[c[0]]
                if c[1] and c[1] <= len(dex):
                    e["pokemon"] = dex[c[1] - 1][0]
                    if dex[c[1] - 1][1]:
                        e["entry"] = dex[c[1] - 1][1]
            out_chase.append(e)
    out_famous.sort(key=lambda e: e["id"])
    out_chase.sort(key=lambda e: e["id"])
    with open(os.path.join(out_dir, "daily.json"), "w", encoding="utf-8") as f:
        json.dump({"updated": time.strftime("%Y-%m-%d"), "famous": out_famous, "chase": out_chase},
                  f, ensure_ascii=False, separators=(",", ":"))
    print(f"daily.json: {len(out_famous)} famous cards, {len(out_chase)} chase cards")


if __name__ == "__main__":
    main(sys.argv[1])
