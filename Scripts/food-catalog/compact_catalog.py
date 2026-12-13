#!/usr/bin/env python3
"""Rewrite a food catalog in the compact row layout (schema v3), and read either layout.

    python3 Scripts/food-catalog/compact_catalog.py <v2.sqlite> <v3.sqlite>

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
"""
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


def verify(source, target):
    """Every row of `target`, read back, against the same row of `source`; ids compared as values."""
    old, new = open_catalog(source), open_catalog(target)
    columns = [row[1] for row in old.execute("PRAGMA main.table_info(food)")]
    listed = ", ".join("upper(id)" if column == "id" else column for column in columns)
    query = f"SELECT {listed} FROM food ORDER BY food_id"
    count = 0
    after_rows = new.execute(query)
    for before in old.execute(query):
        after = after_rows.fetchone()
        if before != after:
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
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    source, target = sys.argv[1], sys.argv[2]
    building = target + ".building"
    try:
        compact(source, building)
        rows = verify(source, building)
        os.replace(building, target)
    finally:
        if os.path.exists(building):
            os.remove(building)
    print(f"{rows} rows, {os.path.getsize(source)} -> {os.path.getsize(target)} bytes")


if __name__ == "__main__":
    main()
