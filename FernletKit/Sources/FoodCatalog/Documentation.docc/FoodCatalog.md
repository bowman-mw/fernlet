# ``FoodCatalog``

USDA food search, barcode and ingredient resolution, and the curated micronutrient-nudge table — the bundled nutrition knowledge base every food flow in Fernlet queries.

## Overview

FoodCatalog is the layer-1 FernletKit module that owns the app's bundled food data. Its
center is the ``FoodCatalog`` class: the single lookup surface that replaced the old
in-memory `allFoodItems` array. The ~13k bundled USDA/curated foods live in a read-only
SQLite file (`Resources/FoodCatalog.sqlite`, loaded via `Bundle.module`, never
`Bundle.main`) and are queried on demand through the ``BundledFoodSource`` abstraction;
the user's own foods are held as a small locked snapshot that the app keeps in sync from
`FernletStore.foodItems`. Search fans out to an FTS5 prefix-AND candidate fetch
(``SQLiteBundledFoodSource``) and then runs `FoodItemSearch` — the scorer in
`FernletDomainModel` — over the candidates plus user items, so the SQLite path preserves
the legacy preparation / form / data-type ranking exactly. Point lookups (by id, by
normalized GTIN barcode, by recipe ingredient set) resolve straight from SQLite, and
``FoodCatalog/candidates(for:limit:ranking:)`` builds the capped candidate pool the deterministic
and AI meal resolvers draw from.

Search carries three pieces of per-user state. The first, added for research §26 fix 1.10, is the
**local correction memory**. `FoodCatalog.setSearchAliases(_:)` publishes a normalized query →
food-id map — the searches this person corrected once in "Adjust meal" — and
``FoodCatalog/results(for:limit:stripsStopwords:context:ranking:)`` puts that food first, ahead of the FTS
gate rather than through it, so a query the gate answers wrongly (or not at all) can be
taught. The map holds no nutrition data, is empty on any catalog the app has not hydrated
(which is what keeps the measured cold pipeline deterministic), and deliberately does NOT
reach ``FoodCatalog/scoredResults(for:limit:stripsStopwords:)``: that surface's score is a
bind-CONFIDENCE gate, and a correction must not promote a future quick-log past its review
sheet. The durable copy lives in the app target (`FoodSearchCorrectionMemory`, a
device-local `UserDefaults` sidecar that never enters the synced snapshot or CloudKit, though
it does ride an encrypted device backup, and is cleared by "Delete everything"), so this
module stores only the snapshot it is handed.

The second, added for research §26 fix 1.9, is the **history profile** —
`FoodSearchHistory`, published by `FoodCatalog.setSearchHistory(_:)`. It weights the foods
this person has actually logged by `log(1 + count)` and an exponential recency decay, and
`FoodItemSearch` reads it as the TOP key of its comparator, above source and data-type
priority: your own food first, then everything else in the order it already had. Three
properties make it safe to sit that high. It **re-ranks and never injects** — every row it
moves already passed the FTS gate and both of fix 1.8's floors, which is the structural
difference from the correction alias above, and it means a stale profile can only reorder
right answers, never surface a wrong one. It applies to a **TYPED query only**, expressed by
``FoodSearchContext/userTyped`` rather than inferred from stopword policy, so
``FoodCatalog/candidates(for:limit:ranking:)`` and recipe-import estimation explicitly use
``FoodSearchContext/machineGenerated`` and keep cold ranking. The profile retains count/latest-use
statistics and calculates decay once per query, so it cannot go stale while the diary is idle. And it
has **no durable copy anywhere**: `DiaryStore` derives it from `recentMeals` (already in the
synced snapshot) on every write and at init, so a wipe of the diary is a wipe of the feature.
When a query has both a correction and a history weight, the **correction wins** — an explicit
statement outranks an inference.

A third, added for ingredient-search round F9b, is the **recipe picks** (`FoodCatalog.setRecipeSearchPicks(_:)`):
normalized query → the food a person chose for it from below the top of a recipe ingredient list
(the recipe editor's typeahead or the swap sheet). A pick is promoted exactly like a correction, but
only for a search that asks for `.ingredientIdentity` — the recipe surfaces — where it goes first,
above the identity order, history and a curated alias. In the swap sheet's pool
(``FoodCatalog/candidates(for:limit:ranking:)`` with that order) the remembered answer is looked up for
the WHOLE description, not only per sub-phrase, and is exempt from the dish demotion — the sub-phrases
drop stop words, numbers and every word past three, so "2% milk" or "low sodium chicken broth" is never
one of them; the resolver's `.standard` pool keeps the per-sub-phrase promotion only. A correction for
the same query still answers first, and quick-log, the meal composer, Adjust meal, the resolver's pool and
`recentIngredientPersonalization()` never see a pick: the owner scoped learning from recipe picks to
recipes. The app keeps picks and corrections in the same device-local memory under one cap, so the
same wipe and "Forget corrected searches" clear both.

A second, much larger branded catalog (~364k products) is delivered as an
asset pack Apple hosts and attached at runtime as an additional ``BundledFoodSource``
(`FoodCatalog.attachBrandedSource(_:)` / `detachBrandedSource()`, driven by the app's
`BrandedCatalogResourceLoader`). Every read unions base + branded + user items with
source priority user > base > branded, and the whole feature degrades gracefully: a
missing database simply narrows results back to the bundled floor.

Every food database is opened by one internal helper, `CatalogDatabaseFile`, read-only and with no lock
on the file. A locking reader suspended in the middle of a search gets the app killed (`0xdead10cc`)
when the file is outside the app's own container, and the asset pack is. The invariant
that makes it safe: nothing ever writes to a file opened there.

The SQLite file itself is generated at build/test time, not authored: the repo-only
source JSON under `FoodDataSource/` is decoded by ``FoodDataCatalog`` (whose
`USDAFoodItemRecord` workhorse accepts both the compact bundled schema and raw USDA FDC
envelopes, including branded-label per-serving rescaling and deterministic
FDC-id-derived UUIDs) and written out by the app-target `FoodCatalogDatabaseBuilder`.
``FoodCatalogSchema`` is the single source of truth both sides share for the plain layout it
writes. The two large files, this one and the branded pack, are then rewritten in the compact
layout (``FoodCatalogLayout``, `Scripts/food-catalog/compact_catalog.py`): ids and barcodes as
numbers or bytes, and a normalized name only where the name does not give it back. Every
`FoodItem/id` and the full-text index are unchanged. One read path serves both layouts, chosen
from the file's `user_version` at open; a file in a later layout is not opened. The branded pack's file also stores its rows slim (nutrients as numbers, shared texts in small tables) behind a view named `food` that reads as the compact table does, so the same read path serves it unchanged. The private `FDC*` structs in FoodDataCatalog.swift are the
raw-envelope decoding helpers, and the free functions ``sqliteBindText(_:_:_:)`` /
``sqliteColumnText(_:_:)`` are the C-interop glue shared by generator and reader.

**Load-time corrections.** A defect in the committed `FoodCatalog.sqlite` is fixed where the
row is read, not by regenerating the file (a regenerated catalog binary is never committed):
``SQLiteBundledFoodSource`` passes every hydrated row through the internal `BundledRowCorrection`,
a pure per-row function that can change what a retrieved row says but never which rows a query
retrieves. Today it rebases the 59,227
compact-source branded rows (ids `00000000-0000-5000-…`), whose USDA per-100 g nutrients had been
read against the product's label serving, onto a 100 g (100 ml) serving with the macros unchanged,
keeping a gram label serving as a count portion ("1 serving (28 g)", unit `each`) so a bare count
still means one label serving. The attachable On-Demand-Resource catalog is on the label basis
already and carries none of those ids, so it passes through untouched. It also reads USDA's raw
serving-unit codes — `GRM`/`GM` as `g`, `MLT` as `ml` — in both catalogs, so those rows convert in
grams or milliliters instead of refusing every amount, and it types the 773 packaged products the
source filed as SR Legacy as `branded`, so they no longer sit in the generic tier: 763 by category (a
category outside SR Legacy's 25 food groups) and ten filed under one of those groups by FDC id
(Chex Mix, two fruit snacks and seven Ritz rows, all "Snacks"). FDC's own `food.csv` types exactly
those 773 `branded_food`; `Scripts/food-catalog/misfiled_branded_audit.py` re-checks both rules
against the manifest-pinned archive.

A carbohydrate below 0 is read as 0: USDA works the figure out by subtraction, and four raw Foundation
meats (chicken drumstick and wing, pork chop, pork belly) were stored at -1 g.

**Rows with no carbohydrate figure (the owner's decision of 2026-12-04, built 2026-12-19).** USDA's
Foundation file gives no carbohydrate for some foods and the catalog stores that as 0, so "Blackberries,
raw" read 8 kcal. A TYPED search leaves those rows out: `BundledRowCorrection.isMissingCarbohydrate`, a
reference row at 0 g that states a gram or more of fibre or is a fruit. On the shipped files that is 30
rows: 17 dry beans at 0 % moisture, ten vegetables and fruits, two juices and seedless watermelon. It
holds for a row this person has logged or picked before too, since logging it again would count the wrong
figure again; their own foods are never judged. Lookups by id and every machine-generated search (the
resolver's pool, the swap sheet's, the recipe importer) are unchanged, so a logged meal and a saved recipe
keep their food. "Pawpaw" is the one food with no other row.

Three more hygiene fixes ride the same no-regeneration rule. The catalog build dropped every SR
Legacy food with zero protein, carbohydrate and fat, which is why "salt" found nothing: the 26 of
them with zero energy (salt, baking soda, waters, teas — the six distilled spirits are restored with
their alcohol, below) ship beside the file in `Resources/FoodCatalogSupplement.json`,
regenerated by rule from USDA's CC0 SR Legacy file by `Scripts/food-catalog/sr_zero_energy_supplement.py`.
``BundledFoodSupplement`` reads it and ``FoodCatalog/bundled(bundle:includesLayers:homeRegion:)`` serves it through
``SupplementedBundledFoodSource``, which searches and resolves those rows exactly like file rows and
counts them in `bundledCount`. And a TYPED search (``FoodSearchContext/userTyped``) shows one row per
catalog name within a data type — the internal `TypeaheadDuplicateCollapse` keeps, at the group's
first position, the row whose nutrition is physically possible and whose tap default converts, then
the one with more household portions the domain's tolerant portion reader can read (since the
2026-09-30 units fixes every tap default converts, so for most twins that last rule decides: "Garlic,
raw" is now the SR row with a clove and a cup, not the RACC-only Foundation row) — never hiding a user
item or a row this person has logged; machine-generated queries see every row.

**Generic layers (owner decisions of 2026-11-13).** The base file holds only 202 of FNDDS
2021-2023's 5,432 survey foods, and a regenerated base is never committed, so the generic foods it
lacks ship as their own small SQLite files in the base's runtime schema (``FoodCatalogSchema``),
listed by ``BundledFoodLayers``: `Resources/FoodCatalogSurvey.sqlite` (the 5,219 other FNDDS foods —
the base's FDC id rule, source `usda`, type `supplementalReference`, per 100 g with FNDDS's household portions) and
`Resources/FoodCatalogCNF.sqlite` (the 2,339 Canadian Nutrient File 2026 foods that are Canadian rather
than copies of USDA data — ids `00000000-0000-5000-8002-<Food_Code>`, source
`FoodItemSource.canadianNutrientFile` with its Open Government Licence – Canada attribution line, type
`supplementalReference`). Both are generated by `Scripts/food-catalog/generic_layers.py` from manifest-pinned inputs
(`FoodDataSource/FoodCatalogLayerManifest.json`), which refuses an id that repeats or that the base
serves. ``FoodCatalog/bundled(bundle:includesLayers:homeRegion:)`` opens each with
``SQLiteBundledFoodSource/init(bundle:resourceName:skipPriorityOrder:candidateCap:)`` and serves base
(with its supplement) + layers through ``LayeredBundledFoodSource``: every read is a union in layer
order, de-duplicated by id with the base winning, point lookups answer from the first layer that has the
row, `bundledCount` counts every layer, and the spelling vocabulary reads every layer's index. A missing
layer is logged and skipped. In the scorer every layer row sits in `FoodDataType.supplementalReference`,
below the base's reference tiers and above branded data for a plain query (typed `survey`, the FNDDS rows
took 238 pinned answers from SR Legacy ingredients), and a Canadian Nutrient File row shares USDA's source
tier, so the two are ordered by data type and score together. `includesLayers: false` is the
catalog before the layers, which the search probes replay (`FERNLET_LAYERS_OFF`) to measure what they change.

**Regional foods (owner decisions of 2026-12-02 and 2026-12-30).** A third layer,
`Resources/FoodCatalogRegional.sqlite` (``RegionalFoods``), holds Spain's everyday foods from AESAN's labels
and the dishes Fernlet works out from USDA foods and an ingredient list: Mexico's, Spain's and China's.
It also holds 13 Chinese foods measured by Taiwan's Food and Drug Administration, credited to it.
`Scripts/food-catalog/regional_layer.py` writes it from `FoodDataSource/RegionalFoods.json`. On a device in
Spain, AESAN's foods lead a typed search that names them; on one in mainland China, a Chinese dish or food leads when
the query is its whole name ("mapo tofu"). No other region's order changes.

**Plain food first, and the one layer row an automatic search reads (2026-11-29, food search review
F1).** The standard order ranks by `FoodPlainness` before data type: the row that is just the typed
food leads, whatever its dataset. Most of those rows are FNDDS's "not further specified" rows — "Milk,
NFS", "Rice, cooked, NFS", "Beer", "Water, NFS" — which live in the survey layer, while the base names
its plain foods in long form ("Milk, whole, 3.25% milkfat, with added vitamin D"). So a typed "milk"
leads with "Milk, NFS", and the layers' other rows still sit beneath every base row, with one exception
(2026-12-14): where the base has no row for a dish typed with its kind, a layer row that is that dish leads
the base rows that only say its words, so "chicken burrito" leads with "Burrito, chicken, cheese" and not a
burrito bowl. The layers stay
typed-only (the owner's 2026-11-13 decision: with whole layers in the machine pools "cup of coffee"
bound to a coffee creamer) with one exception, the owner's call of 2026-11-29: a machine-generated
candidate fetch — quick-log, the resolver's pool — also reads each layer's BARE
rows for its query (`FoodPlainness.bareFloor`, hand-picked defaults included), filtered in
``LayeredBundledFoodSource``. Without them an automatic bind for "1 cup of milk" chose among sheep,
buffalo and dry milk by name length; with them it binds "Milk, NFS", the row the typed list shows first.
A bare row is the typed food and nothing else, so it cannot be the look-alike the 11-13 measurement found.
The recipe importer goes one step further (the owner's decision of 2026-12-03): the layers' other rows may
answer an imported line, but only when nothing else names its food, and always as a row to check. That rule is
`RecipeLayerRule` in AIProviders, one gate with one switch; the typed search and every other automatic search
stay as they were.

**Curated aliases.** A typed search also answers a short, frozen-English table of phrases whose
food's catalog NAME does not say them (the internal `CuratedSearchAlias`, ingredient-search round F7):
"chocolate chip(s)", "choc chips" and "semi sweet chocolate chips" name USDA's "Candies, semisweet
chocolate" (its "chips" live only in portion text, which neither FTS nor the name floor reads), "garlic
clove(s)" names the SR "Garlic, raw" that carries a clove, "red pepper flakes" names "Spices, pepper, red
or cayenne", "vegetable oil" names the soybean salad or cooking oil, and "nutella" (owner, 2026-12-03)
names the survey layer's "Chocolate hazelnut spread", which no row's name says. A phrase matches while its
last word is still being typed ("chocolate chi"); one word is a phrase only when it is a brand that is the
food, and then matches from its fifth letter. "semi sweet" folds to "semisweet".
The row is inserted, never substituted: it sits beneath this person's own and logged rows and beneath a
correction, above the cold list, and the list keeps its limit. It is typed-only by construction —
``FoodCatalog/candidates(for:limit:ranking:)``, the importer's bind and
``FoodCatalog/scoredResults(for:limit:stripsStopwords:)`` never see it — so no alias reaches a
meal-resolution pool or a bind-confidence gate. Targets are the rows' deterministic catalog ids.

**The recipe order.** ``FoodCatalog/results(for:limit:stripsStopwords:context:ranking:)`` and
``FoodCatalog/candidates(for:limit:ranking:)`` take a `FoodSearchRanking` (ingredient-search round F5),
independent of the context: the recipe editor's typeahead (typed) and the swap sheet's pool
(machine-generated sub-phrases) pass `.ingredientIdentity`, which puts the rows that ARE the typed
ingredient first (`FoodIngredientIdentity`, in `FernletDomainModel`), while every other caller keeps
the `.standard` default. It re-ranks rows the gate and floors admitted, before the one-row-per-name
collapse and the alias; ``FoodCatalog/scoredResults(for:limit:stripsStopwords:)`` has no ranking.
A hand-picked recipe default (`FoodPlainness.recipeDefaults`, the owner, 2026-12-01 and 2026-12-02) leads
the catalog rows that are the ingredient for a query that is exactly its word: a bare "flour" answers
"Wheat flour, white, all-purpose, enriched, bleached", "mozzarella" "Cheese, mozzarella, whole milk",
"milk" whole cow's milk, "sugar" "Sugars, granulated", "mayonnaise" and "sour cream" the regular rows,
"yogurt" plain whole-milk and "ricotta" whole-milk, where the shortest name ("Flour, 00", the nonfat
cheese, sheep's milk, turbinado, tofu mayonnaise, light sour cream, low-fat yogurt, part-skim ricotta) led
before. A person's own or logged food still comes first. Where USDA has two rows by the listed row's name
("Cheese, ricotta, whole milk"), the typed list's one-row-per-name collapse keeps the listed one.

The module also owns the ambient nutrient-nudge data path: ``CuratedNutrientSources``
loads the hand-authored good-sources table (`Resources/CuratedNutrientSources.json`,
~55 ``CuratedFoodSource`` rows pinned to real catalog ids with a normalized-name
regeneration fallback), ``NutrientNudgePlanner`` applies the 7-vs-14-day window policy to
the derived-signal `NutrientGap`s, and ``NutrientNudgeCopy`` holds the card's exact
user-facing wording — all pure and unit-testable without SwiftUI, and deliberately
unaware of cycle data (iron needs vary with menstruation, but that signal is walled off
and must not surface here).

**Position in the graph and the S3 wall.** FoodCatalog depends only on
`FernletFoundation`, `FernletDomainModel`, and `FernletScoring`, and holds no sealed or
personal data — the bundled catalog is public USDA reference data. It therefore sits
*below* the S3 privacy wall: the walled `AIProviders` module imports it directly (a
wall-legal edge), as do `DiaryStore` and the app target's meal-resolution, barcode,
grocery, and export flows. Nothing in this module may ever grow an edge to a `Private*`
store. Note the deliberate exclusion: `DishTemplateLexicon`/`DishTemplates.json` stay in
the app target because dish resolution goes through the `@MainActor`, AI-coupled
`MealBuilder`.

**Typed brand searches (2026-10-29).** Three targeted fixes, all on the TYPED surface only, all
measured against the baseline of 2026-10-29:
- **The brand field is searched when the full gate finds nothing.** Many branded rows keep the brand
  only in `brandSource`: 285 of 288 Quest rows never say "Quest". So a typed query with no presented
  rows first reads itself as brand + product and asks each source for
  ``BundledFoodSource/brandFieldCandidates(brandWord:productQuery:stripsStopwords:limit:)``. Only
  then does the leave-one-out fallback run. The SQLite form narrows the product words' FTS gate with
  a `LIKE` on `brand_source`, so it never scans the table.
- **Rows agreeing with a typed brand rank first, above history.** The scorer decides this
  (`FernletDomainModel`'s `FoodBrandAgreement`).
- **A misspelling gets an offered suggestion.** ``FoodCatalog/spellingSuggestion(for:)`` reads each
  index's own words through an `fts5vocab` table in the connection's TEMP schema
  (``BundledFoodSource/searchVocabulary(limit:)``), caches them, and rebuilds when the branded
  catalog attaches or detaches. The catalog never applies a suggestion.

**The review fixes (2026-11-09).** Still typed surface only:
- **A brand's products join rows that already matched.** The brand-field fetch also runs BESIDE the
  normal gate, for the query's leading one- and two-word runs, and hands the scorer its rows as
  `FoodItemSearch.BrandFieldPool`s. "chobani blueberry yogurt" matched one row by name and hid the
  brand's other twenty; the pool supplies them. The scorer adds a pool only when `FoodBrandAgreement`
  reads its run as the typed brand, so "turkey burger" gains nothing, and rows that NAME the brand
  lead the pool's rows (below this person's logged rows). No pool is fetched while the
  last word is under three letters, and the `LIKE` reads at most
  `SQLiteBundledFoodSource/brandFieldScanLimit` gate rows.
- **A brand typed without its apostrophe.** The sources match the brand word at its singular
  ("amys" → `amy%`) and a hyphen in the brand field reads as a space.
- **Single-letter brands.** `FoodBrandInitialism` reads "m&m's", "m&ms" and "a&w root beer"; each
  source answers ``BundledFoodSource/initialismCandidates(letters:productQuery:limit:)`` with an FTS5
  phrase (`"m m"`), and rows whose NAME states the letters lead the list.
- **The offered spelling is checked.** ``FoodCatalog/spellingSuggestion(for:)`` returns nil when the
  corrected query would itself find nothing. The three search fields now show it under "No catalog
  matches." as "Did you mean …?"; tapping it fills the field.

**Roadmap G1 (2026-11-13), the review's leftovers.**

- **Short queries.** A typed "pb", "oj" or "eg" searches the words it stands for and "v8" searches as
  typed (`FoodShortQuery` in the domain module); any other query under three characters is still not
  searched, and the three fields say "Keep typing to search." instead of "No catalog matches."
- **A superseded search stops early.** A typed search runs inside an internal task-local scope
  (`TypedSearchScope`), so ``SQLiteBundledFoodSource``'s fetch loop checks every 128 rows whether a
  newer keystroke cancelled it, and the index skips the branded fetch once it has. A machine-generated
  search never stops early. The fetch also builds one `JSONDecoder` per query instead of one per row.
- **A lone digit.** "2% milk" keeps its "2" and "7 up" searches "7up" (`FoodItemSearch.searchTokens`);
  a count digit ("2 eggs") is still dropped.
- **Chains are words.** The restaurant lexicon matches chain names as whole words, and "chipotle" and
  "chilis" stay food words unless the text reads as the restaurant.
- **Plain food groups.** ``PlainFoodGroupMap`` reads a food's category (USDA's food groups, the
  branded aisles, the survey categories, the Canadian groups) and names one of the six plain food
  groups in `PlainFoodGroup`, or none: a drink, a sweet, an oil or a mixed dish has no group, and
  so does a category this build has never seen. The lists are written out by hand; four mixed
  categories are decided by whole words in the food's name. The group is stamped on a meal's foods
  when the meal is logged, and the food score's variety part counts the stamps.
- **Retired `is_flagged`.** The column stays in the shipped schema; it is no longer read, and the
  generator writes 0.

None of these reaches ``FoodCatalog/candidates(for:limit:ranking:)``,
``FoodCatalog/scoredResults(for:limit:stripsStopwords:)`` or any confidence gate.

**Concurrency.** The target has no `defaultIsolation(MainActor.self)` — everything is
nonisolated pure service code. ``FoodCatalog`` is `@unchecked Sendable` behind one
`NSLock` (user items + branded-source slot); ``SQLiteBundledFoodSource`` serializes its
single read-only connection on a private `DispatchQueue`. Both are safe to query from any
actor, which the off-main AI meal-resolution path relies on. Failure modes are uniformly
non-throwing: a missing resource falls back to an empty source, and any SQLite error
degrades to an empty result.

## Alcohol

A food's calories were counted from protein, carbohydrate and fat alone, so alcohol, about 7 kcal per
gram and in none of the three, counted as nothing: table wine showed 12 kcal per 100 g where USDA
publishes 83, and a typed "vodka" landed on a row that showed 0. Since 2026-11-30 (the owner's
decision) `Macros` carries alcohol grams beside the three and counts them at 7 kcal per gram. No
catalog file keeps an alcohol figure, so ``BundledAlcohol`` reads them from
`Resources/FoodCatalogAlcohol.json` and gives each drink its grams as the row is read (the last step
of the load-time row corrections): 154 rows of the base and the two layers whose source states at
least half a gram per 100 g. The same file restores the 19 drinks the catalog builds dropped because
their protein, carbohydrate and fat are all zero (six SR Legacy spirits beside the base's supplement;
FNDDS's "Vodka", "Gin", "Whiskey" and eight more, and Health Canada's two, each beside its own layer).
`Scripts/food-catalog/alcohol_figures.py` generates the file by rule from the manifest-pinned USDA and
Health Canada archives (`--check` compares the committed file with what they generate). The grams are
never shown as a line of their own and nothing speaks about them; they exist so the calorie figure is
right. Branded rows carry none: USDA's branded records state no alcohol figure.

## Fibre

Since 2026-12-19 (the owner's decision of 2026-12-04) a gram of fibre counts 2 kcal, not 4: cocoa is
364 kcal per 100 g, not 438. Nothing in this module does it. A row states its fibre in its
micronutrients, and `FoodItem` turns that into `Macros.fiber`, inside the carbohydrate, for every source
whose carbohydrate includes it (`FoodItemSource.carbsIncludeFiber`): USDA's rows, Health Canada's and
the worked-out dishes. AESAN's foods state none. About 1,050 rows state fibre beside 0 g of carbohydrate
(beans at "0% moisture", labels with a figure missing); the fibre taken off stops at the carbohydrate, so
their calories are as they were.

## A glass of wine

A glass of table wine is five fluid ounces where the source states no glass (the owner's decision,
2026-11-30). USDA's 33 SR Legacy table wines state a fluid ounce and a "serving (5 fl oz)" but no
glass, so "a glass of wine" was converted through the app's 12 fl oz drinking glass; the load-time
row corrections give each of them one "glass" portion of five of its own fluid ounces. A glass the
source states (FNDDS's 6 fl oz on its wines, USDA's 3.5 fl oz on a dessert wine) is left as it is,
and a glass of any other drink is still 12 fl oz.

## Names in the app's language

A built-in food is drawn by its name in the app's language (the owner, 2026-12-02) and is still saved,
synced, shared, matched and searched by its frozen English catalog name. ``FoodNames`` does the drawing and
nothing else reads its file: a query typed in another language goes through the word tables in
`FernletDomainModel` (`FoodQueryTranslation`). English opens no file.

Every language's names ride in the app, in one file, `Resources/FoodNames.sqlite` (the owner's pick of
2027-01-01). Six files, one a language, had reached 12.1 MB, 4.7 MB of it the same English names repeated
as each file's key. The one file is about 1.6 MB and keeps no English at all: a shared index gives a
name's place by a 64-bit sum of the name, and each language's names lie in English order in compressed
blocks of 128, so a lookup is two primary-key reads and, the first time a block is needed, one decompress
of about 10 KB. Every language still reads offline from the first launch, which is why the names were not
moved to Apple-hosted packs. `Scripts/food-catalog/food_names.py` builds the file from every
`FoodDataSource/FoodNames-<code>.json`, states the layout, and reads every name back before it finishes;
`FoodNamesTests` reads every reviewed name back through the app's own reader. A food a language has no name
for yet is drawn in English.

## Topics

### The catalog

- ``FoodCatalog``

### Bundled sources

- ``BundledFoodSource``
- ``SQLiteBundledFoodSource``
- ``InMemoryBundledFoodSource``
- ``SupplementedBundledFoodSource``
- ``BundledFoodSupplement``
- ``BundledAlcohol``
- ``LayeredBundledFoodSource``
- ``BundledFoodLayers``
- ``FoodCatalogSchema``

### Reference names

The generic rows' names by whole word, the base's and every layer's, built once for the recipe importer's
matcher (2026-12-02), which decides by `RecipeLayerRule` which of the layers' may answer. No typed search reads
it.

- ``FoodReferenceIndex``
- ``FoodReferenceRow``
- ``FoodReferenceName``

### Names in the app's language

- ``FoodNames``

### SQLite interop helpers

- ``sqliteBindText(_:_:_:)``
- ``sqliteColumnText(_:_:)``

### Plain food groups

- ``PlainFoodGroupMap``

### Catalog generation

- ``FoodDataCatalog``

### Nutrient nudge

- ``CuratedFoodSource``
- ``CuratedNutrientSources``
- ``NutrientNudgePlanner``
- ``NutrientNudgeCopy``
