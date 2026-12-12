"""Checks that card pictures actually load. Prints how many work, so broken ones can be found.
Usage: python3 tools/check_images.py out/pool.json
"""
import json
import random
import sys
import urllib.request

HEADERS = {"User-Agent": "SlabRoller/1.0 (github.com/HollywoodDRMS/slab-roller)"}


def ok(url):
    try:
        req = urllib.request.Request(url, headers=HEADERS)
        with urllib.request.urlopen(req, timeout=20) as r:
            data = r.read(64)
            kind = r.headers.get("Content-Type", "")
            return r.status == 200 and ("image" in kind or data[:3] in (b"\xff\xd8\xff", b"\x89PN"))
    except Exception:
        return False


pool = json.load(open(sys.argv[1]))
random.seed(7)
sample = random.sample(pool["cards"], min(150, len(pool["cards"])))
small = sum(ok(c[5]) for c in sample)
large_fail = [c for c in sample if not ok(c[5].replace("_200w", "_in_1000x1000"))]
print(f"TCGplayer small pictures: {small}/{len(sample)} load")
print(f"TCGplayer big pictures: {len(sample) - len(large_fail)}/{len(sample)} load")
for c in large_fail[:5]:
    print("  big picture missing:", c[0], c[1])

classics = ["base1-44", "base1-46", "base1-63", "base1-58", "base1-35", "base2-51", "base3-53", "base3-33",
            "sv3pt5-151", "sv8-57", "sv8pt5-34", "sv3-223", "base1-10", "base1-6", "base1-1", "base2-11",
            "base1-15", "base3-4", "base1-2", "base3-5", "swsh11-186", "swsh7-218", "swsh7-215", "base1-4",
            "neo1-9", "neo4-107", "ex13-104", "ex8-107"]
bad = []
for cid in classics:
    set_id, num = cid.rsplit("-", 1)
    if not ok(f"https://images.pokemontcg.io/{set_id}/{num}_hires.png"):
        bad.append(cid)
print(f"Classic pictures (pokemontcg.io): {len(classics) - len(bad)}/{len(classics)} load; broken: {bad}")
backup = pool.get("catalogImages", {})
print(f"Classic backups that load: {sum(ok(u) for u in backup.values())}/{len(backup)}")
