"""Builds facts.json: fun facts for the cards in the app.
- who drew each card (from the free Pokémon TCG data on GitHub: github.com/PokemonTCG/pokemon-tcg-data)
- which Pokémon is on it (Pokédex number), and each Pokémon's name and Pokédex entry (from PokeAPI's data on GitHub)
- when each set came out (from TCGCSV, saved by make_pool.py in meta.json)
- the story behind the famous cards (tools/stories.json) and where they sold (tools/grails.json)
Usage: python3 tools/make_facts.py out            (reads out/pool.json, out/sets, out/meta.json)
       python3 tools/make_facts.py out cache_dir  (reuse files already downloaded there)
"""
import csv
import glob
import io
import json
import os
import re
import sys
import time
import unicodedata
import urllib.request

PTCG = "https://raw.githubusercontent.com/PokemonTCG/pokemon-tcg-data/master/"
POKEAPI = "https://raw.githubusercontent.com/PokeAPI/pokeapi/master/data/v2/csv/"
HEADERS = {"User-Agent": "SlabRoller/1.0 (github.com/HollywoodDRMS/slab-roller)"}
HERE = os.path.dirname(os.path.abspath(__file__))


def fetch(url, cache, name):
    path = os.path.join(cache, name) if cache else None
    if path and os.path.exists(path):
        return open(path, "rb").read()
    for attempt in range(4):
        try:
            req = urllib.request.Request(url, headers=HEADERS)
            with urllib.request.urlopen(req, timeout=60) as r:
                data = r.read()
            if path:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                open(path, "wb").write(data)
            return data
        except Exception as e:
            print(f"retry {attempt + 1}: {url}: {e}", file=sys.stderr)
            time.sleep(2 * (attempt + 1))
    raise RuntimeError("kept failing: " + url)


# MARK: names and numbers

def norm(s):
    s = s.replace("—", " ").replace("–", " ")
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().lower().replace("&", "and")
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


ALIAS = {"sm": "sun and moon", "heartgold soulsilver": "heartgold and soulsilver",
         "scarlet and violet 151": "151", "base set": "base"}


def set_key(s):
    s = norm(re.sub(r"\(.*?\)", "", s))
    s = re.sub(r"^(ex|hs|pop) (?=.)", "", s)
    s = re.sub(r" base set$", "", s)
    return ALIAS.get(s, s)


def group_key(g):
    """TCGplayer's set name without its code: "SV01: Scarlet & Violet Base Set" -> "scarlet and violet" """
    return set_key(re.sub(r"^[A-Za-z]{1,5}\d*[a-z]?\s*[:\-]\s+", "", g))


def num(n):
    n = n.split("/")[0].strip().upper()
    if n.isdigit():
        return n.lstrip("0") or "0"
    return re.sub(r"^([A-Z]+)0*(\d)", r"\1\2", n)


def dex_key(s):
    s = s.replace("♀", " f ").replace("♂", " m ")
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().lower()
    s = s.replace("'", "").replace("’", "").replace(".", "")
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


NOT_POKEMON = re.compile(r"trainer|supporter|item|stadium|tool|energy", re.I)


def main(out_dir, cache=None):
    started = time.time()
    # Pokémon names and Pokédex entries
    names_csv = fetch(POKEAPI + "pokemon_species_names.csv", cache, "species_names.csv").decode("utf-8")
    flavor_csv = fetch(POKEAPI + "pokemon_species_flavor_text.csv", cache, "species_flavor.csv").decode("utf-8")
    species, dex_names = {}, {}
    for r in csv.DictReader(io.StringIO(names_csv)):
        if r["local_language_id"] == "9":
            n = int(r["pokemon_species_id"])
            dex_names[n] = r["name"]
            species[dex_key(r["name"])] = n
    species["nidoran"] = 29
    flavor = {}
    for r in csv.DictReader(io.StringIO(flavor_csv)):
        if r["language_id"] == "9":
            n = int(r["species_id"])
            v = int(r["version_id"])
            if n not in flavor or v >= flavor[n][0]:
                text = re.sub(r"\s+", " ", r["flavor_text"].replace("\f", " ")).strip()
                flavor[n] = (v, text)
    top = max(dex_names)
    dex_list = [[dex_names.get(n, ""), flavor.get(n, (0, ""))[1]] for n in range(1, top + 1)]
    print(f"{len(dex_list)} Pokémon, {sum(1 for d in dex_list if d[1])} with a Pokédex entry")

    def dex_of(name):
        base = re.split(r" - |\(", name)[0]
        t = dex_key(base).split()
        for i in range(len(t)):
            for n in (3, 2, 1):
                if i + n <= len(t):
                    k = " ".join(t[i:i + n])
                    if k in species:
                        return species[k]
        return 0

    # Card data: every English set, card by card
    sets = json.loads(fetch(PTCG + "sets/en.json", cache, "ptcg/sets.json"))
    by_set, keys, ptcg_cards = {}, {}, {}
    for s in sets:
        try:
            cards = json.loads(fetch(PTCG + f"cards/en/{s['id']}.json", cache, f"ptcg/{s['id']}.json"))
        except RuntimeError:
            continue
        keys[s["id"]] = set_key(s["name"])
        by_set[s["id"]] = {num(c["number"]): c for c in cards}
        for c in cards:
            ptcg_cards[c["id"]] = c
    print(f"{len(ptcg_cards)} cards in {len(by_set)} English sets")

    def ptcg_match(group, number, name):
        g = group_key(group)
        first = norm(name.split(" - ")[0].split(" (")[0]).split()[:1]
        for sid, k in keys.items():
            if k == g or k.startswith(g + " "):
                c = by_set[sid].get(num(number))
                if c and norm(c["name"]).split()[:1] == first:
                    return c
        return None

    artists, artist_index = [], {}

    def artist_id(name):
        if not name:
            return -1
        if name not in artist_index:
            artist_index[name] = len(artists)
            artists.append(name)
        return artist_index[name]

    facts = {}
    matched = 0

    def add(pid, name, kind, group, number):
        nonlocal matched
        if pid in facts:
            return
        c = ptcg_match(group, number, name) if number and group else None
        if c:
            matched += 1
        art = artist_id(c.get("artist", "")) if c else -1
        dex = 0
        if c and c.get("nationalPokedexNumbers"):
            dex = c["nationalPokedexNumbers"][0]
        elif not NOT_POKEMON.search(kind or "") and not (c and c.get("supertype") != "Pokémon"):
            dex = dex_of(name)
        if art >= 0 or dex:
            facts[pid] = [art, dex]

    meta_path = os.path.join(out_dir, "meta.json")
    meta = json.load(open(meta_path, encoding="utf-8")) if os.path.exists(meta_path) else {"groups": {}, "numbers": {}}
    set_dates = dict(meta.get("groups", {}))

    # cards in the tycoon sets (they have card numbers)
    for path in glob.glob(os.path.join(out_dir, "sets", "pokemon*.json")):
        st = json.load(open(path, encoding="utf-8"))
        set_dates.setdefault(st["name"], st.get("date", ""))
        english = st.get("game") == "pokemon"
        for row in st["cards"]:
            add(str(row[0]), row[1], row[6] if len(row) > 6 else "", st["name"] if english else "", row[2] if english else "")

    # cards in the pack pool
    pool = json.load(open(os.path.join(out_dir, "pool.json"), encoding="utf-8"))["cards"]
    for row in pool:
        rid = str(row[0])
        if not rid.startswith("tcg-"):
            continue
        pid = rid[4:]
        number, group = meta["numbers"].get(pid, ["", ""])
        if not number and " - " in row[1]:
            number, group = row[1].rsplit(" - ", 1)[1].split(" ")[0], row[2]
        add(pid, row[1], row[6] if len(row) > 6 else "", group if not str(row[1]).endswith("(JP)") else "", number)
    # the 28 classic slabs built into the app (Sources/Catalog.swift) use the card data's own ids, like base1-4
    catalog = open(os.path.join(HERE, "..", "Sources", "Catalog.swift"), encoding="utf-8").read()
    for cid in re.findall(r'Card\(id: "([a-z0-9]+-[0-9a-z]+)"', catalog):
        c = ptcg_cards.get(cid)
        if c:
            dex = (c.get("nationalPokedexNumbers") or [0])[0]
            facts[cid] = [artist_id(c.get("artist", "")), dex]
            set_dates.setdefault(next((s["name"] for s in sets if s["id"] == cid.rsplit("-", 1)[0]), ""), "")
    print(f"facts for {len(facts)} cards ({matched} matched to the card data), {len(artists)} artists")

    # the famous cards
    stories = json.load(open(os.path.join(HERE, "stories.json"), encoding="utf-8"))["stories"]
    famous = {}
    for file in ("grails.json", "highend.json"):
        for gr in json.load(open(os.path.join(HERE, file), encoding="utf-8"))["cards"]:
            text = f"{gr['name']} {gr['set']}".lower()
            entry = {}
            story = next((s for s in stories if all(w in text for w in s["match"])), None)
            if story:
                entry["story"] = story["story"]
            c = ptcg_cards.get(gr.get("ptcg") or "")
            artist = (story or {}).get("artist") or (c or {}).get("artist")
            if artist:
                entry["artist"] = artist
            if c:
                for s in sets:
                    if s["id"] == gr["ptcg"].rsplit("-", 1)[0]:
                        entry["released"] = s.get("releaseDate", "").replace("/", "-")
            if file == "grails.json" and gr.get("sold"):
                entry["sold"] = gr["sold"]
            if file == "grails.json" and gr.get("venue"):
                entry["venue"] = gr["venue"]
            dex = (c or {}).get("nationalPokedexNumbers", [0])[0] if c else dex_of(gr["name"])
            if dex:
                entry["dex"] = dex
            famous[gr["id"]] = entry
    print(f"{len(famous)} famous cards, {sum(1 for f in famous.values() if 'story' in f)} with a story")

    out = {
        "updated": time.strftime("%Y-%m-%d"),
        "artists": artists,
        "cards": facts,
        "sets": {k: v for k, v in set_dates.items() if v},
        "dex": dex_list,
        "famous": famous,
    }
    with open(os.path.join(out_dir, "facts.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    size = os.path.getsize(os.path.join(out_dir, "facts.json"))
    print(f"wrote facts.json ({size // 1024} KB) in {time.time() - started:.0f}s")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
