import FernletSocial
import Foundation
import AIContext
import AIProviders
import LocalPersistence
import FernletFoundation
import FernletPersistence
import Observation

#if canImport(FoundationModels)
import FoundationModels
import FernletDomainModel
#endif

// MARK: - Photowall seed

/// One prepared tile for the Home photowall strip: caption, polaroid rotation, a themed color
/// index, and (optionally) the photo to render.
///
/// Built at launch by ``LaunchPreparationService`` and stored on `FernletStore.photowallSeeds`; a print
/// with no photo is filled as soon as one arrives (`FernletStore.fillEmptyHomePrints`).
struct PhotowallSeed: Identifiable {
    let id = UUID()
    let caption: String
    let rotation: Double
    let colorIndex: Int  // 0–3, mapped to themed colors in the view
    var photo: PhotowallCandidate?
    var photoID: UUID? { photo?.id }

    /// `seeds` without the photos `isStillThere` no longer finds.
    static func emptying(_ seeds: [PhotowallSeed], unless isStillThere: (PhotowallCandidate) -> Bool) -> [PhotowallSeed] {
        seeds.map { seed in
            guard let photo = seed.photo, !isStillThere(photo) else { return seed }
            var emptied = seed
            emptied.photo = nil
            return emptied
        }
    }

    /// `seeds` with `photos` put, in order, where a seed has none.
    static func filling(_ seeds: [PhotowallSeed], with photos: [PhotowallCandidate]) -> [PhotowallSeed] {
        var waiting = photos[...]
        return seeds.map { seed in
            guard seed.photo == nil, let next = waiting.popFirst() else { return seed }
            var filled = seed
            filled.photo = next
            return filled
        }
    }
}

/// The inputs a ``PhotowallPhotoRanking`` may weigh when ordering candidate friend photos:
/// selection time, current derived signals, recent activity names, and the user's favorites.
///
/// Assembled by ``LaunchPreparationService`` from live store state; rankings are free to ignore
/// any of it (the random ranking does).
struct PhotowallSelectionContext {
    let selectedAt: Date
    let derivedSignals: [DerivedSignalRecord]
    let recentActivityNames: [String]
    /// Photo IDs the user has hearted (favorited) in the friend photo feed. Weighted higher by the
    /// default ranking so hearted photos surface on the home photowall more often. Defaults to empty
    /// (uniform selection) for callers/tests that don't supply favorites.
    let favoriteIDs: Set<UUID>

    init(
        selectedAt: Date,
        derivedSignals: [DerivedSignalRecord],
        recentActivityNames: [String],
        favoriteIDs: Set<UUID> = []
    ) {
        self.selectedAt = selectedAt
        self.derivedSignals = derivedSignals
        self.recentActivityNames = recentActivityNames
        self.favoriteIDs = favoriteIDs
    }
}

/// Strategy seam for ordering friend-photo candidates for the Home photowall.
///
/// Conformers: ``RandomPhotowallPhotoRanking`` (uniform shuffle, the test-friendly baseline) and
/// ``FavoriteWeightedPhotowallPhotoRanking`` (the production default, hearted photos weighted up).
/// ``PhotowallPhotoSelector`` consumes the ranking and layers the freshness/history rules on top.
protocol PhotowallPhotoRanking {
    func rankedCandidates<Photo: Identifiable>(
        from photos: [Photo],
        context: PhotowallSelectionContext
    ) -> [Photo] where Photo.ID == UUID
}

/// The simplest ``PhotowallPhotoRanking``: a uniform shuffle that ignores the context.
///
/// Kept as an injectable baseline for tests and as the behavior favorites-weighting degrades to
/// when no photo is hearted.
struct RandomPhotowallPhotoRanking: PhotowallPhotoRanking {
    func rankedCandidates<Photo: Identifiable>(
        from photos: [Photo],
        context: PhotowallSelectionContext
    ) -> [Photo] where Photo.ID == UUID {
        _ = context
        return photos.shuffled()
    }
}

/// Pure, seedable weighted-shuffle used to order home-photowall candidates so hearted (favorited) friend
/// photos surface more often than the rest — without ever starving the non-favorites (they keep 1× weight
/// and stay reachable in every position).
///
/// Extracted from ``FavoriteWeightedPhotowallPhotoRanking`` so the favorites-weighting is
/// deterministically unit-testable under a seeded generator.
enum WeightedPhotowallOrdering {
    /// Reorders `ids` by weighted random sampling WITHOUT replacement: at each step an id in `favoriteIDs`
    /// is drawn with `favoriteWeight`× the probability of a non-favorite. Deterministic for a given
    /// `generator` state. Empty `favoriteIDs` (or a non-positive weight) degrades to a uniform shuffle; an
    /// all-favorites input is a uniform shuffle among the favorites. Every id stays reachable in every
    /// position because all weights are strictly positive.
    static func weightedOrder<R: RandomNumberGenerator>(
        ids: [UUID],
        favoriteIDs: Set<UUID>,
        favoriteWeight: Double,
        using generator: inout R
    ) -> [UUID] {
        // R5: a non-finite weight would make `total` infinite and `Double.random(in: 0..<total)` a
        // trap, so an unusable weight degrades to the uniform-shuffle default rather than crashing.
        let favoriteWeight = (favoriteWeight.isFinite && favoriteWeight > 0) ? favoriteWeight : 1
        var remaining = ids
        var result: [UUID] = []
        result.reserveCapacity(remaining.count)
        while !remaining.isEmpty {
            let weights = remaining.map { favoriteIDs.contains($0) ? favoriteWeight : 1 }
            let total = weights.reduce(0, +)
            var threshold = Double.random(in: 0..<total, using: &generator)
            var chosenIndex = remaining.count - 1
            for index in weights.indices {
                threshold -= weights[index]
                if threshold < 0 {
                    chosenIndex = index
                    break
                }
            }
            result.append(remaining.remove(at: chosenIndex))
        }
        return result
    }
}

/// The home photowall's default ranking: a weighted shuffle that surfaces hearted (favorited) friend
/// photos more often than the rest without starving them.
///
/// Favorites carry `favoriteWeight`× the draw weight of a non-favorite; with no favorites this
/// reduces to a plain uniform shuffle. The sampling itself lives in the pure, seedable
/// ``WeightedPhotowallOrdering`` helper.
struct FavoriteWeightedPhotowallPhotoRanking: PhotowallPhotoRanking {
    /// How much likelier a favorited photo is to be drawn at each step than a non-favorite. ~3× per the
    /// tester decision: favorites appear meaningfully more, others still show up.
    var favoriteWeight: Double = 3

    func rankedCandidates<Photo: Identifiable>(
        from photos: [Photo],
        context: PhotowallSelectionContext
    ) -> [Photo] where Photo.ID == UUID {
        var generator = SystemRandomNumberGenerator()
        let order = WeightedPhotowallOrdering.weightedOrder(
            ids: photos.map(\.id),
            favoriteIDs: context.favoriteIDs,
            favoriteWeight: favoriteWeight,
            using: &generator
        )
        let byID = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return order.compactMap { byID[$0] }
    }
}

/// Picks which friend-photo ids fill the Home photowall this launch: dedupes candidates, ranks
/// them via the injected ``PhotowallPhotoRanking``, prefers photos NOT shown last time, and
/// persists the new selection to `UserDefaults` as next launch's "previous" set.
///
/// The history key keeps the wall rotating across launches instead of resurfacing the same
/// photos; defaults/history-key/ranking are all injectable for tests.
struct PhotowallPhotoSelector {
    private let defaults: UserDefaults
    private let historyKey: String
    private let ranking: any PhotowallPhotoRanking

    init(
        defaults: UserDefaults = .standard,
        historyKey: String = "fernlet.homePhotowall.previousPhotoIDs",
        ranking: any PhotowallPhotoRanking = FavoriteWeightedPhotowallPhotoRanking()
    ) {
        self.defaults = defaults
        self.historyKey = historyKey
        self.ranking = ranking
    }

    /// The ids ``selectPhotos(from:count:context:keeping:)`` picks.
    func selectPhotoIDs<Photo: Identifiable>(
        from photos: [Photo],
        count: Int,
        context: PhotowallSelectionContext
    ) -> [UUID] where Photo.ID == UUID {
        selectPhotos(from: photos, count: count, context: context).map(\.id)
    }

    /// Picks up to `count` of `photos`. `keeping` is what the wall already shows, remembered with the new
    /// picks as this launch's set.
    func selectPhotos<Photo: Identifiable>(
        from photos: [Photo],
        count: Int,
        context: PhotowallSelectionContext,
        keeping: [UUID] = []
    ) -> [Photo] where Photo.ID == UUID {
        guard count > 0 else { return [] }
        let previousIDs = previousPhotoIDs()
        let uniquePhotos = photos.reduce(into: [Photo]()) { result, photo in
            if !result.contains(where: { $0.id == photo.id }) {
                result.append(photo)
            }
        }
        let ranked = ranking.rankedCandidates(from: uniquePhotos, context: context)
        let fresh = ranked.filter { !previousIDs.contains($0.id) }
        let previous = ranked.filter { previousIDs.contains($0.id) }
        let selected = Array((fresh + previous).prefix(count))
        defaults.set((keeping + selected.map(\.id)).map(\.uuidString), forKey: historyKey)
        return selected
    }

    private func previousPhotoIDs() -> Set<UUID> {
        Set((defaults.stringArray(forKey: historyKey) ?? []).compactMap(UUID.init(uuidString:)))
    }
}

// MARK: - Launch preparation service

/// The second-stage launch pipeline: everything ``ContentView`` runs between "store loaded" and
/// "main interface visible", behind the companion launch screen.
///
/// `prepare(store:)` reconciles guided-workout and cooking runs from the app-group container
/// (Lock Screen / Siri actions made while the app was gone), sweeps stranded plaintext data-export
/// files, builds the photowall seeds (via ``PhotowallPhotoSelector``), generates the companion
/// thought (Foundation Models with a deterministic signal-based fallback, waiting at most
/// ``companionThoughtBudget``), and backfills workouts from Health — then flips `isDone` after a
/// minimum display time. The missing day summaries are written AFTER that, in the background
/// (`backfillDaySummaries(for:)`: once per calendar day, at most ``daySummaryBackfillPerRunCap``
/// tries whether they succeed or not, ambient-tier AI with an intentionally empty fallback), so the
/// launch screen never waits on them (state-machine map 2026-11-30, `launch-ai#0`; owner's pick). All
/// AI calls route through `FernletAIGate` and are recorded to `AIAuditLog`. @MainActor + @Observable:
/// `isDone`/`statusMessage` drive the launch UI.
@MainActor
@Observable
final class LaunchPreparationService {
    /// Set once `prepare(store:)` finishes; `ContentView` cross-fades to the main interface on it.
    private(set) var isDone = false
    /// The rotating status line the launch screen shows while preparation runs.
    private(set) var statusMessage = initialStatusMessage
    private let photowallPhotoSelector: PhotowallPhotoSelector
    /// The one background day-summary backfill, started after the launch screen goes. R3: at most one.
    @ObservationIgnored private var daySummaryBackfill: Task<Void, Never>?

    /// The first status line, shared with `FernletStoreLoader` so both launch phases open on the
    /// same message. Resolved here: the launch screen draws status lines with `Text(String)`.
    static var initialStatusMessage: String {
        String(localized: "launch.status.checkingIn", defaultValue: "Checking in with your body...",
               comment: "Launch screen status line while Fernlet opens (the first one shown)")
    }

    init(photowallPhotoSelector: PhotowallPhotoSelector? = nil) {
        self.photowallPhotoSelector = photowallPhotoSelector ?? PhotowallPhotoSelector()
    }

    /// The backfill ends with the service (the memory wall's ML1); it captures the service weakly,
    /// so this only stops a running backfill outliving it.
    isolated deinit {
        daySummaryBackfill?.cancel()
    }

    /// Runs the whole preparation pass once (re-entry is a no-op via `isDone`); called from
    /// `ContentView`'s launch task. Holds the launch screen for a ~1.4 s minimum so the status
    /// text settles instead of flashing.
    func prepare(store: FernletStore) async {
        guard !isDone else { return }

        let startedAt = Date()
        statusMessage = Self.initialStatusMessage
        await Task.yield()

        // The guided-workout run now survives a kill in the app-group container. Reconcile it: a finish
        // made from the Lock Screen is logged, an abandoned (long-untouched) run is retired, a live run
        // is adopted (resumable from the Move-root card). If nothing is active, reconcile also retires
        // any orphaned activity still on screen.
        store.reconcileGuidedRunFromAppGroup()

        // Same discipline for the cooking runner: a Next/Finish made from the Lock Screen / Siri while the
        // app was gone must be picked up at launch, and an abandoned or finished cook must be retired here
        // — otherwise an orphan cooking Live Activity lingers until the OS cap when relaunch lands anywhere
        // but the Food tab. Cheap and independent of which tab is on screen (mirrors the guided call).
        store.reconcileCookingRunFromAppGroup()

        // A plaintext "export my data" dump is written to tmp/ for the share sheet and purged when the
        // sheet closes — but a kill/crash/jettison mid-share leaves the full decrypted dump on disk. Launch
        // is a point where no share can be in flight, so sweep any survivor here (belt-and-braces with the
        // pre-write sweep in writeDataExportFile()).
        // R7: a failed sweep leaves a full plaintext dump on disk, so it is named rather than
        // assumed. Launch continues — the pre-write sweep and "Delete everything" both cover it.
        if !store.purgeDataExports() {
            FernletAuditLog.log("privacy.export.purgeFailed", context: ["site": "launch"])
        }

        // HealthKit values an older build left in synced rows leave iCloud now (once per device),
        // BEFORE the summary backfill and the workout backfill below read or write any day. Kept on
        // this device only while HealthKit is enabled — a user who opted out keeps them nowhere.
        store.scrubLegacySyncedHealthKitValuesIfNeeded(
            captureEnabled: StoragePreferencesStore.currentPreferences().healthKitMasterEnabled
        )

        // Keep launch work deterministic and cheap so the first screen can animate.
        store.photowallSeeds = buildPhotowallSeeds(store: store)
        statusMessage = String(localized: "launch.status.readingPatterns", defaultValue: "Reading your recent patterns...",
                               comment: "Launch screen status line while Fernlet opens (second)")
        store.storeCompanionThought(await generateCompanionThought(for: store))
        await store.backfillWorkoutsFromHealthIfNeeded()
        // After the workout backfill, so stair minutes and swims Health just imported count.
        await store.refreshSillyStats()

        // Cycle status messages while async work runs.
        Task { @MainActor in
            // `Task.sleep` throws only on cancellation, and a cancelled cycler must stop mutating
            // `statusMessage` — returning IS the recovery.
            do { try await Task.sleep(for: .seconds(0.55)) } catch { return }
            guard !isDone else { return }
            statusMessage = String(localized: "launch.status.preparingSummary", defaultValue: "Preparing your day summary...",
                                   comment: "Launch screen status line while Fernlet opens (third)")
            do { try await Task.sleep(for: .seconds(0.55)) } catch { return }
            guard !isDone else { return }
            statusMessage = String(localized: "launch.status.gettingReady", defaultValue: "Getting Fernlet ready...",
                                   comment: "Launch screen status line while Fernlet opens (the last one shown)")
        }

        // Minimum display time so the status text has time to settle.
        let elapsed = Date().timeIntervalSince(startedAt)
        let minimumSeconds = 1.4
        if elapsed < minimumSeconds {
            do {
                try await Task.sleep(for: .seconds(minimumSeconds - elapsed))
            } catch {
                // `Task.sleep` throws only CancellationError: the launch task was torn down. Fall
                // through and still set `isDone` below — a re-fired `.task` must not re-run
                // reconcile/backfill.
            }
        }

        isDone = true
        StartupTiming.endAppLaunch()
        // After the launch screen: summaries of past days are not something the first screen shows,
        // and each one is a model call (launch-ai#0 kept launch waiting on up to ~30 of them).
        startDaySummaryBackfill(for: store)
    }

    /// Starts the background day-summary backfill once per service.
    private func startDaySummaryBackfill(for store: FernletStore) {
        guard daySummaryBackfill == nil else { return }
        daySummaryBackfill = Task { @MainActor [weak self] in
            await self?.backfillDaySummaries(for: store)
        }
    }

    // MARK: - Photowall

    private func buildPhotowallSeeds(store: FernletStore) -> [PhotowallSeed] {
        let categories = Array(
            Set(store.memories.suffix(30).map { $0.category.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) })
        ).filter { $0.count >= 3 }.sorted()

        // The fallback captions are display words (drawn on the Home polaroids and read by nothing
        // else), so they resolve here. The memory categories ahead of them are stored tokens drawn as
        // they are — a known residual of the Spanish round.
        let defaults = [
            String(localized: "photowall.caption.morning", defaultValue: "morning",
                   comment: "Home photo wall: a polaroid's handwritten caption when no memory names it. Lower-case, like a scribbled label."),
            String(localized: "photowall.caption.meal", defaultValue: "meal",
                   comment: "Home photo wall: a polaroid's handwritten caption when no memory names it. Lower-case, like a scribbled label."),
            String(localized: "photowall.caption.movement", defaultValue: "movement",
                   comment: "Home photo wall: a polaroid's handwritten caption when no memory names it. Lower-case, like a scribbled label."),
            String(localized: "photowall.caption.moment", defaultValue: "moment",
                   comment: "Home photo wall: a polaroid's handwritten caption when no memory names it. Lower-case, like a scribbled label."),
        ]
        let captions = Array((categories + defaults).prefix(4))
        let candidates = store.photowallCandidates()
        let selected = photowallPhotoSelector.selectPhotos(
            from: candidates, count: FernletStore.homePrintCount,
            context: store.photowallContext(favorites: candidates))

        let rotations: [Double] = [-3, 2, -1, 3]
        return (0..<FernletStore.homePrintCount).map { i in
            PhotowallSeed(
                caption: i < captions.count ? captions[i] : defaults[i % defaults.count],
                rotation: rotations[i],
                colorIndex: i,
                photo: selected.indices.contains(i) ? selected[i] : nil
            )
        }
    }

    // MARK: - Day summary

    /// Most day-summary TRIES in one run, successful or not. Each try is an ambient model call that
    /// charges the daily budget; on a first launch over a long history an uncapped backfill would burn
    /// straight to the sleepy floor before the user does anything. Capping per run spreads the burn
    /// across days (the once-per-day gate resumes tomorrow) so a fresh install's early mornings keep a
    /// live budget for the user's own taps. Failed and rejected tries count too (launch-ai#0): when
    /// only successes counted, a run whose calls kept failing went on until the gate hit sleepy.
    static let daySummaryBackfillPerRunCap = 10

    /// Generates day summaries for logged days (except today) missing one, most recent first, at most
    /// ``daySummaryBackfillPerRunCap`` tries. Runs in the background after the launch screen goes
    /// (``startDaySummaryBackfill(for:)``), at most once per calendar day per device (first open after
    /// midnight): the day is marked BEFORE the first try, so a kill mid-run does not repeat today's
    /// tries; remaining days are picked up on later days. Stops early once an ambient call could not
    /// be dispatched (AI off, the device, the sleepy band), a duress decoy is on screen (it must not
    /// change the real days' summaries), or "Delete everything" or the app-lock reset has begun (no
    /// summary of a wiped day is written back). When Foundation Models is unavailable the day's slot
    /// is intentionally left empty (spec) rather than filled with deterministic fallback text.
    /// Summaries stay on the device that wrote them (2026-10-15), so this is also how a new device or
    /// a restore gets its own.
    private func backfillDaySummaries(for store: FernletStore) async {
        let todayKey = store.todayKey
        if UserDefaults.standard.string(forKey: Self.daySummaryRunKeyDefault) == todayKey { return }
        UserDefaults.standard.set(todayKey, forKey: Self.daySummaryRunKeyDefault)

        let dayKeys = store.loadDays().keys
            .filter { $0 != todayKey }
            .sorted(by: >)
        // "Delete everything" and the app-lock reset move this epoch first thing; a backfill that saw
        // it move must not write a summary of a day that is gone.
        let startEpoch = store.sealedBackupWorkEpoch
        let mayWrite = {
            !Task.isCancelled && !store.duressSessionActive && !store.deleteAllInProgress
                && store.sealedBackupWorkEpoch == startEpoch
        }
        await Self.runDaySummaryBackfill(
            dayKeys: dayKeys,
            cap: Self.daySummaryBackfillPerRunCap,
            dayNeedingSummary: { key in
                if let existing = store.dailyScores.first(where: { $0.dateKey == key })?.daySummaryText,
                   !existing.isEmpty { return nil }
                // The prompt does not see a value read from HealthKit (sleep hours, imported workout
                // names). The rule dates from when the summary rode the synced score history; since
                // 2026-10-15 it stays on this device, and the conservative prompt is kept — the day's
                // own logs are enough for a warm observation.
                let day = store.loadDay(for: key).strippingHealthKitValues()
                return day.meals.isEmpty && day.workouts.isEmpty ? nil : day
            },
            shouldStop: {
                !mayWrite() || !store.aiGate.canDispatch(tier: .standard, userInvoked: false)
            },
            mayStore: mayWrite,
            summarize: { [weak self] day in await self?.makeDaySummaryText(for: day, store: store) },
            store: { summary, key in store.storeDaySummary(summary, for: key) }
        )
    }

    /// The backfill loop over injected seams, so the try cap is pinned without a model. Walks
    /// `dayKeys` in order; a day `dayNeedingSummary` answers nil for is skipped without a try. Every
    /// other day is one try, counted whether `summarize` answers or not; a non-empty answer is stored.
    /// Checks `shouldStop` before each try, and `mayStore` before storing an answer: the backfill runs
    /// beside the person, so a wipe or a decoy can begin while a model call is out, and that answer
    /// is dropped and the run ends.
    ///
    /// - Returns: The number of tries made (at most `cap`).
    @discardableResult
    static func runDaySummaryBackfill(
        dayKeys: [String],
        cap: Int,
        dayNeedingSummary: (String) -> FernletDay?,
        shouldStop: () -> Bool,
        mayStore: () -> Bool,
        summarize: (FernletDay) async -> String?,
        store: (String, String) -> Void
    ) async -> Int {
        guard cap > 0 else { return 0 }
        var tries = 0
        for key in dayKeys {
            guard tries < cap, !shouldStop() else { break }
            guard let day = dayNeedingSummary(key) else { continue }
            tries += 1
            // A nil summary leaves the slot empty on purpose (FM unavailable or the try failed).
            guard let summary = await summarize(day), !summary.isEmpty else { continue }
            guard mayStore() else { break }
            store(summary, key)
        }
        return tries
    }

    private func makeDaySummaryText(for day: FernletDay, store: FernletStore) async -> String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), isFoundationModelAvailable, store.settings.aiStatus != .off {
            let language = AIPromptLanguage.forApp(addressing: store.effectiveUserProfile.sex.termOfAddress)
            return await foundationModelsDaySummary(for: day, gate: store.aiGate, language: language)
        }
        #endif
        // Spec: leave the day-summary slot empty when Foundation Models is unavailable.
        return nil
    }

    // MARK: - Companion thought

    /// The longest the launch screen waits for the on-device companion thought before it uses the
    /// deterministic line (launch-ai#0, owner's pick 2026-11-30). The late call is cancelled.
    static let companionThoughtBudget: Duration = .seconds(3)

    private func generateCompanionThought(for store: FernletStore) async -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), isFoundationModelAvailable, store.settings.aiStatus != .off {
            let thought = await MealResolutionService.withinBudget(
                Self.companionThoughtBudget, timeoutEvent: "launch.companionThought.timedOut"
            ) { [weak self] in
                await self?.foundationModelsThought(for: store)
            }
            if let thought { return thought }
        }
        #endif
        return deterministicThought(for: store)
    }

    private func deterministicThought(for store: FernletStore) -> String {
        Self.deterministicThought(for: store.derivedSignals)
    }

    /// The companion thought when the on-device model does not run. Static so it is testable.
    ///
    /// Rest first: marking today unwell forces readiness to `"needs rest"` (spec §6a), and the line
    /// is Home's own (`SignalPresentation.restDayThought`), so the launch thought and the Home
    /// fallback can never disagree about what an unwell day hears.
    ///
    /// The signal names and values compared here are the frozen derived-signal vocabulary
    /// (`LocalizationBoundaryTests` part D) and stay English; only the returned line is display copy,
    /// resolved through ``fallbackThought(_:)``. The thought is transient (never persisted).
    static func deterministicThought(for signals: [DerivedSignalRecord]) -> String {
        if signals.first(where: { $0.signalName == "intensityReadiness" })?.value == "needs rest" {
            return SignalPresentation.restDayThought
        }
        if let energy = signals.first(where: { $0.signalName == "energyTrend" }) {
            if energy.value == "low" { return fallbackThought(.energyLow) }
            if energy.value == "rising" { return fallbackThought(.energyRising) }
        }
        if let mood = signals.first(where: { $0.signalName == "moodTrend" }) {
            if mood.value == "needs gentleness" { return fallbackThought(.moodNeedsGentleness) }
            if mood.value == "improving" { return fallbackThought(.moodImproving) }
        }
        if let readiness = signals.first(where: { $0.signalName == "intensityReadiness" }) {
            if readiness.value == "ready for light" { return fallbackThought(.readyForLight) }
        }
        if let eating = signals.first(where: { $0.signalName == "eatingPattern" }) {
            if eating.value == "light" { return fallbackThought(.eatingLight) }
        }
        return fallbackThought(.ordinary)
    }

    /// The deterministic companion thoughts, one per signal reading ``deterministicThought(for:)``
    /// answers (the rest-day line is Home's own).
    enum FallbackThought {
        case energyLow, energyRising, moodNeedsGentleness, moodImproving, readyForLight, eatingLight, ordinary
    }

    /// The localized line for one fallback thought.
    static func fallbackThought(_ thought: FallbackThought) -> String {
        switch thought {
        case .energyLow:
            String(localized: "companion.thought.energyLow", defaultValue: "Energy has been low lately. Rest counts as care.",
                   comment: "Companion thought bubble (no on-device AI): the user's energy has been low recently")
        case .energyRising:
            String(localized: "companion.thought.energyRising", defaultValue: "Something has been building. Notice the upward pull.",
                   comment: "Companion thought bubble (no on-device AI): the user's energy has been rising")
        case .moodNeedsGentleness:
            String(localized: "companion.thought.moodNeedsGentleness", defaultValue: "Some harder days in the window. Notice what is still steady.",
                   comment: "Companion thought bubble (no on-device AI): the recent days held some harder moods")
        case .moodImproving:
            String(localized: "companion.thought.moodImproving", defaultValue: "The mood trend has been moving upward. Quiet progress.",
                   comment: "Companion thought bubble (no on-device AI): the user's mood has been improving")
        case .readyForLight:
            String(localized: "companion.thought.readyForLight", defaultValue: "Today looks like a day to move gently and restore.",
                   comment: "Companion thought bubble (no on-device AI): today suits light movement")
        case .eatingLight:
            String(localized: "companion.thought.eatingLight", defaultValue: "Nutrition has been lighter lately. One nourishing meal is enough.",
                   comment: "Companion thought bubble (no on-device AI): the user has been eating less recently")
        case .ordinary:
            String(localized: "companion.thought.ordinary", defaultValue: "A few ordinary care notes are here. Keep the day simple.",
                   comment: "Companion thought bubble (no on-device AI): nothing stands out in the recent signals")
        }
    }

    /// The signals the on-device companion-thought prompt sees: every record that is not
    /// "insufficient data" (none at all means the model does not run), at most three, with a
    /// `"needs rest"` readiness moved to the FRONT.
    ///
    /// Readiness is fifth in the factory's order, so on a day the user marked unwell the plain
    /// `prefix(3)` this replaces dropped it — the model was asked to muse on "energy rising" for
    /// someone who had just said they were unwell. Lives outside the `#if canImport(FoundationModels)`
    /// block so it is testable on any host.
    static func thoughtPromptSignals(_ signals: [DerivedSignalRecord]) -> [DerivedSignalRecord] {
        let usable = signals.filter { $0.value != "insufficient data" }
        let isRest: (DerivedSignalRecord) -> Bool = { $0.signalName == "intensityReadiness" && $0.value == "needs rest" }
        let ordered = usable.filter(isRest) + usable.filter { !isRest($0) }
        return Array(ordered.prefix(3))
    }

    // MARK: - Foundation Models

    private var isFoundationModelAvailable: Bool {
        FoodSelectionAvailability.isFoundationModelAvailable
    }

    /// Device-local (not synced) UserDefaults key gating the once-per-day day-summary backfill.
    private static let daySummaryRunKeyDefault = "fernlet.daySummary.lastRunKey"

    /// Forgets the last day the backfill ran — the "Delete everything" funnel's call (G3, 2026-11-13).
    /// The key is a date the app was used, and it outlived every day it described. Post-wipe the
    /// backfill simply runs once more over an empty store. A plain removal has no failure signal.
    static func clearDaySummaryRunMarker() {
        UserDefaults.standard.removeObject(forKey: daySummaryRunKeyDefault)
    }

    /// Runaway bound on a generated day summary (~70 words). The prompt asks for "under 50 words";
    /// this is not a word-count enforcer, it is the ceiling past which the reply is treated as a
    /// fallback rather than a summary. Deliberately not a truncation: half a sentence in the
    /// journal slot reads as a bug, and the deterministic blurb reads as the app.
    nonisolated static let maxDaySummaryCharacters = 500

    /// Trims a model reply and rejects an empty or runaway one, returning nil for both — the
    /// caller records `.fellBack` and the deterministic blurb takes the slot.
    ///
    /// Lives outside the `#if canImport(FoundationModels)` block so the bound is testable on any
    /// host, and so the ceiling cannot drift with the availability of the framework.
    nonisolated static func boundedDaySummary(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard trimmed.count <= maxDaySummaryCharacters else { return nil }
        return trimmed
    }

    /// The day summary's session instructions — then, outside English, the line saying which
    /// language to write in and how to address the person (`AIPromptLanguage.replyInstruction`):
    /// the summary is stored and drawn on the day review, so it is in the person's language.
    /// Outside the `#if` so a test can pin the English bytes and the Spanish line on any host.
    nonisolated static func daySummaryInstructions(for payload: DaySummaryPayload) -> String {
        AIPromptLanguage.joined(
            "You write brief warm wellness day summaries for a companion app called Fernlet. Under 50 words. No advice. No lists. Warm observation only.",
            payload.promptLanguage.replyInstruction
        )
    }

    /// The companion thought's session instructions, with the reply-language line outside English
    /// (see ``daySummaryInstructions(for:)``): the thought is drawn on Home.
    nonisolated static func thoughtInstructions(for payload: CompanionThoughtPayload) -> String {
        AIPromptLanguage.joined(
            "You write one-sentence gentle observations for a wellness companion called Fernlet. Under 20 words. No advice. Just warm noticing. You have honest behavioral context about the user — use it to write something that resonates, not something generic.",
            payload.promptLanguage.replyInstruction
        )
    }

    #if canImport(FoundationModels)
    /// Day summary is an AMBIENT/background task (`standard` tier, runs at launch) → `userInvoked:
    /// false`. In the sleepy band it takes the deterministic path (an empty slot, per spec).
    @available(iOS 26.0, *)
    private func foundationModelsDaySummary(
        for day: FernletDay, gate: FernletAIGate, language: AIPromptLanguage
    ) async -> String? {
        let sleep = day.sleep
        let sleepHours = sleep?.hours
        let payload = DaySummaryPayload(
            mealNames: day.meals.prefix(5).map(\.name),
            workoutNames: day.workouts.prefix(3).map(\.name),
            // `rawValue`, not `label`: these two fields are PROMPT VOCABULARY, and `label` is now
            // a localized display string. Left as `.label` the on-device model would receive a
            // German or French mood word inside otherwise-English instructions on a non-English
            // device — degraded output with no error, no log, and no failing test (in an English
            // run `label == rawValue.capitalized`, so a test would be green exactly when the bug is
            // live). The change is byte-neutral today for the same reason.
            sleepQualityLabel: sleep.map { $0.quality.rawValue.lowercased() },
            sleepHours: sleepHours,
            journalTagLabel: day.journals.last?.tag.rawValue.lowercased(),
            promptLanguage: language
        )
        let auditKind = payload.payloadKind; let auditFields = payload.includedFieldNames

        var dataParts: [String] = []
        let mealLine = payload.mealNames.joined(separator: ", ")
        let workoutLine = payload.workoutNames.joined(separator: ", ")
        let sleepDesc: String = {
            guard let label = payload.sleepQualityLabel else { return "" }
            let hours = sleepHours.map { String(format: "%.1f", $0) + " hrs" } ?? ""
            return [label, hours].filter { !$0.isEmpty }.joined(separator: " ")
        }()
        if !mealLine.isEmpty { dataParts.append("meals: \(mealLine)") }
        if !workoutLine.isEmpty { dataParts.append("workouts: \(workoutLine)") }
        if !sleepDesc.isEmpty { dataParts.append("sleep: \(sleepDesc)") }
        if let tag = payload.journalTagLabel, !tag.isEmpty { dataParts.append("feeling: \(tag)") }
        guard !dataParts.isEmpty else { return nil }
        // Ambient: route + charge one call. A fallback (sleepy/resting/incapable) leaves the slot empty.
        guard let destination = gate.dispatch(tier: .standard, userInvoked: false) else { return nil }

        let prompt = """
        Write a brief day summary (under 50 words) for a wellness app called Fernlet.
        Data: \(dataParts.joined(separator: "; ")).
        Tone: warm, calm, non-judgmental. A single short paragraph. No lists. No advice. Just warm observation.
        """
        do {
            let session = LanguageModelSession(instructions: Self.daySummaryInstructions(for: payload))
            // ai-provider-call#2 (owner's pick 2026-12-01): a stalled summary counts as one of today's
            // tries after 30 s instead of holding the backfill.
            let response = try await AIModelDeadline.run(AIModelDeadline.background) {
                try await session.respond(to: prompt)
            }
            let text = Self.boundedDaySummary(response.content)
            await AIAuditLog.shared.record(
                payloadKind: auditKind,
                destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: auditFields,
                outcome: text == nil ? .fellBack : .succeeded
            )
            return text
        } catch {
            await AIAuditLog.shared.record(
                payloadKind: auditKind,
                destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: auditFields,
                outcome: AIAuditOutcome.fromModelError(error)
            )
            return nil
        }
    }

    @available(iOS 26.0, *)
    private func foundationModelsThought(for store: FernletStore) async -> String? {
        let signals = Self.thoughtPromptSignals(store.derivedSignals)
        guard !signals.isEmpty else { return nil }

        let signalSummaries = signals.map { AISignalSummary(signalName: $0.signalName, value: $0.value) }
        // Prompt vocabulary — the frozen token, never the localized label (see the day-summary
        // payload above for why).
        let journalTag = store.day.journals.last?.tag.rawValue.lowercased() ?? ""
        let filteredMemory = MemoryAgent.filteredContext(
            from: store.tierTwoMemories,
            destinedFor: "companion-thought",
            maxChars: 400
        )
        let payload = CompanionThoughtPayload(
            signalSummaries: Array(signalSummaries),
            journalTagLabel: journalTag.isEmpty ? nil : journalTag,
            filteredMemorySummary: filteredMemory,
            promptLanguage: AIPromptLanguage.forApp(addressing: store.effectiveUserProfile.sex.termOfAddress)
        )
        let auditKind = payload.payloadKind; let auditFields = payload.includedFieldNames
        let auditMemoryChars = filteredMemory.count

        // Thought bubble is an AMBIENT, memory-adjacent `light` task (journal/memory context stays
        // on-device — `light` never escalates) → `userInvoked: false`. In the sleepy band it takes the
        // deterministic thought path.
        guard let destination = store.aiGate.dispatch(tier: .light, userInvoked: false) else { return nil }

        let signalLine = signalSummaries.map { "\($0.signalName): \($0.value)" }.joined(separator: ", ")
        var contextParts = [signalLine]
        if let tag = payload.journalTagLabel { contextParts.append("today feeling: \(tag)") }
        if !payload.filteredMemorySummary.isEmpty { contextParts.append("user pattern: \(payload.filteredMemorySummary)") }

        let prompt = """
        Write one brief gentle observation (under 20 words) for a wellness companion called Fernlet.
        Context: \(contextParts.joined(separator: "; ")).
        Write only the observation — no quotes, no attribution. Warm and honest.
        """
        do {
            let session = LanguageModelSession(instructions: Self.thoughtInstructions(for: payload))
            let response = try await session.respond(to: prompt)
            // launch-ai#1 (owner's pick 2026-12-01): at most 140 characters and no diagnostic words,
            // else the fixed thought; a rejected reply is audited as a fallback.
            let text = CompanionThoughtPolicy.accepted(response.content)
            await AIAuditLog.shared.record(
                payloadKind: auditKind,
                destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: auditFields,
                memorySummaryCharCount: auditMemoryChars,
                outcome: text == nil ? .fellBack : .succeeded
            )
            return text
        } catch {
            await AIAuditLog.shared.record(
                payloadKind: auditKind,
                destination: destination,
                modelIdentifier: AIAuditEntry.onDeviceFoundationModel,
                includedFields: auditFields,
                memorySummaryCharCount: auditMemoryChars,
                outcome: AIAuditOutcome.fromModelError(error)
            )
            return nil
        }
    }
    #endif
}
