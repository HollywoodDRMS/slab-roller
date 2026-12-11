"""Builds pool.json: every English Pokémon card with a TCGplayer market price, from TCGCSV (tcgcsv.com),
a free daily copy of TCGplayer's catalog and prices. Runs once a day on GitHub; the app only reads our copy.
Usage: python3 tools/make_pool.py out/pool.json
"""
import json
import sys
import time
import urllib.request

BASE = "https://tcgcsv.com/tcgplayer/3"   # 3 = Pokémon
HEADERS = {"User-Agent": "SlabRoller/1.0 (github.com/HollywoodDRMS/slab-roller)"}
requests_made = 0


def get(url):
    global requests_made
    for attempt in range(4):
        try:
            requests_made += 1
            req = urllib.request.Request(url, headers=HEADERS)
            with urllib.request.urlopen(req, timeout=60) as r:
                return json.load(r)
        except Exception as e:
            print(f"retry {attempt + 1}: {e}", file=sys.stderr)
            time.sleep(3 * (attempt + 1))
    raise RuntimeError("kept failing: " + url)


def number_of(product):
    for item in product.get("extendedData") or []:
        if item.get("name") == "Number":
            return item.get("value") or ""
    return ""


def main(out_path):
    groups = get(f"{BASE}/groups")["results"]
    print(f"{len(groups)} sets")
    cards, failed = [], []
    for g in groups:
        gid = g["groupId"]
        try:
            products = get(f"{BASE}/{gid}/products")["results"]
            time.sleep(0.15)
            prices = get(f"{BASE}/{gid}/prices")["results"]
            time.sleep(0.15)
        except RuntimeError:
            failed.append(g.get("name", str(gid)))
            continue

        best = {}
        for p in prices:
            value = p.get("marketPrice") or p.get("midPrice") or 0
            if value and value > best.get(p["productId"], 0):
                best[p["productId"]] = float(value)

        year = (g.get("publishedOn") or "0")[:4]
        year = int(year) if year.isdigit() else 0
        for prod in products:
            if not number_of(prod):          # sealed boxes, packs etc. have no card number
                continue
            price = best.get(prod["productId"], 0)
            if price < 0.10:
                continue
            cards.append([
                f"tcg-{prod['productId']}",
                prod.get("name", ""),
                g.get("name", ""),
                year,
                round(price, 2),
                prod.get("imageUrl", ""),
            ])
    if failed:
        print(f"skipped {len(failed)} sets: {', '.join(failed[:20])}")

    out = {
        "updated": time.strftime("%Y-%m-%d"),
        "source": "TCGplayer market prices via TCGCSV",
        "cards": cards,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wrote {len(cards)} cards to {out_path} using {requests_made} requests")


if __name__ == "__main__":
    main(sys.argv[1])
