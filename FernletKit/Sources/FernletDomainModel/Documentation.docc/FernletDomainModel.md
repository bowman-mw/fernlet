# ``FernletDomainModel``

The portable, pure-value domain layer of Fernlet: every non-sensitive data type the app logs,
scores, syncs, and shares — meals, workouts, days, settings, coins, milestones, companion
cosmetics, and the proximity wire/audit DTOs.

## Overview

`FernletDomainModel` is the Layer-1 target of the FernletKit local package. It depends only on
`FernletFoundation` (for `FernletDate` day-key helpers) and holds no I/O, no services, no SwiftUI,
and no crypto — just `Codable`/`Sendable` value types plus deterministic pure functions
(economies, scoring inputs, search relevance, recipe math, program rendering). Nearly every other
module in the package sits above it: `FernletScoring`, `FoodCatalog`, `FernletPersistence`,
`LocalPersistence`, the `Private*` stores, `AIProviders`, `CloudKitSync`, the modules over
ProximityKit (`FernletConnections`, `FernletSocial`, `FernletProximityUI`), `DiaryStore`, and
`FernletUI` all import it. ProximityKit itself does not: it is a package of its own (from its own
repository since ProximityKit plan step A1.3) that depends on nothing.

That position dictates its three hard rules. First, the S3 privacy wall: because the walled
`AIProviders` and `CloudKitSync` targets import this module, **nothing sensitive may be nameable
here**. The raw cycle types (`CyclePhase`, cycle day entries) deliberately live in
`PrivateHealthStore`, sealed journal text is stripped before the synced blob by
``JournalEntry/strippedIfSealed(in:)`` (a fail-closed memberwise allowlist), Core Memory — which
rides that same synced blob — never holds a journal entry's words: an entry mints an emotion-only
``MemoryNote`` (``MemoryNote/emotionOnly(for:)``, its `FeelingTag` token and no text), and only an
on-device AI summary that passes ``JournalMemorySummaryPolicy`` (bounded, no diagnostic language,
not verbatim, not a prefix, not an excerpt) may give it text (owner decision 2026-09-23); the Home
thought the launch asks the model for is held to the same length and wording screen by
``CompanionThoughtPolicy`` before Home shows it (owner's pick 2026-12-01), friends receive only
the 3-way ``FriendFuzzyState`` fold of `CompanionState` (never a number), and the heart
dead-drop seam (``HeartDropTransporting``) sees only pseudonymous tags and ciphertext. The
HealthKit day-context types are nameable here but never persisted to iCloud: since 2026-09-23 the
storage strip in `FernletPersistence` drops the whole ``HealthDailyContext``, HealthKit's sleep hours
(``HealthDailyContext/healthKitSleepLogHours`` is the provenance marker it reads) and Apple Health
workout imports before any synced write, and this device keeps its copy in a device-local cache.
When adding a type here, assume AI and iCloud code can read it.

Second, forward-compatible serialization. Most of these types ride the CloudKit-synced snapshot
blob or per-day `DayRecord` rows across devices on *different app versions*, and a strict enum
decode of a raw value only a newer build knows would brick the older device into read-only
recovery. ``EnumDecodeCompat`` is the module-wide answer: unknown enum values freeze to a safe
default, the true token parks in a side-channel key and is re-encoded (so a re-save never strips a
newer device's choice), a build that knows a parked token re-adopts it, and explicit local edits
clear the park via `didSet`. ``FernletSettings`` extends the same idea to whole unknown top-level
keys via its ``JSONValue`` parking. The proximity *wire* types decode strictly — tolerance is for
persisted state, not untrusted peers, whose payloads instead pass boundary sanitizers
(`ItemGridTexture.sanitized()`, ``ItemNameModeration``, ``HeartPayload``'s day-key shape check).

Third — new with localization Phase 1, and the rule most likely to be broken by a well-meant edit —
**the TOKEN/DISPLAY fork**. This module now owns a `Localizable.xcstrings` (the package declares
`defaultLocalization: "en"`), which makes it the place where a bulk `String(localized:)` pass does
the most damage if it is applied by shape rather than by role. Every string here is exactly one of
two things and never both: a **token** — a persisted `rawValue`, a mesh wire byte, a word in an AI
prompt, a dictionary key, an export field — which is **English forever**, because it is compared,
decoded, and signed across builds, devices, and processes; or **display**, which is the only half
that localizes. Where one string was doing both jobs it has been forked, the raw value frozen
byte-identical to what already shipped and a separate reader-facing property added beside it:

- ``CompanionEmotion/displayName`` and ``CompanionEmotion/feelingPhrase`` (2026-09-24) — the
  companion's momentary feeling, a presentation layer over the state. Its lower-case raw values look
  even less like copy than the state's, and are exactly as frozen: the widget-publishable six cross
  into the widget process as each moment's `emotionRaw` in the snapshot's emotion timeline, where the
  hand-copied `WidgetCompanionEmotion` re-parses them. The enum is deliberately NOT `Codable`, so no
  persisted or synced model can carry it; see ``CompanionEmotion/isWidgetPublishable`` for which
  five feelings never leave the app and why.
- `CompanionState.displayName` — the raw value is re-parsed by `WidgetCompanionState` in the
  widget extension, a SEPARATE PROCESS reading the app-group snapshot, and is a field of the Coach
  export schema. A translated raw value makes every widget fail that parse and render its no-state
  fallback, with nothing in the app to show why.
- ``CareGroup/label`` — the raw value ("Morning"/"Anytime"/"Evening") is both persisted into
  `PersonalCareTask.group` on the synced settings blob *and* the predicate the checklist filters
  rows with, so translating it renders every existing checklist empty and writes a token the user's
  other devices cannot match. ``CareGroup/init(persistedToken:)`` is deliberately an exact match.
- ``MealConfidence/label`` — the persisted provenance stamp on `Meal.confidence`, forked from the
  English phrases five writers used to store; ``MealConfidence/init(persistedToken:)`` still
  resolves those legacy spellings, which is why that table is read-only and never edited.
- ``MealType/displayName`` and ``WorkoutType/displayName`` — persisted categories that are also the
  vocabulary the meal-parsing prompt hands the model, the input `WorkoutExerciseCatalog.inferType`
  matches against, and fields of the trainer export.
- ``ExerciseHowToCatalog/displayName(for:)`` — an exercise's ``ExerciseTarget/name`` is its identity,
  plan and log text, progression key, prompt vocabulary and coach-plan wire, so it never translates;
  screens draw it through this exact-match lookup (``ExerciseTarget/displayName``,
  ``PrescribedExercise/displayLine``), which also carries each exercise's localized how-to text. That
  text is the workout pack's (`Text-v1/<language>.json`), the one display text this module resolves
  outside its string catalog: ``WorkoutPack`` picks the language this module's strings resolve in
  (``WorkoutPack/textLocalizations``), else English, as the catalog did (LocalizationBoundaryTests, part J).
  The drawn name can change with a pack while the stored one stays: ``ExerciseNameIndex`` holds the English
  names a bundled exercise is and was drawn by, and ``WorkoutExerciseCatalog/normalizedName(_:)``, the key of
  history and preferences, reads each as the stored name (``WorkoutExerciseCatalog/storedName(for:)``). A custom exercise
  of that name keeps it. ``WorkoutPlanLine`` draws a stored lift line with the drawn name.

Two more strings read exactly like UI copy and are not: ProximityKit's `PayloadSummary` `title`, `subtitle`,
and every `extraDetails` key and value are folded into the Ed25519 canonical signing bytes by
`CanonicalSignatureSerializer` *and* render on the RECEIVER's phone (so localizing them would put
the sender's language in someone else's audit trail); and ``CoachPlanTokens``'s frozen muscle and
equipment aliases are an allowlist an unmatched token fails, which is what keeps an imported
exercise inside the user's avoid lists. Inside a package, both `String(localized:)` and SwiftUI's
`LocalizedStringKey` resolve against `Bundle.main` unless `bundle: .module` is passed — and getting
that wrong fails silently, returning the English literal forever — so every call here passes it.
``LocaleTolerantNumber`` is the input side of the same problem: a `.decimalPad` shows the locale's
separator, so "2,5" is what a Spanish, French, or German user types, and bare `Double(_:)` returns
nil and drops the value. `Tests/FernletTests/LocalizationBoundaryTests` is the wall that turns each
of these into a test failure, and `Scripts/sync-string-catalogs.sh` repopulates the catalogs without
opening Xcode (`--check` is the CI form).

Words that describe the user agree with the body profile's Sex answer (``BiologicalSex/termOfAddress``,
masculine when it was never answered), and `AddressedCopy` is where that happens: a translation
marks each such word `^[listo](inflect: true)`, and the helper resolves the key with inflection off
and inflects it for the term it is handed, never the system's Form of Address. It lives here
(since 2026-10-21; FernletUI keeps only the view half, `AddressedText` and the
`fernletTermOfAddress` environment value) because several of its callers are not views: the
planner's session notes are composed at plan time and stored on the logged row, so
``WorkoutLoadContext/address`` carries the user's term into the load pass ("welcome back" and the
max test's safety line agree with it), and the scoring lines and a notification's body are written
by modules with no SwiftUI. Display members here take the term from whoever draws them:
`FeelingTag.label(addressing:)` (Quiet and Tired describe the person who logged them) and
``TrainingSplit/summary(addressing:)`` (Recovery Flow's says how the user should feel). A key built
in a package names its own bundle, `LocalizedStringResource("key", defaultValue: …, bundle: .module, …)`,
because a resource made here defaults to `Bundle.main`.

> Warning: This page named only two rules, and none of the forked types, until 2026-08-20 — the
> whole fork landed without the landing-page update CLAUDE.md requires. The next planned work is a
> bulk conversion of roughly 1,700–2,200 literals to `String(localized:)`, and a contributor who
> read the old page first had no warning that translating a `rawValue` in *this* module is a
> data-loss bug rather than a cosmetic one. If you localized anything here on the strength of the
> old text, re-check it against the list above before shipping.

Cross-device correctness without a server is handled by append-only ledgers with structurally
deterministic row ids: ``CoinEconomy`` and ``MilestoneEconomy`` collapse duplicate-id rows in code
(the storage layer does NOT de-duplicate) through the one shared `Array.deduplicatedByID()` in
`IdentityDedup.swift` — the same primitive `StoreCore`'s per-row services call on every load — so
two offline devices minting the same earn/award converge to a single grant, and reset boundaries
void pre-reset rows without deleting anything.

Concurrency: this target deliberately has **no** `defaultIsolation(MainActor.self)` — everything
is `nonisolated` pure value types, which is both required (the types cross-reference each other's
statics in initializers) and the right portability stance for the shared core. A handful of
immutable constants are `nonisolated(unsafe)` because they are built once and never mutated.
One operational hazard is documented in the repo memory: changing the stored layout of a type here
(enum cases, stored properties) requires a **clean build** — incremental builds can mask
non-exhaustive switches and ship corrupted binaries.

## Topics

### Diary and wellbeing

- ``FernletDay``
- ``JournalEntry``
- `FeelingTag` (declared in `FernletDomainCore`, which this module re-exports)
- ``SleepLog``
- ``SleepQuality``
- ``HygieneItem``
- ``PersonalCareTask``
- ``CareGroup``
- ``MemoryNote``
- ``JournalMemorySummaryPolicy``
- ``CompanionThoughtPolicy``
- ``TierTwoMemoryRecord``
- ``FitnessGoal``
- ``GoalType``
- ``DailyHealthScore``
- ``ScoringWeights``

### HealthKit day context

- ``HealthDailyContext``
- ``HealthActivitySummary``
- ``HealthBodyContext``
- ``SleepStagesData``
- ``HealthCycleContext``
- ``HealthMindfulnessContext``
- ``HealthIntimateContext``

### Nutrition profile and targets

``NutritionTargetCalculator`` is Mifflin–St Jeor × activity, goal-adjusted. Weight Management is
the one goal with a real calorie cut, and it is fenced (2026-09-23): 10% below maintenance by
default (`defaultWeightManagementDeficitPercent`; owner sign-off 2026-09-24, "do 10% as a baseline,
users can change this as afterwards"), never under `deficitFloorKilocalories(for:)` (1,200 kcal
female / 1,500 kcal male, and never under estimated RMR), and never above maintenance. The user may
choose 0–20% in 5% steps: ``FernletSettings/weightManagementDeficitPercent`` (`nil` = the default,
synced like the macro overrides) read through `weightManagementDeficitPercent(for:)`, with
`normalizedWeightManagementDeficitPercent(_:)` enforcing the range at decode, at the setter, and in
the math. The floors bind at every choice; a pinned `calorieTargetOverride` outranks it; there is no
under-18 exception (owner, 2026-09-24). `GoalType.nutritionSummary(weightManagementDeficitPercent:)`
states the value in effect on the goal card.

``MicronutrientGapAnalyzer`` rates a nutrient over a 7- or 14-day window only when that window holds
``MicronutrientGapAnalyzer/minimumDataDayFraction`` of its days with micronutrient data, and measures
intake against those days, never the nominal window (2026-10-16): an unlogged day is unknown, not
zero, and a first day of logging is no gap. The fraction is the owner's dial; at its value of `1.0`
the window must be full, so the gaps that feed the food score, the Home nudge and the AI prompt need
a full week (or fortnight) of data behind them. A tracked nutrient's ``NutrientReference/name`` is
frozen English, because the analyzer copies it into each ``NutrientGap/nutrientName`` and that rides
the persisted derived signals; screens draw ``NutrientReference/displayName`` and
``NutrientGap/displayedName``, which localize from the nutrient's key (2026-10-20).

- ``UserNutritionProfile``
- ``UserNutritionPreferences``
- ``BiologicalSex``
- ``ActivityLevel``
- ``DietaryPattern``
- ``GuidanceIntensity``
- ``NutritionTargets``
- ``NutritionTargetCalculator``
- ``FDADailyValues``
- ``MicronutrientGapAnalyzer``
- ``NutrientGap``
- ``NutrientGapStatus``
- ``NutrientReference``

### Meals and macros

``Macros`` also carries two figures that only make its calories right and are never shown as grams:
alcohol (7 kcal per gram) and ``Macros/fiber``, the fibre inside the carbohydrate (2 kcal per gram, not 4;
the owner's decision, 2026-12-04). ``Macros/kilocalories(protein:carbs:fat:alcohol:fiber:)`` is the one
formula. A ``FoodItem`` works its fibre out from the micronutrients its row states, and a record that may
be a European label is judged by its own calories (``Macros/fiberInsideCarbs(stated:of:statedCalories:)``).
A stored value with no `fiber` key counts all its carbohydrate at 4, which is what keeps meals logged
before the rule at the calories they were logged with.

``Macros`` is whole grams everywhere it is stored and summed: meals, day records, HealthKit, the widget,
exports and targets. Decimal grams (2026-09-29) exist only where a person types an ingredient's
macros ("3.4 g protein"), in ``PreciseMacros``. A ``FoodItem`` keeps them in the additive optional
blob key `preciseMacros`, at tenths of a gram (the precision they are typed and shown at), only
while they are valid, fractional, and round to exactly its `macros` (read them through
``FoodItem/exactMacros``). The invariant that keeps every existing number still:
``PreciseMacros/scaled(by:)`` and ``PreciseMacros/rounded`` reproduce ``Macros/scaled(by:)``
exactly, so a whole-gram food scales to the same integers as before and each consumer rounds ONCE
per ingredient from the exact value (``RecipeServingConversion/scaledMacros(for:)``). A decimal food
scales to tenths first (``FoodItem/scaledPreciseMacros(by:)``), so the whole gram a total counts is
the rounding of the tenth its row shows: "2.5 g" counts 3 g, never 2. Totals stay whole grams. On
the `fernlet.recipe` wire the fraction rides ``SharedRecipeIngredient/preciseMacros``, an optional
key on version 1 that must round, at tenths, to the whole-gram fields; the hash-covered exchange
packet never carries it.

- ``Meal``
- ``MealComponentSnapshot``
- ``MealType``
- ``MealQuality``
- ``MealConfidence``
- ``MealSource``
- ``MealLogSource``
- ``Macros``
- ``PreciseMacros``
- ``MacroTotals``
- ``Micronutrients``

### Meal resolution and AI selection

A ``MealResolution`` carries the recipes the resolver built as offers (``MealResolution/suggestedRecipe``,
``MealResolution/offeredRecipes``) and the ones the person kept in the pre-log review as
``MealResolution/createdRecipes``, the only field a commit mints (2026-10-16), so a quick log that
commits without a review adds no recipe.

- ``MealResolution``
- ``ResolvedMeal``
- ``MealResolutionConfidence``
- ``MealItemSplitter``
- ``FoodSelectionCandidateBuilder``
- ``FoodSelectionCandidate``
- ``FoodSelectionIngredient``
- ``FoodSelectionMealItem``
- ``FoodSelectionPlan``
- ``PreparedDishHeuristic``
- ``AIAnalysisRetryRecord``
- ``AIDestination``

### Food catalog and search

- ``FoodItem``
- ``FoodPortion``
- ``FoodPortionReader``
- ``FoodPortionMeasure``
- ``FoodDataType``
- ``FoodItemSource``
- ``FoodBarcode``

An amount becomes nutrition only through ``RecipeServingConversion``, which fails closed: an amount
it cannot ground in the food's serving or in one of its USDA household portions converts to nothing,
never to a guess. A VOLUME amount (2026-09-30, the ingredient-search round's F1(b)) takes the portion
stated in the requested unit when there is exactly one, and otherwise the food's volume portions'
agreed density: ``FoodPortion/densityAgreement(among:)`` answers with the median-density portion
only when every portion's g/ml lies within ``FoodPortion/densityAgreementTolerance`` (15%) of it, so
butter's cup and tablespoon convert a teaspoon while a banana's sliced and mashed cups refuse. A
GLASS is a vessel, not a measure (2026-11-30): the source sizes it by its own weight (a 180 g pour of
wine) while the unit reads as twelve fluid ounces, so it answers "1 glass" and stays out of the
density another volume unit converts through whenever the food states another volume measure — a cup
or a millilitre of wine is weighed by the row's fluid ounce. A
COUNT stays strict — exactly one portion of that count unit. The amount a tap binds,
``FoodItem/preferredRecipeUnit`` × ``FoodItem/defaultRecipeQuantity(for:)``, carries an invariant
(F1(c)): it converts. The unit the data suggests is kept only when ``FoodItem/tapDefaultConverts(_:)``
holds, else grams, else "1 serving" — so no tap lands on an amount the recipe editor then refuses.
"N servings" is N of the food's declared serving, except where that serving is itself counted in
servings (2026-10-01): a custom editor row (``CustomIngredientUpsert``) and every imported
`fernlet.recipe` line mint a food holding the line's amount as its serving and the whole line's grams
as its macros, so "2 servings" of a food declaring "2 servings" is that food once. Every catalog row
served in servings declares exactly 1, so catalog servings are unchanged.

A portion is read TOLERANTLY (F4a, ``FoodPortionReader``): its leading measure word decides and the
qualifiers go, so "cup, sliced" is a cup and "medium (7" to 7-7/8" long)" a size. "Each" is the
food's one medium portion among several sizes, else its single named count ("clove", "egg", "fruit",
a closed list of frozen English nouns), else the named count its own NLEA/RACC serving names (a
lemon's 58 g fruit) — always a USDA weight, never an estimate. The reader only ADDS conversions: a
portion stated exactly (``FoodPortion/exactRecipeUnit``) answers first, and every exactly stated
answer an earlier build gave is kept. "Each" leads the tap default, so a banana taps to one medium
banana (118 g) and a bare "2 eggs" logs two eggs, not two cups. What a count word leads is set aside
when it is not one of anything (fix round 1): a count unit on a USDA yield ("piece, cooked, excluding
refuse (yield from 1 lb raw meat with refuse)" is a pound's cooked yield, 283 g of pork roast, so
"1 piece" refuses as it did before the round) and a named count holding a part or packaging word
("apricot half with liquid", "small box (1.5 oz)" of raisins) — frozen tokens beside the nouns.

``FoodItemSource`` gained its fourth frozen token, `openFoodFacts`, on 2026-09-24: a barcode product
the user looked up on Open Food Facts (behind the web-nutrition-lookup consent) and kept after reviewing it. It is a user food row — synced with the rest of `foodItems`,
never merged into the bundled catalog — whose values are Open Food Facts contributors', so it is
not `.manual`. Two invariants ride on it: every surface that names such a row's source shows
``FoodItemSource/attributionLine`` (the ODbL notice), which ``FoodItem/dataSourceLabel`` does for
the search rows and, since 2026-10-18 (tracker §2.6), ``Meal/attributionLines(sourceOfFood:)`` does
for a meal logged from such a food (the meal rows, the day detail and the data export); and search
ranks it manual > openFoodFacts > usda > aiResolved, each source on a
distinct priority because the comparators stop at the first differing source. A build that predates
the token reads the row as `.manual` and parks the token (`EnumDecodeCompat`), so a round trip
through an older device loses nothing.

Its fifth, `canadianNutrientFile` (2026-11-13), marks a bundled reference food from Health Canada's
Canadian Nutrient File (FoodCatalog's `FoodCatalogCNF.sqlite` layer). Its
``FoodItemSource/attributionLine`` is the Open Government Licence – Canada notice, carried by
``Meal/attributionLines(sourceOfFood:)`` and the locked-macros card; its search rows read "Health
Canada" through ``FoodItem/dataSourceLabel``. ``FoodItemSource/isBundledReference`` (USDA's rows and
these) is what "a catalog row, never a person's food" now asks, and ``FoodItemSearch``'s comparators
compare source PRIORITIES, so this source shares USDA's tier and a CNF row is ordered with USDA rows by
data type and score. Older builds park the token like `openFoodFacts`. ``FoodDataType`` gained
`supplementalReference` the same day: the search tier of every row of FoodCatalog's generic layers
(FNDDS's survey foods beyond the base, and CNF), below the base's reference tiers and above branded data
for a plain query (``FoodItemSearch/dataTypePriority(_:brandQuery:)``); older builds read it as `.srLegacy`.

``FoodItemSearch``'s comparator has one per-user input, research §26 fix 1.9's
``FoodSearchHistory``: the foods this person has logged, weighted by frequency and recency, read as
its TOP ranking key. It defaults to ``FoodSearchHistory/empty`` on every entry point and
``FoodItemSearch/scoredResults(for:in:limit:stripsStopwords:)`` has no parameter for it at all — so
every confidence gate that reads a score is cold by construction, and the profile can only re-rank
rows the match gate and both floors already admitted. It is derived, never stored: `DiaryStore`
computes it from `recentMeals`.

A score is a RETRIEVAL judgement, and its prefix and substring bonuses reward a typed word found
inside a longer one ("apple" scores *APPLEBEE'S, chili* past ``FoodItemSearch/confidentBindScore``).
So a confidence stamp asks one more question the score cannot:
``FoodItemSearch/nameStatesQueryAsWords(_:query:stripsStopwords:)`` — does the name say every typed
word whole, or its regular plural? The quick-log plan tier (`MealResolutionService.bindConfidence`)
requires both before it auto-commits (2026-09-30, the ingredient-search round's fix round 1). It asks
one more about the AMOUNT when the text named a food and no unit ("honey", "pineapple"): the unit the
tier guessed — a recipe tap's default — must be one serving the data vouches for,
``FoodItem/guessedUnitIsOneServing(_:)``: a volume only on a food stating a single volume measure
(cooked rice's cup, not honey's cup beside its tablespoon), a named item within
``FoodItem/guessedItemMaxGrams`` and ``FoodItem/guessedItemMaxCalories`` (one banana, not a 905 g
pineapple or an 828 kcal stick of butter). Otherwise the plan pauses for review with the bind in place.

The recipe surfaces order their rows differently (2026-09-30, the ingredient-search round's F5, the
owner's call that "for the recipe it's more important to rank the plain ingredients first"). A caller
passing ``FoodSearchRanking/ingredientIdentity`` — the recipe editor's typeahead and the swap sheet,
nothing else — gets ``FoodIngredientIdentity``'s key above every other: a row whose name IS the typed
ingredient (its head noun, plural-aware, read the way USDA and branded names are written) ranks ahead
of a row that only contains the words, so "Sugars, brown" leads the cereals that mention brown sugar.
The standard keys order each side, so a person's own and logged foods still lead the identity group.
For a typed compound ("whole milk", "olive oil") a USDA reference row that writes the modifier as its
kind ("Milk, whole", "Oil, olive") leads the other USDA rows — a level read after history and source,
never above a personal row. A product name (branded, restaurant, scanned) is read as one phrase: a
preposition makes it a composite and a first segment followed by anything but an echo of its words or a
variant word ("Salsa, Mild", "Chocolate Chips, Semi-sweet") is a flavor list, so "Lemon, Ginger Drink"
is not a lemon; a person's own food is read by its first segment ("Chicken breast, grilled"). Every
entry point defaults to ``FoodSearchRanking/standard``, and
``FoodItemSearch/scoredResults(for:in:limit:stripsStopwords:)`` passes it explicitly, so quick-log, the
meal composer, Adjust meal, the resolver and every confidence gate never read the identity key. The key is
off, and the order standard, while the head noun is still being typed.

Among the rows that are the ingredient that order ends on the score, which favours the shortest name, so
a recipe's bare "flour" led with "Flour, 00" (a row with no cup or spoon) and "mozzarella" with the nonfat
cheese. A short hand-picked list, `FoodPlainness.recipeDefaults` (the owner, 2026-12-01 and 2026-12-02),
names the row such a word means: all-purpose wheat flour, whole-milk mozzarella, whole cow's milk, white
granulated sugar, regular mayonnaise and sour cream, plain whole-milk yogurt and whole-milk ricotta, each a
row that states its own cup or spoon. That row is ``FoodIngredientIdentity/namedLevel`` for a query that is
exactly the listed word, so it leads the other catalog rows that are the ingredient (a generic-layer row
too: the base-before-layer rule does not hold it back), below a person's own or logged food, and a pasted line that binds it is a confident bind when its amount weighs on
the row's own data. The standard order does not read the list, and each word on it is the owner's call.

The standard order puts the plain food first for a typed food word (2026-11-29, food search review
finding F1). Data type used to sort above the score, and the base catalog's survey rows are almost all
mixed dishes, so "rice" led with fried rice, "egg" with an egg burrito, "beer" with Beerwurst and
"milk" with a cereal bar and sheep's milk. ``FoodPlainness`` now gives each row a level, read after
history and source and before the data type: the hand-picked default for a word USDA writes another
way ("toast" is "Bread, white, commercially prepared, toasted"); the bare row, whose name is only the
typed words plus USDA's "not further specified" marks or a default-state word ("Milk, NFS", "Beer",
"Apple, raw", "Rice, cooked, NFS"); a row that is the food by its head noun; a dish of it; a row that
says the words whole; and last a row that only holds a typed word inside a longer one, or is a named
product the query did not name ("PAPA JOHN'S 14\" Pepperoni Pizza"). At equal levels survey rows rank
with SR Legacy's, so the score orders them. A generic layer's row that is not bare stays beneath the
base's, except when no base row is the typed dish (``FoodPlainness/rank(level:dataType:layersAnswer:)``,
"chicken burrito"). A typed plural leads with the plain food of its singular unless its own leader is
already the food; a generic layer's variety does not count as that
(``FoodPlainness/reachesTheFood(_:for:)``), so "tacos" leads with "Taco, NFS" and not a regional
"Tacos, barbacoa". The score itself is unchanged, so
``FoodItemSearch/confidentBindScore`` and every confidence gate mean what they did. The key is off
for a brand query, for ``FoodSearchRanking/ingredientIdentity`` and while the last word is still being
typed, where the order is the one before F1.

A typed query that names a brand ranks that brand's rows first (2026-10-29, the targeted brand
fixes). The top key of the comparator is ``FoodBrandAgreement``, above history, so a bar the person
once logged cannot outrank the brand they typed.

Two things count as a brand.

**A restaurant chain from ``FoodBrandLexicon``.** It agrees with a row whose name or brand field
says it.

**A leading run of the query's words.** It agrees with a row whose BRAND FIELD states the run as
whole words, a possessive apart ("amys" states "Amy's Kitchen"). A reference row and a person's own
food have no brand of their own, so their NAME speaks for them. The run is only a brand when at
least two rows say it and 60 % of the rows that have a brand of their own carry it in the brand
field (2026-11-09; it was a fifth of all rows, which read "turkey" in "turkey burger" as Jennie-O
Turkey Store). The count includes the brand's products fetched by brand field
(``FoodItemSearch/BrandFieldPool``), which then join the list.

The key is set only when a caller passes `brandAware`
(``FoodItemSearch/results(for:in:limit:stripsStopwords:history:now:ranking:brandAware:brandFieldPools:)``,
the typed surface). Everywhere else it stays false and the order is unchanged.

``FoodBrandInitialism`` reads a query that opens with a brand spelt in single letters ("m&m's",
"a&w root beer"). The tokenizer drops one-character words, so the catalog finds those rows by exact
phrase instead.

``FoodShortQuery`` (roadmap G1) answers the typed queries under the three-character floor: a few
abbreviations ("pb", "oj", "eg") search the words they stand for, "v8" searches as typed, and anything
else asks for more letters. ``FoodIngredientIdentity``'s branded-category gate (also G1) stops a
flavor-last product in a composite aisle ("Cake Mix Extra Moist Lemon") counting as its flavor on the
recipe surfaces, and ``FoodItem/isPastVerification(asOf:)`` keeps a saved web product from being
reused past its `verificationPolicyDays`.

``FoodSearchVocabulary`` turns the catalog index's words (``FoodSearchTerm``) into an OFFERED
spelling suggestion ("chobanni" → "chobani", "chickfila" → "chick fil a"), never a silent rewrite.

- ``FoodItemSearch``
- ``FoodBrandAgreement``
- ``FoodBrandInitialism``
- ``FoodShortQuery``
- ``FoodSearchVocabulary``
- ``FoodSearchTerm``
- ``FoodSearchRanking``
- ``FoodIngredientIdentity``
- ``FoodPlainness``
- ``MealAmountText``
- ``OnePickPerItem``
- ``SavedRecipeMatch``
- ``WebProductServings``
- ``FoodSearchHistory``
- ``FoodBrandLexicon``
- ``CustomIngredientUpsert``
- ``RecipeNutritionGaps``
- ``RecipeSaveBlock``
- ``RecipeSeasonings``
- ``RecipeCountsNothing``
- ``RecipeCountsNothing/Amount``
- ``RecipeAgreedSize``

### Food plausibility and completeness

Five internal-consistency checks plus a completeness check, run over ONE food record on the device
that holds it — custom foods and scanned labels alike. Pure functions, no persisted surface. The
input type keeps *absent* distinct from *zero*, which is the whole point: a nutrient the scanner
never read must not reach the diary as a claim that the food contains none of it. Every threshold
traces to a published source (Atwater / 21 CFR 101.9, FAO/INFOODS 2012, USDA ARS QC, Rand et al.
1991, Greenfield & Southgate 2003); the file header records which rule came from where, and states
the design boundary that these checks must never be combined with cross-device aggregation of
user-created food records.

- ``NutritionFacts``
- ``NutritionPlausibility``
- ``NutritionPlausibilityReport``
- ``NutritionPlausibilityFinding``
- ``NutrientField``
- ``NutrientSignificanceExemption``

### Recipes

A recipe may be made in parts (2026-09-24): a dressing first, then the salad. ``RecipeComponent`` is
an id PARTITION over the recipe's flat `ingredients` and `steps`, never a copy of them. Nutrition,
scaling, grocery aggregation, logging and every older reader keep working on the flat arrays, and
each row counts exactly once. Read parts only through ``RecipeDefinition/resolvedComponents``, the one
resolution rule: a row no part claims joins the last part, empty parts drop, fewer than two collapse
to a one-part recipe, and at most ``RecipeComponentLimits/maxComponents`` parts are honoured. A one-part
recipe has no `components` key, so its blob and wire bytes are unchanged. On the `fernlet.recipe` wire
the version stays 1. A multipart payload carries the whole recipe in its flat arrays, in part order,
with steps labelled by part (``RecipeComponentWire``), plus an optional count partition
(``SharedRecipeComponent``). An older build reads a flat recipe with section-labelled steps, and a
newer one rebuilds the parts (``RecipeComponentImport``). The labelling separator and every JSON key
are tokens and never localize. Part names are user content (``RecipeComponentNaming`` normalizes
them).

A line chosen as a household amount that only this round's readers convert ("1 each" of a banana,
half a cup of butter beside its tablespoon) is SAVED as the grams it converts to, with the choice in
the line's additive optional ``RecipeHouseholdMeasure`` ("medium", 118 g per one) — 2026-09-30, F4a.
Grams are the only encoding every build and every peer resolves; "1 each" of a banana converts only
where the portion reader knows what one weighs, and an unconvertible line totals a recipe at zero. A
line an older build already reads to the same grams ("1 cup" of a food stating one cup, "2 slice") is
kept as typed (fix round 1), so the grocery list, share text and export still show it. Every path
that mints a recipe line applies the rule: the editor, a substitution fork
(``RecipeSubstitution/substitutedIngredient(replacing:originalFoodItem:with:)``) and a recipe a meal
log creates (``RecipeDefinition/savingHouseholdAsGrams(using:)``, applied where the store commits it).
A fork saved as grams keeps the ORIGINAL line's grams (118 g of banana swaps for 118 g of apple,
"0.65 medium"), and its count is rounded finer than one decimal where one decimal would move it more
than ``RecipeSubstitution/roundingTolerance`` — never to zero (fix round 2). Its measure is read
off ONE unit, not the count: 320 g of onion is 106.7 cloves of garlic, past
``RecipeConversionLimits/maxCount``, and is saved as `320 g` beside "clove" (N-2). A substitute
served by count with no grams form whose matched count does not convert takes its tap default.
The measure is display metadata: nutrition never reads it, the recipe page shows "1 medium (118 g)"
(``RecipeIngredient/amountText``), the editor re-opens the line as "1 each"
(``RecipeIngredient/restoringHouseholdAmount(using:)``), and the `fernlet.recipe` wire carries the
plain grams, so its bytes and keys are unchanged. No new ``RecipeUnit`` token exists or may be added
for it.

The recipe editor's unit menu is built per food (2026-09-30, F4b, the owner's call that the picker may
list USDA's named portions and a badged, editable typical-size table): ``RecipePortionPicker`` lists
the food's own USDA household portions first, each as what ONE is with its grams ("1 medium (118 g)",
"1 cup, sliced (150 g)" — ``FoodPortionReader/householdLabel(of:)``), then the person's own sizes,
then ``TypicalPortionTable``'s USDA typical sizes where the food's data states none of that kind
(a count where it has no count, a cup where it has no volume — "fruit (136 g)" for a Hass avocado,
every weight read from a cited SR Legacy row), then only the units that convert. A unit whose one IS a
listed portion ("each" of a banana is its medium) is folded into it, and the editor holds that choice
as the unit, so the line saves exactly as F4a saves "1 each". Any other named choice is held in
``ManualRecipeIngredientInput/portion`` and saved by ``ManualRecipeIngredientInput/recipeLine(for:)``
as its grams beside a ``RecipeHouseholdMeasure`` — the same encoding, no new token, the wire
unchanged — and re-opens as that choice (``RecipePortionPicker/reopened(_:foodItem:choices:)``). So a
banana's disagreeing cups are a choice between sliced and mashed, not a refusal. The converter never
reads the typical table: quick log, the meal composer and the resolver weigh amounts exactly as before;
only the recipe editor and the web importer's fallback read it. A caption's count agrees with its noun
where the label ends in one (``RecipeHouseholdMeasure/headTakesPlural``: "2 eggs", "2 cups, sliced",
but "2 medium").

The label and unit of a line are frozen English tokens, and a screen draws them through ``RecipePortionWords``
(2026-12-18): "clove" is "diente" or "dientes" in Spanish, by its count. It gives the token back when the language has no
word for all of it, so nothing is half translated, and what it returns is display only. Text that is stored, as a logged
meal's note is, takes ``RecipeIngredient/storedAmountText(locale:)``, which keeps the tokens. A new token the app offers by
itself needs a row in `RecipePortionWords+Table.swift` (`RecipePortionWordsTests`).

F4b fix round 1 tightened four invariants. A row IS a typical-size entry's ingredient only where
USDA files it with that ingredient — a USDA row must sit in one of the entry's
``TypicalPortionEntry/categories`` (fail-closed: a chocolate egg, a sesame or hazelnut butter, an oat
milk, a pasta sauce, a canned potato get no estimate; a person's own food carries no USDA category and
is read by its words alone). A pick of a mass unit keeps the weight of a count, volume or serving —
the banana's "1 each" shown as "1 medium (118 g)" becomes 118 g, exactly as a named portion does
(``RecipePortionPicker/quantity(afterChoosing:standingIn:from:unit:portion:heldGramsPerOne:)``), while
a number typed in one mass unit still follows it to the next. Every path that stops reading a named
portion folds it into grams first (``ManualRecipeIngredientInput/droppingPortion()``), so a portion's
count is never read as grams. And where nothing on the menu counts, the editor asks "How many grams is
one?" (report §6.3 Rung E, ``RecipePortionPicker/Choices/asksGramsForOne``), saving the answer as the
person's own size under the frozen label ``RecipePortionPicker/gramsForOneLabel``. A saved line's
estimate status is worked out again where it is shown (``RecipeIngredient/isTypicalSizeEstimate(using:)``),
so the recipe page and cooking mode keep the editor's "USDA typical size, estimate" with no wire change.
The same is worked out for an imported line whose weight of one is an agreed size
(``RecipeIngredient/isAgreedSizeEstimate(using:)``, ``RecipeAgreedSize``, 2026-12-03): the editor and the recipe page
call it an estimate, and it re-opens as itself. It is known again by exactly the row, label and grams it was saved with
(``RecipeAgreedSizeRows``), so the food's own portions and the person's sizes are never called one; the import holds an agreed
weight that is not listed there as plain grams, so one saved by its label is never remembered as the person's own size.

A recipe pick teaches search (2026-09-30, F9b, the owner's call): when a person types an ingredient
out and chooses a food from below the top of the editor's list, the row carries the normalized words
in ``ManualRecipeIngredientInput/pickedForSearch`` until the recipe is saved, and the app's save
remembers them, so the next recipe search for the same words puts that food first. The field is
in-memory form state only — never on a ``RecipeIngredient``, the synced blob or the wire.

A saved recipe can be an ingredient of another (2026-11-15).
Each recipe has a RECIPE FOOD (``RecipeFood``): a ``FoodItem`` whose `id` is the recipe's `id`, source
``FoodItemSource/recipe``, holding the whole batch counted in servings. A parent's line points at it like
any food, always in servings (``RecipeFood/line(using:servings:id:)``), so nutrition, logging, scaling,
the wire and every older build read it unchanged, and no ``RecipeIngredient`` field is added.
``RecipeNestingGraph`` answers which recipes use which, without recursion: refusals for loops and for
chains past ``RecipeNestingLimits/maxDepth`` (``RecipeNestingRefusal``), the order to refresh recipe foods
after an edit, and the making order of sub-recipe steps. The editor offers recipes through
``RecipeIngredientChoices``; a line can be typed in servings, batches or the recipe's own "Makes" amount
(``RecipeAmountUnit``, ``RecipeYield``), and is saved in servings either way. An amount Fernlet works
out in a unit (a proposed Makes, a line's share of one) is shown as a figure a person would write, whole
grams and millilitres from 10 up (``RecipeUnit/tidyAmount(_:)``). Multipart recipes are
converted once into separate recipes with derived ids (``RecipePartsMigration``), keeping their numbers.
Recipes saved before step tags (a step's method, time range and heat) have their steps read once per
device (``RecipeStepTagsMigration``); the hash-covered exchange packet sends steps without tags and the
nearby `.local` share drops a timer an older build refuses (`RecipeStepTagsWire.swift`).

How much of a dish or product was had (owner 2026-12-03): ``AmountSubject`` says which units a recipe or
product offers (servings always, shares of the whole dish for a recipe, a weight or volume only where the
person's "Makes" or the product's own serving states one, never summed raw ingredients),
``ChosenAmount`` is a number in one of them (one serving until it is changed), ``AmountLadder`` is what −
and + step through, and ``AmountNumber`` writes and reads "1½". A meal logged whole keeps a
``LoggedAmount`` (``Meal/loggedAmount``): words, and where Adjust scales from, never nutrition. It is
optional and decoded tolerantly, so an older device that drops it keeps the meal's numbers right.

A step's method, time and heat (owner 2026-11-30) are read from its own words, English and Spanish,
in code by ``RecipeStepReader``: ``RecipeStepReader/read(_:carriedOven:)`` for one step,
``RecipeStepReader/filled(_:)`` for a recipe's steps (a "Preheat" temperature carried to a later bake,
only missing tags filled), ``RecipeStepReader/reread(_:previousText:preceding:)`` after the person
retypes a step (a tag they changed is kept), and ``RecipeStepReader/mention(of:in:)`` for what a step
does to an ingredient it names (off the heat, flamed, sealed, heated time) — the cooked-alcohol rule's
input. The words are never changed.

A cooked recipe counts only the alcohol its steps leave (owner 2026-11-30): ``CookedAlcohol`` finds the
steps that name a drink line ("wine", "vino") and the heat after them, and reads the share left from
USDA's Table of Nutrient Retention Factors, Release 6 (2007), between its rows, never below 10 %; a drink
no step names counts in full, and a drink logged on its own is never cooked.

- ``CookedAlcohol``
- ``RecipeDefinition``
- ``RecipeIngredient``
- ``RecipeFood``
- ``RecipeNestingGraph``
- ``RecipeNestingLimits``
- ``RecipeNestingRefusal``
- ``RecipeIngredientChoices``
- ``RecipeYield``
- ``RecipeAmountUnit``
- ``AmountSubject``
- ``AmountUnit``
- ``ServingMeasure``
- ``ServingLineGrams``
- ``ChosenAmount``
- ``AmountLadder``
- ``AmountNumber``
- ``LoggedAmount``
- ``RecipePartsMigration``
- ``RecipeStepTagsMigration``
- ``RecipeStep``
- ``RecipeStepSanitizer``
- ``RecipeStepReader``
- ``RecipeComponent``
- ``ResolvedRecipeComponent``
- ``RecipeComponentLimits``
- ``RecipeComponentNaming``
- ``RecipeComponentInput``
- ``RecipeComponentAssembly``
- ``RecipeCookingStep``
- ``RecipeUnit``
- ``RecipeHouseholdMeasure``
- ``RecipePortionPicker``
- ``RecipePortionOption``
- ``RecipePortionWords``
- ``TypicalPortionTable``
- ``TypicalPortionEntry``
- ``TypicalPortion``
- ``RecipeWebImport``
- ``RecipeSourceURLMatcher``
- ``RecipeScaling``
- ``RecipeSubstitution``
- ``IngredientSubstitutionSuggestion``
- ``ManualRecipeIngredientInput``
- ``SharedRecipePayload``
- ``SharedRecipeIngredient``
- ``SharedRecipeComponent``
- ``SharedRecipeComponentContent``
- ``SharedRecipeComponentSlice``
- ``RecipeComponentWire``
- ``RecipeComponentImport``
- ``RecipeImportError``
- ``GroceryAggregation``

### Workout logging

A row on a rowing machine is logged the way the monitor shows it: ``RowingLog`` holds one piece or a
set of pieces (at most 30) with the rest between them, each a time to the tenth of a second and
meters; the /500 m split is always worked out from the two (``RowingClock``), never stored or typed.
It rides on ``Workout/rowingLog`` as an additive optional, and ``Workout/applyRowingLog(_:)`` fills a
whole row's minutes and miles from its totals, so scoring, weekly totals and Apple Health read what
they always read.

Who came along on a walk or a run (household step 4b) rides on ``Workout/cameAlong`` as an additive
optional: the pets' names as shown when ticked, at most ``Workout/maxCameAlong`` of at most
``Workout/maxCameAlongNameLength`` characters (``Workout/cameAlongNames(_:)``), encoded only when set.
It changes no distance, score or coins.

- ``Workout``
- ``PlannedWorkout``
- ``WorkoutType``
- ``WorkoutMode``
- ``WorkoutSplit``
- ``WorkoutPlanSource``
- ``WorkoutIntensity``
- ``HealthWorkoutLevel``
- ``HealthWorkoutLevelReading``
- ``HealthWorkoutLevelSource``
- ``MeasuredHealthWorkoutLevel``
- ``WorkoutActivityType``
- ``RowingLog``
- ``WorkoutPause``
- ``WorkoutRestLearning``
- ``MaxHeartRateLearning``
- ``CardioHeartRateEvidence``
- `SustainedHeartRate` (declared in `FernletDomainCore`, which this module re-exports)
- `LiftHeartRateEasing` (declared in `FernletDomainCore`, which this module re-exports)
- `CardioTargetTally` (declared in `FernletDomainCore`, which this module re-exports)
- ``RowingPiece``
- ``RowingPieceKind``
- ``RowingClock``
- ``MuscleGroup``
- ``BodyRegion``
- ``MovementPattern``
- `Equipment` (declared in `FernletDomainCore`, which this module re-exports)
- ``ExerciseTarget``
- ``ExerciseInputKind``
- ``MovementPlane``
- `ExerciseModality` (declared in `FernletDomainCore`, which this module re-exports)
- ``ExerciseDifficulty``
- ``ExerciseMeasure``
- ``WorkoutExerciseCatalog``
- ``ExerciseHowTo``
- ``ExerciseHowToCatalog``
- ``ExerciseNameIndex``
- ``WorkoutPack``
- ``WorkoutPackContents``
- ``WorkoutPackHowTo``
- ``WorkoutPackAnimation``
- ``WorkoutPackError``
- ``WorkoutSuggestion``
- ``PoolLength``
- ``PoolSwimPlanner``
- ``PoolSwimWorkout``
- ``PoolSwimSet``
- ``PoolSwimPart``
- ``PoolSwimDrill``
- ``PoolSwimStroke``
- ``PoolSwimCopy``

### The workout pack

The exercise catalog is data, not code: ``WorkoutPack`` reads the app's bundled copy of the workout pack
(the `Workouts` folder, from `WorkoutPack/Workouts` in the repository; the format is `WorkoutPack/README.md`),
and ``WorkoutExerciseCatalog`` (catalog rows, area loads, search aliases), ``ExerciseHowToCatalog`` (how-to
entries and text) and the app's animation catalog serve what it read. It is read once, whole: every file
it reads must match the manifest's size and SHA-256, every row must carry tokens this build knows, every
how-to key must have English, the rows must match the manifest's names in order, and no drawn or former
name may be another exercise's. One fault refuses the
whole pack with one audit line (`workout.pack.load.failed`, ``WorkoutPackError/reason``), and the catalogs
are then empty rather than partial. A build without the folder (the extensions) has no pack, silently.
Since build step 3 the app plays the baked motions instead of a live engine: ``WorkoutPackContents/motionData(_:)``
hands one motion file to the app's frame player, checked against the manifest's size and SHA-256 when it is
first played (the 219 motions, 3.4 MB, are not hashed at load), and ``WorkoutPackContents/stillURL(_:figure:)``
finds a still the manifest lists (`Stills-v1/{female,male}/exercise-NNN.png`).

Since build step 4 the same files can also arrive as a downloaded pack. The app offers its folder with
``WorkoutPack/offerDownloaded(lookingUp:)`` before anything reads the catalog (the lookup runs off the main thread, in a ``WorkoutPackOffer``, and the first read waits for it), and ``WorkoutPack/served``, the copy
every catalog reads, chooses once per process: the download when its version is above the bundled copy's,
every file it lists (motions and stills too) matches its hash, and no bundled name is gone or has another animation id; else
``WorkoutPack/bundled``, whole, with one audit line (`workout.pack.download.notUsed`). The download is read
from the app's own clone in Caches, because iOS may replace the original while the app runs; an update is
taken at the next launch. This module downloads nothing itself.

### Workout programming

``WorkoutProgram`` fills each ``WorkoutSlotSpec`` with the best *eligible* catalog exercise. Eligibility
is a requirement, not a score: rep-measured strength work (`ExerciseModality`, ``ExerciseMeasure``)
that shares the slot's movement pattern, its ``MovementPlane`` when both name one, and at least one
primary muscle — otherwise the slot is dropped and the session note names it. Among eligible
exercises the score adds target fit, a tool preference by slot role and ``ExperienceLevel`` (barbell
first for trained lifters' main lifts, dumbbells and machines for beginners, bands and bodyweight as
fallbacks), and an ``ExerciseDifficulty`` fit; only then does the name break a tie. A row marked
``ExerciseTarget/variation`` (an easier or harder step, or a staple's work with another tool — 37 of
the 59 exercises added to the catalog on 2026-10-21, all 22 of the owner's additions on
2026-10-27, all nine of 2026-11-13, both of 2026-11-29, all seven of 2026-12-13, and the Glute push-through of 2026-12-21) competes only where no staple is eligible, or as the supported
variant for a mild injury, so adding variations fills gaps without moving the plans people already
follow. The one exception is an *extra* slot (``WorkoutSlotSpec/isExtra``), where staples and variations
compete on score alone.

Leg days carry isolation slots as upper-body days do (the owner's call, 2026-12-21): Lower and Legs run
Squat, Hinge, Lunge, then **Quads** and **Hamstrings** (Leg extension and Leg curl in a full gym), Calves,
the hip pair and Core. The hip pair, **Adductors** and **Abductors**, is for an intermediate or advanced
lifter in a space with the hip machine, past the level's cap (`WorkoutSlotSpec.beyondCapFor`, `gear`). Quads and Hamstrings are extras: where the space has nothing for them they are left out
without a word (a home gym has no quads isolation), and where only variations or harder staples fit,
the best fit wins (a home Hamstrings slot takes the Hamstring slider curl, not the advanced Nordic
curl). A **Glutes** slot is added last only when the person asks for it — a word of their interests,
sport or today's note is "glute" or "glutes" (``WorkoutSlotSpec/askedFor``; the interest words are
singularized, so "Glutes" also nudges the picks named "glute") — and takes a kickback where there is a
cable or the machine, a Donkey kick elsewhere, rather than the Lateral band walk the staple-first rule
would force wherever there is a band. ``ExperienceLevel/maxSlotsPerDay`` counts lifting slots only,
the core slot and an asked-for slot planned besides (``WorkoutProgram/plannedSlots(_:experience:words:)``),
so a beginner's leg day keeps Quads and Hamstrings and leaves Calves out, and a time budget drops
Glutes, then the hip pair, then Calves, then Hamstrings and Quads before the Lunge (main lifts are never dropped). A variation stretch (the 90/90 hip switch) joins a cool-down only where no staple stretch is
feasible, for the same reason. The trap bar, the sled, the rotary torso machine and the six machines of 2026-12-13 (biceps curl,
lateral raise, shrug, high row, glute kickback, triceps extension) are gear of their own (``GymEquipment``,
ticked by the Full gym preset only), so only a space that has one gets Trap-bar deadlift, the sled
moves, the Rotary torso machine or those machines' exercises. The picker's
`WorkoutExerciseCatalog.search` also matches `searchAliases` (the pack's `Aliases-v1.json`), the names people call a bundled exercise
by ("ab roller" for the Ab wheel); an alias only adds results after the direct matches, so a lookup
that takes the first result resolves as before.
``WorkoutSafetyFilter`` gates equipment on the exercise's tool or any alternative plus every piece of
required gear (a pull-up bar, a bench). Each exercise needs its own gear (the owner's fix e5,
2026-11-10): every bundled machine exercise names its machine, a free barbell lift names the plates
(and the rack where it needs one), and Dip, Inverted row and Ab wheel name ``GymEquipment/dipBars``,
``GymEquipment/lowBar`` and ``GymEquipment/abWheel`` — so one leg press unlocks only Leg press, and
only the barbell itself is a barbell (``GymEquipment/capability``; a Smith machine, plates or a rack
alone no longer unlock a free barbell lift, and Smith machine squat needs only the Smith machine). A
``WorkoutLocation`` saved before each machine had its own row carries no `equipmentListVersion` and is
read once, as it decodes, through ``WorkoutLocation/legacyGearGrant(for:)``: a space that ticked a leg
press or chest press keeps every machine (ticked, for its owner to correct), a ticked barbell keeps
its plates, and the default Full gym with all 22 older pieces gets the whole list. The corrections
that make a space safer are not granted back. The split advances by the last logged split day
(`WorkoutProgram.nextDayIndex(in:recentSessionNames:)`), not by weekday.

The Suggest sheet's "What kind?" (``WorkoutKindChoice``, the owner's picks of 2026-12-02) may override
that day for today only: "Next in my plan" (the default, which the sheet starts on every time) plans
the rotation's day; Full body, Upper, Lower, Push, Pull, Legs, Cardio, Mobility, Chest, Back,
Shoulders or Arms plans that kind from the same session templates, as a one-day split of its own
(`WorkoutKindChoice.offPlanSplit(from:rotationIndex:intensity:recent:)`; full body takes the variant
that spares yesterday's tired muscles most, cardio follows today's energy). Its sessions are marked
`SessionSuggestion.offPlan`, the row it logs carries `Workout.offPlan`, and the rotation reads a day's
names through ``WorkoutProgram/rotationNames(of:)``, which leaves such a row out — so the rotation
waits, and tomorrow still offers the planned day. The 48-hour guard never moves an off-plan pick: it
takes its usual set off the lifts whose muscles are still tired, and the note says so in one gentle
line (``WorkoutKindChoice/tiredLine(for:)``, "Your legs worked hard yesterday — keeping it lighter.")
in place of its own "one set fewer on …".

A pool swim (``PoolSwimPlanner``, the owner's picks of 2026-12-11) is the one session the app draws as a
card to read rather than rows to run. In the plan it is a cardio session titled "Pool swim" whose one
frozen line, "Pool swim - 30 min", is sized to the session length (45 minutes with no limit) and is never
timed by the runner (`WorkoutTimedSessions` leaves a "pool" line untimed) — it logs as
``WorkoutActivityType/swimmingPool``. It comes from "What kind?" (``WorkoutKindChoice/poolSwim``, an
off-plan one-off like the rest) or, for a swimmer — the sport-prep goal with swimming the sport Workout
setup names — from one pool day added to each round of the split after its first half
(``PoolSwimPlanner/plannedSplit(_:profile:goal:)``), every gym day kept. The card's sets are built on the
fly by ``PoolSwimPlanner/workout(minutes:poolLength:intensity:dayKey:)``: an easy warm-up, one drill set,
a steady main set with rest in seconds, an easy cool-down, fitted into the minutes at an easy
recreational pace and varied by date; every distance is a multiple of 50 in the pool's unit, so a whole
number of lengths in the 25 yd, 25 m or 50 m pool Workout setup names (``PoolLength``, synced as
`workoutPoolLength`, 25 yd when unset). ``PoolSwimCopy`` holds the card's words.

A lifting session runs in ``SessionBlock`` order — the owner's layout (2026-10-19): the warm-up
stretch flow (``WorkoutSessionBlocks/warmUpFlow``, 20–30 s holds), activation (the template's core
slot, prescribed light, plus a single-leg balance hold and, for a trained lifter's leg day, 2 × 4
squat jumps), the lifting, any cardio after it, and a cool-down of 45 s holds chosen to cover the
muscles the lifting worked. Every step is a catalog row through the same safety filter. A timed
movement carries `PrescribedExercise.holdSeconds` (its `reps` is the same duration as text, "40 s");
a one-sided step carries `side`. Only the lifting block progresses
(`SessionSuggestion.catalogExerciseNames`), an AI adjustment replaces only the lifting block, and
the plan text a log records summarizes the warm-up and cool-down in one line each
(``WorkoutSessionBlocks/planText(for:)``).

Injuries reach the filter as one ``InjuryLimits`` (`WorkoutProfile.injuryLimits`), combined from
three inputs: the body-area picker (`WorkoutProfile.injuryAreas`, each ``BodyArea`` at an
``InjurySeverity``; frozen tokens with parked decoding, carried at the top level of the settings
blob as `workoutInjuryAreas` so an older build's key parking keeps it through a re-save), the
free-text note read by whole words
(``InjuryNoteMatcher`` — "getting back into lifting" names no back), and the avoided sets older
builds wrote. The picker wins for an area it names; the rest is severe. Severe leaves the area's work
out (its muscles, its movement patterns, and for the spine a loaded bar); mild leaves out only the
heavy end (barbell, advanced, jumps), scores machine, cable and bench-supported variants higher, and
prescribes the area's main lift as accessory work. A Smith machine row is a machine row — the supported
end, by the owner's call of 2026-10-21 — but its bar still sits on the spine, so a spine area counts a
Smith squat as loading it, as it counts a back squat.

Those rules read only tags, so they are the floor. Every bundled exercise also carries a reviewed
record of the areas it loads (``ExerciseAreaLoads``; the catalogue rows' `areaLoads` map of frozen
area token → ``AreaLoad`` token, with one phrase of reasoning each in `areaLoadNotes`, which the app
never reads): weight on the hands or a hard grip for the wrist, hanging and overhead work for the
shoulder, bent-over and carried loads for the lower back, jumping for the ankle and knee. Severe
leaves out every exercise the record names for the area; mild leaves out the ones it marks hard and
keeps the light, supported ones. The record only adds — nothing the floor leaves out comes back — and
an exercise without one (a person's or a coach's own) gets the floor alone, never "loads nothing".
``WorkoutExerciseCatalog/areaLoads(for:)`` finds the record by the frozen name, so ``ExerciseTarget``'s
persisted shape is unchanged. A new catalogue row must ship with a record: `ExerciseAreaLoadTests`
fails without one, and fails when a record says less than the floor. A mild area eases every kept
lift its record names, however lightly (``InjuryLimits/eases(_:)``): accessory treatment, and never a
calibration or a max test.

A limit ends through one switch, "No longer an issue" (``InjuryEasing``, the owner's fix s5,
2026-11-10). `WorkoutProfile.injuryEasingTokens` — the settings blob's top-level `workoutInjuryEasing`,
optional, written only when a switch is on, carried verbatim for a newer build — holds one frozen token
per area: `pending` until the next workout is logged, then that workout's day key. The area is mild
(``InjuryEasingState/easing``) while pending and for ``InjuryEasing/days`` days from that day, then has
no limit at all, from the picker, the note or the older avoided sets; the note's text is never edited.
`WorkoutProfile.injuryLimits(onDayKey:)` is where all four inputs combine.

**A lifting session never falls back to an unfiltered circuit** (the owner's fix s3, 2026-11-10;
`WorkoutProgram+Fill.swift`). When fewer than ``WorkoutProgram/minimumLifts`` safe lifts remain, each
empty slot takes a safe lift for another body area from the same filtered, non-hidden pool, in the
slot's own role, the areas the split trains on its next day taken last, and the note says which area
was worked around. A session still short offers a mobility flow and an easy walk instead, under the
day's own name so the rotation moves on — seated mobility and no walk when a severe ankle, knee or
hip rules walking out (``InjuryLimits/barsWalking``), which also turns a cardio day with no machine
left into seated mobility. ``WorkoutProgram/suggestablePool(in:location:profile:preferences:)`` is the
one pool every surface that picks exercises reads, so a hidden exercise is hidden everywhere.

**"Anything else?" is read for today only** (the owner's fix e3, 2026-11-10; ``WorkoutDayNote``). The
plan sheet's free text used to add a few points to exercises whose name shared a word with it, under a
note that said "Noted: …". `WorkoutProgram.dayPlan` now reads it with ``InjuryNoteMatcher``: a body
area it names is trained around today (the Mild treatment, a muscle word counting as its nearest area)
on top of the saved limits (``InjuryLimits/applying(_:)`` — a saved Severe is never weakened, and
nothing is written to the profile); a time phrase ("short on time", "only 30 minutes") picks a shorter
``WorkoutSessionLength`` unless the caller passes `noteMayShorten: false` because the person chose a
length for this plan; and the name-word nudge stays only where it cannot contradict that (never a word
naming a body part, and nothing from a note that reads as a complaint). The first session's note then
says each thing applied, a sentence each, or that nothing could be applied and where lasting limits are
set (`WorkoutPlannerCopy+DayNote.swift`). The vocabulary is frozen English matching input, like the
saved note's.

The 48-hour guard (``WorkoutRecoveryGuard``) reads yesterday's hard sets
(``WorkoutRecoveryGuard/RecentTraining``, gathered app-side): when today's split day would train
those primary muscles hard again it moves to the next split day that spares them — unless the
overlap is the split's own order, which moving would only push back every pass — and otherwise takes
a set off each overlapping lift, saying why in the note. Overlap that comes only from the previous
split day's accessory slots does not count (``WorkoutRecoveryGuard/counted(_:split:dueIndex:)``: a Pull
day's accessory hinge no longer lightens every Legs day), and a logged Travel-day reset is never hard
training. Recovery and mobility days, and the warm-up,
activation and cool-down, are exempt.

A session's length follows ``WorkoutSessionOptions`` (synced settings with frozen tokens and parked
decoding): ``WorkoutWarmUpMode`` walks the owner's flow in full (exactly as written), short (about four
minutes of it, a subset in its order chosen for the day's worked areas,
``WorkoutSessionBlocks/shortWarmUpSeconds``) or not at all; ``WorkoutCoolDownMode`` keeps or drops the
cool-down; and ``WorkoutSessionLength`` sets a 20, 30, 45 or 60-minute budget. ``WorkoutSessionTime``
times a session by the guided runner's own rule — the plan card's estimate and the run's countdown start
equal, and both count a changeover before each exercise after the first: between two lifts the rest the
runner gives there (the finished lift's own, at least a minute), else about a minute
(``WorkoutSessionTime/changeoverSeconds``; the warm-up and cool-down flows take none); for a row
logged with no minutes, ``WorkoutSessionTime/estimatedMinutes(ofLogged:goal:)`` adds up the row's own
lines the same way, as a floor the exercise score reads and nothing stores or draws — and
``WorkoutSessionBudget`` fits each session into the budget in the owner's order: the short
warm-up, cool-down stretches down to two, accessory work (the jumps, the accessory lifts from the last,
the balance drill), accessory sets, the warm-up ramp cut to its one set nearest 60 % (never to none), then
main-lift sets down to two. Main lifts are never dropped and
nothing grows, so the injury limits and the guard's lighter sets hold; when even the shortest version is
over, the note says how long it runs. A cardio session's descriptor minutes are capped instead.

Supersets and drop sets (2026-12-21). ``WorkoutSupersets`` groups neighbouring lifts under one letter
(A–K, no I; at most six lifts): `PrescribedExercise.superset` holds the letter, the plan line ends with the
frozen cue " (superset A)", the group rests once after each round, and the switch between members is 0–30
seconds (10 by default). ``WorkoutSessionTime`` times a group as one exercise, with one changeover.
``WorkoutDropSet`` prescribes a drop straight after each working set of a rep-counted lift, with no rest: the
weight down to 30–90 % (half by default) for a set number of reps or to failure, cued as
" (drop set: 50%, to failure)". ``WorkoutSupersetPairing`` has the planner pair two opposing isolation
accessories in its own sessions (Leg extension with Leg curl, a curl with a pushdown, hip adduction with
abduction, Pec deck with Reverse pec deck, Front raise with Rear delt fly), always on, whatever the session
length. After "Adjust with AI" it pairs a match with at least one lift new to the session, or any match when
the request asks for a shorter workout or for supersets (`WorkoutAdjustmentRequest.Pairing`, English and
Spanish frozen words); a session edited by hand is never paired again. The hip pair, for an intermediate or advanced lifter and
only where both lifts are loaded and neither is eased for a sore area, also (never on a light day) drops to half the weight, to failure, after each working set.
A planned drop is logged as a row of its own, marked in `ExerciseResult.plannedDrops`: progression, the working weight and the
last-rep note read `ExerciseResult.ownSets`, so a drop never counts as a lighter set the person chose.

Exercise preferences (``WorkoutExercisePreferences``, synced at the top level of the settings blob as
`workoutHiddenExercises` and `workoutExerciseAlternates`, frozen names decoded tolerantly and bounded)
reach every block: an exercise the user hid ("Don't suggest this") leaves the feasible pool, so each
slot falls back to its next eligible pick, a slot only hidden exercises could fill is dropped with its
own note, and the AI adjuster never sees it. A saved alternate ("Always use this instead", one hop)
replaces the planner's pick only when it is in the feasible pool (equipment, injury limits, not hidden),
unused, eligible for the slot, and — under a time budget — no longer than the pick; otherwise the pick
stands silently. ``WorkoutExerciseSwapOptions`` ranks the plan editor's stand-ins. A hand-made custom
exercise (``CustomExerciseDraft``) carries every curation field a catalog row does, so the safety filter
and eligibility judge it the same way; ``CustomExerciseLibrary`` checks the name (not empty, no clash
with a bundled or another custom name) and the shared 500-exercise cap, and deleting one never touches
a logged workout.

Cardio builds up (``CardioLadder``, watch plan step 5, 2026-12-19). Easy cardio, steady cardio and
intervals each have a short list of steps ("Easy cardio - 15 min" to 40; eight one-minute intervals to four
of four minutes), and the plan takes today's from how the last ones went: Easy is a step up, Good twice in a
row is a step up, Tough or stopped early is the same again and twice in a row a step down, and three weeks
off is a step down. It steps up at most once a week for each kind, never past the chosen session length, not
with a sore ankle, knee or hip, and not after a workout whose heart rate was above the target; a light day is
one step down and counts neither way. Nothing is stored: the step is replayed from the logged workouts each
time, so deleting one undoes it. The step is never shown; ``CardioLadder/change(to:entries:)`` only says
whether today is longer or shorter than last time. Built without the logged cardio (`cardio: nil`),
``WorkoutProgram`` keeps the templates' own lengths.

Cardio and mobility lines stay text in the plan — the text is the source of truth, and a session-length
budget caps it — and become timed steps only when a guided run starts
(``WorkoutTimedSessions/expand(_:feasible:)``, roadmap step 4a, 2026-10-20). ``WorkoutTimedSessions``
reads a line strictly (``TimedDescriptor``): "Easy cardio - 20 min" is one steady countdown, "Intervals -
8 × 1 min hard / 1 min easy" is sixteen ``CardioSegment``s of a ``CardioPace`` each, every part after
the first following straight on with no lead-in; "Mobility flow - 15 min" is a stretch session in the
owner's warm-up order with 30–45 s holds (the ``SessionBlock/mobility`` block), "Seated mobility - 15
min" is sitting and lying stretches only (what stands in for a walk a limit rules out), and the rest day's
gentle stretching a short floor stretch that is never the day's session. A line it cannot read with
certainty (drills, a mixed "mobility + walk", "3 rounds") stays the untimed step it was. A finished
run's log folds segments back into their line, and a cardio or mobility session logs as the matching
``WorkoutActivityType`` (HIIT, walking, mixed cardio, flexibility). Where the location has a cardio
machine the person may use, ``WorkoutCardioMachines`` (2026-10-21) has the plan's generic cardio line name
it by its frozen catalog name — "Rowing machine - 20 min easy", rotating among the location's machines by
the split's rotation index — so the runner's step is that exercise (its how-to sheet and its name in the
user's language come with it) and the session logs as rowing, indoor cycling, elliptical, stair climbing or
walking; with no machine the generic line stays. The Log sheet logs the same machines in minutes
(``ExerciseInputKind/timed``). A guided sport session logs the sport
named in Workout setup when Fernlet models it (``WorkoutSportActivity``: pickleball, tennis, volleyball,
golf, hockey, boxing, skiing…, with bare "football" American football in the US and Canada and soccer
elsewhere), else the generic type — as it does for a distance sport, whose gym session is not a run. Each segment's pace aims for a heart-rate zone (roadmap step 4b): ``HeartRateZones`` builds five zones from the person's own maximum heart rate when they gave one (120–220 bpm), else from age by Tanaka (208 − 0.7 × age) or, when higher, the maximum hard cardio has shown (``LearnedMaxHeartRate``, device-only), and, when a trusted resting heart rate is given, by Karvonen's heart-rate reserve (percent of maximum otherwise), and maps easy and steady to zone 2 and hard to zone 4. Pure; the live reading is the app's.

A ``PlannedWorkout`` — planned ahead by the person or put on the calendar by a coach's plan — runs in the
guided runner as written (comparison report idea 17, 2026-10-20). The app reads each line with its own
line parser and ``WorkoutPlanRun/step(for:parsed:location:load:catalog:)`` decides the step: a line the
runner can time stays a descriptor for the expansion above (checked first, since "8 × 1 min" also reads
as eight sets of one), sets × reps and timed holds become counted steps under the catalog's name, and
anything else one step marked done that shows the line. Nothing is filtered or dropped. A weight the line
names is preselected as written (``WorkoutPlanRun/Step/weightAsWritten``); only a catalog lift whose line
names none gets the load engine's suggestion, for the sets and reps as written — on the weights the
space owns and at the person's training age for the lift, as the planner's own sessions are (w6,
2026-11-10: this path used to plan every lift as a beginner's, on no particular weights).

An imported plan can give a lift a tempo (roadmap N15, 2026-12-22). It stays in the plan's line, which the import
writes as "tempo 3-1-1-0"; `LiftTempo.split(_:)` reads it back out, so the line and the tempo are each shown once.
`LiftTempoStyle` says which half a lift begins with and what its halves are called, and `LiftTempoClock` counts a set
for the Apple Watch. The count says where a rep at this tempo would be: it is never logged as the reps done.

The planner's words are localized without touching what it stores (2026-10-20, idea 16). Every session-note sentence is a String Catalog key in ``WorkoutPlannerCopy``, composed in the device's language when the plan is built. The names the planner stores and matches stay frozen English — a session's name is what its guided log is saved under and what the rotation matches, a split's and a location's name are what the trainer export carries, the plan text is what the history parser reads — and screens draw them through ``WorkoutSessionNames``, ``WorkoutSplitDayNames``, `TrainingSplit.displayName`, ``WorkoutSlotNames``, ``WorkoutLocationNames`` (`WorkoutLocation.displayedName`, which a rename field saves back through `savedName(editing:)`) and ``WorkoutPlanLine``. FernletScoring's AI-free fallback workouts are saved under a frozen ``WorkoutFallbackName`` ("Suggested Light", "Mood Reset"), which `Workout.displayedName` draws localized (2026-10-20, Spanish round step 2).

- ``WorkoutPlannerCopy``
- ``WorkoutFallbackName``
- ``WorkoutSessionNames``
- ``WorkoutSplitDayNames``
- ``WorkoutSlotNames``
- ``WorkoutLocationNames``
- ``WorkoutPlanLine``
- ``WorkoutExercisePreferences``
- ``WorkoutExerciseSwapOptions``
- ``CustomExerciseDraft``
- ``CustomExerciseIssue``
- ``CustomExerciseLibrary``
- ``WorkoutProfile``
- ``BodyArea``
- ``InjurySeverity``
- ``InjuryLimits``
- ``AreaLoad``
- ``ExerciseAreaLoads``
- ``InjuryEasing``
- ``InjuryEasingState``
- ``InjuryNoteMatcher``
- ``WorkoutDayNote``
- ``WorkoutRecoveryGuard``
- ``WorkoutSessionOptions``
- ``WorkoutSessionLength``
- ``WorkoutWarmUpMode``
- ``WorkoutCoolDownMode``
- ``WorkoutSessionTime``
- ``WorkoutSessionBudget``
- ``WorkoutSupersets``
- ``WorkoutDropSet``
- ``WorkoutPacingCue``
- ``WorkoutSupersetPairing``
- ``ExperienceLevel``
- ``WorkoutLocation``
- ``LocationTemplate``
- ``GymEquipment``
- ``EquipmentCategory``
- ``WorkoutSafetyFilter``
- ``TrainingSplit``
- ``WorkoutSplitDay``
- ``WorkoutSessionTemplate``
- ``WorkoutSlotSpec``
- ``SlotRole``
- ``SessionKind``
- ``SessionTime``
- ``SplitSpecificity``
- ``WorkoutSessions``
- ``WorkoutSplitCatalog``
- ``WorkoutSplitRecommender``
- ``WorkoutConsistency``
- ``WorkoutGoalStyle``
- ``WorkoutProgram``
- ``PrescribedExercise``
- ``SessionBlock``
- ``ExerciseSide``
- ``WorkoutSessionBlocks``
- ``WorkoutTimedSessions``
- ``WorkoutCardioMachines``
- ``CardioLadder``
- ``WorkoutSportActivity``
- ``TimedDescriptor``
- ``CardioSegment``
- ``CardioPace``
- ``HeartRateZones``
- ``WorkoutPlanRun``
- `LiftTempo` (declared in `FernletDomainCore`, which this module re-exports)
- `LiftTempoStyle` (declared in `FernletDomainCore`, which this module re-exports)
- `LiftTempoWord` (declared in `FernletDomainCore`, which this module re-exports)
- `LiftTempoClock` (declared in `FernletDomainCore`, which this module re-exports)
- ``WorkoutRestGuidance``

### Load-aware progression and plateaus

The owner's spec of 2026-10-19, with round 2's trend and ladder (2026-10-20). Given a
``WorkoutLoadContext`` (each lift's logged sessions as ``LiftExposure``s with their sleep and
readiness flags, recent protein, the calibration state, whether this is a marked deload week), `WorkoutProgram.dayPlan` runs
its lifting picks through a load pass. Everything is derived from the history each time — no stored
estimate — so the same history always builds the same plan.

**Estimate and range.** ``WorkoutLoadEngine`` estimates a one-rep max by Epley with the reps left in
the tank added back (sets of 12 or fewer, three sessions in eight weeks weighted 3:2:1) and sets a
``WeightPrescription`` whose width follows ``EstimateConfidence``: ±10 % low, ±5 % medium, one step
at high, on the equipment's steps. A true single — one rep with nothing left — is its own max, not
Epley's 3.3 % more (w6, 2026-11-10). A session's working weight is the weight most of its sets were
done at (`WorkoutLoadEngine.mostUsedWeight`, w2; a tie goes to the heavier): one mistyped or one
deliberately heavier set never becomes the next suggestion, a set done lighter still keeps the
session from counting as completed, and a top set before back-off sets reads at the back-off weight.
Of several hand-written lines of one lift on one day, the one with the most sets is the session.

**Next session.** Completed → one more rep, or at the top of the range a fixed step heavier and back
to the bottom ("add weight now"; G4: one equipment step on an upper-body lift, one or two on a
lower-body one, landing on the location's own weights) — as often as the lift's training age allows
(G3, ``TrainingTier``: after every successful session in the first six months, after two in a row
from six months to two years (`LoadChange.confirming`), once per four-week block past that
(`LoadChange.blockHold`, whose note says the day the block is up — ``LiftPlan/holdUntil``, w8)). The training age is Workout setup's "How long have you lifted
regularly?" — the existing ``ExperienceLevel``, nothing new stored — raised per lift by how long that
lift has been logged (``WorkoutLoadContext/trainingAge(for:)``); "under 6 months" keeps the trend's
age inferred. Tough or a miss → repeat; a second miss in a row on days with no sleep or
readiness flag → lighter; a third → lighter and a set fewer. A flagged miss (``WorkoutSessionFlag``)
always holds the load and never counts toward a cut (G10, 2026-10-20; `LoadChange.heldAfterFlag`,
its note said as what happened alongside it). A travel day is the flag's third reason
(World-Airports-Spec §13.4, 2026-10-31: `WorkoutSessionFlag.travelDay`, the light day's trims): the
app passes only a per-day yes/no, never a flight, an airport, a time or a place. Two overrides the same way,
or a "too heavy / too light" answer, re-center the estimate on the lifter's picks; a third override
in five sessions asks why once (``OverrideReason``).

**The trend (G1, 2026-10-20).** ``WorkoutTrend`` fits a robust weighted line through each lift's
session scores in log units (``WorkoutTrend/sessionScore(of:in:bodyWeightKg:)``: the top one or two sets with
reps plus reps in reserve at 10 or fewer, 12 at most, averaged; a true single at its weight) and
judges its slope against the person's expected linear-log curve, b about 10 % from an untrained
start and 2.5 % from a trained one (``TrainingTier``, ``TrainingAge``, ``LifterTraits``; zero for a
long-trained lifter over 60, so a steady line there is success). The noise starts at the tier's
prior and becomes the person's own scatter after ten clean sessions. ``TrendState``: progressing,
slowing (a soft note), stalled (the upper 80 % bound of the slope under 1 % per four weeks and
clearly under the expected curve, on three readings in a row), dipping (two clean sessions more
than two typical errors under the line) or too early. A session after a short night, on a light
day or on a travel day (``WorkoutSessionFlags``: 6 h or less, or 90 minutes under the 14-night median) counts at half
weight when it falls short and never toward a stall. The trend restarts when the rep scheme moves
or after four weeks away. A seeded Monte Carlo (`WorkoutPlateauSimulationTests`) holds false
plateaus to 5 % or fewer of histories over 12 weeks, against nearly all of them for the rule it
replaced.

**Plateau (G5).** ``WorkoutPlateau`` reads the trend into a ``PlateauStatus`` — not when overrides
explain it or the lift is on a break — and a stall walks ``PlateauStage`` in order: a fair retest
(the lift first, at least three minutes' rest), a loading change (a short heavier block, or a set
more), a variant beside the lift (which stays, a set lighter), then holding steady with calm,
goal-appropriate options. A dip gets a deload instead: half the sets at the kept load, once. The old
helper-muscle support step is gone; the old ladder's tokens resolve to the nearest new step
(``PlateauStage/resolve(token:parkedToken:)``). The session note gives at most two context lines and
always a plain training option, and names every lift the trend changed today: the first with its
story, a second with what changes on it, the rest as a count (w9, 2026-11-10).

**Assisted machines (w3, 2026-11-10).** On an assisted pull-up or assisted dip the number is help.
``WorkoutAssistedLifts`` is the one list (frozen catalogue names, held to the catalogue by
`WorkoutAssistedLiftTests`); its answer travels as a flag (``LiftExposure/assisted``,
``LiftPlan/assisted``). For such a lift a good session takes one step of help away and misses give
one back (two after a third miss or a long break), with no light-load guard; the least help the
machine gives is the cap (``LoadCap/leastHelp(bottom:)``); the notes say "less help" and "more
help"; the engine keeps no one-rep-max estimate (so no strength check, heavier block or warm-up
ramp); and the trend scores body weight less the help
(``WorkoutAssistedLifts/effectiveLoad(help:unit:bodyWeightKg:)``), so less help reads as stronger.

**A marked deload week (w5, 2026-11-10).** When the person has marked this week as a deload on the
Bodybuilding calendar (``WorkoutLoadContext/deloadWeek``, read by the app only while Bodybuilding is
the goal), every lift repeats last time's weight and reps at about half the sets
(`WorkoutLoadEngine.deloadWeekSets`, `LoadChange.deloadWeek`), nothing steps up, no plateau response
or strength check runs, and each lift with a history is flagged an easier session, so the week
never anchors the next one or reads as the trend. ``BodybuildingDeloadRule`` counts only lifting
sessions toward a hard week (``BodybuildingDeloadRule/isLifting(_:)``).

**What each goal hears (G7, 2026-10-20).** ``PlateauTracking``: wellness, mental health, recovery
and exploring get no plateau notes and no monthly strength test — they track minutes and sessions;
weight management hears only a quiet "strength held" check
(``WorkoutPlateau/strengthHeldStatus(of:unit:today:profile:)``, ``WorkoutTrend/hasEased(_:profile:)``:
weeks of a line falling beyond noise, said as something a calorie deficit can bring, never a push to
eat more); strength and sports prep follow their main lifts' full trend and keep the test.

**Food, as context only (G11–G13, 2026-10-20).** Workout setup's "Use food logs in workout notes"
(``WorkoutLoadContext/foodAware``, the synced `FernletSettings.workoutFoodAware`, on until switched
off) lets the trend story mention food once the logs can be read; food never cuts a weight or speeds
progress, and missing logs say nothing. Protein (``RecoverySummary``) is read against a fixed floor
of about 1.2 g per kg a day, allowing for self-logged intake running about a fifth low, only with
meals on five or more days in each of the last two weeks, beside a stall, a dip or a slowing, never
to weight management, with a doctor caveat for older lifters and kidney concerns. Body weight is
not read: the planner keeps no weigh-in log, and the body-weight trend that once claimed to feed the
notes (G13) was never given a weigh-in and was removed (w10, 2026-11-10; ``BodyWeightSample`` stays
for the Bodybuilding calendar). Before a long, high-volume session the runner may ask one optional
"Eaten in the last few hours?" (``WorkoutFuelCheck``); a "no" holds a shortfall in the later sets
rather than counting it (`LoadChange.heldUnfueled`, ``ExerciseResult/unfueled``) and the trend
scores the top set alone.

**Training focus (G6).** ``WorkoutStrengthFocus``, a synced Workout setup choice: Strength (main
lifts 3–5 reps), Size (6–10 main, 10–15 the rest, a set more past six months on a lift and two past
two years) or Both — the default, the goal's own mix. A Size focus never follows the blocks.

**Age-adjusted copy (G9).** For a lifter of 60 or more the slowing and holding-steady notes say
that holding strength is progress, and a long-trained lifter past 60 expects a steady line.

**Blocks (G2, 2026-10-20).** A trained Strength lifter's main lifts follow ``WorkoutBlocks``: four
weeks of volume (``BlockPhase/volume``, 4 × 6) then four heavier (``BlockPhase/heavier``, 5 × 3),
counted from one fixed Monday so every device agrees (``BlockWeek``). The engine rebaselines each
lift from its estimate at a switch, the session note names the block and its week, and the plateau
trend reads both phases as one line — the backup to the plan.

**Calibration.** ``WorkoutCalibration`` turns the main lift into a submaximal test about every four
weeks for people without a coach plan, a one-set strength check when the estimate is already
trusted, or — opt-in, trained lifters only (`WorkoutProfile.oneRepMaxTesting`) — a true max. On a
day whose time budget can't hold it (under 30 minutes, or the block with the check's rests over the
budget), the check waits for a roomier day and the note says so (N3) — for
``WorkoutCalibration/roomWaitDays`` (14) at most since it fell due
(``WorkoutCalibration/dueSince(_:history:)``); after that a short session takes it anyway and the
time budget trims the rest around it (owner, 2026-12-01). A check can be put off (w4,
2026-11-10): ``CalibrationSettings/askAgainFrom`` — the app's device-local "Not now", written by the
runner's button, a run finished with its test skipped, or the due lift logged by hand — keeps
`WorkoutCalibration.isDue` false until that day, and no check is ever planned within
`WorkoutCalibration.minimumGapDays` (7) of the last. Every step of a planned check carries the
lift's usual working sets (``LoadGuidance/usual``), which "Not now" in the runner falls back to, so
the lift is still trained that day.

**At the heaviest weight (N7).** While a lift sits at the heaviest load its location has, the plan
offers a harder variation — the same work one difficulty step up, a squat may step to a split
squat (``LoadGuidance/harderVariation``) — as the plan editor's first swap; more reps, then a set,
stays the plan. The set is one set (w7, 2026-11-10): the session after it the lift has topped out
(`LoadChange.toppedOut`) and the note names the next harder variation instead of "one more set"
again — or says plainly that there is none — and after that it holds with nothing more said
(`LoadChange.heldAtTop`). A bodyweight lift at the top of its range does the same. The guided runner's lighter and heavier buttons step through the loads the location
owns (``LoadGuidance/loads``, ``LoadLadder/window(around:count:)``; R6): those around the
suggestion, or for a lift with no history the lightest it owns, so a first-time lift starts at the
empty bar or the lightest dumbbell and opens upward (w1, 2026-11-10).

**Weights on hand (2026-10-20).** A location can list the dumbbell pairs, kettlebells, bar and
plate pairs it has (``WorkoutWeightInventory``, presets in ``WorkoutWeightPresets``); every weight
the load pass prescribes there — the range, the easier session, the calibration's sets — is then a
load it can make (``LoadLadder``). Last time's weight from another space is placed on the nearest
load, but never up past the guard: it rounds down instead (30 lb onto 10, 20 and 35 is 20; w6,
`WorkoutLoadEngine.placed`). The light-load guard holds with or without them: when the next
load is more than `WorkoutLoadEngine.lightLoadGuardRatio` (10 %) heavier, or there is none, the
lift adds reps up to three past the range, then a set, then takes the jump (``LoadCap``,
``LoadChange/repsFirst``, ``LoadChange/setFirst``). The weights sync at the settings blob's top
level (`workoutLocationWeights`), where an older build's key parking keeps them; ``WorkoutLocation``
itself now parks a newer build's equipment tokens and keys, and writes `equipmentListVersion`
(optional and additive: a location without it is one saved before 2026-11-10).

**Warm-up sets.** ``WorkoutWarmUpSets`` puts two or three lighter sets in front of the session's
FIRST heavy main lift — a compound main lift on a barbell or dumbbells — when it has a suggested
weight; when that lift can't ramp, no later lift does. A barbell ramp is the empty bar × 8, then
about 60 % × 5 and 80 % × 3; a dumbbell ramp is about 40 % × 8, 60 % × 5 and 80 % × 3 on the
dumbbells the location owns (its ``LoadLadder``), else 5 lb or 2 kg steps. It runs when
``WorkoutLoadContext/warmUpSets`` is on (the synced `FernletSettings.workoutWarmUpSets`, defaulting
on for intermediate and advanced lifters) and the day is not light. Each is a single-set step tagged
`.ramp` like the calibration's, so the log writes "(ramp-up)" and no estimate, plateau check or
weekly count reads it; `LoadGuidance.warmUp` tells it apart for a time budget to cut to one set.
Barbell warm-ups land on loads the plates make: ``PlateCalculator`` over a ``BarbellPlateSet`` (the
standard 45 lb / 20 kg bar and plates, or the location's own bar and plates) says which plates go on
each side, or the closest load it can make.

**One finishing pass for every plan** (the owner's fix s1, 2026-11-10; ``WorkoutPlanFinisher``). The
48-hour guard's lighter sets and the time budget run in one place,
`WorkoutPlanFinisher.settle(_:goal:recentHard:budgetMinutes:)`, which the planner's tail calls for
its own sessions and every edit calls again. "Adjust with AI"
(``WorkoutPlanFinisher/adjusted(_:picks:request:pool:others:context:)``) and the plan editor's rows
(``WorkoutPlanFinisher/finish(_:previous:others:origin:context:)``) first put the lifts in the state a
planner's pick arrives in: a timed movement carries a real `holdSeconds` however its text read
("30 sec"), a lift that loads a mild area is accessory work (never ramped, never a strength check, and
— for a lift that is new to the session — on the accessory sets and reps), an adjustment repeats
neither the activation move nor a lift of another of today's sessions, a kept lift at the same reps
keeps its guidance and any other catalog lift is prescribed from its history on the location's weights
at the person's training age, and the warm-up ramp stands before the first heavy main lift when the
setting is on and the day isn't light — never before an assisted lift. Then the same trim and the
same budget run, and the note is rebuilt from what the pass did: a session's note is carried as
``WorkoutNotePart``s (`SessionSuggestion.noteParts`), so the pass keeps the lines still true, rewrites
the budget's and the 48-hour guard's, drops a line about a lift that no longer stands as it did, and
adds "Adjusted to your note." once. **Invariants:** a session the pass has finished comes back from it
untouched (`WorkoutPlanFinisherTests` finishes generated plans over every split day and a dozen
profiles); an AI reply that leaves fewer than ``WorkoutProgram/minimumLifts`` lifts in a session that
had more is refused; in a hand edit the rows are the person's — none is dropped and no number they
kept is changed; the parts are not written to today's plan file, so a session read back from it has
its note rebuilt from nothing on its next edit. What a request rules out is read in code
(``WorkoutAdjustmentRequest``: "no barbell", "dumbbells only"; English, frozen words) and enforced on
the candidates and on the reply. ``WorkoutAdjustedLoad`` is the pass with no limits, window or budget
in play.

The guided runner prescribes from ``LoadGuidance`` and records an ``ExerciseResult`` per lift on
``Workout``'s additive `exerciseResults` (nil means "completed as prescribed" was never recorded; the
same facts are in the logged text, `ExerciseResult.loggedLine`).

The same record is written after the fact (idea 6): a correction re-records a lift's sets
(`ExerciseResult.record(_:unit:)`), and a lift entered set by set in the Log sheet is recorded the
way a run records it (`ExerciseResult.handLogged(name:sets:unit:equipment:lastRep:)`), each set a
``LoggedSet``. When the sets were not all lifted at one weight the result keeps `setWeights` and its
line spells them out ("(did 8 @ 100, 8 @ 100, 6 @ 95)"); the engine judges such a session at its
heaviest set's weight, and a lighter set keeps it from counting as completed
(`LiftExposure.workingSetReps`). `Workout.replaceExerciseLine(_:with:)` keeps the line in step
with the record. A result parks the keys a newer build adds and writes them back, so a re-save here
never drops them; an older build that drops `setWeights` still has them in the line.

A lift is asked "How was the last rep?" instead of how it felt (2026-12-22): a `LastRepNote`, easy, clean,
slow, or a missed next rep and how far it got. `ExerciseResult.answerLastRep(_:)` writes it with the
`ExerciseEffort` it counts as, so the engine and an older build read the effort as before; an effort
changed without the note wins over it (`ExerciseResult.lastRep`). ``LastRepComparison`` says whether the
same sets went better than last time, and stays silent when they did not. The note never raises a weight:
its one rule of its own is that a miss that got further than the miss before it holds the load and is not
counted (`WorkoutLoadEngine.gotFurther(_:than:)`).

- ``WorkoutLoadContext``
- ``WorkoutLoadEngine``
- ``LiftExposure``
- ``LiftPlan``
- ``LoadChange``
- ``LoadEstimate``
- ``RepScheme``
- ``WeightPrescription``
- ``LoadGuidance``
- ``ExerciseResult``
- ``LoggedSet``
- `LoadUnit` (declared in `FernletDomainCore`, which this module re-exports)
- `ExerciseEffort` (declared in `FernletDomainCore`, which this module re-exports)
- `LastRepNote` (declared in `FernletDomainCore`, which this module re-exports)
- ``LastRepSession``
- ``LastRepComparison``
- ``OverrideReason``
- ``OverrideDirection``
- ``EstimateConfidence``
- ``WorkoutTrend``
- ``TrendState``
- ``TrendReading``
- ``TrendPoint``
- ``TrendProfile``
- ``TrainingTier``
- ``TrainingAge``
- ``LifterTraits``
- ``WorkoutSessionFlag``
- ``SleepFlag``
- ``WorkoutSessionFlags``
- ``WorkoutPlateau``
- ``PlateauStatus``
- ``PlateauStage``
- ``RecoverySummary``
- ``WorkoutCalibration``
- ``CalibrationSettings``
- ``CalibrationKind``
- ``CalibrationSet``
- ``CalibrationStep``
- ``WorkoutWeightInventory``
- ``WorkoutWeightPresets``
- ``LoadLadder``
- ``LoadCap``
- ``WorkoutWarmUpSets``
- ``WarmUpSet``
- ``WorkoutAdjustedLoad``
- ``WorkoutPlanFinisher``
- ``WorkoutNotePart``
- ``WorkoutAdjustmentRequest``
- ``PlateCalculator``
- ``WorkoutBlocks``
- ``BlockPhase``
- ``BlockWeek``
- ``WorkoutStrengthFocus``
- ``PlateauTracking``
- ``WorkoutFuelCheck``
- ``WorkoutAssistedLifts``
- ``BodyWeightSample``
- ``BarbellPlateSet``
- ``PlateLoadout``

### Coach plans

The `CoachPlan` wire schema (Fernlet Coach spec §3.5): a 1-30 day plan authored OUTSIDE Fernlet
and ingested through a review gate. Transport-agnostic — today it arrives via the manual clipboard
exchange, later over the signed `fernlet-coach` mesh — so nothing here knows which pipe it came
down.

Two invariants make this safe to hand untrusted bytes. **Everything is bounded**: `CoachPlanLimits`
caps are enforced during decode, before values are retained. **Enum-valued fields never park an
unknown token** the way persisted types do — freeze/park is the compatibility story for a newer
*Fernlet build*'s bytes, not for a plan author's typo, so ``CoachPlanTokens`` matches against an
allowlist and an unmatched token fails. That strictness is load-bearing for
``CoachExerciseDefinition``, whose muscles, equipment, and movement pattern are exactly the inputs
``WorkoutSafetyFilter`` needs: defaulting any of them would let an imported exercise slip past a
user's avoid list.

A pasted plan is made ready for review first (2026-12-18), in pure steps that invent nothing.
``CoachPlanTextReader`` reads a plan written in ordinary text, taking a line as an exercise only when
it carries both sets and reps and handing every other line back to be shown. ``CoachPlanDraft`` then
turns cardio, sports and classes into activities (``CoachActivityTarget``, read by
``CoachPlanActivityWords``), so a run never has to be defined as a lift, and matches exercise names to
the person's own with ``CoachPlanExerciseMatcher``: a name with one possible reading is renamed and said
so, any other is a question only the person can answer. An exercise its author marks new stays new, and
may bring its own short how-to steps (`ExerciseTarget.howTo`). A plan from Messages skips all of this.

Two schema versions (2026-12-24). This build reads both and refuses a newer one
(``CoachPlan/newestReadableSchemaVersion``), and writes the LOWEST that carries the plan
(``CoachPlan/lowestSchemaVersion``), so a plan without the new keys is byte for byte what it always was.
Version 2 is any plan with its coach's id (``CoachPlan/coachID``) or a structured exercise
(``CoachExercise/isStructured``): a `superset` letter and
its `switchSeconds`, a `dropSet` (`weightPercent`, `reps`), a `block` label, a `backup`
(``CoachBackupExercise``), a `coachVideoID` (opaque, never an address), a `description` or a `weight`
(``CoachExerciseWeight``: a number and `kg` or `lb` as the coach entered them, never converted; in the
imported line as " @ 60 kg", where the guided run reads its starting weight). They are read
leniently whatever version a paste declares, and an exchange packet carries them only under a format
version of its own. An exercise's `catalogID` is read before its name
(``CoachPlan/resolvingCatalogIDs(in:)``), and the coach's own name for it is what screens draw.

**A coach is a UUID, never a name.** Coaches rename themselves, so `coachDisplayName` is only text to show,
and what is stored points at ``CoachPlan/coachID``. A planned workout keeps it in ``PlannedWorkoutCoach``,
with the coach's names for its exercises by the names Fernlet stores. The review, the calendar and the run
draw those; the line, the log, history and the how-to page keep Fernlet's.

What the run needs goes into `CoachExercise.line` as frozen cues, because a planned workout stores text:
the rest and the switch (``WorkoutPacingCue``, " (rest 90 s) (switch 0 s)"), then those of
``WorkoutDropSet`` and ``WorkoutSupersets``. ``WorkoutPlanRun`` reads them back, so a coach's rest,
0 included, reaches the guided run. The range a plan may prescribe is ``CoachPlanLimits/restRange``, wider
than the runner's own editor. The text reader groups lifts under a "Superset:" heading,
by A1 / A2 marks or "… superset with …", and reads drop-set words ("drop to half, to failure").

``CoachPlanSafetyCheck`` says why a prescribed exercise clashes with the person's limits or their
equipment, one localized clause per conflict (``CoachPlanSafetyFlag``). It is pure, takes the exercises the
plan's names mean, and holds a backup to the check its exercise meets; the plan review and a friend's
shared workout both ask it.

The `edits` half is what makes "a coach adjusts my month" possible rather than only "a coach
hands me a new block": `days` proposes new workouts, while ``CoachPlanEdit`` rewrites or removes
ones already on the calendar, targeted by the `PlannedWorkout.id` the trainer export echoes.
Targeting by id rather than day+name is what survives a rename and stays unambiguous when a day
holds two workouts with the same name. An edit can only ever reach a PLANNED row that is still
ahead of today — never a logged workout, which is the guarantee that an import cannot rewrite
what actually happened.

Localization (2026-10-20, Spanish round step 2). Every sentence the decode and validation can show
— `CoachPlanDecodeError.message` and `CoachPlanIssue.detail` — is a whole-sentence key in the
internal `CoachPlanIssueCopy`; `CoachPlanIssue.subject` is never drawn and stays English, and the
vocabularies after "Expected one of:" are wire tokens. The importer's provenance lines are stored
text: ``CoachPlanNoteStamp`` writes them in frozen English, matches them back by their exact shape
(a bare "Day " prefix used to drop the user's own "Day off, knees sore"), and draws them localized
through `PlannedWorkout.displayedNotes` and `Workout.displayedNotes`.

- ``CoachPlan``
- ``CoachPlanNoteStamp``
- ``CoachPlanDay``
- ``CoachSession``
- ``CoachExercise``
- ``CoachBackupExercise``
- ``PlannedWorkoutCoach``
- ``CoachExerciseDefinition``
- ``CoachPlanSafetyCheck``
- ``CoachPlanSafetyFlag``
- ``CoachPlanEdit``
- ``CoachPlanEditAction``
- ``CoachPlanStartPolicy``
- ``CoachPlanTokens``
- ``CoachExerciseTraits``
- ``CoachPlanLimits``
- ``CoachPlanReading``
- ``CoachPlanTextReader``
- ``CoachPlanLooseValues``
- ``CoachPlanDraft``
- ``CoachPlanNameAnswer``
- ``CoachPlanNameMatches``
- ``CoachPlanExerciseMatcher``
- ``CoachPlanExerciseMatch``
- ``CoachActivityTarget``
- ``CoachPlanActivityWords``
- ``CoachPlanIssue``
- ``CoachPlanDecodeError``

### Companion and appearance

The companion is called Sprout. ``CompanionName`` is where that name comes from: the person's own choice, or
``CompanionName/standard`` ("Sprout", never translated) when they have none, read as
``FernletSettings/companionDisplayName``. "Fernlet" is the app's name and never the companion's.

- ``CompanionName``
- `CompanionState` (declared in `FernletDomainCore`, which this module re-exports; its words are an extension here)
- ``CompanionEmotion``
- ``CompanionAppearance``
- ``CompanionBodyStyle``
- ``CompanionPalette``
- ``CompanionAssetColor``
- ``CompanionAccessory``
- ``CompanionClothing``
- ``CompanionSideItem``
- ``WorkshopData``
- ``TextureEntry``
- ``TextureTag``

### Custom items and the clothing shop

- ``CustomizationItem``
- ``ItemSlot``
- ``ItemGridTexture``
- ``ItemDesigner``
- ``ItemDesignPalette``
- ``ClothingShopLimits``
- ``ItemNameModeration``
- ``ReportReason``
- ``ModerationEntryKind``
- ``ModerationLedgerEntry``
- ``ClothingModerationLimits``
- ``ModerationEconomy``
- ``BanEvidence``
- ``ModerationBanRecovery``

### Coins and milestones

- ``CoinLedgerKind``
- ``CoinLedgerEntry``
- ``CoinEconomy``
- ``MilestoneEventKind``
- ``MilestoneLedgerEntry``
- ``MilestoneEconomy``

### Friends, hearts, and closeness

- ``FriendFuzzyState``
- ``FriendStatePayload``
- ``HeartPayload``
- ``HeartGlowMath``
- ``HeartDropRecord``
- ``HeartDropTransporting``
- ``HeartDropWireLimits``
- ``FriendInteractionDayCounts``
- ``ClosenessMath``
- ``CloseSlotState``
- ``CloseSlotAssignment``
- ``FriendPhotoPayload``
- ``FriendPhotoSessionMetadata``
- ``FriendPhotoSessionParticipant``
- ``FriendPhotoManifestPayload``
- ``FriendPhotoManifestEntry``
- ``FriendPhotoRequestPayload``

### Group Activities

- ``ActivityLimits``
- ``ActivityDescriptor``
- ``ActivityParticipant``
- ``ActivityRosterSnapshot``
- ``ActivityJoinToken``

### Proximity wire and audit

Fernlet's proximity vocabulary and records. ``PayloadType`` and ``ProximityCapability`` are the
tokens FernletConnections reads into `ProximityNamespace.fernlet`'s vocabulary, which is where
ProximityKit's core takes every token from; ``ProximityMode`` is the session mode Fernlet persists on
its trust records and session logs, whose frozen raw values label Fernlet's connection policies, which is
how FernletConnections reads a session's back; ``ProximityTrustedPeerRecord`` and ``TrainerAuditEvent`` are the trust records and
audit rows Fernlet's `ProximityTrustVault` (FernletConnections) keeps and the snapshot persists: a
coordinator's audits arrive converted from ProximityKit's own `ProximitySessionAudit` by
FernletConnections' one conversion, while the vault builds its block, revoke and report rows itself
and the app builds the row for a pasted coach plan (`CoachPlanImporter`); and ``ConnectionSessionLog`` is
the session log the app's inspector builds from ProximityKit's own inspector values. ProximityKit
names none of these types and does not depend on this module, and `ProximityNamespaceBoundaryTests`
holds it there: ``PayloadType``, ``ProximityCapability``, ``ProximityMode``,
``ProximityTrustedPeerRecord``, ``ItemNameModeration``, `TrainerAuditEvent` and
`ConnectionSessionLog` are named nowhere in its code (Fernlet's typed view of the signed envelope's
token, which reads ``PayloadType``, is FernletConnections'). Fernlet's own modules name them freely: `FernletSocial`'s
presence, heart dead-drop and session hearts read ``ProximityTrustedPeerRecord``, its mesh features
register and send their payloads under ``PayloadType`` tokens and advertise and check
``ProximityCapability`` tokens, the dead-drop titles its envelope with a ``PayloadType`` token,
presence advertises the hearts ``ProximityCapability`` and the activity manager caps its names
under ``ItemNameModeration``; and `FernletConnections` reads the tokens into the vocabulary and
keeps the records. The generic types
an envelope carries (`PayloadEncryption`, `PayloadSummary` and its `DateRange`) and the session's
role and ranging mode are ProximityKit's own.

- ``PayloadType``
- ``ProximityCapability``
- ``ProximityMode``
- ``ConnectionSessionLog``
- ``ProximityTrustedPeerRecord``
- ``TrainerAuditEvent``

### Household transport seam

The seam between the household core (`FernletHousehold`, household steps 2a and 2b) and whatever carries
a household's sealed records between its members' phones. It lives here because both sides can see
this module and neither may see the other: `FernletHousehold` must never import CloudKit, and
`CloudKitSync` must never import `FernletHousehold` (`S3BoundaryTests` holds both), the same shape as
the heart dead-drop's ``HeartDropTransporting``. Everything on the seam is opaque: a record's name is
an HMAC, its payload is padded and sealed before it gets here, and a member is 16 bytes, so no row,
key, kind or name crosses it in the clear. ``HouseholdTransporting`` has four calls: a fetch, a
settle, an arrange and a save. A fetch reads and never changes who may read; arrange, which the core calls after
a reading and only from a device that may, sets the readers of this person's shelf to exactly the
plan's list, and says whether it could: after a block nothing goes up until it has. A fetch takes a ``HouseholdTransportPlan`` (who may read this person's shelf, as
``HouseholdShelfPeer`` values, and whose shelves to read) and answers with a ``HouseholdFetchResult``:
one ``HouseholdShelfChanges`` per shelf, each with a ``HouseholdShelfState`` (readable, unreachable,
or gone) and its ``HouseholdSealedRecord`` values. A save writes records to the person's own shelf
and answers with a ``HouseholdSaveOutcome``: what was saved, what the shelf refused because it held
another version, and a ``HouseholdSaveFailure`` when it stopped early. The core never assumes a
delivery is complete, ordered, single or prompt, and never reads an absence as a removal. A settle says
that what a fetch handed over is written down on this device; until then a carrier keeps its reading
positions where they were. The plan also carries the names of the person's own zones
(``HouseholdOwnZoneNames``), which every device of theirs works out alike.

Two more things cross here since step 2b, both the person's own rather than the household's. The
**drawer**, private household things that follow a person between their own devices and never go through
the household, has a carrier protocol (``HouseholdDrawerCarrying``) and a record type of its own
(``HouseholdSealedDrawerRecord``), so nothing that carries a shelf can be given one. The **account**
(``HouseholdAccountKeeping``) is what is done once for a whole account and never for one device: what it
listens for (``HouseholdListening``), and what a person who is out on every device leaves behind
(``HouseholdGoing``). The carrier and the keeper are `CloudKitSync`'s (`HouseholdCloudTransport`,
`HouseholdCloudAccountKeeper`). ``HouseholdBuild`` says whether this build has households at all: it does
since 2026-12-17 (step 2e), and set back to `false` it is the off switch. Its `catchesUpInPerson` says the same of the
radio and the switch by which a household's devices catch up nearby (step 3a), on since the same day.

- ``HouseholdTransporting``
- ``HouseholdSealedRecord``
- ``HouseholdShelfChanges``
- ``HouseholdTransportPlan``
- ``HouseholdFetchResult``
- ``HouseholdSaveOutcome``
- ``HouseholdShelfPeer``
- ``HouseholdShelfState``
- ``HouseholdSaveFailure``
- ``HouseholdOwnZoneNames``
- ``HouseholdBuild``

### Household drawer and account

- ``HouseholdDrawerCarrying``
- ``HouseholdDrawerZone``
- ``HouseholdSealedDrawerRecord``
- ``HouseholdDrawerPlan``
- ``HouseholdDrawerState``
- ``HouseholdDrawerChanges``
- ``HouseholdDrawerSaveOutcome``
- ``HouseholdAccountKeeping``
- ``HouseholdListening``
- ``HouseholdGoing``

### Settings and navigation

- ``FernletSettings``
- ``SensitiveVisibilityResolution``
- ``SensitiveSurfaceVisibility``
- ``AIStatus``
- ``JSONValue``
- ``FernletScreen``
- ``FernletShortcut``
- ``HomeWidget``
- ``ConnectionInspectorMode``

### Age assurance

- ``AgeAssuranceRecord``
- ``AgeGate``
- ``AgeGateVerdict``
- ``AgeAssuranceProvenance``

### Serialization and privacy screens

- ``EnumDecodeCompat``
- ``DiagnosticLanguage``

### Localization and typed input

The display halves of the forked enums are documented on their own types (see the third hard rule
above); this section holds the module-level helpers that have no other home.
``MacroGramEntry`` is the typed-grams rule for macro fields: it parses through
``LocaleTolerantNumber`` (either separator), stores tenths of a gram, and displays in the locale's
separator with no grouping, so every prefill parses back to the value it came from.
``RecipeQuantityDisplay`` writes the quantity or serving size beside those grams in the same
separator (up to two decimal places), so an es/fr/de row never mixes "1.5" with "3,4".
``AlcoholStrength`` is the "Alcohol %" rule for a hand-made drink (2026-11-30): the strength
printed on the bottle becomes grams of alcohol for the row's amount, which only add to the food's
calories and are never shown.

- ``LocaleTolerantNumber``
- ``MacroGramEntry``
- ``AlcoholStrength``
- ``RecipeQuantityDisplay``

### Languages (localization Phase 3)

``FernletLanguage`` names the languages the language-sensitive engines know by their frozen ISO
codes, and ``FernletLanguage/app`` is the one the app's interface resolved — app-supported by
construction, since a bundle resolves only a language it ships. The on-device model's prompts read
it (AIContext's `AIPromptLanguage`).

A ``LanguagePack`` is one language's MATCHING vocabulary — unit words, meal connectors, protected
dish names, plural rules — every key folded (``LanguagePack/folded(_:)``) and every value a frozen
English token, so a pack changes what Fernlet reads, never what it stores or shows ("2 tazas" stores
`cup`). The food engines read the packs of ``InputLanguages/current`` (English plus the app's
language): ``RecipeUnit/normalized(_:languages:)`` over ``RecipeUnit/englishSpellings`` (the one unit
table; the recipe line reader builds its unit words from ``RecipeUnit/spellings(languages:)``),
``MealItemSplitter``, and ``FoodItemSearch/matchVariants(for:)``. The two keyword screens read every
pack at once, whatever the interface language (``LanguagePack/all``): ``DiagnosticLanguage`` adds each
pack's clinical stems and whole words (and folds accents), and ``ItemNameModeration`` each pack's
blocked stems and whole words — the privacy policy's clinical-language claim holds in Spanish too. A
new language is a
`LanguagePack+<Language>.swift` and one line in ``LanguagePack/pack(for:)``; `LanguagePackTests`
checks every pack is filled and folded.

- ``FernletLanguage``
- ``InputLanguages``
- ``LanguagePack``
- ``RecipeSourceWords``
- ``PluralRule``

### Addressing the user

`AddressedCopy` resolves catalog copy whose translation marks the words that describe the user,
inflected for ``BiologicalSex/termOfAddress`` of the effective profile. `LocalizationBoundaryTests`
part I fails any marked key read by `String(localized:)`, which keeps the markup verbatim, and part
I2 pins every user-gendered key to an addressed reader: the key's literal must sit inside
`AddressedCopy.string(_:addressing:)` / `AddressedCopy.attributed(_:addressing:)` (or FernletUI's
`AddressedText`), never `String(localized:)`, `Text(LocalizedStringKey)` or `AddressedCopy.plain(_:)`;
every literal `.masculine` in shipping code is pinned with its reason; and a
`LocalizedStringResource` built in a package must name `bundle: .module`.

- `AddressedCopy` (declared in `FernletDomainCore`, which this module re-exports)
