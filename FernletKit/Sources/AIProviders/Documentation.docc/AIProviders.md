# ``AIProviders``

On-device AI providers for Fernlet's food, recipe, and workout features — the walled consumers of
Apple's FoundationModels, reachable only through typed, de-identified context payloads.

## Overview

This module is one of the two **walled consumers** on Fernlet's S3 privacy wall (the other is
`CloudKitSync`). Its position in `FernletKit/Package.swift` is the enforcement mechanism: its
dependency list is exactly `AIContext`, `FernletDomainModel`, `FernletScoring`, and `FoodCatalog` —
no `Private*` store appears, so no sealed type (`CyclePhase`, `JournalNarrative`,
`MenstrualNarrativeRepository`, `PrivateMediaStore`, …) is even nameable here. Building with
`DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR` (see `Scripts/spm-wall-check.sh`) turns a forbidden
`import PrivateHealthStore` into a hard build error. The only path from sensitive data to a model is
the typed, `Sendable` payload DTOs in `AIContext` (`FoodSelectionPayload`,
`WorkoutAdjustmentPayload`, `IngredientSubstitutionPayload`, `RecipeExtractionPayload`,
`JournalSummaryPayload`) — the de-identification contract. When editing this module, never add a dependency edge; if a type you
need is unreachable, that is the wall working.

The module contains five Foundation-model "stages" plus the production capability probe. Every stage
follows the same shape:

1. **Candidates built in code.** The caller (or ``WorkoutAdjustmentCandidateBuilder``) assembles a
   numbered pool of real catalog entries — foods from `FoodCatalog`, exercises already filtered by
   `WorkoutSafetyFilter` — so safety and validity constraints are enforced *before* the prompt exists.
2. **Gate check at the dispatch point.** Each model call routes through `FernletAIGate` (from
   `AIContext`) immediately before dispatch: it caps by device capability, applies the daily
   sleepy/resting budget, and charges exactly one call. A gate fallback returns `nil` (or, for recipe
   import, throws a typed error; the workout adjuster answers a ``WorkoutAdjustmentReply`` that says
   whether AI is off or the call could not be made just now, so the app can tell the person why
   nothing changed) so the caller runs its deterministic path — every stage has one.
3. **Guided generation.** The prompt is answered into a private `@Generable` schema
   (`FoundationMealSelection`-style shapes). Guided generation guarantees shape, never validity.
4. **Code-side binding.** The response carries candidate *numbers* or food *names*, which code
   re-binds to real catalog entries — unknown numbers dropped, duplicates deduped, quantities and
   sets clamped, results capped. The model contributes judgment and world knowledge only; it never
   emits a food, exercise, macro, or number that persists unchecked. The workout adjuster's binding
   (``WorkoutAdjustmentCandidateBuilder/resolved(_:candidates:)`` over plain ``WorkoutAdjustmentPick``s)
   sits outside the FoundationModels gate so it is tested with made-up replies, and its candidate pool
   already leaves out what today's limits and the request itself rule out ("no barbell" is read in
   code by `WorkoutAdjustmentRequest`, never left to the model).
5. **Audit.** Every dispatch outcome (succeeded / fell back / error class) is recorded to
   `AIAuditLog` with the payload kind and included *field names* — never content. Session errors are
   audited, then rethrown.

``FoundationJournalSummaryModel`` is the one stage whose payload carries journal text, and it bends
the shape above in two deliberate places (owner decision 2026-09-23: a journal entry is summarized
into Core Memory, never copied). There is no candidate pool — the model writes a short note of its
own — so step 4 is an ACCEPTANCE test instead of a binding: `JournalMemorySummaryPolicy` (in
`FernletDomainModel`) rejects a reply that is empty, runs long, uses diagnostic language, or
reproduces the entry verbatim, as a prefix, or as an excerpt, and a rejected reply is audited as a
fallback and dropped. And it dispatches at the payload's pinned `light` tier as ambient work, so it
never leaves the device and yields to the sleepy band. It has no retry by design: a retry record
would have to hold the entry, and the retry queue rides the synced blob. The app-side caller has
already stored the entry's emotion-only memory before it asks, so every `nil` here leaves exactly
that.

``RecipeWebImporter`` is the one place the module touches the network: an SSRF-guarded, bounded
HTTPS fetch of a user-supplied recipe page, preferring the page's own JSON-LD structured data (no
model call at all) and falling back to gated on-device extraction. Its error enum encodes the
distinction deferred queues rely on: a *transient* daily-budget fallback
(``RecipeWebImportError/aiBudgetExhausted``, clears at midnight) versus *persistent* device
incapability. A persistent fallback names the reason the person can act on
(``RecipeWebImportError/forFallback(_:availability:)``, 2026-11-30): Apple Intelligence turned off
(``RecipeWebImportError/appleIntelligenceOff``), still downloading
(``RecipeWebImportError/modelNotReady``), or not in the app's language
(``RecipeWebImportError/languageNotSupported``); only an iPhone that cannot run it at all hears
``RecipeWebImportError/modelUnavailable`` ("not available on this device"). It also owns the app's only
recipe-image HTTP path (owner decision 2026-08-09, reversing the 2026-07-16 "no external image
fetch" tester decision): ``RecipeWebImporter/extractedImageURL(from:sourceURL:)`` pulls the page's
main food-picture URL from the already-fetched HTML (JSON-LD `image` first, OpenGraph/Twitter meta
fallback — no extra request), and ``RecipeWebImporter/downloadImage(from:userAgent:maxBytes:)``
downloads image bytes under the same SSRF/redirect guard plus an `image/*` MIME check and an
oversize-aborting byte cap. Import itself never downloads the image — only user-present app paths
do (see `Docs/No-Tracking-Wall.md` §4b), and the app-side caller owns sealing and storage.

When a page publishes no nutrition label, the importer estimates macros from its ingredient lines
against the local USDA catalog (a cold, machine-generated search — no history, no curated alias). Since
the ingredient-search round's F11 the line reader takes its unit words longest first and requires a
unit to end where it ends ("2 large eggs" is two eggs, not two liters of "arge eggs"); a count or size
word binds "each" only on a row with a count portion; a bare count ("1 lemon") tries "each" too and
otherwise counts one serving only where that serving is one item (a label serving, FNDDS "1
sandwich"), never an SR row's 100 g reference amount; a Unicode fraction ("½ cup", "1½ cups") folds
to ASCII before the amount is read; and a line that still cannot be counted — including one that opens
with an amount but whose unit word or name cannot be read — is skipped and counted, never silently
and never voiding the page: ``ImportedRecipe/uncountedIngredientCount`` carries how many lines the
estimate left out, and the saved recipe shows it beside its macros. A line the bound row's own data
cannot weigh (2026-09-30, F4b) is weighed by the USDA typical size of the ingredient that row IS
(`TypicalPortionTable`): "3 cloves garlic" on the RACC-only raw garlic row is 3 × 3 g, "2 cups
all-purpose flour" on the RACC-only flour row 2 × 125 g. A row that is not the ingredient (a chip
cookie for "chocolate chips", a cereal bar for "milk") gets no typical size, and the line stays left
out. Such a line is COUNTED AS ESTIMATED (F4b fix round 1): ``ImportedRecipe/estimatedIngredientCount``
carries how many lines leaned on a typical size, and the saved recipe says so beside its macros, so an
estimate built partly on curated sizes never reads as one built on the rows' own data.

Two pieces of that guard are deliberately PUBLIC so the app-target product importer can reuse them
rather than grow a second, drifting copy (2026-08-18): ``RecipeWebImporter/isSafePublicHTTPSURL(_:)``
classifies a host (private/loopback/link-local literals rejected in every spelling — decimal, hex,
octal, IPv4-mapped) and ``RecipeWebImporter/RedirectValidator`` re-applies it to every redirect hop.
Reuse, not relocation: they stay here rather than moving down to `WebScrapingKit` because the
no-tracking wall pins the set of shipping files allowed to name `URLSession` to exactly three, and
because moving the predicate would break the API the recipe importer's own tests pin. Honest limit,
worth restating wherever this is described: it rejects private *literals*, not a public hostname
whose DNS answer is private — neither importer resists DNS rebinding.

Concurrency: the target sets `defaultIsolation(MainActor.self)`, so the provider enums are
MainActor-isolated; pure value types (``WorkoutAdjustmentCandidate``, ``ImportedRecipe``) and the
testable binding/parsing helpers are explicitly `nonisolated`. The module holds no state and
persists nothing — every entry point returns a value to an app-side caller, which owns storage.
Capability rungs beyond the on-device model (Private Cloud Compute, BYOK) are iOS 27 APIs and
report unavailable via ``SystemLanguageModelCapabilityProvider``, the single slot-in point for them.
The same provider maps the system model's unavailable reason (not eligible, Apple Intelligence off,
not ready) onto `OnDeviceModelAvailability` for the app's Settings row, and applies the language gate,
``OnDeviceModelLanguage`` (localization plan §5.1): a ready model that does not support the app's
language is `languageNotSupported`, so every call site takes its deterministic path. Each provider's
instructions append the line its payload's `AIPromptLanguage` gives — the reply language for the
journal memory line, the "keep these fields English" line for food selection, substitution and the
adjuster — and are byte-identical in English. `RecipeWebImporter`'s ingredient-line reader takes its
unit words from `RecipeUnit.spellings(languages:)` (FernletDomainModel's one unit table) plus the
active language packs' count words and connectors, so a Spanish recipe page's "2 tazas de harina"
reads as 2 cups of "harina".

Note: three further AI files (`FoundationDishDecomposition`, `FoodProductWebImporter`,
`LaunchPreparationService`) still live in the app target — they need app-side helpers a package
cannot import — and are held sealed-free by the `Tests/FernletTests/S3BoundaryTests` grep-wall until
their helpers are extracted.

## Topics

### Meal food selection

- ``FoundationFoodSelectionModel``
- ``FoodSelectionAvailability``

### Ingredient substitution

- ``FoundationIngredientSubstitutionModel``

### Workout adjustment

- ``FoundationWorkoutAdjustmentModel``
- ``WorkoutAdjustmentCandidateBuilder``
- ``WorkoutAdjustmentCandidate``
- ``WorkoutAdjustmentPick``
- ``WorkoutAdjustmentReply``

### Journal memory summary

- ``FoundationJournalSummaryModel``

### Recipe web import

- ``RecipeWebImporter``
- ``RecipeWebImporter/RedirectValidator``
- ``ImportedRecipe``
- ``RecipeWebImportError``

### Pasted and shared recipes

Recipe text a person pastes, and a page, caption or photo shared to Fernlet from the share sheet
(owner picks 2026-11-30), both open the manual recipe editor pre-filled and unsaved.
``PastedRecipeReader`` reads text (the on-device model, else line by line) and binds each line to a
catalog food in code. ``SharedRecipePageReader`` turns a shared page into the same draft: the page's
own schema.org recipe data when it has some (no model call), else its visible text cut to the part
around its ingredients. A page's or caption's own nutrition comes back as a ``SharedPageLabel`` to
show beside the totals Fernlet works out; it never replaces them. A page shared from Safari is read
from what Safari already loaded, so no request is made; ``SharedRecipePageReader/fetchPage(_:)`` is
the guarded fetch for a bare link from another app.

- ``PastedRecipeReader``
- ``PastedRecipeDraft``
- ``PastedIngredientLine``
- ``PastedIngredientRow``
- ``PastedIngredientMatch``
- ``SharedRecipePageReader``
- ``SharedPageRecipe``
- ``SharedPageLabel``

### Device capability

- ``SystemLanguageModelCapabilityProvider``
- ``OnDeviceModelLanguage``
