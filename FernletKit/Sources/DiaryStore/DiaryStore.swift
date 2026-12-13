import Foundation
import Observation
import FernletFoundation
import FernletDomainModel
import FernletScoring
import FernletPersistence
import FoodCatalog
import StoreCore

/// The portable diary slice carved out of the app's `FernletStore`. Owns the pure diary state
/// (the synced/snapshot value types) and the pure diary methods (scoring, meal/recipe/workout/
/// journal-field/settings/personal-care/load). Holds NO app-only collaborators — those live in
/// the app-side `FernletStore` facade, which owns a `DiaryStore` and forwards to it.
///
/// Injected closures decouple it from the facade so it depends on no app/sealed module:
/// - `scheduleSnapshotSave` replaces every former `snapshotSaveCoordinator.schedule()` call.
/// - `periodAdjustment` replaces the former `periodAdjustment(for:)` body that read the
///   facade-only `PeriodContextBridge`; the facade supplies a closure that applies the opt-in
///   gate. Default `{ _ in .none }` makes scoring byte-identical to period-unaware.
/// - `stressModifier` and `sealedJournalIDs` follow the same pattern (see their hook
///   properties), and ``isAdultVerified`` is the fail-closed intimacy gate the facade installs
///   separately via ``attachAdultVerification(_:)``.
///
/// Construction is two-phase because the facade can only build its real closures after this
/// store exists: `init` takes placeholders, then
/// ``rewireHooks(scheduleSnapshotSave:periodAdjustment:stressModifier:sealedJournalIDs:)``
/// swaps in the live ones (an assert makes a forgotten rewire trip loudly in debug).
///
/// Collaborators: reads and writes day rows, tier-two memories, and the full day history
/// through the injected `FernletRepository` (Core Data + iCloud or local JSON, per the user's
/// storage preference); keeps the injected `FoodCatalog`'s user-item index in sync with
/// ``foodItems``; builds saved-recipe meals via `SavedRecipeService`; and resolves
/// recipe-editor ingredients through `CustomIngredientUpsert`.
///
/// Invariants:
/// - Every mutation ends in a `scheduleSnapshotSave()` (directly or via the
///   `batchSnapshotPersistence` wrapper); actual persistence stays with the facade's debounced
///   coordinator, so this store never writes the snapshot itself.
/// - "Today" lives in memory (``day``, keyed by ``todayKey``); every other date round-trips
///   through the repository via ``mutateDay(date:_:)``, and every past-day write is stripped
///   through `SanitizedDay` so sealed journal text and every HealthKit-derived value can never
///   reach the (potentially iCloud-synced) blob or a synced row.
/// - HealthKit readings live on this device only: every day this store hands out (today included)
///   has the device-local HealthKit residue overlaid by
///   ``attachHealthKitResidueStore(_:)``'s store, and a past-day write records the edited day's
///   residue back into it BEFORE the strip — so the strip loses nothing on this device.
/// - ``foodItems`` never contains USDA catalog rows (filtered at init and on snapshot apply);
///   the bundled catalog is served read-only by `FoodCatalog`.
/// - ``isAdultVerified`` defaults to refusal — and is read-only, installed only through
///   ``attachAdultVerification(_:)`` — so a store built before the facade wires it keeps intimate
///   logging locked rather than open.
///
/// Concurrency: `@MainActor` + `@Observable` (the whole `DiaryStore` target compiles with
/// `defaultIsolation(MainActor.self)`). Observation tracking lives on this class — the facade
/// marks its own forwarding property `@ObservationIgnored` so views observe changes here.
///
/// Failure modes: empty date keys, mutating before `rewireHooks()`, and a failed past-day save
/// all trip `assert`s; in release those guards compile out, so a mis-wired store degrades to
/// dropped saves rather than crashing.
@MainActor
@Observable
public final class DiaryStore {
    /// The mutable in-memory record for "today" (the day keyed by ``todayKey``). Every other
    /// date round-trips through the repository via ``mutateDay(date:_:)``.
    public var day: FernletDay
    /// The synced settings aggregate (goal, visibility gates, workout profile, dismissals, …).
    ///
    /// Mutate through the setter methods below (or, app-side, through the facade's `settings`
    /// property, whose setter schedules the save) — a bare write to THIS property changes memory
    /// only, which is why `applyDiarySlice` can seed it without scheduling a save of what it just
    /// loaded.
    public var settings: FernletSettings
    /// Rolling newest-first window of recently logged meals (capped at 50 by
    /// ``appendMeal(_:date:)``) that powers quick re-logging.
    ///
    /// The `didSet` re-derives research §26 fix 1.9's history profile and mirrors it into
    /// ``foodCatalog``, so a food the user just logged ranks first the next time they search for it.
    /// Deliberately on the PROPERTY rather than in `appendMeal`: the same one line then covers the
    /// wipe (`resetDiary` sets `recentMeals = []`, publishing an empty profile so a wipe cannot leave
    /// the live catalog promoting deleted meals' foods) and a remote sync (`applyDiarySlice`), which
    /// three separate call-site writes would each have had to remember. `foodItems` above uses the
    /// same seam for the same reason. Nothing durable is written — see `FoodSearchHistory`.
    public var recentMeals: [Meal] {
        didSet { foodCatalog.setSearchHistory(FoodSearchHistory.from(recentMeals: recentMeals)) }
    }
    /// Journal entries carried over from earlier days. The facade owns sealing/unsealing of
    /// their text; this store only holds the rows.
    public var previousJournals: [JournalEntry]
    /// Long-lived companion memory notes, edited via ``updateMemory(_:category:text:)`` and
    /// ``deleteMemory(_:)``.
    public var memories: [MemoryNote]
    /// The user's fitness goals (capped at 12 by ``replaceGoals(_:)``).
    public var goals: [FitnessGoal]
    /// Workshop content (texture entries) behind the companion-personalization surface.
    public var workshop: WorkshopData
    /// User-created/imported food items — never USDA catalog rows, which are filtered out at
    /// init and on snapshot apply (the catalog serves them read-only). The `didSet` mirrors the
    /// list into ``foodCatalog`` so search sees user items immediately.
    ///
    /// Written only by this type's own methods, so that each writer is named as an act of the person's or as
    /// background work (household step 2d; `HouseholdActsOnlyWallTests`).
    public private(set) var foodItems: [FoodItem] {
        didSet {
            foodCatalog.setUserItems(foodItems)
            foodItemsChanged()
        }
    }
    /// Told after every change of ``foodItems``, whoever made it: what a household shows beside them is worked out again.
    /// It must write nothing here. Does nothing without a household. The app sets it.
    @ObservationIgnored public var foodItemsChanged: () -> Void = {}
    /// The licence attribution `meal` must carry wherever it is shown or exported (tracker §2.6,
    /// 2026-10-18), resolved against ``foodItems``: "Data from Open Food Facts (ODbL)" when a component
    /// was logged from an Open Food Facts import, or nil when no component's food carries an
    /// obligation. Several attributed sources join into one line. See `Meal.attributionLines`.
    public func dataAttribution(for meal: Meal) -> String? {
        let lines = meal.attributionLines { foodID in foodItems.first(where: { $0.id == foodID })?.source }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }
    /// The subset of ``foodItems`` that arrived through the web-nutrition import path
    /// (tagged `web-import`). Not a copy of a household food that only a recipe took (`FoodItem.isHouseholdCopy`): that
    /// one is no product the person saved.
    public var webImportedFoodItems: [FoodItem] {
        foodItems.filter { $0.tags.contains("web-import") && !$0.isHouseholdCopy }
    }
    /// Whether the web nutrition lookup may run. The settings model owns the fail-closed consent
    /// predicate so every caller sees the same result after a rejection or revocation.
    public var allowsWebNutritionLookup: Bool {
        settings.allowsWebNutritionLookup
    }
    /// The user's recipe book, newest-first; mutated only through the add/update/insert/delete
    /// recipe methods, each of which the app calls for an act of the person's or as background work.
    public private(set) var recipes: [RecipeDefinition]
    /// Which foods a recipe save must not rewrite when a row is typed under their name: those the person's other recipes
    /// in a household use (`CustomIngredientUpsert.recipeIngredients`). Asked with the recipe being edited, `nil` for a
    /// new one; none without a household. The app sets it.
    @ObservationIgnored public var foodsKeptApart: (UUID?) -> HouseholdSharedFoods = { _ in .none }
    /// The names of the recipes these ids mean in a household the person is in, for the lines of a recipe being saved
    /// (``RecipeIngredient/householdRecipeName``); none without a household. The app sets it.
    @ObservationIgnored public var householdRecipeNames: (Set<UUID>) -> [UUID: String] = { _ in [:] }

    /// `lines` with the name of each household recipe they use, and no other.
    private func namingHouseholdRecipes(_ lines: [RecipeIngredient]) -> [RecipeIngredient] {
        let names = householdRecipeNames(Set(lines.map(\.foodItemId)))
        guard !names.isEmpty else { return lines }
        return lines.map { line in
            var line = line
            line.householdRecipeName = names[line.foodItemId] ?? line.householdRecipeName
            return line
        }
    }

    /// The persisted per-day score history; ``dailyHealthScore(for:day:)`` prefers a stored
    /// row over recomputing. Its day summaries are this device's own: the persisted copy never
    /// carries them, and ``attachDaySummaryStore(_:)`` puts them back.
    public var dailyScores: [DailyHealthScore]
    /// The companion's current transient thought-bubble text. In-memory only — set without a
    /// save and cleared on relaunch.
    public var companionThought: String?

    /// The store's notion of "today". Pinned at construction, but ADVANCEABLE via `advanceCurrentDay`
    /// so a process that stays resident across local midnight can roll over in place instead of filing
    /// new logs under the launch day. `private(set)` keeps every external reader read-only (the mutation
    /// only happens through the guarded rollover seam); still `@ObservationIgnored` because the rollover
    /// reassigns `day` (which IS observed) in the same breath, so dependent views re-render off that.
    @ObservationIgnored public private(set) var todayKey: String
    /// The persistence backend (Core Data + iCloud or local JSON, per the user's storage
    /// preference). Past-day rows, tier-two memories, and the full day history live here.
    @ObservationIgnored public let repository: FernletRepository
    /// The bundled USDA + user-item food search service, kept in sync with ``foodItems``
    /// via that property's `didSet`.
    @ObservationIgnored public let foodCatalog: FoodCatalog
    /// Facade-supplied debounced snapshot-save closure (the former
    /// `snapshotSaveCoordinator.schedule()`). An init placeholder until `rewireHooks` runs.
    @ObservationIgnored private var scheduleSnapshotSaveHook: () -> Void
    /// Facade-supplied, pre-gated period scoring adjustment for a day key (the facade applies
    /// the period-aware-scoring opt-in). Returns `.none` until `rewireHooks` runs.
    @ObservationIgnored private var periodAdjustmentHook: (String) -> PeriodScoringAdjustment
    /// Facade-supplied, pre-gated stress scoring modifier for a day (the stress twin of
    /// `periodAdjustmentHook`). The facade applies the `stressAwarenessEnabled` opt-in and the
    /// today-only gate; the default `{ _ in 0 }` keeps scoring byte-identical to stress-unaware.
    @ObservationIgnored private var stressModifierHook: (String) -> Double = { _ in 0 }
    /// Facade-supplied nutrient gaps behind the micronutrient nudge for a day key, one entry per
    /// nutrient (the facade owns the derived signals they come from). The default `{ _ in [] }` is
    /// "no nudge", which is what every saved day scored with before 2026-12-01.
    @ObservationIgnored private var scoringNutrientGapsHook: (String) -> [NutrientGap] = { _ in [] }
    /// The two days before today as the exercise score's day call reads them
    /// (``exerciseDayCall(for:)``, DayExerciseReading.swift), kept so Home's live score does not go
    /// to the repository on every read. Only ever today's; dropped by
    /// ``invalidateExerciseDayCall()``, by a past-day edit and by the day rolling over. Today's own
    /// content is never cached: the call is worked out from the live day on each read.
    @ObservationIgnored var exerciseCallPriorDays: (dayKey: String, days: [(String, FernletDay)])?
    /// Facade-supplied set of journal-entry ids whose plaintext is sealed in the encrypted narrative
    /// store. Read by `mutatePastDay` to strip sealed text before a past-day write reaches the
    /// (potentially iCloud-synced) repository — the past-day analogue of `FernletSnapshot.forStorage`.
    /// Defaults to empty for the brief init→rewireHooks window (no past-day writes happen there).
    @ObservationIgnored private var sealedJournalIDsHook: () -> Set<UUID> = { [] }
    /// Set true by `rewireHooks` once the facade wires the real persistence/period/sealed closures over
    /// the `{ }`/`.none` init placeholders. `scheduleSnapshotSave()` asserts on it so a future
    /// constructor that copies the build-then-rewire pattern but forgets to rewire trips loudly in
    /// debug/test instead of silently dropping every save.
    @ObservationIgnored private var hooksRewired = false

    /// Invokes the facade-supplied snapshot-save hook. Replaces every former
    /// `snapshotSaveCoordinator.schedule()` call in the carved methods.
    func scheduleSnapshotSave() {
        assert(hooksRewired, "DiaryStore mutated before rewireHooks() — the persistence hook is still the init placeholder, so this save would be silently dropped. Call rewireHooks() right after construction.")
        scheduleSnapshotSaveHook()
    }

    /// Invokes the facade-supplied period-adjustment gate. Replaces the former inline
    /// `periodAdjustment(for:)` body that read the facade-only `PeriodContextBridge`.
    func periodAdjustment(_ dayKey: String) -> PeriodScoringAdjustment { periodAdjustmentHook(dayKey) }

    /// Invokes the facade-supplied stress-modifier gate (0 unless the opt-in is on and the
    /// facade has a stress context attached).
    func stressModifier(_ dayKey: String) -> Double { stressModifierHook(dayKey) }

    /// Invokes the facade-supplied nutrient-gaps hook (empty until the facade attaches it).
    func scoringNutrientGaps(_ dayKey: String) -> [NutrientGap] { scoringNutrientGapsHook(dayKey) }

    /// Installs the nutrient gaps the micronutrient nudge reads, so Home's live score and a saved
    /// day's score carry the same nudge (owner's pick 2026-12-01). Called once by the app-side
    /// facade during startup wiring; a store without it scores with no nudge.
    ///
    /// - Parameter gaps: The gaps to score a day key with, already one entry per nutrient
    ///   (`FernletScoring.dedupedNutrientGaps`). Re-evaluated on every read.
    public func attachScoringNutrientGaps(_ gaps: @escaping (String) -> [NutrientGap]) {
        scoringNutrientGapsHook = gaps
    }

    /// Re-points the injected hooks at the facade after the facade has constructed `self`.
    /// Needed because the closures must capture the facade weakly, but the facade can only build
    /// them after the DiaryStore (which it stores in a `let`) exists — avoiding an init-order cycle.
    public func rewireHooks(
        scheduleSnapshotSave: @escaping () -> Void,
        periodAdjustment: @escaping (String) -> PeriodScoringAdjustment,
        stressModifier: @escaping (String) -> Double = { _ in 0 },
        sealedJournalIDs: @escaping () -> Set<UUID>
    ) {
        self.scheduleSnapshotSaveHook = scheduleSnapshotSave
        self.periodAdjustmentHook = periodAdjustment
        self.stressModifierHook = stressModifier
        self.sealedJournalIDsHook = sealedJournalIDs
        self.hooksRewired = true
    }

    /// Builds the diary slice from a loaded snapshot.
    ///
    /// USDA-sourced rows are filtered out of `snapshot.foodItems` (the bundled catalog serves
    /// them read-only) and the surviving user items are pushed into `foodCatalog` for search.
    /// When the facade can only build its real closures after this store exists, pass
    /// placeholders and call
    /// ``rewireHooks(scheduleSnapshotSave:periodAdjustment:stressModifier:sealedJournalIDs:)``
    /// immediately afterward.
    ///
    /// - Parameters:
    ///   - snapshot: The loaded aggregate whose diary fields seed the store.
    ///   - todayKey: The local day key to treat as "today" (advanced later only via
    ///     ``advanceCurrentDay(to:)``).
    ///   - repository: The persistence backend for past-day rows and tier-two memories.
    ///   - foodCatalog: The food search service kept in sync with ``foodItems``.
    ///   - scheduleSnapshotSave: Debounced-save hook (normally the facade's snapshot coordinator).
    ///   - periodAdjustment: Pre-gated period scoring modifier for a day key; the `.none`
    ///     default keeps scoring byte-identical to period-unaware.
    public init(
        snapshot: FernletSnapshot,
        todayKey: String,
        repository: FernletRepository,
        foodCatalog: FoodCatalog,
        scheduleSnapshotSave: @escaping () -> Void,
        periodAdjustment: @escaping (String) -> PeriodScoringAdjustment = { _ in .none }
    ) {
        self.todayKey = todayKey
        self.repository = repository
        self.foodCatalog = foodCatalog
        self.scheduleSnapshotSaveHook = scheduleSnapshotSave
        self.periodAdjustmentHook = periodAdjustment
        self.day = snapshot.day
        self.settings = snapshot.settings
        self.recentMeals = snapshot.recentMeals
        self.previousJournals = snapshot.previousJournals
        self.memories = snapshot.memories
        self.goals = snapshot.goals
        self.workshop = snapshot.workshop
        self.foodItems = snapshot.foodItems.filter { !$0.source.isBundledReference }
        self.recipes = snapshot.recipes
        self.dailyScores = Self.boundedDailyScores(snapshot.dailyScores)
        self.companionThought = nil
        foodCatalog.setUserItems(foodItems)
        // A `didSet` does not fire for the assignment in an initializer, so both mirrors are published
        // by hand here — otherwise the first search of a launched session would rank cold and only
        // warm up after the first meal write of the session (fix 1.9).
        foodCatalog.setSearchHistory(FoodSearchHistory.from(recentMeals: recentMeals))
    }

    // MARK: - Scoring
    //
    // NOTE (deviation): the live `score` getter + `companionState` STAY IN THE FACADE. They read
    // `derivedSignals`, which is owned by the facade-side (snapshot-wired) `DerivedSignalsService`;
    // moving them here would require a cached seam that risks observation staleness. The pure
    // per-day scoring (`scoreBreakdown`/`score(for:)`/`dailyHealthScore`) lives here. Since
    // 2026-12-01 the facade's `score` is `scoreBreakdown(for: day, journals:)` too: one builder
    // (`scoringInputs(for:journals:)`, DayScoringInputs.swift) feeds Home and the saved day. The
    // one thing it needs from the derived signals, the nutrient gaps, arrives through the
    // `attachScoringNutrientGaps` hook, read on every call, so nothing is cached here.

    /// Today's protein/carbs/fat, summed over ``day``'s meals.
    public var macroTotals: MacroTotals {
        day.meals.reduce(into: MacroTotals()) { partial, meal in
            partial.add(meal.macros)
        }
    }

    /// Today's micronutrients, summed over ``day``'s meal snapshots.
    public var micronutrientTotals: Micronutrients {
        day.meals.reduce(into: Micronutrients()) { partial, meal in
            partial.add(meal.micronutrientSnapshot)
        }
    }

    /// The daily nutrition targets derived from the current settings and ``effectiveUserProfile`` —
    /// this device's HealthKit body-profile import included — via `NutritionTargetCalculator`.
    public var nutritionTargets: NutritionTargets {
        NutritionTargetCalculator.targets(for: effectiveSettings)
    }

    /// `settings` with ``effectiveUserProfile`` in place of the typed profile — what every
    /// computation from the user's body reads (the targets, and the settings-based target editor).
    /// Never persisted: `settings` itself keeps only what the user typed.
    public var effectiveSettings: FernletSettings {
        var effective = settings
        effective.userProfile = effectiveUserProfile
        return effective
    }

    /// Computes the full per-component score breakdown for a day: ``scoringInputs(for:journals:)``
    /// scored by `FernletScoring.computeBreakdown`. Home's live score, every saved day's score and
    /// the background recompute behind the widget all come through here, so they read the same
    /// inputs (owner's pick 2026-12-01): the day's logs, the settings-derived goal weights, the
    /// micronutrient gaps, the sleep reading, and the pre-gated period/stress modifiers from the
    /// facade hooks.
    ///
    /// - Parameters:
    ///   - targetDay: The day to score.
    ///   - journals: The journal entries to score in place of `targetDay.journals` (the facade's
    ///     decoy seam for today); nil reads the day's own.
    public func scoreBreakdown(for targetDay: FernletDay, journals: [JournalEntry]? = nil) -> ScoreBreakdown {
        scoringInputs(for: targetDay, journals: journals).breakdown()
    }

    /// The overall wellbeing score for a day (the `overall` component of
    /// ``scoreBreakdown(for:journals:)``).
    public func score(for targetDay: FernletDay) -> Double {
        scoreBreakdown(for: targetDay).overall
    }

    /// The `DailyHealthScore` for `dateKey`: the stored row from ``dailyScores`` when one is
    /// cached, else a freshly computed one (score, companion state, weights, period-phase
    /// label, health context) that is NOT stored — callers decide whether it enters the history.
    public func dailyHealthScore(for dateKey: String, day targetDay: FernletDay) -> DailyHealthScore {
        assert(!dateKey.isEmpty, "date key required")
        if let stored = dailyScores.first(where: { $0.dateKey == dateKey }) {
            return stored
        }
        return freshDailyHealthScore(for: dateKey, day: targetDay)
    }

    /// A `DailyHealthScore` for `dateKey` worked out from `targetDay` as it is now — score, companion
    /// state, weights, period-phase label, health context and the current formula number — with no
    /// day summary. Not stored.
    ///
    /// - Parameters:
    ///   - dateKey: The day's key.
    ///   - targetDay: The day's content.
    /// - Returns: The row.
    func freshDailyHealthScore(for dateKey: String, day targetDay: FernletDay) -> DailyHealthScore {
        assert(!dateKey.isEmpty, "date key required")
        let sick = isSick(on: targetDay.date)
        let breakdown = scoreBreakdown(for: targetDay)
        return DailyHealthScore(
            dateKey: dateKey,
            score: breakdown.overall,
            companionState: FernletScoring.state(for: breakdown.overall, isSick: sick),
            daySummaryText: nil,
            computedAt: Date(),
            componentScores: breakdown.components,
            weightVector: breakdown.appliedWeights,
            sicknessOverride: sick,
            periodPhase: periodAdjustment(targetDay.date).phase.persistedLabel,
            healthActivityContext: targetDay.healthContext?.activity,
            healthBodyContext: targetDay.healthContext?.body,
            formulaVersion: FernletScoring.formulaVersion
        )
    }

    // MARK: - Personal care

    /// The personal-care task list from settings, normalized via `PersonalCareTask.normalized`.
    public var personalCareTasks: [PersonalCareTask] {
        PersonalCareTask.normalized(settings.personalCareTasks)
    }

    /// Completed/total personal-care task counts for `targetDay` (today when nil).
    public func personalCareProgress(for targetDay: FernletDay? = nil) -> (completed: Int, total: Int) {
        let activeDay = targetDay ?? day
        let tasks = personalCareTasks
        let completed = tasks.filter { isPersonalCareTaskCompleted($0, in: activeDay) }.count
        return (completed, tasks.count)
    }

    /// Whether `task` is done in `targetDay` (today when nil): checked off by id, or — for
    /// default tasks — present in the day's legacy `hygiene` set.
    public func isPersonalCareTaskCompleted(_ task: PersonalCareTask, in targetDay: FernletDay? = nil) -> Bool {
        let activeDay = targetDay ?? day
        if activeDay.completedPersonalCareTaskIDs.contains(task.id) { return true }
        // Two devices' taps can reach the target together before either has written the plain id.
        if task.isCounter, activeDay.careTapCount(of: task) >= task.targetCount { return true }
        if let item = task.defaultHygieneItem {
            return activeDay.hygiene.contains(item)
        }
        return false
    }

    /// How many times `task` was done in `targetDay` (today when nil): the counter's taps
    /// (``FernletDay/careTapCount(of:)``, one one-of-a-kind mark per tap), or 0 / 1 for a toggle.
    public func personalCareCount(_ task: PersonalCareTask, in targetDay: FernletDay? = nil) -> Int {
        let activeDay = targetDay ?? day
        guard task.isCounter else { return isPersonalCareTaskCompleted(task, in: activeDay) ? 1 : 0 }
        return activeDay.careTapCount(of: task)
    }

    // MARK: - Day summary / companion thought

    /// The most characters a stored day summary keeps (R3) — applied by ``storeDaySummary(_:for:)``
    /// and by the device-local summary store on write and on read.
    public static let maxDaySummaryCharacters = 300

    /// Caches a generated day summary (trimmed, capped at ``maxDaySummaryCharacters``) on the day's
    /// score row, minting the row first if the day has no stored score yet, and records it in this
    /// device's day-summary store — the persisted score history never carries it (2026-10-15). Empty
    /// text is ignored.
    public func storeDaySummary(_ text: String, for dateKey: String) {
        assert(!dateKey.isEmpty, "date key required")
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxDaySummaryCharacters))
        guard !trimmed.isEmpty else { return }
        batchSnapshotPersistence {
            if let index = dailyScores.firstIndex(where: { $0.dateKey == dateKey }) {
                dailyScores[index].daySummaryText = trimmed
            } else {
                let targetDay = loadDay(for: dateKey)
                var healthScore = dailyHealthScore(for: dateKey, day: targetDay)
                healthScore.daySummaryText = trimmed
                dailyScores.append(healthScore)
                dailyScores = Self.boundedDailyScores(dailyScores)   // R3: bounded growth
            }
        }
        recordDeviceDaySummary(trimmed, for: dateKey)
    }

    /// Clears the cached day summary for `dateKey` — on the score row and in this device's
    /// day-summary store — so it regenerates after the day's content changes (called by every
    /// meal/workout append and removal).
    ///
    /// The stored row's score and companion state are worked out again from the day as it is now
    /// (state map `companion-state-band#2`, owner's pick 2026-12-01): a row is minted once, by the launch
    /// backfill, so without this an Edit day change to a past day's meals or workouts kept the old score
    /// in Journal, the data export and the Coach export forever. Same computation as the mint
    /// (`freshDailyHealthScore(for:day:)`); the row keeps its id.
    public func invalidateDaySummary(for dateKey: String) {
        assert(!dateKey.isEmpty, "date key required")
        recordDeviceDaySummary(nil, for: dateKey)
        guard let index = dailyScores.firstIndex(where: { $0.dateKey == dateKey }) else { return }
        var rescored = freshDailyHealthScore(for: dateKey, day: loadDay(for: dateKey))
        rescored.id = dailyScores[index].id
        dailyScores[index] = rescored
        scheduleSnapshotSave()
    }

    /// Sets the transient companion thought (trimmed; empty text ignored). Never persisted.
    public func storeCompanionThought(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        companionThought = trimmed
    }

    /// Human-readable description of where diary data is stored, from the active repository.
    public var storageLocation: String {
        repository.storageDescription()
    }

    /// Fail-closed adult gate, injected because the determination behind it is a device-local Apple
    /// Account signal that deliberately never rides the synced settings blob (see `AgeAssuranceRecord`).
    /// Same contract as `IntimacyLogStore.isVisible`: the default REFUSES, so a store built before the
    /// facade wires it is locked rather than open.
    ///
    /// This used to read `settings.userProfile.age >= 18`, which was self-attested and defaulted to 30 —
    /// a minor unlocked intimacy tracking by leaving the onboarding stepper alone. That profile age still
    /// exists and still feeds the nutrition targets; it just no longer gates anything.
    ///
    /// R6: the closure itself is `private` — a gate any holder of the store could reassign is not a
    /// gate. It is installed once through ``attachAdultVerification(_:)`` and read through
    /// ``isAdultVerified``.
    @ObservationIgnored private var adultVerificationGate: () -> Bool = { false }

    /// Read-only view of the fail-closed adult gate. Evaluates the injected closure on every read, so
    /// a verdict that changes mid-session takes effect on the very next call.
    public var isAdultVerified: Bool {
        adultVerificationGate()
    }

    /// Installs the adult-verification gate. Called once by the app-side facade during startup
    /// wiring, before any surface consults ``isIntimateLoggingAllowed``; until then the gate refuses.
    ///
    /// - Parameter gate: The device-local verdict, re-evaluated on every read.
    public func attachAdultVerification(_ gate: @escaping () -> Bool) {
        adultVerificationGate = gate
    }

    // MARK: - Device-local HealthKit residue

    /// This device's HealthKit residue cache (never synced). Nil until the facade attaches it; a
    /// store without one still strips every HealthKit value from its writes, it just cannot give
    /// them back on read.
    @ObservationIgnored private var healthKitResidueStore: (any DeviceHealthResidueStoring)?

    /// Installs the device-local HealthKit residue cache and overlays it onto the in-memory
    /// ``day`` at once (the day was loaded from a row, which never carries HealthKit values).
    /// Called once by the app-side facade during startup wiring, before any read.
    ///
    /// - Parameter store: The cache every day this store hands out is overlaid from, and every
    ///   past-day write records its residue into.
    public func attachHealthKitResidueStore(_ store: any DeviceHealthResidueStoring) {
        healthKitResidueStore = store
        day = withDeviceHealthKitValues(day)
        healthImportedBodyProfile = store.importedBodyProfile
    }

    /// The body-profile fields THIS device imported from HealthKit — device-local, never written to
    /// `settings` (which syncs; owner decision 2026-09-23: "Healthkit information shouldn't be stored
    /// in iCloud"). Observable, so every derived read — the targets, the profile screen, the
    /// period-visibility default — re-renders when an import lands. Loaded from the residue cache on
    /// attach; ``resetDiary()`` drops it (the wipe empties the cache it came from).
    public private(set) var healthImportedBodyProfile: DeviceHealthBodyProfile?

    /// The body profile in effect on THIS device: the one the user typed (in `settings`, synced) with
    /// this device's HealthKit import laid over it. Read this — never `settings.userProfile` — for
    /// anything computed from the user's body.
    public var effectiveUserProfile: UserNutritionProfile {
        healthImportedBodyProfile?.applied(to: settings.userProfile) ?? settings.userProfile
    }

    /// Records this device's HealthKit body-profile import in the device-local cache — never in
    /// `settings` — and publishes it. The import applies for this session either way.
    ///
    /// - Returns: `false` when no cache is attached or it refused the write (the import then lasts
    ///   until relaunch, and the next launch's auto-import records it again).
    public func recordHealthImportedBodyProfile(_ profile: DeviceHealthBodyProfile?) -> Bool {
        let normalized = (profile?.isEmpty ?? true) ? nil : profile
        if healthImportedBodyProfile != normalized {
            healthImportedBodyProfile = normalized
        }
        guard let store = healthKitResidueStore else { return false }
        return store.recordImportedBodyProfile(normalized)
    }

    /// Re-reads this device's HealthKit body-profile import from the cache — after the HealthKit
    /// opt-out emptied it, so this session stops laying Health's values over the typed profile at
    /// once instead of at the next launch.
    public func reloadHealthImportedBodyProfile() {
        healthImportedBodyProfile = healthKitResidueStore?.importedBodyProfile
    }

    /// Writes the level Apple Health's readings gave an imported workout onto its row on `dateKey`
    /// (`Workout.applyHealthLevel`). Device-local by construction: an import row exists only in this
    /// device's HealthKit residue, so today it changes the in-memory day (the facade then captures
    /// today's residue, and the snapshot save strips the row as always), and a past day changes the
    /// residue cache alone, with no write to the synced day row at all.
    ///
    /// - Returns: Whether a row changed. False when no import with that Health sample id is on the
    ///   day, when the level is already the one given, or when the cache could not be written.
    public func setImportedWorkoutLevel(
        _ measured: MeasuredHealthWorkoutLevel?, healthKitUUID: UUID, dateKey: String, keepingEffortLevel: Bool
    ) -> Bool {
        guard !dateKey.isEmpty else { return false }
        if dateKey == todayKey {
            guard let index = day.workouts.firstIndex(where: { $0.healthKitUUID == healthKitUUID }),
                  day.workouts[index].applyHealthLevel(measured, keepingEffortLevel: keepingEffortLevel) else { return false }
            scheduleSnapshotSave()
            return true
        }
        guard let store = healthKitResidueStore, let residue = store.residue(for: dateKey) else { return false }
        var workouts = residue.importedWorkouts
        guard let index = workouts.firstIndex(where: { $0.healthKitUUID == healthKitUUID }),
              workouts[index].applyHealthLevel(measured, keepingEffortLevel: keepingEffortLevel) else { return false }
        guard store.record(DeviceHealthResidue(context: residue.context, importedWorkouts: workouts), for: dateKey) else {
            PersistenceFailureAudit.record("diary.healthKitResidue.recordFailed")
            return false
        }
        // A past day's sessions feed what today called for (the exercise score's day call).
        exerciseCallPriorDays = nil
        return true
    }

    /// `day` with this device's HealthKit residue for its date put back (identity with no cache).
    private func withDeviceHealthKitValues(_ day: FernletDay) -> FernletDay {
        guard let store = healthKitResidueStore else { return day }
        return day.overlayingHealthKitResidue(store.residue(for: day.date))
    }

    // MARK: - Device-local day summaries

    /// This device's day-summary store (never synced; owner decision 2026-10-15). Nil until the
    /// facade attaches it; a store without one still strips every summary from its writes
    /// (`FernletSnapshot.storedDailyScores`), it just cannot give them back after a reload.
    @ObservationIgnored private var daySummaryStore: (any DeviceDaySummaryStoring)?

    /// Installs the device-local day-summary store and overlays it onto ``dailyScores`` at once (the
    /// rows came from a persisted score history, which no longer carries summaries). Called once by
    /// the app-side facade during startup wiring, before any read.
    ///
    /// The first attach on a device keeps the summaries a build before 2026-10-15 left in the loaded
    /// rows (once, through the store's capture marker). A loaded row that still carries a summary
    /// schedules a save, so the persisted copy — the iCloud-mirrored blob included — is rewritten
    /// without it.
    ///
    /// - Parameter store: The store every installed score history is overlaid from, and every
    ///   stored or invalidated summary is recorded into.
    public func attachDaySummaryStore(_ store: any DeviceDaySummaryStoring) {
        daySummaryStore = store
        let carried = Self.daySummaries(in: dailyScores)
        if !store.legacySummariesCaptured {
            Self.captureLegacyDaySummaries(carried, into: store)
        }
        dailyScores = withDeviceDaySummaries(dailyScores, fallback: carried)
        if !carried.isEmpty { scheduleSnapshotSave() }
    }

    /// The one-time capture: records each carried summary the store does not hold yet, then marks the
    /// capture done — only when the store read and every write landed, so a locked device retries on
    /// the next launch. Audited on failure.
    private static func captureLegacyDaySummaries(_ carried: [String: String], into store: any DeviceDaySummaryStoring) {
        guard let held = store.allSummaries() else {
            PersistenceFailureAudit.record("diary.daySummary.legacyCaptureUnreadable")
            return
        }
        var everyWriteLanded = true
        // R2: bounded by the carried rows (at most `maxDailyScoreDays`).
        for (dateKey, summary) in carried where held[dateKey] == nil {
            if !store.record(summary, for: dateKey) { everyWriteLanded = false }
        }
        guard everyWriteLanded, store.markLegacySummariesCaptured() else {
            PersistenceFailureAudit.record("diary.daySummary.legacyCaptureFailed")
            return
        }
    }

    /// `scores` with this device's day summaries put back: the store's when one is attached and it
    /// reads, else `fallback` (what this session already holds) — so a locked device keeps showing
    /// what it showed rather than blanking it.
    private func withDeviceDaySummaries(_ scores: [DailyHealthScore], fallback: [String: String]) -> [DailyHealthScore] {
        let summaries = daySummaryStore?.allSummaries() ?? fallback
        return scores.map { score in
            guard score.daySummaryText != summaries[score.dateKey] else { return score }
            var overlaid = score
            overlaid.daySummaryText = summaries[score.dateKey]
            return overlaid
        }
    }

    /// The non-empty summaries `scores` carry, keyed by day (the first row wins a duplicated key).
    static func daySummaries(in scores: [DailyHealthScore]) -> [String: String] {
        var summaries: [String: String] = [:]
        // R2: bounded by the score rows (at most `maxDailyScoreDays`).
        for score in scores {
            guard let text = score.daySummaryText, !text.isEmpty, summaries[score.dateKey] == nil else { continue }
            summaries[score.dateKey] = text
        }
        return summaries
    }

    /// Records `summary` (nil removes it) in this device's store. A failed write is audited; nothing
    /// leaks either way, the cost is the summary missing (or a stale one returning) after a relaunch
    /// until the backfill writes the day's again.
    private func recordDeviceDaySummary(_ summary: String?, for dateKey: String) {
        guard let store = daySummaryStore else { return }
        guard store.record(summary, for: dateKey) else {
            PersistenceFailureAudit.record("diary.daySummary.recordFailed")
            return
        }
    }

    /// Whether intimate-activity logging is available — a direct read of the fail-closed
    /// ``isAdultVerified`` gate.
    public var isIntimateLoggingAllowed: Bool {
        isAdultVerified
    }

    // MARK: - Settings toggles

    /// Persists the goal chosen from the Settings/onboarding preset cards. Mirrors the other setters:
    /// set the keypath then schedule the debounced snapshot save — a bare `settings.selectedGoal =`
    /// binding mutated memory but never scheduled a save, so the choice reverted on the next launch.
    public func setSelectedGoal(_ goal: GoalType) {
        settings.selectedGoal = goal
        scheduleSnapshotSave()
    }

    /// Persists the Weight Management deficit chosen on the Nutrition targets card, in whole percent.
    /// `FernletSettings.setWeightManagementDeficitPercent(_:)` normalizes it into the 0–20% range and
    /// 5% step and stores the default as `nil`; the save is scheduled like every other setter's.
    public func setWeightManagementDeficitPercent(_ percent: Int) {
        settings.setWeightManagementDeficitPercent(percent)
        scheduleSnapshotSave()
    }

    /// Persists the "hide cycle predictions" display toggle.
    public func setHidePredictions(_ hidePredictions: Bool) {
        settings.hidePredictions = hidePredictions
        scheduleSnapshotSave()
    }

    /// Persists the "hide fertile window" display toggle.
    public func setHideFertileWindow(_ hideFertileWindow: Bool) {
        settings.hideFertileWindow = hideFertileWindow
        scheduleSnapshotSave()
    }

    /// Persists the opt-in that lets period context adjust daily scoring.
    public func setPeriodAwareScoringEnabled(_ enabled: Bool) {
        settings.periodAwareScoringEnabled = enabled
        scheduleSnapshotSave()
    }

    /// Sets the hard cycle-visibility gate. Always writes an explicit value: once the user has made a
    /// choice it must outrank `sex`, including when they choose the same value `sex` would have
    /// derived (otherwise a later HealthKit sex auto-import would silently overturn them).
    public func setPeriodTrackingVisible(_ visible: Bool) {
        settings.periodTrackingVisible = visible
        // An explicit choice IS a real visibility determination — stamp the migration marker (minted
        // only at real determinations, see its declaration) so the saved blob is one other devices
        // may trust rather than treat as undetermined.
        settings.didMigratePeriodVisibility = true
        // The caller is responsible for scrubbing resident cycle state — see
        // `FernletStore.setPeriodTrackingVisible`. This layer cannot reach the period store.
        scheduleSnapshotSave()
    }

    /// Sets the hard intimacy-visibility gate. Like ``setPeriodTrackingVisible(_:)``, an
    /// explicit user choice must outrank derivation, so it stamps the migration marker.
    public func setIntimacyTrackingVisible(_ visible: Bool) {
        settings.intimacyTrackingVisible = visible
        // Same contract as `setPeriodTrackingVisible`: an explicit choice stamps the marker.
        settings.didMigratePeriodVisibility = true
        scheduleSnapshotSave()
    }

    /// Nils the health-context dimensions the user has hidden. Necessary because
    /// `HealthDailyContext.merge` coalesces with `other.x ?? x`: simply not fetching a dimension
    /// FREEZES its last value rather than clearing it, so a day that recorded cycle data before the
    /// user hid the feature would keep serving it indefinitely.
    public func scrubHiddenHealthContext(periodVisible: Bool, intimacyVisible: Bool) {
        guard var context = day.healthContext else { return }
        var changed = false
        if !periodVisible, context.cycle != nil {
            context.cycle = nil
            changed = true
        }
        if !intimacyVisible, context.intimate != nil {
            context.intimate = nil
            changed = true
        }
        guard changed else { return }
        day.healthContext = context
        scheduleSnapshotSave()
    }

    /// Persists the opt-in that lets stress context adjust daily scoring.
    public func setStressAwarenessEnabled(_ enabled: Bool) {
        settings.stressAwarenessEnabled = enabled
        scheduleSnapshotSave()
    }

    /// Records that the one-time period-context primer was shown (saves only on the first call).
    public func markPeriodContextPrimerSeen() {
        guard !settings.periodContextPrimerSeen else { return }
        settings.periodContextPrimerSeen = true
        scheduleSnapshotSave()
    }

    /// Persists the companion's chosen appearance.
    public func setCompanionAppearance(_ appearance: CompanionAppearance) {
        settings.companionAppearance = appearance
        scheduleSnapshotSave()
    }

    /// Persists the companion's name.
    public func setCompanionName(_ name: String) {
        settings.companionName = name
        scheduleSnapshotSave()
    }

    // MARK: - Custom items: equip state + designer identity
    // The items themselves live in `CustomItemService` (their own per-row store). Only the equipped-slot
    // map and the device's anonymous designer id are settings-sized render/identity state kept here.

    /// Equips `id` in `slot` (replacing whatever was there).
    public func equipCustomItem(id: UUID, slot: ItemSlot) {
        settings.equippedItemIDsBySlot[slot.rawValue] = id
        settings.lastWornAtByItemID[id.uuidString] = Date()
        scheduleSnapshotSave()
    }

    /// Records that a closet piece without an item row (a starter piece, keyed `"starter.<name>"`) was just
    /// put on, for the Wardrobe's "Worn lately" sort. Items are stamped by ``equipCustomItem(id:slot:)``.
    public func recordWorn(key: String, at date: Date = Date()) {
        settings.lastWornAtByItemID[key] = date
        scheduleSnapshotSave()
    }

    /// Removes whatever is equipped in `slot`.
    public func unequipSlot(_ slot: ItemSlot) {
        settings.equippedItemIDsBySlot.removeValue(forKey: slot.rawValue)
        scheduleSnapshotSave()
    }

    /// Clears `itemID` from every slot it was equipped in (called after the item is deleted from its store).
    public func clearEquipReferences(forItemID itemID: UUID) {
        let before = settings.equippedItemIDsBySlot
        settings.equippedItemIDsBySlot = before.filter { $0.value != itemID }
        let hadWornDate = settings.lastWornAtByItemID.removeValue(forKey: itemID.uuidString) != nil
        if settings.equippedItemIDsBySlot.count != before.count || hadWornDate {
            scheduleSnapshotSave()
        }
    }

    /// This device's anonymous, stable designer id. Pure read — safe to call during SwiftUI rendering.
    /// `ensureLocalDesignerID()` is invoked once at store construction so the stored value is non-nil by
    /// the time any view reads it; the `??` is only a defensive fallback and never mutates state.
    public var localDesignerID: UUID {
        settings.localDesignerID ?? ensureLocalDesignerID()
    }

    /// Generates and persists the device's designer id if it doesn't exist yet, and records it in the
    /// `ownedDesignerIDs` set that `isSelfDesigned` consults. Call once at store startup — NOT from a view
    /// body — so the lazy mint never runs mid-render.
    @discardableResult
    public func ensureLocalDesignerID() -> UUID {
        let id = settings.localDesignerID ?? UUID()
        var changed = false
        if settings.localDesignerID == nil {
            settings.localDesignerID = id
            changed = true
        }
        if settings.ownedDesignerIDs.insert(id).inserted {
            changed = true
        }
        if changed { scheduleSnapshotSave() }
        return id
    }

    /// Records the display name learned for a designer id (from an in-person connection). Empty names clear.
    public func setKnownDesignerName(id: UUID, name: String) {
        // Sanitize the (untrusted, peer-supplied) name before it enters the synced settings blob: drop
        // control / zero-width / bidi-override scalars, collapse whitespace, and cap length — the same wire
        // boundary the item name goes through. Without this a hostile peer could poison the id→name map with
        // a multi-kilobyte or control-character string that then syncs across the user's own devices.
        let sanitized = ItemNameModeration.sanitizedName(name)
        let key = id.uuidString
        if sanitized.isEmpty {
            settings.knownDesignerNames.removeValue(forKey: key)
        } else {
            // Bound the map's CARDINALITY, not just each name's length. This map is fed by browsing (no
            // purchase required), so a hostile peer cycling disconnect/reconnect with a fresh random
            // designerID each time would otherwise add one permanent entry per cycle, growing the synced
            // settings blob without bound toward CloudKit's ~1 MB per-record limit (after which snapshot
            // saves start failing). Cap at 256 — far more than any realistic number of real friends — and
            // when a NEW id would exceed it, evict one existing entry so the map stays bounded. Updating an
            // EXISTING id's name never grows the map, so it never evicts. `SettingsModel` carries no recency
            // for these entries (plain [String: String]), so eviction is deterministic-but-arbitrary: drop
            // the lexicographically-smallest key. That is stable (never process-order-dependent), never
            // throws, and stays Codable/merge-safe (still a plain dictionary).
            let isNew = settings.knownDesignerNames[key] == nil
            if isNew, settings.knownDesignerNames.count >= Self.maxKnownDesignerNames,
               let evictKey = settings.knownDesignerNames.keys.min() {
                settings.knownDesignerNames.removeValue(forKey: evictKey)
            }
            settings.knownDesignerNames[key] = sanitized
        }
        scheduleSnapshotSave()
    }

    /// Upper bound on learned peer designer names kept in the synced settings blob. 256 is far above any
    /// realistic friend count while keeping the id→name map a tiny fraction of CloudKit's ~1 MB record
    /// budget, so a hostile peer cannot grow the synced aggregate without bound. See `setKnownDesignerName`.
    public static let maxKnownDesignerNames = 256

    /// Upper bound on the per-day score rows kept in ``dailyScores`` (R3: bounded growth).
    ///
    /// Every row carries a component-score dictionary, a weight vector and the day's activity/body
    /// context, and the whole array rides the SINGLE aggregate blob record — the same ~1 MB CloudKit
    /// per-record wall ``maxKnownDesignerNames`` exists to stay under. Matched to the rolling window
    /// the derived tables use (`FernletLimits.derivedLogWindowDays`), restated here because
    /// `DiaryStore` deliberately does not depend on `LocalPersistence`.
    public static let maxDailyScoreDays = 370

    /// Newest-first trim of a day-score history to ``maxDailyScoreDays`` — applied wherever the
    /// array is installed (launch, sync apply) or appended to, so no path can reinstate an
    /// unbounded array.
    static func boundedDailyScores(_ scores: [DailyHealthScore]) -> [DailyHealthScore] {
        guard scores.count > maxDailyScoreDays else { return scores }
        return Array(scores.sorted { $0.dateKey > $1.dateKey }.prefix(maxDailyScoreDays))
    }

    /// Upper bound on the day keys retained by the per-day settings maps (`sickDays`,
    /// `intentDismissedDays`), which live in the synced settings blob and are only ever read for
    /// recent days. Same window as ``maxDailyScoreDays``.
    static let maxTrackedDayKeys = 370

    /// Upper bound on distinct exercise NAMES tracked in `settings.workoutProgression`. Names are
    /// free text from the workout editor, so the map's cardinality is user-input driven; without a
    /// cap a name typed once is retained forever in the synced settings blob.
    public static let maxTrackedExerciseNames = 512

    /// Records the calendar day the user last changed their shop's listed set (drives the gentle
    /// once-per-day re-publish note). Stored in the synced settings blob, so it's shared across the user's
    /// own devices.
    public func setShopLastPublishedDay(_ dayKey: String) {
        settings.shopLastPublishedDayKey = dayKey
        scheduleSnapshotSave()
    }

    /// Day keys that carry any logged content — the active days that the coin ledger credits. Computed
    /// over the full day history (`loadDays()`), so it is the reconcile input, not a per-render read.
    public func activeDayKeys() -> Set<String> {
        Set(loadDays().compactMap { $0.value.hasLoggedContent ? $0.key : nil })
    }

    /// Persists the (trimmed) display name advertised to nearby peers on the proximity mesh.
    public func setProximityDisplayName(_ name: String) {
        settings.proximityDisplayName = name.trimmingCharacters(in: .whitespaces)
        scheduleSnapshotSave()
    }

    /// Persists the developer toggle that reveals the proximity debug tools.
    public func setShowProximityDebugTools(_ value: Bool) {
        settings.showProximityDebugTools = value
        scheduleSnapshotSave()
    }

    /// Persists the home-screen widget arrangement, normalized via `HomeWidget.normalized`.
    public func setHomeWidgets(_ widgets: [HomeWidget]) {
        settings.homeWidgets = HomeWidget.normalized(widgets)
        scheduleSnapshotSave()
    }

    /// Persists the quick-log shortcut list, normalized via `FernletShortcut.normalizedQuickLog`.
    public func setQuickLogItems(_ items: [FernletShortcut]) {
        settings.quickLogItems = FernletShortcut.normalizedQuickLog(items)
        scheduleSnapshotSave()
    }

    // MARK: - Meals (pure)

    /// Pure meal append: mutates the day, invalidates the cached day summary, and tracks the recent
    /// meals window. The facade's public `addMeal`/`commitResolution`/`logSavedRecipe`/web-import
    /// log call this AFTER any coordinator enrichment.
    public func appendMeal(_ meal: Meal, date: String) {
        assert(!date.isEmpty, "meal date required")
        batchSnapshotPersistence {
            noteDayWrite(mutateDay(date: date) { $0.meals.append(meal) }, operation: "appendMeal", date: date)
            invalidateDaySummary(for: date)
            recentMeals.insert(meal, at: 0)
            recentMeals = Array(recentMeals.prefix(50))
        }
    }

    /// Takes a removed meal out of ``recentMeals``, so a meal that was undone, deleted or replaced by an
    /// AI retry is not offered again in Recent and no longer counts toward the usuals or the food
    /// search's history. No-op when the recent meals no longer hold it.
    ///
    /// - Parameter mealID: The removed meal. Other logs of the same food, with their own ids, stay.
    public func forgetRecentMeal(id mealID: UUID) {
        guard recentMeals.contains(where: { $0.id == mealID }) else { return }
        batchSnapshotPersistence {
            recentMeals.removeAll { $0.id == mealID }
        }
    }

    /// Duplicates a past meal onto today (fresh identity via `copyForToday(mealType:)`) and returns
    /// the copy. The copy always drops the source meal's note and is stamped "Repeated" — see
    /// `Meal.copyForToday(mealType:)`.
    ///
    /// - Parameters:
    ///   - meal: The past meal to repeat; it is left as it was.
    ///   - mealType: The slot to file the repeat under. Pass the log sheet's explicit choice,
    ///     or the by-time "Auto" classification (`MealParser.classifyMealType`) when the user made
    ///     none — repeating a yogurt bowl at 7:35 PM must not inherit Breakfast from the meal it
    ///     copies. Deliberately NOT re-derived here when `nil`: a caller that already resolved the slot
    ///     would have it silently overwritten by a classification of the meal's NAME.
    ///   - date: The day to file the repeat on (today when nil): Journal's Edit day repeats a meal
    ///     onto the day it edits.
    /// - Returns: The copy, already appended to `date`.
    @discardableResult public func copyMeal(_ meal: Meal, mealType: MealType? = nil, date: String? = nil) -> Meal {
        let copiedMeal = meal.copyForToday(mealType: mealType)
        appendMeal(copiedMeal, date: date ?? todayKey)
        return copiedMeal
    }

    // NOTE (deviation): `updateMealCorrection`, `logRecipe`, `macroTotals(for:)`,
    // `micronutrientTotals(for:)`, and the `correctedNutrition`/`applyMealCorrection` helpers STAY
    // IN THE FACADE. They use `MealBuilder`, which is still an APP-TARGET type
    // (`Fernlet/MealBuilder.swift`), not the portable FoodCatalog module — the classification's
    // "MealBuilder | FoodCatalog | YES" row was incorrect (its carve to FoodCatalog is future work,
    // per the AIProviders Package.swift note). `appendMeal` is the diary's pure write seam the
    // facade calls after building the MealBuilder-derived meal.

    /// Links a stored meal photo to the meal with `mealID` on `date` (today when nil; no-op if the
    /// meal is gone). Only the photo id rides the synced blob — the bytes stay in the sealed media store.
    ///
    /// - Returns: Whether the day was written. Today's always is; a past day's repository write can
    ///   fail (R7), and then the photo is not linked.
    @discardableResult public func attachMealPhoto(mealID: UUID, photoID: UUID, date: String? = nil) -> Bool {
        guard let date, date != todayKey else {
            batchSnapshotPersistence {
                if let index = day.meals.firstIndex(where: { $0.id == mealID }) {
                    day.meals[index].photoID = photoID
                }
            }
            return true
        }
        return mutateDay(date: date) { pastDay in
            if let index = pastDay.meals.firstIndex(where: { $0.id == mealID }) {
                pastDay.meals[index].photoID = photoID
            }
        }
    }

    /// Logs `amount` of a saved recipe (one serving when nil) as a meal (built by
    /// `SavedRecipeService.makeMeal`) on `date` (today when nil) and returns it.
    @discardableResult public func logSavedRecipe(
        _ recipe: RecipeDefinition, mealType: MealType? = nil, date: String? = nil, amount: LoggedAmount? = nil
    ) -> Meal {
        let targetDate = date ?? todayKey
        assert(!targetDate.isEmpty, "saved recipe meal date required")
        var meal = SavedRecipeService.makeMeal(from: recipe, mealType: mealType, servings: amount?.servings ?? 1)
        if let amount { meal.loggedAmount = amount }
        appendMeal(meal, date: targetDate)
        return meal
    }

    /// Logs `amount` of a previously web-imported product (one serving when nil) with truthful
    /// web-import provenance. The meal carries no component whatever the amount: Adjust changes the
    /// whole product's amount, or its three macros.
    @discardableResult public func logWebImportedFoodProduct(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, amount: LoggedAmount? = nil
    ) -> Meal {
        logFoodItemMeal(
            foodItem, mealType: mealType, date: date,
            confidence: MealConfidence.savedProduct.token, note: "Logged from saved product.", source: MealLogSource.webImport,
            amount: amount ?? LoggedAmount(.oneServing, of: foodItem.amountSubject)
        )
    }

    /// Logs the exact food the user picked from catalog search: `amount` of it (one serving when nil), as
    /// one editable component.
    ///
    /// This must not feed the picked name back through the free-text resolver: doing so can bind a
    /// different same-name row and makes the catalog search look selectable without preserving the
    /// selection. The explicit serving snapshot also keeps quantity correction available afterward.
    @discardableResult public func logCatalogFoodItem(
        _ foodItem: FoodItem,
        mealType: MealType? = nil,
        date: String? = nil,
        amount: LoggedAmount? = nil
    ) -> Meal {
        let logged = amount ?? LoggedAmount(.oneServing, of: foodItem.amountSubject)
        return logFoodItemMeal(
            foodItem, mealType: mealType, date: date,
            confidence: MealConfidence.foodMatch.token,
            note: "Selected from the food catalog.", source: MealLogSource.manual, servings: logged.servings, amount: logged
        )
    }

    /// Logs a product resolved from a barcode scan (user-item pairing or a barcode-carrying catalog)
    /// as a single meal. `servings` scales the known per-serving macros/micros and is persisted as a
    /// single editable component (see `logFoodItemMeal`) so the count can be corrected later.
    @discardableResult public func logBarcodeScannedFoodItem(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, servings: Double = 1, amount: LoggedAmount? = nil
    ) -> Meal {
        logFoodItemMeal(
            foodItem, mealType: mealType, date: date,
            confidence: MealConfidence.scannedProduct.token, note: "Logged from a barcode scan.", source: MealLogSource.barcodeScan,
            servings: amount?.servings ?? servings, amount: amount ?? Self.loggedServings(servings, of: foodItem)
        )
    }

    /// Logs a product whose macros came from a scanned nutrition label (the photo-capture label path)
    /// as a single meal — truthful label-scan provenance. `servings` scales the per-serving macros/micros
    /// and is persisted as a single editable component so the count can be corrected later.
    @discardableResult public func logLabelScannedFoodItem(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, servings: Double = 1, amount: LoggedAmount? = nil
    ) -> Meal {
        logFoodItemMeal(
            foodItem, mealType: mealType, date: date,
            confidence: MealConfidence.scannedLabel.token, note: "Logged from a nutrition label scan.", source: MealLogSource.labelScan,
            servings: amount?.servings ?? servings, amount: amount ?? Self.loggedServings(servings, of: foodItem)
        )
    }

    /// `servings` of `foodItem` as the amount a scan records, counted as ``normalizedServings(_:)`` does;
    /// nil for a count no amount can say, so the words never disagree with the numbers.
    private static func loggedServings(_ servings: Double, of foodItem: FoodItem) -> LoggedAmount? {
        let choice = ChosenAmount(quantity: normalizedServings(servings), unit: .servings)
        guard choice.isLoggable(for: foodItem.amountSubject) else { return nil }
        return LoggedAmount(choice, of: foodItem.amountSubject)
    }

    /// Logs the curated good-source food behind the F2 micronutrient nudge as a single serving.
    /// Grounds the meal in the pinned catalog `FoodItem` (real macros + the actual micronutrient
    /// profile that carries the nudged nutrient) — the same known-food shape as the barcode/label
    /// paths — instead of re-parsing the display name as free text, which would fabricate macros and
    /// bind an arbitrary branded row that often carries none of the nudged nutrient.
    @discardableResult public func logNutrientSuggestionFoodItem(_ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil) -> Meal {
        logFoodItemMeal(
            foodItem, mealType: mealType, date: date,
            confidence: MealConfidence.suggestedFood.token, note: "Added from a gentle nutrient nudge.", source: MealLogSource.manual
        )
    }

    /// A logged meal always represents food that was actually eaten, so zero (or negative) is never
    /// a meaningful amount. Non-positive counts fall back to ONE serving — the same default the log
    /// methods already declare — rather than to an epsilon: `Macros` fields are `Int`, so a 0.01
    /// floor would still round every macro to zero and leave the row "contributing nothing", which
    /// is half the defect. Clamped rather than refused, so a bad count still yields a usable,
    /// correctable row. Positive fractional counts pass through exactly.
    static func normalizedServings(_ servings: Double) -> Double {
        servings > 0 ? servings : 1
    }

    /// Shared "one serving of this known food" meal construction for the product-shaped log paths.
    ///
    /// `servings` is `nil` for the saved-product / nutrient-nudge paths — those keep the original
    /// one-serving, no-component shape exactly. The scan paths pass an explicit count (default 1):
    /// the per-serving macros/micros are scaled by it AND persisted as a single `.serving` component,
    /// so the meal opens the component editor and the count stays correctable via MealCorrectionSheet.
    /// The component's macros/micros are the already-scaled totals (the convention every consumer of
    /// `MealComponentSnapshot` relies on — `MealBuilder.totals` sums them directly).
    ///
    /// `amount` is what the meal remembers it was. Without `servings` it also scales the meal (the saved
    /// product, which carries no component); with them it is only the words.
    private func logFoodItemMeal(
        _ foodItem: FoodItem, mealType: MealType?, date: String?, confidence: String, note: String, source: String,
        servings: Double? = nil, amount: LoggedAmount? = nil
    ) -> Meal {
        let targetDate = date ?? todayKey
        assert(!targetDate.isEmpty, "food product meal date required")
        let loggedMacros: Macros
        let loggedMicros: Micronutrients
        let components: [MealComponentSnapshot]
        if let servings {
            // Non-positive counts are normalized, not merely floored at zero: `max(servings, 0)`
            // let a 0 through, which writes a meal row contributing nothing and showing
            // "0 servings" in the correction sheet. The one current UI path is protected only
            // because its save bar disables at <= 0, so the invariant belongs here, where the data
            // is written (review finding, 2026-07-27).
            let count = Self.normalizedServings(servings)
            loggedMacros = foodItem.scaledMacros(by: count)
            loggedMicros = foodItem.micronutrients.scaled(by: count)
            components = [
                MealComponentSnapshot(
                    foodItemId: foodItem.id,
                    name: foodItem.name,
                    quantity: count,
                    unit: RecipeUnit.serving.rawValue,
                    macros: loggedMacros,
                    micronutrients: loggedMicros,
                    foodGroup: PlainFoodGroupMap.group(for: foodItem)
                )
            ]
        } else {
            let count = amount?.servings ?? 1
            // One serving keeps the food's own whole-gram figures exactly as they always logged.
            loggedMacros = count == 1 ? foodItem.macros : foodItem.scaledMacros(by: count)
            loggedMicros = count == 1 ? foodItem.micronutrients : foodItem.micronutrients.scaled(by: count)
            components = []
        }
        let meal = Meal(
            name: foodItem.name,
            mealType: mealType ?? MealParser.classifyMealType(foodItem.name),
            macros: loggedMacros,
            micronutrientSnapshot: loggedMicros,
            componentSnapshots: components,
            mealSource: .manual,
            // Quality tracks the food's inherent per-serving protein, not how much was logged.
            quality: foodItem.macros.protein >= Macros.goodProteinThreshold ? .good : .ok,
            confidence: confidence,
            note: note,
            source: source,
            loggedAmount: amount
        )
        appendMeal(meal, date: targetDate)
        return meal
    }

    // MARK: - Workouts (pure)

    /// Pure workout append: mutates the day + invalidates the cached day summary. The facade's
    /// public `addWorkout` calls this THEN runs the HealthKit save side-effect. WorkoutSyncContext
    /// `upsertWorkout` (facade) routes here directly to avoid re-triggering the HK save for
    /// HealthKit-imported workouts.
    public func appendWorkout(_ workout: Workout, date: String) {
        assert(!date.isEmpty, "workout date required")
        batchSnapshotPersistence {
            noteDayWrite(
                mutateDay(date: date) { $0.workouts.append(workout) }, operation: "appendWorkout", date: date
            )
            invalidateDaySummary(for: date)
        }
    }

    /// Pure workout removal by id: mirrors `appendWorkout` (mutate the day + invalidate the cached
    /// summary). The facade's `removeWorkout` runs the guided/planned/progression reversal around this.
    /// Returns whether a row was actually removed.
    /// Not discardable (R7): a past-day write can fail, and the caller decides what to say then.
    public func removeWorkout(id: UUID, date: String) -> Bool {
        assert(!date.isEmpty, "workout date required")
        var removed = false
        batchSnapshotPersistence {
            let written = mutateDay(date: date) { day in
                let before = day.workouts.count
                day.workouts.removeAll { $0.id == id }
                removed = day.workouts.count != before
            }
            // A refused write means nothing was removed, whatever the closure saw in memory.
            if !written { removed = false }
            noteDayWrite(written, operation: "removeWorkout", date: date)
            if removed { invalidateDaySummary(for: date) }
        }
        return removed
    }

    /// Pure workout replace-by-id (edit). Mirrors `appendWorkout`; invalidates the cached summary.
    /// Returns whether a matching row was found and replaced. Provenance is the caller's responsibility
    /// — the facade re-asserts the fields the edit UI can't reach before calling here.
    public func updateWorkout(_ workout: Workout, date: String) -> Bool {
        assert(!date.isEmpty, "workout date required")
        var replaced = false
        batchSnapshotPersistence {
            let written = mutateDay(date: date) { day in
                if let index = day.workouts.firstIndex(where: { $0.id == workout.id }) {
                    day.workouts[index] = workout
                    replaced = true
                }
            }
            // Same rule as `removeWorkout`: a refused write replaced nothing.
            if !written { replaced = false }
            noteDayWrite(written, operation: "updateWorkout", date: date)
            if replaced { invalidateDaySummary(for: date) }
        }
        return replaced
    }

    /// Upserts a planned workout on `date` (replace-by-id), keeping the day's plan ordered by
    /// creation time.
    public func planWorkout(_ plannedWorkout: PlannedWorkout, date: String) {
        assert(!date.isEmpty, "planned workout date required")
        let written = mutateDay(date: date) { day in
            day.plannedWorkouts.removeAll { $0.id == plannedWorkout.id }
            day.plannedWorkouts.append(plannedWorkout)
            day.plannedWorkouts.sort { $0.createdAt < $1.createdAt }
        }
        noteDayWrite(written, operation: "planWorkout", date: date)
    }

    /// The split to pre-select when planning on `date`: the same day's latest planned split if
    /// one exists, else the most recent earlier day's.
    public func copiedForwardWorkoutSplit(before date: String) -> WorkoutSplit? {
        assert(!date.isEmpty, "planned workout date required")
        let days = loadDays()
        if let sameDaySplit = days[date]?.plannedWorkouts.last?.split {
            return sameDaySplit
        }
        return days
            .filter { $0.key < date }
            .sorted { $0.key > $1.key }
            .compactMap { $0.value.plannedWorkouts.last?.split }
            .first
    }

    /// The first planned workout exactly seven days before `date`, if any — the copy-forward
    /// source for weekly repeats.
    public func previousWeekPlannedWorkout(for date: String) -> PlannedWorkout? {
        assert(!date.isEmpty, "planned workout date required")
        guard let targetDate = FernletDate.date(fromDayKey: date),
              let previousWeekDate = Calendar.current.date(byAdding: .day, value: -7, to: targetDate) else {
            return nil
        }
        let previousWeekKey = FernletDate.dayKey(for: previousWeekDate)
        return loadDay(for: previousWeekKey).plannedWorkouts.first
    }

    /// Removes a planned workout from `date`'s plan (no-op if absent).
    public func deletePlannedWorkout(_ plannedWorkout: PlannedWorkout, date: String) {
        assert(!date.isEmpty, "planned workout date required")
        let written = mutateDay(date: date) { day in
            day.plannedWorkouts.removeAll { $0.id == plannedWorkout.id }
        }
        noteDayWrite(written, operation: "deletePlannedWorkout", date: date)
    }

    /// Removes a planned workout after it has been completed. The facade's
    /// `completePlannedWorkout` runs the HK-side `addWorkout` then calls this to clear the plan.
    /// Identical to `deletePlannedWorkout` (the distinction is intent, not behaviour) — delegate.
    public func removePlannedWorkout(_ plannedWorkout: PlannedWorkout, date: String) {
        deletePlannedWorkout(plannedWorkout, date: date)
    }

    // MARK: - Planned recipes (F3 weekly shopping-list planner)

    /// Assigns a recipe to a day in the meal planner, remembering the meal slot it was planned for
    /// (2026-08-21, FOOD-35). The plan holds at most one entry per recipe per day: planning an
    /// already-planned recipe again UPDATES its meal slot in place (the picker lists planned
    /// recipes and forces a slot choice, so a re-pick is a slot change, never a duplicate), which
    /// also lets a legacy slotless entry acquire a typed slot. Mirrors `planWorkout`'s per-day-row
    /// mutation exactly — the fields ride `DayRecord.payloadData` via Codable, so no schema change
    /// and per-row sync for free.
    ///
    /// Writes BOTH plan fields: the typed `plannedMeals` entry (recipe id + meal-type token) and
    /// the legacy `plannedRecipeIDs` id in parallel — the id is appended only when absent, so a
    /// slot update never duplicates it and an un-updated device's planner keeps rendering the
    /// plan. `mealType: nil` records a slotless entry (logging then falls back to the by-time
    /// "Auto" classification). `householdRecipeName` is set only for a household recipe that is not the
    /// person's own (``PlannedMealEntry/householdRecipeName``).
    public func planRecipe(_ recipeID: UUID, mealType: MealType? = nil, date: String, householdRecipeName: String? = nil) {
        assert(!date.isEmpty, "planned recipe date required")
        let written = mutateDay(date: date) { day in
            if !day.plannedRecipeIDs.contains(recipeID) {
                day.plannedRecipeIDs.append(recipeID)
            }
            var entries = day.plannedMeals ?? []
            entries.removeAll { $0.recipeID == recipeID }
            entries.append(PlannedMealEntry(recipeID: recipeID, mealType: mealType, householdRecipeName: householdRecipeName))
            day.plannedMeals = entries
        }
        noteDayWrite(written, operation: "planRecipe", date: date)
    }

    /// Removes a recipe from a day's plan — BOTH the typed `plannedMeals` entry and the legacy
    /// `plannedRecipeIDs` id, so the two parallel fields can't drift. A no-op if it was not
    /// planned there. An emptied typed list collapses back to nil (key absent on re-encode).
    public func unplanRecipe(_ recipeID: UUID, date: String) {
        assert(!date.isEmpty, "planned recipe date required")
        let written = mutateDay(date: date) { day in
            day.plannedRecipeIDs.removeAll { $0 == recipeID }
            if var entries = day.plannedMeals {
                entries.removeAll { $0.recipeID == recipeID }
                day.plannedMeals = entries.isEmpty ? nil : entries
            }
        }
        noteDayWrite(written, operation: "unplanRecipe", date: date)
    }

    /// Persists the whole workout profile aggregate.
    public func setWorkoutProfile(_ profile: WorkoutProfile) {
        batchSnapshotPersistence { settings.workoutProfile = profile }
    }

    /// Adds or replaces a workout location by id, optionally making it the active one.
    public func upsertWorkoutLocation(_ location: WorkoutLocation, makeActive: Bool = false) {
        batchSnapshotPersistence {
            if let index = settings.workoutLocations.firstIndex(where: { $0.id == location.id }) {
                settings.workoutLocations[index] = location
            } else {
                settings.workoutLocations.append(location)
            }
            if makeActive { settings.activeWorkoutLocationID = location.id }
        }
    }

    /// Deletes a workout location. The list never goes empty (falls back to `.fullGym`) and
    /// the active id is repointed if it was the one deleted.
    public func deleteWorkoutLocation(_ id: UUID) {
        batchSnapshotPersistence {
            settings.workoutLocations.removeAll { $0.id == id }
            if settings.workoutLocations.isEmpty { settings.workoutLocations = [.fullGym] }
            if settings.activeWorkoutLocationID == id {
                settings.activeWorkoutLocationID = settings.workoutLocations.first?.id
            }
        }
    }

    /// Persists which workout location is currently active.
    public func setActiveWorkoutLocation(_ id: UUID) {
        batchSnapshotPersistence { settings.activeWorkoutLocationID = id }
    }

    /// Replaces the whole location list (empty input falls back to `.fullGym`), keeping
    /// `activeID` only if it survives the replacement.
    public func setWorkoutLocations(_ locations: [WorkoutLocation], activeID: UUID?) {
        batchSnapshotPersistence {
            let normalized = locations.isEmpty ? [WorkoutLocation.fullGym] : locations
            settings.workoutLocations = normalized
            if let activeID, normalized.contains(where: { $0.id == activeID }) {
                settings.activeWorkoutLocationID = activeID
            } else {
                settings.activeWorkoutLocationID = normalized.first?.id
            }
        }
    }

    /// Persists the selected workout split id (nil clears the selection).
    public func setSelectedSplit(_ id: String?) {
        batchSnapshotPersistence { settings.workoutProfile.selectedSplitID = id }
    }

    /// Persists the session-length budget and the stretch switches. Writes only the fields that
    /// changed: assigning one clears its parked newer-build token, which an untouched field must keep.
    public func setWorkoutSessionOptions(_ options: WorkoutSessionOptions) {
        guard options != settings.workoutSessionOptions else { return }
        batchSnapshotPersistence {
            if settings.workoutSessionLength != options.length { settings.workoutSessionLength = options.length }
            if settings.workoutWarmUp != options.warmUp { settings.workoutWarmUp = options.warmUp }
            if settings.workoutCoolDown != options.coolDown { settings.workoutCoolDown = options.coolDown }
        }
    }

    /// Bumps the per-exercise progression counter once per distinct non-empty name — the
    /// input to progression suggestions. ``decrementCompletedExercises(_:)`` is the exact reverse.
    public func recordCompletedExercises(_ names: [String]) {
        let deduped = Array(Set(names)).filter { $0.isEmpty == false }
        guard deduped.isEmpty == false else { return }
        batchSnapshotPersistence {
            for name in deduped {
                // R3: bumping an EXISTING key never grows the map, so only a new name can evict.
                if settings.workoutProgression[name] == nil {
                    evictLowestProgressionIfFull()
                }
                settings.workoutProgression[name, default: 0] += 1
            }
        }
    }

    /// Keeps `settings.workoutProgression` at or below ``maxTrackedExerciseNames`` by dropping the
    /// lowest-count name (ties broken by the lexicographically smallest key, so the eviction is
    /// deterministic across devices) and recording it.
    private func evictLowestProgressionIfFull() {
        guard settings.workoutProgression.count >= Self.maxTrackedExerciseNames else { return }
        guard let victim = settings.workoutProgression
            .sorted(by: { ($0.value, $0.key) < ($1.value, $1.key) })
            .first else { return }
        settings.workoutProgression.removeValue(forKey: victim.key)
        FernletAuditLog.log("workoutProgression.evicted", context: [
            "cap": "\(Self.maxTrackedExerciseNames)",
            "count": "\(victim.value)"
        ])
    }

    /// Exact reverse of `recordCompletedExercises`: decrement each name's progression by one, floored at
    /// zero (a hit-zero entry is dropped so the map doesn't accrue dead keys). Deduped the same way as
    /// the record path, so one call undoes exactly one `recordCompletedExercises` call. Used when a
    /// guided workout is removed and its exact catalog exercise names are still recoverable.
    public func decrementCompletedExercises(_ names: [String]) {
        let deduped = Array(Set(names)).filter { $0.isEmpty == false }
        guard deduped.isEmpty == false else { return }
        batchSnapshotPersistence {
            for name in deduped {
                guard let current = settings.workoutProgression[name] else { continue }
                let next = current - 1
                if next <= 0 { settings.workoutProgression[name] = nil }
                else { settings.workoutProgression[name] = next }
            }
        }
    }

    // MARK: - Sleep / hydration / hygiene / care

    /// Records today's sleep log (delegates to the explicit-date overload).
    public func setSleep(hours: Double?, quality: SleepQuality, note: String) {
        // Delegate to the explicit-date overload (the single owner of SleepLog construction/trim).
        // mutateDay(date: todayKey) takes the today-key branch — `day.sleep = …; scheduleSnapshotSave()`
        // — which is operation-for-operation identical to the old inline body. (A `date: String = todayKey`
        // default is impossible: Swift default-arg expressions can't reference `self`.)
        setSleep(hours: hours, quality: quality, note: note, date: todayKey)
    }

    /// Increments today's water bottle count (capped at 30).
    public func addBottle() {
        day.bottleCount = min(day.bottleCount + 1, 30)
        scheduleSnapshotSave()
    }

    /// Decrements today's water bottle count (floored at 0).
    public func removeBottle() {
        day.bottleCount = max(day.bottleCount - 1, 0)
        scheduleSnapshotSave()
    }

    /// Toggles the personal-care task backing a legacy hygiene item (no-op when no task maps to it).
    public func toggleHygiene(_ item: HygieneItem) {
        guard let task = personalCareTasks.first(where: { $0.defaultHygieneItem == item }) else { return }
        togglePersonalCareTask(task)
    }

    /// Flips a personal-care task's completion state for today.
    ///
    /// A counter counts one more instead, and once it has reached its target the next tap starts it over
    /// (the toggle's "tap again to take it back").
    public func togglePersonalCareTask(_ task: PersonalCareTask) {
        guard task.isCounter else {
            setPersonalCareTask(task, completed: !isPersonalCareTaskCompleted(task))
            return
        }
        guard personalCareCount(task) < task.targetCount else {
            setPersonalCareCount(task, count: 0)
            return
        }
        // One new mark of its own, so a tap on another device of the same day adds up with it (2026-12-11).
        batchSnapshotPersistence { day.addCareTap(task) }
    }

    /// Sets how many times a counter was done today, clamped to 0…its target; reaching the target marks the
    /// task done, dropping below it takes that back. A toggle treats any count above 0 as done.
    public func setPersonalCareCount(_ task: PersonalCareTask, count: Int) {
        guard task.isCounter else {
            setPersonalCareTask(task, completed: count > 0)
            return
        }
        batchSnapshotPersistence { day.setCareTapCount(task, to: count) }
    }

    /// Sets a task's completion for today, mirroring default tasks into the legacy `hygiene`
    /// set in both directions.
    public func setPersonalCareTask(_ task: PersonalCareTask, completed: Bool) {
        batchSnapshotPersistence {
            if completed {
                day.completedPersonalCareTaskIDs.insert(task.id)
                if let item = task.defaultHygieneItem { day.hygiene.insert(item) }
            } else {
                day.completedPersonalCareTaskIDs.remove(task.id)
                if let item = task.defaultHygieneItem { day.hygiene.remove(item) }
            }
        }
    }

    /// Appends a custom personal-care task (trimmed; empty labels ignored) and re-normalizes
    /// the list.
    ///
    /// R3/R5: refuses at `PersonalCareTask.maxTasks` rather than appending a row `normalized(_:)`
    /// would then drop — the cap is the domain type's, and a refusal is logged so a caller that got
    /// past the UI's disabled button sees why nothing appeared. The label is clamped by
    /// `normalized(_:)` to `PersonalCareTask.maxLabelLength`.
    ///
    /// - Parameter dailyTarget: Two or more makes it a counter ("meditate 5×"); nil is a plain toggle.
    public func addPersonalCareTask(label: String, group: String, dailyTarget: Int? = nil) {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard personalCareTasks.count < PersonalCareTask.maxTasks else {
            FernletAuditLog.log("personalCare.addRejected",
                                context: ["reason": "atCap", "max": String(PersonalCareTask.maxTasks)])
            return
        }
        batchSnapshotPersistence {
            var tasks = personalCareTasks
            tasks.append(PersonalCareTask.custom(label: trimmed, group: group, dailyTarget: dailyTarget))
            settings.personalCareTasks = PersonalCareTask.normalized(tasks)
        }
    }

    /// Deletes a personal-care task and scrubs its completion (and mirrored hygiene item)
    /// from today.
    public func removePersonalCareTask(_ task: PersonalCareTask) {
        batchSnapshotPersistence {
            settings.personalCareTasks = PersonalCareTask.normalized(personalCareTasks.filter { $0.id != task.id })
            day.completedPersonalCareTaskIDs.remove(task.id)
            let prefix = FernletDay.careTapPrefix(task)
            day.completedPersonalCareTaskIDs = day.completedPersonalCareTaskIDs.filter { !$0.hasPrefix(prefix) }
            if let item = task.defaultHygieneItem { day.hygiene.remove(item) }
        }
    }

    /// Records the sleep log for an explicit date — the single owner of `SleepLog`
    /// construction, note trimming, and hours validation.
    public func setSleep(hours: Double?, quality: SleepQuality, note: String, date: String) {
        assert(!date.isEmpty, "sleep date required")
        let validatedHours = Self.validatedSleepHours(hours)
        let written = mutateDay(date: date) {
            $0.sleep = SleepLog(hours: validatedHours, quality: quality,
                                note: note.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        noteDayWrite(written, operation: "setSleep", date: date)
    }

    /// The store-boundary guard on logged sleep hours (R5): `nil`, or a finite value in `0...24`.
    ///
    /// The sheets validate their own text fields, but this is the seam every path lands on — the
    /// calendar back-edit, the demo seed, a future HealthKit import — and one bad value here is not a
    /// cosmetic problem: a NaN or an infinity makes the snapshot's `JSONEncoder` THROW, which loses
    /// the whole day's save. Rejected values become "no hours recorded" (exactly what the sheets do
    /// with unparseable text) rather than a number nothing downstream can use, and are logged so the
    /// drop is visible instead of silent.
    private static func validatedSleepHours(_ hours: Double?) -> Double? {
        guard let hours else { return nil }
        guard hours.isFinite, (0...24).contains(hours) else {
            FernletAuditLog.log("sleep.hoursRejected",
                                context: ["value": String(describing: hours), "range": "0...24"])
            return nil
        }
        return hours
    }

    /// Sets an explicit date's bottle count, clamped to 0…30 (the calendar back-edit path).
    public func setBottleCount(_ count: Int, date: String) {
        assert(!date.isEmpty, "water date required")
        let clamped = min(max(count, 0), 30)
        noteDayWrite(
            mutateDay(date: date) { $0.bottleCount = clamped }, operation: "setBottleCount", date: date
        )
    }

    /// Back-edit path that replaces a date's hygiene set by mapping items to task ids
    /// (see ``setPersonalCareTaskIDs(_:date:)``).
    public func setHygiene(_ hygiene: Set<HygieneItem>, date: String) {
        let ids = Set(hygiene.map(\.rawValue))
        setPersonalCareTaskIDs(ids, date: date)
    }

    /// Replaces a date's completed-task ids wholesale, deriving the legacy `hygiene` set from
    /// whichever ids are default items.
    public func setPersonalCareTaskIDs(_ ids: Set<String>, date: String) {
        assert(!date.isEmpty, "personal care date required")
        let defaultItems = Set(ids.compactMap(HygieneItem.init(rawValue:)))
        let written = mutateDay(date: date) {
            $0.completedPersonalCareTaskIDs = ids
            $0.hygiene = defaultItems
        }
        noteDayWrite(written, operation: "setPersonalCareTaskIDs", date: date)
    }

    /// Replaces the goal list (capped at 12) and persists.
    public func replaceGoals(_ newGoals: [FitnessGoal]) {
        goals = Array(newGoals.prefix(12))
        scheduleSnapshotSave()
    }

    // MARK: - Sickness / dismissals

    /// Whether the user marked `dateKey` as a sick day (softens scoring and the companion state).
    public func isSick(on dateKey: String) -> Bool {
        settings.sickDays[dateKey] ?? false
    }

    /// Marks or unmarks a sick day; unmarking removes the key so the synced map stays sparse.
    /// Writing also prunes keys older than the retention window (R3: the map lives in the synced
    /// settings blob and only recent days are ever read).
    public func setSick(_ value: Bool, on dateKey: String) {
        if value {
            settings.sickDays[dateKey] = true
        } else {
            settings.sickDays.removeValue(forKey: dateKey)
        }
        settings.sickDays = Self.pruningDayKeyed(settings.sickDays, cutoff: dayKeyRetentionCutoff())
        scheduleSnapshotSave()
    }

    /// Whether today's intent prompt has been dismissed.
    public var isTodayIntentDismissed: Bool {
        settings.intentDismissedDays[todayKey] ?? false
    }

    /// Dismisses today's intent prompt for the rest of the day, pruning day keys outside the
    /// retention window so the synced map cannot grow one permanent key per day (R3).
    public func dismissTodayIntent() {
        settings.intentDismissedDays[todayKey] = true
        settings.intentDismissedDays = Self.pruningDayKeyed(settings.intentDismissedDays,
                                                            cutoff: dayKeyRetentionCutoff())
        scheduleSnapshotSave()
    }

    /// The oldest day key the per-day settings maps retain — `todayKey` minus
    /// ``maxTrackedDayKeys`` days. Day keys are zero-padded `yyyy-MM-dd`, so string comparison is
    /// chronological (the same property the rest of the persistence layer relies on).
    private func dayKeyRetentionCutoff() -> String {
        let cutoffDate = Calendar.current.date(byAdding: .day, value: -Self.maxTrackedDayKeys,
                                               to: FernletDate.date(fromDayKey: todayKey) ?? Date())
        return FernletDate.dayKey(for: cutoffDate ?? Date())
    }

    /// Drops entries whose day key is older than `cutoff` from a day-keyed settings map.
    static func pruningDayKeyed<Value>(_ map: [String: Value], cutoff: String) -> [String: Value] {
        map.filter { $0.key >= cutoff }
    }

    /// Whether the micronutrient nudge bubble for `key` may show (true when never dismissed
    /// or once its suppression window has lapsed).
    public func isNutrientBubbleActive(for key: String) -> Bool {
        guard let until = settings.nutrientBubbleDismissedUntil[key] else { return true }
        return Date() >= until
    }

    /// Suppresses the nudge bubble for `key` for 14 days.
    public func dismissNutrientBubble(_ key: String) {
        settings.nutrientBubbleDismissedUntil[key] = Date().addingTimeInterval(14 * 86_400)
        scheduleSnapshotSave()
    }

    // MARK: - Gentle offers

    /// Key into the persisted `nutrientBubbleDismissedUntil` map for the ambient gentle-offer card.
    /// A new key in the existing synced `[String: Date]` map is decode-safe on old builds.
    public static let gentleOfferDismissalKey = "gentleOffer"

    /// Whether today's single ambient gentle offer may still be shown (max one per day).
    public func isGentleOfferAvailable(now: Date = Date()) -> Bool {
        guard let until = settings.nutrientBubbleDismissedUntil[Self.gentleOfferDismissalKey] else { return true }
        return now >= until
    }

    /// Suppresses the ambient gentle-offer card until the start of the next local day. Both
    /// dismissing and accepting an offer consume it — one invitation per day, never nagging.
    public func dismissGentleOfferForToday(now: Date = Date()) {
        settings.nutrientBubbleDismissedUntil[Self.gentleOfferDismissalKey] = Self.gentleOfferSuppressionEnd(now: now)
        scheduleSnapshotSave()
    }

    /// Start of the next local day — the moment a fresh gentle offer becomes possible again.
    public static func gentleOfferSuppressionEnd(now: Date = Date()) -> Date {
        let startOfDay = Calendar.current.startOfDay(for: now)
        return Calendar.current.date(byAdding: .day, value: 1, to: startOfDay) ?? now.addingTimeInterval(86_400)
    }

    // MARK: - Onboarding

    /// Commits the onboarding results in one batch (profile, preferences, goal, calorie
    /// display) and marks onboarding done — also stamping the period-visibility migration
    /// marker, since onboarding just made a real visibility determination.
    public func completeOnboarding(profile: UserNutritionProfile, preferences: UserNutritionPreferences, goal: GoalType) {
        batchSnapshotPersistence {
            settings.userProfile = profile
            settings.nutritionPreferences = preferences
            settings.selectedGoal = goal
            settings.showCalories = true
            settings.hasCompletedOnboarding = true
            // Onboarding just captured `sex`/age on an up-to-date build, so "derive from `sex`" is now
            // a REAL visibility determination — stamp the marker (minted only at real determinations).
            // Without this, the user's own saved blob (marker false + onboarding true) would look
            // pre-gate on the next launch and the one-time pin would wrongly fire for every new user.
            settings.didMigratePeriodVisibility = true
        }
    }

    /// Marks onboarding finished and touches nothing else — the "Continue to Fernlet" path over a
    /// setup that already exists, where re-committing a fresh profile, goal or preferences would
    /// overwrite the person's own (owner's bug 2026-11-20). Unlike ``completeOnboarding(profile:preferences:goal:)``
    /// it stamps no visibility marker: no determination was made here.
    public func markOnboardingFinished() {
        guard !settings.hasCompletedOnboarding else { return }
        batchSnapshotPersistence {
            settings.hasCompletedOnboarding = true
        }
    }

    // MARK: - Recipes & ingredients (pure)

    /// Creates a manual recipe from editor inputs: resolves or mints custom-ingredient
    /// `FoodItem`s via `CustomIngredientUpsert`, sanitizes the steps, and inserts the recipe
    /// at the top of the book.
    /// - Returns: The newly created recipe.
    @discardableResult public func addRecipe(name: String, servings: Int, notes: String = "", ingredients inputIngredients: [ManualRecipeIngredientInput], steps: [RecipeStep]? = nil) -> RecipeDefinition {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        assert(!trimmedName.isEmpty, "recipe name required")
        let now = Date()
        return batchSnapshotPersistence {
            let selectionCatalog = foodCatalog.items(ids: inputIngredients.compactMap(\.selectedFoodItemId))
            let recipeIngredients = CustomIngredientUpsert.recipeIngredients(
                from: inputIngredients,
                selectionCatalog: selectionCatalog,
                in: &foodItems,
                verifiedAt: now,
                keepingApart: foodsKeptApart(nil)
            )
            let recipe = RecipeDefinition(
                name: trimmedName,
                servings: max(servings, 1),
                ingredients: namingHouseholdRecipes(recipeIngredients),
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                source: "manual",
                createdAt: now,
                updatedAt: now,
                steps: RecipeStepSanitizer.sanitized(steps)
            )
            recipes.insert(recipe, at: 0)
            return recipe
        }
    }

    /// Rewrites an existing recipe in place from editor inputs, with the same ingredient
    /// resolution and step sanitizing as ``addRecipe(name:servings:notes:ingredients:steps:)``.
    /// A no-op when the recipe id is no longer in the book.
    ///
    /// - Important: `steps` is REQUIRED (no default): it is written unconditionally below, so a
    ///   defaulted-nil would silently erase a recipe's stored steps for any caller that forgot
    ///   to pass them. Callers must always pass the editor's current step list (nil/[] only
    ///   when the user genuinely cleared them).
    public func updateRecipe(_ recipe: RecipeDefinition, name: String, servings: Int, notes: String = "", ingredients inputIngredients: [ManualRecipeIngredientInput], steps: [RecipeStep]?) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        assert(!trimmedName.isEmpty, "recipe name required")
        guard let index = recipes.firstIndex(where: { $0.id == recipe.id }) else { return }
        batchSnapshotPersistence {
            let selectionCatalog = foodCatalog.items(ids: inputIngredients.compactMap(\.selectedFoodItemId))
            let recipeIngredients = CustomIngredientUpsert.recipeIngredients(
                from: inputIngredients,
                selectionCatalog: selectionCatalog,
                in: &foodItems,
                verifiedAt: Date(),
                keepingApart: foodsKeptApart(recipe.id)
            )
            assert(!recipeIngredients.isEmpty, "recipe ingredients required")
            recipes[index].name = trimmedName
            recipes[index].servings = max(servings, 1)
            recipes[index].ingredients = namingHouseholdRecipes(recipeIngredients)
            recipes[index].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            recipes[index].steps = RecipeStepSanitizer.sanitized(steps)
            // A one-part save: any parts the recipe had are gone (their ids name rows this save replaced).
            recipes[index].components = nil
            recipes[index].updatedAt = Date()
        }
    }

    /// Creates a MULTIPART manual recipe from the editor's parts (a dressing, then the salad).
    ///
    /// Each part's rows resolve through the same upsert and step sanitizer as
    /// ``addRecipe(name:servings:notes:ingredients:steps:)``, via `RecipeComponentAssembly`. Fewer than
    /// two non-empty parts store a plain one-part recipe.
    /// - Returns: The newly created recipe.
    @discardableResult public func addRecipe(name: String, servings: Int, notes: String = "", parts: [RecipeComponentInput]) -> RecipeDefinition {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        assert(!trimmedName.isEmpty, "recipe name required")
        let now = Date()
        return batchSnapshotPersistence {
            let assembled = assembleRecipeParts(parts, verifiedAt: now, editing: nil)
            let recipe = RecipeDefinition(
                name: trimmedName,
                servings: max(servings, 1),
                ingredients: namingHouseholdRecipes(assembled.ingredients),
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
                source: "manual",
                createdAt: now,
                updatedAt: now,
                steps: assembled.steps,
                components: assembled.components
            )
            recipes.insert(recipe, at: 0)
            return recipe
        }
    }

    /// Rewrites an existing recipe in place from the editor's parts, with the same resolution as
    /// ``addRecipe(name:servings:notes:parts:)``. Ingredients, steps and parts are all written, so a
    /// part the user removed is gone. A no-op when the recipe id is no longer in the book.
    public func updateRecipe(_ recipe: RecipeDefinition, name: String, servings: Int, notes: String = "", parts: [RecipeComponentInput]) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        assert(!trimmedName.isEmpty, "recipe name required")
        guard let index = recipes.firstIndex(where: { $0.id == recipe.id }) else { return }
        batchSnapshotPersistence {
            let assembled = assembleRecipeParts(parts, verifiedAt: Date(), editing: recipe.id)
            assert(!assembled.ingredients.isEmpty, "recipe ingredients required")
            recipes[index].name = trimmedName
            recipes[index].servings = max(servings, 1)
            recipes[index].ingredients = namingHouseholdRecipes(assembled.ingredients)
            recipes[index].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            recipes[index].steps = assembled.steps
            recipes[index].components = assembled.components
            recipes[index].updatedAt = Date()
        }
    }

    /// Resolves the editor's parts into rows + partition against the live catalog, minting custom
    /// ingredient foods into `foodItems` exactly as the one-part path does.
    private func assembleRecipeParts(_ parts: [RecipeComponentInput], verifiedAt: Date, editing: UUID?) -> RecipeComponentAssembly.Result {
        let selectedIDs = parts.flatMap(\.ingredients).compactMap(\.selectedFoodItemId)
        return RecipeComponentAssembly.assemble(
            parts,
            selectionCatalog: foodCatalog.items(ids: selectedIDs),
            in: &foodItems,
            verifiedAt: verifiedAt,
            keepingApart: foodsKeptApart(editing)
        )
    }

    /// Inserts an ALREADY-BUILT recipe (structured ingredients already bound to catalog `foodItemId`s)
    /// at the top of the book, persisting through the snapshot path — the store seam for an F4
    /// substitution FORK, whose ingredients are assembled by `RecipeSubstitution.fork` rather than from
    /// `ManualRecipeIngredientInput`. Unlike `addRecipe` it mints no `FoodItem`s: a fork references
    /// existing catalog foods (the substitute is a resolved candidate), so nothing new enters `foodItems`.
    public func insertRecipe(_ recipe: RecipeDefinition) {
        batchSnapshotPersistence {
            // Id-guard: a double-tapped "Save as new recipe" fires the same fork (fixed `id`) twice; without
            // this the second insert would mint a duplicate-identity row into the synced blob (undefined
            // `ForEach` behavior + delete-by-id ambiguity). First save wins; the retry is a no-op.
            guard !recipes.contains(where: { $0.id == recipe.id }) else { return }
            recipes.insert(recipe, at: 0)
        }
    }

    /// Writes recipes already in the book over their old forms, dates untouched, and nothing else: background work
    /// (the step tags read once), never a save of the person's.
    public func rewriteRecipes(_ rewritten: [RecipeDefinition]) {
        let byID = Dictionary(rewritten.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        batchSnapshotPersistence {
            recipes = recipes.map { byID[$0.id] ?? $0 }
        }
    }

    /// Points the book's lines and every day's planned dinners at other recipes: the copies a person keeps when they leave a
    /// household. `rewritten` gives a recipe its new lines; `plans` says which recipe each planned one is now. Dates stay.
    /// - Returns: Whether every day was written.
    @discardableResult
    public func repointRecipes(_ rewritten: (RecipeDefinition) -> RecipeDefinition, plans: [UUID: UUID]) -> Bool {
        let before = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        rewriteRecipes(recipes.map(rewritten).filter { before[$0.id] != $0 })
        guard !plans.isEmpty else { return true }
        var written = true
        // R2: bounded by the days there are.
        for (key, day) in loadDays() where day.plannedRecipeIDs.contains(where: { plans[$0] != nil }) || day.plannedMeals?.contains(where: { plans[$0.recipeID] != nil }) == true {
            written = mutateDay(date: key) { day in
                day.plannedRecipeIDs = day.plannedRecipeIDs.map { plans[$0] ?? $0 }
                day.plannedMeals = day.plannedMeals?.map { entry in
                    plans[entry.recipeID].map { PlannedMealEntry(recipeID: $0, mealType: entry.mealType) } ?? entry
                }
            } && written
        }
        return written
    }

    /// Writes one recipe over the one with its id, as the household's copy of it reads, with the foods it needs;
    /// a no-op when the id is no longer in the book.
    public func replaceRecipe(_ recipe: RecipeDefinition, foods: [FoodItem]) {
        guard let index = recipes.firstIndex(where: { $0.id == recipe.id }) else { return }
        batchSnapshotPersistence {
            storeFoods(foods)
            recipes[index] = recipe
        }
    }

    /// Stores foods of the person's own: over the one with the same id, else added at the end. Built-in catalog rows
    /// and the stand-in foods of recipes are left out: those are served and made elsewhere.
    public func storeFoods(_ foods: [FoodItem]) {
        let own = foods.filter { !$0.source.isBundledReference && !$0.isRecipeFood }
        guard !own.isEmpty else { return }
        batchSnapshotPersistence {
            var items = foodItems
            for food in own {
                if let index = items.firstIndex(where: { $0.id == food.id }) { items[index] = food } else { items.append(food) }
            }
            foodItems = items
        }
    }

    /// Removes a food of the person's own by id and persists. The store then writes a deletion mark for it, as for a recipe
    /// (`CoreDataFernletRepository`), so it stays deleted on the person's other devices. The stand-in food of a recipe is
    /// left alone: it goes with its recipe. Recipes that use the food are the caller's to look after first.
    public func deleteFood(_ id: UUID) {
        guard foodItems.contains(where: { $0.id == id && !$0.isRecipeFood }) else { return }
        batchSnapshotPersistence {
            foodItems.removeAll { $0.id == id }
        }
    }

    #if DEBUG
    /// Puts a book in place for a test.
    public func setBookForTesting(recipes: [RecipeDefinition]?, foodItems: [FoodItem]?) {
        if let recipes { self.recipes = recipes }
        if let foodItems { self.foodItems = foodItems }
    }
    #endif

    /// Resolves (or mints) a custom-ingredient `FoodItem` from an editor row without attaching
    /// it to any recipe. Returns nil for a blank name.
    ///
    /// Discardable by design (R7): `nil` is not a failure, it is "the row had no name yet" — the
    /// editor's own validation owns that state, and callers that only want the save can ignore it.
    @discardableResult public func saveCustomIngredient(_ ingredient: ManualRecipeIngredientInput) -> FoodItem? {
        guard !ingredient.trimmedName.isEmpty else { return nil }
        return batchSnapshotPersistence {
            CustomIngredientUpsert.resolve(
                ingredient: ingredient,
                in: &foodItems,
                verifiedAt: Date(),
                keepingApart: foodsKeptApart(nil)
            )
        }
    }

    /// A previously web-imported product matching `query` (by stored query tag or normalized
    /// name), so a repeat lookup needs no new import — while it is still fresh. A product older than
    /// its `verificationPolicyDays` (`FoodItem.isPastVerification(asOf:)`) is not offered, so the
    /// lookup runs again and the save refreshes it in place (roadmap G1: cached web products were
    /// reused at any age).
    public func cachedWebImportedFoodProduct(for query: String, now: Date = Date()) -> FoodItem? {
        let normalizedQuery = FoodItemSearch.normalized(query)
        guard !normalizedQuery.isEmpty else { return nil }
        let queryTag = "web-query:\(normalizedQuery)"
        return webImportedFoodItems.first { foodItem in
            (foodItem.tags.contains(queryTag) || FoodItemSearch.normalized(foodItem.name) == normalizedQuery)
                && !foodItem.isPastVerification(asOf: now)
        }
    }

    /// Writes only a manual recipe's notes, trimmed, and persists: the recipe page's own Notes card
    /// (World `b3-recipe-notes`), which edits nothing else. A no-op when the recipe id is no longer in
    /// the book.
    public func updateRecipeNotes(_ notes: String, forRecipeID recipeID: UUID) {
        guard let index = recipes.firstIndex(where: { $0.id == recipeID }) else { return }
        batchSnapshotPersistence {
            recipes[index].notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            recipes[index].updatedAt = Date()
        }
    }

    /// Removes a recipe from the book by id and persists.
    ///
    /// A recipe other recipes use as an ingredient (recipes as building blocks, owner pick P06a): each
    /// recipe in the book that uses it gets its steps, and those of the recipes it used, copied in front
    /// of its own (`RecipeFoodSync.parent(_:afterDeleting:allRecipes:maxSteps:)`). Its recipe food is
    /// frozen into a fixed food by the next ``syncRecipeFoods(alsoConsidering:)``, which the app runs
    /// right after, so those recipes keep its last numbers. Their own `updatedAt` stays: the person did not
    /// edit them, and a later date would put this device's copy over an edit made on another one.
    public func deleteRecipe(_ recipe: RecipeDefinition) {
        batchSnapshotPersistence {
            let all = recipes
            for index in recipes.indices where recipes[index].ingredients.contains(where: { $0.foodItemId == recipe.id }) {
                recipes[index] = RecipeFoodSync.parent(recipes[index], afterDeleting: recipe, allRecipes: all,
                                                       maxSteps: SharedRecipeLimits.maxSteps)
            }
            recipes.removeAll { $0.id == recipe.id }
        }
    }

    // MARK: - Recipes as building blocks

    /// Brings every recipe food in ``foodItems`` up to date with the book and `otherRecipes` (the app's
    /// saved and web recipes, which live outside this store): see `RecipeFoodSync.synced(foodItems:recipes:referenceFoods:)`.
    /// Writes and persists only when something changed. The app calls it after every recipe change and
    /// after every sync; `otherRecipes` must be every recipe outside the book, or a recipe food whose
    /// recipe is missing from the list is frozen as if that recipe were deleted.
    ///
    /// Lines bound to built-in catalog rows resolve through ``foodCatalog`` (`catalogFoods(for:)`),
    /// which never adds those rows to ``foodItems``. A recipe food a build without that left unmade
    /// (release review 2026-11-18, F1) is therefore made on the first pass that runs here.
    public func syncRecipeFoods(alsoConsidering otherRecipes: [RecipeDefinition]) {
        let all = recipes + otherRecipes
        let updated = RecipeFoodSync.synced(foodItems: foodItems, recipes: all, referenceFoods: catalogFoods(for: all))
        guard updated != foodItems else { return }
        batchSnapshotPersistence { foodItems = updated }
    }

    /// Converts every multipart recipe in the book into separate recipes (owner pick P07a, see
    /// `RecipePartsMigration`) and persists; returns how many were converted. Idempotent and a no-op
    /// when no recipe has parts, so the app runs it at launch and after every sync: a multipart
    /// recipe an older paired device makes, or a multipart share, is converted when it arrives.
    @discardableResult public func migrateRecipeParts() -> Int {
        let result = RecipePartsMigration.migrated(recipes)
        guard result.converted > 0 else { return 0 }
        batchSnapshotPersistence { recipes = result.recipes }
        return result.converted
    }

    /// Makes the recipe foods editor rows picked as recipes (`ids`) bind to, before a save resolves
    /// them, so a picked recipe never becomes a custom ingredient of the same name.
    public func ensureRecipeFoods(for ids: [UUID], alsoConsidering otherRecipes: [RecipeDefinition]) {
        let all = recipes + otherRecipes
        let updated = RecipeFoodSync.ensuring(ids, foodItems: foodItems, recipes: all,
                                              referenceFoods: catalogFoods(for: all))
        guard updated != foodItems else { return }
        batchSnapshotPersistence { foodItems = updated }
    }

    /// The recipe foods for those of `ids` that are saved recipes with no recipe food just now, made
    /// against ``foodItems`` and returned without being stored: what the recipe editor reads for a row
    /// picked as a recipe once a sync dropped the food prepared for it (no saved recipe uses that
    /// recipe until the editor saves, and ``syncRecipeFoods(alsoConsidering:)`` keeps a recipe food
    /// only while one does). Empty when every id has its food, is no recipe, or does not add up.
    /// Read only, so nothing is persisted or sent to a paired device for an editor still open.
    public func unstoredRecipeFoods(for ids: [UUID], alsoConsidering otherRecipes: [RecipeDefinition]) -> [FoodItem] {
        let missing = Set(ids).subtracting(foodItems.map(\.id))
        let all = recipes + otherRecipes
        guard !missing.isEmpty, all.contains(where: { missing.contains($0.id) }) else { return [] }
        let made = RecipeFoodSync.ensuring(Array(missing), foodItems: foodItems, recipes: all,
                                           referenceFoods: catalogFoods(for: all))
        return made.filter { missing.contains($0.id) }
    }

    /// The catalog rows `recipes`' lines point at that are not among ``foodItems`` (built-in and
    /// branded foods), looked up by id for building recipe foods. Read only: never stored here.
    private func catalogFoods(for recipes: [RecipeDefinition]) -> [FoodItem] {
        let have = Set(foodItems.map(\.id))
        let wanted = Set(recipes.flatMap { $0.ingredients.map(\.foodItemId) }).subtracting(have)
        return foodCatalog.items(ids: Array(wanted))
    }

    /// Writes only a recipe's "Makes" amount (`RecipeDefinition.makes`), validated, and persists: the
    /// editor saves it beside the rest of the recipe. A no-op when the recipe id is no longer in the book
    /// or the amount is unchanged.
    public func setRecipeMakes(_ makes: RecipeYield?, forRecipeID recipeID: UUID) {
        guard let index = recipes.firstIndex(where: { $0.id == recipeID }),
              recipes[index].makes != makes?.validated else { return }
        batchSnapshotPersistence {
            recipes[index].makes = makes?.validated
            recipes[index].updatedAt = Date()
        }
    }

    /// The recipes in the book that use `id` as an ingredient, in book order: the "Used in" line on
    /// save and the delete confirmation.
    public func recipesUsing(_ id: UUID) -> [RecipeDefinition] {
        recipes.filter { recipe in recipe.id != id && recipe.ingredients.contains { $0.foodItemId == id } }
    }

    // NOTE: `macroTotals(for:)` / `micronutrientTotals(for:)` stay in the facade — MealBuilder
    // (their engine) is still an app-target type. See the deviation note above.

    // MARK: - Workshop & memories (pure)

    /// Prepends a workshop texture entry (free-text observation plus tags).
    public func addTexture(_ body: String, tags: Set<TextureTag>) {
        batchSnapshotPersistence {
            workshop.textureEntries.insert(TextureEntry(body: body, tags: tags), at: 0)
        }
    }

    /// Deletes a companion memory note by id.
    public func deleteMemory(_ memory: MemoryNote) {
        batchSnapshotPersistence {
            memories.removeAll { $0.id == memory.id }
        }
    }

    /// Edits a memory note's category and text (trimmed, text capped at 240 characters; empty
    /// text is ignored, an empty category falls back to "note").
    public func updateMemory(_ memory: MemoryNote, category: String, text: String) {
        guard let index = memories.firstIndex(where: { $0.id == memory.id }) else { return }
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCategory = category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedText.isEmpty == false else { return }
        batchSnapshotPersistence {
            memories[index].category = trimmedCategory.isEmpty ? "note" : trimmedCategory
            memories[index].text = String(trimmedText.prefix(240))
            // G9-3: the summarizer never fills it, and the cap drops unedited memories first.
            memories[index].userEdited = true
        }
    }

    // MARK: - Memory controls (G9-3)

    /// Forgets the memories with the listed ids (the "Forget these" checklist). The save soft-deletes
    /// their rows, so another phone cannot bring them back. Audit-logged by count only.
    ///
    /// - Returns: How many memories were forgotten.
    @discardableResult
    public func forgetMemories(ids: Set<UUID>) -> Int {
        let before = memories.count
        guard !ids.isEmpty else { return 0 }
        batchSnapshotPersistence {
            memories.removeAll { ids.contains($0.id) }
        }
        let forgotten = before - memories.count
        FernletAuditLog.log("memory.forgetFiltered", context: ["count": "\(forgotten)"])
        return forgotten
    }

    /// Deletes every Core memory ("Delete all memories"). Audit-logged by count only.
    ///
    /// - Returns: How many memories were deleted.
    @discardableResult
    public func deleteAllMemories() -> Int {
        let count = memories.count
        batchSnapshotPersistence {
            memories = []
        }
        FernletAuditLog.log("memory.deleteAll", context: ["count": "\(count)"])
        return count
    }

    /// "Forget patterns" (owner call M3 = A): the Tier-2 learn-from date becomes today (synced, so every
    /// device forgets), this device's pattern store is deleted, and the save it schedules rebuilds it
    /// from today's days only. Audit-logged by count only.
    public func forgetPatterns() {
        let count = tierTwoMemories.count
        let purged = repository.purgeTierTwoMemories()
        batchSnapshotPersistence {
            settings.tierTwoLearnFrom = Self.newerLearnFrom(settings.tierTwoLearnFrom, todayKey)
        }
        FernletAuditLog.log("memory.forgetPatterns", context: ["count": "\(count)", "purged": purged ? "true" : "false"])
    }

    /// "Let Fernlet remember" (owner call M2 = A). Off stops journal capture and pattern-making; with
    /// `deleteExisting`, every Core memory goes too. Patterns are emptied either way when off (the
    /// next save's refresh deletes the store). Audit-logged by count only.
    public func setMemoryExtraction(enabled: Bool, deleteExisting: Bool) {
        let deleted = (!enabled && deleteExisting) ? memories.count : 0
        batchSnapshotPersistence {
            settings.memoryExtractionEnabled = enabled
            if deleted > 0 { memories = [] }
        }
        if !enabled, !repository.purgeTierTwoMemories() {
            FernletAuditLog.log("memory.extraction.purgeFailed")
        }
        FernletAuditLog.log("memory.extraction.set", context: ["enabled": enabled ? "true" : "false", "deleted": "\(deleted)"])
    }

    /// The later of two learn-from day keys (`yyyy-MM-dd` keys sort by date); nil only when both are.
    public static func newerLearnFrom(_ first: String?, _ second: String?) -> String? {
        switch (first, second) {
        case let (first?, second?): return max(first, second)
        case let (first?, nil): return first
        case let (nil, second): return second
        }
    }

    // MARK: - Tier-two memories (repository-backed)

    /// The repository-backed tier-two (long-horizon) memory records — read live from the
    /// repository's device-local store, never cached on the store. Read-only by design: the
    /// repositories' save path is their only writer, and nothing restores them from a backup
    /// (owner decision 2026-09-23 — Tier-2 never leaves the device).
    public var tierTwoMemories: [TierTwoMemoryRecord] {
        repository.loadTierTwoMemories()
    }

    /// Every persisted day keyed by date WITHOUT overlaying the in-memory today — but with this
    /// device's HealthKit residue put back, including the days that exist on this device only
    /// because of what it read from HealthKit (their rows were never written: a day whose only
    /// content is HealthKit's strips to empty). Before the strip existed those days were rows, so
    /// "the persisted history on this device" still means them. Prefer ``loadDays()`` unless the
    /// persisted view is the point.
    public func loadAllDaysFromRepository() -> [String: FernletDay] {
        var days = repository.loadAllDays()
        guard let store = healthKitResidueStore else { return days }
        for (dateKey, residue) in store.allResidues() {
            days[dateKey] = (days[dateKey] ?? FernletDay(date: dateKey)).overlayingHealthKitResidue(residue)
        }
        return days
    }

    // MARK: - Past-date access (repository-backed)

    /// Every day keyed by date, with the in-memory ``day`` overlaid on ``todayKey`` — the
    /// consistent full-history read (HealthKit residue included, see
    /// ``loadAllDaysFromRepository()``).
    public func loadDays() -> [String: FernletDay] {
        var days = loadAllDaysFromRepository()
        days[todayKey] = day
        return days
    }

    /// The day for `dateKey`: the live in-memory ``day`` when it is today, else the
    /// repository's persisted row with this device's HealthKit residue put back.
    public func loadDay(for dateKey: String) -> FernletDay {
        if dateKey == todayKey { return day }
        return withDeviceHealthKitValues(repository.loadDay(for: dateKey, todayKey: todayKey))
    }

    // MARK: - Day rollover

    /// Advances the store's notion of "today" to `newKey` and swaps the in-memory `day` to that day's
    /// persisted content (an existing row — e.g. the widget or another device already wrote one — else a
    /// fresh empty `FernletDay(date: newKey)`). The store is built once at launch with `todayKey` pinned,
    /// so without this a process that stays resident across local midnight keeps filing "today" under the
    /// launch day.
    ///
    /// The caller MUST persist the outgoing in-memory state first — the app-side facade flushes its
    /// pending snapshot save so the outgoing `day` (plus `recentMeals`, etc.) is written under the OLD key
    /// before it advances. This method performs NO save itself; it only re-keys + reloads. No-op (returns
    /// false) when already on `newKey`.
    public func advanceCurrentDay(to newKey: String) -> Bool {
        assert(!newKey.isEmpty, "day key required")
        guard newKey != todayKey else { return false }
        // Load the new day's persisted content keyed as its own today (a brand-new day resolves to an
        // empty FernletDay). Read it BEFORE re-keying so `day.date` stays consistent with `todayKey`.
        let freshDay = withDeviceHealthKitValues(repository.loadDay(for: newKey, todayKey: newKey))
        todayKey = newKey
        day = freshDay
        exerciseCallPriorDays = nil
        return true
    }

    // MARK: - WorkoutSync (pure)

    /// Whether any day in history contains a workout with this Fernlet id — the dedup guard
    /// for HealthKit reconciliation.
    public func workoutExists(id: UUID) -> Bool {
        loadDays().values.contains { day in
            day.workouts.contains { $0.id == id }
        }
    }

    /// Whether any day in history contains a workout stamped with this Apple Health UUID, so
    /// an already-linked sample is never imported twice.
    public func workoutExists(healthKitUUID: UUID) -> Bool {
        loadDays().values.contains { day in
            day.workouts.contains { $0.healthKitUUID == healthKitUUID }
        }
    }

    /// Stamps a workout row with its Apple Health UUID. Both callers stamp a Fernlet-*authored* sample —
    /// `WorkoutHealthKitSync.saveIfAuthorized` after our own save, and `reconcileWorkouts` when our own
    /// sample returns through the observer carrying our `fernlet.workoutID` — so this also marks the row
    /// `healthKitAuthored`, the provenance that lets the store allow remove/edit (and manage the Health
    /// copy) while still refusing true imports. A safe no-op when the workout isn't found (e.g. it was
    /// removed while its save was in flight).
    public func setWorkoutHealthKitUUID(workoutID: UUID, hkUUID: UUID, date: String) {
        batchSnapshotPersistence {
            if date == todayKey {
                if let index = day.workouts.firstIndex(where: { $0.id == workoutID }) {
                    day.workouts[index].healthKitUUID = hkUUID
                    day.workouts[index].healthKitAuthored = true
                    return
                }
            } else {
                let targetDay = repository.loadDay(for: date, todayKey: todayKey)
                if targetDay.workouts.contains(where: { $0.id == workoutID }) {
                    let stamped = mutatePastDay(date) { day in
                        if let index = day.workouts.firstIndex(where: { $0.id == workoutID }) {
                            day.workouts[index].healthKitUUID = hkUUID
                            day.workouts[index].healthKitAuthored = true
                        }
                    }
                    if !stamped {
                        FernletAuditLog.log("diary.workoutHealthKitUUID.saveFailed", context: ["date": date])
                    }
                    return
                }
            }

            if let index = day.workouts.firstIndex(where: { $0.id == workoutID }) {
                day.workouts[index].healthKitUUID = hkUUID
                day.workouts[index].healthKitAuthored = true
                return
            }

            for (dateKey, pastDay) in repository.loadAllDays() where dateKey != todayKey {
                guard pastDay.workouts.contains(where: { $0.id == workoutID && $0.healthKitUUID == nil }) else { continue }
                let stamped = mutatePastDay(dateKey) { targetDay in
                    if let index = targetDay.workouts.firstIndex(where: { $0.id == workoutID && $0.healthKitUUID == nil }) {
                        targetDay.workouts[index].healthKitUUID = hkUUID
                        targetDay.workouts[index].healthKitAuthored = true
                    }
                }
                if !stamped {
                    FernletAuditLog.log("diary.workoutHealthKitUUID.saveFailed", context: ["date": dateKey])
                }
                return
            }
        }
    }

    // MARK: - Day mutation workhorse

    /// R7: consumes a day-write verdict where the calling mutator's own signature has no failure
    /// channel (`setSleep`, `planRecipe`, …). Today's write cannot fail; a PAST-day write is a
    /// repository round trip that can, and a dropped `false` is an edit the user watched land in
    /// the UI and never reached disk. Recovery is the next write of the same day — this is the
    /// line that makes the miss diagnosable in the meantime.
    private func noteDayWrite(_ didWrite: Bool, operation: String, date: String) {
        guard !didWrite else { return }
        FernletAuditLog.log("diary.mutateDay.saveFailed", context: ["operation": operation, "date": date])
    }


    /// Mutates the day for the given date key — the single write seam every per-day content
    /// mutation funnels through. Today mutates the in-memory ``day`` and schedules a snapshot
    /// save; past dates round-trip through the repository (with the sealed-field strip — see
    /// `mutatePastDay`).
    /// - Returns: Whether the write succeeded (always true for today).
    ///   Not discardable (R7): a past-day round trip can fail, and the write is the whole point.
    public func mutateDay(date: String, _ change: (inout FernletDay) -> Void) -> Bool {
        // Guard, not assert: in Release an empty key would flow into `updateDay(…, for: "")` and
        // write a CloudKit-synced `DayRecord` row keyed by the empty string. Every public per-day
        // mutator funnels through here, so this one guard covers them all.
        guard !date.isEmpty else {
            assertionFailure("date key required")
            FernletAuditLog.log("diary.mutateDay.rejected", context: ["reason": "emptyDateKey"])
            return false
        }
        if date == todayKey {
            change(&day)
            scheduleSnapshotSave()
            return true
        }
        return mutatePastDay(date, change)
    }

    /// Loads, mutates, and re-saves a past day's repository row. Every past-day write passes
    /// through `SanitizedDay` first, so sealed journal text and every HealthKit-derived value
    /// can never leak into the (potentially iCloud-synced) blob or row — see the inline note.
    ///
    /// The mutation runs on the day WITH this device's HealthKit residue overlaid, for two reasons:
    /// the strip can only recognize HealthKit's sleep hours against the context's marker (a
    /// re-submitted prefilled value would otherwise sync as "typed"), and an Apple Health workout
    /// import or deletion on a past day IS a residue change. The edited day's residue is recorded
    /// back into the cache before the strip, so nothing the strip removes is lost on this device.
    private func mutatePastDay(_ dateKey: String, _ mutate: (inout FernletDay) -> Void) -> Bool {
        guard !dateKey.isEmpty else {
            assertionFailure("date key required")
            FernletAuditLog.log("diary.mutatePastDay.rejected", context: ["reason": "emptyDateKey"])
            return false
        }
        var targetDay = withDeviceHealthKitValues(repository.loadDay(for: dateKey, todayKey: todayKey))
        mutate(&targetDay)
        // A past day's sessions feed what today called for (the exercise score's day call).
        exerciseCallPriorDays = nil
        if let store = healthKitResidueStore, !store.record(targetDay.healthKitResidue, for: dateKey) {
            // Device-local only: the synced write below still strips, so nothing leaks; the cost is
            // this day's HealthKit readings going missing on this device after a relaunch.
            PersistenceFailureAudit.record("diary.healthKitResidue.recordFailed")
        }
        // S3 privacy wall: a past-day write goes straight to the repository with NO forStorage pass.
        // SanitizedDay applies the same strip as the snapshot path — sealed journal text PLUS every
        // HealthKit-derived value — so a past-day mutation can never leak them into the
        // (iCloud-synced) blob, and updateDay structurally requires the sanitized type. This covers EVERY
        // past-day mutation (journal add/edit and any unrelated edit to a day that holds a sealed journal)
        // and self-heals legacy plaintext as past days are touched. Past-day reads re-hydrate via
        // loadDayWithDecryptedJournals; unsealed entries (ids absent from the set) keep their text,
        // matching forStorage's behaviour and the no-data-loss path for failed seals.
        let saved = repository.updateDay(
            SanitizedDay.sanitizing(targetDay, sealedJournalIDs: sealedJournalIDsHook()),
            for: dateKey, todayKey: todayKey
        )
        if !saved {
            // Audited, NOT asserted (P9 item 1): a failed past-day write is environmental — read-only
            // recovery, a Core Data fault, a complete-protection store unreadable while the device is
            // locked — so trapping here killed DEBUG builds on an ordinary runtime condition. The audit
            // is the whole record: without it the UI showed the edit, nothing was persisted, and
            // nothing explained the lost entry later. `false` propagates to the caller unchanged.
            //
            // Routed through ``PersistenceFailureAudit`` like every other environmental persistence
            // failure, and the `date` context the earlier log carried is GONE: `dateKey` is a
            // user-derived day key, and the seam's whole contract is token + error kind only. The
            // token alone plus the store's own failure record is enough to diagnose this.
            PersistenceFailureAudit.record("diary.pastDaySave.failed")
        }
        return saved
    }

    // MARK: - Snapshot / reset helpers

    /// Runs `updates`, then schedules a single snapshot save — the standard wrapper for
    /// multi-field mutations so intent stays "one logical change, one save".
    @discardableResult
    func batchSnapshotPersistence<T>(_ updates: () throws -> T) rethrows -> T {
        let result = try updates()
        scheduleSnapshotSave()
        return result
    }

    /// Resets the diary slice to defaults. The facade orchestrates the full reset (also resetting
    /// its app-only state + collaborators) and wraps this in its own `batchSnapshotPersistence`.
    public func resetDiary() {
        day = FernletDay(date: todayKey)
        settings = FernletSettings()
        exerciseCallPriorDays = nil
        recentMeals = []
        previousJournals = []
        memories = []
        goals = []
        workshop = WorkshopData()
        foodItems = []
        recipes = []
        dailyScores = []
        // This device's HealthKit body-profile import goes with the rest; the facade's wipe empties
        // the device-local cache it was loaded from.
        healthImportedBodyProfile = nil
        // Re-mint the device designer id: `resetDiary()` nulled it via the fresh `FernletSettings()`, and the
        // `localDesignerID` getter would otherwise lazily mint it (mutating observed state) the next time a
        // view body reads it — a "modifying state during view update" hazard.
        ensureLocalDesignerID()
    }

    /// Applies the diary slice of a snapshot. The facade's `apply(_:)` calls this then applies its
    /// app-only collaborators (retry queue, trust vault, journal sealing, derived signals).
    public func applyDiarySlice(_ snapshot: FernletSnapshot) {
        let existingOwnedDesignerIDs = settings.ownedDesignerIDs
        let existingLearnFrom = settings.tierTwoLearnFrom
        let existingWornDates = settings.lastWornAtByItemID
        // The snapshot's day came from a row, which never carries HealthKit values; put this
        // device's back (a remote reload must not blank today's steps and sleep).
        day = withDeviceHealthKitValues(snapshot.day)
        settings = snapshot.settings
        // UNION the owned-designer-id set rather than letting the last-writer-wins synced blob overwrite it:
        // the set is monotonic, so union-on-apply gives every device the full history of the user's ids
        // without clobbering — the fix for own-device items reading as "a friend's" after a sync.
        settings.ownedDesignerIDs.formUnion(existingOwnedDesignerIDs)
        // G9-3: the Tier-2 learn-from date is newest-wins, not last-writer-wins: a stale blob from a
        // phone that never heard of "Forget patterns" must not move the date back.
        settings.tierTwoLearnFrom = Self.newerLearnFrom(existingLearnFrom, settings.tierTwoLearnFrom)
        // The closet's worn dates are newest-wins per piece, so a stale blob can't move "Worn lately" back.
        settings.lastWornAtByItemID.merge(existingWornDates) { remote, local in max(remote, local) }
        recentMeals = snapshot.recentMeals
        previousJournals = snapshot.previousJournals
        memories = snapshot.memories
        goals = snapshot.goals
        workshop = snapshot.workshop
        foodItems = snapshot.foodItems.filter { !$0.source.isBundledReference }
        recipes = snapshot.recipes
        // R3: a synced blob must not be able to reinstate an unbounded score history. Its rows carry
        // no day summaries (they stay on the device that wrote them); put this device's back.
        dailyScores = withDeviceDaySummaries(Self.boundedDailyScores(snapshot.dailyScores),
                                             fallback: Self.daySummaries(in: dailyScores))
        // Also add this device's id + guarantee localDesignerID is non-nil, so the getter never lazily mints
        // (mutating observed state) mid-render.
        ensureLocalDesignerID()
    }

    // MARK: - Launch no-ops

    /// Deliberate no-op kept for the existing launch/UI call sites (forwarded by the facade).
    /// The deferred seeding this once gated is gone — see ``loadBundledFoodItemsForLaunch()``.
    public func markLaunchScreenDismissed() {}

    /// Deliberate no-op: the bundled food catalog is now a read-only SQLite store opened
    /// lazily by `FoodCatalog`, so there is no heavyweight seed to await at launch. Kept so
    /// the launch flow's call sites keep a stable seam.
    public func loadBundledFoodItemsForLaunch() async {}

    /// Deliberate no-op — same story as ``loadBundledFoodItemsForLaunch()``: bundled foods
    /// are never seeded into ``foodItems`` anymore.
    public func ensureBundledFoodItemsSeeded() {}
}
