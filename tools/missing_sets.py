"""Lists the English Pokémon sets that are not in the tycoon, and what stops each one.
Usage: python3 tools/missing_sets.py index.json report_dir"""
import json
import os
import sys
import time

sys.path.insert(0, os.path.dirname(__file__))
import make_pool as m

SKIP = ("promo", "kit", "deck", "jumbo", "energ", "mcdonald", "miscell", "burger", "sample", "world champ")

have = {s["id"] for s in json.load(open(sys.argv[1], encoding="utf-8"))["sets"]}
os.makedirs(sys.argv[2], exist_ok=True)
lines = []
for g in sorted(m.get(f"{m.BASE}/groups")["results"], key=lambda g: g.get("publishedOn") or ""):
    if f"pokemon-{g['groupId']}" in have or any(w in g["name"].lower() for w in SKIP):
        continue
    products = m.get(f"{m.BASE}/{g['groupId']}/products")["results"]
    time.sleep(0.15)
    prices = m.get(f"{m.BASE}/{g['groupId']}/prices")["results"]
    time.sleep(0.15)
    best, _ = m.best_prices(prices)
    cards = [p for p in products if m.field(p, "Number")]
    rarities = {}
    for p in cards:
        rarities[m.field(p, "Rarity")] = rarities.get(m.field(p, "Rarity"), 0) + 1
    lines.append(f"## {g['groupId']} {g['name']} {(g.get('publishedOn') or '')[:10]} cards {len(cards)} "
                 f"priced {sum(1 for p in cards if best.get(p['productId']))} {rarities}")
    for p in products:
        if m.field(p, "Number"):
            continue
        rows = [(r.get("lowPrice"), r.get("midPrice"), r.get("marketPrice")) for r in prices if r["productId"] == p["productId"]]
        lines.append(f"   {p['productId']} {p['name']} | pictures {p.get('imageCount')} | {m.product_kind(p['name'])} | low/mid/market {rows}")
with open(os.path.join(sys.argv[2], "missing-sets.txt"), "w", encoding="utf-8") as f:
    f.write("\n".join(lines))
print("\n".join(lines))
