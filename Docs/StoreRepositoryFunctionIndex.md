# Store, Repository, And Extracted Service Function Index

This index maps the core store, repository, persistence, and extracted store service functions to their responsibilities. Use it before adding data mutation, save/load, derived signal, retry queue, saved recipe, launch preparation, storage preference, or sealed-buffer behavior so existing lifecycle code is reused instead of duplicated.

**Last refreshed: 2026-08-20** (and 2026-09-30 for the recipe-share rows: `SavedRecipeService.shareText` retired, `FernletStore+RecipeShare.swift` added). This pass removed a hotspot row and a whole section for
`BundledFoodSeedingService`, a type that no longer exists in any form; corrected the
`loadPersistentStores` entry, which advertised a corrupt-store recovery capability the app does not
have; re-pointed the `Models.swift` section at the `FernletDomainModel` files it was split into; and
added the localization token/display rule. The 2026-08-09 pass added the AI routing/budget seam
(gate, router, quota, audit log), the `AppendOnlyRowStore` engine and the three ledger services built
on it, `RowPayloadCoders`, and the CloudKit heart-drop transport.


## Duplication Hotspots

| Need | Prefer Reusing |
| --- | --- |
| Mutating app state and scheduling persistence | `FernletStore.batchSnapshotPersistence(...)`, `FernletStore.mutateDay(date:_:)`, `SnapshotSaveCoordinator.schedule()` |
| Loading or saving the whole app snapshot | `FernletRepository.loadSnapshot(todayKey:)`, `saveSnapshot(_:)`, `CoreDataFernletRepository`, `LocalFernletRepository`. 2026-08 consolidation: both backends now assemble snapshots through the shared `FernletSnapshot.assembled(todayKey:day:from:)` (LocalPersistence), and their duplicated JSON encoder/decoder factories were consolidated into `RowPayloadCoders` (FernletFoundation). |
| Routing any AI call | `FernletAIGate.dispatch(tier:userInvoked:)` — never call a model provider directly; the gate is the sole quota-charge point and the sole capability cap. |
| Device-local (never-synced) counters and ledgers | `UserDefaultsAICallQuotaStore`, `FileAIAuditLogStore`, `WorkoutTombstoneStore`, `FileDeviceHealthResidueStore`, `GuidedPlanFile` (today's workout plan, one day's record) — the established pattern for state that must stay off the synced blob. **Derived data that must never leave the device** (not even in a device backup): `TierTwoMemoryStore` (LocalPersistence, 2026-09-23 owner decision) — a sidecar beside the local database, backup-excluded after every write, re-derived by the next save if lost. |
| Keeping a value off iCloud while THIS device keeps using it (HealthKit readings, 2026-09-23) | The strip/residue/overlay triple in `FernletPersistence/HealthKitStorageStrip.swift`: `FernletDay.strippingHealthKitValues()` (applied by the one sanitize boundary), `healthKitResidue` (what the strip removes), `overlayingHealthKitResidue(_:)` (puts it back on read), stored through `DeviceHealthResidueStoring`. `DiaryStore` overlays on every read and records a past day's residue in `mutatePastDay`; the facade records today's at the HealthKit ingestion points only (never on a save — see `FernletStore+HealthKitResidue.swift` for why). The same cache holds the HealthKit BODY-PROFILE import (`DeviceHealthBodyProfile`): record it with `FernletStore.recordHealthImportedBodyProfile(_:)`, read the profile through `effectiveUserProfile` / `effectiveSettings` (never `settings.userProfile` for anything computed from the body), and route a profile-screen edit through `applyEditedBodyProfile(_:)`. Do not add a second strip or a second cache for HealthKit values. |
| Writing anything INTO Apple Health (2026-09-23) | `HealthKitService.save(_:)` for samples, `HealthKitService.saveWorkout(_:)` for workouts — the only two doors, both behind the private `requireWriteSharing(_:)` gate (master switch AND that kind's own switch; a closed one throws `HealthKitServiceError.sharingTurnedOff`). Callers that would rather skip than catch ask `HealthKitServicing.isWriteSharingEnabled(for:)`. Never call `HKHealthStore` or build an `HKWorkoutBuilder` anywhere else — `HealthKitWriteGateTests` scans the tree for a third door. Deleting Fernlet's OWN samples at the user's request is deliberately NOT gated; an edit (delete-then-write) checks the write half first. |
| Append-only per-row cloud stores | `AppendOnlyRowStore` (CloudKitSync) — the generic engine behind the coin, milestone, and custom-item repositories. |
| Answering a failed store or file operation | `PersistenceFailureAudit.record(_:error:context:)` (FernletFoundation) — NEVER `assertionFailure` in the `catch`. A Core Data fetch/save/delete, a file write/remove, or the payload encode that feeds one can fail environmentally (complete-protection store unreadable while the device is locked, full disk, rolled-back context), so every such site audits the frozen dotted token plus the error's `NSError` domain/code and returns its existing `false`/empty result (P9 item 1, 2026-09-19). One exception to "returns its failure result": a batch row that will not ENCODE is skipped and audited while the batch still reports `true` (`AppendOnlyRowStore.append`, `DayRecordRepository.upsert`, `SavedRecipeRepository.upsert`) — a `false` would retry-loop on the same non-finite value forever, and the saved-recipe site clears `payloadData` so the dropped blob cannot out-vote the fresh legacy columns on the next read. Programmer-error guards (empty day key, unreachable enum case) keep their assert. |
| Past-date day edits | `FernletStore.loadDay(for:)`, `loadDays()`, `mutateDay(date:_:)`, `FernletRepository.updateDay(_:for:todayKey:)` |
| Main app Core Data / CloudKit container setup | `PersistenceController.reload(with:)`, `makeContainer(...)`, `configure(...)`. 2026-08 consolidation: the `NSAttributeDescription` factory previously duplicated across the CloudKitSync and PrivateStoreCore model builders now lives in `CoreDataModelBuilding.makeAttribute(...)` (FernletFoundation). |
| Local-only sealed narrative storage | `PrivatePersistenceController`, `JournalNarrativeRepository`, `MenstrualNarrativeRepository`, `PendingNarrativeBuffer`. 2026-08 consolidation: the four duplicated keyless bulk-delete sequences in the narrative/intimacy repositories were consolidated into `PrivateRowPlumbing.deleteRows(...)` (PrivateStoreCore), and `PendingNarrativeBuffer`'s raw SecItem keychain idiom now routes through the shared `KeychainItem` helpers (FernletFoundation). **2026-08-10 (backup coverage):** the sealed-backup surface first built on `MenstrualNarrativeRepository` — keyless row count, paged reader in a total order, all-or-nothing `insertAtomically`, and the injected-`UserDefaults` one-way divergence latch — is now mirrored on `JournalNarrativeRepository` (`narrativeCount` / `narratives(offset:limit:contentKey:)` / `insertAtomically` / `hasEverStoredNarrative`) and `IntimacyLogRepository` (`logCount` / `logs(offset:limit:contentKey:)` / `insertAtomically` / `hasEverStoredLog`). Three near-identical implementations by design (three entities, three column sealers); extend all three together or none. |
| Debounced snapshot saves and remote reloads | `SnapshotSaveCoordinator.schedule()`, `flushPending()`, `subscribeRemote(...)`. 2026-08 consolidation: the separate four-way debounced pending-write idiom in the row/ledger services was consolidated into `StoreCore/PendingWriteBuffer.swift` (`DebouncedRowBuffer` / `DebouncedAppendBuffer`), which now backs `SavedRecipeService`, `CustomItemService`, `CoinLedgerService`, and `MilestoneLedgerService`. |
| AI retry queue lifecycle | `AIRetryQueueService.queueMealRetry(_:)`, `clear(id:)`, `apply(_:)`, `reset()` |
| Scoring a day (any new input to the day score) | `DiaryStore.scoringInputs(for:journals:)` builds a `DayScoringInputs`; `scoreBreakdown(for:journals:)` scores it. Never call `FernletScoring.computeBreakdown` from a second place with its own argument list: that is how Home and the saved day drifted apart before 2026-12-01. New inputs reach `FernletScoring` as a small value type whose default is "no change". |
| Derived signal rebuilds | `DerivedSignalsService.rebuild(...)`, `scheduleDeferredRebuild(...)`, `DerivedSignalsRebuilder.rebuild(...)`, `DerivedSignalFactory.makeSignals(...)`. 2026-08 consolidation: the FeelingTag-to-mood-score table previously duplicated in `DerivedSignalFactory` and `TierTwoMemoryEngine` was consolidated into `FeelingTag.moodScore` (LocalPersistence/FeelingTagMoodScale.swift). |
| Saved URL recipe persistence and logging | `SavedRecipeService.add(_:)`, `update(_:)`, `delete(_:)`, `makeMeal(from:mealType:)`. 2026-08 consolidation: the service's debounce/pending-write plumbing now sits on the shared `DebouncedRowBuffer` (StoreCore/PendingWriteBuffer.swift), and the cloned per-row ledger repositories (coin/milestone/custom item) were consolidated onto the generic `AppendOnlyRowStore` engine (CloudKitSync). |
| Bundled catalog loading | `FoodCatalog.bundled(bundle:)` + `FoodCatalog.setUserItems(_:)` (FoodCatalog module), and `attachBrandedSource(_:)` / `detachBrandedSource()` for the On-Demand-Resource branded catalog. There is nothing to *seed*: the ~13k bundled foods are a read-only SQLite store queried on demand, so `DiaryStore.ensureBundledFoodItemsSeeded()` and `loadBundledFoodItemsForLaunch()` are deliberate no-op shims kept only so the launch/UI call sites keep a stable seam. `BundledFoodSeedingService` is GONE — if you are here because an older copy of this index sent you to it, do not recreate it. `FoodDataCatalog` is generation-time only (`foodItems(from:)`, `sourceJSONFoodItems(directory:)`); the app never reads the source JSON at runtime. |
| Launch photowall/past-day scores/companion thought prep | `LaunchPreparationService.prepare(store:)`, `PhotowallPhotoSelector.selectPhotoIDs(...)` |
| Keychain-backed storage preferences | `StoragePreferencesStore.update(_:)`, `StoragePreferences.defaultHealthKitCapabilityEnabled`. 2026-08 consolidation: the last inline duplicate of the preferences load (in `PersistenceController.shared`) was consolidated onto `StoragePreferencesStore.currentPreferences()`. |
| A user-visible string on a persisted model | FORK IT. See "Tokens vs. display" below — localizing a `rawValue` that a repository writes is silent data loss. |

## Tokens vs. display

Localization Phase 1 (2026-08-19) drew a line through every string in the codebase, and this
subsystem is on the dangerous side of it: **what a repository writes is a token, and tokens are
English forever.** Persist on the token, sign the token, prompt with the token, compare against the
token; render the label. Never the reverse, and never localize a raw value in place — the sealed
columns decode with `compactMap`, so a row whose key no longer matches is not an error, it is a row
that quietly disappears.

The types that were forked, and what to write:

| Type | Persist / compare | Render |
| --- | --- | --- |
| `CareGroup` | `token` (== the frozen `rawValue`) | `label` |
| `MealConfidence` | `token`; `legacyTokens` maps the pre-fork English phrases already sitting in users' blobs back to a case | `label` |
| `MealType` | `rawValue` (FROZEN — persisted on every meal AND the vocabulary the meal-parsing prompt hands the model, round-tripped as `MealType(rawValue:)`) | `displayName` |
| `WorkoutType` | `rawValue` (FROZEN — persisted on workout rows, matched by `WorkoutExerciseCatalog.inferType`, and part of the trainer export; the four legacy spellings stay decodable) | `displayName` |
| `CompanionState` | `rawValue` (FROZEN — persisted on `DailyHealthScore`, byte-mirrored by `WidgetCompanionState` in a SEPARATE PROCESS via the app-group snapshot, and a field of the Coach export schema) | `displayName` |
| `CoachPlanTokens` vocabularies | the token vocabularies, which are also what the export prompt publishes to plan authors | the app's own copy |

`Tests/FernletTests/LocalizationBoundaryTests.swift` is the wall: it pins those raw values case by
case and grep-walls `String(localized:)` inside `FernletKit/Sources` for the `bundle: .module`
argument a package needs (without it the lookup resolves against `Bundle.main`, finds nothing, and
silently returns the English literal). Run `Scripts/sync-string-catalogs.sh` after adding or changing
a user-facing string and commit the catalog diff with the code change.

## Store And Snapshot Contract

### Domain value types — `FernletKit/Sources/FernletDomainModel/` (formerly `Models.swift`)

`Models.swift` no longer exists. The SPM carve-up split it into the nonisolated, portable value
types of `FernletDomainModel`, and the rows below now live in:
`NutritionModels.swift` (meals, macros, micronutrients, food items, recipe ingredients, meal types),
`WorkoutModels.swift` (workouts, workout types, the exercise catalog),
`WellbeingModels.swift` (`FernletDay`, `HealthDailyContext`, hygiene/personal care, `MemoryNote`,
`GoalType`), `SettingsModel.swift` (`FernletSettings`, `UserNutritionProfile`, nutrition targets,
quick-log shortcuts), `NavigationEnums.swift` (`HomeWidget`, shortcut normalization), and
`CompanionModels.swift` (`CompanionState` and friends). Grep the symbol, not the filename — the
split is by concern, not alphabetical.

| Function Or Type | What It Does |
| --- | --- |
| `FernletDay.init(...)` | Creates the per-day aggregate for meals, workouts, journals, sleep, hydration, hygiene, personal-care IDs, and HealthKit context. |
| `FernletDay.init(from:)` | Decodes older saved days while defaulting missing collections and context fields. |
| `HealthDailyContext.merge(_:)` | Merges newly imported HealthKit sub-contexts without wiping absent existing sections. |
| `FernletSettings.init(from:)` | Decodes app settings with defaults for newer fields such as AI, onboarding, widgets, proximity, and recipe-share flags. |
| `HomeWidget.normalized(_:)` | De-duplicates home widgets, keeps allowed order/count, and supplies defaults when needed. |
| `FernletShortcut.normalizedQuickLog(_:)` | De-duplicates quick log shortcuts and falls back to default quick-log items. |
| `FernletShortcut.visibleQuickLog(_:allowsIntimacy:)` | Filters intimacy shortcut visibility based on age/permission gating. |
| `FernletShortcut.selectableQuickLogItems(allowsIntimacy:)` | Returns shortcut options available for settings customization. |
| `UserNutritionProfile.weightKilograms` / `heightCentimeters` | Converts imperial profile fields for nutrition target math. |
| `Meal.calories` | Returns the current macro-derived calorie total. |
| `Meal.copyForToday(mealType:)` | Copies a meal with a new ID and current logged timestamp for repeat logging, optionally re-slotting it. |
| `Meal.init(from:)` | Decodes meals while preserving compatibility with older macro, source, confidence, component, and photo fields. |
| `Macros.calories` | Computes calories from protein, carbs, and fat, plus alcohol at 7 kcal a gram, with the fibre inside the carbs at 2 instead of 4. |
| `Macros.fiberInsideCarbs(stated:of:statedCalories:)` | Decides, from a label's own calories, whether its stated fibre is inside its carbohydrate (US) or beside it (European). |
| `Micronutrients.totals(for:)` | Aggregates micronutrient snapshots across meals. |
| `Micronutrients.populatedFieldCount` / `completeness` / `hasAnyValue` | Measure micronutrient data coverage. |
| `Micronutrients.scaled(by:)` | Scales all populated micronutrient values by a recipe/portion multiplier. |
| `Micronutrients.add(_:)` | Adds another micronutrient set into the receiver while preserving nil semantics. |
| `MicronutrientGapAnalyzer.gaps(from:windowDays:minimumDataDayFraction:)` | Computes covered/gap/unknown nutrient statuses over a 7- or 14-day window, measured against the days that carry micronutrient data; returns none until the window holds `minimumDataDayFraction` (owner-tunable, 1.0 = a full window) of its days with data. |
| `FoodItem.calories` | Returns macro calories for catalog or custom food items. |
| `FoodSelectionPlan.ingredients` | Flattens planned meal items into one ingredient list. |
| `MealItemSplitter.items(from:)` | Splits a free-form meal description into candidate item phrases. |
| `FoodSelectionCandidateBuilder.candidates(for:foodItems:limit:)` | Builds ranked candidate food items from search phrases and catalog matches. |
| `RecipeUnit.normalized(_:)` | Maps free-form unit strings to known recipe units. |
| `RecipeIngredient.scaledMacros(using:)` | Computes ingredient macros using food item serving/gram equivalence. |
| `RecipeIngredient.scaledMicronutrients(using:)` | Computes ingredient micronutrients using the same scaling rules as macros. |
| `ManualRecipeIngredientInput.macros` / `trimmedName` | Exposes cleaned manual ingredient values for recipe creation. |
| `ManualRecipeIngredientInput.resolvedMacros(foodItems:)` | Uses a selected catalog food item when present, otherwise manual macro entry. |
| `ManualRecipeIngredientInput.selectedFoodItem(in:)` | Resolves the selected food item ID against a supplied catalog. |
| `Macros.scaled(by:)` | Scales macro grams for portions and recipe ingredient math. |
| `FoodItem.preferredRecipeUnit` | Chooses the best default recipe unit from serving metadata and portions. |
| `FoodItem.defaultRecipeQuantity(for:)` | Supplies a reasonable starting quantity for a recipe unit. |
| `FoodItem.gramsEquivalent(quantity:unit:)` | Converts a quantity/unit pair to grams when portion data supports it. |
| `FoodPortion.recipeUnit` | Maps food portion text to a `RecipeUnit` when possible. |
| `FoodPortion.grams(for:)` | Converts portion quantity to grams. |
| `NutritionTargets.macroTotals` | Exposes target macros in the same aggregate type used by meals. |
| `NutritionTargetCalculator.targets(for:)` | Computes calorie, protein, carb, fat, fiber, sodium, and saturated-fat targets from settings. |
| `Workout.exerciseLines` | Splits workout exercise text into trimmed lines for display and classification. |
| `Workout.inferredCategory` | Infers workout category from explicit type or exercise text. |
| `Workout.init(from:)` / `encode(to:)` | Preserve compatibility for newer activity, muscle, HealthKit, and planning fields. |
| `Workout.exerciseResults` | Additive optional per-lift record (`ExerciseResult`: prescribed sets/reps and weight range, weight picked, edited reps, per-set weights when they differed, effort, override reason) — written by a guided session, by the Log sheet's set-by-set entry, and by a correction in the Edit sheet (`WorkoutSetEditing`, saved through `updateWorkout`); encoded only when set, capped at 64 on decode, nameless entries dropped, a newer build's unknown keys parked and written back. The load planner reads it (`WorkoutLoadContextBuilder`); the same facts are in `exercises` as text, rewritten with every correction. |
| `Workout.rowingLog` / `applyRowingLog(_:)` | Additive optional erg row (`RowingLog`: pieces of time-to-the-tenth and meters, rest, piece kind; at most 30 pieces, invalid ones dropped, a newer build's keys parked). Encoded only when set; inside the day blob, so no CloudKit record shape changes. `applyRowingLog` fills a whole row's (`activityType == .rowing`) `duration` and `distanceMiles` from the totals (a guided row keeps the longer minutes); a gym session's row leaves the session's numbers alone. Written by the Log sheet, the Edit sheet and the guided done screen (`saveRowingLog`, through `updateWorkout`). |
| `WorkoutExerciseCatalog.inferredCategory(for workout:)` | Infers workout category from a `Workout`. |
| `WorkoutExerciseCatalog.inferredCategory(for text:)` | Scores free-form exercise text against known movement categories. |
| `WorkoutExerciseCatalog.targetSummary(for:)` | Produces a muscle/equipment summary for a workout. |
| `WorkoutExerciseCatalog.search(_:)` | Searches bundled exercise targets. |
| `SleepQuality.description` | Returns human-readable sleep-quality copy. |
| `HygieneItem.label` / `systemImage` / `group` | Centralize personal-care display metadata. |
| `PersonalCareTask.defaultTasks` | Defines default hygiene-backed personal-care tasks. |
| `PersonalCareTask.defaultHygieneItem` | Maps a task back to its legacy hygiene item when present. |
| `PersonalCareTask.custom(label:group:)` | Creates a stable-ID custom personal-care task. |
| `PersonalCareTask.normalized(_:)` | De-duplicates tasks and preserves display-safe defaults. |
| `MemoryNote.emotionOnly(for:)` (`JournalMemoryCapture.swift`) | Mints a journal entry's Core Memory as its `FeelingTag` token with no text (entries under 20 characters mint none). Replaced `fromJournal`, which stored a 120-character excerpt (owner decision 2026-09-23). |
| `JournalMemorySummaryPolicy.accepted(_:entryText:)` (`JournalMemoryCapture.swift`) | Accepts an AI journal summary as memory text only if bounded, free of diagnostic language, and not verbatim / a prefix / an excerpt of the entry. |
| `GoalType.init(from:)` | Decodes goal types with compatibility for older/raw values. |

### `LocalFernletRepository.swift`

| Function Or Type | What It Does |
| --- | --- |
| `FernletRepository` protocol | Defines the shared load/save/update contract used by local JSON and Core Data repositories. |
| `FernletRepository.loadDay(for:todayKey:)` default | Loads a snapshot for a date key and returns its day aggregate. |
| `FernletSnapshot.init(...)` | Builds the full persisted snapshot contract for current day, settings, history, food, recipes, scores, retry, proximity logs/trust, and audit data. |
| `FernletSnapshot.init(from:)` | Decodes snapshots with defaults for fields added after older saved data. |
| `LocalFernletDatabase.init(from:)` | Decodes the full local database with defaults for older schema fields and derived tables. |
| `FernletSnapshot.assembled(todayKey:day:from:)` | Shared read-side slice mapping — builds the snapshot from an already-resolved day plus a `LocalFernletDatabase`'s aggregate slices. Both repositories call it; day resolution stays at the call sites because it differs per backend. The read-side counterpart of `LocalFernletDatabase.apply(_:maxStoredDays:)`. |
| `LocalFernletRepository.init(fileURL:)` | Resolves the JSON database URL and configures coding through `RowPayloadCoders` (pretty-printed). |
| `loadSnapshot(todayKey:)` | Loads the database, selects or creates today's day, and returns `FernletSnapshot.assembled(...)`. |
| `saveSnapshot(_:)` | Applies a snapshot, rebuilds derived tables, atomically writes the JSON database, then refreshes the device-local Tier-2 sidecar from the same day window. |
| `updateDay(_:for:todayKey:)` | Replaces one date's day, rebuilds derived tables, saves without rebuilding the whole store state in memory, then refreshes the Tier-2 sidecar. |
| `databaseFileURL()` | Exposes the JSON file URL for diagnostics or migration code. |
| `storageDescription()` | Returns the visible local storage description. |
| `loadAllDays()` | Decodes the database and returns all stored day aggregates. |
| `loadAllDaysWithUnreadable()` | `loadAllDays()` as a `DayHistoryRead` that does not account for every row while the file is in read-only recovery (unreadable or undecodable) — the read the journal Sealed backup's snapshot uses (B3 fix rounds 1 and 2). The file decodes whole or not at all, so no single day is ever named unreadable. |
| `loadTierTwoMemories()` | Reads tier-two memory records from the device-local `TierTwoMemoryStore` sidecar — never from the database file (2026-09-23). |
| `loadDatabaseForMigration(todayKey:)` | Exposes private database loading to Core Data migration. |
| `loadDatabase(todayKey:)` | Loads JSON if present, otherwise builds a migrated legacy database. |
| `decodeDatabase(_:todayKey:)` | Decodes JSON into `LocalFernletDatabase`, falling back to legacy migration on failure. |
| `saveDatabase(_:)` | Encodes the database and writes it after ensuring the directory exists. |
| `ensureDirectoryExists()` | Creates the Application Support/Fernlet directory tree. |
| `write(_:)` | Writes protected JSON atomically. |
| `migratedDatabase(todayKey:)` | Creates a database from legacy `UserDefaults` keys. |
| `loadLegacy(_:key:)` | Decodes one legacy `UserDefaults` value. |
| `defaultFileURL()` | Builds the default Application Support JSON path. |
| `RowPayloadCoders.makeEncoder(prettyPrinted:)` / `makeDecoder()` | The shared sorted-keys + ISO-8601 coder config (FernletFoundation) that replaced this file's private `makeEncoder()` / `makeDecoder()`; this repository opts into `prettyPrinted` for its on-disk blob. |
| `LegacyKeys.day(_:)` | Builds the legacy per-day `UserDefaults` key. |
| `LocalFernletDatabase.apply(_:maxStoredDays:)` | Copies snapshot fields into the database, updates `updatedAt`, and trims the blob's own `days` window when a bound is passed (the Core Data path bounds it; the local path passes nil). |
| `LocalFernletDatabase.rebuildDerivedTables(todayKey:recentDays:)` | Rebuilds the daily, meal, workout, and journal tables, optionally over an injected bounded day window. Tier-two memories are no longer a database slice — the repositories refresh `TierTwoMemoryStore` after a successful save instead. |
| `sortedDayPairs(_:)` | Orders day records oldest-first by date key (module-internal: the local repository reuses one ordering for the derived tables and the Tier-2 refresh). |
| `makeDailyLogs(from:)` | Builds daily rollup records from stored days. |
| `makeMealLogs(from:)` | Builds capped meal log records with daily macro totals. |
| `makeWorkoutLogs(from:)` | Builds capped workout log records. |
| `makeJournalLogs(from:)` | Builds capped journal log records. |
| `DailyLogRecord.init(dateKey:day:)` | Converts a day into daily score/audit fields. |
| `DailyLogRecord.init(from:)` | Decodes older daily logs with defaults for optional fields. |
| `MealLogRecord.init(dateKey:meal:totals:)` | Converts a meal into a denormalized log row. |
| `MealLogRecord.init(from:)` | Decodes older meal logs with default source and micronutrient fields. |
| `WorkoutLogRecord.init(dateKey:workout:)` | Converts a workout into a denormalized log row. |
| `JournalLogRecord.init(dateKey:journal:)` | Converts a journal into a capped log row. |
| `MacroTotals.init(meals:)` | Computes macro totals with per-day meal caps. |
| `DerivedSignalFactory.makeSignals(from:todayKey:isSickToday:)` | Produces mood, energy, eating, progression, readiness, and micronutrient signals for a recent window. |
| `moodTrend(from:start:end:)` | Classifies mood direction and gentleness need from journal tags. |
| `energyTrend(from:start:end:)` | Classifies energy trend from sleep, mood, and training load. |
| `eatingPattern(from:start:end:)` | Classifies meal consistency, skipped days, and protein-forward patterns. |
| `intensityReadiness(from:start:end:isSickToday:)` | Classifies suggested training intensity from recent load, energy, meals, and hard workouts; a day marked unwell is `needs rest` first (spec §6a). |
| `progressionTrend(from:start:end:)` | Compares older/newer training load to classify building, deloading, or steady patterns. |
| `micronutrientTrend(from:start:end:windowDays:)` | Converts nutrient gap analysis into a derived signal. |
| `dailyMoodScores(from:)` / `dailyEnergyScores(from:)` | Convert day records into trend input scores. |
| `trendValue(scores:rising:falling:steady:)` | Converts score deltas into trend labels. |
| `sleepEnergyScore(_:healthSleepHours:)` / `dailyTrainingLoad(_:)` / `average(_:)` | Shared scoring helpers for derived signal logic. |
| `FeelingTag.moodScore` | The single 0.2–1.0 tag-to-mood-score scale (`FeelingTagMoodScale.swift`), replacing the private `moodScore(_:)` copies this factory and `TierTwoMemoryEngine` each carried. |
| `TierTwoMemoryEngine.updateInferences(existing:from:goals:)` | Updates longer-term behavioral memory records only when state changes. Driven only by `TierTwoMemoryStore.refresh(from:goals:)`. |
| `TierTwoMemoryStore.refresh(from:goals:)` | Runs the engine against the persisted records and rewrites the sidecar only when the result changed; best-effort (audited, retried by the next save), never fails the caller's save. |
| `TierTwoMemoryStore.deviceWindow(restoringHealthKitTo:from:limit:)` | The window the device-local refresh reads on this device (2026-10-18, tracker §2.6): a repository's stripped window with each day's HealthKit residue overlaid, plus residue-only days that have logged content, newest `limit` kept oldest-first — the window as it read before the 2026-09-23 strip. Device-local only: feeds the Tier-2 sidecar, never the synced derived tables. |
| `TierTwoMemoryStore.load()` / `purge()` / `sidecarURL(besideDatabaseAt:)` | Reads the device-local records; deletes the sidecar for "delete everything"; derives the per-database sidecar path (`<stem>-TierTwoMemories.json`). |
| `prune(_:)` | Caps tier-two memories per category and globally, preferring active/recent records. |
| `goalBehaviorGap(window:goals:)` | Infers alignment between stated goals and logged behavior. |
| `consistencyProfile(window:)` | Infers overall logging consistency. |
| `journalAvoidancePattern(window:)` | Detects repeated avoidance language in journal text. |
| `workoutMoodCorrelation(window:)` | Compares mood on workout days versus rest days. |

### `CoreDataFernletRepository.swift`

| Function | What It Does |
| --- | --- |
| `remoteChangePublisher` | Exposes repository-level remote-change notifications after cache invalidation. |
| `init(controller:legacyRepository:)` | Wires the Core Data controller, legacy JSON migrator, coders, and remote-change subscription. |
| `loadSnapshot(todayKey:)` | Synchronously loads the database and maps it into a snapshot. |
| `loadSnapshotAsync(todayKey:)` | Async-loads and decodes the Core Data payload, using cache when possible and migrating legacy data when no record exists. |
| `loadDay(for:todayKey:)` | Loads one day from the cached/persisted database. |
| `saveSnapshot(_:)` | Looks for an outside change, writes today's row, lays the snapshot over the record (a three-way merge when the record is not the one the app's copy was made from), saves the payload to Core Data unless its content is unchanged, then refreshes the device-local Tier-2 sidecar from the same bounded window. |
| `updateDay(_:for:todayKey:)` | Looks for an outside change, writes one date's row, refreshes the day-content summary, saves, then refreshes the Tier-2 sidecar. |
| `tierTwoRefresher` / `refreshTierTwo(from:goals:)` | The post-save Tier-2 refresh (2026-10-18, tracker §2.6): hands the stripped window and the blob's goals to the app's installed refresher (which restores this device's HealthKit residue), else refreshes `tierTwoMemoryStore` itself. HealthKit values never enter this repository. |
| `storageDescription()` | Returns the user-facing storage location string. |
| `invalidateCache()` | Clears cached database state and emits a remote-change event. |
| `checkForOutsideChange()` / `noticeOutsideChange()` | Drops the memos and tells the store layer when the record moved, when two records were joined, or when persistent history holds a transaction on a synced entity by anyone but this app. Run on every remote-change notification, before every save, and when the app comes to the front. |
| `adoptServedSnapshot()` | The app now holds what the last load served; its next save's changes are measured against that copy. |
| `loadAllDays()` | Returns all days from the current database payload (the memo, else `readAllDays()`). |
| `loadAllDaysWithUnreadable()` / `readAllDays()` | The day history that says what it could not read (B3 fix rounds 1 and 2): `DayRecordRepository.loadAllWithUnreadable()` names the day of every row whose payload will not decode (`unreadableDayKeys` — the journal snapshot keeps every entry on it instead of stopping over a row nothing heals) and does not account for every row after a failed fetch or with a row that has no date key, nor does read-only recovery; the memo keeps the unreadable days of the read that installed it (`cachedUnreadableDayKeys`, nil when that read did not account for every row, and such a memo is dropped and read again, never served here). `readAllDays()` is the shared uncached read (rows, blob-only overlay, memo install). Two rows for one day (two devices that each first-wrote it) come back MERGED by entry id (`DuplicateDayRows`, bug confirmation 2026-10-15 §3), and the read writes that merge into the newest row before it deletes an older one; one row both devices rewrite is still last-writer-wins (the write side merges nothing yet). The protocol defaults (`FernletRepository`, `DayRecordRepositoring`) call every read whole — only stateless doubles may inherit them. |
| `loadTierTwoMemories()` | Returns tier-two memory records from the device-local sidecar it shares with its legacy repository — the mirrored payload has carried none since 2026-09-23. |
| `loadDatabase(todayKey:)` | Uses cache, fetches the primary record, migrates from legacy JSON when absent, and decodes payload data. |
| `saveDatabase(_:)` | Encodes the database into the single primary Core Data record and updates cache metadata. |
| `fetchRecordUpdatedAt()` | Reads the latest primary record timestamp. |
| `fetchRecordResult()` | Fetches the primary `FernletDatabaseRecord` by record ID, distinguishing a found record, no record, and a failed fetch. |
| `persistenceController` | The Core Data stack the repository persists through — for the app-side HealthKit legacy scrub, which must run on the same store (a test store is in memory). |
| `migrateDatabase(todayKey:)` | Loads the legacy local database for first Core Data save. |
| `snapshot(from:todayKey:)` | Resolves today's day from its `DayRecord` row (with the pre-migration blob fallback), then maps the blob-held aggregates through the shared `FernletSnapshot.assembled(todayKey:day:from:)`. |
| `decodeDatabaseAsync(from:)` | Decodes the payload off the main synchronous path while keeping signpost timing. |
| `RowPayloadCoders.makeEncoder(prettyPrinted:)` / `makeDecoder()` | The shared sorted-keys + ISO-8601 payload coder config this repository (and every other per-row store) encodes through; it moved from `CloudKitSync` to `FernletFoundation`. |

### `FernletStore.swift`

| Function Or Property | What It Does |
| --- | --- |
| `allFoodItems` | Combines bundled and user food catalogs for searches and meal building. |
| `webImportedFoodItems` | Filters saved food items to web imports. |
| `dataAttribution(for:)` (→ `DiaryStore.dataAttribution(for:)`) | A meal's licence attribution (2026-10-18, tracker §2.6): "Data from Open Food Facts (ODbL)" when a component was logged from an Open Food Facts import, resolved through `Meal.attributionLines(sourceOfFood:)` against `foodItems`; nil otherwise (USDA is CC0). Drawn by `MealRow` and the day detail, and exported as `MealExport.attribution`. |
| `allowsWebNutritionLookup` | Gates web lookup behind settings and AI availability. |
| `savedRecipes`, `trustedProximityPeers`, `trainerAuditEvents`, `retryQueue`, `derivedSignals` | Expose extracted service/vault state through the store. |
| `init(date:repository:savedRecipeRepository:customItemRepository:coinLedgerRepository:milestoneLedgerRepository:healthKitService:journalNarrativeRepository:foodCatalog:sensitiveVisibilityDefaults:aiAuditLogStore:appGroupDirectory:sharedRecipeImportQueueFileURL:photoDocumentsDirectory:proximitySupportDirectory:heartDropKeychainService:aiQuotaDefaults:)` | Every dependency is defaulted; loads the active repository snapshot, saved recipes, custom items, coin/milestone ledgers, trust vault, retry queue, journal repository, inspector, save hooks, derived signals, and remote reload subscription. **Seven of these are per-instance ISOLATION seams**, each nil/`.standard` meaning the production identity: `appGroupDirectory` (guided + cooking run state, widget queue, widget snapshot), `sharedRecipeImportQueueFileURL` (the share-extension recipe inbox — the app-group container's other tenant, a file rather than a directory), `photoDocumentsDirectory` (own-photo corpora), `proximitySupportDirectory` (the whole proximity sidecar root), `heartDropKeychainService` (the sealed sidecars' key), `aiQuotaDefaults` (the AI-call counter's defaults suite), `sensitiveVisibilityDefaults` (the period/intimacy visibility resolution **and** the age verdict, which share one suite by design — and, since 2026-09-23, the first-workout Health-offer fact). Tests pass their own so a wipe in one store cannot reach another's — seven grep-walls in `Tests/FernletTests/PhotoDirectoryIsolationTests` enforce it. An eighth parameter, `deviceHealthResidueStore` (2026-09-23, this device's HealthKit residue cache), inverts the convention on purpose: nil is a fresh IN-MEMORY cache per store, not production, so it needs no grep-wall; `FernletStore.load` (the launch path) passes `FileDeviceHealthResidueStore.production`, and the test helpers forward it for simulated relaunches (the forwarding wall's `isolationSeams` lists it). |
| `private init(snapshot:todayKey:repository:savedRecipeService:customItemService:coinLedgerService:milestoneLedgerService:healthKitService:foodCatalog:)` | Builds a store from an already loaded snapshot for async startup. |
| `hubContentKeyProvider` / `sealedBackupContentKey` | The sealed backups' key source: `ContentView` wires the provider to `lockService.contentKey(for: .privateHub)`, so every payload reads the Private tab's key in both passcode modes and on every section (it used to be the journal section's key, nil on the Cycle section — review R2-F1, invariant I28). Nil while the tab is closed. |
| `sealedBackupRestoreHold` / `sealedBackupRestoreAwaitsOwner` / `sealedBackupKeepsPreResetCopy(of:)` / `recordSealedBackupCloudCopyDeleted(_:)` / `sealedBackupPayloadsKeptForOwner` | The persisted `fernlet.sealedBackup.restoreAwaitsOwner` bit and its per-payload record `fernlet.sealedBackup.preResetCopies` (`SealedBackupRestoreHold`); while set, every AMBIENT restore (launch pass, Private settle, un-hide) skips — the user's own restore still runs — and every re-upload (`retryDeferredReuploadIfNeeded`, the escrow adopt's re-seal) of a payload whose backup was on at the reset is held with its deferral flag left set, so the pre-reset cloud copy is not replaced by the post-reset store. A disable reconcile that deletes a payload's chunk set (the user's switch, delete-all's leg) drops it from the record, so its new entries upload again (review N-1). Kept by delete-all. `releaseSealedBackupRestoreHold()` / `releaseSealedBackupRestoreHoldForOwner()` — Privacy & Data's owner-checked "Restore" — drop only the ambient bit; `recordSealedBackupPreResetCopySettled(_:)` drops a payload from the record once its restore has landed (`.restored` / `.nothingToRestore`), so a kept copy is pulled back before any re-upload replaces it. |
| `handleAppLockResetCompleted(clearBookkeeping:)` | The app-lock reset funnel (§9.21), fired by `FernletLockService.onResetCompleted`: moves the Sealed backup work epoch FIRST (a suspended v2 pass fails its next gate; a commit already past its first save finishes uploading pre-reset ciphertext with no bookkeeping), holds ambient restores for the owner, clears the three divergence latches and every v2 payload's bookkeeping (`SealedBackupBookkeeping.clearForKeyLoss`: marker REOPENED, accepted and observed heads forgotten; the in-flight generation kept), drops every pending explicit backup choice (`sealedBackupKeyLossForgotPendingChoices()`, also told by the "can't open" check's `clearBackupBookkeeping`) and the v2 statuses, and sets both legacy cycle-import halves done. |
| `sealedBackupBookkeeping` / `seedSealedBackupBookkeepingOnce()` | The Sealed backup v2 bookkeeping (`SealedBackupBookkeeping`, isolated per test store): restore markers, install-bound accepted heads, observed foreign heads, in-flight generations (design 2026-09-30 §4.3; the in-flight generation from the B1 fix round, E2's bound on "own"). The launch wiring seeds every v2 marker ONCE from `sealedBackupMarkerSeed(_:)` — its legacy latch, or UNRESOLVED while the owner hold still keeps that payload's pre-reset copy (B3 fix round 1: an upgrade with a released hold and a refused v1 restore would otherwise seed resolved and strand the copy and every export) — and, while that backup is on, owes one export (R1-BR-11). Unit B2: `attachIntimacyLogStore(_:)` hands the coordinator the app's ONE intimacy funnel (ContentView's, BEFORE the seed), and `sealedBackupLegacyLatch(_:)` seeds the intimate-log marker from that funnel's `hasEverStoredLog` — never seeded while no funnel is attached, so a missing funnel cannot seed "never stored" and let a stale copy merge back. Unit B3: the journal marker seeds from the coordinator's sealed journal repository's `hasEverStoredNarrative` (with its row-count backfill — `FernletStore`'s own repository when it is the concrete one). |
| `markSealedBackupDirty(_:)` / `sealedBackupMutationEpoch(_:)` / `isSealedBackupReuploadOwed(_:)` | Every sealed-store mutation hook (§4.4): moves the payload's in-memory mutation epoch — the ONE "did it move" witness (R2-F8) — and sets the persisted re-upload flag, with no preferences read (R2-F14), never during "Delete everything" (R2-F10), never touching a switch. |
| `sealedBackupPreferencesProvider` / `sealedBackupPreferences` | Where the Sealed backup gates read sync and the backup switches: `ContentView` wires the app's in-memory `StoragePreferencesStore.preferences` (§4.2 G4). |
| `sealedBackupEngine` / `sealedBackupWorkEpoch` / `requestSealedBackupHubSettle()` / `sealedBackupHubSessionEnded()` / `stopSealedBackupsBeforeCloudDelete()` | The v2 engine the store owns through its coordinator; the work epoch `stopWritersForWipe` and the reset funnel move; the once-per-hub-session settle `ContentView` asks for on any Private section and the session end that resets spacing; and the wait Privacy & Data's "Stop syncing and delete iCloud data" runs after sync went off and before its cloud delete (the open finding on 8f808232). Delete-all awaits `engine.quiesceForWipe()` before its cloud leg. |
| `sealedBackupV2Status` / `periodBackupExportState` / `sealedBackupAttentionOutcome(_:)` / `periodBackupSlotIsAnotherIPhones` / `recordSealedBackupV2StatusesCleared()` | The engine's observable per-payload status, and what Privacy & Data derives from it for the period backup: another iPhone's set (else, after a relaunch, the persisted observation), a restore waiting for its key from iCloud Keychain (named as waiting, never as another key's set), a set sealed with another key or damaged, or a restore whose set will not authenticate (each offers Start new, behind its own confirmation), a set the restore refused as older (Restore it here / Replace), entries that cannot open — through `PeriodBackupExportState.derive` — nothing in duress, while hidden or while an explicit choice waits; the existing restore-status sentence for a missing key, a damaged set or one a newer build wrote; and whether turning the switch off would keep another iPhone's slot. Unit B2: `intimacyBackupRowState` (`SealedBackupV2RowState.derive` over the engine status, the pending intent, the refused set and the persisted hold / marker / observation / owed upload — `.none` while intimacy is hidden, under 16 or in duress) and `intimacyBackupSlotIsAnotherIPhones` (the turn-off confirmation that keeps another iPhone's slot); `sealedBackupAttentionOutcome(.intimacyLogs)` is nil (its rows speak). |
| `settleSealedPeriodBackup()` / `restorePeriodBackup()` / `restorePeriodBackupHere(_:)` / `replacePeriodBackupWithThisIPhone(_:)` / `startNewPeriodBackup()` | Thin wrappers over `SealedBackupCoordinator`'s engine façades: a hub-settle pass (restore while unresolved, then export), the restore phase alone, and Privacy & Data's explicit choices — in-memory intents carried out now when the Private tab is open, else at the next hub settle. The un-hide asks the engine for an ambient pass (a no-op while the Private tab is closed). Unit B2: `restoreIntimacyBackup()` (the intimate-log merge restore on its own) and `carryOutIntimacyBackupChoice(_:)` (Privacy & Data's confirmed "Restore it here" / "Restore anyway" / "Replace" / "Start a new backup" / "Remove them", recorded as engine intents through the coordinator's generic v2 façades). The intimacy un-hide is `engine.request([.intimacyLogs], .unhide)` — no task of its own. |
| `privateSectionBackupSettleTask` | The Private tab's settle request — `ContentView`'s 300 ms wait after the hub opens, before it asks the Sealed backup v2 engine for the hub session's pass (since unit B3 every payload is on the engine, so no v1 section settle is left) — held so `stopWritersForWipe` and the tab closing cancel it before it asks (review U5-backup-v2-C-U5-3 / L-U5-R4). Every pass runs on the engine's own held worker, which the wipe quiesces. |
| `releaseSealedBackupRestoreHoldKeepingNothing(preferences:)` | Privacy & Data's owner-hold helper (review U5-backup-v2-C-U5-5): releases a reset hold that keeps no enabled backup's copy, called once the screen's device-owner check passed. (`sealedBackupPayloadsBlockedForOwner` / `replacePreResetSealedBackupWithThisIPhone(_:)` are gone since unit B3: the journal restore is a merge, so no released pre-reset copy is ever "blocked".) |
| `score` / `companionState` | Compute current day score and companion state from store data. Since 2026-12-01 `score` is `diary.scoreBreakdown(for: day, journals: todayJournals).overall`: the diary's one input builder, the same one a saved day uses (the background recompute behind the widget reads `companionState`, so it uses it too). |
| `scoringNutrientGaps(for:)` / `FernletStore.scoringNutrientGaps(from:dayKey:)` | The nutrient gaps the micronutrient nudge reads for a day key, one entry per nutrient, installed on the diary with `attachScoringNutrientGaps(_:)`. Today reads every gap the derived signals hold; a past day reads them only while the signals' window (`windowStart`) still reaches back to it. |
| `periodWellbeingByDay` | Per-day sleep/mood/exercise/nutrition readings for the period bridge, from `dailyScores`. Mood is the unweighted `"mood"` entry (else the legacy `"journal"`); sleep is the unweighted `"legacySleep"` entry (`FernletScoring.legacySleepComponentKey`, today's sleep formula) and falls back to `"sleep"` on a row saved before the richer sleep score, so `PeriodPhaseTrendEngine` never mixes two scales. Exercise and nutrition follow the same rule since formula 3: the unweighted `"legacyWorkout"` and `"legacyMeal"` entries (`FernletScoring.legacyWorkoutComponentKey`, `legacyMealComponentKey`), falling back to `"workout"` and `"meal"` on a row saved before the richer food and exercise scores. |
| `macroTotals` / `micronutrientTotals` / `nutritionTargets` | Compute nutrition aggregates and targets for current settings/day. |
| `tierTwoMemories` | Loads behavioral memory records from the repository. |
| `personalCareTasks` | Returns normalized settings-backed personal-care tasks. |
| `personalCareProgress(for:)` | Counts completed personal-care tasks for a day. |
| `isPersonalCareTaskCompleted(_:in:)` | Checks completion by task ID or legacy hygiene item. |
| `recordDayScore(for:)` | Saves a past day's score in `dailyScores` when it has no row yet (the launch pass); a row already there is kept. |
| `removeRetiredDaySummaryFile()` | Deletes the folder older builds kept AI day summaries in (launch pass). `DiaryStore.rescoreSavedDay(for:)` scores a saved day again after an edit. |
| `storeCompanionThought(_:)` | Stores a trimmed in-memory companion thought. |
| `storageLocation` | Delegates storage description to the repository. |
| `pendingRetryCount` | Exposes queued AI retry count. |
| `isIntimateLoggingAllowed` | Gates intimate logging by user age. |
| `setHidePredictions(_:)`, `setHideFertileWindow(_:)`, `setConnectionInspectorMode(_:)`, `setProximityDisplayName(_:)`, `setShowProximityDebugTools(_:)`, `setAllowNearbyRecipeShares(_:)` | Mutate related settings and schedule persistence; recipe-share disabling stops the share manager. |
| `setWeightManagementDeficitPercent(_:)` | Stores the Weight Management deficit the user chose on the Nutrition targets card (normalized to 0–20% in 5% steps; the 10% default is stored as `nil`) and schedules persistence (2026-09-24). |
| `replaceConnectionSessionLogs(_:)` | Sorts and caps stored connection logs. |
| Proximity trust wrappers | Delegate peer lookup, trust, revoke, block, unblock, audit, and trust-policy checks to `ProximityTrustVault`; see `ProximityFunctionIndex.md`. |
| `setHomeWidgets(_:)` / `setQuickLogItems(_:)` | Normalize and persist home/quick-log customization. |
| `allowedHealthCapabilities(from:)` / `visibleHealthCapabilities` | Gate HealthKit capabilities by age and lock state. |
| `addMeal(...)` | Parses and logs a manual meal for today or a supplied date. |
| `addResolvedMeal(...)` / `addResolvedMeals(...)` | Resolve a meal through Foundation dish decomposition, candidate AI, deterministic lexicon, deterministic plan, or fallback parser; queues retry on fallback. |
| `appendMeal(_:date:)` | Central meal append path that mutates the right day, invalidates summaries, updates recents, and schedules one save. |
| `copyMeal(_:mealType:date:)` | Copies a meal and appends it to `date` (today when nil; Journal's Edit day passes its day). |
| `deleteMeal(_:)` | Removes a current-day meal from the day and from the recent meals (`DiaryStore.forgetRecentMeal(id:)`), and deletes its photo if present. |
| `deleteMeal(_:loggedTo:)` | The meal-logged toast's Undo: removes a meal from the day it was logged to. Today forwards to `deleteMeal(_:)`; any other day (a cook that began before midnight) goes through `mutateDay(date:_:)` with the same photo rule, scoped to that day, takes it out of the recent meals and clears its AI retry. Returns whether the removal was written (R7, not discardable). |
| `logForgottenFavorite(_:)` | Home's "Haven't had these in a while" chip (`ForgottenFavorites.swift`): a serving of the saved recipe the meal's name is in full, else the meal copied as last logged; filed today by the time now. |
| `updateMealCorrection(...)` | Applies manual nutrition/name/type correction to the meal on `date` (today when nil; Journal's Edit day passes its day) and its recent copy. A past-day meal moved to another slot takes that slot's time (`PastDayMealFiling`). `amount` (`MealAmountCorrection`) is the whole-dish amount Adjust changed: it scales a component-less meal's vitamins and minerals, is remembered as `Meal.loggedAmount`, and, when it is the only change, leaves the note and confidence alone. |
| `correctedNutrition(macros:componentSnapshots:)` | Uses component totals when component snapshots exist; otherwise keeps manual macros and the meal's own vitamins and minerals. |
| `applyMealCorrection(...)` | Updates meal nutrition, amount, note, confidence, fallback flag, and quality. |
| `attachMealPhoto(mealID:photoID:date:)`, `mealPhotoData(for:)`, `saveMealPhoto(_:)` | Bridge meal photo attachment and storage through `MealPhotoStore`. The link goes to the meal on `date` (today when nil) and returns whether it was written (a past day's write can fail). |
| `fileAtMealTimes(_:on:)` | Log meal for another day (Journal's Edit day): moves those meals' `loggedAt` to their slot's time on that day (`PastDayMealFiling`: breakfast 8:00, lunch 12:30, snack 15:00, dinner 18:30). No-op for today. |
| `logCatalogFoodItem(_:)`, `logRecipe(_:)`, `logSavedRecipe(_:)`, `logWebImportedFoodProduct(_:)` | Convert an exact catalog pick (as one editable serving), local recipe, saved URL recipe, or imported product into a logged meal. Each takes an `amount` (`LoggedAmount`, one serving when nil), which the meal keeps. |
| `howMuchQuestion(for:…)`, `keepServingMeasure(_:of:)` (`FernletStore+RecipeAmount`) | What the amount sheet asks about a recipe or product (its units, what a number of servings gives), and keeping a weighed dish as the recipe's "Makes" through `setRecipeMakes`, in either half of the book. |
| Saved recipe wrappers | Delegate add, update, and delete to `SavedRecipeService`. (Share text moved to `recipeShareText(for:includesNotes:)` on 2026-09-30.) |
| `addWorkout(_:date:)` | Appends a workout, invalidates summaries, persists, and saves to HealthKit when appropriate. For a Fernlet-logged workout it first makes the one first-workout Health ask (`offerWorkoutHealthAccessOnFirstUse()`) and its save awaits that ask, so the workout reaches Health only if the user allowed it — the log itself never waits. |
| `updateWorkout(_:date:)` / `writeNewWorkoutToHealth(_:date:)` / `rewriteWorkoutInHealth(_:date:replacing:)` | Replaces a logged row in place. An edited Fernlet-written row has its Apple Health copy replaced; an edit made while a write is running is written by that same write (`WorkoutHealthWrites`), so the last edit wins with one copy in Health. `cardioFeel` alone touches nothing in Health. |
| `saveCardioFeel(_:forGuidedRun:)` / `saveWorkoutEffort(_:forGuidedRun:)` | The finish screen's one question, onto the row the run logged (`loggedWorkout(forGuidedRun:)`), through `updateWorkout`. Nil clears. |
| `noteMaxHeartRate(after:)` / `acceptMaxHeartRate(_:)` / `declineMaxHeartRate(_:)` / `useEstimatedMaxHeartRate()` | The learned maximum heart rate: looked at once per finished run with cardio, raised (or, over a typed one, suggested) with its notice, and the ways back. Kept in `deviceHealthResidueStore` only. |
| `CardioLadderHistory.entries(days:todayKey:)` / `.change(for:entries:)` | The guided cardio logged before today, which `WorkoutPlanningService.workoutDayPlan` hands to `WorkoutProgram.dayPlan(… cardio:)` so a cardio line takes `CardioLadder`'s step, and whether today's is longer or shorter than last time (Move's card, from its cached day snapshot). Reads only; no progress is stored. |
| `usualRests()` | The rests taken in past guided workouts (`WorkoutUsualRests`); `guidedRunExercises(for:)` gives a lift the learned one where nobody set a rest. |
| `installWorkoutHealthAccessOffer(service:preferencesStore:)` / `offerWorkoutHealthAccessOnFirstUse()` / `recordWorkoutHealthOfferResolvedBySettings()` | The first-workout Health offer (`WorkoutHealthAccessOffer`, 2026-09-23): wired by `ContentView` at launch (not under a test harness); claimed synchronously at the first workout logged (`addWorkout`) or started (`startGuidedRun`), returning the one task every save awaits; and the explicit-off fact Settings records when the user turns Health or workout sharing off. The fact lives in `sensitiveVisibilityDefaults` and `resetAll` clears it (`clearWorkoutHealthOfferResolution`). |
| `guidedZones` / `isWorkoutHealthSharingEnabled` / `heartRateZones()` / `requestLiveHeartRateAccess()` | A guided workout's heart rate, cardio and lifting (idea 9, `GuidedZones.swift`): the zone director, told about every run change beside the cue director, whose live reading every guided Live Activity update carries (`GuidedWorkoutActivityBridge.sync(to:zone:)`); the live workout-sharing gate it needs; the person's zones from the effective profile's age and today's resting heart rate; and the one heart-rate read request, made only from Workout setup's switch. The readings are held in memory only. A part that held a rate above the maximum for 15 seconds hands one summary to `keepHeartRateEvidence(_:now:)` (`FernletStore+HealthKitResidue.swift`), which keeps it in `deviceHealthResidueStore`, on this device only. |
| `markingHeartRate(_:from:)` / `keepHeartRateMarks(of:date:)` / `forgetHeartRateMarks(of:date:)` (`GuidedRunHeartRateLog.swift`) | The heart-rate marks of a finished run's log, for both log paths (`finishGuidedRunLogging`, `logPlannedRun`): set on the workout, recorded in `deviceHealthResidueStore` in the same step, and taken out with a deleted workout. `updateWorkout` keeps the stored ones whatever the editor sent. |
| `offersEasing(in:)` / `guidedEaseWithMoreRest()` / `guidedEaseWithLess(_:asPicked:)` / `guidedEaseNotNow()` (`GuidedEasingCard.swift`) | The easing card's one offer and its three answers, kept in the run state (`GuidedWorkoutRunState.Easing`). |
| `refreshWorkoutsFromHealth()` / `backfillWorkoutsFromHealthIfNeeded(defaults:)` | Delegate HealthKit import/backfill to `WorkoutHealthKitSync`. |
| `addJournal(text:tag:)` | Seals a journal entry, appends it today, updates previous journals, and may create an emotion-only memory note (the entry's feeling token, never its words), which an accepted on-device summary may later upgrade (`rememberJournalEntry` → `requestJournalMemorySummary` → `applyJournalMemorySummary`). |
| `setSleep(hours:quality:note:)`, `setHealthSleepHours(_:)`, `updateHealthContext(_:)`, `addBottle()`, `removeBottle()` | Mutate daily sleep, HealthKit context, and hydration with persistence scheduling. `updateHealthContext(_:)` also records today's HealthKit residue in the device-local cache (the synced save strips it); `HealthSyncCoordinator` marks the sleep hours it writes in `HealthDailyContext.healthKitSleepLogHours` so the strip can recognize them after the 18:00 window switch. |
| `attachTierTwoHealthKitResidue()` (`FernletStore+HealthKitResidue.swift`) | Installs `CoreDataFernletRepository.tierTwoRefresher` at startup wiring (2026-10-18, tracker §2.6): each post-save Tier-2 refresh reads `TierTwoMemoryStore.deviceWindow(...)` over the repository's window and `deviceHealthResidueStore.allResidues()`, so Tier-2 counts Apple Health workouts and sleep again, device-locally. |
| `captureTodayHealthKitResidue()` / `scrubLegacySyncedHealthKitValuesIfNeeded(captureEnabled:)` (`FernletStore+HealthKitResidue.swift`) | Records today's HealthKit residue in `deviceHealthResidueStore` (called from `updateHealthContext` and the workout-sync `upsertWorkout`/`removeWorkoutByHealthKitUUID` for today, and from `keepHeartRateMarks` when a guided run logs a heart-rate mark); and the once-per-device launch scrub (`LaunchPreparationService.prepare`) that rewrites rows an older build left HealthKit values in, keeping them in the cache only while HealthKit is enabled. |
| `recordHealthImportedBodyProfile(_:)` / `applyEditedBodyProfile(_:)` / `reloadHealthImportedBodyProfile()` / `effectiveUserProfile` / `effectiveSettings` (`FernletStore+HealthBodyProfile.swift`) | The HealthKit body-profile import kept device-local (2026-09-23): the three import sites (launch auto-import, the observed-change refresh, Settings › Health's card) record through the first; the profile screen edits through the second, which writes only the fields the user changed into the synced settings and uncovers them from Health's older reading; the master-off hook calls the third after the opt-out emptied the cache. Everything computed from the body reads the effective pair — `DiaryStore.nutritionTargets` and `isPeriodTrackingVisible` included. |
| `toggleHygiene(_:)`, `togglePersonalCareTask(_:)`, `setPersonalCareTask(_:completed:)` | Route hygiene/personal-care completion through normalized task IDs. |
| `addPersonalCareTask(label:group:)` / `removePersonalCareTask(_:)` | Mutate custom personal-care tasks and clean current-day completion state. |
| `mutatePastDay(_:_:)` | Loads, mutates, and saves a non-today day directly through the repository. |
| `loadDays()` / `loadDay(for:)` | Return all days or one day while overlaying today's in-memory state — and, through `DiaryStore`, this device's HealthKit residue (including days that exist here only because of what HealthKit reported). |
| `score(for:)` / `dailyHealthScore(for:day:)` | Compute scores for arbitrary day records and reuse stored summaries when present. A stored row is returned as saved (saved days are never rescored); a fresh one is stamped with `FernletScoring.formulaVersion` (`DailyHealthScore.formulaVersion`, nil on rows saved before 2026-12-01). |
| `DiaryStore.scoringInputs(for:journals:)` / `DayScoringInputs.breakdown()` / `DiaryStore.scoreBreakdown(for:journals:)` | The ONE place a day's scoring inputs are built (2026-12-01): logs, goal weights, micronutrient gaps (`attachScoringNutrientGaps(_:)` hook), the pre-gated period/stress modifiers, and the sleep reading (rating nil for a HealthKit-made log, the log's hours for a night Apple Health has none, the hours band from `DayScoringInputs.sleepHoursBand(forAge:)`). Home, saved days and the widget recompute all use it. Add a new scoring input here and nowhere else. Since formula 3 it also builds the food reading (`foodScoringReading(for:)`) and the exercise reading (`exerciseScoringReading(for:)`). |
| `FernletScoring.feltFirstSleepScore(_:sleepHours:stages:reading:isSick:)` / `trackedSleepScore(hours:band:stages:countsTimeAwake:)` / `sleepHoursScore(_:band:)` / `sleepAwakeDeduction(_:)` | The richer sleep score (`SleepScoring.swift`): how the night felt first, the tracked hours and stages under it, never below `sleepScore(_:sleepHours:stages:)`. `sleepScore` is kept unchanged as the floor, the `"legacySleep"` reading and what `recoveryReadinessScore` reads. |
| `FernletScoring.richerFoodScore(mealCount:reading:)` / `enoughFoodScore(mealCount:energyToTarget:)` / `proteinFoodPart(_:)` / `varietyFoodPart(_:)` / `plantsFoodPart(_:)` | The richer food score (`FoodScoring.swift`, 2026-12-01): "enough" up to 0.75 (the meals logged, or the day's energy against 70% of the energy target, whichever is higher), then protein 0.10, variety 0.08, plants and fibre 0.07; an unknown part counts as 0.6, so a day typed by name scores as before. Takes a `FoodScoringReading` of ratios and counts only. `earlierMealLadderScore(mealCount:)` is the earlier formula, kept as the `"legacyMeal"` reading. |
| `FernletScoring.richerExerciseScore(workoutCount:steps:activeEnergyKilocalories:exerciseMinutes:reading:)` / `fullSessionExerciseScore(level:reading:)` / `activityTier(steps:activeEnergyKilocalories:exerciseMinutes:)` | The richer exercise score (`ExerciseScoring.swift`, 2026-12-01): by goal family (`ExerciseGoalFamily`) and what the day called for (`ExerciseDayCall`); an earned rest day with no session is 0.85 (0.95 with a walk); a session under 15 minutes is movement; an unknown level or length scores as `exerciseIntensityScore` did, which is kept as the `"legacyWorkout"` reading. |
| `DayScoringInputs.foodReading(meals:proteinTarget:fibreTarget:energyTarget:)` / `carriesDetailedNutrition(_:)` / `DiaryStore.scoringEnergyTarget` / `bodyProfileIsKnown` / `markBodyProfileSaved()` | The food reading's inputs (`DayFoodReading.swift`). A part is unknown when fewer than half the meals carry its data; a meal typed by name carries none. The energy target is the Food tab's calorie target, estimated maintenance under Weight Management (`NutritionTargetCalculator.maintenanceCalories(for:)`), and nil until the body profile is known (`FernletSettings.bodyProfileSaved`, a non-default profile, or an Apple Health import). Never drawn. |
| `DiaryStore.exerciseDayCall(for:)` / `restingTodayCounts` / `invalidateExerciseDayCall()` / `DayScoringInputs.exerciseSessions(for:)` / `dayCall(_:inDeloadWeek:)` | The exercise reading's inputs (`DayExerciseReading.swift`). The day call comes from `DerivedSignalFactory.exerciseDayCall(from:dayKey:isSick:)` over the day and the two calendar days before it, the day's own sessions left out; never more than light in a deload week. `restingTodayCounts` gates Move's line "Resting today is part of training." (`MoveRestDayCopy.earnedRestLine`). The facade calls `invalidateExerciseDayCall()` from `rebuildDerivedSignals()`. |
| `DerivedSignalFactory.exerciseDayCall(from:dayKey:isSick:)` | What a day called for, with the reason kept: `.earnedRest` when readiness says light because of training (two hard sessions or load of 260 or more in the days read) or because resting heart rate and HRV say recover; `.light` for low energy alone or an unwell day; nil for "insufficient data". Shares `readinessFacts` with the `intensityReadiness` signal, whose five tokens are unchanged. |
| `PlainFoodGroupMap.group(for:)` / `group(forCategory:name:)` (FoodCatalog) | Maps a catalog food's category (USDA food groups, branded aisles, survey categories, CNF groups) to one of the six `PlainFoodGroup`s, or nil. Called where a `MealComponentSnapshot` is built from a catalog food, to stamp `foodGroup` at logging time. |
| `FernletDay.sleepLogIsHealthKitShell` | Whether the day's sleep log is the one HealthKit sync creates on its own (its hours, quality `.ok`, no note): shared by the storage strip (drops the shell) and the scoring builder (the night carries no rating). |
| Past-date journal/sleep/hydration/personal-care functions | Add, update, delete, or set values on any date through `mutateDay(date:_:)`. |
| `replaceGoals(_:)` / `completeOnboarding(profile:preferences:goal:)` | Persist goal list replacement and first-run profile/preferences setup. |
| `addRecipe(...)`, `updateRecipe(...)`, `deleteRecipe(_:)` | Create, edit, and remove local recipes while resolving custom ingredients. |
| `saveCustomIngredient(_:)` | Upserts one manual ingredient into the custom food catalog. |
| `cachedWebImportedFoodProduct(for:)` / `saveWebImportedFoodProduct(_:)` | Reuse or upsert imported branded food products by normalized query/name. |
| `rememberFoodSearchCorrections(_:)` / `publishFoodSearchCorrectionAliases()` | Research §26 fix 1.10's local correction memory: record the search-text → chosen-food pairs a SAVED "Adjust meal" replace produced (`FoodSearchCorrectionMemory`, a device-local `UserDefaults` sidecar, never synced between devices, capped at 200), and republish the alias map into `FoodCatalog.setSearchAliases` — at launch, after every write, and (as an empty map) on the wipe path. `forgetAllFoodSearchCorrections()` is the user-facing clear behind Privacy & data's "Forget corrected searches" row (returns the count it forgot); `foodSearchCorrectionCount` drives that row's text. Since ingredient-search round F9b the same funnel takes recipe picks (origin `.recipePick`): every `addRecipe`/`updateRecipe` overload calls the private `rememberRecipeSave(_:)`, which remembers F4b's "grams in one" and the rows' `pickedForSearch` picks (`RecipeSearchPick.corrections(from:)`), and the swap sheet's "Save as new recipe" hands its pick in; `publishFoodSearchCorrectionAliases()` also publishes `FoodCatalog.setRecipeSearchPicks`, and both the count and the forget cover both kinds. |
| `noteBookAct(_:)` / `notingCorrectedFoods(_:)` / `takeHouseholdWords()` (`FernletStore+HouseholdRecipes`) | Household step 2d: every save path of the person's calls the first after its save (a created, saved or deleted recipe, a photo, corrected foods), and any save calls the third before it. A writer that nobody did (sync, migration, a fetched picture) calls neither. `HouseholdActsOnlyWallTests` lists every writer as one or the other: add yours there. |
| `recipeShown(_:)` / `householdRecipeListing()` / `plannedDinners(on:)` / `missingDinnerCount(_:)` (`FernletStore+HouseholdRecipes`) | Household step 2d: a recipe by id wherever it is (own book, saved, household), what the recipe screens list, and a day's dinners with the ones this device can't read. |
| `householdVersionDraft(of:)` / `householdVersionSaved(_:from:)` / `readingPageLines(of:)` (`FernletStore+HouseholdVersions`) | Household step 2d: what the full editor opens with for My version (a web recipe's lines as amounts, read in code), what is written once it is saved, and the same reading for comparing an original. |
| `publishHouseholdFoods()` / `adoptingHouseholdFoods(_:)` / `wireHouseholdFoods()` (`FernletStore+HouseholdRecipes`), `FoodCatalog.setSuppliedItems(_:)` | Household step 2d: foods the household's recipes bring, found by id only and never stored; a row bound to one becomes a food of the person's own when a recipe is saved. |
| `keptHouseholdRecipeFoods()` (`FernletStore+HouseholdRecipes`), `FoodItem.isCopyOfAHouseholdRecipe` | The copy kept of each household recipe that one of the person's own recipes uses, under the id its line points at: the numbers stay after the recipe is taken out or the person leaves (2026-12-16). A dish's sauce that only travels inside it is bound to its copy at once (`adoptingHouseholdFoods`). |
| `foods(of:)` / `editorRows(for:foods:)` / `editorValuesNow(of:opened:)` / `puttingBackBeforeAnEdit(_:)` | Household step 2d: what a page, the totals, a log and the recipe editor open with: the recipe's own foods as shown, not the book's, with every line kept; what the household changed while the editor was open; and a recipe the book lacks put back before an edit of it is saved. |
| `keepHouseholdPhoto(_:for:)` | Household step 2d: the household's photo for a recipe of the person's own that has none, unless the recipe is gone by then. |
| `pickedRecipePhoto(for:)` / `keepFetchedRecipePhoto(data:for:)` | Whose picture a recipe's photo is: only one the person took or picked goes to a household. |
| `writeOwnRecipe(_:)` / `writeHouseholdCopy(_:)` / `makeHouseholdCopiesIfOut()` (`FernletStore+HouseholdRecipes`) | Household step 2d: the household's words of an own recipe, and copies from the household, written into the person's own recipes. Never at a refresh. |
| `macroTotals(for:)` / `micronutrientTotals(for:)` | Compute local recipe nutrition from current food catalog data. |
| `proximityRecipeSharePayload(for:)` | Builds the proximity payload through `RecipeShareCodec` (with the recipe's picture, downscaled here in the app target). |
| `recipeShareDraft(for:)` / `recipeShareText(for:includesNotes:)` / `recipeMessagesCardOffer(for:includesNotes:)` / `recipeExchangePacket(for:includesNotes:)` (`FernletStore+RecipeShare.swift`) | The recipe Share screen (2026-09-30): the one draft every entry point builds (title, recipe, nearby payload); the readable "Share as text" body through `RecipeShareText` for either recipe half, calories following the setting and no Fernlet data in it (it replaced both `RecipeShareCodec.shareText` and `SavedRecipeService.shareText`); and what "Send in Messages" may offer — `ready` with the exchange packet only when the card's URL fits, else `file`, `tooLarge`, `webImported` or `unavailable`. Both packet builders send the saved recipes it uses beside it (2026-12-12); build a recipe packet through them, not with `RecipeExchangePacket(recipe:…)` directly, or the recipes are left behind. "Include notes" off withholds notes and, for a recipe the person made, steps, as the nearby share does. |
| `importProximityRecipeShare(_:)` / `importRecipe(from:)` | Import local or saved recipes from proximity/share payloads, creating ingredients and saved recipes as needed. |
| `addTexture(_:)`, `deleteMemory(_:)`, `updateMemory(_:category:text:)` | Mutate workshop texture notes and memory records. |
| `queueMealRetry(_:)`, `clearRetryItem(_:)` | Delegate AI retry queue operations. |
| `resetAll()` | Resets store state, saved recipes, retry queue, and proximity trust/audit state. |
| `rebuildDerivedSignals()` | Rebuilds derived signals from all days and today's unwell flag; `setSick(_:on:)` calls it at once for today. |
| `deferredPostLaunchTasks()` | Schedules a one-time deferred derived signal rebuild. |
| `flushPendingSnapshotSave()` | Forces any pending debounced snapshot save to run now. |
| `reloadFromRepository()` | Debounced remote reload handler: makes the waiting save, async-loads Core Data when available, saves and loads again when something was logged meanwhile, applies the snapshot and adopts it (`adoptServedSnapshot()`). A change that arrives during a reload is loaded by it (at most `maxReloadRounds`). |
| `reloadIfStoreChangedOutside()` | The foreground check: asks the repository to look for an outside change now. |
| `apply(_:)` | Replaces in-memory store state from a snapshot and reapplies extracted service/vault state. |
| `currentSnapshot()` | Builds the persistable snapshot, stripping sealed journal text before cloud-eligible storage. |
| `FernletSnapshot.forStorage(...)` | The strip itself, in the nonisolated `FernletPersistence` module: returns the `SanitizedSnapshot` with sealed journal text/emotions and every HealthKit-derived value removed (the whole `healthContext`, HealthKit's sleep hours, Apple Health workout imports, the stored scores' HealthKit contexts — HealthKit information is not stored in iCloud, 2026-09-23). Sealing state is passed in as the sealed-ID set. |
| `batchSnapshotPersistence(_:)` | Runs synchronous mutations and schedules one debounced snapshot save. |
| `markLaunchScreenDismissed()` | Placeholder hook for launch UI lifecycle. |
| `ensureBundledFoodItemsSeeded()` | Starts one async bundled food load and stores returned catalog items. |
| `activateSealedJournals(contentKey:)` | Sets the Private tab's content key (opened by passcode OR by the no-passcode tap), folds every device-key entry under it, hydrates text, and seals legacy plaintext. (`activateNoLockJournals()` — the device-key READ mode — was deleted 2026-09-30: with no passcode the tab is closed until the tap.) |
| `deactivateSealedJournals()` | Scrubs sealed journal text/emotions from memory and clears the content key. |
| `deviceJournalKey` | Loads or creates the device-bound fallback journal sealing key through the shared `KeychainItem.loadOrCreateSymmetricKey(for:service:)` (FernletFoundation), which replaced the per-caller copies of that mint-on-first-use idiom. |
| `seal(_:dayKey:)` | Writes journal text/emotions to `JournalNarrativeRepository` and marks the entry sealed. Like `updateSealedNarrative`, `deleteSealed` (success or not), the migration and the past-day scrub (when they inserted), it then calls `JournalSealingContext.sealedJournalStoreDidChange()` → `FernletStore.markSealedBackupDirty(.journalNarratives)` (design 2026-09-30 §4.4, unit B3); the device-key fold does not. |
| `migrateDeviceKeyEntriesToUserKey(userKey:)` | Folds EVERY device-key narrative under the content key through `JournalNarrativeRepository.reencryptAll(from:to:)` (bounded pages); the old window-only fold (today + `previousJournals`) left older Home entries out of the hub. Stays pending on any leftover. |
| `refreshSealedJournals(contentKey:)` | Hydrates empty journal entries from sealed narrative storage. |
| `migrateExistingJournalsToSealedStore(contentKey:)` | One-time migration that seals plaintext journal entries and schedules a stripped snapshot save. |
| `mutateDay(date:_:)` | Mutates today in memory or routes past dates through `mutatePastDay`. |
| `workoutExists(id:)` / `workoutExists(healthKitUUID:)` | Support HealthKit duplicate checks across all days. |
| `setWorkoutHealthKitUUID(workoutID:hkUUID:date:)` | Finds a workout across today/past days and stores its HealthKit UUID. Ignores the id of a copy being replaced (`WorkoutHealthWrites`). |
| `upsertWorkout(_:date:)` | Workout sync insertion hook; currently delegates to `addWorkout(_:date:)`. |
| `static load(date:repository:statusUpdate:)` | Async startup loader that creates repositories/services, loads snapshot and saved recipes, and returns a ready store. |

The journal-sealing rows above (`activateSealedJournals(contentKey:)` through `migrateExistingJournalsToSealedStore(contentKey:)`, plus `deviceJournalKey` and `seal(_:dayKey:)`) now live on `JournalSealingCoordinator` (`App/Fernlet/JournalSealingCoordinator.swift`), which the store owns and reaches through the `JournalSealingContext` host protocol.

### `FernletStoreLoader.swift`

| Function | What It Does |
| --- | --- |
| `startIfNeeded()` | Starts store loading exactly once and updates phase. |
| `retry()` | Resets loader state and attempts startup loading again. |
| `loadStore()` | Calls `FernletStore.load`, forwards status messages, and transitions to ready or failed phase. |

## Cross-device sync (G9, 2026-11-15)

How the synced stores avoid losing or reviving entries between devices. Plan and owner calls:
`Docs/G9-Data-Integrity-Recovery-Plan-2026-11-15.md`. The engine is `NSPersistentCloudKitContainer`
(no hand-written CloudKit sync); every record is one JSON payload, so two devices writing the SAME
record is last-writer-wins. The rules below make that never happen for days, and make deletions stick.

| Store | Rule |
| --- | --- |
| `DayRecord` (`DayRecordRepository`, `DayRowMerge.swift`) | One row per day per DEVICE (`deviceKey`, a random per-install id in the store's `localDefaults` key `fernlet.sync.dayRowDeviceKey`). The payload is a `DayRowPayload`: the day encoded flat (old builds still decode it as a `FernletDay`) plus `syncFormat` and `syncStamps` (one `DayElementStamp` per element key from `DayElementKeys`). Reads merge a day's rows element by element, newest stamp wins, removed elements absent, an all-removed day absent; reads never write or delete. Writes (`upsert`) touch only this device's row: unchanged elements keep their stamps, changed ones get a fresh stamp later than any known for that key, and keys the written copy was handed (`FernletDay.loadedSync`, in memory only) or that this device's row held, and that the copy no longer holds, become tombstones. An element the person did not touch on this copy (it still has the value it was handed out with) never gets a fresh stamp: the row keeps the other device's later change or removal (two-device losses, 2026-12-03). Water is counted per device (`syncWater`, `DayWater*` in `DayRowMerge.swift`) and the day shows the sum; `bottleCount` keeps the total for older builds. A read of one day (`load(dateKeys:)`) hands out an emptied day as an empty copy. An emptied day keeps a row of tombstones; a day with nothing to record writes nothing. Tombstones are kept for good. Pre-G9 rows and newer-format rows are read as legacy rows and never rewritten. `deleteAll()` also forgets the device key. Tests: `DayRowMergeTests`, `DayRowWaterTests`, `DayRecordRepositoryTests`. |
| `CustomItemRecord`, `SavedRecipeRecord` | Soft delete (G9-1, owner call S3 = A): see those repositories. |
| `BookItemRecord` (`BookItemRepository`, `BookItemCodec`; Steps 2 and 3 of the two-device fixes, owner picks 2026-12-03) | The person's recipes, foods, goals, friends and settings as one row per item and per DEVICE: `idString` `recipe:<uuid>`, `food:<uuid>`, `goal:<uuid>`, `friend:<base64url signing key>` + `friendSafety:<same>` (block and report fields apart, so a "last seen" written on one device never lifts a block made on the other), `setting:<key>` or `setting:<key>/<entry>` for a map; payload an envelope `{"f": format, "v": value}`. Reads take the newest row per key (millisecond date, then device key); a recipe, food or goal deletion is a permanent `tombstone:<key>` row (every live row of the key hard-deleted, healed on read); a removed friend, setting or map entry is a `null` row, newest wins. `CoreDataFernletRepository` serves the five slices from the rows (`withBookItems`), writes only items whose bytes moved since it served or wrote them (`knownBookItems`), removes only known items, never while the rows were unreadable, and dates a change no person made (a recipe whose own date did not move, a recipe food, what a household brought: `itemsAreBrought(recipes:foods:)`) just after the known row. The record keeps a copy of the five slices for older builds plus `bookItemsInRows`; a record without it (an older build, or before the update) is adopted once: an item with no row and no tombstone, or a dated one newer than its rows; a setting only when it differs from the defaults. `deleteAll()` in `purgeAllPersistedData`. The device key is shared with day rows (`SyncDeviceKey`). Tests: `BookItemRepositoryTests`, `BookItemCodecTests`, `TwoDeviceLossTests`. |
| `MemoryRecord` (`MemoryRecordRepository`, G9-3) | One row per Core memory (`MemoryNote`), with the same tombstone soft delete. `CoreDataFernletRepository.saveSnapshot` writes the blob's `memories` empty after `writeMemoryRows` upserts the memories whose bytes changed and soft-deletes only the ids it KNOWS (served on a load or written this process, `memoryRowBytes`) that the snapshot dropped, so a stale snapshot never deletes a row another device added. `moveBlobMemoriesToRows` runs on every load whose blob still holds memories (first launch after the update, or an older build writing its list back): `adoptMissing` copies only ids with no row and no tombstone, then the blob is saved empty. `LocalFernletRepository` keeps memories in its file. Store API: `DiaryStore.forgetMemories(ids:)`, `deleteAllMemories()`, `forgetPatterns()`, `setMemoryExtraction(enabled:deleteExisting:)` (forwarded by `FernletStore`); `FernletRepository.purgeTierTwoMemories()` deletes the Tier-2 sidecar alone. Tests: `MemoryRowStoreTests`, `MemoryRowMigrationTests`, `MemoryControlsTests`, `MemoryForgetFilterTests`. |
| `FernletDatabaseRecord` (the aggregate blob) | One record both devices write, so two writes made before either synced are still last-writer-wins. What a save here never does (two-device losses, 2026-12-03): write over a change it has not seen. The repository remembers the record the app's copy was made from (`adoptServedSnapshot()`); when the stored record is another one, the save is a three-way merge (`BlobThreeWayMerge`, LocalPersistence). A record whose content is the same is not written (`LocalFernletDatabase.hasSameContent(as:)`); the derived log tables are no longer in it. Two first launches' records are joined, never dropped (`joinDuplicateRecords()`; the older one is kept under `recordID` `primary-joined`). A change from outside is noticed by persistent history (`PersistenceController.appTransactionAuthor`), whatever entity it touched, and looked for again when the app comes to the front. G9-3: `settings.tierTwoLearnFrom` is newest-wins, merged in `DiaryStore.applyDiarySlice` like `ownedDesignerIDs`, and a newer remote date purges this device's Tier-2 sidecar (`FernletStore.purgeTierTwoIfLearnFromMoved`). Tests: `TwoDeviceLossTests`, `BlobThreeWayMergeTests`. |
| `WorkoutTombstoneStore` | Unrelated to CloudKit: a device-local 200-id ring that stops a just-deleted workout's Health sample being re-imported. |

## Persistence Controllers

### `Persistence.swift`

| Function Or Property | What It Does |
| --- | --- |
| `PersistenceController.shared` | Creates the app-wide Core Data controller from `StoragePreferencesStore.currentPreferences()` while currently forcing iCloud sync off at startup. |
| `PersistenceController.preview` | Creates an in-memory controller for previews. |
| `init(inMemory:preferences:storeURL:iCloudAvailable:)` | Builds, loads, configures, and observes the main persistent container. |
| `reload(with:)` | Saves/reset old context, removes stores, rebuilds the container for new preferences, loads stores async, and publishes a remote-change notification. |
| `activeStoreDescription` / `activeStoreURL` | Expose the current persistent store metadata. |
| `makeContainer(inMemory:preferences:storeURL:iCloudAvailabilityOverride:)` | Builds the correct persistent container and store description for in-memory, local, or CloudKit-backed modes. |
| `configure(_:inMemory:preferences:storeURL:iCloudAvailabilityOverride:)` | Sets file protection, history tracking, remote-change posting, migration, store URL, backup behavior, and CloudKit options. |
| `loadPersistentStores(for:preferences:inMemory:historyRetention:)` | Loads stores synchronously and RETURNS whether the load failed (latched into `didFailToLoad`). Its only recovery is the CloudKit **no-account** case (`NSCocoaErrorDomain` 134400): it clears `cloudKitContainerOptions` and retries local-only, because the store is healthy and only mirroring is unavailable. Every other error is reported, not repaired. |
| `loadPersistentStoresAsync(for:preferences:inMemory:historyRetention:)` | The `async throws` path used by `reload(with:)`, with the same no-account fallback and the same "no other recovery" rule. |
| `finishSuccessfulLoad(container:preferences:storeDescription:inMemory:historyRetention:)` | The single funnel every successful load goes through (first load, no-account retry, both reload variants): backup exclusion, then the local-only history prune. |
| `localOnlyHistoryRetention` / `pruneUnconsumedHistory(before:in:)` | Persistent history is always ON (remote-change notifications need it), but only a CloudKit mirroring delegate ever CONSUMES and trims it — so on a store loaded without CloudKit options (sync off, the cold-launch default, or no iCloud account) the history tables grew for the life of the install. The prune drops everything older than the 7-day window on a background context; a prune failure is audit-logged, never allowed to fail the load. |
| `didFailToLoad` / `PersistenceStoreLoadError.primaryStoreUnavailable` | The latch and the user-facing error the app-side startup flow throws from it. The copy deliberately stresses that **data was not deleted** and points at the two usual causes (device just restarted and still locked, storage full). |
| `applyBackupExclusionIfNeeded(preferences:storeDescription:inMemory:)` | Excludes the store file from iOS backup when preferences request it, `includeSupportDir: true` so the sibling `.<StoreName>_SUPPORT/` directory CloudKit provisions for mirroring metadata is covered too. |
| `configureViewContext(for:)` | Sets merge policy and automatic parent-change merging. |
| `bindRemoteChanges(to:)` | Bridges Core Data remote-change notifications into `remoteChangePublisher`. |
| `saveAndLockViewContext(_:)` | Saves pending changes and resets the old view context before reload. |
| `localDefaults` / `makeLocalDefaults(inMemory:storeURL:)` | The store's device-local, never-synced key/value surface (`StoreLocalDefaults`, 2026-09-24): `UserDefaults.standard` for the default on-disk store, a private per-controller `InMemoryStoreLocalDefaults` for every in-memory or explicit-URL controller. Holds the two ledgers' pending reset boundaries (`CoinLedgerRepository` / `MilestoneLedgerRepository` `pendingResetBoundaries()` + `savePendingResetBoundaries(_:)`, literal keys at their call sites), scoped exactly like the store so a test store never touches production defaults. |
| `removePersistentStores(from:)` | Removes all persistent stores from a coordinator during reload. |
| `makeManagedObjectModel()` | Builds the main cloud-safe model entities in code. |
| `makeFernletDatabaseRecordEntity()` | Defines the single blob record entity for `LocalFernletDatabase` payload data. |
| `makeSavedRecipeRecordEntity()` | Defines saved URL recipe records in the main store. |
| `CoreDataModelBuilding.makeAttribute(_:type:defaultValue:allowsExternalBinaryDataStorage:)` | The shared optional-attribute factory (FernletFoundation) both programmatic model builders now call; it replaced the private `makeAttribute(...)` copy in this file. |
| `makeCustomItemRecordEntity()` / `makeCoinLedgerRecordEntity()` / `makeMilestoneLedgerRecordEntity()` / `makeDayRecordEntity()` | The remaining programmatic entities: custom items, the two append-only ledgers, and the per-row `DayRecord` split. All cloud-safe; no sealed entity is ever modeled here (S3). |
| `initializeCloudKitSchemaIfRequested(inMemory:)` / `performCloudKitSchemaDeploy()` / `cleanUpScratchStore(container:scratchURL:)` | DEBUG-only, launch-argument-gated schema deploy against a throwaway scratch store (see [CloudKit-Schema-Deploy.md](CloudKit-Schema-Deploy.md)). Compiled out of Release entirely. |
| `pruneUnconsumedHistoryForTesting(before:)` | Test seam for the prune above. |

> **Correction (2026-08-20) — the app cannot recover a corrupt store, and has not been able to since
> 2026-06-22.** This section described a `recoverOnFailure:` parameter and claimed the loader "can
> destroy/recreate corrupt stores when recovery is allowed." That was true once: the original loader
> took `recoverOnFailure` and, on a non-no-account error, called
> `destroyPersistentStore(at:ofType:)` and reloaded. **A code review deleted that path in `863be33`**
> — destroying a user's local records to make a load succeed is exactly the silent data loss this app
> refuses — and this index never caught up.
>
> If you planned work on the strength of the old line, none of it is backed by code: there is no
> corruption recovery, no "just let it rebuild" fallback, and no store to assert was destroyed. What
> the loader does is retry local-only on the CloudKit no-account error and otherwise latch
> `didFailToLoad`, which the app surfaces as `PersistenceStoreLoadError.primaryStoreUnavailable` —
> copy that promises the user, in as many words, that their data was not deleted. Advertising a
> recovery capability the app deliberately gave up is the worst kind of index error, because it is
> the kind someone builds on.


### `CoreDataFernletRepository.swift`

See the repository section above. `CoreDataFernletRepository` owns the single-record app database payload inside the container configured by `PersistenceController`.

### `PrivatePersistenceController.swift`

| Function Or Type | What It Does |
| --- | --- |
| `PrivatePersistenceController.shared` / `preview` | Provide the local-only sealed-data persistent container. |
| `init(inMemory:storeURL:model:)` | Builds and loads `FernletPrivate` with complete file protection, history tracking, migration, no CloudKit, and merge configuration. The production model (V4) carries the V1 → V2 → V3 → V4 staged migration on the store description, so a rebuild or reload re-adds under it too; `model:` is the migration tests' seam (a supplied model gets no stage). |
| `makeManagedObjectModel()` | Builds the CURRENT model, V4 = the frozen V3 entities + `PrivateMemory` (G9-3, 2026-11-15), tagged `FernletPrivate.v4`. V2 (`makeManagedObjectModelV2()`) = V1 + `CycleRecord` (period-data design 2026-09-30, §5.2) and V3 (`makeManagedObjectModelV3()`) = V2 + `BodyTally` (round 7) are FROZEN, each checksum pinned by `PrivateStoreModelMigrationTests`. |
| `makePrivateMemoryEntity()` | `PrivateMemory` (V4): EXACTLY `id` (indexed — the memory's own random id), `schemaVersion` and one `payloadCiphertext` blob holding the whole `MemoryNote`; shaped like `BodyTally`. |
| `makeManagedObjectModelV1()` | The four-entity model every shipped build wrote (`MenstrualNarrative`, `JournalNarrative`, `IntimacyLog`, `WorryNarrative`), FROZEN; its `versionChecksum` is pinned by `PrivateStoreModelMigrationTests` (proven equal to the pre-split model). Never edit it — a new column or entity is a new version. |
| `makeStagedMigrationManager(to:)` | Three `NSCustomMigrationStage`s, V1 → V2, V2 → V3 and V3 → the given V4, over IN-MEMORY `NSManagedObjectModelReference`s (programmatic models have no `.momd`); no handlers, so each is a lightweight additive stage. Freezes the source models with store-less coordinators first (reading an editable model's checksum logs a Core Data error). |
| `makeCycleRecordEntity()` | `CycleRecord`: EXACTLY `id` (indexed), `schemaVersion` (Int16, plaintext format tag) and one `payloadCiphertext` blob (not externalized). No date, day key, timestamp or HealthKit id column; no uniqueness constraint (the property-object-trump merge policy would make a conflict a silent overwrite — uniqueness is the repository's upsert). |
| `sealedEntityNames` / `sealedRowCount()` | The one list of sealed entities (seven: the four V1 ones, `CycleRecord`, `BodyTally` and `PrivateMemory`) that `purgeEncryptedEntities()` deletes and `sealedRowCount()` counts keylessly — so the app-lock reset purges cycle records and a passcode setup's prior-data check counts them. |
| `makeMenstrualNarrativeEntity()` | Defines encrypted menstrual narrative columns and a date-key index. |
| `makeJournalNarrativeEntity()` | Defines local-only journal metadata plus sealed text/emotion columns and a day-key index. |
| `makeIntimacyLogEntity()` | Defines local-only intimacy metadata plus sealed note columns and a day-key index. |
| `makeWorryNarrativeEntity()` | Defines local-only Worry Box metadata plus sealed text columns. |
| `CoreDataModelBuilding.makeAttribute(_:type:defaultValue:allowsExternalBinaryDataStorage:)` | The same shared attribute factory the synced model builder uses (FernletFoundation); it replaced this file's private copy, so the two builders cannot drift. |
| `purgeEncryptedEntities()` | Destructive lock-reset wipe; deliberately batches all sealed entities under a single save rather than using `PrivateRowPlumbing.deleteRows(...)`, so the wipe stays atomic across entities. |
| `PrivatePersistentHistoryPruner.prune(context:before:)` | Deletes private-store persistent history before a date. |

### `PrivateMemoryRepository.swift` (PrivateMemoryStore) / `PrivateMemoryVault.swift` / `FernletStore+PrivateMemories.swift` — private memories (G9-3)

"Keep private" (owner call M6 = A) moves a Core memory out of the synced `MemoryRecord` rows into the sealed store. The Core memory page counts them while Private is closed and lists them only while it is open; they never reach `memories`, so never Home, the photo wall or any AI prompt; they ride the journal's Sealed backup head.

| Function Or Type | What It Does |
| --- | --- |
| `PrivateMemoryStoring` | The seam the app's funnel holds (a test double can fail the sealed write). |
| `PrivateMemoryRepository.save(_:key:)` | Seals one `MemoryNote` under `fernlet.private-memory.v1` with the Private tab's content key as its id's one row (re-sealed in place when the id exists). Throws `FernletLockError.locked` without a key; at most `maxStoredRows` (1,000) rows. |
| `PrivateMemoryRepository.memories(key:)` | Every row that opens, oldest first, as a `PrivateMemoryPage` (opened, dead, undecided — a newer build's row is never dead). |
| `PrivateMemoryRepository.rowCount()` / `delete(ids:)` / `deleteAll()` | KEYLESS: the "N private memories — unlock to see" count, a forget by id, and the wipe (rethrown history prune). |
| `PrivateMemoryRepository.mergeRestored(_:key:)` | The Sealed backup restore's merge: absent ids inserted, rows that open kept, dead rows replaced, never a delete, idempotent; an undecided row refuses the whole merge. |
| `PrivateMemoryVault` | The app's `@MainActor` funnel: decoy-gated reads and writes, a change token for observation, a cache re-validated by row count, and the backup export/merge. |
| `FernletStore.keepMemoryPrivate(_:)` | Seals the stored memory FIRST; only after that write lands does it delete the Core copy (whose next save soft-deletes its row, so the tombstone syncs). A failed sealed write leaves the Core copy. Marks the journal backup owed. |
| `FernletStore.privateMemoryCount` / `privateMemories` / `isPrivateMemoryOpen` | Keyless count (0 in a decoy); the list only while Private is open and not in a decoy. |
| `FernletStore.forgetMemories(ids:)` / `deleteAllMemories()` | Also reach the private memories (`forgetPrivateMemories(ids:)`, `deleteAllPrivateMemories()`) — only while Private is open. |
| `FernletStore.deleteAllPrivateMemoriesForWipe()` | Keyless, ungated: `resetAll`'s leg, reported as "your private memories" when it fails. |
| `SealedBackupPrivateMemories` / `JournalBackupAdapter.headPrivateMemories(hubKey:)` / `restorePrivateMemories(_:hubKey:)` | The journal head's `"privateMemories"` section (`{"v":1,"memories":[…]}`) under the journal's switch; a newer `v` decodes as a skipped section, and an older build ignores the key, so neither fails a restore. Tests: `PrivateMemoryRepositoryTests`, `PrivateMemoryKeepTests`, `PrivateMemoryBackupTests`. |

### `CycleRecord.swift` / `CycleRecordRepository.swift` / `CycleRecordStore.swift` (PrivateHealthStore)

The sealed cycle record (period-data design 2026-09-30, §5–§6). Landed inert in unit 3; since the cutover (unit 4) records are the cycle history's source of truth, read and written through `PeriodTrackerStore` (next section).

| Function Or Type | What It Does |
| --- | --- |
| `CycleRecord` | One cycle entry sealed as ONE blob: `id`, `dayKey`, `loggedAt`, a `clinical` and a `narrative` block (each `nil` = UNKNOWN, present-but-empty = "none"), `origin`, `createdAt`, `updatedAt`. Frozen Codable (explicit keys, `"v": 2`, enums as raw values, dates as seconds since 2001) — the sealed column's plaintext, the buffer's v2 payload and the backup chunk element alike. Tolerant per token; a newer schema throws `CycleRecordDecodingError.unsupportedSchemaVersion` (retryable, never dead). |
| `CycleRecord.init(event:id:origin:now:)` | A logged event → both blocks known, the sheet's caps applied (note ≤ 1000, ≤ 40 scales of ≤ 40-character names, non-finite temperature dropped). |
| `CycleRecord.merged(_:_:)` / `reducedByID(_:)` | The ONE merge rule (§5.1a): each block taken WHOLE by its clock (equal clocks → content tiebreak, so commutative), `loggedAt`/`dayKey` from the clinical-known side, `origin` by `combinedOrigin(_:_:)` (review round 2, N-1: the copy that speaks most for the clinical block — one built from Fernlet's Health samples (`clinicalBlockIsFromFernletHealthSamples`), else a known block over an unknown one, else the first argument's), `createdAt` min, `updatedAt` max; idempotent and associative. Batches are reduced by id before any write. |
| `CycleNarrativeFields.bounded(_:)` | The custom-scale cap every narrative block applies (a logged event, a drained v1 payload, an imported narrative) — the tracker's private copy was removed. |
| `CycleRecordRepository.upsertMerged(_:retiringNarrativeIDs:contentKey:)` | THE write path: per id — absent → insert; openable → merge (re-sealed only when changed; duplicate rows collapse); all rows dead → replace; any row undecided → the whole call throws `undecidedRows`, nothing saved. Deletes the named `MenstrualNarrative` rows in the same save. Checks `maxStoredRecords` (20 000) before any change. |
| `insert(_:contentKey:)` / `update(_:contentKey:now:)` | Insert requires absence and a storable record. Update is an EDIT — replace in place, no merge; keeps the stored `createdAt`, keeps the stored `origin` unless the edit supplies a clinical block the stored copy did not know (then the edit's, via `combinedOrigin`), restamps only the changed block. |
| `records(offset:limit:contentKey:)` / `records(ids:contentKey:)` / `allRecords(contentKey:)` | Keyed reads returning a `CycleRecordPage` (`records` / `deadIDs` / `transientCount`), in store order by id, pages ≤ 500. A decrypted id that differs from the row's id is DEAD (the AAD does not bind the id, R1-F9). `allRecords` walks inside one `performAndWait` and reduces by id. |
| `recordCount()` / `allIDs()` / `delete(ids:)` / `deleteAll()` | Keyless. `allIDs` is the export's id snapshot; `deleteAll` routes through `PrivateRowPlumbing.deleteRows`. |
| `CycleRecordStore` | `@MainActor` gated funnel (mirrors `IntimacyLogStore`): hidden ⇒ the display reads (`allRecords`, `records(ids:)` — the edit's stored-copy read) are empty and every write/upsert/pre-pass/chunk/restore throws `PeriodTrackingHiddenError`; count, ids and deletes ungated. `attachMutationHook` + `mutationCounter` fire only when a call changed something on disk. `backupPrePass(contentKey:)` → `CycleRecordBackupPrePass` (snapshot ids, dead ids, undecided count, counter; not on the v2 engine's path). `withBackupSeam(_:)` runs a period backup chunk's decrypt only while the seam is open, in the same synchronous step as the check; `isStoreHealthy` answers whether the sealed store is attached (an engine gate, R2-F2). Visible but keyless, the whole backup seam (`backupPrePass` / `backupChunk` / `restoreMerging`) throws `FernletLockError.locked`, never an empty page. The app target never constructs a raw `CycleRecordRepository` (grep-walled). |
| `IntimacyLogRepository.allIDs()` / `logs(ids:contentKey:)` → `IntimacyLogPage` / `delete(ids:)` / `isStoreHealthy` | Unit B2 (Sealed backup v2, §8): the keyless id snapshot in the total order (event date, id; at most `maxBackupRecords` + 1), the classified read by id (`records` / `deadIDs` / `needsNewerBuildIDs` — a row missing its day key or event date, never dead / `transientCount` — the install binding did not answer; an id with no row is absent), the keyless delete by id ("Remove them"), and whether the store is attached. |
| `IntimacyLogRepository.upsertMerged(_:contentKey:)` → `IntimacyLogMergeResult` | THE intimate-log restore write (§8.2): the batch reduced by id (later `updatedAt` wins); absent → inserted with its own stamps, note capped at `maxNoteLength`; present and opens → kept, only a missing Health link filled (`linked`); present and dead → replaced; undecided or needs-newer → the whole call throws `IntimacyLogRepositoryError.undecidedRows`. One save, rolled back on any throw; never deletes; idempotent; latch set only when something changed. Replaces `insertAtomically`. |
| `IntimacyLogStore.attachMutationHook(_:)` / `backupChunk(ids:contentKey:)` / `restoreMerging(_:contentKey:)` / `withBackupSeam(_:)` / `allIDs()` / `delete(ids:)` / `isStoreHealthy` | The intimacy funnel's v2 seams (unit B2): the hook runs after every write that changed something (insert, Health link, merge, delete) and marks the upload owed; chunk, merge and the backup-chunk decrypt are GATED (`IntimacyTrackingHiddenError` while hidden / under 16 / in duress, `FernletLockError.locked` without a key — never empty); snapshot, delete and health are ungated. Replaces `backupPage` / `restore`. |
| `IntimacyBackupAdapter` / `SealedBackupCoordinator.attachIntimacyLogStore(_:)` / `restoreV2Backup(_:initiatedByUser:)` / `settleV2Backup(_:)` / `restoreBackupHere(_:_:)` / `replaceBackupWithThisIPhone(_:_:)` / `startNewBackup(_:)` / `removeUnopenableEntries(_:ids:)` | The intimate-log payload on the v2 engine (unit B2): the adapter reads the attached funnel through a provider (none → store unhealthy → every pass stops at G); the coordinator wires the funnel's gate and hook on attach, and its v2 façades are payload-generic (the period names are thin wrappers). The intimacy launch arm, targeted restore, `reconcileIntimacyBackup`, the intimacy arms of `mayReuploadFromLocalStore` / `isEmptyStoreForRestore` and the per-call intimacy store are gone. |
| `JournalNarrativeRepository.allIDs()` / `ids(onDays:)` / `backupRecords(ids:hubKey:deviceKey:)` → `JournalBackupPage` / `skeletons(ids:)` / `isStoreHealthy` / `delete(ids:)` | Unit B3 (Sealed backup v2, §7.1–§7.2): the keyless id snapshot in the total order (entry date, id; at most `maxBackupRecords` + 1), the keyless ids of every entry on the given days (the days whose day row will not decode, which the snapshot keeps — B3 fix round 2; one `dayKey IN` fetch per 500 days), the classified read by id under the hub key then the device key (`JournalBackupDeviceKey`: present / absent / unreadable — read by the app WITHOUT minting) → `records` / `deadIDs` / `needsNewerBuildIDs` (opens, but an unknown feeling tag or a missing day/date — never dead) / `transientCount` (the install binding or the device-key keychain did not answer); nil hub key throws `FernletLockError.locked`, never empty; the keyless `JournalNarrativeSkeleton`s (id, day, tag, date) the restore's day skeletons are rebuilt from; whether the store is attached; the keyless delete by id ("Remove them", ≤ 500 per call). |
| `JournalNarrativeRepository.upsertMerged(_:hubKey:deviceKey:)` → `JournalNarrativeMergeResult` | THE journal restore write (§7.3): the batch reduced by id (later `updatedAt` wins, a tie keeps the first); absent → inserted with its own stamps (`apply` gains an `updatedAt`) — unless an entry on its day already IS it (`JournalMergeDayEntry.isCopy(of:)`: the same words AND creation stamp, the other iPhone's fork of this iPhone's own entry; B3 fix round 1, so "Restore it here" on both iPhones settles at two entries) — the absent entries' days read once before the first insert (`openedEntries(onDays:)`); opens (hub or device key) with the same text and emotions → nothing; opens with DIFFERENT words → the local entry kept and the backup's added as a new entry (fresh id) unless an entry on that day already has those words (the second pass reads only the conflicting days' rows, pending inserts included); every row dead → replaced; undecided or needs-newer → the whole call throws `JournalNarrativeRepositoryError.undecidedRows`. One save, rolled back on any throw; never deletes or modifies an entry that opens; idempotent; `followUpIDs` names every entry that carries a backup entry's content (so a retry rebuilds missing skeletons). Replaces `insertAtomically`. |
| `JournalBackupAdapter` / `SealedDeviceKeyRead` / `SealedBackupCoordinator.restoreJournalBackup(initiatedByUser:)` / `SealedBackupContext.sealedBackupJournalReferences` / `reinstateJournalEntries(from:) -> Bool` / `FernletStore.journalBackupRowState` / `journalBackupSlotIsAnotherIPhones` / `carryOutJournalBackupChoice(_:)` / `carryOutSealedBackupChoice(_:for:)` | The journal payload on the v2 engine (unit B3): the adapter snapshots the sealed ids some day references plus every sealed entry on a day whose stored row will not decode (`SealedBackupJournalReferences.unreadableDayKeys`, read keylessly by `JournalNarrativeRepository.ids(onDays:)` — B3 fix round 2; orphans on a readable day never exported; the references are nil while `FernletRepository.loadAllDaysWithUnreadable()` does not account for every row, and the snapshot then throws `JournalBackupDayStoreUnreadableError` — B3 fix round 1), reads chunks under the hub or device key, merges through `upsertMerged`, rebuilds day skeletons — writing only a day that lacks one, so an idempotent re-merge writes no day row (B3 fix round 1); false keeps the restore unresolved and re-classifies before "Remove them"; its seam is `!duress`. The coordinator takes the store's journal repository (`journalRepository:`, resolved lazily) and the device-key service (`journalDeviceKeyService:`). Privacy & Data's journal row is derived like the intimate-log one and is `.none` during a duress session. The v1 journal machinery (`reconcileJournalBackup`, `mayReuploadFromLocalStore`, `isEmptyStoreForRestore`, the targeted restore, the launch arm, `retryDeferredSealedBackupIfNeeded`) is gone. |

### `PeriodTrackerStore.swift` / `CycleDayEntry.swift` / `CycleLegacyImport.swift` (PrivateHealthStore) — the cutover

The cycle S3 funnel since unit 4 (period-data design 2026-09-30, §6.3–§8). The sealed record is the source of truth in both passcode modes and whatever the Health switches say; Apple Health is an optional mirror behind `PeriodHealthKitServicing`. Every write that follows an await rechecks visibility, the live hub key and `writerEpoch`.

| Function Or Type | What It Does |
| --- | --- |
| `logEvent(_:unlockedContentKey:)` → `PeriodLogOutcome` | G2, then SEAL FIRST (`recordStore.insert` with the key, else a v2 pending-buffer payload — `.pendingUntilPrivateOpens`, either passcode mode), then the mirror only when the record has a clinical field and `isCycleMirrorEnabled()`. A seal/buffer failure throws with no Health call; a mirror failure is `.failed(_)` with the entry kept; "sharing is off" is `.notShared`. |
| `editRecord(_:with:unlockedContentKey:)` | In place under the same id (reads the stored copy through `recordStore.records(ids:)`); an unknown block left empty stays unknown, and an unknown clinical block the edit fills makes the record `logged` (`editedRecord(_:with:now:)`, N-1). Re-mirror (`remirrorEdited(_:replacing:)`): a STORED block that is unknown deletes nothing from Health — its Fernlet samples are its unimported source (C-U4-R1) — and with sharing on a block the edit made known is written beside them; otherwise sharing on → `deleteMirror` then always `writeMirror` (`.written` / `.failed`), sharing off → `deleteMirror`, `.removedStaleCopy` only when it deleted ≥ 1 (Q1). A refused kind counts only through `refusalMayLeaveCopy(of:refused:sharing:)` (R2). |
| `deleteDay(_:)` / `deleteRecord(_:)` → `PeriodDeleteOutcome` | Fernlet's rows FIRST (keyless, ungated, one save; a throw deleted nothing), then each record's `deleteMirror` (every record attempted) and the day's orphan Fernlet copies (`deleteFernletAuthored`); a failed delete, or a refused kind `refusalMayLeaveCopy` counts, is `.stillInHealth(_)`, never a throw (I32). `deleteRecord(_:)` (the emptied edit) takes the record and leaves an UNKNOWN block's Fernlet samples in Health (C-U4-R1); the day's confirmed Delete removes them. |
| `refusalMayLeaveCopy(of:refused:sharing:)` | Review round 1, R2: whether Apple Health refusing to delete some `CycleMirrorSampleKind`s may have left a Fernlet copy — only a kind the record's copy could hold (`CycleMirrorSampleKind.possibleCopyKinds(of:)`), and then always for a block built from Fernlet's Health samples (`CycleRecord.clinicalBlockIsFromFernletHealthSamples`: a known block with origin `importedLegacy` / `adoptedFromHealth`, which the origin rule of `combinedOrigin` keeps true to the block — N-1), otherwise only while cycle sharing is on (HealthKit reports never-granted and revoked access alike). |
| `CycleMirrorDeletion` / `CycleMirrorSampleKind` (`CycleMirrorDeletion.swift`) | What `PeriodHealthKitServicing.deleteMirror(recordID:)` returns: HealthKit's deleted count and the kinds whose share access was denied (reported, not thrown); the in-memory, unfrozen five-kind vocabulary with `kinds(writtenFor:)` (pinned against `HealthKitService.periodSamples(for:)`). |
| `loadEntries(unlockedContentKey:)` | G1 (hidden or keyless scrubs); Health read only while `isCycleHealthReadEnabled()`; post-await recheck; records filtered to the 240-day window; fill-on-read (`fillOnRead`, completes an UNKNOWN clinical block from the record's own Fernlet samples via `upsertMerged`, under the epoch check; the completion is `importedLegacy`, so a restored note-only record it completes counts its Health copy, N-1); dedupe hides a Fernlet sample group only when its record's clinical block is known (I12); entries, phase (`.menstrual` iff actual bleeding) and prediction. |
| `drainPendingBuffer(contentKey:)` | G2 no-op while hidden; v2 payloads decode to records, v1 narratives to narrative-only records under `CycleLegacyIdentity.recordID(forLegacyExternalID:)`; ONE `upsertMerged`, then the purge — a partial drain re-drains without duplicates. |
| `keepHealthOnlyDay(_:contentKey:)` / `deleteHealthOnlyCopies(_:)` | "Keep in Fernlet" (gated: one `adoptedFromHealth` record per copy group under the copy's own id) and "Delete from Apple Health" (ungated) for a day holding only Fernlet's Health copies (§7.3). |
| `runLegacyImportIfNeeded(contentKey:)` / `performLegacyImport` | §8: held in `legacyImportTask`; awaits (determined authorization, the THROWING legacy read) first, then the recheck, then the synchronous narrative classification (`MenstrualNarrativeRepository.classifiedNarratives`) and build, then ONE `upsertMerged` retiring the converted narratives. Narrative half done when only dead rows remain (named in `unopenableLegacyNarrativeIDs`); sample half done after a clean read. Deterministic clocks, so re-running changes nothing (I13). |
| `removeUnopenableLegacyNarratives()` | The Cycle page card's Remove: keyless delete of exactly the named legacy notes (`MenstrualNarrativeRepository.delete(ids:)`). |
| `cancelBackgroundWriters()` | Cancels the held import and moves `writerEpoch` — wired by `ContentView` to `FernletStore.periodWritersStopHook`, run in delete-all's first leg (§8.4). |
| `CycleLegacyImportLedger` | The two frozen markers (`fernlet.cycleRecord.legacyImport.narratives` / `.samples`, value `done`); `markBothHalvesDone()` from delete-all and the app-lock reset funnel. |
| `CycleDayEntry` | A day's `records` (newest first), `fernletHealthSamples` (Fernlet's copies with no authoritative record) and `otherHealthSamples`; accessors take the first record that sets a field, then Health. `isHealthOnlyFernletDay`, `hasNarrative` (the bridge's symptom-load key, I31). |
| `CycleHealthSamples` | The one Health-samples → clinical block / record rule (`clinicalFields(from:)`, `clinicalRecord(id:samples:origin:)` with the samples' own clocks), the record-id resolution of a Fernlet sample (`recordID(of:)`: the marker, else the external UUID, else a start-time-derived id) and grouping. |

### `PrivateRowPlumbing.swift`

| Function | What It Does |
| --- | --- |
| `PrivateRowPlumbing.deleteRows(entityName:in:)` | The shared keyless whole-entity fetch → delete → save → history-prune sequence the sealed repositories' `deleteAll()` methods each repeated inline (journal, worry, intimacy, menstrual narratives). Deletes without decrypting, so deletion stays available while the app is locked or the feature is hidden; returns whether any row was deleted and rethrows fetch/save/prune errors. Deliberately takes no predicate/limit: `performAndWait`'s closure is `@Sendable`, and no caller ever filtered. |

### `AppendOnlyRowStore.swift`

The generic per-row Core Data + CloudKit engine behind `CoinLedgerRepository`, `MilestoneLedgerRepository`, and the other append-only stores — the consolidation of what used to be cloned repositories.

| Function | What It Does |
| --- | --- |
| `load()` / `loadAsync()` | Fetch and decode all rows. |
| `append(_:)` | Batch upsert. **Known limitation:** the `existingByID` map is not refreshed mid-batch, so a single call containing two entries with the same id would insert duplicate local rows; current callers never pass intra-batch duplicates. |

### `RowPayloadCoders.swift`

| Function | What It Does |
| --- | --- |
| `RowPayloadCoders.makeEncoder(prettyPrinted:)` / `makeDecoder()` | The single JSON encoder/decoder pair for row payloads, consolidating the duplicated factories the two repository backends each carried. |

### `HeartDropCloudTransport.swift`

The production `HeartDropTransporting` conformer — the app's only CloudKit **public**-database use. It sees rotating day tags and ciphertext, never identities.

| Function | What It Does |
| --- | --- |
| `accountAvailable()` | Gates sync on a usable iCloud account. |
| `upload(tag:payload:)` | Writes one sealed drop, returning the server record name the outbox needs for its own expiry cleanup. |
| `fetch(tags:)` | Fetches a friend's tag window. |
| `chunked(_:)` / `perChunkBudget(chunkCount:)` | Per-chunk anti-starvation budgeting so one friend's tags cannot consume the whole pass. |
| `deleteOwnRecords(recordNames:)` | Expiry sweep of records this device wrote. |

**Owner action:** the `HeartDrop` record type (`tag` queryable, `payload` bytes) must be promoted from the CloudKit Development schema to Production — dev auto-creates it on first save, production will not. See [CloudKit-Schema-Deploy.md](CloudKit-Schema-Deploy.md).

### `HouseholdReplica.swift` and its extensions / `HouseholdSession.swift` / `HouseholdLocalStore.swift` (FernletHousehold): the household core (step 2a)

The household core (2026-12-03): sealed rows that people who live together share, each person writing only their own shelf. **Switched on 2026-12-17** (`HouseholdBuild.isSwitchedOn`): a household is started or joined in person, from a hangout. The snapshot and the synced repositories do not know it. It is a second, separate store beside the ones above: others' rows are never written into the synced snapshot, `SavedRecipeRecord` or `foodItems`. The rule every function follows: nothing disappears by being absent; a row goes only when someone who may remove it wrote a removal.

`HouseholdReplica` is a value type with no I/O. A caller hands it what a carrier fetched and asks what to write.

| Function Or Type | What It Does |
| --- | --- |
| `HouseholdReplica.ingest(_:now:)` / `reopenWaiting(now:)` / `waitingCount` / `isBackFromAbsence(now:)` | Takes in one `HouseholdFetchResult`, in any order with any loss or repeat, and answers with a `HouseholdIngestReport`. The roster statements of a whole reading are applied before its rows. A record that cannot be used yet (no key for it, an author the roster does not know, a stamp more than a day ahead) waits as it arrived and is tried again at every reading; one that finds no room is asked for again once a key arrives or the roster grows, and at most once a day besides. No stamp decides what a person wrote while in, or what a phone that is out may still bring: a row signed by a phone that is out never replaces a held row and is taken under a name not held; a row by a person's present phone replaces a held copy by a former phone of theirs. From a person's own shelf their own rows are taken by the ordinary rule, a former phone's included, until that shelf has been read to the end once since the phone went; from anyone else's shelf a row under their name never replaces the copy their phone holds. What is taken under a new name at the last reading of the shelf of someone who has gone gives way once to a different copy a shelf of someone who is in shows, and goes on this phone's own shelf only after 28 days on no shelf. A phone with no reading for 60 days writes nothing until it has read whole every shelf that answers, then drops joint rows no shelf shows; a shelf that did not answer is read whole when it answers again, and an own unsent edit older than 60 days that only such a shelf is remembered to hold waits unsent. A phone that reads it was taken out goes on reading for a day. |
| `HouseholdReplica.draftAuthored(...)` / `draftRemoval(...)` / `commit(_:)` | A row this person owns, drafted as a `HouseholdAuthoredDraft`, signed outside the replica by the phone's `HouseholdDeviceIdentity`, then committed. The replica never touches a private key. |
| `HouseholdReplica.putJoint(...)` / `removeJoint(...)` / `clear(_:items:)` / `setDayFlag(...)` / `removeDeparted(rowNamed:now:)` | Rows everybody may write (no author, no signature). Removing is a row. `clear` writes, for each row this phone sees, a cleared row with the stamp of the row it saw, so a line added at the same moment stays. `removeDeparted` removes, for everyone, a row whose author is no longer in. A held live row that a newer Fernlet wrote (`minReader` above this build's reader, or `format` above its body form) is never edited from this build: `draftAuthored` and `putJoint` throw `.newerFormat`, `mayChange(rowNamed:)` says which; removing is always possible (one's own item, and any joint row, which is unsigned). |
| `HouseholdReplica.makeAddRequest(...)` / `draftAdd(_:consent:)` / `draftLeave(now:)` / `commitLeave(_:now:)` / `draftTakeOut(_:now:)` / `draftTakeOut(phone:now:)` / `draftCountersigns(now:)` / `draftLink(access:now:)` / `keepWaiting(now:)` / `shareAgain()` / `setBlocked(_:_:)` | The roster and this phone's standing. A new person's id is `HouseholdMemberID(firstPhone:)`; a further phone of someone who is in is hosted by their own phone and names its `added`; someone who has gone is added again naming the endings of their earlier phones. Every phone countersigns another person's going with a `takenOut` of its own, at once, until two other members have. `draftRemoveThisDevice(now:)` drafts one `left` for this device's own `added`, allowed only while another device of the person is in (`personIsOut` then stays false, and nothing that concerns the person or their account is done). `draftResigns(now:)` drafts this phone's own signature, stamp kept, over rows that a former phone of this person signed and that their own shelf holds (64 a refresh; the session signs and commits them), so a lost phone's last edits reach everyone and cannot be undone by an older row; a phone never uploads a row that a phone which is out signed. `keepWaiting` answers the question a phone asks after every other shelf stayed gone for a day; `shareAgain` lets the next reading make a new shelf. `setBlocked` takes someone off this person's own shelf at the next reading. |
| `HouseholdReplica.draftKey(now:)` / `accept(_:)` / `wrapsToOpen()` / `draftMissingWraps(now:)` / `writeKey` | The key ring. A key's certificate records who its maker saw as gone; `writeKey` is the newest held key made by a phone that is in whose record matches this phone's view, so it stops qualifying the moment anyone else goes, whatever any clock says. Only wraps written by a phone that is or was a member's, for a key made by one, are opened; where either is out now, only when a record sealed under that key is waiting on some shelf. When no key qualifies the session makes one. |
| `HouseholdReplica.transportPlan(now:)` / `outbox(now:sending:)` / `seal(_:photo:)` / `skip(_:)` / `apply(_:sent:now:)` / `accessToAnnounce` | The outbox. `arrangesReaders` says whether this device may set the readers of its person's shelf at all (only while it is in by its own roster, and not while its picture of the shelf is a day old with another device of the person in); the session calls the carrier's `arrange` after a reading that reached the own shelf, never before. `ownShelfDeletionIsDue(now:)` is true only once the person, not just this device, has been out for 30 days, no other device has written the shelf since this one stopped (`noteOwnShelfUse`), and one reading after those 30 days showed that. `transportPlan(now:)` says who may read this person's shelf (someone this phone learned less than a day ago had gone still may, counted on this phone's own clock) and whose shelves to read (someone who is out once more, then never). `outbox` answers what belongs on the shelf and why (`HouseholdOutboxReason`: the person's edit, a row every shelf carries, or a row one copy of is enough), and what comes off it; `.editsOnly` holds the last two back. Rows are sealed at upload, bound to this shelf. `accessToAnnounce` is set when the carrier reports a new way in to a shelf that was made again; the session signs a `link` statement for it. |
| `HouseholdReplica.visibleRows(of:)` / `dayFlag(_:item:day:)` / `ownRow(_:item:)` / `unreadableRowCount` / `status` / `setPart(_:on:)` | Reading. A visible row is there, by someone the roster knows, in a part that is on, and not removed by anyone who may. `status` is a `HouseholdStatus`: active, own shelf gone, suspended (every other shelf gone at once), asking to leave, leaving, left, taken out. The phone never leaves by itself. |
| `HouseholdFoundingDraft` / `HouseholdHandover` / `HouseholdReplica.handover()` / `init(joining:...)` / `take(handedOver:now:)` | Lifecycle. Founding drafts the first statement and the first key for the founder's phone to sign. A hand-over is what a newcomer is given in person (household id, name key, key ring, rows as written); every row is checked on arrival, and the newcomer is in only once the `added` they consented to reaches them. |
| `HouseholdReplica.persistedState` / `drainChanges()` / `init(restoring:)` | Persistence as plain values: `HouseholdPersistedState` (the small state, the secrets, every row, every shelf holding) and `HouseholdStoreChanges` (what changed since the last drain; `nil` values are deletions). Records waiting for a key or for their time are not written down: after a restart the next reading asks every shelf for everything. |
| `HouseholdSession` (actor) | One phone's household at work: a replica, an identity, a carrier (`HouseholdTransporting`) and a store (`HouseholdStoring`). `refresh(now:sending:)` reads every shelf, takes it in, opens wraps sealed to this phone, makes a key or wraps where the rules ask, writes the shelf and the store, and answers with a `HouseholdRefreshReport`. `edit { }` runs an edit that needs no signature; `put`, `remove`, `completeAdd`, `takeOut`, `leave` and `announceLink` sign and commit. No timer, no subscription, no background task: the owner decides when it refreshes, and `mayRun` is asked before every refresh and every write. `send(now:sending:)` writes the shelf without reading first (what a driver uses to send edits shortly after the last one). |
| `HouseholdStoring` | The seam a session writes down through: `load()`, `apply(_:)`, `photo(digest:)`, `savePhoto(_:digest:)`. |
| `HouseholdLocalStore.load()` | Reads the stored replica as a `HouseholdPersistedState`, or `nil` when there is none: rows, shelf holdings and the small state from the module's own Core Data store (`Household.sqlite` under Application Support/Household, not mirrored to iCloud), the name key and key ring from the keychain (service `com.fernlet.household`, when unlocked, this device only). |
| `HouseholdLocalStore.apply(_:)` | Writes one `HouseholdStoreChanges` down: changed rows and holdings upserted, `nil` values deleted, the small state replaced, and the secrets written to the keychain only when they changed. |
| `HouseholdLocalStore.photo(digest:)` / `savePhoto(_:digest:)` | A row's photo, kept as a file in the `Photos` folder beside the store under the digest its row carries. |
| `HouseholdLocalStore.wipe()` / `wipeOrdinaryPlaces(directory:keychainService:)` | `wipe()` removes the store, the photos folder and the keychain rows. `wipeOrdinaryPlaces` does it with no store open, makes no folder on a phone that never had a household, and says whether everything is gone; Delete Everything calls it (`HouseholdWipe.run`, [PrivacyWipeCoverage.md](PrivacyWipeCoverage.md)). |
| `HouseholdLocalStore.loadDrawer(_:)` / `saveDrawer(_:zone:)` | Step 2b: one block for each of the person's private zones (`HouseholdDrawerStoring`), in the same store. |
| `HouseholdReplica.ownZoneNames` / `noteEchoes(now:)` / `nextEchoDue` | Step 2b: the names of the person's own zones, the same on every device of theirs; and when what this phone writes in answer to what it read may go up. The session notes echoes at each refresh; `.dueEchoes` (`HouseholdSending`) sends the person's edits and each echo whose wait is over. |
| `HouseholdRefresher.pushArrived()` / `cameToFront()` / `screenOpened()` / `screenClosed()` / `didEdit()` / `networkCameBack()` / `pulledDown()` / `leftFront()` / `stop(_:)` / `resume()` | Step 2b: when a session refreshes and sends, only while Fernlet is in front. One refresh at a time, what arrives during it answered by one more; no polling timer. `stop` closes the `HouseholdRunGate` first and cancels second. Nothing in the app makes one. |
| `HouseholdDrawerSession.refresh(now:)` / `send(now:)` / `put` / `remove` / `setOn(_:)` / `mayMakeAgain()` / `visible(_:)` | Step 2b: one private zone of one person: the drawer (follows their iCloud sync switch) or the blocks (does not). Over a `HouseholdDrawerCarrying` carrier and a `HouseholdDrawerStoring` store. |

### `HouseholdTodayDesk.swift`, `HouseholdTodayBoard.swift` (FernletHousehold), `FernletStore+HouseholdCatchUp.swift`: what passes only in person (step 3a)

Built 2026-12-13, switched on 2026-12-17 (`HouseholdBuild.catchesUpInPerson`); made only where a household is open. The radio is in `ProximityFunctionIndex.md`.

| Function | What it does |
|---|---|
| `HouseholdTodayBoard.stored(in:household:me:device:)` / `persisted` | The board as the household's store keeps it (one block, key `today`), and the block to keep. An empty board where the block is damaged or another household's; throws only while the store can't be read. |
| `HouseholdTodayDesk.begin(with:line:now:)` / `receive(_:from:line:now:)` / `cut(_:line:)` / `cutAll()` | One catch-up with a device whose key was verified, over the connection `line`: what to send, and how it ended. The board is written down once, at the last part or when it is cut. |
| `HouseholdTodayBoard.list(for:roster:now:)` / `rows(lackedBy:partner:roster:byteLimit:now:)` / `shown(_:blocked:now:)` | What a phone tells one device it holds (only what that device may have from here, wrote or offered itself), what it hands it, and what a screen may show: of what became of a dish, the newest word of anybody's. |
| `HouseholdTodayDesk.put(...)` / `say(_:owner:item:now:)` | Puts something of the person's on the board, or says what became of a dish. Called by `HouseholdTableDesk` (step 3b). |
| `HouseholdTodayDesk.applyBlocks(now:)` / `settle(now:)` / `partners(now:)` / `setOn(_:)` | After a block: one's own rows again, so that only one's own devices pass them on. The board held to the roster. Whom to look for. This device's switch. |
| `HouseholdSession.takeInPerson(_:only:now:)` | Takes statements and key wraps another device handed over, opens the wraps, countersigns, and writes it down. No row of a shelf. |
| `HouseholdCatchUp.tend()` / `heard(anotherAccount:)` / `setOn(_:)` / `leftFront()` / `close()` | The app's half: after whatever changed the household the radio reads again whom to meet and the desk is tended, one run at a time; whose account this is; the switch; the end. |
| `FernletStore.openHouseholdCatchUp(for:)` / `closeHouseholdCatchUp(of:)` / `wipeHouseholdRadioIdentity()` | Makes it for the household open here, where this build has it and nothing stops the household; lets go of it before the store is emptied; and in Delete Everything wipes the radio's copy of the keys with the other radios'. |
| `FernletStore.setHouseholdCatchUp(isOn:)` | "Catch up in person" on the household page. |
| `FernletStore.cookingScreenAppeared(_:)` / `cookingScreenDisappeared(_:)` | A cooking screen's claim (`CookingScreenClaim`): the household's radio runs on every tab while there is one. |

### `HouseholdRecipeDesk.swift` and its extensions (FernletHousehold): shared recipes (step 2d)

| Function | Responsibility |
| --- | --- |
| `HouseholdRecipeDesk.share(_:)` / `stopSharing(_:)` / `recipeCreated` / `recipeCameIn` / `recipeSaved` / `recipeDeleted` / `foodsCorrected` / `photoChanged` | Write an act down; nothing is published by comparing copies. Carried out after the opening's refresh. |
| `HouseholdRecipeDesk.refreshFinished()` / `householdChanged()` / `cameToFront()` | When: read, put, send. The book is looked at, and questions are worked out, after a refresh only. |
| `HouseholdRecipeDesk.bookBeforeAnySave()` / `FernletStore.takeHouseholdWords()` | What every save of the person's starts with: their shared recipes as they see them, into the book. `HouseholdActsOnlyWallTests` proves it for each writer. |
| `DiaryStore.repointRecipes(_:plans:)` | On leaving: lines and planned dinners follow the copies, in the same save. |
| `FernletStore.refreshHouseholdRecipeBoard()` / `recipeOnScreen(_:isSaved:)` / `foods(of:)` / `recipesToPlan` / `plannedElsewhere(on:)` | What the recipe screens read (`HouseholdRecipeBoard`); with no household, today's lists. |
| `HouseholdState.holdRecipe(_:)` / `letGoOfRecipe(_:)`, `HouseholdRecipeBoard.resolved(_:)` / `withAPage`, `RecipeBookOpenTarget.closes(isThere:on:)` | A household recipe taken out while something is open over its page (the version editor, the cooking cover, a report) keeps its page and its foods until that is closed. |
| `HouseholdRecipeDesk.bookBeforeSaving` / `version(of:)` / `newLink(to:)` / `versionSaved(_:link:)` / `offer(ofBook:)` / `originalForVersion` / `recipeToPutBack` / `leavingCopies()` / `othersCopies()` | Values for the store to write into the book, each with the call that says it was written. |
| `HouseholdRecipeMerge.book` / `.act` / `.rows` / `.only`, over `HouseholdRecipeParts` | THE ONE RULE for which words of a person's own shared recipe stand, part by part: the book and the household, an act and the row, two rows of the person's own devices, and what one act touches. Ask it; never compare copies elsewhere. Table: "Which words stand" in the module's landing page. |
| `HouseholdRecipeResolver.shown(ofBook:evenIfTakenOut:)` / `theirSide(_:withWaiting:)` / `contentToPublish(ofBook:)` / `contentToShare(ofBook:)` | An own recipe as every screen shows it and every act starts from it (kept in `HouseholdShownCache`); what the household says with this device's acts over it; what a save and a sharing publish. |
| `HouseholdRecipeDesk.noteText` / `noteRecipes(using:)` / `noteAgain(_:over:)` / `noteAgreed()` | Writing words down as an act with only what changed; the same for every recipe that uses a changed food or recipe; what a row that gave way said; and what book and shelf both said last. |
| `HouseholdRecipeLedger.noteCarried` / `settleCarried(on:)` / `noteOld` | Acts are kept until their row is on the shelf, and done again where another row took its place; older texts by part. |
| `HouseholdSession.carryOut(_:parts:item:now:)` | The only writer of a `recipe` row: weighs an act against the row as it is now. |
| `HouseholdReplica.lastLiveOwnRow(_:item:)` / `HouseholdSession.put(_:item:body:photo:now:)` | The core's part: what was un-shared comes back with its photo, and a put that keeps the photo. `HouseholdReplica.removalAgainstEdit` and `HouseholdRemovalNote` decide between taking out and putting in again. |

### `HouseholdCloudTransport.swift` and its extensions / `HouseholdCloudAccountKeeper.swift` / `HouseholdCloudKitDatabase.swift` (CloudKitSync): the household over iCloud (step 2b)

Built 2026-12-03, switched on 2026-12-17 (`HouseholdBuild.isSwitchedOn`): a carrier is made where a household is open, and Delete Everything looks in the account for a household's zones. How it works: [Household-CloudKit-Transport.md](Household-CloudKit-Transport.md).

| Function Or Type | What It Does |
| --- | --- |
| `HouseholdCloudTransport.fetch(_:)` / `settle()` | Reads this person's own shelf and the others' and answers for every shelf asked for: readable, unreachable or gone, whole or in parts. Positions move on only at `settle()`, once the core has written down what it was handed. Compares the account with the one the roster's way in names; makes the shelf again only when the plan says `recreateOwnShelf`. |
| `HouseholdCloudTransport.arrange(_:)` | Sets the shelf's readers to exactly the plan's list, off first and then on, only after a reading. With the link way in it opens the link, and moves the shelf when a going is a day old. |
| `HouseholdCloudTransport.save(_:removing:)` | Writes records to the own shelf, record by record against change tags, in batches; a conflict hands back the shelf's copy; a full storage, a lost shelf and a pause are named. |
| `HouseholdCloudTransport.fetchDrawer` / `settleDrawer` / `saveDrawer` | The same for a person's two private zones, which are never shared. A zone that was seen and is gone is not made again unless the plan says so. |
| `HouseholdCloudTransport.prepareShelf(_:)` / `accountHoldsAShelf()` / `wipe()` | For joining: makes the empty shelf and answers with how it is reached; says whether the account holds a household zone already. `wipe` forgets what this device remembers and touches nothing of iCloud's. |
| `HouseholdCloudAccountKeeper.listen(_:isStillIn:)` / `personWentOut(_:now:)` / `finishWhatIsPending(now:)` | What is done once for a whole account: subscriptions, saved at the first refresh of each launch and taken back if the person went meanwhile; after the person is out on every device, no more subscription, the others' shares left, and the dates on the shelf's records noted to tell 30 days on whether it is in use again. |
| `HouseholdCloudAccountKeeper.noteWipe(now:knownAccount:)` / `runWipe(now:)` / `wipeIsPending` | Delete Everything in the account: noted first (when, and a one-way mark of the account), tried until done, under that account only. Deletes every household zone but one born after the tap, by iCloud's own dates. |
| `HouseholdCloudKitDatabase` (`HouseholdCloudDatabase`) | The only CloudKit in all of it: zones, pages of changes, record saves, shares, joining by a link that is looked at first, leaving, silent subscriptions. Nothing here tries twice, waits, remembers or decides. |
| `HouseholdPush.isOurs(_:ownZones:accountRecordName:)` | Whether a silent push is the household's and not the mirror's. Called by nothing in the app: no method is handed a push, and a household is read while Fernlet is in front. |

### `StoragePreferences.swift`

| Function Or Type | What It Does |
| --- | --- |
| `StoragePreferences.init(...)` | Captures iCloud, backup, HealthKit, sealed backup, and modification-date preferences. |
| `defaultHealthKitCapabilityEnabled` | Builds default disabled HealthKit capability flags for all capabilities. |
| `StoragePreferencesStore.init(keychainService:now:)` | Loads preferences from keychain or defaults. |
| `update(_:)` | Applies a mutation, updates `lastModifiedAt`, publishes, and persists to keychain. |
| `persist(_:)` | Encodes and stores preferences in keychain. |
| `currentPreferences(service:)` | The `nonisolated` shared read — a pure keychain read plus JSON decode — for callers that need the persisted preferences without holding a store instance (`PersistenceController.shared`, `PrivatePersistenceController`, `CloudKitDataService`, `HealthKitService`). |
| `loadPreferences(service:)` | Reads and decodes keychain preferences with default fallback; the private body behind `currentPreferences(service:)` and the store's own load. |

## AI Routing And Budget Seam

The provider seam every AI call site funnels through (Ladder §3). Lives in `AIContext`; the walled
`AIProviders` module reaches the device-local counter and audit sink only through the protocols
declared here, never by naming the app-target types that implement them.

### `FernletAIGate.swift`

| Function | What It Does |
| --- | --- |
| `dispatch(tier:userInvoked:)` | The single entry point: resolves a route and returns the destination, or `nil` for the deterministic path. **The only place the daily quota is charged** — exactly once per dispatch. |
| `resolveRoute(tier:userInvoked:)` | Same resolution, returning the full `AIRouteResolution` when the caller needs the fallback reason. |

### `FernletModelRouter.swift`

| Function | What It Does |
| --- | --- |
| `resolve(...)` | Picks the cheapest destination meeting the declared tier, capped by device capability and the user's configured ceiling. |
| `stepDown(...)` | Escalation-ladder descent when a rung is unavailable. |
| `finalize(_:tier:)` | Applies the release-build fail-closed pin. **Known inaccuracy:** a light-tier destination leaving the device returns `.deterministicFallback(.deviceIncapable)`, which mislabels a sensitive-work pin as a capability limit (safe direction, wrong reason). |

### `AICallQuota.swift`

| Function | What It Does |
| --- | --- |
| `AICallQuota.dayKey(for:calendar:)` | Day-key rollover, pinned to a Gregorian/`en_US_POSIX` calendar so behavior cannot vary with the user's calendar preference. |
| `effectiveCount(now:calendar:)` / `recordingCall(now:calendar:)` | Read and increment as a pure value; the caller persists device-locally. |
| `derivedStatus(...)` / `effectiveStatus(...)` | The derived `.sleepy` / `.resting` states. **These must never be written back into synced `FernletSettings`**, or one device's usage would throttle another. |
| `AICallQuotaStore` (protocol) | `currentQuota()` / `reset()` — implemented app-side by `UserDefaultsAICallQuotaStore`. |

### `AIAuditLog.swift`

| Function | What It Does |
| --- | --- |
| `record(...)` | Logs one AI call's payload kind, destination, `modelIdentifier`, included field names, and memory char count — metadata only, never content. |
| `updateOutcome(id:to:)` / `AIAuditOutcome.fromModelError(_:)` | Completion-side outcome stamping, including refusals. |
| `configure(sink:)` | Installs the persistence sink; `AIAuditLogPersisting` (`load`/`save`/`clear`) is implemented app-side by `FileAIAuditLogStore`. |
| `clear()` | Wipe path. |

## Extracted Store Services

### `SnapshotSaveCoordinator.swift`

| Function | What It Does |
| --- | --- |
| `RemoteChangePublishingRepository.remoteChangePublisher` | Protocol hook for repositories that can publish remote changes. |
| `init(repository:debounce:buildSnapshot:onAfterSave:)` | Captures the repository, debounce interval, snapshot builder, and post-save hook. |
| `schedule()` | Cancels any pending save and schedules a new debounced snapshot save. |
| `flushPending()` | Cancels debounce and immediately saves the current snapshot. |
| `subscribeRemote(remoteReloadDebounce:handler:)` | Subscribes to repository remote changes and schedules debounced reloads. |
| `performSnapshotSave()` | Saves the built snapshot and runs the post-save hook. |
| `scheduleRemoteRepositoryReload(debounce:handler:)` | Debounces remote reload handling. |

### `AIRetryQueueService.swift`

| Function | What It Does |
| --- | --- |
| `init(initial:onChange:)` | Seeds the queue and installs a persistence-change callback. |
| `pendingCount` | Returns queued retry count. |
| `queueMealRetry(_:)` | Appends a meal retry record with the standard failed-analysis message. |
| `clear(id:)` | Removes a retry by ID and triggers `onChange`. |
| `apply(_:)` | Replaces queue state from a snapshot without triggering persistence. |
| `reset()` | Clears the queue. |

### `DerivedSignalsService.swift`

| Function | What It Does |
| --- | --- |
| `rebuild(allDays:todayKey:isSickToday:)` | Rebuilds observed derived signals through `DerivedSignalsRebuilder`. `isSickToday` is required: it forces readiness to `needs rest` (spec §6a). |
| `scheduleDeferredRebuild(allDaysProvider:isSickTodayProvider:todayKey:)` | Schedules a one-time utility-priority rebuild after launch; both providers are read at fire time. |
| `flushDeferredRebuild()` | Runs the pending deferred rebuild immediately if one exists. |

### `DerivedSignalsRebuilder.swift`

| Function | What It Does |
| --- | --- |
| `rebuild(allDays:todayKey:windowDays:isSickToday:)` | Sorts all days, takes the recent window, and delegates signal creation to `DerivedSignalFactory`, forwarding today's unwell flag. |

### `SavedRecipeService.swift`

| Function | What It Does |
| --- | --- |
| `init(repository:initialRecipes:)` | Wires the saved recipe repository, builds the shared `DebouncedRowBuffer` over its upsert/delete primitives, and de-duplicates any initial state by ID. |
| `loadAsync()` / `loadSync()` | Loads saved URL recipes from the repository, union-merged by ID through `Array.deduplicatedByID()`. |
| `reloadFromStore()` | Flushes first, re-reads the store, then re-applies still-pending buffer mutations so a failed write never drops a recipe from the in-memory list. |
| `add(_:)` | De-duplicates by source URL, inserts newest first, and enqueues the upsert (plus deletes for superseded rows). |
| `update(_:)` | Replaces a saved recipe by ID and enqueues its upsert. |
| `delete(_:)` | Removes a saved recipe by ID and enqueues its delete. |
| `reset()` | Clears saved recipes, clears the buffer so a pending write cannot resurrect them, and returns whether the persisted rows were deleted. |
| `flushPendingSave()` | Delegates to `DebouncedRowBuffer.flush()` — writes pending upserts/deletes now, keeping a failed queue for retry. |
| `makeMeal(from:mealType:)` | Converts a saved URL recipe into a `Meal`. |

The debounce/queue mechanics this service used to own now live in `PendingWriteBuffer.swift` (below), shared with `CustomItemService`, `CoinLedgerService`, and `MilestoneLedgerService`.

### `CoinLedgerService.swift`

| Function | What It Does |
| --- | --- |
| `loadSync()` / `loadAsync()` / `reloadFromStore()` | Hydrate the append-only coin ledger from its per-row store (the design that replaced the unsound "derive earned from day history" model — day history shrinks). Since 2026-09-24 every load first retries the append of any reset boundary still pending in the device-local sidecar, then MERGES whatever is still pending into the ledger, so pre-boundary rows stay void across a process death (tracker §3.6). |
| `reconcile(activeDayKeys:)` | Mints any missing earn rows for active days, capped so future-day minting cannot run away. |
| `grantEarns(_:)` / `spend(amount:ref:)` | Append earns; `spend` returns `false` rather than going negative. |
| `reset()` / `flushPendingSave()` | Wipe path and the debounce flush. `reset()` remembers its marker in the device-local sidecar BEFORE `deleteAll()`, then lands it (retiring the sidecar) or leaves it pending for the next load plus the in-process retry. |

### `MilestoneLedgerService.swift`

| Function | What It Does |
| --- | --- |
| `loadSync()` / `loadAsync()` / `reloadFromStore()` | Hydrate the append-only milestone ledger — with the same pending-boundary retry and merge as the coin ledger (2026-09-24). |
| `record(_:)` | Appends milestone rows, idempotently by deterministic id. |
| `reset(deletingRowsWith:)` | Wipe path (added 2026-08-20, reversing the earlier survive-a-reset rule): drops the pending queue, runs the injected row delete (`MilestoneLedgerRepository.deleteAll()`, narrowed by the deletion funnel), then — since 2026-08-21 — appends a `resetBoundary` marker (with the coin service's failed-append retry), so re-synced pre-wipe rows are voided by aggregation; in-memory state afterwards is `[marker]`. Since 2026-09-24 the marker is remembered in the device-local sidecar before the row delete runs, so a failed append survives a process death. `CloudKitDataService.allRecordTypes` sweeps the milestone record types too. |
| `flushPendingSave()` | Debounce flush. |

### `CustomItemService.swift`

| Function | What It Does |
| --- | --- |
| `loadSync()` / `loadAsync()` / `reloadFromStore()` | Hydrate custom clothing items from the per-row store. |
| `upsert(_:)` / `delete(id:)` | Row mutations through the shared `DebouncedRowBuffer`. |
| `setShareable(id:_:)` / `setPrice(id:_:)` | Friend-shop listing controls. |
| `reset()` | Wipe path. |

### `PendingWriteBuffer.swift`

| Function Or Type | What It Does |
| --- | --- |
| `DebouncedRowBuffer<Item>` | The debounced per-row pending-write queue shared by `SavedRecipeService` and `CustomItemService`. Its write closures capture the owning service's repository, never the service. |
| `DebouncedRowBuffer.enqueueUpsert(_:)` / `enqueueDelete(_:)` | Queue a row mutation keyed by ID (each cancels a pending opposite for the same ID) and schedule the debounced flush. |
| `DebouncedRowBuffer.flush()` | Writes pending upserts/deletes now, clearing each queue only after its confirmed write; a failed write keeps that queue for retry and never traps. |
| `DebouncedRowBuffer.pendingUpserts` / `pendingDeletes` / `hasPending` | Read-only queue state for the owner's `reloadFromStore()` re-merge after a failed flush. |
| `DebouncedRowBuffer.clear()` | Drops every queued mutation and any scheduled flush — for the owner's `reset()`, where a pending write must not resurrect deleted rows. |
| `DebouncedAppendBuffer<Entry>` | The append-only variant shared by `CoinLedgerService` and `MilestoneLedgerService`; `enqueue(_:)` deliberately schedules nothing so callers batch N rows and call `scheduleSave()` once per burst. |
| `DebouncedAppendBuffer.flush()` / `pending` / `clear()` | Same durability contract as the row buffer: `pending` is the sole un-persisted copy, cleared only after a confirmed append. |
| `scheduleSave()` | Coalesces mutations into one debounced main-actor flush per burst; the task's weak self-capture keeps "owner gone → flush skipped" semantics. Private on `DebouncedRowBuffer` (the enqueues call it), public on `DebouncedAppendBuffer` (the ledger services call it once per batch). |
| `PendingResetBoundaries<Entry>` (internal) | The durable half of both ledgers' reset boundary (2026-09-24, tracker §3.6). `remember(_:)` writes the marker to the repository's device-local sidecar before the rows are deleted; `landPending(including:)` appends every pending marker (deduped by id — the engine's intra-batch duplicate limitation) and retires the sidecar once they land, returning what is still pending for the caller to merge. Bounded by `PendingWriteLimits.maxPendingResetBoundaries` (8). |

### `LaunchPreparationService.swift`

| Function Or Type | What It Does |
| --- | --- |
| `PhotowallPhotoRanking.rankedCandidates(from:context:)` | Strategy protocol for ordering photowall photo candidates. |
| `RandomPhotowallPhotoRanking.rankedCandidates(from:context:)` | Uniform shuffle; the injectable test baseline, and the behavior favorite weighting degrades to when nothing is hearted. |
| `FavoriteWeightedPhotowallPhotoRanking.rankedCandidates(from:context:)` | The production default ranking — hearted photos drawn ~3× as often, via the seedable `WeightedPhotowallOrdering.weightedOrder(ids:favoriteIDs:favoriteWeight:using:)`. |
| `PhotowallPhotoSelector.init(defaults:historyKey:ranking:)` | Wires history persistence and ranking strategy (defaulting to the favorite-weighted ranking). |
| `selectPhotoIDs(from:count:context:)` | De-duplicates photos, prefers IDs not recently selected, stores the new history, and returns selected IDs. |
| `previousPhotoIDs()` | Reads prior photowall photo IDs from `UserDefaults`. |
| `LaunchPreparationService.init(photowallPhotoSelector:)` | Configures launch preparation and photowall selection. |
| `prepare(store:)` | Runs one launch preparation pass: guided-workout and cooking run reconciliation, data-export sweep, photowall seeds, companion thought, HealthKit backfill, status timing, and launch completion; then, in the background, the retired day-summary folder and past days' scores. |
| `buildPhotowallSeeds(store:)` | Builds four home photowall seeds from memories and selected mesh photos. |
| `backfillDayScores(for:)` | Saves the score of logged past days that have none, newest first, capped per run and gated to once per calendar day. No AI. |
| `generateCompanionThought(for:)` | Optional async companion thought path using FoundationModels when available. |
| `deterministicThought(for:)` | Selects companion thought text from derived signal values. |
| `isFoundationModelAvailable` | Delegates FoundationModels availability to food-selection availability. |
| `foundationModelsThought(for:)` | Builds and audits signal/memory context, prompts an on-device model, and returns a short observation. |

### `PendingNarrativeBuffer.swift`

| Function Or Type | What It Does |
| --- | --- |
| `PendingNarrativePayload` | Encodes HealthKit external ID, date key, and encrypted narrative field bytes for deferred sealing (v1), or — through `init(cycleRecordID:dayKey:cycleRecordJSON:)` — a whole cycle record's frozen JSON in the optional `cycleRecordJSON` (v2). The new field is optional, so v1 files decode and a v1 payload encodes byte-for-byte as before. |
| `append(_:)` | Loads encrypted buffer entries and appends one — or, at `capacity` (200), THROWS `PendingNarrativeBufferError.full` with nothing written and nothing dropped (it used to evict the oldest past a 50-entry cap with only an audit line). Period-data design 2026-09-30 §6.5, I21. |
| `drainAll()` | Loads all buffered payloads, purges the file, and returns entries for unlocked processing. |
| `purge()` | Deletes the pending buffer file. |
| `holdsUnopenableEntries()` | READ-ONLY: whether the file is non-empty while its key is definitively absent (no mint, migration or decrypt; an unreadable key throws). Feeds the "entries this iPhone can't open" card through `FernletLockService.pendingNarrativesAreUnopenable()`. Period-data design 2026-09-30 §4.9. |
| `loadEntries()` | Opens the ChaChaPoly buffer file with the buffer key and decodes payloads. Requires the `FNB2` marker since crypto-standardization Phase 3: a non-empty file without it is refused by name as `PendingNarrativeBufferError.legacyUnprefixedFormat` (audit-logged, never opened under no domain, and never deleted), and the Phase 2.4 migrator that converted such files went with the reader it converted through. |
| `saveEntries(_:)` | Encodes, encrypts, atomically writes, excludes from backup, and marks complete file protection. |
| `bufferKey()` | Reads the background-accessible buffer key with `KeychainItem.loadDistinguishingAbsence`: found → the key; unreadable → `PendingNarrativeBufferError.keyUnreadable(status:)` (never a mint); absent → the legacy migration, else a fresh key ONLY over an absent or empty file (a non-empty file with no key throws `.bufferUnopenable`). Period-data design 2026-09-30 §6.5. |
| `bufferFileIsAbsentOrEmpty()` | Whether the buffer file holds nothing; an unreadable size answers false (fail closed). |
| `migrateLegacyServicelessKeyIfPresent()` | Production scope only, on a v2 slot that read absent: moves the legacy v1 row into the scoped v2 slot via `KeychainItem.store(...)`. |
| `loadLegacyServicelessKey()` | Raw `SecItemCopyMatching` read of the service-less v1 key — the one keychain call `KeychainItem` cannot express; dies with the v1 migration. |
| `createAndStoreBufferKey()` | Creates a 256-bit buffer key and stores it after-first-unlock-this-device-only through `KeychainItem.store(...)`. |
