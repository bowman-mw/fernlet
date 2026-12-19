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
5. **Time limit.** The one model call runs through `AIContext`'s `AIModelDeadline` (state-machine
   map 2026-12-01, `ai-provider-call#2`; owner's pick): 45 s to read a recipe or product page (the
   pasted and shared readers, the link importer, the picture-parts helper match), 20 s for a swap or
   "Adjust with AI", 30 s for the journal memory line. A call that runs over is cancelled, audited as a
   fallback, and handled exactly as a model error.
6. **Audit.** Every dispatch outcome (succeeded / fell back / error class) is recorded to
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

``FoundationMealPhotoReader`` is the one stage that takes a picture (owner, 2026-12-12).
The app hands it one upright `CGImage` and a `MealPhotoPayload`; it opens no photo store and runs only at
the `picture` tier, on `SystemLanguageModel.default`. It names foods and guesses grams; the app binds them
to the catalog and limits them. "No food" is an answer, and every other failure sends the caller to Vision.
`MealPhotoPrivacyTests` keeps it the only file that makes a model attachment.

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
``RecipeWebImportError/modelUnavailable`` ("not available on this device"). Since 2026-12-01
(`ai-provider-call#1`, owner's pick) the model reads only the 4,000 characters around the page's
ingredients heading (``SharedRecipePageReader/recipeWindow(of:limit:heading:)``, the cut a shared page
already had), not 12,000; a page that still overflows the model's context says so in its own words
(``RecipeWebImportError/pageTooLong``: paste the recipe's text instead), and a call past its time limit
is ``RecipeWebImportError/timedOut`` (``RecipeWebImportError/forModelError(_:)``, which reads the
system's error through `AIModelFailure`). The model reads the page as it reads pasted text (2026-12-12): the same schema, with instructions
of the page's own (menus, comments and other recipes are skipped), and the answer goes through the same
checks, so a line not on the page is dropped, one the model left out comes back, the servings count only
when the page states them, and the steps are the page's. Until then such an import was always one serving
with no steps, its whole nutrition a portion's. The deferred-link
queue also waits, without spending one of a link's tries, on a model still getting ready and on Apple
Intelligence turned off (`shared-recipe-queue#0`). It also owns the app's only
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
Since 2026-12-02 the estimate names a line's food with the same matcher as the pasted recipes, and counts
no respelled or shortened wording: nobody reviews it.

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
Capability rungs beyond the on-device model (Private Cloud Compute, BYOK) have no adapter yet and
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

### Meal photos

- ``FoundationMealPhotoReader``
- ``MealPhotoReading``
- ``MealPhotoAnswer``
- ``MealPhotoFood``

### Ingredient substitution

The ingredient goes to the model in a cook's words: ``PlainFoodName`` turns a catalog name round ("Egg,
whole, raw" is "egg"), because the older on-device model refuses the catalog's. A proposal that is the
replaced food itself is dropped, and the answer is capped in length (2026-12-12).

- ``FoundationIngredientSubstitutionModel``
- ``PlainFoodName``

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
own schema.org recipe data when it has some (no model call), else its visible text, its line breaks kept
(2026-12-12), cut to the part around its ingredients. Such a text is read as a page and not as a paste: the
model gets the link import's instructions for a page, and what either reader takes from the menu, the
comments or a list of other recipes is left out by where it stands (`RecipePageRows`). Since 2026-12-19 that holds with or
without a method on the page, an ingredient whose amount, unit and food stand in blocks of their own is put back on one
line first (`RecipeSplitAmounts`), and with AI off the recipe is named after the page's own title, never its menu. With AI off, a page with no
ingredients heading must state a weight or a volume to be a recipe. Pasted text is read as before. A page's or caption's own nutrition comes back as a ``SharedPageLabel`` to
show beside the totals Fernlet works out; it never replaces them. A page shared from Safari is read
from what Safari already loaded, so no request is made; ``SharedRecipePageReader/fetchPage(_:)`` is
the guarded fetch for a bare link from another app.

Which food a line binds is decided by `RecipeFoodMatcher` (2026-12-02), and only a row that IS the food
is bound: the person's own answer, the hand-picked plain food, a generic row whose name says every word
whole and whose head noun is the food's, in the state the line says, or a packaged product named by the
words alone. A misspelt word is corrected to the reference rows' words, and words that do not name the
food may be left out; such a match, and any packaged one, is a row to check. When nothing qualifies the
line stays unbound. The amount is weighed by `RecipeLineWeight` on the food's own data (or the same food's
other USDA row); a count nothing weighs stays a count of "each" and is never servings of 100 g. The
typed search and the editor's typeahead read none of this.

The owner's picks come before any search (2026-12-03): `RecipeApprovedFoods` holds the words of four approved lists
and the owner's own few, 3,035 of them, 2,945 of which name a row ("courgette", "chickpeas", "rice"; 90 count nothing), which a state the line says
still overrides, and
`RecipeAgreedSize` (FernletDomainModel) what one of a thing weighs that the row states no weight for ("1 head
garlic"), always a row to check. Mussels, clams, wings, ribs, oxtail and a whole chicken bought by weight count the
owner's share of it that is eaten (`RecipeEdibleShare`), an estimate. Half a pound or more of beans or peas with no word of a can, or of being cooked or
dried, is the dry row, to check, as soaked ones are at any amount; a can's own size with no can said is the drained can
(`RecipeDryPulses`). A seasoning blend or a sweetener without calories counts nothing: its line binds no food and
is not one nothing matched (`RecipeCountsNothing` in FernletDomainModel, the one rule the totals' warning
reads too). So does a spice no row is of, the third list's 1,463 words, and for every list only in little of it
(`RecipeCountsNothing.Amount`: two tablespoons, 15 g, a few pieces): more of one, or a packet, is searched like any
other line, to check; the top of a range decides. Sweeteners count nothing at any amount. Only the food's own words are read,
never across a sign (`RecipeLinePieces`), and a real food named beside one ("stevia or honey") is never lost
(`RecipeLineBeside`). The person's own answer and their own food of the same name come before the picks; an answer whose
row says another state, lean or animal than the line is one to check.

A row of the generic layers binds like any other when it is BARE for the words (`FoodPlainness.bareFloor`), a
regional food named whole, or one of the owner's picks; the layers' other rows only when nothing else names the
food, each one to check: `RecipeLayerRule`, one gate with one switch, the owner's decision of 2026-12-03. A kind written behind a comma or in brackets ("milk (2%)", "yogurt (Greek)")
is put in front and read again (`RecipeLineKinds`, a closed list; a preparation never triggers it); so is any other tail that
may name a food ("cheese, cottage", `RecipeLineTails`), and when no row says it the plain one is to check. What a line says
of its food that the name leaves out is read before the match (`RecipeLineRereading`): leftover or cold rice is cooked,
popcorn kernels are unpopped, "red or green grapes" are grapes, and the bracket of half a pack says how much it is.
A unit of weight or volume before a food is never part of its name ("250 grams flour" is no gram flour), "whole" before
wheat is the kind, and a bracket behind a name nothing names is its other name (`RecipeLineNames`). A row the line's own
words rule out by its numbers answers nothing (`RecipeRowRefusals`): a dry polenta for "cooked polenta", a can for "dried
borlotti", a full-fat feta for "fat free feta", dairy for "coconut yogurt", and a reference row that states no carbohydrate.
A size in inches picks the portion of those inches, else the row is to check (`RecipeLineInches`). A short word is
respelled only by two letters swapped or one doubled, or beside a food word of its line: "smen", "maida" and "pisco" are
names of their own (`RecipeFoodSpelling`).

What the first round got wrong and said was sure is now one to check or right (2026-12-03). A can's written size on
a row of drained food is the owner's drained weight in proportion (`RecipeDrainedCan`); a bare cut is of its usual
animal, a plant food is never meat, fat stated as fat chooses the lean, and stock by the cube is dry. A cup the row
weighs far from USDA's own, a heaped spoon, a shell or bone weighed as meat, a food left to a choice and a word read
as another are doubts (`RecipeLineDoubts`). A spoon or cup the row cannot weigh takes the measure of the plain food of
its kind, or for a thin liquid its volume as water (`RecipeBorrowedWeight`): an estimate, which the row says. When
nothing names the food, its colour, its origin, its brand or what it is kept in is left out (`RecipeFoodAttempt`'s
`relaxed`), always one to check. Words for its taste, age, texture or make are left out however many stand together ("sweet
brown miso paste", `undescribed`), never when a row, the owner's words or a product of other nutrition says they make another
food.

With AI on, the model decides which lines are ingredients, the name and the steps; amounts, units and
foods are read in code from the lines it quotes, its own food is only a second wording, and its servings
are kept only when the text states them (`PastedRecipeGrounding.swift`, 2026-12-02).

A line nothing matched keeps the amount and unit it states on its unbound row, so "Make a recipe for
it" opens with that amount as the new recipe's Makes.

A text's lines are prepared once for every reader (`RecipeTextPreparation`, 2026-12-03): headings in the
wordings posts use them, a card's times ("Prep: 15 min", `RecipeTimesCard`) told from a method's heading,
a note on its own line kept as that line only, an amount alone on its line or after
its food put with it, a part's name with no colon marked when something confirms it, and a recipe told in
sentences put back whole (`RecipeNarrative`, which also reads the foods out of them). Preparing a prepared
text changes nothing.

Nothing is lost on the way (2026-12-03): every line of a text ends as the name, the servings, a heading, an ingredient, a
step or a note, and only a closed list of lines is left out: macros and a label's figures, requests, credits, tags and
wishes, and the buttons, votes and scales of a page (`RecipeCardLines`). A line no rule claims is a step in the method and
a note anywhere else. A note keeps its place among the lines behind a mark of its own (`RecipeLineText.noteMark`), so the
readers step over it and no note moves a step; a block of notes, equipment or nutrition ends at a heading, a numbered line,
a food before the steps, or a blank line with an instruction behind it. A line that opens as an instruction
(`RecipeLineKind.isInstruction(_:)`) is a step whatever amounts stand in it; measured foods that come back behind the method
open a list again. A reading that finds no ingredient is tried again as told sentences and as a run-on text before nothing
is said.

A rule that cannot tell leaves a line as it stands (2026-12-03). A label and its amounts are a part only in a list, never
behind the method, under notes or on a servings line; a card's "Method: Oven" is a note; a bracket behind a count is the
weight of the lot unless it says each, is a container's label or a hyphened size; a food whose first word is a verb too
("Cream, to serve") stays in its list; and only the end of a text can be a sign-off. A run-on list is read food first only when its marks say so and none stands
before an amount (`RunOnFoodFirst`): that it ends on a figure proves nothing. A weight behind a count is the food's own, a
label in lower case or with a dash heads its list, what stands around a title ("Vegan · 1 pot · 50 minutes", a rating, a byline)
is no food, and a second amount is added only where it adds. Labels head parts when three lines of one food each are
written so and none is a food with its amount alone ("Chicken: 2 lbs, sliced thin" is chicken), and a line that holds two
measured foods is never a request, whatever it opens on. A weight behind a count that says each is of one
("4 chicken breasts, 150g each"); of "X or Y" the first is taken whole unless its words only say which of the second's food
is meant ("red or green grapes" is red grapes, "blueberries or chocolate chips" blueberries); a score ("7/10"), a ratio ("per
1/4 cup"), a cut size ("1\" dice") and a plan of meals ("5 dinners for the week") are no amounts, and macros and credits are
kept as notes (2026-12-04). How a line is typed is put right
before anything reads it (`RecipeLineForms`): a food written as a tag, a copied link, dots before an amount, a mark no list
uses, an emoji that is the food.

A method written as one paragraph of three sentences or more is one step per sentence, in the writer's words
(`RecipeMethodSteps`, owner 2026-12-03): remarks and one- or two-word sentences stay with the step before them, and a method
already in steps stays as it is. Two amounts of one food on a line ("1 cup / 240 ml", "2 sticks (226 g) butter", "225 g, 8 oz
flour") are one amount and its alternate, and a smaller unit of the same system behind the first is added to it
(`RecipeTwoAmounts`). In a text that lost its line breaks a sentence also ends where the next one clearly begins
(`RecipeMethodSteps.unmarked(_:)`). What a stretch of the method is called ("Prep Work:") stays in front of its first step,
and a block of credits or sources is notes, never a name.

An ingredient the recipe itself says how to make out of one food ("80 g amber flakes", "For the amber flakes, crumble a
milk chocolate bar") is weighed as that food when it has no sure match of its own (`RecipeMadeFoods`, owner 2026-12-03):
always one to check, the line and the steps as written, never of two foods, never across recipes.

Every line is plain before a pattern sees it (one space between words,
`RecipeLineText.line(_:)`), one of more than 400 characters is prose, and a match takes a bounded number of
steps, so no text keeps a reader long. A line that names several foods is several ingredients (`RecipeLineSeveral`), each
with the part of the line that is its own, which reads the same again. The line parser makes an amount
plain first (`RecipeLineAmounts`), reads a package that states its size, a counted thing, the juice of a
fruit and a second amount (`RecipeLineMeasures`, `RecipeCountNoun`), and takes the food's name clean of
its preparation, notes and brand, with its state beside it (`RecipeLineFoods`).

The importer's line parser, which every reader here uses, names a line's food by its first comma
segment ("chicken, boneless skinless" names "chicken"). A line that OPENS with a list of descriptors
is the exception: "600 g skinless, boneless trout fillet suitable for eating raw" names the trout
fillet, not "skinless" (`RecipeWebImporter.foodSegment(of:)`), and what a food is "suitable for" is
left out of its name.

- ``PastedRecipeReader``
- ``PastedRecipeDraft``
- ``PastedIngredientLine``
- ``PastedIngredientRow``
- ``PastedIngredientMatch``
- ``SharedRecipePageReader``
- ``SharedPageRecipe``
- ``SharedPageLabel``

### A shared Instagram or TikTok post

When the person shares a post from Instagram or TikTok into Fernlet, the app asks that site for the
post once and reads it in tiers (owner picks 2026-11-30; `Docs/No-Tracking-Wall.md` §4b). The request
is the app's (`App/Fernlet/RecipePostClient.swift`, one of the pinned HTTP-client files); this module
holds the parts that make no request. ``RecipePostLink`` says which site a shared link belongs to and
gives the address to ask for, with every share parameter cut (`igsh`, `utm_…`, `_r`, `_t`), an
Instagram post's code, and which addresses mean the site turned the request away.
``RecipePostPage`` reads the pages the two sites answer with into a ``RecipePostContent``: the
caption (Instagram's `og:title`; TikTok's page data in its phone and its desktop layout), a
carousel's or photo post's picture addresses at 1080 wide, and the address of TikTok's spoken-words
file. It takes a picture or file address only on the site's own file hosts, so a page cannot name a
third host. ``RecipePostCaption`` puts the lines back into a caption that arrived on one line (the
phone layout's, cut by where each piece stands: `RunOnCaption`, and by which way its list is written,
`RunOnFoodFirst`; a numbered step stays whole, and the run
of tags a caption ends with is dropped) and keeps the lines of one that has them (2026-12-03),
finds a caption's link to the creator's own website, takes the words out of a WEBVTT
spoken-words file, and, for a caption that lists the ingredients and gives no steps, keeps the
stretch of that speech that is the method, sentence by sentence
(``RecipePostCaption/spokenSteps(inSpokenWords:)``, owner pick 2026-12-02). Those sentences are
written as steps by ``SpokenStepWriter`` (owner picks 2026-12-02): ``SpokenStepText`` keeps the ones
that name a cooking action, an amount, a time or a heat and takes the talk off their fronts, the
on-device model writes each one short when the quiet helper can run (``SpokenStepPrompt``, one
sentence at a time), and a step it writes is used only when it passes the check against its own
sentence (``SpokenStepText/refusal(of:for:context:)``); otherwise the trimmed sentence stands.
``SpokenStepText/dishName(caption:spokenWords:helperName:)`` names the dish from a title the caption opens with or from its tags, with no
model; ``SpokenStepText/postName(read:isHelper:lines:steps:caption:spokenWords:)`` settles that name with the
title the line reader took and the dish a hook names, the one that says more of the recipe first (2026-12-03). Comments are never read (neither page carries any) and the video is never
fetched. The result goes through ``PastedRecipeReader`` and the pictures reader below, as shared
text and shared pictures do.

- ``RecipePostSite``
- ``RecipePostLink``
- ``RecipePostPage``
- ``RecipePostContent``
- ``RecipePostCaption``
- ``SpokenStepText``
- ``SpokenStepPrompt``
- ``SpokenStepWriter``
- ``RecipeTextTranslation``
- ``TranslatedRecipeText``
- ``TranslatedRecipeLine``
- ``TranslatedSpeech``
- ``RecipeTranslationNote``
- ``RecipeTranslationOutcome``
- ``RecipeTranslating``
- ``RecipeTranslatorStanding``
- ``RecipeTranslationMismatch``
- ``AppleRecipeTranslator``
- ``RecipeSourceLanguage``
- ``RecipeTranslationPlan``
- ``ForeignRecipeText``
- ``ForeignRecipeLine``
- ``RecipeTranslationCheck``
- ``SpokenSteps``

### A recipe in several pictures, as linked recipes

A creator's carousel spreads one dish over several slides (a sauce, a herb oil, a slide of steps, the
plate), and a caption can do the same with part headings: "For the sauce:", a name in decoration
marks ("~caramelized onions~"), or, among the ingredients, a bare line straight before an amount that
repeats the dish's own name ("Mac 'n Cheese" under "French Onion Soup Mac 'n Cheese"). Any other bare
line is a part's name only when something confirms it (`RecipeBareHeadings`, 2026-12-03): the same name
under the steps, capitals or no bullet unlike the lines around it, a paragraph of its own, or a word
recipes head their parts with; a word that is also a food ("Salsa", "Slaw") needs more, and is an
ingredient when no other part is named. Owner picks 2026-11-30:
each part that a later line uses becomes its own saved recipe, and the dish uses it as an ingredient
(`Docs/Recipes-As-Building-Blocks-Design-2026-11-15.md`). Everything in this group works
with the model off, and all of it but the helper match in step 3 is pure, device-free code; the app
owns Vision, the parts screen and saving.

1. ``PictureRecipeText`` turns the positioned lines read from ONE picture (``RecognizedTextLine``:
   text plus a normalized box, origin top-left) into that picture's recipe lines
   (``PictureRecipeLines``): screenshot clutter dropped (text much smaller than the main text, the
   clock, a "3/9" counter, like / comment / follow furniture, a bare @handle), fragments on one row
   joined, and a wrapped line joined to the line it continues. A line wrapped when the next line's
   first word would not have fit after it, measured against a right edge that two lines reach or that
   mirrors the left margin; an ingredient line only takes a lower-case continuation; prose with no
   full stop also takes one. A title never joins an ingredient, and two list items never merge.
2. ``RecipePartsReader`` reads ``RecipeTextBlock``s (one per picture, or one per headed group from
   ``RecipePartsReader/blocks(fromText:languages:)``, which returns nil unless a text has two headed
   parts that each hold an ingredient line, or one behind the dish's own list) into a ``RecipePartsReading``. A method
   keeps its written order (`RecipeMethodGroups`, 2026-12-03): its steps go to the parts only when every name over them is
   a part's, in the parts' order, with nothing before the first; else they are the dish's, each name in front of its step. Each block with ingredients
   goes through ``PastedRecipeReader`` on its own (the model when AI is on, else line by line; the
   4,000-character cut is per block). A part's title is its heading, else its first short line with
   no amount; "Makes about 1 litre" is read as the part's Makes and never as servings; a block with
   steps but no ingredients joins the part before it, unless they tell the whole dish (2026-12-03).
   A picture of tips is the notes of the part before it, one that states the servings gives the
   dish's and is no photo, a cover's one line names a first part with no name of its own, and any
   other picture with no recipe text is a candidate for the dish's photo. No ingredient line is
   parsed here: the pasted reader and the web importer's line parser do that.
3. Links are FUZZY by the owner's rule ("herb oil and dill oil are named differently, but mean the
   same thing"): a line in a later part is compared with each earlier part's title words and its
   ingredients' food words, plurals folded. "90 ml dill oil" links to "Herb oil" when that part
   uses dill (shared head noun plus one of its ingredients); "prepared buttermilk sauce" links to a
   part whose title ends in "buttermilk" (a word that points back plus the title's head noun). A
   short fixed table reads short forms and spelling variants as one word ("garlic mayo" names
   "Roast garlic mayonnaise"), and an amount worded as a batch ("1 batch pizza dough") is a cue
   with which a shared generic head noun is enough, unsure. Without that cue a
   generic noun alone (oil, sauce, dough) never links, and a line that is simply one of the part's
   own raw ingredients is that food. Water or a liquid ("pasta water", "reserved liquid") is the pot's
   and links only to a part its own words name ("poaching liquid"). Each ``RecipePartLink`` says whether it is sure; unsure ones
   are still proposed for the person to confirm.

   Words cannot link the same thing under another name ("3 tbsp green sauce" and a part titled
   "Salsa verde"). So when AI is on and the gate dispatches, the reader makes ONE more on-device
   call after the rule links, the quiet helper match (owner-approved 2026-11-30;
   `RecipePartHelperLinks`). It follows the module's stage shape. Code builds the question: the
   earlier parts by number (title and ingredient foods) and the still-unlinked lines by number, at
   most 10 parts, 8 foods each and 30 lines, every text cut short and kept on one line. The model
   answers, per line, the number of the earlier part it uses, or 0. Code checks every answer: the
   line and the part were asked about; the part comes earlier than the line's own part and neither
   is left out; two different answers for one line give none; a line that already carries a link is
   never touched; and a line that is simply one of that part's raw ingredients by the linker's own
   word folding ("300 g sushi rice" against a rice part made from sushi rice, "dill, to garnish"
   against a herb oil made with dill) is that food. Every accepted match is an UNSURE link, on, so
   roles and the plan follow it as they follow a rule link. The prompt carries only recipe text
   the person just shared, and the call is audited as a `RecipeTextParsePayload` (the prompt's
   character count, never its text). The gate is consulted last, so nothing is charged when there
   is nothing to ask; AI off, a resting gate, a missing model or a failed call leave exactly the
   rule links. The model call is a seam, so tests feed a stand-in answer; a line code cannot refute
   ("2 tbsp olive oil" pointed at a chilli oil made with sunflower oil) is kept, unsure, for the
   person to turn off.

   A line that names a food of the catalog by itself then loses such a link (2026-12-03,
   `RecipePartsReading.droppingHelperLinks(onFoodsOf:)`, called by the app after every parts and dishes
   reading): on real posts the model tied butter, a cucumber and pasta to a part. A line that names none
   ("90 ml dill oil", "3 tbsp green sauce") keeps it, and the rules' own links are never touched.
4. A ``RecipePartsReading`` is plain value types the parts screen edits through its own mutating
   functions: rename a part, join it with the part above, leave it out, switch it between the dish
   and its own recipe, turn a link off or point it at another part. A ``RecipePart``'s role follows
   its links (used by a line: its own recipe; else the dish) until the person chooses one.
5. ``RecipeLinkPlan`` is the recipes a reading makes, in saving order: sub-recipes first (one that
   another uses before its user), the dish last, every dish part merged in picture order. Each
   sub-recipe carries a proposed Makes (`RecipeYield`, mass or volume): what the part states, else
   the sum of its ingredients of the using line's kind (mass or volume) in the sub-recipe's OWN
   unit, the one those ingredients are written in (the one carrying most of the sum where they
   differ), tidied to a figure a person would write (`RecipeUnit.tidyAmount`): an oil made from
   250 ml of oil makes "250 ml" although the dish takes "2 tbsp" of it. A user that takes 90 % or
   more takes the whole batch, and Makes is then the amount its line states. ``PlannedRecipeUse``
   marks each row that is another planned recipe and how much of it the row uses, in the unit of
   Makes; ``PlannedRecipeUse/servings(ofBatchServings:makes:)`` converts between that and whatever
   Makes the person confirmed, so the row is the same share in any unit. The plan is valid after ANY edit: an off link, a link to a part
   left out or switched to the dish, a loop, or a chain deeper than `RecipeNestingLimits.maxDepth`
   is passed over and its line stays an ordinary line; a sub-recipe nothing uses gets a whole-batch
   row in the dish; when every part is its own recipe the last is the dish.

6. Some posts hold two or more SEPARATE dishes, each on a slide of its own (owner picks
   2026-12-02). ``RecipeDishSplitter`` decides which a set of pictures is, before anything is read
   into parts and from the pictures' lines alone: two or more whole recipes (a name, ingredient
   lines and step text each) with different names, none of whose lines uses another by the fuzzy
   link test of step 3, are a ``RecipeDishSplit`` of ``RecipeDishGroup``s; anything else is one
   dish, and the splitter returns nil. The split is sure when every dish states its own servings
   or has a picture that carries its name; otherwise the app asks. A picture of ingredients or
   steps alone joins the dish before it, and a picture with no recipe text is proposed as the
   photo of the dish it names, else of the dish it sits beside. At most
   ``RecipeDishSplitter/maxDishes`` dishes are listed; ``RecipeDishSplit/leftOutCount`` counts the
   rest. Each group's blocks go through ``RecipePartsReader`` on their own. A TEXT with
   several recipes is cut first, where ingredients begin again under a new name once the recipe
   above has had its ingredients and a step, and the pieces are judged the same way, with no photos.

This group adds no display text: a part with no title has a nil title, and the app names it.

- ``PictureRecipeText``
- ``RecognizedTextLine``
- ``PictureRecipeLines``
- ``RecipePartsReader``
- ``RecipeDishSplitter``
- ``RecipeDishSplit``
- ``RecipeDishGroup``
- ``RecipeTextBlock``
- ``RecipePartsReading``
- ``RecipePart``
- ``RecipePartLine``
- ``RecipePartLink``
- ``RecipeLinkPlan``
- ``PlannedRecipe``
- ``PlannedRecipeUse``

### Device capability

- ``SystemLanguageModelCapabilityProvider``
- ``OnDeviceModelLanguage``
