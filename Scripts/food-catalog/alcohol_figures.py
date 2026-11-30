#!/usr/bin/env python3
"""Generate FernletKit/Sources/FoodCatalog/Resources/FoodCatalogAlcohol.json: the alcohol grams of the
bundled catalog's drinks, and the spirits the catalog builds left out.

Fernlet counted a food's calories from protein, carbohydrate and fat alone (4/4/9), so alcohol, about
7 kcal per gram and in none of the three, counted as nothing: table wine showed 12 kcal per 100 g
where USDA publishes 83, and vodka 0 where it publishes 231 (owner's decision 2026-11-30: alcohol
grams ride beside the three and count at 7 kcal per gram). None of the committed catalog files keeps an
alcohol figure, and the base file is never regenerated for a data fix, so the figures ship BESIDE the
files in one small JSON that `BundledAlcohol` applies as each row is read:

  * `alcoholGrams`: catalog id -> whole grams of alcohol in the row's stored serving, for every row
    of the base catalog's generic foods, the zero-energy supplement and the two generic layers whose
    source states at least half a gram per 100 g (USDA nutrient 1018 "Alcohol, ethyl"; Health Canada
    nutrient 221). Whole grams, rounded half up, as the catalog stores its protein, carbohydrate and
    fat. A row that rounds to 0 (non-alcoholic beer at 0.3 g) has no entry.
  * `restored`: the foods whose protein, carbohydrate and fat are all zero while their energy is
    not. `sr_zero_energy_supplement.py` and `generic_layers.py` left them out because a 0/0/0 row
    would have claimed vodka is free; with the alcohol term they are ordinary rows. Six SR Legacy
    spirits, eleven FNDDS drinks (Vodka, Gin, Rum, Whiskey, ...) and the Canadian layer's two, each in
    the shape its own catalog file would have stored it, ids and provenance included. The FNDDS and
    Canadian names are cross-checked against the lists the layer manifest recorded when it dropped them.

By rule, never by hand: every figure is read from the manifest-pinned archives, which are verified
(byte size and SHA-256) before they are opened and are streamed, never extracted. Branded rows are
not covered: USDA's branded records state no alcohol figure.

Usage (from the repository root):
    python3 Scripts/food-catalog/alcohol_figures.py \
        --fdc /path/to/FoodData_Central_csv_2026-04-30.zip --cnf /path/to/cnf_fcen_all-files-data_2026.zip
Add `--check` to compare against the committed file instead of writing it.
"""

import argparse
import csv
import io
import json
import os
import sqlite3
import sys
import zipfile

import generic_layers as layers

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RESOURCES = os.path.join(ROOT, "FernletKit", "Sources", "FoodCatalog", "Resources")
OUTPUT = os.path.join(RESOURCES, "FoodCatalogAlcohol.json")
SOURCE_MANIFEST = os.path.join(ROOT, "FoodDataSource", "FoodCatalogSourceManifest.json")
LAYER_MANIFEST = os.path.join(ROOT, "FoodDataSource", "FoodCatalogLayerManifest.json")

FDC_ALCOHOL = "1018"        # "Alcohol, ethyl", grams
CNF_ALCOHOL = "221"         # "Alcohol", grams
FDC_TYPES = {"sr_legacy_food": "srLegacy", "survey_fndds_food": "survey", "foundation_food": "foundation"}
FDC_MEMBER_PREFIX = "FoodData_Central_csv_2026-04-30/"
FDC_NUTRIENT_IDS = (
    {FDC_ALCOHOL} | set(layers.FDC_MACROS.values()) | set(layers.FDC_OMEGA3)
    | {i for _, ids in layers.FDC_MICRONUTRIENTS for i in ids}
)
# Bounds (the pinned release has 27,195,013 nutrient records and 13,694 foods of the three types).
MAX_NUTRIENT_RECORDS = 30_000_000
MAX_FOODS = 20_000
MAX_ENTRIES = 1_000         # the shipped table has 154; a table near this is a different kind of data
MAX_RESTORED = 64           # BundledAlcohol.maximumRestoredRows
EXPECTED_RESTORED = {"srLegacy": 6, "survey": 11, "cnf": 2}


def fdc_rows(archive, member):
    with archive.open(FDC_MEMBER_PREFIX + member) as handle:
        yield from csv.DictReader(io.TextIOWrapper(handle, encoding="utf-8-sig", newline=""))


def read_fdc(path):
    """The three generic data types' foods: name, category id, the nutrient amounts this script reads,
    and (for the foods `wanted_portions` names later) their portions."""
    with zipfile.ZipFile(path) as archive:
        foods = {}
        for record in fdc_rows(archive, "food.csv"):
            if record["data_type"] in FDC_TYPES:
                foods[record["fdc_id"]] = {"type": FDC_TYPES[record["data_type"]], "name": record["description"],
                                           "category": record["food_category_id"], "values": {}, "portions": []}
        if len(foods) > MAX_FOODS:
            sys.exit(f"{len(foods)} generic FDC foods, over the {MAX_FOODS} bound")
        seen = 0
        for record in fdc_rows(archive, "food_nutrient.csv"):
            seen += 1
            if seen > MAX_NUTRIENT_RECORDS:
                sys.exit(f"food_nutrient.csv has more than {MAX_NUTRIENT_RECORDS} records")
            if record["nutrient_id"] in FDC_NUTRIENT_IDS and record["fdc_id"] in foods:
                foods[record["fdc_id"]]["values"][record["nutrient_id"]] = record["amount"]
        for record in fdc_rows(archive, "food_portion.csv"):
            if record["fdc_id"] in foods:
                foods[record["fdc_id"]]["portions"].append(record)
        sr_groups = {r["id"]: r["description"] for r in fdc_rows(archive, "food_category.csv")}
        wweia = {r["wweia_food_category"]: r["wweia_food_category_description"]
                 for r in fdc_rows(archive, "wweia_food_category.csv")}
    return foods, sr_groups, wweia


def shipped_rows(resource):
    con = sqlite3.connect(f"file:{os.path.join(RESOURCES, resource)}?mode=ro", uri=True)
    return {row[0]: row[1:] for row in con.execute("select id, name, serving_size, serving_unit, data_type from food")}


def whole_grams(text):
    return layers.half_up(text) if text not in (None, "") else 0


def alcohol_table(fdc, cnf_values, base, supplement_ids, survey, cnf_layer):
    """id -> whole grams for every shipped generic row that rounds to at least 1 g per stored serving."""
    table = {}

    def add(row_id, row, grams):
        if grams < 1:
            return
        name, size, unit, _ = row
        if size != 100 or unit != "g":
            sys.exit(f"{name}: stored per {size} {unit}; the alcohol figures are per 100 g")
        table[row_id] = grams

    for rows in (base, survey):
        for row_id, row in rows.items():
            if not row_id.startswith(layers.FDC_ID_PREFIX) or row[3] in ("branded", "restaurant"):
                continue
            food = fdc.get(str(int(row_id.rsplit("-", 1)[1])))
            if food:
                add(row_id, row, whole_grams(food["values"].get(FDC_ALCOHOL)))
    for fdc_id in supplement_ids:
        food = fdc.get(str(fdc_id))
        if food and whole_grams(food["values"].get(FDC_ALCOHOL)) >= 1:
            sys.exit(f"supplement row {fdc_id} carries alcohol; it is no zero-energy food")
    for row_id, row in cnf_layer.items():
        code = str(int(row_id.rsplit("-", 1)[1]))
        add(row_id, row, whole_grams(cnf_values.get(code, {}).get(CNF_ALCOHOL)))
    if len(table) > MAX_ENTRIES:
        sys.exit(f"{len(table)} alcohol entries, over the {MAX_ENTRIES} bound")
    return dict(sorted(table.items()))


def restored_row(row_id, name, brand, category, source, data_type, values, mapping, omega3, macros, alcohol_id,
                 tags, portions, keeps_zero_micros):
    micros = layers.micronutrients(values, mapping, omega3)
    if not keeps_zero_micros:           # the base's SR rows state only the nutrients that are present
        micros = {key: value for key, value in micros.items() if value}
    return {
        "id": row_id, "name": name, "brandSource": brand, "servingSize": 100, "servingUnit": "g",
        "protein": layers.half_up(values.get(macros["protein"])), "carbs": layers.half_up(values.get(macros["carbs"])),
        "fat": layers.half_up(values.get(macros["fat"])), "alcohol": whole_grams(values.get(alcohol_id)),
        "category": category, "source": source, "dataType": data_type,
        "micronutrients": micros, "tags": tags, "portions": portions,
    }


def sr_portions(records):
    portions = []
    for record in sorted(records, key=lambda r: int(r["seq_num"] or 0)):
        grams, unit = float(record["gram_weight"] or 0), record["modifier"].strip()
        if grams > 0 and unit:
            portions.append({"amount": layers.number(record["amount"] or "1"), "description": unit,
                             "gramWeight": layers.number(repr(grams)), "unit": unit})
    return portions


def survey_portions(records):
    portions = []
    for record in sorted(records, key=lambda r: int(r["seq_num"] or 0)):
        parsed = layers.portion(record["portion_description"] or "", float(record["gram_weight"] or 0))
        if parsed and parsed not in portions:
            portions.append(parsed)
    return portions


def restored_fdc(fdc, sr_groups, wweia, shipped_ids, sr_tags, recorded_survey_names):
    rows = []
    for fdc_id, food in sorted(fdc.items(), key=lambda kv: int(kv[0])):
        row_id = layers.FDC_ID_PREFIX + "%012d" % int(fdc_id)
        if not layers.is_free_alcohol(food["values"], layers.FDC_MACROS) or row_id in shipped_ids:
            continue
        if food["type"] == "srLegacy":
            group = sr_groups[food["category"]]
            rows.append(restored_row(row_id, food["name"], f"USDA FDC {fdc_id}", group, "usda", "srLegacy",
                                     food["values"], layers.FDC_MICRONUTRIENTS, layers.FDC_OMEGA3, layers.FDC_MACROS,
                                     FDC_ALCOHOL, sr_tags[group.lower()], sr_portions(food["portions"]), False))
        elif food["type"] == "survey":
            category = wweia[food["category"]]
            rows.append(restored_row(row_id, food["name"], f"USDA FDC {fdc_id}", f"Survey (FNDDS) - {category}", "usda",
                                     layers.LAYER_DATA_TYPE, food["values"], layers.FDC_MICRONUTRIENTS,
                                     layers.FDC_OMEGA3, layers.FDC_MACROS, FDC_ALCOHOL,
                                     ["usda", "survey", "fndds", category.lower()], survey_portions(food["portions"]), True))
        else:
            sys.exit(f"{food['name']}: a zero-macro {food['type']} food with energy; not a case this script knows")
    survey_names = sorted(r["name"] for r in rows if r["dataType"] == layers.LAYER_DATA_TYPE)
    if survey_names != sorted(recorded_survey_names):
        sys.exit(f"the FNDDS drinks found {survey_names} are not the ones the layer manifest recorded")
    return rows


def restored_cnf(tables, cnf_values, shipped_ids, sr_tags, recorded_names):
    groups = {r["CNF_Food_Group_Code"]: r["CNF_Food_Group_Description_EN"] for r in tables["CNF_Food_Group.csv"]}
    portions = layers.cnf_portions(tables)
    rows = []
    for food in sorted(tables["Food_Name.csv"], key=lambda r: int(r["Food_Code"])):
        name = " ".join(food["Food_Description_EN"].split())
        row_id = layers.CNF_ID_PREFIX + "%012d" % int(food["Food_Code"])
        values = cnf_values.get(food["Food_Code"], {})
        if name not in recorded_names or row_id in shipped_ids or not layers.is_free_alcohol(values, layers.CNF_MACROS):
            continue
        group = groups.get(food["CNF_Food_Group_Code"], "Canadian Nutrient File")
        tags = sr_tags.get(group.lower()) or [w for w in layers.normalized(group).split() if w != "and"]
        rows.append(restored_row(row_id, name, f"CNF {food['Food_Code']}", group, layers.CNF_SOURCE_TOKEN,
                                 layers.LAYER_DATA_TYPE, values, layers.CNF_MICRONUTRIENTS, layers.CNF_OMEGA3,
                                 layers.CNF_MACROS, CNF_ALCOHOL, tags, portions.get(food["Food_Code"], []), True))
    if sorted(r["name"] for r in rows) != sorted(recorded_names):
        sys.exit(f"the Canadian drinks found {[r['name'] for r in rows]} are not the ones the layer manifest recorded")
    return rows


def build(fdc_path, cnf_path):
    source_manifest = json.load(open(SOURCE_MANIFEST))
    layer_manifest = json.load(open(LAYER_MANIFEST))
    fdc_pin = next(s for s in source_manifest["sources"] if s["key"] == "usda_fdc_consumer")
    cnf_pin = layer_manifest["layers"]["cnf"]["input"]
    layers.verified(fdc_path, fdc_pin)
    layers.verified(cnf_path, cnf_pin)

    fdc, sr_groups, wweia = read_fdc(fdc_path)
    tables = layers.cnf_tables(cnf_path)
    cnf_values = {}
    for record in tables["Nutrient_Amount.csv"]:
        cnf_values.setdefault(record["Food_Code"], {})[record["Nutrient_Code"]] = record["Nutrient_Amount"]

    base = shipped_rows("FoodCatalog.sqlite")
    survey = shipped_rows(layers_resource(layer_manifest, "survey"))
    cnf_layer = shipped_rows(layers_resource(layer_manifest, "cnf"))
    supplement_ids = [r["fdcId"] for r in json.load(open(os.path.join(RESOURCES, "FoodCatalogSupplement.json")))]
    shipped_ids = set(base) | set(survey) | set(cnf_layer) | {layers.FDC_ID_PREFIX + "%012d" % i for i in supplement_ids}

    base_con = sqlite3.connect(f"file:{os.path.join(RESOURCES, 'FoodCatalog.sqlite')}?mode=ro", uri=True)
    sr_tags = layers.sr_tags_by_group(base_con)
    table = alcohol_table(fdc, cnf_values, base, supplement_ids, survey, cnf_layer)
    restored = restored_fdc(fdc, sr_groups, wweia, shipped_ids, sr_tags,
                            layer_manifest["layers"]["survey"]["droppedZeroMacroAlcohol"])
    restored += restored_cnf(tables, cnf_values, shipped_ids, sr_tags,
                             layer_manifest["layers"]["cnf"]["droppedZeroMacroAlcohol"])
    counts = {"srLegacy": sum(r["dataType"] == "srLegacy" for r in restored),
              "survey": sum(r["source"] == "usda" and r["dataType"] == layers.LAYER_DATA_TYPE for r in restored),
              "cnf": sum(r["source"] == layers.CNF_SOURCE_TOKEN for r in restored)}
    if counts != EXPECTED_RESTORED or len(restored) > MAX_RESTORED:
        sys.exit(f"restored {counts}, expected {EXPECTED_RESTORED}")
    if any(r["alcohol"] < 1 or r["id"] in table for r in restored):
        sys.exit("a restored row carries no alcohol or repeats a table id")
    return {
        "version": 1,
        "generator": "Scripts/food-catalog/alcohol_figures.py",
        "note": "Generated, never authored. alcoholGrams: catalog id -> whole grams of alcohol per the row's "
                "stored 100 g. restored: the zero-macro drinks the catalog builds left out, as their own files "
                "would have stored them.",
        "sources": [
            {"filename": os.path.basename(fdc_path), "bytes": fdc_pin["bytes"], "sha256": fdc_pin["sha256"],
             "attribution": fdc_pin["attribution"]},
            {"filename": os.path.basename(cnf_path), "bytes": cnf_pin["bytes"], "sha256": cnf_pin["sha256"],
             "attribution": layer_manifest["layers"]["cnf"]["attribution"]},
        ],
        "counts": {"alcoholGrams": len(table), "restored": counts},
        "alcoholGrams": table,
        "restored": restored,
    }


def layers_resource(layer_manifest, key):
    return layer_manifest["layers"][key]["resource"] + ".sqlite"


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--fdc", required=True, help="FoodData_Central_csv_2026-04-30.zip")
    parser.add_argument("--cnf", required=True, help="cnf_fcen_all-files-data_2026.zip")
    parser.add_argument("--check", action="store_true", help="compare with the committed file; write nothing")
    arguments = parser.parse_args()
    text = json.dumps(build(arguments.fdc, arguments.cnf), indent=1, ensure_ascii=False) + "\n"
    if arguments.check:
        if open(OUTPUT, encoding="utf-8").read() != text:
            sys.exit(f"{OUTPUT} is not what the pinned sources generate")
        print("FoodCatalogAlcohol.json matches the pinned sources")
        return
    with open(OUTPUT, "w", encoding="utf-8") as handle:
        handle.write(text)
    document = json.loads(text)
    print(f"wrote {OUTPUT}: {document['counts']}")


if __name__ == "__main__":
    main()
