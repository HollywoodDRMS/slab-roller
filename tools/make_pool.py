"""Builds pool.json: every English Pokémon card with a TCGplayer market price, from TCGCSV (tcgcsv.com),
a free daily copy of TCGplayer's catalog and prices. Runs once a day on GitHub; the app only reads our copy.
Usage: python3 tools/make_pool.py out/pool.json
"""
import json
import re
import sys
import time
import urllib.request

BASE = "https://tcgcsv.com/tcgplayer/3"   # 3 = Pokémon
HEADERS = {"User-Agent": "SlabRoller/1.0 (github.com/HollywoodDRMS/slab-roller)"}
requests_made = 0
# Set release dates and English card numbers, for the card facts (tools/make_facts.py)
META = {"groups": {}, "numbers": {}}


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


def field(product, name):
    for item in product.get("extendedData") or []:
        if item.get("name") == name:
            return item.get("value") or ""
    return ""


def product_kind(name, japanese=False):
    """What kind of sealed product this is, from its name (None = not one we sell in the tycoon)"""
    # "Jungle Booster Pack [Unlimited Edition]" is a plain booster pack
    n = re.sub(r"\s*\[(revised )?(unlimited|1st)( edition)?\]$", "", name.lower())
    if "case" in n or ("japanese" in n and not japanese) or "code card" in n:
        return None
    if "sleeved booster" in n or "blister" in n:
        return None
    if "booster box" in n:
        return "box"
    if "elite trainer box" in n and "pokemon center" not in n:
        return "etb"
    if "booster bundle" in n:
        return "bundle"
    if n.endswith("booster pack") or n.endswith("booster pack (6 cards)"):
        return "pack"
    if japanese and ("booster pack" in n or n.endswith(" pack")) and "deck" not in n and "starter" not in n:
        return "pack"
    return None


def type_of(product):
    """The card's type as TCGplayer lists it: Water, Fire, Grass, Lightning, Psychic, Supporter..."""
    for item in product.get("extendedData") or []:
        if item.get("name") == "Card Type":
            return item.get("value") or ""
    return ""


# Our 28 classic cards: (app id, name to match, TCGplayer set name, card number).
# Their usual pictures come from images.pokemontcg.io; these TCGplayer pictures are the backup.
CATALOG = [
    ("base1-44", "Bulbasaur", "Base Set", 44), ("base1-46", "Charmander", "Base Set", 46),
    ("base1-63", "Squirtle", "Base Set", 63), ("base1-58", "Pikachu", "Base Set", 58),
    ("base1-35", "Magikarp", "Base Set", 35), ("base2-51", "Eevee", "Jungle", 51),
    ("base3-53", "Psyduck", "Fossil", 53), ("base3-33", "Gastly", "Fossil", 33),
    ("sv3pt5-151", "Mew ex", "151", 151), ("sv8-57", "Pikachu ex", "Surging Sparks", 57),
    ("sv8pt5-34", "Espeon ex", "Prismatic Evolutions", 34), ("sv3-223", "Charizard ex", "Obsidian Flames", 223),
    ("base1-10", "Mewtwo", "Base Set", 10), ("base1-6", "Gyarados", "Base Set", 6),
    ("base1-1", "Alakazam", "Base Set", 1), ("base2-11", "Snorlax", "Jungle", 11),
    ("base1-15", "Venusaur", "Base Set", 15), ("base3-4", "Dragonite", "Fossil", 4),
    ("base1-2", "Blastoise", "Base Set", 2), ("base3-5", "Gengar", "Fossil", 5),
    ("swsh11-186", "Giratina V", "Lost Origin", 186), ("swsh7-218", "Rayquaza VMAX", "Evolving Skies", 218),
    ("swsh7-215", "Umbreon VMAX", "Evolving Skies", 215), ("base1-4", "Charizard", "Base Set", 4),
    ("neo1-9", "Lugia", "Neo Genesis", 9), ("neo4-107", "Shining Charizard", "Neo Destiny", 107),
    ("ex13-104", "Pikachu", "Holon Phantoms", 104), ("ex8-107", "Rayquaza", "Deoxys", 107),
]


def card_number(text):
    head = (text or "").split("/")[0].strip().lstrip("0")
    return int(head) if head.isdigit() else -1


def set_matches(group_name, wanted):
    g = group_name.lower()
    if wanted == "Base Set":
        return g == "base set"
    return wanted.lower() in g and "japanese" not in g


def sale_price(p):
    """A card's price from what it really sold for (TCGplayer market price).
    With no recent sales, the cheapest listing is used as an estimate. Placeholder asks like $9,999.99 are ignored."""
    market = p.get("marketPrice") or 0
    if market > 0 and round(market, 2) not in PLACEHOLDERS:
        return float(market), False
    asks = [x for x in (p.get("lowPrice") or 0, p.get("midPrice") or 0) if x > 0 and round(x, 2) not in PLACEHOLDERS]
    if not asks:
        return 0.0, True
    return float(min(asks)), True


PLACEHOLDERS = {999.99, 9999.99, 99999.99, 999999.99}


def best_prices(prices):
    """Each product's price (the highest of its printings, e.g. normal and foil) and which ones are estimates"""
    best, est = {}, set()
    for p in prices:
        value, guessed = sale_price(p)
        pid = p["productId"]
        if value and value > best.get(pid, 0):
            best[pid] = value
            if guessed:
                est.add(pid)
            else:
                est.discard(pid)
    return best, est


# Cards TCGplayer files as their own little set, but that really come in another set's packs
SUBSETS = {
    "ME: 30th Celebration Classic Collection": "ME: 30th Celebration",
}


def without_first_edition(prices):
    """Prices without the 1st Edition printings, for cards that also have a normal one: the tycoon sells
    Unlimited packs, so what's inside must be worth the Unlimited price"""
    def first(p):
        return "1st edition" in (p.get("subTypeName") or "").lower()
    normal = {p["productId"] for p in prices if not first(p) and sale_price(p)[0]}
    return [p for p in prices if not first(p) or p["productId"] not in normal]


def make_set(game, g, products, best, est=frozenset(), need_pack=True):
    """One set's file for the tycoon: its cards (with rarity) and its sealed products"""
    year = (g.get("publishedOn") or "")[:10]
    cards, sealed = [], {}
    for prod in products:
        name = prod.get("name", "")
        number = field(prod, "Number")
        price = round(best.get(prod["productId"], 0), 2)
        if number:
            rarity = field(prod, "Rarity")
            if not rarity or prod.get("imageCount", 1) == 0 or not prod.get("imageUrl"):
                continue
            # a rare card with no sales and no believable listing has no known value: leave it out
            # rather than show it as worthless (plain commons can stay at a few cents)
            if price <= 0 and rarity.lower() not in ("c", "uc", "common", "uncommon", "none"):
                continue
            kind = field(prod, "Card Type") or field(prod, "CardType")
            colour = field(prod, "Color")
            cards.append([prod["productId"], name, number, rarity, price, prod.get("imageUrl", ""), kind or colour,
                          1 if prod["productId"] in est else 0])
        else:
            kind = product_kind(name, japanese=(game == "pokemon-jp"))
            # TCGplayer lists old packs it has no price for: keep those, price_old_packs() works one out
            unpriced_pack = game == "pokemon" and kind == "pack" and price <= 0
            if kind and (price > 0 or unpriced_pack):
                item = {"kind": kind, "name": name, "price": price, "image": prod.get("imageUrl", "")}
                if unpriced_pack or prod["productId"] in est:
                    item["estimated"] = True

                def rank(x):    # normal packs before 1st Edition, priced before unpriced, then the cheapest
                    return ("1st edition" in x["name"].lower(), x["price"] <= 0, x["price"])
                if kind not in sealed or rank(item) < rank(sealed[kind]):
                    sealed[kind] = item
    if need_pack and ("pack" not in sealed or len(cards) < 20):
        return None
    lowered = g.get("name", "").lower()
    if "miscellaneous" in lowered or "promo" in lowered or "jumbo" in lowered:
        return None
    return {
        "id": f"{game}-{g['groupId']}",
        "game": game,
        "name": g.get("name", ""),
        "code": g.get("abbreviation") or "",
        "date": year,
        "cards": cards,
        "products": sorted(sealed.values(), key=lambda x: x["price"]),
    }


def price_old_packs(sets):
    """Old packs sell so rarely that TCGplayer often has no sale price for them, only one wild asking price or
    nothing at all. Those get a price worked out from what's inside: a pack costs more when its set's average card
    does, and the ten sets released closest to it that do have real sales say how much more. (Tried on 34 sets
    with a known price: usually within 25%. EX Unseen Forces came out at $1,714; real ones sold for about $1,650.)"""
    from datetime import date
    from statistics import mean, median

    def pack(st):
        return next((p for p in st["products"] if p["kind"] == "pack"), None)

    def day(st):
        return date.fromisoformat(st["date"]).toordinal()

    def worth(st):
        return mean(c[4] for c in st["cards"]) ** 0.75

    sold = [(day(st), pack(st)["price"] / worth(st), st["id"]) for st in sets if pack(st) and not pack(st).get("estimated")]
    kept = []
    for st in sets:
        p = pack(st)
        if p and p.get("estimated"):
            near = sorted((x for x in sold if x[2] != st["id"]), key=lambda x: abs(x[0] - day(st)))[:10]
            # a tiny set (under 40 cards) isn't like its neighbours, so don't guess for those
            guess = round(median(x[1] for x in near) * worth(st), 2) if len(near) == 10 and len(st["cards"]) >= 40 else 0
            if p["price"] <= 0 or (guess and p["price"] > guess * 2.5):
                print(f"{st['name']}: pack ${p['price']:,.2f} -> ${guess:,.2f} (estimate)")
                p["price"] = guess
            if p["price"] <= 0:
                continue
        if p:
            # nobody pays far more for a box than for the packs in it
            st["products"] = [x for x in st["products"]
                              if not (x["kind"] == "box" and x.get("estimated") and x["price"] > p["price"] * 36 * 1.5)]
            st["products"].sort(key=lambda x: x["price"])
        kept.append(st)
    return kept


def write_sets(out_dir, sets):
    import os
    os.makedirs(os.path.join(out_dir, "sets"), exist_ok=True)
    index = []
    for st in sets:
        with open(os.path.join(out_dir, "sets", st["id"] + ".json"), "w", encoding="utf-8") as f:
            json.dump(st, f, ensure_ascii=False, separators=(",", ":"))
        index.append({k: st[k] for k in ("id", "game", "name", "code", "date", "products")} | {"count": len(st["cards"])})
    index.sort(key=lambda x: x["date"], reverse=True)
    with open(os.path.join(out_dir, "sets", "index.json"), "w", encoding="utf-8") as f:
        json.dump({"updated": time.strftime("%Y-%m-%d"), "sets": index}, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wrote {len(index)} tycoon sets ({sum(1 for x in index if x['game'] == 'pokemon')} Pokémon, "
          f"{sum(1 for x in index if x['game'] == 'onepiece')} One Piece)")


def one_piece_sets():
    """Every One Piece booster set (TCGCSV category 68)"""
    base = "https://tcgcsv.com/tcgplayer/68"
    found = []
    for g in get(f"{base}/groups")["results"]:
        try:
            products = get(f"{base}/{g['groupId']}/products")["results"]
            time.sleep(0.15)
            prices = get(f"{base}/{g['groupId']}/prices")["results"]
            time.sleep(0.15)
        except RuntimeError:
            continue
        best, est = best_prices(prices)
        st = make_set("onepiece", g, products, best, est)
        if st:
            found.append(st)
    return found


def japanese_sets():
    """Every Japanese Pokémon booster set (TCGCSV category 85). TCGplayer has no Japanese One Piece."""
    base = "https://tcgcsv.com/tcgplayer/85"
    found = []
    for g in get(f"{base}/groups")["results"]:
        lowered = g.get("name", "").lower()
        promo_group = "promo" in lowered or "deck" in lowered or "starter" in lowered or "misc" in lowered
        try:
            products = get(f"{base}/{g['groupId']}/products")["results"]
            time.sleep(0.15)
            prices = get(f"{base}/{g['groupId']}/prices")["results"]
            time.sleep(0.15)
        except RuntimeError:
            continue
        best, est = best_prices(prices)
        remember_pictures(products, g.get("name", ""))
        META["groups"][g.get("name", "")] = (g.get("publishedOn") or "")[:10]
        # high-value Japanese singles (promos and trophies too) go in the card list
        year = (g.get("publishedOn") or "0")[:4]
        year = int(year) if year.isdigit() else 0
        for prod in products:
            price = best.get(prod["productId"], 0)
            if price >= 250 and number_of(prod) and prod.get("imageUrl") and prod.get("imageCount", 1) != 0:
                name = prod.get("name", "")
                JP_HIGH.append([f"tcg-{prod['productId']}", name if "(jp)" in name.lower() else name + " (JP)",
                                g.get("name", ""), year, round(price, 2), prod.get("imageUrl", ""), type_of(prod),
                                field(prod, "Rarity")])
        if promo_group:
            continue
        st = make_set("pokemon-jp", g, products, best, est)
        if st:
            found.append(st)
    return found


# Every product with a picture (both languages), for finding pictures by name: ("name | group | number", url)
IMAGE_INDEX = []


def remember_pictures(products, group_name):
    for prod in products:
        if prod.get("imageUrl") and prod.get("imageCount", 1) != 0:
            IMAGE_INDEX.append((f"{prod.get('name', '')} | {group_name} | {number_of(prod)}".lower(), prod["imageUrl"]))


def find_picture(words):
    words = [w.lower() for w in words]
    return next((url for text, url in IMAGE_INDEX if all(w in text for w in words)), None)


def pokemontcg_picture(ptcg):
    """The Pokémon TCG API picture for a card id like ex8-107, if it loads"""
    set_id, number = ptcg.rsplit("-", 1)
    url = f"https://images.pokemontcg.io/{set_id}/{number}_hires.png"
    try:
        req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "slab-roller"})
        with urllib.request.urlopen(req, timeout=15) as r:
            return url if r.status == 200 else None
    except Exception:
        return None

# Japanese cards worth $250+ (filled in by japanese_sets)
JP_HIGH = []


# The Wife Pack: every card of her favourite Pokémon, at any price
WIFE = re.compile(r"\b(gardevoir|sylveon|tinkatink|tinkaton)\b", re.I)


def main(out_path):
    import os
    out_dir = os.path.dirname(out_path) or "."
    tycoon_sets = []
    subset_cards = {}
    groups = get(f"{BASE}/groups")["results"]
    print(f"{len(groups)} sets")
    cards, failed = [], []
    wife = []
    no_picture = 0
    catalog_images = {}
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

        best, est = best_prices(prices)
        remember_pictures(products, g.get("name", ""))
        META["groups"][g.get("name", "")] = (g.get("publishedOn") or "")[:10]
        for prod in products:
            if number_of(prod):
                META["numbers"][str(prod["productId"])] = [number_of(prod), g.get("name", "")]

        if g.get("name", "") in SUBSETS:
            sub = make_set("pokemon", g, products, best, est, need_pack=False)
            if sub:
                subset_cards.setdefault(SUBSETS[g["name"]], []).extend(sub["cards"])
        st = make_set("pokemon", g, products, *best_prices(without_first_edition(prices)))
        if st:
            tycoon_sets.append(st)
        # Jumbo (oversize) cards aren't real pack pulls: keep them out of the slab packs too
        if "jumbo" in g.get("name", "").lower():
            continue
        year = (g.get("publishedOn") or "0")[:4]
        year = int(year) if year.isdigit() else 0
        for prod in products:
            if not number_of(prod):          # sealed boxes, packs etc. have no card number
                continue
            for app_id, name, set_name, num in CATALOG:
                if app_id not in catalog_images and set_matches(g.get("name", ""), set_name) \
                        and card_number(number_of(prod)) == num \
                        and prod.get("name", "").lower().startswith(name.lower()) and prod.get("imageUrl"):
                    catalog_images[app_id] = prod["imageUrl"]
            if prod.get("imageCount", 1) == 0 or not prod.get("imageUrl"):   # TCGplayer has no photo
                no_picture += 1
                continue
            price = best.get(prod["productId"], 0)
            # match the card's own name, not a note like "(#20 - Sylveon Half Deck)"
            if WIFE.search(re.sub(r"\(.*?\)", "", prod.get("name", ""))):
                wife.append([f"tcg-{prod['productId']}", prod.get("name", ""), g.get("name", ""), year,
                             round(max(price, 0.05), 2), prod.get("imageUrl", ""), type_of(prod), field(prod, "Rarity")])
            if price < 0.10:
                continue
            cards.append([
                f"tcg-{prod['productId']}",
                prod.get("name", ""),
                g.get("name", ""),
                year,
                round(price, 2),
                prod.get("imageUrl", ""),
                type_of(prod),
                field(prod, "Rarity"),
            ])
    if failed:
        print(f"skipped {len(failed)} sets: {', '.join(failed[:20])}")

    print(f"skipped {no_picture} cards with no photo on TCGplayer")
    missing = [c[0] for c in CATALOG if c[0] not in catalog_images]
    print(f"backup pictures for {len(catalog_images)} of {len(CATALOG)} classics; no match for: {missing}")

    # Japanese sets first: they also find the high-value Japanese singles and grail pictures
    try:
        jp = japanese_sets()
    except Exception as e:
        jp = []
        print(f"Japanese sets failed: {e}")
    if JP_HIGH:
        cards += JP_HIGH
        print(f"added {len(JP_HIGH)} Japanese cards worth $250+")
    # grails, at their record sale (tools/grails.json)
    try:
        grails = json.load(open(os.path.join(os.path.dirname(__file__), "grails.json"), encoding="utf-8"))["cards"]
        real = 0
        for gr in grails:
            image = None
            if gr.get("photo"):
                image = "bundle:" + gr["photo"]     # cut from the user's own screen recordings
            if not image and gr.get("ptcg"):
                image = pokemontcg_picture(gr["ptcg"])
            if not image and gr.get("match"):
                image = find_picture(gr["match"])
            if image:
                real += 1
            else:
                print(f"no picture for {gr['name']}")
            cards.append([gr["id"], gr["name"], gr["set"], gr["year"], gr["price"], image or ("bundle:" + gr["id"]),
                          gr.get("type", ""), "Grail", gr["grade"]])
        print(f"added {len(grails)} grails, {real} with real pictures")
        # high-end raw cards (tools/highend.json): replace TCGplayer's own row for the same card
        high = json.load(open(os.path.join(os.path.dirname(__file__), "highend.json"), encoding="utf-8"))["cards"]
        real = 0
        for h in high:
            photo = ("bundle:" + h["photo"]) if h.get("photo") else None
            image = photo or (pokemontcg_picture(h["ptcg"]) if h.get("ptcg") else None) or \
                    (find_picture(h["match"]) if h.get("match") else None)
            if image and not photo:
                real += 1
                if not h.get("ptcg"):
                    cards = [c for c in cards if not (str(c[0]).startswith("tcg-") and c[5] == image)]
            cards.append([h["id"], h["name"], h["set"], h["year"], h["price"], image or ("bundle:" + h["id"]),
                          h.get("type", ""), "High-end"])
        print(f"added {len(high)} high-end cards, {real} with real pictures")
    except Exception as e:
        print(f"grails failed: {e}")
    out = {
        "updated": time.strftime("%Y-%m-%d"),
        "source": "TCGplayer market prices via TCGCSV",
        "cards": cards,
        "catalogImages": catalog_images,
    }
    with open(out_path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wrote {len(cards)} cards to {out_path} using {requests_made} requests")
    with open(os.path.join(out_dir, "meta.json"), "w", encoding="utf-8") as f:
        json.dump(META, f, ensure_ascii=False, separators=(",", ":"))
    with open(os.path.join(out_dir, "wife.json"), "w", encoding="utf-8") as f:
        json.dump({"updated": time.strftime("%Y-%m-%d"), "cards": wife}, f, ensure_ascii=False, separators=(",", ":"))
    print(f"wife pack: {len(wife)} cards")
    for st in tycoon_sets:
        extra = subset_cards.get(st["name"])
        if extra:
            st["cards"] += extra
            print(f"{st['name']}: added {len(extra)} cards from its subset")
    tycoon_sets = price_old_packs(tycoon_sets)
    try:
        tycoon_sets += one_piece_sets()
    except Exception as e:
        print(f"One Piece failed: {e}")
    tycoon_sets += jp
    print(f"{len(jp)} Japanese sets")
    write_sets(out_dir, tycoon_sets)
    print(f"{requests_made} requests in total")


if __name__ == "__main__":
    main(sys.argv[1])
