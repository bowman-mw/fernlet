#!/usr/bin/env python3
"""Regenerate the regional-food layer, FernletKit/Sources/FoodCatalog/Resources/FoodCatalogRegional.sqlite.

Owner decisions of 2026-12-02: Spain's everyday foods, each the middle value (median) of its labels in
AESAN's 2022 database of foods sold in Spain, and regional dishes (mostly Mexico's) worked out from USDA
foods and an ingredient list in grams. Decision of 2026-12-30: 121 Chinese dishes,
worked out the same way, and 13 Chinese foods measured by Taiwan's Food and Drug Administration; and 109 Vietnamese dishes, worked out the same way (no
Vietnamese food table allows reuse). The definitions, every number and where it came from are
FoodDataSource/RegionalFoods.json, which the owner reviewed row by row; this script only turns it into the
layers' own schema (generic_layers.write_layer), so it needs no download and no network.

Rules:
  * names are English first with the food's own name in them ("Serrano ham (jamón serrano)"), because the
    catalog's identity is English; the Spanish name a person sees is FoodNames-es.json's;
  * a Chinese dish or food keeps its Simplified Chinese name beside it in the JSON (`chinese`), which no app file reads yet, and a
    Vietnamese dish its Vietnamese one (`vietnamese`);
  * ids are `00000000-0000-5000-8003-<id>` for AESAN's foods and `…-8004-<id>` for the dishes, never reused
    and `…-8005-<id>` for Taiwan's measured foods (Mexico's and Spain's dishes 1 to 70, China's from 1001, Vietnam's from 2001);
  * per 100 g (100 ml for drinks and carton soups, as their labels state), macros rounded half-up to whole
    grams like the other layers; AESAN gives saturates, sugars and salt (sodium = salt / 2.5) and no vitamins;
  * a drink's alcohol is `RegionalFoods.alcoholGrams` in the app (the runtime schema has no column for it);
  * a dish is checked against its own ingredients: the macros recomputed here from the base catalog must agree
    with the file to 1 g per 100 g, or nothing is written.
The output's size and SHA-256 are written back into FoodDataSource/FoodCatalogLayerManifest.json.

Usage (from the repo root): python3 -I Scripts/food-catalog/regional_layer.py
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generic_layers as layers  # noqa: E402
from compact_catalog import open_catalog  # noqa: E402

DEFINITIONS = os.path.join(layers.REPO, "FoodDataSource/RegionalFoods.json")
OUT = os.path.join(layers.RESOURCES, "FoodCatalogRegional.sqlite")
AESAN_PREFIX, DISH_PREFIX = "00000000-0000-5000-8003-", "00000000-0000-5000-8004-"
TAIWAN_PREFIX = "00000000-0000-5000-8005-"
MAX_FOODS = 1_000
# A dish's region -> the word its category starts with, and the tag the app reads its region from.
DISH_REGIONS = {"MX": ("Mexico", "mexico"), "ES": ("Spain", "spain"), "CN": ("China", "china"),
                "VN": ("Vietnam", "vietnam")}
VIETNAM_IDS = range(2_001, 3_000)
MACRO_TOLERANCE = 1.0    # grams per 100 g, a dish against its own ingredients


def half_up(value):
    return layers.half_up(repr(round(float(value), 6)))


def portions(food):
    return [{"amount": layers.number(repr(p["amount"])), "description": p["unit"],
             "gramWeight": layers.number(repr(p["grams"])), "unit": p["unit"]} for p in food["portions"]]


def aesan_row(food):
    m = food["median"]
    micros = {"saturatedFat": m["saturates"], "sugar": m["sugars"], "sodium": round(m["salt"] / 2.5 * 1000, 1)}
    micros = {k: layers.number(repr(v)) for k, v in micros.items() if v is not None}
    return {"id": AESAN_PREFIX + "%012d" % food["id"], "name": food["name"], "brand": f"AESAN 2022, {food['n']} labels",
            "category": "Spain - " + food["category"], "source": "aesan", "dataType": layers.LAYER_DATA_TYPE,
            "protein": half_up(m["protein"]), "carbs": half_up(m["carbs"]), "fat": half_up(m["fat"]),
            "micros": micros, "tags": ["aesan", "spain"], "portions": portions(food),
            "servingUnit": food.get("servingUnit", "g")}


def dish_row(food, catalog):
    if (food["region"] == "VN") != (food["id"] in VIETNAM_IDS):
        sys.exit(f"{food['name']}: id {food['id']} does not go with region {food['region']}")
    totals = {"protein": 0.0, "carbs": 0.0, "fat": 0.0}
    for item in food["ingredients"]:
        found = catalog.get(item["id"])
        if found is None or found["name"] != item["name"]:
            sys.exit(f"{food['name']}: {item['id']} is not {item['name']!r}")
        for key in totals:
            totals[key] += found[key] * item["grams"] / 100
    for key, total in totals.items():
        computed = total / food["cookedGrams"] * 100
        if abs(computed - food["per100g"][key]) > MACRO_TOLERANCE:
            sys.exit(f"{food['name']}: {key} {food['per100g'][key]} in the file, {computed:.2f} from its ingredients")
    per = food["per100g"]
    place, tag = DISH_REGIONS[food["region"]]
    return {"id": DISH_PREFIX + "%012d" % food["id"], "name": food["name"], "brand": "Fernlet's estimate",
            "category": f"{place} - " + food["category"],
            "source": "fernletEstimate", "dataType": layers.LAYER_DATA_TYPE,
            "protein": half_up(per["protein"]), "carbs": half_up(per["carbs"]), "fat": half_up(per["fat"]),
            "micros": {k: layers.number(repr(v)) for k, v in food["micronutrients"].items()},
            "tags": ["regional", tag], "portions": portions(food)}


def measured_row(food):
    per = food["per100g"]
    if food["micronutrients"].get("fiber", 0) > per["carbs"]:    # fibre is carbohydrate; the app hides such a row
        sys.exit(f"{food['name']}: more fibre than carbohydrate")
    return {"id": TAIWAN_PREFIX + "%012d" % food["id"], "name": food["name"],
            "brand": "Taiwan FDA " + ", ".join(food["taiwanCodes"]), "category": "China - " + food["category"],
            "source": "taiwanFDA", "dataType": layers.LAYER_DATA_TYPE,
            "protein": half_up(per["protein"]), "carbs": half_up(per["carbs"]), "fat": half_up(per["fat"]),
            "micros": {k: layers.number(repr(v)) for k, v in food["micronutrients"].items()},
            "tags": ["regional", "china"], "portions": portions(food)}


def catalog_rows():
    rows = {}
    for path in (layers.BASE, layers.SURVEY_OUT):
        con = open_catalog(path)
        for i, name, protein, carbs, fat in con.execute("select id, name, protein, carbs, fat from food"):
            rows[i] = {"name": name, "protein": protein, "carbs": carbs, "fat": fat}
    for item in json.load(open(os.path.join(layers.RESOURCES, "FoodCatalogSupplement.json"), encoding="utf-8")):
        rows[layers.FDC_ID_PREFIX + "%012d" % int(item["fdcId"])] = {
            "name": item["name"], "protein": item["protein"], "carbs": item["carbs"], "fat": item["fat"]}
    return rows


def main():
    definitions = json.load(open(DEFINITIONS, encoding="utf-8"))
    if sum(len(definitions[part]) for part in ("spain", "dishes", "measured")) > MAX_FOODS:
        sys.exit("too many regional foods")
    catalog = catalog_rows()
    rows = [aesan_row(f) for f in definitions["spain"]] + [dish_row(f, catalog) for f in definitions["dishes"]]
    rows += [measured_row(f) for f in definitions["measured"]]
    layers.check_ids(rows, set(catalog), set())
    names = [layers.normalized(r["name"]) for r in rows]
    if len(set(names)) != len(names):
        sys.exit("two regional foods share a name")
    output = layers.write_layer(OUT, rows)
    manifest = json.load(open(layers.MANIFEST, encoding="utf-8"))
    entry = manifest["layers"].setdefault("regional", {})
    entry.update(definitions["provenance"])
    entry["counts"] = {"spain": len(definitions["spain"]), "dishes": len(definitions["dishes"]),
                       "measured": len(definitions["measured"]), "written": len(rows)}
    entry["output"] = output
    with open(layers.MANIFEST, "w", encoding="utf-8") as handle:
        json.dump(manifest, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    print(f"{entry['counts']} -> {output['bytes']} bytes")


if __name__ == "__main__":
    main()
