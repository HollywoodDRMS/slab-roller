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
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "slab-roller-pool"})
            with urllib.request.urlopen(req, timeout=90) as r:
                return json.load(r)
        except Exception as e:  # the API is slow sometimes, so retry with a growing wait
            print(f"retry {attempt + 1}: {e}", file=sys.stderr)
            time.sleep(5 * (attempt + 1))
    raise RuntimeError("API kept failing: " + url)


def priced(c, s):
    prices = (c.get("tcgplayer") or {}).get("prices") or {}
    best = 0.0
    for variant in prices.values():
        p = variant.get("market") or variant.get("mid") or 0
        best = max(best, float(p or 0))
    if best < 0.10:
        return None
    year = (s.get("releaseDate") or "0")[:4]
    return [c["id"], c["name"], s.get("name", ""), int(year) if year.isdigit() else 0, round(best, 2)]


def main(out_path):
    # One set at a time: big mixed pages make the API error out
    sets = get(f"{BASE.rsplit('/', 1)[0]}/sets?pageSize=250&select=id,name,releaseDate")["data"]
    print(f"{len(sets)} sets")
    cards, failed = [], []
    for s in sets:
        page = 1
        while True:
            query = urllib.parse.urlencode({"q": f"set.id:{s['id']}", "page": page, "pageSize": 100})
            try:
                data = get(f"{BASE}?{query}")
            except RuntimeError:
                failed.append(s["id"])
                break
            for c in data.get("data", []):
                row = priced(c, s)
                if row:
                    cards.append(row)
            if page * 100 >= data.get("totalCount", 0) or not data.get("data"):
                break
            page += 1
            time.sleep(1)
        print(f"{s['id']}: {len(cards)} priced cards so far")
        time.sleep(1)
    if failed:
        print(f"skipped {len(failed)} sets that kept failing: {', '.join(failed)}")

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
