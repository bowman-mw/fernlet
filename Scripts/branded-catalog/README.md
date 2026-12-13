# Branded food catalog regeneration

Regenerates the branded UPC/GTIN food data from the USDA FoodData Central **branded** JSON download
(`FoodData_Central_branded_food_json_*.json`, ~3 GB). Produces two artifacts:

- `FoodDataSource/BrandedCuratedFoodItems.json` — ~50k category-balanced curated products, compiled INTO
  the bundled base `FoodCatalog.sqlite` (the always-available floor) by `FoodCatalogGenerationTests`.
- `FoodCatalogBranded.sqlite` — the remaining ~364k products, published as a GitHub Release asset and
  turned into the pack Apple hosts by `make-pack.sh` (BrandedFoodPack/README.md).

The two sets are disjoint by GTIN, so base + pack = the full ~414k with no duplicates.

## Steps (paths are currently hard-coded to a scratch dir — adjust the constants at the top of each script)
1. `python3 1_convert_branded.py`  → `BrandedFoodItems.json` (full ~414k, deduped by GTIN, cleaned names,
   per-serving macros, 14-digit GTINs).
2. `python3 2_split_curated_odr.py` → `BrandedCuratedFoodItems.json` (50k) + `BrandedODRFoodItems.json` (364k).
3. `python3 3_build_odr_sqlite.py`  → `FoodCatalogBranded.sqlite` (v2 schema, FTS5, matches
   `FoodCatalogSchema` in BundledFoodStore.swift).
4. Copy `BrandedCuratedFoodItems.json` → `FoodDataSource/`, then regenerate the base DB:
   `TEST_RUNNER_REGEN_FOOD_CATALOG_DB=1 xcodebuild test-without-building -workspace Fernlet.xcworkspace -scheme Fernlet \
      -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:FernletTests/FoodCatalogGenerationTests`
   Then rewrite it in the compact layout, which is what ships, and update `shippingCatalogSHA256` in
   `FoodDataSource/FoodCatalogSourceManifest.json`: `python3 Scripts/food-catalog/compact_catalog.py <built> <shipped>`.
5. Publish `FoodCatalogBranded.sqlite.gz` as a NEW release, move the pins in `make-pack.sh` and the file name
   everywhere BrandedFoodPack/README.md ("Versions") lists, then run `make-pack.sh`.

The Python build mirrors the Swift `USDAFoodItemRecord` branded decode + `FoodCatalogDatabaseBuilder`
schema; `Tests/FernletTests/BrandedFoodPackTests` validates the resulting DB against the live `FoodCatalog`.
