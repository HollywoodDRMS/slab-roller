"""Pokémon master sets: every card of each Pokémon, across all English and Japanese sets.

Reads the Tycoon set files (out/sets/*.json) and the Pokémon names in facts.json, and writes
  out/species/<number>.json  {"n": 25, "name": "Pikachu", "cards": [[set id, card id, name, number,
                              rarity, price, picture, game, set name, set date], ...]}
  out/species/index.json     {"counts": {"25": [english, japanese], ...}}
A card counts for every Pokémon in its name, so "Pikachu & Zekrom-GX" is in both master sets.
"""
import json
import os
import re
import sys
import unicodedata

# TCGplayer's card type: Pokémon have an energy type ("Fire", "Metal Lightning") or nothing;
# Trainers and Energy say so
NOT_POKEMON_KIND = re.compile(r"trainer|supporter|item|stadium|tool|energy|technical|\btm\b|special", re.I)
# words that make a card a Trainer or Energy even when a Pokémon's name is in it ("Pikachu's Lunch Box")
NOT_A_POKEMON = re.compile(r"\b(energy|trainer|supporter|stadium|item|tool|ball|candy|box|belt|cape|"
                           r"band|charm|lure|ticket|map|stone|scroll|crystal|room|lab|tower|ruins|gym)\b", re.I)


def dex_key(s):
    s = s.replace("♀", " f ").replace("♂", " m ")
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().lower()
    s = s.replace("'", "").replace("’", "").replace(".", "")
    return re.sub(r"[^a-z0-9]+", " ", s).strip()


def main(out_dir):
    facts = json.load(open(os.path.join(out_dir, "facts.json"), encoding="utf-8"))
    names = [row[0] for row in facts["dex"]]
    species = {dex_key(n): i + 1 for i, n in enumerate(names) if n}
    species["nidoran"] = 29

    def found_in(name):
        base = re.split(r" - |\(", name)[0]
        words = dex_key(base).split()
        hits, i = [], 0
        while i < len(words):
            for size in (3, 2, 1):
                key = " ".join(words[i:i + size])
                if i + size <= len(words) and key in species:
                    # "Mr. Mime" beats "Mime"; "Nidoran F" beats "Nidoran"
                    if species[key] not in hits:
                        hits.append(species[key])
                    i += size - 1
                    break
            i += 1
        return hits

    index = json.load(open(os.path.join(out_dir, "sets", "index.json"), encoding="utf-8"))
    by_species = {}
    for info in index["sets"]:
        if info["game"] not in ("pokemon", "pokemon-jp"):
            continue
        path = os.path.join(out_dir, "sets", info["id"] + ".json")
        if not os.path.exists(path):
            continue
        cards = json.load(open(path, encoding="utf-8"))["cards"]
        for c in cards:
            card_id, name, number, rarity, price, image = c[0], c[1], c[2], c[3], c[4], c[5]
            kind = (c[6] if len(c) > 6 else "") or ""
            # only Pokémon cards
            if NOT_POKEMON_KIND.search(kind):
                continue
            if NOT_A_POKEMON.search(re.split(r" - |\(", name)[0]):
                continue
            if "code card" in name.lower() or "jumbo" in name.lower():
                continue
            for n in found_in(name):
                by_species.setdefault(n, []).append([info["id"], card_id, name, number, rarity, round(price or 0, 2),
                                                     image, info["game"], info["name"], info["date"]])

    folder = os.path.join(out_dir, "species")
    os.makedirs(folder, exist_ok=True)
    counts = {}
    for n, cards in by_species.items():
        # newest sets first, then by card number
        cards.sort(key=lambda r: (r[9], r[0], r[3]), reverse=True)
        en = sum(1 for r in cards if r[7] == "pokemon")
        counts[str(n)] = [en, len(cards) - en]
        with open(os.path.join(folder, f"{n}.json"), "w", encoding="utf-8") as f:
            json.dump({"n": n, "name": names[n - 1], "cards": cards}, f, ensure_ascii=False, separators=(",", ":"))
    with open(os.path.join(folder, "index.json"), "w", encoding="utf-8") as f:
        json.dump({"counts": counts}, f, separators=(",", ":"))
    total = sum(len(v) for v in by_species.values())
    print(f"{len(by_species)} Pokémon with cards, {total} card entries")
    for n in (25, 6, 150, 133, 94):
        if str(n) in counts:
            print(f"  #{n} {names[n - 1]}: {counts[str(n)][0]} English, {counts[str(n)][1]} Japanese")


if __name__ == "__main__":
    main(sys.argv[1])
