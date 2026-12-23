# Fernlet Localization Plan — Spanish, French, German

**Date:** 2026-07-19 · **Status:** **Phase 0 SHIPPED 2026-08-19**; **Phase 1 scaffolding +
token/display forks SHIPPED 2026-08-19** (branch `claude/localization-phase1`). The Phase 1 *bulk
string conversion* and Phases 2–5 are still planned only. Grounded in a two-agent code audit of
`main` (2026-07-19); every claim below carries file:line evidence from that audit — see the
Phase 0 section for where the tree has since moved.
**Scope:** `es`, `fr`, `de` as the first localization wave, `en` stays the development language.
All three are inside Apple Intelligence's supported language set (on-device AI keeps working) and
all three are fully covered by the app's existing Latin fonts — the two facts that make this the
cheapest possible first wave.

**Explicitly out of scope:** CJK, Arabic/Hebrew (RTL), Thai, and other non-Latin scripts. They
additionally require new fonts (the serif identity faces — Fraunces / DM Serif Display /
Instrument Serif, `App/Fernlet/FernletDesignSystem.swift:37-64` — are Latin-only), FTS tokenizer work
(no CJK word segmentation in `unicode61`), and realistically regional food data. Separate project.

---

## 0. The two design rules everything hangs on

1. **Stable English tokens; localized display only.** Persisted enum `rawValue`s (the
   `EnumDecodeCompat` freeze/park machinery), mesh wire formats, AI prompt vocabulary, and the
   grep-wall all depend on stable English tokens. Localization must ONLY touch display-layer
   strings. The codebase already separates `rawValue` from `displayName` almost everywhere — the
   conversion is "swap display props to `String(localized:)`", never "translate a raw value."
   The audit found four places where a *display* string currently leaks into *logic or prompts*;
   those must be forked into token + display first (§3.4).
2. **Safety content keys on REGION, not language.** A German speaker in the US must see 988; an
   American in Spain must see 024. Crisis resources (§2.2) gate on `Locale.current.region`,
   translations gate on language.

---

## 1. Current state (audit summary)

Localization scaffolding is **zero**: no `.xcstrings`/`.strings`/`.lproj` anywhere; no
`NSLocalizedString`/`String(localized:)`/`LocalizedStringKey` usage; pbxproj
`knownRegions = (en, Base)` (`project.pbxproj:437-440`); `FernletKit/Package.swift` has no
`defaultLocalization`; `Bundle.module` appears only in a comment. The only localization-ready API
surface is `LocalizedStringResource` on the App Intents (`FernletAppIntents.swift:14,52,64`,
`App/FernletWidgets/WaterPlusOneIntent.swift:14`, `GuidedWorkoutLiveActivityIntents.swift:19,32`).

What is already safe (do not touch):

- **Day keys** — `FernletDate.swift:11-16` pins `en_US_POSIX` + Gregorian (mirrored in
  `ClosenessLedger.swift:102-115`, `WidgetSharedModels.swift:80-83`). No Buddhist/Japanese
  calendar corruption risk.
- **Matching logic case transforms** use locale-independent `.lowercased()` (not
  `.localizedLowercase`) — no Turkish-İ hazard (`ActivityTypeCatalog.swift:13-14`, etc.).
- **schema.org JSON-LD extraction** in the recipe/product importers is language-neutral
  (`RecipeWebImporter.swift:293-375`, `FoodProductWebImporter.swift:391-439`), as are numeric
  **barcodes**.

---

## 2. Phase 0 — Locale-correctness fixes (ship regardless of translation)

These are live bugs for non-US users **today, in English**.

> **DONE — 2026-08-19.** All four sub-sections below are implemented on
> `claude/localization-phase0`, with `LocaleTolerantNumberTests` (26 cases) and
> `LocaleCorrectnessTests` (month grid, crisis table, body units). Scanners clean
> (power-of-10 0 violations, doc coverage 0 undocumented), S3 wall check passed, owning suites
> green, and both the crisis row and the Monday-first grid verified on the simulator under
> `de_DE`. What the tree had already moved on from since the July audit:
>
> - **The three calendar grids are now one file.** `ContentView`/`JournalView`/`PeriodTrackerView`
>   were consolidated into `MonthCalendarCard.swift`'s `MonthGridModel`, so §2.1 was one fix, not
>   three. `MoveView`'s week strip and `GroceryPlannerView` use `dateInterval(of: .weekOfYear:)`,
>   which already honours `firstWeekday` — no bug there.
> - **Some decimal-comma sites had been fixed ad hoc**, each with its own
>   `replacingOccurrences(of: ",", with: ".")`. Those are now the shared parser too, so the rule
>   lives in one place.
> - **§2.4 was backwards, and worse than described.** The profile stores `weightPounds` /
>   `heightInches` (`weightKilograms` is a computed read-only view), and *both* editors —
>   onboarding and Settings' `ProfileEditor` — offered pounds and feet/inches only. A metric user
>   had no way to enter their own body at all, and those numbers feed the BMR behind every
>   nutrition target.
> - **One silent-corruption bug the audit did not predict.** `TrainerExportBuilder`'s load regex
>   matched `.` only, so a German user's `62,5 kg` did not fail visibly — the engine resumed at the
>   `5` and exported a **5 kg** lift to their coach.
> - **`EquipmentIcons.swift` was deliberately left alone.** The audit filed it under §2.3, but it
>   is an SVG path-data parser over app-authored strings, where `.` is mandated by the SVG spec;
>   making it locale-tolerant would be a bug, not a fix.
>
> Still open from Phase 0: **D-L5** — the hotline table below is safety copy and wants owner
> sign-off. The shipped table covers US, CA, GB, IE, ES, FR, DE, AU, NZ (each verified against the
> operator's own page in August 2026) and falls back to "local emergency services" with **no
> number** everywhere else.

### 2.1 Monday-first calendar grids
`ContentView.swift:1351-1361`, `JournalView.swift:663-675`, `PeriodTrackerView.swift:486-492` all
compute leading blanks as `firstWeekday - 1` and render headers from `veryShortWeekdaySymbols`
(always Sunday-indexed) — every Monday-first locale (all of es/fr/de) gets a misaligned month
grid. Fix: one shared helper — `blanks = (weekdayOfFirst - calendar.firstWeekday + 7) % 7`, and
rotate the symbol array by `calendar.firstWeekday - 1`. Three call sites, one unit test per
edge (Sunday-first, Monday-first, Saturday-first).

### 2.2 Region-keyed crisis resources
`FirstAidView.swift:181-189` hardcodes `tel:988` / `sms:988` (US/Canada only). Replace with a
small `CrisisResource` table keyed on `Locale.current.region`:

| Region | Resource | Actions |
| --- | --- | --- |
| US, CA | 988 Suicide & Crisis Lifeline | call 988 · text 988 |
| ES | Línea 024 de atención a la conducta suicida | call 024 |
| FR | 3114 — numéro national de prévention du suicide | call 3114 |
| DE | TelefonSeelsorge | call 0800 111 0 111 · 0800 111 0 222 (also 116 123) |
| GB | Samaritans | call 116 123 |
| fallback | "Contact your local emergency services" + no dead tel: link | — |

The fallback must never render a US number in a region where it doesn't work. **D-L5:** the final
hotline list is safety copy — user signs off before ship. The privacy-policy footer's "in the US,
call or text 988" line gets the same region treatment when the policy is localized (§6.3).

### 2.3 Decimal-comma input
Mostly handled (`JournalView.swift:1430`, `LogPeriodSheet.swift:215` already normalize `,`→`.`).
Two gaps: the deterministic quantity parser uses bare `Double(token)`
(`FoundationFoodSelection.swift:169-174`, `DishTemplateLexicon.swift:193-196`) — "2,5" fails for
every es/fr/de user; and `EquipmentIcons.swift:383-390` hand-rolls a dot-only parser (low risk,
app-generated input). Fix: one shared locale-tolerant number parser (accept both `.` and `,`,
prefer the locale's separator on ambiguity) used by all free-text quantity paths.

### 2.4 Units
- **Body weight** is stored and entered as `weightKilograms` (`NutritionModels.swift:1627`) with
  no imperial UI — irrelevant for es/fr/de (metric), but fix alongside: honor
  `Locale.current.measurementSystem` at the entry/display boundary (kg ↔ lb), storage stays kg.
  Precedent already in the codebase: `LogPeriodSheet.swift:31` does exactly this for °C/°F.
- **Energy stays kcal** — standard in Spain, France, and Germany; no kJ work in this wave.
- Hardcoded "g"/"kcal" *labels* (`ActivityPickerSection.swift:134`, `HomeView.swift:1978`,
  `JournalView.swift:832-835`) localize as ordinary strings in Phase 1 (the words barely change:
  g/kcal are universal; "cal" shorthand becomes "kcal" in de/fr copy).

---

## 3. Phase 1 — String-catalog scaffolding & token/display separation

> **SCAFFOLDING + FORKS DONE — 2026-08-19.** What shipped, and where this section was wrong.
>
> **The plumbing was already half-built.** `SWIFT_EMIT_LOC_STRINGS` was already `YES` on all three
> shipping targets and `LOCALIZATION_PREFERS_STRING_CATALOGS` already `YES` project-wide — the
> strings had nowhere to land, not nothing to extract. Only `knownRegions` needed editing.
>
> **§3.2's open question is answered: you never need to open Xcode.** `xcodebuild` never writes
> into an `.xcstrings` (its only XCStrings task is `xcstringstool compile`; the sync half is
> IDE-driven), but the same `xcstringstool` binary ships in the toolchain and its `sync` subcommand
> consumes exactly the `.stringsdata` `xcodebuild` already emits. `Scripts/sync-string-catalogs.sh`
> is that loop, with a `--check` mode for CI. Current capture: **1,278 app keys, 30 widget keys,
> 96 FernletDomainModel keys, 70 FernletLockUI keys**, plus the 9 hand-authored `InfoPlist` keys
> and 13 `AppShortcuts` phrases. Selecting a target's `.stringsdata` must be anchored on
> `<target>.build/Objects-normal/` — the project-level intermediates directory carries the same
> name as the app target's, so matching the directory name alone silently syncs the widget's and
> the test bundle's strings into the app catalog.
>
> **An `.xcstrings` in an SPM target needs no manifest change.** Verified: dropping one into a
> module's `Sources/` directory is auto-processed, produces the module resource bundle, and makes
> `Bundle.module` resolve. Package targets also *do* emit `.stringsdata` — but only when
> `SWIFT_EMIT_LOC_STRINGS=YES` is on the xcodebuild **command line** (the same gotcha as
> `SUPPRESS_WARNINGS` in `Scripts/spm-wall-check.sh`).
>
> **The biggest item was missing from this section entirely.** ~289 app call sites passed a bare
> English literal into a shared `FernletUI` component whose parameter was typed `String`, so the
> literal *looked* auto-localizing and silently was not. Flipping 7 signatures to
> `LocalizedStringKey` converted all of them with no per-call-site edit — the app catalog jumped
> from 1,135 to 1,376 keys on that change alone. Each component gained a distinctly-labelled
> `verbatim:` initializer rather than a same-label `String` overload: a same-label overload wins
> for a plain literal (`String` is a literal's default type) and would have re-introduced the exact
> bug. Uppercase captions moved from `String.uppercased()` to `.textCase(.uppercase)` so the
> transform runs *after* the lookup.
>
> **§3.4 undercounted the forks — it is 8+, not 4**, and the three worst were not on the list:
> - `PersonalCareTask.groups` was section header, persisted row value, and filter predicate at
>   once. Localizing it would have silently emptied every existing user's care checklist. Forked to
>   a `CareGroup` enum whose rawValues are the frozen persisted tokens.
> - `MealType`, `WorkoutType`, `CompanionState` had **no display property at all** — the rawValue
>   was simultaneously the on-screen text, the persisted token, the FM prompt vocabulary, and (for
>   `CompanionState`) a byte-mirrored cross-process contract with the widget extension.
> - `ProximityKit`'s `PayloadSummary.title` rides inside **signed canonical bytes** while reading
>   exactly like UI copy, and renders on the *receiving* device.
> - `CoachPlanTokens` used `displayName` as a wire-format parser allowlist; `Meal.confidence`
>   persisted display copy written from 13 different sites; `ExerciseTarget.name` is the key of the
>   CloudKit-synced `workoutProgression` map (so it must never localize).
> - Two AI prompt seams were repointed from `.label` to `.rawValue`. Byte-neutral today, and
>   untestable by assertion: in an English run `label == rawValue.capitalized`, so a test would be
>   green exactly when the bug is live.
>
> **One live bug fixed in passing:** `FoodItemSearch.normalized` folded with `locale: .current`
> while the shipped 118k-row catalog index was baked by the same function on an English machine.
>
> **Enforcement:** `Tests/FernletTests/LocalizationBoundaryTests` — the `bundle: .module` grep-wall
> (omitting it fails silently), frozen-token canaries for every sealed/signed/persisted/prompt
> rawValue, and the widget cross-process contract. Wired into `.github/workflows/s3-wall.yml`.
>
> **Deliberately NOT done (the bulk):** ~1,700–2,200 explicit `String(localized:)` conversions
> across the app target and 13 more string-bearing modules; `SettingsSearchIndex`'s 489 strings
> (369 of which are search synonyms needing per-language curation, not translation); the 80
> `+ "…"` concatenated paragraphs and 48 hand-rolled `count == 1` plural branches; and the 207
> literal element queries in `FernletUITests` that must become accessibility identifiers.
>
> **One more instance of the same species, now sized:** 43 app-local view helpers take their
> display text as `String` (`hubToggle(_:isOn:)`, `sectionHeader(_:)`, `lockChoice(title:…)`, …),
> so a literal passed to one of them never extracts — the identical trap the FernletUI flip removed
> from the shared components, at file scope. They need triage rather than a blind flip: some
> genuinely carry runtime text (`monogram(_ name:)`, `metricPill(value:)`). Until they are
> converted, strings behind them are invisible to the catalog, which is why the app key count is
> a floor rather than the true total. The same applies to SwiftUI's own `TextField`/`Button`
> initializers whenever they are handed a `String` variable instead of a literal.

### 3.1 Project plumbing
- `Localizable.xcstrings` in each of the three UI targets: **Fernlet** (app),
  **FernletWidgets** (≈33 strings: `WorkoutLiveActivity.swift:46-228`, intent titles),
  **FernletShareExtension** (2 error strings, `ShareViewController.swift:87`,
  `SharedRecipeImportQueueWriter.swift:90`). Synced folder groups make file adding trivial
  ([[fernlet-xcode16-synced-folder-groups]]); `InfoPlist.xcstrings` for bundle-visible plist strings.
- pbxproj `knownRegions` → `(en, es, fr, de, Base)`.
- `FernletKit/Package.swift`: add `defaultLocalization: "en"`, then one `Localizable.xcstrings`
  per string-bearing target, with `String(localized:bundle:.module)` lookups. String-bearing
  modules (audit counts): **FernletDomainModel** (~286 display strings — the dominant surface:
  `WorkoutProgram.swift` ~164 exercise names/cues, `WorkoutModels.swift` 34,
  `WellbeingModels.swift` 29, `NutritionModels.swift` 17, `NavigationEnums.swift` 16, plus
  Settings/Companion/Moderation), **FernletScoring** (`Scoring.swift:394-503` fallback names +
  provenance strings), **PrivateHealthStore** (cycle symptom labels,
  `MenstrualNarrativeRepository.swift:123`), **AppServices** (`NotificationService.swift:38-39`
  notification copy), **AIProviders** (recipe-import prose). CloudKitSync's literals are entity
  names/logs — excluded.
- **Clean-build hazard:** every FernletDomainModel pass ends with a *clean* build
  ([[fernlet-domainmodel-clean-build-hazard]]).

### 3.2 Extraction mechanics
SwiftUI `Text("…")` literals auto-extract into the catalog at build time once it exists. All
non-`Text` strings (the SPM display props, ambient-card copy `AmbientCards.swift:78-379`,
milestone copy `MilestonesView.swift:382-420`, App-Intent dialogs `FernletAppIntents.swift:40,47`)
convert to `String(localized:)` explicitly. Verify early that `xcodebuild` populates the catalog
the same way Xcode does; if not, extraction runs through Xcode once per pass.

### 3.3 Siri / App Shortcuts
`FernletShortcuts.swift:8-34` phrases must gain per-language variants (`AppShortcutsProvider`
phrases are matched literally per locale — untranslated phrases simply never trigger in es/fr/de).

### 3.4 The four token/display forks (do BEFORE any translation)
Display strings that currently feed logic or AI prompts — fork each into a stable English token
(model/logic-facing) + a localized display property:

1. `SleepQuality.label` / `description` (`WellbeingModels.swift:365-373`) — feeds FM prompts via
   derived signals.
2. `FeelingTag.label = rawValue.capitalized` (`WellbeingModels.swift:329-334`) — feeds prompts;
   `.capitalized` on a rawValue can't localize anyway.
3. `WorkoutExerciseCatalog` matching by lowercased English `name`
   (`WorkoutModels.swift:814-817`, `WorkoutRestGuidance.swift:137-144`) — switch matching to
   catalog IDs / canonical English names; localized names become display-only aliases (**D-L2**).
4. `DerivedSignal` values ("low"/"rising"/"needs gentleness", `DerivedSignalFactory.swift:40-156`)
   — consumed by both the English fallback text and FM prompts; keep tokens English, render
   localized at display.

Also: `MuscleGroup.fromLegacyString` (`WorkoutModels.swift:527-545`) and `DishTemplates.json` keys
stay English forever — they parse historical/persisted data, not UI.

**Addendum (2026-08-22, research §26 fix 1.3):** `DishTemplates.json` components gained a new
`displayName` field, threaded through `DishTemplateBindQuality`'s unmatched-item naming so a review
sheet's "Couldn't find" card shows a real food name ("Ground beef patty") instead of the raw
`search`/`preparation` matching string sentence-cased as-is ("Ground beef patty cooked broiled"). This
is NOT the same class as the other `DishTemplates.json` fields above — `search`/`preparation`/`unit`
never reach the screen (they are matching inputs against the catalog's FTS index), but `displayName`
**is shown to the user**. It still stays frozen English, for the same reason the app already renders
catalog `FoodItem.name` untranslated on every food surface: it is food-name DATA (the same class as
"Mozzarella Cheese" or "Beans, black, mature seeds, cooked, boiled, with salt"), not UI copy, and
localizing it would require a translated food-name database this app does not have. If `DishTemplates.json`
review-sheet names are ever prioritized for localization, `displayName` is the fork point — same
token/display-split shape as §3.4's four, just not undertaken yet.

**Addendum (2026-10-19, domain display names):** `WorkoutActivityType.displayName` was English
literals doing two jobs, the picker's label and the name a workout is SAVED under when its name field
is left blank (log sheet, plan sheet and plan exercise text) or when a Health sample from another app
is imported. It is forked: `defaultName` keeps the exact English spellings for every one of those
writes (pinned by `LocalizationBoundaryTests.frozenWorkoutActivityDefaultNames`), and `displayName`
is localized for the picker, the chosen-activity row, the "Log it again" summary and the name
placeholder. The saved half has to stay English: the workout row and week calendar file a logged
workout under a category by keyword-matching English words in its name, and a Health import rebuilt
on devices set to different languages would otherwise flip its own name through the day-record
merge. `WorkoutMode.label` and `DietaryPattern.label` had no persisted or prompt reader and were
localized in place.

**Addendum (2026-10-19, stored default names drawn localized):** the residual above is closed. A
row whose stored name is still a frozen default now DRAWS it through one domain mapping,
`Workout.displayedName` / `PlannedWorkout.displayedName`: an activity-mode row named exactly its own
type's `defaultName` draws `displayName`, and a plan (or the logged row a plan's completion mints)
named exactly a split's `defaultPlanName` draws `defaultPlanDisplayName`. The plan sheet's inline
`"\(split.rawValue) workout"` is forked the same way: `WorkoutSplit.defaultPlanName` keeps the
stored bytes ("fullBody workout", pinned by `frozenSplitDefaultPlanNames`), and
`defaultPlanDisplayName` is the domain key `split.defaultPlanName`, which replaced the app's
`move.plannedName.placeholder.split` so the placeholder and the rows share one string. Every draw
routes through it: Move's logged and planned rows (the week's day detail reuses both), the
remove alert and complete button, the "Log it again" title, the Copy previous week card, the Journal
day's Movement rows, the Home "Remember this one?" card, the coach-plan diff and its skipped-change
lines, and the Shortcuts planned-workout picker. The three name fields seeded from a stored row (Log
again, Edit workout, the plan sheet on an edited or copied plan) draw `displayedName` and save
through `savedName(editing:)`, which hands the stored name back while the drawn text is untouched,
so opening and saving a row on a translated device never stores a translation or changes its
inferred category. What stays on `name`: the trainer and data exports, the exchange file and its
filename, the Shortcuts revision fingerprint, HealthKit's `fernlet.activityName`, the day-summary
prompt and the photowall's recent-activity names, guided reconciliation, the plan a removed
completion rebuilds, the coach-plan issue `subject`, and the category inference. Pinned by
`storedDefaultNamesDrawThroughTheDisplayHelper` and `theDrawnWorkoutNameSitesReadTheDisplayHelper`.
`ActivityLevel.label` and `GuidanceIntensity.label` were traced to the onboarding pickers alone and
localized in place (`activityLevel.*`, `guidanceIntensity.*`). **Still English:** an activity
plan's `exercises` holds the same `defaultName` and is drawn as the plan row's first step and as a
completed row's exercise line, and `WorkoutPlanSource.completionNote` ("Completed from user plan.")
is persisted as a completed row's notes and drawn verbatim. Both are stored text read back as
tokens (`reconstructPlannedWorkout` matches the note), so each needs the same draw-time mapping
rather than a localized write. *(Both closed: the note draws through `Workout.displayedNotes` (2026-10-20),
and the step through `Workout.displayedExerciseLines` / `PlannedWorkout.displayedExerciseLines` (2026-10-21) on
the plan row, the logged row and the coach-plan diff, pinned by `storedActivityPlanStepsDrawThroughTheDisplayHelper`
and `theDrawnWorkoutNameSitesReadTheDisplayHelper`. The guided run of an activity plan still shows the stored
line, because its step text is what the run logs back.)*

**Addendum (2026-10-20, exercise display names and how-to text, D-L2):** `ExerciseTarget.name` stays
the frozen identity. `ExerciseHowToCatalog` (FernletDomainModel) holds, for each of the 118 catalog
exercises, a display name plus 3–5 cues, one common mistake and one easier version, every string a
`String(localized:bundle: .module)` key under `exercise.<keyStem>.` in the domain catalog (889 keys,
`en` only). `displayName(for:)` is an exact match on the frozen spelling, like `StoredWorkoutName`.
Draws routed through it: the plan card's exercise rows, the guided runner (title, Next up, Up next,
Ready list via `PrescribedExercise.displayLine`), its spoken transitions, the editor sheet, the reps
editor, Exercise history, the Log sheet's picker, Recent chips and added rows, and the Live Activity,
which reads the name the app bakes into `GuidedWorkoutRunState.Exercise.displayName` (the widget
cannot import the domain). The picker's search matches display names as well as the frozen ones.
Kept on `name`: plan text (`line`), logged lines and `ExerciseResult.name`, progression keys, the
history rollup and trainer export, the planner and AI prompts, and the coach-plan wire and review
screens (which show the coach's own text). **Still English:** a logged row's exercise lines are
stored text and are drawn as stored; plateau, calibration and session notes embed names in English
sentences (idea 16).
**Addendum (2026-10-20, workout copy, comparison-report idea 16):** the workout planner's own words.
- **Notes are keys, composed at plan time.** Every session-note sentence the planner writes — the load
  pass's progression and weights-on-hand lines, the plateau story and rest check, the calibration
  brief, the 48-hour guard, the time budget, "Noted: …", the skipped-slot lines, the AI-adjusted tag
  and the rest-day note — is a `String(localized:…, bundle: .module)` key in `WorkoutPlannerCopy`, with
  format specifiers a translator can reorder and plural-ruled count phrases (`workoutNote.count.*`). A
  note is stored on the logged row (`Workout.notes`) in the language the device ran when the plan was
  built and is never re-translated; an optional " (25 lb)" that used to be spliced in is now a second
  whole sentence. The names inside a note are drawn names (the location, the slot labels, the split
  days); exercise names stay the frozen catalog names, which idea 3's lookup deliberately keeps out of
  the planner.
- **Planner names are frozen tokens with draw-time mappings.** A guided session is logged under its
  English name ("Full Body A", "Morning · Easy cardio") and the rotation and guided reconciliation
  match it; `StoredWorkoutName` gained a third case so a row the guided flow logged draws it through
  `WorkoutSessionNames` (a hand-logged "Push" stays the user's own). Split names (the export's
  `splitName`), day titles, slot labels (`mainLabels`, `droppedSlots`) and the plan-text descriptors
  ("Easy cardio - 20 min", which `descriptorMinutes` reads back) keep their English and draw through
  `TrainingSplit.displayName`, `WorkoutSplitDayNames`, `WorkoutSlotNames` and `WorkoutPlanLine`. Split
  summaries, `frequencySummary`, `SplitSpecificity`, `WorkoutConsistency`, `ExperienceLevel`,
  `WorkoutPlanSource.title` and `GymEquipment.displayName` had no token reader and are localized in
  place. `WorkoutPlanSource.completionNote` (the §3.4 residual above) now draws through
  `Workout.displayedNotes`.
- **Location names without a schema change.** The `LocationTemplate` debt recorded in review A4/F4
  proposed a `templateID`; instead a location whose stored name is still exactly a built-in English
  name ("Full gym", "Home", "Hotel gym", …) draws `WorkoutLocation.displayedName`, and the rename
  field saves through `savedName(editing:)`, so the presets list (which matches stored names) and the
  export are unchanged.
- **Units (Phase 0 §2.4, extended).** Workout distance and treadmill speed follow the system's
  measurement setting, as Apple Fitness does (`.us` and `.uk` read miles and mph — the UK reads road
  distance in miles, 2026-10-20 — and `.metric` kilometres and km/h; loads keep the `.us`-only lb/kg
  rule) at the entry/display boundary only (`WorkoutMeasurementEntry`, app target): `distanceMiles`,
  `targetDistanceMiles`, HealthKit's mile quantity, the export's `distanceMiles` and a treadmill line's
  "5.5 mph" are stored exactly as before.
- **Still English, on purpose:** the plan TEXT's lift lines and calibration tags ("(test set)"), the
  Live Activity's exercise names (idea 3's lane), the coach-plan importer's reason sentences, the
  "Location N" a blank rename is repaired to, and an activity plan's `exercises` default name (still stored
  in English; drawn localized since 2026-10-21, see the §3.4 residual above).
  Pinned by `WorkoutCopyLocalizationTests`.

**Addendum (2026-10-20, Group Activities type token, Spanish round friends lane):** an activity's
type chip drew its own raw value ("Walk"), and the token a host's phone SENDS was that label
lowercased, so the chip could not localize and the receiving phone drew the sender's token
`.capitalized` — English on every phone. `ActivityTypeOption` (app target, `ActivitiesView.swift`)
is forked: its raw value is the wire token (`walk`, `coffee`, `meal`, `study`, `workout`, `hangout`,
`other`, byte for byte what every build since 2026-07-12 sent; it rides the descriptor's canonical
bytes and the hosted/joined sidecars), pinned by `LocalizationBoundaryTests.frozenActivityTypeTokens`;
`displayName` is the localized chip word; and `displayName(forToken:)` draws a received token as this
device's word, or — the token is forward-tolerant, so a newer build or any peer may send one this
build does not know — as received, sanitized and no longer re-cased
(`receivedActivityTypeTokensDrawThroughTheDisplayName`). Also on that lane: presence's heart
sentences (P9's `heartSendState.failed(message:)` hole, which `SessionHeartStatusCopy` left open on
purpose) are closed at their source, resolved in `FernletSocialCopy.Presence` under
`bundle: .module`, so the `String` type stays and the surfaces draw it verbatim.

**Addendum (2026-10-20, Spanish round step 2, Move lane: extraction around the workout copy).**
- **FernletScoring has a catalog.** `FernletVoice` and the AI-free workout fallbacks' notes and starter
  goals (`WorkoutFallbackCopy`) are keys, composed in the device's language like the planner's notes.
  The fallbacks' NAMES are stored `Workout.name`s, so they are frozen as `WorkoutFallbackName`
  (FernletDomainModel) and `StoredWorkoutName` gained a fourth case that draws them for a logged row
  (`frozenFallbackWorkoutNames`). `MealParser`'s "Meal" and its "Estimated locally…" note stay English:
  stored meal text the food log draws verbatim.
- **Coach-plan stamps are frozen with a draw-time mapping.** `CoachPlanNoteStamp` writes the importer's
  two provenance lines in English, matches them back by their exact shape, and draws them localized
  (`PlannedWorkout.displayedNotes`, `Workout.displayedNotes`). The strip had been `hasPrefix("Day ")`,
  which silently dropped a user's own "Day off, knees sore" on the first coach edit
  (`frozenCoachPlanNoteStamps`, `CoachPlanExchangeTests.testAUserNoteStartingWithDaySurvivesAnEditAndThePreview`).
- **Coach-plan copy.** Every decode and validation sentence (`CoachPlanIssueCopy`), the paste errors,
  the review screen and the Plan added alert are whole-sentence keys; the English fallback labels a
  sentence used to splice in ("a planned workout", "Day 3 session", "an edit") are sentences of their
  own, and `CoachPlanIssue.subject` (never drawn) stays English. The importer's safety reasons, listed
  as still English above, now localize: a clause per movement pattern instead of its `rawValue`, and the
  missing equipment as a localized "or" list of drawn names. Those names are no longer lowercased, the
  one deliberate English change of the round ("Home has no Barbell"): lowercasing a localized word in
  code breaks German nouns.
- **Exports: readme localizes, data does not.** In the trainer summary and the data export, the JSON
  keys, `app`, `exportedOn` and every data field stay English tokens (`sessionLength`'s "45 min" / "no
  limit" included); the `about` readme a person reads (`preparedFor`, `note`, `includes`,
  `neverIncludes` / `excludes`) and the data export's recipe-step timer suffix are written in the
  exporting device's language. The coach prompt's instructions stay English.
- **Plurals and splices.** Every count that spliced an English "s", or picked "it"/"them" or
  "was"/"were" by count, is a plural-ruled key with English one/other authored in the catalog; the
  guided editor's rest note is one sentence per goal instead of a lowercased goal name spliced in.
  Pinned by `theMoveLaneSplicedCopyStaysWholeKeys`.

**Addendum (2026-10-21, exercise catalog expansion and machine cardio).** The catalog grows from 118 to 177
exercises (the owner's picks from the exercise shortlist). Their names stay frozen English tokens like the
first 118, and each new `exercise.<keyStem>.` key (name, cues, mistake, easier) carries es, fr and de machine
drafts marked `needs_review`, as the 889 before them did. The planner's cardio lines now name the location's
machine ("Rowing machine - 20 min easy", `WorkoutCardioMachines`): the line stays frozen English plan text and
draws through three new en-only domain keys (`workoutPlanLine.machine`, `.machineEasy`, `.machineIntervals`)
that put the machine's localized name in front. The Log sheet's minutes field for timed cardio adds en-only
app keys ("Minutes", its "20" prompt, "distance, level, notes"). Those six keys need Spanish drafts on
`claude/spanish-switch-on` before Spanish ships.

**Addendum (2026-10-27, the owner's 22 additions).** The catalog grows from 177 to 199 (V-ups, knee tucks, toe
taps, crunch and cable variations, the T-bar row, the hip machines). Same rules: frozen English names, and every
new `exercise.<keyStem>.` key carries es, fr and de machine drafts marked `needs_review`. The picker's new
search aliases (`WorkoutExerciseCatalog.searchAliases`: "ab roller" finds the Ab wheel) are matching inputs,
not display text, so they stay English and get no keys; a translated display name is already searchable.

**Addendum (2026-11-13, nine more).** The catalog grows from 199 to 208 (trap-bar and sumo deadlifts, slider
curl, landmine press, single-leg hip thrust, tibialis raise, sled push and pull, 90/90 hip switch), with two
gear names (`gymEquipment.trapBar`, `gymEquipment.sled`). Every new key carries es, es-MX, fr and de drafts
marked `needs_review`. `exercise.calfRaise.name` now reads "Calf raise (body weight)" so the bodyweight row
reads apart from the machine's Standing calf raise; the frozen name stays "Calf raise", and its four
translations went back to `needs_review` with the new wording.

**Addendum (2026-11-29, two more).** The catalog grows from 208 to 210 (Rotary torso machine, and Squish the
bug, a one-sided cable glute move), with one gear name (`gymEquipment.rotaryTorso`). Every new key carries
es, es-MX, fr and de drafts marked `needs_review`; es-MX says "de adelante" and "jalar" where Spain's es says
"de delante" and "tirar". The new search aliases ("torso rotation", "bug squish"…) stay English, like the rest.

**Addendum (2026-12-13, seven more).** The catalog grows from 210 to 217 (machine biceps curl, dumbbell
preacher curl, machine lateral raise, shrug, high row, glute kickback and triceps extension), with six gear
names (`gymEquipment.bicepsCurlMachine` and its five neighbours). Every new key carries es, es-MX, es-419, fr
and de drafts marked `needs_review`.

**Addendum (2026-12-21, one more).** The catalog grows from 217 to 218 (the Glute push-through, a cable
glute move from the owner's video: standing on a step, the cable brings the knee to hip height, the heel presses
down, then the leg drives back). No new gear.
Every new key carries es, es-MX, es-419, fr and de drafts marked `needs_review`. Its search aliases ("glute
push through"…) stay English, like the rest.

**Addendum (2026-12-21, one through the pack).** The catalog grows from 218 to 219 (the Reverse curl, the first
exercise added through the workout pack). No new gear. Its keys live in `WorkoutPack/ExerciseText.xcstrings` and
carry es, es-MX, es-419, fr and de drafts marked `needs_review`; its search aliases ("overhand curl"…) stay English.

---

## 4. Phase 2 — Translation pass (es / fr / de)

- **Volume:** ~1,000+ keys app-wide once extraction runs (286 domain + ~hundreds of view
  literals + widgets + intents + notifications).
- **Workflow:** machine-draft (the FM/LLM draft is fine) → **native-speaker review before ship**,
  prioritized: safety & crisis copy > period/intimacy flows > notifications (appear on the lock
  screen) > everything else.
- **Voice:** Fernlet's register is gentle, lower-case-hearted, non-clinical. A half-page tone
  guide per language prevents the classic "translated app" stiffness.
- **D-L1 — formality:** recommend informal address in all three (tú / tu / du) — consistent with
  the companion's voice and current wellness-app convention in all three markets. Decide once,
  apply everywhere; German especially cannot mix du/Sie.
- **German expansion QA:** German runs ~30% longer. Audit the narrow surfaces — Live Activity /
  Dynamic Island (`WorkoutLiveActivity.swift`), widget rows, goal-preset cards, stat chips — with
  pseudolocalization or de translations early, not last.
- **UI tests stay green:** the suite runs in `en` by default, so the ~181 English string
  assertions across 20 `FernletUITests` files keep passing. Localized-run testing is Phase 5.

> **First drafts landed (2026-10-20): the exercise how-to text.** The 889 `exercise.<keyStem>.`
> keys in the FernletDomainModel catalog (names, cues, mistakes, easier versions) carry es, fr and
> de machine drafts, every one `needs_review`, informal tú / tu / du per D-L1. They are **dormant**:
> a package's resource bundle resolves to the language the main bundle resolved to, and the app
> ships English alone (no non-English entry in any app-target catalog, so no `es.lproj` / `fr.lproj`
> / `de.lproj` in the app or an extension; no `CFBundleAllowMixedLocalizations`), so a device set to
> Spanish still draws the English defaults. Measured, not assumed: with an English-only main bundle,
> a bundle holding only `es`/`fr` resolved to English (default value) under `AppleLanguages (fr, en)`,
> `Locale.current` was `en_FR`, and the same bundles resolved French once mixed localizations were
> allowed. `ExerciseHowToTests.onlyTheSwitchedOnLanguagesReachTheAppBundle` (formerly
> `theDraftTranslationsStayDormantWhileTheAppShipsOnlyEnglish`) pins those preconditions for every
> language not switched on. `knownRegions` already lists de/es/fr (Phase 1), but that is project
> metadata and puts nothing in the bundle.
>
> **Held back:** the how-to sheet's own labels ("Common mistake", "Stop if you feel sharp pain.",
> "How to do %@", …) live in the APP catalog, and any es/fr/de entry there compiles a lproj into the
> main bundle — which switches the whole app into that language and wakes the exercise drafts with
> it. They are drafted but wait for the app-wide switch-on, after native review of the exercise
> drafts.
>
> **Consequence for the wall's manual runtime check** (`LocalizationBoundaryTests` header, "redo it
> whenever a module gains its first real translation"): by the rule above, injecting `fr` into a
> module catalog alone should render English under `-AppleLanguages (fr)`, because the main bundle
> has no French. The 2026-08-23 FernletUI run is recorded as rendering French, and how that run was
> set up is not written down, so the first simulator run with these drafts settles it: launched with
> `-AppleLanguages (es)`, a how-to sheet must read English. To see a module's French on purpose, give
> the main bundle a French localization too (one `fr` entry in `App/Fernlet/Localizable.xcstrings`,
> reverted afterwards).

> **Spanish switched on, on its own branch (2026-10-21).** `claude/spanish-switch-on`, stacked on the
> round's integration branch, carries the Spanish drafts in every catalog: 4,822 `needs_review`
> plus the owner's approvals as `translated` (an approval counts only for the exact draft it saw),
> from three drafting passes over every key (`Docs/Localization-es-Glossary.md` throughout). The
> app bundle therefore gains `es.lproj` and a device set to Spanish runs Fernlet in Spanish for the
> owner's in-app review; French and German stay dormant (`onlyTheSwitchedOnLanguagesReachTheAppBundle`).
> The integration branch itself ships English only and can merge first. Measured before the
> switch: every Spanish value with COUNT agreement markup (67) is drawn where inflection happens at
> creation (`Text`, `AttributedString(localized:)`); the addressed path (`AddressedCopy` /
> `AddressedText`, inflection applied afterwards with the profile's term) keeps gender but drops
> plural agreement ("3 comida"), so copy on that path uses catalog plural variations instead.
>
> **Spanish round started (2026-10-20).** The owner speaks Spanish and is the native reviewer.
> Decided with the owner:
> - **Variant:** one base `es`, neutral Spanish leaning Latin American where a word must be chosen
>   (celular, jugo, agregar, Configuración). No `es-419` / `es-ES` split yet.
>   *Superseded:* since 2026-11-01 `es` is Spain's castellano and `es-MX` is Mexico's own copy
>   (`Docs/Localization-es-MX.md`). Since 2026-11-30 (the owner's call of 2026-11-13) `es-419` is a
>   whole copy of `es-MX`, so Latin American phones read Mexico's Spanish instead of Spain's.
> - **Glossary and style rules:** `Docs/Localization-es-Glossary.md`, approved line by line (129
>   items). Every es string follows it; a new term is added there in the same commit.
> - **The user's grammatical gender is the body profile's Sex answer** (`UserNutritionProfile.sex`),
>   masculine when it was never answered (the profile's default). No separate "address me as"
>   setting. Translators mark each word that describes the user, `^[listo](inflect: true)`, and the
>   app inflects it through FernletUI's `AddressedCopy` / `AddressedText` with the term of address
>   the app root puts in the environment (`fernletTermOfAddress`, from `BiologicalSex.termOfAddress`;
>   onboarding sets it from the profile being edited). Measured on macOS 26 Foundation:
>   `String(localized:)` keeps the markup verbatim, `AttributedString(localized:)` and `Text`
>   inflect at creation against the SYSTEM Form of Address, and inflection follows each run's
>   `languageIdentifier`, not the `locale:` argument; hence the helper (inflection off at creation,
>   then `inflected(locale:userTermOfAddress:)` with the language set). `LocalizationBoundaryTests`
>   part I fails any `String(localized:)` that reads a key carrying `](inflect:` in its key or in any
>   language's value.
> - **The companion is grammatically masculine** (*el compañero*; its name on Home is Fern).
> - **Crisis copy:** the support card's blurb was one English sentence with the line's name spliced
>   in ("— the 988 line is free, kind…"). Spanish has to make "free" agree with the line's gender
>   (la línea … gratuita, el número … gratuito), so each listed line now has its own whole-sentence
>   key (`crisis.blurb.*`), and the Call/Text titles are keys with the printed number as `%@`. Every
>   key is marked SAFETY COPY in its translator comment. Still owed under D-L5: the table lists no
>   Latin American line, so a phone set to Mexico or Argentina sees the no-number fallback in
>   Spanish. Adding one means verifying the operator's own page first.
> - **Extraction before drafting.** A read-only sweep of `origin/main` (2026-10-20) counted about
>   1,300 display literals that never reach a catalog, about one display string in five; it is being
>   closed area by area before any es drafts are written.

> **Gendered address wired (2026-10-21, gendered-address lane).** The 35 keys whose Spanish draft
> marks a word that describes the user are read only through an addressed reader with the user's
> REAL term of address: a view reads `fernletTermOfAddress`; a helper that returns copy takes
> `addressing:` from its caller; a package API takes one from the app (`replaceWorkoutCues`,
> `FernletVoice.message`, `FeelingTag.label(addressing:)`, `TrainingSplit.summary(addressing:)`,
> `AIRetryQueueService.queueMealRetry`). `AddressedCopy` moved to FernletDomainModel, so modules with
> no SwiftUI can use it; FernletUI keeps `AddressedText` and the environment value. The planner
> composes its session notes at plan time and STORES them, so `WorkoutLoadContext.address` carries
> the term into the load pass ("welcome back", the max test's safety line). Package callers build
> `LocalizedStringResource("key", defaultValue: …, bundle: .module, …)`; the keys stayed in the
> same catalogs with the same English (a sync after each step changed no catalog).
> - **Two more measured traps** (macOS 26 Foundation). `AttributedString(localized:)` parses the
>   resolved text as Markdown, interpolated arguments included, so a data argument goes in through
>   `AddressedCopy.argument(_:)`, which escapes it. And the second pass, `inflected(locale:
>   userTermOfAddress:)` after creating with inflection off, agrees GENDER only: a count's plural
>   mark comes out unagreed ("Made 3 time."), so count-marked copy stays on `Text` /
>   `AttributedString(localized:)`. None of the 35 carries a count; a future string that needs both
>   needs a different answer.
> - **The wall** (`LocalizationBoundaryTests` part I2): every pinned key, plus any catalog key whose
>   value in any language carries a gender mark (an `inflect` mark with no format specifier
>   inside), must sit lexically inside `AddressedText(…)`, `AddressedCopy.string` / `.attributed(…,
>   addressing:)` or `announce(…, addressing:)` — never `Text("…")`, a `LocalizedStringKey`
>   parameter, `String(localized:)` or `AddressedCopy.plain`. Lexical on purpose: a key held in a
>   property is the data-flow question a grep cannot answer, so those sites were rewritten to the
>   lexical shape. Every literal `.masculine` in shipping code is pinned with its reason (six: the
>   mapping itself, `plain`, the environment's and the announcer's defaults, the planner context's
>   test default, and an unreachable store fallback), and a package-built `LocalizedStringResource`
>   must name `bundle: .module`.
> - **Owed:** a simulator or device pass in Spanish once the drafts are applied — in particular that
>   sheets and full-screen covers inherit `fernletTermOfAddress` from the app root, which no
>   English run can show.

---

## 5. Phase 3 — Language-sensitive engines

### 5.1 On-device AI (7 Foundation Models call sites)
`SystemLanguageModel` availability is checked, but `supportedLanguages` is checked **nowhere**
(0 hits repo-wide), and no prompt instructs an output language. Work:

- One central helper: *is the user's language both FM-supported and app-supported?* Gate AI
  features per-language; unsupported → the deterministic fallbacks (the architecture's whole
  point). es/fr/de are all FM-supported, so in this wave the gate exists mostly as correctness.
- Per call site (audit table): meal candidate-select (`FoundationFoodSelection.swift:36-49`),
  dish decomposition (`FoundationDishDecomposition.swift:31-51`), workout adjuster
  (`FoundationWorkoutAdjustment.swift:95-111`), recipe import (`RecipeWebImporter.swift:230-234`),
  product import (`FoodProductWebImporter.swift:583-588`), day summary
  (`LaunchPreparationService.swift:283-291`), companion thought (`:325-333`).
  - Prompts that produce **user-visible prose** (day summary, companion thought, journal
    reflection, adjuster notes): add "Respond in {language}" from the app locale.
  - Prompts that produce **catalog-matching output** (dish decomposition, candidate select):
    instruct "input may be in {language}; emit food component names in English" — this makes the
    AI path translate user food text onto the English catalog essentially for free, and is the
    main reason food search keeps working before Phase 4 data lands.
- **Fallback copy localizes as strings** (`deterministicThought` hardcoded sentences,
  `LaunchPreparationService.swift:226-243`; `Scoring.swift` fallback workout names).

### 5.2 Deterministic food parsing
- **Unit vocabulary** — extend `RecipeUnit.normalized` (`NutritionModels.swift:1164-1187`) and its
  duplicates (`FoundationFoodSelection.swift:237-261`, `RecipeWebImporter.swift:431,477-490`) with
  es (taza, vaso, cucharada/cda., cucharadita/cdta., gramos, pieza), fr (tasse, verre, cuillère à
  soupe/c. à s., cuillère à café/c. à c., grammes, tranche), de (Tasse, Becher, EL, TL, Prise,
  Gramm, Stück, Scheibe). Consolidate the three copies into one table while touching them.
- **Connectors** — `MealItemSplitter` (`NutritionModels.swift:956-978`): add y/e, et, und, mit,
  avec, con.
- **Plural/stem rules** (`FoodItemSearch.swift:312-331`): es (-s/-es), fr (-s/-x) are cheap; German
  plurals are irregular — skip stemming for de and rely on aliases (§5.3) instead.
- **Keyword macro estimator** (`Scoring.swift:424-456`) and `classifyMealType` (`:400-412`): add
  bounded starter word lists per language (~50 words each); accept that this last-resort tier
  stays weakest.

### 5.3 Food search bridge (pre-Phase-4): the alias layer
Until localized catalogs exist, a per-language alias table maps common food words → English
catalog tokens before the FTS query (`BundledFoodStore.swift:176-212`): "hähnchen"→chicken,
"fromage"→cheese, "arroz"→rice… (~150–250 entries per language, curated). Token-level
substitution at query time; no DB rebuild; the FTS `tags` column stays untouched. This +
§5.1's AI translation covers the search experience until real localized data ships.

### 5.4 Text filters — the honesty items
- `DiagnosticLanguage.patterns` is English-only (`DiagnosticLanguage.swift:15-23`; its own doc
  admits foreign terms evade it, `:32`) — and the privacy policy **claims** clinical-language
  filtering. Shipping es/fr/de without per-language term lists makes that claim false. Add
  es/fr/de clinical-term lists (bounded, ~30–50 patterns each) in the same normalized-substring
  style.
- `ItemNameModeration.blockedTerms` is explicitly "English-only for v1"
  (`ItemNameModeration.swift:15,26-31`) — add es/fr/de lists (the homoglyph/leetspeak folding
  `:72-87` is language-neutral and reusable).

> **Phase 3 for Spanish (2026-10-21, branch `claude/spanish-engines`).** Four of the five pieces,
> each its own commit with tests; the owner set §5.3 aside for now.
> - **The structure is per language, so the next language changes no engine.** `FernletLanguage`
>   (FernletDomainModel) names the languages by frozen ISO code, and `FernletLanguage.app` is the one
>   the main bundle resolved (app-supported by construction). Each language beyond English has one
>   `LanguagePack` of matching vocabulary — `LanguagePack+Spanish.swift` (units, connectors, protected
>   dish names, plural rules) and `LanguagePack+SpanishScreens.swift` (clinical and moderation terms) —
>   plus a Settings search table (`SettingsSearchSynonyms+Spanish.swift`) and a two-line prompt style
>   in `AIPromptLanguage`. French or German is a new case, new files of the same shape and one
>   registry line each; `LanguagePackTests` fails until the pack is filled and folded.
> - **Which languages are read.** Food text, units and Settings search follow `InputLanguages`:
>   English always, plus the app's language. Spanish input is therefore dormant until the app runs in
>   Spanish, and an English interface reads exactly what it did before (a Spanish connector sits inside
>   "chili con carne"; one line widens it to the device's languages if wanted). The clinical-language
>   and moderation screens instead apply every pack at once, whatever the interface language.
> - **§5.1 done.** `OnDeviceModelLanguage` (AIProviders) is the one gate: the system model must support
>   the app's language (`supportsLocale`; English always), or the capability provider reports
>   `languageNotSupported`, every call site takes its deterministic path and Settings says "Not
>   available in this language". Prose prompts (day summary, companion thought, journal memory line)
>   append "Write your reply in Spanish", the glossary's register (neutral Latin American, tú) and the
>   person's grammatical gender from the profile's Sex answer, as a grammatical instruction. Catalog
>   prompts (dish decomposition, candidate selection, ingredient substitution, the adjuster) append
>   "the person may write in Spanish; always write <matched fields> in English" and name the display
>   fields to write in Spanish. Each payload carries its `AIPromptLanguage` and names `promptLanguage`
>   / `termOfAddress` in the audit log. In English every prompt and audit row is byte-identical.
>   Recipe and product import prompts are unchanged: they extract a page's own text.
> - **§5.2 done for units, connectors and plurals.** `RecipeUnit.normalized` reads
>   `RecipeUnit.englishSpellings` — the one English unit table; the importer's hand-kept regex list
>   and its `tbsps`/`tsps` fold table are folded into it — then the active packs ("tazas", "cda.",
>   "porción"); the importer's line reader builds its alternatives from that table and drops a pack's
>   amount connector ("2 tazas de harina"). `MealItemSplitter` splits at "y" and "con" (kept before a
>   modifier or numeral, never inside a protected dish name), and `FoodItemSearch.matchVariants` adds
>   the Spanish singulars (-es, -ces → -z, -s). The keyword macro estimator, `classifyMealType`,
>   `WholeDescriptionFoodProbe`'s number words and `DishTemplateLexicon` stay English.
> - **§5.3 not done (owner's call, 2026-10-21).** Without the alias table a Spanish food query only
>   matches a catalog row whose USDA name carries the Spanish word; the AI decomposition above is what
>   carries a Spanish meal to the English catalog.
> - **§5.4 done.** `DiagnosticLanguage` folds accents and adds every pack's stems and whole words
>   ("toc", "regla" and "autista" only as whole words), so the privacy policy's claim holds for Spanish
>   text; `ItemNameModeration` adds every pack's stems and a whole-word pass ("puta" is inside
>   "reputation").
> - **Settings search.** Matching stays on the frozen English tokens; `SettingsSearchSynonyms` adds a
>   per-language table keyed by the frozen title, whose first Spanish synonym is each row's drafted
>   Spanish title.
> - **Owed:** the owner's review of every Spanish list (they are matching inputs a native speaker
>   should check, not copy), and a device pass with Apple Intelligence in Spanish once the drafts are
>   switched on.

> **Counts picked in code move to the catalog (2026-12-19).** The lines whose one-thing wording was a
> `count == 1` branch between two keys are now one key each, plural on the number: bottles, spaces saved, the
> location's delete message, an exercise's "Logged once", a session's exercises, the held photos, the meal
> confirmations, the passport's layovers and countries, Your world's `worldView.*` counts, the drive widget's
> spoken count and the lock screen's attempts. No words changed in any language, and rule I4 of
> `LocalizationBoundaryTests` no longer lets a `.one` / `.other` pair through. `CatalogPluralWordsTests` pins
> them at 0, 1 and several. **Still two keys, on purpose:** a word drawn apart from its number ("bottle",
> "airport", "new tile", the Stamp book's medals), because the catalog's compiler refuses a plural variation
> that does not show its number; the road trip's spoken tiles, whose number arrives already grouped
> ("1,280"); and a line that names the one thing and counts several.

> **§5.3, shown food names and regional foods (2026-12-02, owner's picks on the findings page).**
> - **Measured first** on main (240 foods, 40 meals, 90 recipe lines, Spain's and Mexico's words, AI off):
>   English found 221 of the 240 foods, Spanish 70; with AI on 59 of the foods and 45 of 93 meal foods
>   were right, and it invented foods, so the sentence above about the AI carrying Spanish was too hopeful.
> - **Search words done.** Each `LanguagePack` has a `FoodWordTable` (common words, plus each country's own
>   readings: a Spanish "tortilla" is an omelet, a Mexican one is corn), and `FoodQueryTranslation` reads
>   typed search, Log meal and recipe lines through it. The engine, its ranking and every stored name stay
>   English. The next language is one more table.
> - **Names done, for drawing only.** Every built-in generic food's name is translated ahead of time
>   (`FoodDataSource/FoodNames-<code>.json` → `FoodNames-<code>.sqlite`, bundled): the language's base name
>   and, only where it differs, a country's. `FoodNames.shown` is the one reader. English stays the identity:
>   what is saved, synced, shared, exported, matched and given to the model. The next language is one more
>   file. §3.4's note on `displayName` above still holds for the dish templates' review list.
> - **Regional data, as a bundled layer, not a downloaded pack.** `FoodCatalogRegional.sqlite`: Spain's
>   everyday foods as medians of AESAN's 2022 labels (BEDCA's terms, read in full, still forbid changing its
>   data) and regional dishes worked out from USDA foods. Region decides what leads (a device in Spain),
>   language decides words and names. No cleared general table exists for Mexico or Latin America. Ciqual
>   (fr) and BLS (de) stay cleared. §6's On-Demand Resources route is out of date: Apple deprecated it in
>   iOS 27 in favour of Background Assets, which 28,000 AESAN products or the branded catalog would use.

---

## 6. Phase 4 — Regional food data packs (the "USDA equivalents" answer)

**Question asked:** do other-language equivalents of the USDA data exist, and can the app download
the right one per system language? **Answer: yes, for exactly these three languages, and the
download mechanism the app already uses (On-Demand Resources) is the right delivery channel.**
No true 1:1 USDA twin exists anywhere (nothing else is 68k foods with rich portions), but the
national tables are real, free, and good:

| Source | Lang | Foods | Components | License / cost | Notes |
| --- | --- | --- | --- | --- | --- |
| USDA FDC (current) | en | ~68k | rich + portions | public domain | ships today (`FoodCatalog.sqlite`) |
| **CIQUAL 2025** (ANSES, France) | fr **+ en names** | ~3,484 | 74 incl. micros | **open data, free** | English name per food = easy QA/cross-map |
| **BLS 4.0** (MRI, Germany) | de | ~14k | very rich | **free since 4.0** (was ~€100+/seat) | the best non-US table; **verify redistribution terms for in-app embedding (D-L3)** |
| **BEDCA** (AESAN, Spain) | es | ~1k | EuroFIR-standard | free, usage conditions PDF | thin — pair with alias layer + USDA fallback |
| CNF 2015/2026 (Health Canada) | en + fr | ~5.7k | USDA-like | Crown open license | bilingual French names on USDA-style entries — auxiliary fr-name source |
| OpenFoodFacts | multi | ~3M branded | variable | ODbL (share-alike) | later, for international **barcodes** (the USDA branded DB is US-only) |

### Architecture
1. **Per-source importers** in the existing `FoodCatalogDatabaseBuilder` pipeline compile each
   national table into the **same `FoodCatalog.sqlite` schema** (per-100 g + FTS5 `unicode61`).
   FTS then works natively in the pack's language — no aliases needed for pack-covered foods.
2. **Namespaced IDs** (`ciqual:12345`, `bls:B123400`) so pack items can never collide with FDC
   ids. Logged meals denormalize their macros at log time, so past history survives a language
   switch either way — verify this holds for every logging path before shipping packs.
3. **Delivery: On-Demand Resources, one tag per language pack** (`food-catalog-fr`, `-de`, `-es`)
   — Apple-hosted, so it honors "no servers anyone operates," and the mechanism already exists:
   `BrandedCatalogResourceLoader.swift:4-27` does exactly this for the 364k-product branded DB.
   Request the pack matching the system language on first use; sizes are small (CIQUAL/BEDCA a
   few MB; BLS maybe ~10–15 MB).
4. **Attach as an additional source** via the existing multi-source seam
   (`BundledFoodStore.swift:29-34, 235-240` attaches the branded DB as a secondary source today).
   Locale pack ranks first for generic foods in that locale; USDA stays as fallback (English
   queries, recipes, AI-translated component names).
5. **Portions:** the national tables are mostly per-100 g with thin household-portion data —
   fine in practice, because es/fr/de food culture logs in grams; default those locales to
   gram-first entry.

### Sequencing
- **v1 (this plan's ship line):** alias layer (§5.3) + AI translation bridge (§5.1) over the
  existing USDA catalog. Search works in all three languages with zero data dependencies.
- **v2:** CIQUAL (fr) and BLS (de) packs — both big enough to be the primary generic catalog for
  their locale; BEDCA (es) pack + retained alias layer (BEDCA alone is too thin).
- OpenFoodFacts for non-US barcodes is its own later effort (ODbL obligations + pipeline).

---

## 7. Phase 5 — QA & release

- **Pseudolocalization + de-expansion pass** over the narrow surfaces (Live Activity, widgets,
  preset cards) before translation review.
- **Localized UI runs:** rewrite the ~181 English `staticTexts[…]` assertions across 20
  `FernletUITests` files to accessibility identifiers (many views already carry ids, e.g.
  `FirstAidView.swift:166`), then run the appearance suite per locale via `-AppleLanguages`.
- **Per-locale screenshot gallery** — the existing UX appearance harness
  ([[ux-appearance-test-harness]]) already produces galleries; parameterize by locale.
- **App Store:** localized metadata, keywords, screenshots for es/fr/de storefronts.
- **Privacy policy (D-L4):** translate `Docs/Privacy-Policy.md` + `PrivacyPolicyView.swift` copy
  per language with review (legal text — machine draft is not enough); until then the English
  policy ships in all storefronts (common indie practice, GDPR-tolerable, not ideal).

---

## 8. Open decisions

| # | Decision | Status |
| --- | --- | --- |
| D-L1 | Formality of address | **DECIDED 2026-07-19:** informal (tú / tu / du) everywhere, consistent with the companion voice. |
| D-L2 | Localize exercise names? | **DECIDED 2026-07-19:** localize display names; matching/tokens stay canonical English via catalog IDs (§3.4-3). English terms kept as searchable aliases. |
| D-L3 | Regional data packs go/no-go | OPEN — do v1 aliases first; green-light CIQUAL/BLS packs after verifying BLS 4.0 redistribution terms for in-app embedding and confirming pack-vs-USDA ranking UX. |
| D-L4 | Privacy-policy translation timing | **DECIDED 2026-07-19:** ship English policy with wave 1; translated+reviewed policies as fast-follow. |
| D-L5 | Crisis-resource table | OPEN — implemented 2026-08-19 in `CrisisResources.swift` (US, CA, GB, IE, ES, FR, DE, AU, NZ + no-number fallback), each number verified against the operator's own page. Owner still signs off the list before ship. |

## 9. Suggested execution order & rough effort

1. ~~**Phase 0** (locale bugs) — small, self-contained, testable; ship first. *Days.*~~ **DONE
   2026-08-19** — see the note in §2.
2. **Phase 1** (scaffolding + token/display forks) — mechanical but wide; the §3.4 forks are the
   only genuinely delicate part. *Days, plus a clean-build + full-suite gate.*
3. **Phase 3** (engines) — the AI output-language + English-component instruction and the unit
   vocabulary are the highest-value items; alias layer after. *Days.*
4. **Phase 2** (translations) — pipelined with native review. *Calendar time dominated by review.*
5. **Phase 5** QA per locale; **Phase 4 v2** (data packs) as its own follow-on project.

**Testing spine:** unit tests for the calendar helper, number parser, unit tables, alias
substitution, and region-gated crisis table; snapshot/appearance runs per locale; the full
`FernletTests` suite in batches ([[run-fernlet-tests-in-batches]]) at each phase end; a clean
build after every FernletDomainModel pass.
