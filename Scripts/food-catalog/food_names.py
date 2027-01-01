#!/usr/bin/env python3
"""Build FernletKit/Sources/FoodCatalog/Resources/FoodNames.sqlite from every FoodDataSource/FoodNames-<code>.json.

The app draws a built-in food in its language through this file (FoodCatalog's FoodNames); the food's identity
stays its English catalog name. Each JSON is one language's source: {"language", "regions": ["mx"], "names":
{English name: [base name, {"mx": name}?]}}, the names translated ahead of time and reviewed (owner, 2026-12-02).
Spain's Spanish is the base of `es`; Mexico holds only the names that differ.

One file holds every language (owner, 2027-01-01: six files of 12.1 MB became one of about 1.7 MB). The layout,
which FoodNames.swift reads:

  name_index(k, ord)   k = FNV-1a 64 of the English name's UTF-8 bytes, as a signed integer; ord = the name's
                       place in the English names sorted by code point. Shared by every language.
  language(code, slot, block_size, regions)   regions = the country columns in order, comma separated.
  block(id, data)      id = slot * BLOCK_SPAN + the first ord of the block. data = raw DEFLATE (RFC 1951, no
                       zlib header) of the block's lines joined by "\n"; a line is the base name and each
                       region's own name joined by U+001F, a field left empty where there is none.
  PRAGMA user_version = LAYOUT.

Sorted by English name, neighbours are alike, which is what makes a block pack small. A name a language has no
translation for is an empty line and is drawn in English; only the counts in UNTRANSLATED may be missing.

Checks, or nothing is written: every English name is a name the catalog ships (the base's generic rows, the
layers, the supplement and the restored drinks); every one of those has a name; the numbers and percentages in
a name are the ones in its English name; no marker of the translation's own agreement notation is left; no two
English names share a key; every name reads back from the written file.
No network. Usage (from the repo root): python3 -I Scripts/food-catalog/food_names.py
"""
import glob
import json
import os
import re
import sqlite3
import sys
import zlib

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generic_layers as layers  # noqa: E402

MAX_NAMES = 60_000
MAX_LANGUAGES = 32
LAYER_FILES = ("FoodCatalogSurvey", "FoodCatalogCNF", "FoodCatalogRegional")
LAYOUT = 1
BLOCK_SIZE = 128
BLOCK_SPAN = 1_000_000
FIELD, LINE = "\x1f", "\n"
# Shipped names a language may still lack, drawn in English until they are translated: Vietnam's 109 dishes
# merged beside French and German on 2026-12-31. The count is exact, so a new gap is refused.
UNTRANSLATED = {"fr": 109, "de": 109}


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


def key(name):
    """FNV-1a 64 of the UTF-8 bytes, as SQLite's signed integer. FoodNames.key(for:) is the same sum."""
    value = 0xCBF29CE484222325
    for byte in name.encode("utf-8"):
        value = ((value ^ byte) * 0x100000001B3) & 0xFFFFFFFFFFFFFFFF
    return value - (1 << 64) if value >= (1 << 63) else value


def language_lines(code, shipped, ordered):
    """One line per shipped name, in order, for a language; exits on a name that fails a check."""
    source = json.load(open(os.path.join(layers.REPO, f"FoodDataSource/FoodNames-{code}.json"), encoding="utf-8"))
    regions, names = source["regions"], source["names"]
    if any(not re.fullmatch(r"[a-z]{2}", r) for r in regions) or len(names) > MAX_NAMES:
        sys.exit(f"{code}: regions are two letters, and the list is bounded")
    missing, extra = sorted(shipped - set(names)), sorted(set(names) - shipped)
    if len(missing) != UNTRANSLATED.get(code, 0) or extra:
        sys.exit(f"{code}: {len(missing)} shipped names untranslated (first: {missing[:3]}); {len(extra)} not shipped (first: {extra[:3]})")
    lines = []
    for english in ordered:
        if english not in names:
            lines.append("")
            continue
        base, own = names[english][0], names[english][1] if len(names[english]) > 1 else {}
        for text in [base, *own.values()]:
            if not text.strip() or "[" in text or FIELD in text or LINE in text or numbers(text) != numbers(english):
                sys.exit(f"{code}: {english!r} reads {text!r}")
        fields = [base, *[own[r] if own.get(r, base) != base else "" for r in regions]]
        lines.append(FIELD.join(fields).rstrip(FIELD))
    return regions, lines, len(missing)


def deflate(data):
    packer = zlib.compressobj(9, zlib.DEFLATED, -15)
    return packer.compress(data) + packer.flush()


def write(path, ordered, languages):
    if os.path.exists(path):
        os.remove(path)
    con = sqlite3.connect(path, isolation_level=None)
    con.execute("PRAGMA page_size = 8192")
    con.execute("CREATE TABLE name_index (k INTEGER PRIMARY KEY, ord INTEGER NOT NULL) WITHOUT ROWID")
    con.execute("CREATE TABLE language (code TEXT PRIMARY KEY, slot INTEGER NOT NULL, block_size INTEGER NOT NULL, regions TEXT NOT NULL) WITHOUT ROWID")
    con.execute("CREATE TABLE block (id INTEGER PRIMARY KEY, data BLOB NOT NULL)")
    con.execute("BEGIN")
    con.executemany("INSERT INTO name_index VALUES (?, ?)", [(key(n), i) for i, n in enumerate(ordered)])
    for slot, (code, (regions, lines, _)) in enumerate(languages.items()):
        con.execute("INSERT INTO language VALUES (?, ?, ?, ?)", (code, slot, BLOCK_SIZE, ",".join(regions)))
        for first in range(0, len(lines), BLOCK_SIZE):
            data = deflate(LINE.join(lines[first:first + BLOCK_SIZE]).encode("utf-8"))
            con.execute("INSERT INTO block VALUES (?, ?)", (slot * BLOCK_SPAN + first, data))
    con.execute("COMMIT")
    con.execute(f"PRAGMA user_version = {LAYOUT}")
    con.execute("VACUUM")
    con.close()


def read_back(path, ordered, languages):
    """Every line of every language, read the way the app reads it."""
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    for code, (_, lines, _) in languages.items():
        slot, size = con.execute("select slot, block_size from language where code = ?", (code,)).fetchone()
        blocks = {}
        for english, line in zip(ordered, lines):
            (place,) = con.execute("select ord from name_index where k = ?", (key(english),)).fetchone()
            first = place - place % size
            if first not in blocks:
                (data,) = con.execute("select data from block where id = ?", (slot * BLOCK_SPAN + first,)).fetchone()
                blocks[first] = zlib.decompress(data, -15).decode("utf-8").split(LINE)
            if blocks[first][place % size] != line:
                sys.exit(f"{code}: {english!r} does not read back")


def main():
    codes = sorted(re.fullmatch(r"FoodNames-([a-z]{2})\.json", os.path.basename(p)).group(1)
                   for p in glob.glob(os.path.join(layers.REPO, "FoodDataSource/FoodNames-??.json")))
    if not codes or len(codes) > MAX_LANGUAGES:
        sys.exit("between one and 32 languages")
    shipped = shipped_names()
    ordered = sorted(shipped)
    if len(ordered) >= BLOCK_SPAN or len({key(n) for n in ordered}) != len(ordered):
        sys.exit("two English names share a key, or the list is too long for a block id")
    languages = {code: language_lines(code, shipped, ordered) for code in codes}
    path = os.path.join(layers.RESOURCES, "FoodNames.sqlite")
    write(path, ordered, languages)
    read_back(path, ordered, languages)
    for code, (_, _, missing) in languages.items():
        print(f"{code}: {len(ordered) - missing} names" + (f", {missing} drawn in English" if missing else ""))
    print(f"{len(ordered)} foods, {os.path.getsize(path)} bytes, sha256 {layers.sha256(path)}")


if __name__ == "__main__":
    main()
