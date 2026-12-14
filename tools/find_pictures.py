"""One-off: looks through TCGdex (an open card database made for apps) for pictures of the
famous promos that TCGplayer and the Pokémon TCG API don't have. Prints what it finds.
Run: python3 tools/find_pictures.py
"""
import json
import time
import urllib.parse
import urllib.request

API = "https://api.tcgdex.net/v2"

# Japanese / Korean / Chinese / English card names to look for
LOOK = {
    "ja": ["イラストレーター", "トレーナー", "ガルーラ", "ゼニガメ", "ヒトカゲ", "フシギダネ", "コイキング", "ブラッキー",
           "エーフィ", "リザードン", "ピカチュウ", "ミズゴロウ", "ヤミラミ", "パンプジン", "アルセウス", "サンダー",
           "ミュウ", "ルギア", "ゲンガー", "レックウザ", "ミミッキュ", "キモリ", "サカキ", "ゼクロム", "レシラム"],
    "en": ["Illustrator", "Trainer", "Budew", "Tropical"],
}
OLD_OR_PROMO = ("promo", "p-", "プロモ", "pmcg", "neo", "vs", "web", "play", "l-p", "corocoro", "trophy", "コロコロ",
                "拡張", "base", "expansion", "trainer", "ジム", "gym", "vending", "topsun", "special")


def get(url):
    req = urllib.request.Request(url, headers={"User-Agent": "slab-roller (github.com/HollywoodDRMS/slab-roller)"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode("utf-8"))


def main():
    for lang, names in LOOK.items():
        try:
            sets = get(f"{API}/{lang}/sets")
        except Exception as e:
            print(f"{lang}: can't list sets ({e})")
            continue
        print(f"{lang}: {len(sets)} sets")
        promo_sets = [s for s in sets if any(w in (s.get("name", "") + " " + s.get("id", "")).lower() for w in OLD_OR_PROMO)]
        print(f"{lang}: promo/old sets: {[(s['id'], s.get('name')) for s in promo_sets]}")
        for s in promo_sets:
            try:
                full = get(f"{API}/{lang}/sets/{urllib.parse.quote(s['id'])}")
            except Exception as e:
                print(f"  {s['id']}: failed ({e})")
                continue
            time.sleep(0.2)
            for c in full.get("cards", []):
                if any(n.lower() in c.get("name", "").lower() for n in names):
                    print(f"  {lang} | {s['id']} {s.get('name')} | {c.get('localId')} {c.get('name')} | {c.get('image')}")


if __name__ == "__main__":
    main()
