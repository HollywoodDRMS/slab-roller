"""Keeps a price history for every card worth $1 or more, for the charts in the app.

Each day it adds today's price (from the files make_pool.py just wrote) to the history kept on
the `pool` branch. The very first time, it fills in the past six months from TCGCSV's daily
price archives (a dozen files, about 3 MB each, downloaded once and never again).

Output: out/history/<n>.json, where n = productId % 64, each like
  {"days": ["2026-06-14", ...], "p": {"<productId>": [cents or null, ...]}}
"""
import datetime
import glob
import json
import os
import subprocess
import sys
import tempfile
import urllib.request

SHARDS = 64
KEEP_DAYS = 220
RAW = "https://raw.githubusercontent.com/HollywoodDRMS/slab-roller/pool/history/"
ARCHIVE = "https://tcgcsv.com/archive/tcgplayer/prices-{}.ppmd.7z"
UA = {"User-Agent": "SlabRoller-history/1.0 (github.com/HollywoodDRMS/slab-roller)"}
SEED_DAYS_AGO = [182, 152, 121, 91, 76, 61, 46, 31, 24, 17, 10, 3]


def fetch(url, timeout=60):
    req = urllib.request.Request(url, headers=UA)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def todays_prices(out_dir):
    """productId -> cents, for cards worth $1+ in the slab pool and the tycoon sets, and the cards the two disagree on"""
    prices, mixed = {}, set()
    pool = json.load(open(os.path.join(out_dir, "pool.json"), encoding="utf-8"))
    for row in pool.get("cards", []):
        rid = str(row[0])
        if rid.startswith("tcg-") and row[4] >= 1:
            prices[rid[4:]] = int(round(row[4] * 100))
    for path in glob.glob(os.path.join(out_dir, "sets", "*.json")):
        if path.endswith("index.json"):
            continue
        st = json.load(open(path, encoding="utf-8"))
        for c in st.get("cards", []):
            pid, cents = str(c[0]), int(round(c[4] * 100))
            # The history has always followed the priciest printing (1st Edition), like the slab pool. The tycoon's
            # Unlimited price must never land in the same line, or the card seems to crash overnight.
            if pid in prices:
                if prices[pid] != cents:
                    mixed.add(pid)
            elif cents >= 100:
                prices[pid] = cents
    return prices, mixed


def load_old():
    """The history kept so far. None only when there truly is none yet (so we never re-seed by mistake)."""
    import urllib.error
    shards = {}
    for n in range(SHARDS):
        try:
            shards[n] = json.loads(fetch(RAW + f"{n}.json", timeout=30))
        except urllib.error.HTTPError as e:
            if e.code == 404 and n == 0:
                return None
            raise
    return shards


def seed(wanted):
    """Builds the first history from a dozen archived days"""
    days, table = [], {}
    work = tempfile.mkdtemp()
    today = datetime.date.today()
    for ago in SEED_DAYS_AGO:
        day = (today - datetime.timedelta(days=ago)).isoformat()
        try:
            blob = fetch(ARCHIVE.format(day), timeout=120)
        except Exception as e:
            print("no archive for", day, e)
            continue
        file = os.path.join(work, day + ".7z")
        open(file, "wb").write(blob)
        folder = os.path.join(work, day)
        subprocess.run(["7z", "x", "-y", f"-o{folder}", file, f"{day}/3/*", f"{day}/68/*"],
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        found = {}
        for prices_file in glob.glob(os.path.join(folder, day, "*", "*", "prices")):
            try:
                data = json.load(open(prices_file, encoding="utf-8"))
            except Exception:
                continue
            for p in data.get("results", []):
                pid = str(p.get("productId"))
                if pid not in wanted:
                    continue
                value = p.get("marketPrice") or 0   # real sales only
                if round(value, 2) in (999.99, 9999.99, 99999.99):
                    value = 0
                if value:
                    found[pid] = max(found.get(pid, 0), int(round(value * 100)))
        if not found:
            continue
        index = len(days)
        days.append(day)
        for pid, cents in found.items():
            table.setdefault(pid, [None] * index).append(cents)
        for pid in table:
            if len(table[pid]) < len(days):
                table[pid].append(None)
        print("seeded", day, len(found), "cards")
    return days, table


def main(out_dir):
    today = datetime.date.today().isoformat()
    now, mixed = todays_prices(out_dir)
    old = load_old()
    if old is None:
        print("No history yet: filling in the past six months from the archives")
        days, table = seed(set(now))
    else:
        days = old[0]["days"]
        table = {}
        for n in range(SHARDS):
            table.update(old[n]["p"])
        # on this one day the Unlimited price was saved for cards with a 1st Edition: leave that day empty for them
        if "2026-12-30" in days:
            at = days.index("2026-12-30")
            for pid in mixed:
                if len(table.get(pid, [])) > at:
                    table[pid][at] = None
    if not days or days[-1] != today:
        days.append(today)
        for pid in table:
            table[pid].append(now.get(pid))
        for pid, cents in now.items():
            if pid not in table:
                table[pid] = [None] * (len(days) - 1) + [cents]
    else:
        for pid, cents in now.items():
            table.setdefault(pid, [None] * len(days))
            table[pid][-1] = cents
    # trim to the newest days and drop cards with nothing recent
    if len(days) > KEEP_DAYS:
        cut = len(days) - KEEP_DAYS
        days = days[cut:]
        table = {k: v[cut:] for k, v in table.items()}
    table = {k: v for k, v in table.items() if any(x is not None for x in v[-30:])}
    os.makedirs(os.path.join(out_dir, "history"), exist_ok=True)
    shards = {n: {} for n in range(SHARDS)}
    for pid, series in table.items():
        shards[int(pid) % SHARDS][pid] = series
    for n in range(SHARDS):
        with open(os.path.join(out_dir, "history", f"{n}.json"), "w") as f:
            json.dump({"days": days, "p": shards[n]}, f, separators=(",", ":"))
    print(f"history: {len(table)} cards over {len(days)} days")


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except Exception as e:
        print("history failed:", e)
