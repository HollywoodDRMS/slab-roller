"""Builds dex.json: a real Pokédex page for every Pokémon, from PokeAPI's free data files on GitHub
(github.com/PokeAPI/pokeapi, data/v2/csv). For each Pokémon:
- name, category ("Mouse Pokémon"), types, height, weight, generation
- base stats, legendary / mythical / baby
- what it evolves from and how (level, stone, trade, friendship...)
- its Pokédex entries from every game (the same words in several games are listed once)
Usage: python3 tools/make_dex.py out            (writes out/dex.json)
       python3 tools/make_dex.py out cache_dir  (reuse files already downloaded there)
"""
import csv
import io
import json
import os
import re
import sys
import time
import urllib.request
from datetime import date

POKEAPI = "https://raw.githubusercontent.com/PokeAPI/pokeapi/master/data/v2/csv/"
HEADERS = {"User-Agent": "SlabRoller/1.0 (github.com/HollywoodDRMS/slab-roller)"}
ENGLISH = "9"


def fetch(name, cache):
    path = os.path.join(cache, "pokeapi", name) if cache else None
    if path and os.path.exists(path):
        return open(path, encoding="utf-8").read()
    for attempt in range(4):
        try:
            req = urllib.request.Request(POKEAPI + name, headers=HEADERS)
            with urllib.request.urlopen(req, timeout=60) as r:
                text = r.read().decode("utf-8")
            if path:
                os.makedirs(os.path.dirname(path), exist_ok=True)
                open(path, "w", encoding="utf-8").write(text)
            return text
        except Exception as e:
            print(f"retry {attempt + 1}: {name}: {e}", file=sys.stderr)
            time.sleep(2 * (attempt + 1))
    raise RuntimeError("kept failing: " + name)


def rows(name, cache):
    return list(csv.DictReader(io.StringIO(fetch(name, cache))))


def clean(text):
    # old games broke lines with form feeds and soft hyphens
    text = text.replace("­\n", "").replace("-\n", "-").replace("\f", " ").replace("\n", " ")
    text = text.replace("POKéMON", "Pokémon").replace("POKé BALL", "Poké Ball")
    text = re.sub(r"\s+", " ", text).strip()
    # some very old entries are all capitals
    if text.isupper():
        text = ". ".join(s.capitalize() for s in text.lower().split(". "))
    return text


def main(out_dir, cache=None):
    started = time.time()
    species = rows("pokemon_species.csv", cache)
    names = {r["pokemon_species_id"]: r for r in rows("pokemon_species_names.csv", cache) if r["local_language_id"] == ENGLISH}

    # the main form of each Pokémon: height, weight, types, stats
    default_form = {}
    for r in rows("pokemon.csv", cache):
        if r["is_default"] == "1":
            default_form[r["species_id"]] = r
    type_name = {r["type_id"]: r["name"] for r in rows("type_names.csv", cache) if r["local_language_id"] == ENGLISH}
    types = {}
    for r in rows("pokemon_types.csv", cache):
        types.setdefault(r["pokemon_id"], []).append((int(r["slot"]), type_name.get(r["type_id"], "")))
    stats = {}
    for r in rows("pokemon_stats.csv", cache):
        stats.setdefault(r["pokemon_id"], {})[int(r["stat_id"])] = int(r["base_stat"])
    color = {r["pokemon_color_id"]: r["name"] for r in rows("pokemon_color_names.csv", cache) if r["local_language_id"] == ENGLISH}
    habitat = {r["pokemon_habitat_id"]: r["name"] for r in rows("pokemon_habitat_names.csv", cache) if r["local_language_id"] == ENGLISH}

    # how each Pokémon evolves
    item_name = {r["item_id"]: r["name"] for r in rows("item_names.csv", cache) if r["local_language_id"] == ENGLISH}
    move_name = {r["move_id"]: r["name"] for r in rows("move_names.csv", cache) if r["local_language_id"] == ENGLISH}
    how = {}
    for r in rows("pokemon_evolution.csv", cache):
        sid = r["evolved_species_id"]
        if sid in how:
            continue
        trig = r["evolution_trigger_id"]
        text = ""
        if trig == "1":  # level up
            if r["minimum_level"]:
                text = f"Level {r['minimum_level']}"
            elif r["minimum_happiness"]:
                text = "Level up with high friendship"
            elif r["known_move_id"]:
                text = f"Level up knowing {move_name.get(r['known_move_id'], 'a move')}"
            elif r["held_item_id"]:
                text = f"Level up holding {item_name.get(r['held_item_id'], 'an item')}"
            else:
                text = "Level up"
            if r["time_of_day"] in ("day", "night"):
                text += " (" + r["time_of_day"] + ")"
        elif trig == "2":
            text = "Trade" + (f" holding {item_name[r['held_item_id']]}" if r["held_item_id"] in item_name else "")
        elif trig == "3":
            text = item_name.get(r["trigger_item_id"], "Use an item")
        else:
            text = "Special"
        how[sid] = text

    # games, oldest first
    version_name = {r["version_id"]: r["name"] for r in rows("version_names.csv", cache) if r["local_language_id"] == ENGLISH}
    versions = sorted(rows("versions.csv", cache), key=lambda r: int(r["id"]))
    version_index, version_list = {}, []
    for v in versions:
        version_index[v["id"]] = len(version_list)
        version_list.append(version_name.get(v["id"], v["identifier"].replace("-", " ").title()))

    # Pokédex entries: same words in several games are listed once, with every game
    entries = {}
    for r in rows("pokemon_species_flavor_text.csv", cache):
        if r["language_id"] != ENGLISH or r["version_id"] not in version_index:
            continue
        text = clean(r["flavor_text"])
        if not text:
            continue
        per = entries.setdefault(r["species_id"], {})
        key = text.lower()
        if key in per:
            per[key][0].append(version_index[r["version_id"]])
        else:
            per[key] = [[version_index[r["version_id"]]], text]

    mons = []
    for s in sorted(species, key=lambda r: int(r["id"])):
        sid = s["id"]
        n = names.get(sid, {})
        form = default_form.get(sid, {})
        pid = form.get("id", "")
        st = stats.get(pid, {})
        tag = "mythical" if s["is_mythical"] == "1" else "legendary" if s["is_legendary"] == "1" else "baby" if s["is_baby"] == "1" else ""
        lines = sorted(entries.get(sid, {}).values(), key=lambda e: min(e[0]))
        mons.append({
            "n": int(sid),
            "name": n.get("name", s["identifier"].title()),
            "genus": n.get("genus", ""),
            "types": [t for _, t in sorted(types.get(pid, []))],
            "h": int(form.get("height") or 0),        # decimetres
            "w": int(form.get("weight") or 0),        # hectograms
            "gen": int(s["generation_id"] or 0),
            "stats": [st.get(i, 0) for i in range(1, 7)],  # HP, Attack, Defense, Sp. Atk, Sp. Def, Speed
            "from": int(s["evolves_from_species_id"] or 0),
            "how": how.get(sid, ""),
            "chain": int(s["evolution_chain_id"] or 0),
            "color": color.get(s["color_id"], ""),
            "habitat": habitat.get(s["habitat_id"], ""),
            "tag": tag,
            "entries": [[sorted(set(v)), t] for v, t in lines],
        })

    out = {"updated": date.today().isoformat(), "games": version_list, "mons": mons}
    path = os.path.join(out_dir, "dex.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    with_entries = sum(1 for m in mons if m["entries"])
    print(f"{len(mons)} Pokémon, {with_entries} with entries, "
          f"{sum(len(m['entries']) for m in mons)} entries, {os.path.getsize(path) // 1024} KB, {time.time() - started:.0f}s")
    if len(mons) < 1000 or with_entries < 900:
        raise SystemExit("too few Pokémon, something went wrong")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else None)
