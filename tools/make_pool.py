"""Builds pool.json: every Pokémon card with a TCGplayer market price, from the free Pokémon TCG API.
Usage: python3 tools/make_pool.py out/pool.json
"""
import json
import sys
import time
import urllib.parse
import urllib.request

BASE = "https://api.pokemontcg.io/v2/cards"


def get(url):
    for attempt in range(6):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "slab-roller-pool"})
            with urllib.request.urlopen(req, timeout=90) as r:
                return json.load(r)
        except Exception as e:  # the API is slow sometimes, so retry with a growing wait
            print(f"retry {attempt + 1}: {e}", file=sys.stderr)
            time.sleep(5 * (attempt + 1))
    raise RuntimeError("API kept failing: " + url)


def main(out_path):
    cards = []
    page = 1
    while True:
        query = urllib.parse.urlencode({
            "page": page,
            "pageSize": 250,
            "select": "id,name,set,tcgplayer",
            "orderBy": "id",
        })
        data = get(f"{BASE}?{query}")
        for c in data.get("data", []):
            prices = (c.get("tcgplayer") or {}).get("prices") or {}
            best = 0.0
            for variant in prices.values():
                p = variant.get("market") or variant.get("mid") or 0
                best = max(best, float(p or 0))
            if best < 0.10:
                continue
            s = c.get("set") or {}
            year = (s.get("releaseDate") or "0")[:4]
            cards.append([c["id"], c["name"], s.get("name", ""), int(year) if year.isdigit() else 0, round(best, 2)])
        total = data.get("totalCount", 0)
        print(f"page {page}: {len(cards)} priced cards so far (of {total} total)")
        if not data.get("data") or page * 250 >= total:
            break
        page += 1
        time.sleep(2)

    out = {
        "updated": time.strftime("%Y-%m-%d"),
        "source": "TCGplayer market prices via the Pokémon TCG API",
        "cards": cards,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wrote {len(cards)} cards to {out_path}")


if __name__ == "__main__":
    main(sys.argv[1])
