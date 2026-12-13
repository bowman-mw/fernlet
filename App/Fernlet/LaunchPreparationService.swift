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
/// minimum display time. Past days' missing scores are saved AFTER that, in the background
/// (`backfillDayScores(for:)`: once per calendar day, at most ``dayScoreBackfillPerRunCap`` days), so
/// the launch screen never waits on them (state-machine map 2026-11-30, `launch-ai#0`). The AI call
/// routes through `FernletAIGate` and is recorded to `AIAuditLog`. @MainActor + @Observable:
/// `isDone`/`statusMessage` drive the launch UI.
@MainActor
@Observable
final class LaunchPreparationService {
    /// Set once `prepare(store:)` finishes; `ContentView` cross-fades to the main interface on it.
    private(set) var isDone = false
    /// The rotating status line the launch screen shows while preparation runs.
    private(set) var statusMessage = initialStatusMessage
    private let photowallPhotoSelector: PhotowallPhotoSelector
    /// The one background pass over past days' scores, started after the launch screen goes. R3: at most one.
    @ObservationIgnored private var dayScoreBackfill: Task<Void, Never>?

    /// The first status line, shared with `FernletStoreLoader` so both launch phases open on the
    /// same message. Resolved here: the launch screen draws status lines with `Text(String)`.
    static var initialStatusMessage: String {
        String(localized: "launch.status.checkingIn", defaultValue: "Checking in with your body...",
               comment: "Launch screen status line while Fernlet opens (the first one shown)")
    }

    init(photowallPhotoSelector: PhotowallPhotoSelector? = nil) {
        self.photowallPhotoSelector = photowallPhotoSelector ?? PhotowallPhotoSelector()
    }

    /// The pass ends with the service (the memory wall's ML1); it captures the service weakly, so this
    /// only stops a running pass outliving it.
    isolated deinit {
        dayScoreBackfill?.cancel()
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
        // BEFORE the score pass and the workout backfill below read or write any day. Kept on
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
        // After the launch screen: neither is something the first screen shows.
        store.removeRetiredDaySummaryFile()
        startDayScoreBackfill(for: store)
    }

    /// Starts the background pass that saves past days' scores, once per service.
    private func startDayScoreBackfill(for store: FernletStore) {
        guard dayScoreBackfill == nil else { return }
        dayScoreBackfill = Task { @MainActor [weak self] in
            await self?.backfillDayScores(for: store)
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

    // MARK: - Past days' scores

    /// Most past days scored and saved in one run. Scoring reads the whole day on the main actor, so a
    /// first launch over a long history is spread over several days, newest first.
    static let dayScoreBackfillPerRunCap = 10

    /// Saves the score of logged days (except today) that have none, most recent first, at most
    /// ``dayScoreBackfillPerRunCap`` of them: the rows the cycle trends, the data export and the
    /// trainer export read. Runs in the background after the launch screen goes, at most once per
    /// calendar day per device. Plain arithmetic, no AI: these rows used to be saved beside the AI day
    /// summaries, which ended 2026-12-12, so a phone with no on-device model now has them too.
    ///
    /// Stops for a duress decoy, whose session must not write the real days' scores, and once "Delete
    /// everything" or the app-lock reset has begun, so no score of a wiped day is written back.
    private func backfillDayScores(for store: FernletStore) async {
        let todayKey = store.todayKey
        guard UserDefaults.standard.string(forKey: Self.dayScoreRunKeyDefault) != todayKey else { return }
        UserDefaults.standard.set(todayKey, forKey: Self.dayScoreRunKeyDefault)

        let dayKeys = store.loadDays().keys
            .filter { $0 != todayKey }
            .sorted(by: >)
        // "Delete everything" and the app-lock reset move this epoch first thing; a pass that saw it
        // move must not write a score for a day that is gone.
        let startEpoch = store.sealedBackupWorkEpoch
        await Self.runDayScoreBackfill(
            dayKeys: dayKeys,
            cap: Self.dayScoreBackfillPerRunCap,
            needsScore: { key in
                guard !store.dailyScores.contains(where: { $0.dateKey == key }) else { return false }
                // A day that holds only what Apple Health gave is not saved: the row syncs.
                let day = store.loadDay(for: key).strippingHealthKitValues()
                return !(day.meals.isEmpty && day.workouts.isEmpty)
            },
            shouldStop: {
                Task.isCancelled || store.duressSessionActive || store.deleteAllInProgress
                    || store.sealedBackupWorkEpoch != startEpoch
            },
            record: { store.recordDayScore(for: $0) }
        )
    }

    /// The pass over injected seams, so the cap and the stops are pinned without a store. Walks
    /// `dayKeys` in order, giving the main actor back after each saved day; `shouldStop` is asked
    /// before every day, so a wipe or a decoy that begins in between ends the run.
    ///
    /// - Returns: The number of days saved (at most `cap`).
    @discardableResult
    static func runDayScoreBackfill(
        dayKeys: [String],
        cap: Int,
        needsScore: (String) -> Bool,
        shouldStop: () -> Bool,
        record: (String) -> Void
    ) async -> Int {
        var recorded = 0
        // R2: bounded by the day keys, and by `cap` saved days.
        for key in dayKeys {
            guard recorded < cap, !shouldStop() else { break }
            guard needsScore(key) else { continue }
            record(key)
            recorded += 1
            await Task.yield()
        }
        return recorded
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

    /// Device-local (not synced) UserDefaults key gating the once-per-day pass over past days' scores.
    /// The literal keeps the name it had when the pass wrote AI day summaries: renaming it would leave
    /// the old key behind on every phone.
    private static let dayScoreRunKeyDefault = "fernlet.daySummary.lastRunKey"

    /// Forgets the last day the pass ran — the "Delete everything" funnel's call (G3, 2026-11-13).
    /// The key is a date the app was used, and it outlived every day it described. Post-wipe the
    /// pass simply runs once more over an empty store. A plain removal has no failure signal.
    static func clearDayScoreRunMarker() {
        UserDefaults.standard.removeObject(forKey: dayScoreRunKeyDefault)
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func foundationModelsThought(for store: FernletStore) async -> String? {
        let signals = Self.thoughtPromptSignals(store.derivedSignals)
        guard !signals.isEmpty else { return nil }

        let signalSummaries = signals.map { AISignalSummary(signalName: $0.signalName, value: $0.value) }
        // Prompt vocabulary: `rawValue`, the frozen token, never `label`, which is a localized display
        // string. The prompt is English, so a German or French mood word in it would degrade the answer
        // with no error and no failing test (in an English run the two read the same).
        let journalTag = store.day.journals.last?.tag.rawValue.lowercased() ?? ""
        let payload = CompanionThoughtPayload(
            companionName: store.worldCompanionName,
            signalSummaries: Array(signalSummaries),
            journalTagLabel: journalTag.isEmpty ? nil : journalTag,
            promptLanguage: AIPromptLanguage.forApp(addressing: store.effectiveUserProfile.sex.termOfAddress)
        )
        // The tokens are put into words at the prompt; signals with no plain words ask nothing.
        guard let prompt = CompanionThoughtPrompt.prompt(for: payload) else { return nil }
        let auditKind = payload.payloadKind; let auditFields = payload.includedFieldNames

        // Thought bubble is an AMBIENT `light` task (what it says of the person stays on-device — `light`
        // never escalates) → `userInvoked: false`. In the sleepy band it takes the
        // deterministic thought path.
        guard let destination = store.aiGate.dispatch(tier: .light, userInvoked: false) else { return nil }

        do {
            let session = LanguageModelSession(instructions: CompanionThoughtPrompt.instructions(for: payload))
            let response = try await session.respond(to: prompt)
            // launch-ai#1 (owner's pick 2026-12-01): at most 140 characters and no diagnostic words,
            // else the fixed thought; a rejected reply is audited as a fallback.
            let text = CompanionThoughtPolicy.accepted(response.content)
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
    #endif
}
