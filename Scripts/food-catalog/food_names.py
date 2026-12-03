#!/usr/bin/env python3
"""Build FernletKit/Sources/FoodCatalog/Resources/FoodNames-<code>.sqlite from FoodDataSource/FoodNames-<code>.json.

The app draws a built-in food in its language through this file (FoodCatalog's FoodNames); the food's identity
stays its English catalog name. The JSON is the source: {"language", "regions": ["mx"], "names": {English name:
[base name, {"mx": name}?]}}, the names translated ahead of time and reviewed (owner, 2026-12-02). Spain's
Spanish is the base of `es`; Mexico holds only the names that differ.

Checks, or nothing is written: every English name is a name the catalog ships (the base's generic rows, the
layers, the supplement and the restored drinks); every one of those has a name; the numbers and percentages in
a name are the ones in its English name; no marker of the translation's own agreement notation is left.
No network. Usage (from the repo root): python3 -I Scripts/food-catalog/food_names.py es
"""
import json
import os
import re
import sqlite3
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generic_layers as layers  # noqa: E402

MAX_NAMES = 60_000
LAYER_FILES = ("FoodCatalogSurvey", "FoodCatalogCNF", "FoodCatalogRegional")


def shipped_names():
    names = set()
    con = sqlite3.connect(f"file:{layers.BASE}?mode=ro", uri=True)
    names.update(n for (n,) in con.execute("select name from food where data_type in ('srLegacy', 'survey', 'restaurant')"))
    for layer in LAYER_FILES:
        path = os.path.join(layers.RESOURCES, layer + ".sqlite")
        if os.path.exists(path):
            names.update(n for (n,) in sqlite3.connect(f"file:{path}?mode=ro", uri=True).execute("select name from food"))
    names.update(i["name"] for i in json.load(open(os.path.join(layers.RESOURCES, "FoodCatalogSupplement.json"), encoding="utf-8")))
    alcohol = json.load(open(os.path.join(layers.RESOURCES, "FoodCatalogAlcohol.json"), encoding="utf-8"))
    for value in alcohol.values():
        if isinstance(value, list):
            names.update(v["name"] for v in value if isinstance(v, dict) and "name" in v and "category" in v)
    return names


def numbers(text):
    return sorted(re.findall(r"\d+", text))


def main():
    code = sys.argv[1]
    if not re.fullmatch(r"[a-z]{2}", code):
        sys.exit("a two-letter language code")
    source = json.load(open(os.path.join(layers.REPO, f"FoodDataSource/FoodNames-{code}.json"), encoding="utf-8"))
    regions, names = source["regions"], source["names"]
    if any(not re.fullmatch(r"[a-z]{2}", r) for r in regions) or len(names) > MAX_NAMES:
        sys.exit("regions are two letters, and the list is bounded")
    shipped = shipped_names()
    missing, extra = sorted(shipped - set(names)), sorted(set(names) - shipped)
    if missing or extra:
        sys.exit(f"{len(missing)} shipped names untranslated (first: {missing[:3]}); {len(extra)} not shipped (first: {extra[:3]})")
    rows = []
    for english in sorted(names):
        base, own = names[english][0], names[english][1] if len(names[english]) > 1 else {}
        for text in [base, *own.values()]:
            if not text.strip() or "[" in text or numbers(text) != numbers(english):
                sys.exit(f"{english!r} reads {text!r}")
        rows.append((english, base, *[own.get(r) if own.get(r) != base else None for r in regions]))
    path = os.path.join(layers.RESOURCES, f"FoodNames-{code}.sqlite")
    if os.path.exists(path):
        os.remove(path)
    con = sqlite3.connect(path, isolation_level=None)
    con.execute("PRAGMA page_size = 4096")
    columns = "".join(f", {r} TEXT" for r in regions)
    con.execute(f"CREATE TABLE food_name (en TEXT PRIMARY KEY, base TEXT NOT NULL{columns}) WITHOUT ROWID")
    con.execute("BEGIN")
    con.executemany(f"INSERT INTO food_name VALUES ({', '.join('?' * (2 + len(regions)))})", rows)
    con.execute("COMMIT")
    con.execute("VACUUM")
    con.close()
    print(f"{len(rows)} names, {os.path.getsize(path)} bytes, sha256 {layers.sha256(path)}")


if __name__ == "__main__":
    main()
