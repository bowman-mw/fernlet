#!/usr/bin/env python3
"""Rewrite a food catalog in the compact row layout (schema v3), and read either layout.

    python3 Scripts/food-catalog/compact_catalog.py [--slim] <v2.sqlite> <v3.sqlite>

The generators keep writing the plain v2 layout; this is the last step for the two files whose size
matters: `FoodCatalog.sqlite` (bundled) and the branded catalog (Scripts/branded-catalog/). What changes:

  id               TEXT uuid -> INTEGER for `00000000-0000-5000-8000-<12 decimal digits>`, else 16-byte BLOB
  gtin_upc         TEXT      -> INTEGER for 14 digits; its index holds only the rows that have one
  normalized_name  TEXT      -> NULL when `plain_rule(name)` gives it back; its index is gone, the full-text
                               index answers the exact-name lookup
  micronutrients, tags, portions: empty JSON -> NULL

Every other column, every `food_id` and the whole full-text index are carried over untouched, so a
search matches and truncates exactly as before. `verify` reads the result back and compares every row
with the source; a mismatch fails the run and leaves no output.

The reader is `CompactCatalogRow` (FernletKit/Sources/FoodCatalog). `plain_rule`, the id rule and the
14-digit rule must agree with it.

`--slim` (the branded pack, from `BrandedFoods-v2.sqlite`) then stores the rows smaller still, and puts a
view named `food` in front that reads exactly as the compact table did, so the reader is the same and the
layout number stays 3:

  micronutrients   JSON text -> one whole number of hundredths per nutrient in `SLIM_NUTRIENTS`; the view
                               builds the JSON back. A row whose text does not fit exactly keeps its text.
  brand_source, category     -> a number into `brand` / `category`
  serving_unit, source, data_type, verification_policy_days, is_flagged, tags
                             -> one number into `shape`, a row per combination
  normalized_name, serving_description, portions, kept nutrient text
                             -> `food_extra`, which holds a row only for a food that has one of them

The view looks each of these up per column, not by joining, so a query that does not read a column (the
row count at open) does not pay for it.
"""
import json
import os
import re
import shutil
import sqlite3
import sys
import uuid

COMPACT_VERSION = 3
PLAIN_VERSION = 2
NUMBERED_ID_PREFIX = "00000000-0000-5000-8000-"
EMPTY_JSON = {"micronutrients": "{}", "tags": "[]", "portions": "[]"}

CREATE_FOOD = """
CREATE TABLE food_compact (
    food_id INTEGER PRIMARY KEY,
    id NOT NULL,
    name TEXT NOT NULL,
    normalized_name TEXT,
    brand_source TEXT,
    serving_size REAL NOT NULL,
    serving_unit TEXT NOT NULL,
    protein INTEGER NOT NULL,
    carbs INTEGER NOT NULL,
    fat INTEGER NOT NULL,
    category TEXT NOT NULL,
    source TEXT NOT NULL,
    data_type TEXT NOT NULL,
    serving_description TEXT,
    verification_policy_days INTEGER NOT NULL,
    is_flagged INTEGER NOT NULL,
    micronutrients TEXT,
    tags TEXT,
    portions TEXT,
    gtin_upc
)"""
INDEXES = ("CREATE INDEX idx_food_id ON food(id)",
           "CREATE INDEX idx_food_gtin_upc ON food(gtin_upc) WHERE gtin_upc IS NOT NULL")


# The pack's nutrients, in the order the branded generator writes them: (JSON key, column).
SLIM_NUTRIENTS = (("fiber", "fiber"), ("sugar", "sugar"), ("saturatedFat", "saturated_fat"),
                  ("cholesterol", "cholesterol"), ("sodium", "sodium"), ("calcium", "calcium"), ("iron", "iron"))
SLIM_SCALE = 100
SHAPE_COLUMNS = ("serving_unit", "source", "data_type", "verification_policy_days", "is_flagged", "tags")
EXTRA_COLUMNS = ("normalized_name", "serving_description", "micronutrients", "portions")

CREATE_SLIM = f"""
CREATE TABLE brand (brand_id INTEGER PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE category (category_id INTEGER PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE shape (shape_id INTEGER PRIMARY KEY, serving_unit TEXT NOT NULL, source TEXT NOT NULL,
    data_type TEXT NOT NULL, verification_policy_days INTEGER NOT NULL, is_flagged INTEGER NOT NULL, tags TEXT);
CREATE TABLE food_extra (food_id INTEGER PRIMARY KEY, normalized_name TEXT, serving_description TEXT,
    micronutrients TEXT, portions TEXT);
CREATE TABLE food_row (food_id INTEGER PRIMARY KEY, id NOT NULL, name TEXT NOT NULL, brand_id INTEGER,
    serving_size REAL NOT NULL, protein INTEGER NOT NULL, carbs INTEGER NOT NULL, fat INTEGER NOT NULL,
    category_id INTEGER NOT NULL, shape_id INTEGER NOT NULL,
    {", ".join(column + " INTEGER" for _, column in SLIM_NUTRIENTS)}, gtin_upc);
"""


def slim_view():
    """`food` as the compact table read, column for column, over the slim tables."""
    def shape(column):
        return f"(SELECT {column} FROM shape WHERE shape_id = r.shape_id) AS {column}"

    def extra(column):
        return f"(SELECT {column} FROM food_extra WHERE food_id = r.food_id)"
    # json_patch drops the keys whose value is NULL, so a nutrient a food lacks is left out, as it was.
    pairs = ", ".join(f"'{key}', r.{column} / {SLIM_SCALE}.0" for key, column in SLIM_NUTRIENTS)
    nutrients = f"coalesce({extra('micronutrients')}, nullif(json_patch('{{}}', json_object({pairs})), '{{}}'))"
    return f"""
    CREATE VIEW food AS SELECT r.food_id AS food_id, r.id AS id, r.name AS name,
        {extra('normalized_name')} AS normalized_name,
        (SELECT name FROM brand WHERE brand_id = r.brand_id) AS brand_source,
        r.serving_size AS serving_size, {shape('serving_unit')},
        r.protein AS protein, r.carbs AS carbs, r.fat AS fat,
        (SELECT name FROM category WHERE category_id = r.category_id) AS category,
        {shape('source')}, {shape('data_type')},
        {extra('serving_description')} AS serving_description,
        {shape('verification_policy_days')}, {shape('is_flagged')},
        {nutrients} AS micronutrients,
        {shape('tags')}, {extra('portions')} AS portions, r.gtin_upc AS gtin_upc
    FROM food_row r"""


def slim_nutrients(text):
    """The nutrient columns for a row's JSON text, or None when they cannot give it back exactly."""
    if text is None:
        return [None] * len(SLIM_NUTRIENTS)
    values = json.loads(text)
    if not isinstance(values, dict) or any(key not in dict(SLIM_NUTRIENTS) for key in values):
        return None
    columns = []
    for key, _ in SLIM_NUTRIENTS:
        value = values.get(key)
        if key not in values:
            columns.append(None)
        elif isinstance(value, (int, float)) and not isinstance(value, bool) and value >= 0 \
                and round(value * SLIM_SCALE) / float(SLIM_SCALE) == value:
            columns.append(round(value * SLIM_SCALE))
        else:
            return None
    return columns


def numbered(con, table, values):
    """Gives each of `values` (most used first) a row in `table`; returns value -> its number."""
    names = [row[1] for row in con.execute(f"PRAGMA table_info({table})")][1:]
    con.executemany(f"INSERT INTO {table} ({', '.join(names)}) VALUES ({', '.join('?' * len(names))})", values)
    return {tuple(row[1:]): row[0] for row in con.execute(f"SELECT * FROM {table}")}


def slim(path):
    """Rewrites the compact file at `path` as slim rows behind the `food` view."""
    con = sqlite3.connect(path, isolation_level=None)
    con.execute("BEGIN")
    for statement in CREATE_SLIM.split(";"):
        con.execute(statement)
    by_use = "GROUP BY {0} ORDER BY count(*) DESC, {0}"
    brands = numbered(con, "brand", con.execute(
        "SELECT brand_source FROM food WHERE brand_source IS NOT NULL " + by_use.format("brand_source")).fetchall())
    categories = numbered(con, "category", con.execute("SELECT category FROM food " + by_use.format("category")).fetchall())
    shapes = numbered(con, "shape", con.execute(
        f"SELECT {', '.join(SHAPE_COLUMNS)} FROM food GROUP BY {', '.join(SHAPE_COLUMNS)} ORDER BY count(*) DESC").fetchall())
    rows, extras = [], []
    for row in con.execute(
            "SELECT food_id, id, name, brand_source, serving_size, protein, carbs, fat, category, gtin_upc, "
            f"{', '.join(SHAPE_COLUMNS)}, {', '.join(EXTRA_COLUMNS)} FROM food ORDER BY food_id"):
        food_id, ident, name, brand, size, protein, carbs, fat, category, gtin = row[:10]
        normalized, description, nutrient_text, portions = row[16:]
        nutrients = slim_nutrients(nutrient_text)
        kept_text = nutrient_text if nutrients is None else None
        rows.append((food_id, ident, name, brands.get((brand,)), size, protein, carbs, fat, categories[(category,)],
                     shapes[row[10:16]], *(nutrients or [None] * len(SLIM_NUTRIENTS)), gtin))
        if (normalized, description, kept_text, portions) != (None, None, None, None):
            extras.append((food_id, normalized, description, kept_text, portions))
    con.executemany(f"INSERT INTO food_row VALUES ({', '.join('?' * len(rows[0]))})", rows)
    con.executemany("INSERT INTO food_extra VALUES (?, ?, ?, ?, ?)", extras)
    con.execute("DROP TABLE food")
    con.execute("CREATE INDEX idx_food_id ON food_row(id)")
    con.execute("CREATE INDEX idx_food_gtin_upc ON food_row(gtin_upc) WHERE gtin_upc IS NOT NULL")
    con.execute(slim_view())
    con.execute("COMMIT")
    con.execute("VACUUM")
    con.close()


def plain_rule(name):
    """The normalized form of a name in plain ASCII: lower case, every run of anything else one space."""
    return re.sub(r"[^a-z0-9]+", " ", name.lower()).strip(" ")


def compact_id(text):
    tail = text[len(NUMBERED_ID_PREFIX):]
    if text.startswith(NUMBERED_ID_PREFIX) and tail.isascii() and tail.isdigit():
        return int(tail)
    return uuid.UUID(text).bytes


def compact_name(name, normalized):
    return None if name.isascii() and plain_rule(name) == normalized else normalized


def compact_gtin(code):
    return int(code) if code and len(code) == 14 and code.isascii() and code.isdigit() else code


def read_id(value):
    """The id in upper case, however it is stored (the app compares ids as values, never as text)."""
    if isinstance(value, int):
        return f"{NUMBERED_ID_PREFIX}{value:012d}"
    if isinstance(value, bytes):
        return str(uuid.UUID(bytes=value)).upper()
    return value


def read_gtin(value):
    return f"{value:014d}" if isinstance(value, int) else value


def open_catalog(path):
    """A read-only connection whose `food` reads as the plain v2 layout, whichever layout the file has.

    For a compact file a temporary view named `food` stands in front of the table, so a script's
    queries need not know the layout. Ids read back in upper case.
    """
    con = sqlite3.connect(f"file:{path}?mode=ro", uri=True)
    if con.execute("PRAGMA user_version").fetchone()[0] != COMPACT_VERSION:
        return con
    con.create_function("read_id", 1, read_id, deterministic=True)
    con.create_function("read_gtin", 1, read_gtin, deterministic=True)
    con.create_function("plain_rule", 1, plain_rule, deterministic=True)
    reading = {"id": "read_id(id)", "gtin_upc": "read_gtin(gtin_upc)",
               "normalized_name": "coalesce(normalized_name, plain_rule(name))"}
    reading.update({column: f"coalesce({column}, '{empty}')" for column, empty in EMPTY_JSON.items()})
    columns = [row[1] for row in con.execute("PRAGMA main.table_info(food)")]
    listed = ", ".join(f"{reading.get(column, column)} AS {column}" for column in columns)
    con.execute(f"CREATE TEMP VIEW food AS SELECT {listed} FROM main.food")
    return con


def compact(source, target):
    con = sqlite3.connect(source)
    version = con.execute("PRAGMA user_version").fetchone()[0]
    con.close()
    if version != PLAIN_VERSION:
        raise SystemExit(f"{source} has layout {version}, not {PLAIN_VERSION}: nothing to do")
    shutil.copyfile(source, target)
    con = sqlite3.connect(target, isolation_level=None)
    con.create_function("compact_id", 1, compact_id)
    con.create_function("compact_name", 2, compact_name)
    con.create_function("compact_gtin", 1, compact_gtin)
    writing = {"id": "compact_id(id)", "normalized_name": "compact_name(name, normalized_name)",
               "gtin_upc": "compact_gtin(gtin_upc)"}
    writing.update({column: f"nullif({column}, '{empty}')" for column, empty in EMPTY_JSON.items()})
    columns = [row[1] for row in con.execute("PRAGMA table_info(food)")]
    con.execute("BEGIN")
    con.execute(CREATE_FOOD)
    con.execute(f"INSERT INTO food_compact ({', '.join(columns)}) "
                f"SELECT {', '.join(writing.get(c, c) for c in columns)} FROM food ORDER BY food_id")
    con.execute("DROP TABLE food")
    con.execute("ALTER TABLE food_compact RENAME TO food")
    for statement in INDEXES:
        con.execute(statement)
    con.execute("COMMIT")
    con.execute(f"PRAGMA user_version = {COMPACT_VERSION}")
    con.execute("VACUUM")
    con.close()


def same_but_nutrient_text(before, after, index):
    """Whether two rows are equal once their nutrient JSON is read as numbers."""
    rest = before[:index] + before[index + 1:] == after[:index] + after[index + 1:]
    return rest and json.loads(before[index]) == json.loads(after[index])


def verify(source, target):
    """Every row of `target`, read back, against the same row of `source`; ids compared as values."""
    old, new = open_catalog(source), open_catalog(target)
    columns = [row[1] for row in old.execute("PRAGMA main.table_info(food)")]
    listed = ", ".join("upper(id)" if column == "id" else column for column in columns)
    query = f"SELECT {listed} FROM food ORDER BY food_id"
    nutrients = columns.index("micronutrients")
    count = 0
    after_rows = new.execute(query)
    for before in old.execute(query):
        after = after_rows.fetchone()
        # A slim file builds this one text back from numbers, so it is compared as what it says.
        if before != after and not (after and same_but_nutrient_text(before, after, nutrients)):
            raise SystemExit(f"row {before[0]} differs:\n  {before}\n  {after}")
        count += 1
    if after_rows.fetchone() is not None:
        raise SystemExit("the compact file has rows the source does not")
    for table in ("food_fts_data", "food_fts_idx", "food_fts_config"):
        read = f"SELECT * FROM {table}"
        if old.execute(read).fetchall() != new.execute(read).fetchall():
            raise SystemExit(f"the full-text index changed ({table})")
    if new.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
        raise SystemExit("the compact file fails SQLite's integrity check")
    return count


def main():
    arguments = [argument for argument in sys.argv[1:] if argument != "--slim"]
    if len(arguments) != 2:
        raise SystemExit(__doc__)
    source, target = arguments
    building = target + ".building"
    try:
        compact(source, building)
        if "--slim" in sys.argv[1:]:
            slim(building)
        rows = verify(source, building)
        os.replace(building, target)
    finally:
        if os.path.exists(building):
            os.remove(building)
    print(f"{rows} rows, {os.path.getsize(source)} -> {os.path.getsize(target)} bytes")


if __name__ == "__main__":
    main()
