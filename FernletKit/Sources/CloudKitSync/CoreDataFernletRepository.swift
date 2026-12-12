import Combine
import LocalPersistence
import FernletFoundation
import CoreData
import Foundation
import FernletDomainModel
import FernletPersistence

/// The Core Data + iCloud implementation of `FernletRepository` — Fernlet's synced persistence spine.
///
/// Selected when `StoragePreferences` choose Core Data + iCloud (vs. the local-JSON
/// `LocalFernletRepository`, which this class also wraps as its one-time legacy migration
/// source). State is split across two stores that must stay coherent:
/// - the **aggregate blob**: a single `FernletDatabaseRecord` row holding the JSON-encoded
///   `LocalFernletDatabase` (settings, memories, goals, recipes, retry queue, derived tables,
///   day-content summary — everything except day history), and
/// - the **per-row day store**: one `DayRecord` per day via the injected `DayRecordRepositoring`
///   (normally ``DayRecordRepository``), which removed the blob's day cap and lets CloudKit
///   merge different-day edits from different devices per record.
///
/// A third, deliberately UNSYNCED home sits beside them: the Tier-2 behavioral memories live in the
/// device-local `TierTwoMemoryStore` sidecar this repository shares with its legacy repository —
/// never in the mirrored blob (owner decision 2026-09-23). It is refreshed after every successful
/// save over the same bounded window the derived tables use (through the app's ``tierTwoRefresher``
/// when installed, which puts this device's HealthKit residue back first), and purged with
/// everything else.
///
/// Key invariants:
/// - **Sanitize-before-sync (S3)**: day writes accept only `SanitizedDay`/`SanitizedSnapshot`,
///   and the one-time blob→row migration re-strips every legacy day through the same barrier, so
///   sealed journal text and HealthKit-derived values (cycle/intimate included) never land in a
///   synced row.
/// - **No empty rows**: a day with no logged content writes no row (and deletes a stale one), so
///   a device that merely launched the app can't make other devices read "existing cloud data".
/// - **Read-only recovery**: a failed record fetch or blob decode latches all saves off
///   (`isInReadOnlyRecovery`) and serves the empty blob fallback, so a transient failure can't be
///   persisted over real data; the latch clears on the next successful load or a full purge.
///   Only the blob's aggregates blank — `snapshot(from:)` still serves today's day from its
///   (separate, still-readable) row, which the latch protects from every writer.
/// - **Row-write-first**: `saveSnapshot`/`updateDay` persist the day row before touching the
///   blob and return `false` (so `SnapshotSaveCoordinator` retries) when the row write fails.
/// - **A save never writes over what it has not seen** (two-device losses, 2026-12-03): the
///   repository remembers the record the app's copy was made from (``adoptServedSnapshot()``). When
///   the stored record is no longer that one, the save lays only what changed here over what is
///   stored (`BlobThreeWayMerge`), and a record whose content is the same is not written again. Two
///   records left by two first launches are joined, never dropped (``joinDuplicateRecords()``).
/// - **A change from outside is noticed whatever it touched**: persistent history tells the mirror's
///   transactions from this app's own (``PersistenceController/appTransactionAuthor``), so a day row or
///   a saved recipe that arrives without the record reloads the app too.
///
/// Memoizes the decoded blob and the full day history, invalidating both on non-patching saves,
/// on save failure, and whenever ``PersistenceController``'s remote-change publisher reports a
/// CloudKit push with a changed record stamp — re-broadcast to the store layer through
/// `remoteChangePublisher`. `@MainActor`; all Core Data work runs on the view context.
@MainActor
public final class CoreDataFernletRepository: FernletRepository, @MainActor RemoteChangePublishingRepository {
    private static let primaryRecordID = "primary"
    /// The `recordID` of a duplicate record after its content was joined into the primary one
    /// (``joinDuplicateRecords()``). A frozen token: it is stored and synced.
    private static let joinedRecordID = "primary-joined"

    private let controller: PersistenceController
    private let legacyRepository: LocalFernletRepository
    private let dayRecordRepository: any DayRecordRepositoring
    /// G9-3: Core memories' own per-row store. The blob's `memories` is written empty.
    private let memoryRepository: any MemoryRepositoring
    /// The bytes of the memories the last load served, by id: they join ``memoryRowBytes`` when the app
    /// takes that snapshot (``adoptServedSnapshot()``).
    private var servedMemoryBytes: [UUID: Data] = [:]
    /// Whether the last load could not read the memory rows; becomes ``memoryRowsUnreadable`` with it.
    private var servedMemoryRowsUnreadable = false
    /// The bytes of every memory this repository has served (on a load the app took) or written (on a
    /// save) in this process, by id. Its keys are the memories it KNOWS: a save soft-deletes only known ids the
    /// snapshot no longer holds, so a row another phone added after the last load is never deleted.
    /// Its values let a save skip memories whose bytes did not change.
    private var memoryRowBytes: [UUID: Data] = [:]
    /// Ids of blob memories whose copy into rows failed in this process: served from the blob until
    /// the copy (or the next save's upsert) lands, so a failed copy never hides a memory.
    private var pendingBlobMemoryIDs: Set<UUID> = []
    /// True from a memory read that failed until the next one that works. While it is set the last
    /// snapshot served holds no row memory, so a save must not read their absence as "forgotten":
    /// ``writeMemoryRows(_:)`` then writes changes and soft-deletes nothing.
    private var memoryRowsUnreadable = false
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    /// The device-local Tier-2 sidecar — the legacy repository's own, so both backends agree on one
    /// file per install. Never serialized into the mirrored blob. Public (read-only) for the same
    /// reason as `LocalFernletRepository.tierTwoMemoryStore`: tests assert on the bytes.
    public let tierTwoMemoryStore: TierTwoMemoryStore
    /// The app's device-local Tier-2 refresh, run in place of this repository's own
    /// ``tierTwoMemoryStore`` refresh after every successful save (tracker §2.6, 2026-10-18).
    ///
    /// It is handed exactly what this repository would have refreshed from: the bounded window the
    /// derived tables were rebuilt from, whose days carry no HealthKit value (every row passed the
    /// storage strip), and the blob's goals. The app puts this device's HealthKit residue back
    /// (`TierTwoMemoryStore.deviceWindow(restoringHealthKitTo:from:limit:)`) and refreshes the sidecar,
    /// so Tier-2 reads Apple Health workouts and sleep again. HealthKit values flow one way only, out
    /// of the app into the device-local sidecar: nothing here receives them, so nothing here can write
    /// them into the mirrored blob or a row. Nil (tests, and before the app wires it) keeps the
    /// repository's own refresh over the stripped window.
    ///
    /// `learning` (G9-3) is what the synced settings allow (`TierTwoLearning`): the refresher passes
    /// it on to `TierTwoMemoryStore/refresh(from:goals:travel:learning:)`, which deletes the sidecar
    /// when "Let Fernlet remember" is off and reads only days from the learn-from date.
    public var tierTwoRefresher: (@MainActor (_ window: [(String, FernletDay)], _ goals: [FitnessGoal],
                                              _ learning: TierTwoLearning) -> Void)?

    private var cachedDatabase: LocalFernletDatabase?
    private var cachedRecordUpdatedAt: Date?

    /// One copy of the record the app was handed: its slices, and the stamp of the record it came from.
    private struct HandedOutCopy {
        var database: LocalFernletDatabase
        var stamp: Date?
    }
    /// The copy the app holds now (what its next save's changes are measured against), or nil before
    /// the first load. Its stamp differs from ``cachedRecordUpdatedAt`` exactly when the record has
    /// moved since: the app is then behind, and its saves are merged.
    private var appCopy: HandedOutCopy?
    /// The copy the last load served, which becomes ``appCopy`` when the app says it applied it.
    private var servedCopy: HandedOutCopy?
    /// Where this repository has read the store's history to; nil until the first look.
    private var historyToken: NSPersistentHistoryToken?

    /// The person's recipes, foods, goals, friends and settings as rows of their own, one per item and per
    /// device (Steps 2 and 3, owner picks 2026-12-03): the truth for those five slices. The record keeps a
    /// copy of them only for a device still on an older build.
    private let bookItems: BookItemRepository
    /// Every item this process served or wrote, as ``BookItemCodec/items(of:)`` encodes it, with its row's
    /// date. A save writes the items whose bytes moved, and removes only items it KNOWS: never one another
    /// device added after the last load.
    private var knownBookItems: [String: (data: Data, at: Date)] = [:]
    /// The book slices as ``knownBookItems`` encodes them, so a save encodes only the recipes and foods that
    /// differ (a large book is thousands of items, and a save happens at every log).
    private var knownBookSlices: LocalFernletDatabase?
    /// Whether the last read of the rows worked. While it did not, the app was served the record's copy,
    /// and no item is written or removed (its absence would read as "deleted").
    private var bookItemsReadable = false
    /// Keys whose rows would not decode on the last read (a newer build's, or corruption): never removed.
    private var unreadableBookItems: Set<String> = []
    /// What the last load served of the book items: it becomes the known state when the app takes that
    /// snapshot (``adoptServedSnapshot()``). Until then a save is measured against what the app held
    /// before, so an item that just arrived is never taken for one the app removed.
    private struct ServedBook {
        var items: [String: (data: Data, at: Date)]
        var slices: LocalFernletDatabase?
        var unreadable: Set<String>
        var readable: Bool
    }
    private var servedBook = ServedBook(items: [:], slices: nil, unreadable: [], readable: false)
    /// The keys with a deletion mark, as the last read of the rows found them and this process added to them;
    /// `nil` while the rows can't be read.
    private var deletedBookItems: Set<String>?

    /// The recipes and foods the person's household is putting in the book, by key, as they are put there, until the save that
    /// writes them (``itemsAreBrought(recipes:foods:)``).
    private var broughtItems: [String: Data] = [:]

    /// When the person's own sync last finished bringing changes down, in this launch.
    public var lastImportFinishedAt: Date? { controller.lastImportFinishedAt }

    /// The recipes and foods the person deleted on any device (``FernletRepository/deletedRecipeAndFoodIDs``).
    public var deletedRecipeAndFoodIDs: Set<UUID>? {
        deletedBookItems.map { keys in
            Set(keys.compactMap { key in
                guard let kind = BookItemCodec.kind(of: key), kind == .recipe || kind == .food else { return nil }
                return BookItemCodec.id(in: key).flatMap(UUID.init(uuidString:))
            })
        }
    }
    /// The stamp of the last record whose items were adopted, so one record is adopted once.
    private var adoptedRecordStamp: Date?
    /// Decoded day-row history, memoized so the two full-history reads on every launch/foreground/remote
    /// change (`rebuildDerivedSignals` + `reconcileCoinLedger`) — and the month/day views that read past days
    /// — share ONE decode instead of re-scanning the whole (now uncapped) `DayRecord` table each call.
    /// Invalidated conservatively: nil'd on every `saveDatabase` (which follows every day-row write), on the
    /// remote-change/manual cache invalidation, and on entering read-only recovery — so it can never serve a
    /// day that was edited or synced in. Today is always overlaid live by `DiaryStore.loadDays`, so a stale
    /// today-row here is irrelevant.
    ///
    /// R3 (bounded cache): the memo holds at most one entry per calendar day the user has logged, and
    /// it is only INSTALLED while that count is within ``maxMemoizedDayRows``. Past that the reads fall
    /// back to fetching (correctness is unchanged — `loadAllDays()` still returns the whole history;
    /// only the resident copy is refused), so the cache's memory use has a named ceiling instead of
    /// following the store, which is itself fed by CloudKit sync.
    private var cachedAllDays: [String: FernletDay]?
    /// The day rows that would not decode in the read ``cachedAllDays`` was installed from — or nil
    /// when that read did not account for every row (a failed fetch memoized as an empty history, a
    /// row with no date key; review B3 fix rounds 1 and 2). A memo without them still serves
    /// ``loadAllDays()`` as it always did, but is never served by ``loadAllDaysWithUnreadable()``, which
    /// reads again instead. Patching the memo in place leaves this as it was (a day this iPhone then
    /// rewrote stays named — naming a readable day only keeps more); every reset of the memo makes it
    /// irrelevant until the next install.
    private var cachedUnreadableDayKeys: Set<String>?

    /// Ceiling on the day-history memo — roughly twenty years of daily rows. Above it the memo is not
    /// installed (and the skip is audit-logged) rather than holding an unbounded decoded history.
    static let maxMemoizedDayRows = 7_300
    private var persistenceBlockedByDecodeFailure = false
    private var persistenceBlockedByFetchFailure = false
    #if DEBUG
    private var forcedFetchFailureForTesting: Error?
    #endif
    private var cancellable: AnyCancellable?

    /// Fires after the local cache is invalidated due to a remote change. `private` (R6): the
    /// public `remoteChangePublisher` is the only legitimate consumer, and exposing the subject
    /// would let any module inject a synthetic remote change — each one drops every memo.
    private let remoteChangeSubject = PassthroughSubject<Void, Never>()

    /// Type-erased view of `remoteChangeSubject` — the `RemoteChangePublishingRepository`
    /// conformance the store layer subscribes to for reload-on-sync.
    public var remoteChangePublisher: AnyPublisher<Void, Never> {
        remoteChangeSubject.eraseToAnyPublisher()
    }

    /// The Core Data stack this repository persists through. For app-side maintenance passes that
    /// must operate on the SAME store the repository reads — the one-time scrub of HealthKit values
    /// out of rows written before the storage strip existed — rather than on
    /// `PersistenceController.shared` by assumption (a test store is in memory).
    public var persistenceController: PersistenceController { controller }

    /// Creates the repository, defaulting to the shared ``PersistenceController``, the standard
    /// legacy JSON store, and a ``DayRecordRepository`` on the same controller; all three are
    /// injectable for tests. The Tier-2 sidecar is always the resolved legacy repository's, so a
    /// test that injects a unique legacy file gets a unique sidecar for free. Subscribes to the
    /// controller's remote-change publisher immediately.
    public init(
        controller: PersistenceController? = nil,
        legacyRepository: LocalFernletRepository? = nil,
        dayRecordRepository: (any DayRecordRepositoring)? = nil,
        memoryRepository: (any MemoryRepositoring)? = nil
    ) {
        let resolvedController = controller ?? .shared
        let resolvedLegacy = legacyRepository ?? LocalFernletRepository(fileURL: LocalFernletRepository.defaultFileURL())
        self.controller = resolvedController
        self.legacyRepository = resolvedLegacy
        self.tierTwoMemoryStore = resolvedLegacy.tierTwoMemoryStore
        self.dayRecordRepository = dayRecordRepository ?? DayRecordRepository(controller: resolvedController)
        self.memoryRepository = memoryRepository ?? MemoryRecordRepository(controller: resolvedController)
        self.bookItems = BookItemRepository(controller: resolvedController)
        self.encoder = RowPayloadCoders.makeEncoder()
        self.decoder = RowPayloadCoders.makeDecoder()
        self.historyToken = self.controller.container.persistentStoreCoordinator
            .currentPersistentHistoryToken(fromStores: nil)
        self.cancellable = self.controller.remoteChangePublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.noticeOutsideChange()
            }
    }

    /// Synchronously loads the full snapshot for `todayKey`, decoding (and lazily migrating)
    /// the aggregate blob when the cache is cold and sourcing today's day from its row. Nothing can happen
    /// between this load and its caller's use of it, so the snapshot counts as the app's at once
    /// (``adoptServedSnapshot()``); the async load waits for its caller to say so.
    public func loadSnapshot(todayKey: String) -> FernletSnapshot {
        StartupTiming.timed("CoreDataFernletRepository.loadSnapshot") {
            assert(!todayKey.isEmpty, "today key required")
            let database = withBookItems(loadDatabase(todayKey: todayKey))
            let served = snapshot(from: database, todayKey: todayKey)
            noteServed(database)
            adoptServedSnapshot()
            return served
        }
    }

    /// Says the app now holds the snapshot the last load served: its next save's changes are measured
    /// against that copy. The first copy served in this process is taken as adopted (a launch applies
    /// what it loads); a reload calls this once it has applied what it loaded, and not when it threw the
    /// load away (read-only recovery, or a log made meanwhile).
    public func adoptServedSnapshot() {
        guard let servedCopy else { return }
        appCopy = servedCopy
        knownBookItems = servedBook.items
        knownBookSlices = servedBook.slices
        unreadableBookItems = servedBook.unreadable
        bookItemsReadable = servedBook.readable
        memoryRowBytes.merge(servedMemoryBytes) { _, served in served }
        memoryRowsUnreadable = servedMemoryRowsUnreadable
    }

    /// `database` with its five book slices taken from their rows (``BookItemCodec/applying(_:to:)``), after
    /// adopting what a record written without rows brings. The record's own copy is served instead, and
    /// nothing will be written or removed, while the rows cannot be read or the record is the read-only
    /// fallback.
    private func withBookItems(_ database: LocalFernletDatabase) -> LocalFernletDatabase {
        servedBook = ServedBook(items: [:], slices: nil, unreadable: [], readable: false)
        deletedBookItems = nil
        guard !isPersistenceBlocked, adoptRecordItemsIfNeeded(database), let read = bookItems.loadIfReadable() else {
            return database
        }
        deletedBookItems = read.tombstoned
        let applied = BookItemCodec.applying(read.rows.mapValues(\.payload), to: database)
        if !applied.unreadable.isEmpty {
            FernletAuditLog.log("bookItems.unreadable", context: ["count": "\(applied.unreadable.count)"])
        }
        do {
            let items = try BookItemCodec.items(of: applied.database)
            let known = items.reduce(into: [String: (data: Data, at: Date)]()) { known, item in
                known[item.key] = (item.value, read.rows[item.key]?.updatedAt ?? .distantPast)
            }
            servedBook = ServedBook(items: known, slices: applied.database, unreadable: applied.unreadable, readable: true)
        } catch {
            PersistenceFailureAudit.record("bookItems.encode.failed", error: error)
            return database
        }
        return applied.database
    }

    /// Copies into rows what a record written without them holds (an older build's, or this one's before the
    /// update): only an item with no row and no deletion, or a dated one newer than its rows
    /// (``BookItemCodec/adoptionCandidates(from:recordStamp:)``). Once per record. Returns false when the
    /// copy could not be written; the record's own copy is served then, and it is tried again.
    private func adoptRecordItemsIfNeeded(_ database: LocalFernletDatabase) -> Bool {
        let stamp = cachedRecordUpdatedAt ?? database.updatedAt
        guard database.bookItemsInRows == 0, adoptedRecordStamp != stamp else { return true }
        do {
            let candidates = try BookItemCodec.adoptionCandidates(from: database, recordStamp: stamp)
            guard bookItems.adopt(candidates) else { return false }
        } catch {
            PersistenceFailureAudit.record("bookItems.adopt.failed", error: error)
            return false
        }
        adoptedRecordStamp = stamp
        return true
    }

    /// Writes the book items whose bytes moved since this process served or wrote them, and removes the
    /// known ones the app no longer holds: a deletion mark for a recipe, food or goal, a `null` row for a
    /// friend or a setting. Nothing while the last read did not work.
    ///
    /// - Returns: `false` when a row write failed (the save is retried); `true` when there was nothing to do.
    private func writeBookItems(_ held: LocalFernletDatabase) -> Bool {
        guard bookItemsReadable else { return true }
        let items: [String: Data]
        do {
            items = try BookItemCodec.items(of: Self.withOnlyChangedRecipesAndFoods(held, known: knownBookSlices))
        } catch {
            // Audited, not retried: an item that will not encode would fail every save the same way.
            PersistenceFailureAudit.record("bookItems.encode.failed", error: error)
            return true
        }
        let now = Date()
        var writes: [String: (payload: Data, at: Date)] = [:]
        var deletions = Set<String>()
        // R2: bounded by the items held and known.
        for (key, data) in items where knownBookItems[key]?.data != data {
            writes[key] = (data, bookItemDate(key, old: knownBookItems[key], new: data, now: now))
        }
        let heldIDs = Set(held.recipes.map { BookItemCodec.key(.recipe, $0.id.uuidString) })
            .union(held.foodItems.map { BookItemCodec.key(.food, $0.id.uuidString) })
        for (key, known) in knownBookItems where items[key] == nil && !heldIDs.contains(key)
            && !unreadableBookItems.contains(key) {
            guard let kind = BookItemCodec.kind(of: key) else { continue }
            // A recipe food comes back whenever a recipe uses that recipe again: never a permanent mark.
            let recipeFood = BookItemCodec.isBackgroundChange(key: key, old: known.data, new: BookItemCodec.removedValue)
            if BookItemCodec.hasPermanentTombstone(kind), !recipeFood {
                deletions.insert(key)
            } else if known.data != BookItemCodec.removedValue {
                writes[key] = (BookItemCodec.removedValue, bookItemDate(key, old: known, new: BookItemCodec.removedValue, now: now))
            }
        }
        guard bookItems.write(writes), bookItems.tombstone(deletions, at: now) else { return false }
        for (key, write) in writes { knownBookItems[key] = (write.payload, write.at) }
        broughtItems = [:]
        for key in deletions { knownBookItems[key] = nil }
        deletedBookItems?.formUnion(deletions)
        knownBookSlices = held
        return true
    }

    /// `held` with only the recipes and foods that differ from `known`'s: the others' items are the ones
    /// already known, so they need no encoding. Everything when nothing is known yet.
    private static func withOnlyChangedRecipesAndFoods(
        _ held: LocalFernletDatabase, known: LocalFernletDatabase?
    ) -> LocalFernletDatabase {
        guard let known else { return held }
        let knownRecipes = Dictionary(known.recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let knownFoods = Dictionary(known.foodItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = held
        changed.recipes = held.recipes.filter { knownRecipes[$0.id] != $0 }
        changed.foodItems = held.foodItems.filter { knownFoods[$0.id] != $0 }
        return changed
    }

    /// Notes that the book is about to take these from the person's household: nobody types them here, so their rows go over no
    /// edit of another device, not even one this device has not seen. One that is changed again before the save is the
    /// person's.
    public func itemsAreBrought(recipes: [RecipeDefinition], foods: [FoodItem]) {
        let encoder = RowPayloadCoders.makeEncoder()
        do {
            // R2: both loops are bounded by the person's own shared recipes.
            for recipe in recipes { broughtItems[BookItemCodec.key(.recipe, recipe.id.uuidString)] = try BookItemCodec.payload(recipe, encoder: encoder) }
            for food in foods { broughtItems[BookItemCodec.key(.food, food.id.uuidString)] = try BookItemCodec.payload(food, encoder: encoder) }
        } catch {
            PersistenceFailureAudit.record("bookItems.encode.failed", error: error)
        }
    }

    /// A row's date: now for a person's change; just after the known row's for a change no person made (a
    /// recipe whose own date did not move, a recipe food, what a household brought), so background rewriting never
    /// beats an edit made on the other device. Always later than this device's own last row for the key. What a
    /// household brought that has no row here gets the oldest date: another device may hold it, with what a household
    /// never carries (the private notes).
    private func bookItemDate(_ key: String, old: (data: Data, at: Date)?, new: Data, now: Date) -> Date {
        let after = (old?.at ?? .distantPast).addingTimeInterval(0.001)
        if let old, BookItemCodec.isBackgroundChange(key: key, old: old.data, new: new) { return after }
        if broughtItems[key] == new { return old == nil ? Date(timeIntervalSince1970: 0) : after }
        return max(now, after)
    }

    /// Remembers `database` as the copy just served. Read-only recovery's empty fallback is remembered
    /// with no stamp, so a save made from it lays only its own changes over the real record.
    private func noteServed(_ database: LocalFernletDatabase) {
        servedCopy = HandedOutCopy(database: database, stamp: isPersistenceBlocked ? nil : cachedRecordUpdatedAt)
        if appCopy == nil { adoptServedSnapshot() }
    }

    /// Async variant of `loadSnapshot(todayKey:)`: the cold-cache blob decode runs off the main
    /// actor, guarding against a concurrent `saveDatabase` installing a fresher cache mid-decode
    /// (the fresher cache wins). Failure paths latch read-only recovery just like the sync path.
    ///
    /// Everything except the decode itself is the SHARED pipeline (`beginStagedBlobLoad(todayKey:)`
    /// → `finishStagedBlobLoad(decoded:recordUpdatedAt:)` / `stagedBlobDecodeFailed(_:)`), so the
    /// migration and corruption policies cannot drift between the two entry points. The two things
    /// that are genuinely this path's own — the off-main decode and the fresher-cache-wins guard that
    /// only an `await` can need — stay here.
    public func loadSnapshotAsync(todayKey: String) async -> FernletSnapshot {
        let signpostID = StartupTiming.begin("CoreDataFernletRepository.loadSnapshotAsync")
        defer { StartupTiming.end("CoreDataFernletRepository.loadSnapshotAsync", signpostID: signpostID) }

        switch beginStagedBlobLoad(todayKey: todayKey) {
        case .resolved(let resolved):
            let database = withBookItems(resolved)
            let served = snapshot(from: database, todayKey: todayKey)
            noteServed(database)
            return served
        case .needsDecode(let payload, let recordUpdatedAt):
            do {
                let decoded = try await Self.decodeDatabaseAsync(from: payload)
                // A concurrent saveDatabase() may have installed a fresher cache while we decoded.
                // Deliberately returns `fresh` AS IS — no `migrateDaysToRowsIfNeeded` pass, unlike the
                // warm-cache branch inside `beginStagedBlobLoad`. That cache came from a completed
                // save, so it is both newer than what we just decoded and already whatever migration
                // state that save left; re-running the backfill on it here would fan out (and re-save)
                // a database this call never owned. A still-pending backfill is retried on the very
                // next load, which is the permanent-lazy-backfill contract.
                if let cached = cachedDatabase {
                    let fresh = withBookItems(cached)
                    let served = snapshot(from: fresh, todayKey: todayKey)
                    noteServed(fresh)
                    return served
                }
                let database = withBookItems(finishStagedBlobLoad(decoded: decoded, recordUpdatedAt: recordUpdatedAt))
                let served = snapshot(from: database, todayKey: todayKey)
                noteServed(database)
                return served
            } catch {
                let fallback = stagedBlobDecodeFailed(error)
                let served = snapshot(from: fallback, todayKey: todayKey)
                noteServed(fallback)
                return served
            }
        }
    }

    /// Loads one day: warm day-history memo first, then its row, then the blob's copy (the
    /// safety net while blob→row migration is incomplete), then an empty day.
    public func loadDay(for dateKey: String, todayKey: String) -> FernletDay {
        assert(!dateKey.isEmpty, "date key required")
        if let cached = cachedAllDays?[dateKey] { return cached }   // served from the shared day cache (no query)
        let database = loadDatabase(todayKey: todayKey)  // ensure decoded + rows backfilled
        // Blob fallback (safety net for the not-fully-migrated state): while `daysMigratedToRows` is still
        // false (e.g. a failed migration batch), a day may live ONLY in the blob and have no row yet.
        // Reading rows-only would return an empty day; a subsequent edit would then write a near-empty row
        // that migration's content-merge could keep, replacing the original. Fall back to the blob's copy —
        // mirroring `snapshot(from:)`. Post-migration `database.days` is empty, so this is a no-op there.
        return dayRecordRepository.load(dateKeys: [dateKey])[dateKey]
            ?? database.days[dateKey]
            ?? FernletDay(date: dateKey)
    }

    /// Persists a sanitized snapshot: today's day row first, then the aggregate blob with its
    /// row-derived state refreshed, then — only once the blob landed — the device-local Tier-2
    /// sidecar over the same window.
    ///
    /// - Returns: `false` when the row write or blob save fails (nothing is half-persisted; the
    ///   caller — `SnapshotSaveCoordinator` — must retry rather than treat the save as durable).
    ///   The Tier-2 refresh is derived and best-effort, so it never changes the answer.
    public func saveSnapshot(_ sanitized: SanitizedSnapshot) -> Bool {
        let snapshot = sanitized.snapshot
        // Guard, not assert: an empty key would key a CloudKit-synced row on "" in Release. False
        // routes into the existing retry contract (SnapshotSaveCoordinator treats it as not durable).
        guard !snapshot.todayKey.isEmpty else {
            assertionFailure("snapshot key required")
            FernletAuditLog.log("coredata.saveSnapshot.rejected", context: ["reason": "emptyTodayKey"])
            return false
        }
        // A change that arrived a moment ago must be seen before it is written over.
        noticeOutsideChange()
        var database = loadDatabase(todayKey: snapshot.todayKey)
        // Write today's day to its per-row store FIRST so the derived rebuild (sourced from rows) sees it —
        // but not while persistence is blocked (a failed reload returns the empty fallback, and writing the
        // row then would corrupt it just as saveDatabase refuses the blob). Skip → the whole save is a no-op.
        // The day comes from an already-minted SanitizedSnapshot, so re-wrap its stripped day through the
        // SanitizedDay barrier (no re-strip) rather than handing a raw FernletDay to the synced row store.
        if !isPersistenceBlocked {
            guard writeDayRow(sanitized.sanitizedDay, for: snapshot.todayKey) else {
                // The row write failed/rolled back. Do NOT clear the blob's copy of the day and report a
                // durable save — return false so SnapshotSaveCoordinator retries. The blob still holds
                // today's day (apply below is skipped), so nothing is lost.
                return false
            }
        }
        // While migration is still pending (e.g. a failed batch left the flag false), the blob may hold the
        // only copy of un-migrated days, so don't bound/prune it then. Once migrated, refreshRowDerivedState
        // clears the blob's days entirely, so the bound here is moot — apply still writes the aggregate.
        let blobDayBound = database.daysMigratedToRows ? FernletLimits.derivedLogWindowDays : nil
        let held = heldCopy(of: snapshot, over: database)
        database = laidOver(database, snapshot, held: held, maxStoredDays: blobDayBound)
        // G9-3: memories persist as their own rows BEFORE the blob is written without them, so a failed
        // row write leaves the blob as it was and the save is retried.
        if !isPersistenceBlocked {
            guard writeMemoryRows(snapshot.memories) else { return false }
            database.memories = []
            // Steps 2 and 3: the five book slices persist as rows BEFORE the record's copy of them.
            guard writeBookItems(held) else { return false }
            if bookItemsReadable { database.bookItemsInRows = 1 }
        }
        let recent = refreshRowDerivedState(&database, todayKey: snapshot.todayKey, justWrote: storedDay(snapshot.day))
        guard saveDatabase(database, invalidatesDayCache: false) else { return false }
        appCopy = HandedOutCopy(database: held, stamp: appCopy.map(\.stamp) ?? cachedRecordUpdatedAt)
        refreshTierTwo(from: recent, goals: database.goals, settings: database.settings)
        return true
    }

    /// The app's copy with `snapshot`'s slices in it: what the app holds now, and what its next save is
    /// measured against.
    private func heldCopy(of snapshot: FernletSnapshot, over database: LocalFernletDatabase) -> LocalFernletDatabase {
        var held = appCopy?.database ?? database
        held.applySlices(snapshot)
        held.memories = []
        return held
    }

    /// `database` with what the app holds in it: every slice replaced when the stored record is the one
    /// the app's copy was made from, and otherwise only what changed here (``BlobThreeWayMerge``).
    ///
    /// A merge that cannot be made (a value that will not encode) falls back to replacing, as every
    /// save did before, and is audited.
    private func laidOver(
        _ database: LocalFernletDatabase, _ snapshot: FernletSnapshot, held: LocalFernletDatabase, maxStoredDays: Int?
    ) -> LocalFernletDatabase {
        var result = database
        if let appCopy, appCopy.stamp != cachedRecordUpdatedAt {
            do {
                result = try BlobThreeWayMerge.merged(base: appCopy.database, mine: held, theirs: database)
                if bookItemsReadable {
                    // Their rows are the truth for the five book slices; the record's copy (for older
                    // builds) is what this app holds.
                    result.copyBookSlices(from: held)
                }
                FernletAuditLog.log("coredata.saveSnapshot.merged")
                result.memories = snapshot.memories
                result.applyDay(snapshot, maxStoredDays: maxStoredDays)
                result.updatedAt = Date()
                return result
            } catch {
                PersistenceFailureAudit.record("coredata.saveSnapshot.mergeFailed", error: error)
            }
        }
        result.apply(snapshot, maxStoredDays: maxStoredDays)
        return result
    }

    /// The device-local Tier-2 refresh after a save that landed: the app's ``tierTwoRefresher`` when one
    /// is installed (it restores this device's HealthKit residue first), else the sidecar's own refresh
    /// over the stripped window. Derived and best-effort either way; it never changes a save's answer.
    private func refreshTierTwo(from window: [(String, FernletDay)], goals: [FitnessGoal], settings: FernletSettings) {
        let learning = TierTwoLearning(settings: settings)
        guard let tierTwoRefresher else {
            tierTwoMemoryStore.refresh(from: window, goals: goals, learning: learning)
            return
        }
        tierTwoRefresher(window, goals, learning)
    }

    /// Writes the memories whose bytes changed since this process last read or wrote them, and
    /// soft-deletes the ids it knows that `memories` no longer holds (G9-3). An id it never served is
    /// never deleted: that is a row another phone added after this phone's last load.
    ///
    /// - Returns: `false` when the upsert or the soft delete fails; the known set is then left as it
    ///   was, so the retry writes the same changes again.
    private func writeMemoryRows(_ memories: [MemoryNote]) -> Bool {
        var changed: [MemoryNote] = []
        var bytes: [UUID: Data] = [:]
        for memory in memories {
            let data = encodedMemory(memory)
            if let data { bytes[memory.id] = data }
            if data == nil || memoryRowBytes[memory.id] != data { changed.append(memory) }
        }
        var removed = Set(memoryRowBytes.keys).subtracting(memories.map(\.id))
        if memoryRowsUnreadable, !removed.isEmpty {
            // The snapshot being saved was served without the rows (their read failed), so these ids
            // are missing because they could not be read, not because the person forgot them.
            FernletAuditLog.log("memory.rows.forgetSkippedUnreadable", context: ["count": "\(removed.count)"])
            removed = []
        }
        guard memoryRepository.upsert(changed) else { return false }
        guard memoryRepository.delete(ids: Array(removed)) else { return false }
        if !removed.isEmpty {
            FernletAuditLog.log("memory.rows.forgotten", context: ["count": "\(removed.count)"])
        }
        removed.forEach { memoryRowBytes[$0] = nil }
        memoryRowBytes.merge(bytes) { _, new in new }
        pendingBlobMemoryIDs = []
        return true
    }

    /// One memory's row bytes, or nil (audited) when it will not encode; such a memory is always
    /// handed to the row store, which skips it the same way.
    private func encodedMemory(_ memory: MemoryNote) -> Data? {
        do {
            return try encoder.encode(memory)
        } catch {
            PersistenceFailureAudit.record("memory.encode.failed", error: error)
            return nil
        }
    }

    /// The snapshot's memories (G9-3): the rows, plus any blob memory whose copy into rows failed in
    /// this process. A blob memory the copy declined (it has a tombstone) is not served. Every row
    /// served joins the known set (``memoryRowBytes``); a pending blob memory does not, so the next
    /// save writes it.
    private func servedMemories(from database: LocalFernletDatabase) -> [MemoryNote] {
        let readable = memoryRepository.loadIfReadable()
        servedMemoryRowsUnreadable = readable == nil
        if readable == nil { FernletAuditLog.log("memory.rows.unreadable") }
        let rows = readable ?? []
        let rowIDs = Set(rows.map(\.id))
        let pending = database.memories.filter { !rowIDs.contains($0.id) && pendingBlobMemoryIDs.contains($0.id) }
        // Only the rows join the known set: a pending blob memory has no row yet, so the next save must
        // see it as changed and write it (marking it known here would let that save empty the blob over it).
        // They join it when the app takes this snapshot (``adoptServedSnapshot()``): until then a save is
        // made from what the app held before, and a memory that just arrived is not one it dropped.
        servedMemoryBytes = [:]
        for memory in rows {
            if let data = encodedMemory(memory) { servedMemoryBytes[memory.id] = data }
        }
        return (rows + pending).sorted { $0.sourceDate < $1.sourceDate }
    }

    /// G9-3 blob-to-row copy, run whenever a loaded blob still holds memories (the first launch after
    /// the update, or an older build that wrote its list back): copies them into rows, skipping any
    /// that already have a row or a tombstone, then saves the blob with `memories` empty, only after
    /// the rows saved. Not behind a one-time flag, so an old build's re-write is moved too.
    private func moveBlobMemoriesToRows(_ database: LocalFernletDatabase) -> LocalFernletDatabase {
        guard !database.memories.isEmpty, !isPersistenceBlocked else { return database }
        guard memoryRepository.adoptMissing(database.memories) else {
            FernletAuditLog.log("coredata.memoryMigration.rowsFailed", context: ["count": "\(database.memories.count)"])
            pendingBlobMemoryIDs.formUnion(database.memories.map(\.id))
            return database
        }
        var moved = database
        moved.memories = []
        guard saveDatabase(moved) else {
            // The rows landed; the blob keeps its copy until the next save writes it empty.
            FernletAuditLog.log("coredata.memoryMigration.saveFailed")
            return database
        }
        return moved
    }

    /// After day rows are written, refresh the blob's row-derived state from the bounded recent window:
    /// recompute the day-content summary (so iCloud detection stays a single blob read), and — once
    /// migration is complete — clear the blob's `days` cache and its derived log tables entirely (the
    /// per-row `DayRecord` store is the authoritative, uncapped source of truth, and nothing reads the
    /// tables then). A blob still holding un-migrated days keeps its tables, rebuilt from the window.
    ///
    /// `justWrote` is the (dateKey, day) the caller just persisted; when the day-history memo is warm it is
    /// patched in place with that day and the derived window is built from the warm cache — so a normal
    /// save no longer re-fetches and re-decodes the whole (uncapped) row history on the hot path. When the
    /// memo is cold, it falls back to a bounded `loadRecent` fetch.
    ///
    /// - Returns: the window it rebuilt from (oldest-first), so the caller can refresh the device-local
    ///   Tier-2 sidecar over exactly the same days once the blob has landed — Tier-2 is not a blob slice.
    private func refreshRowDerivedState(
        _ database: inout LocalFernletDatabase,
        todayKey: String,
        justWrote: (dateKey: String, day: FernletDay)
    ) -> [(String, FernletDay)] {
        let recent = recentDayPairs(patching: justWrote)
        database.dayContentSummary = DayContentSummary(days: recent.map(\.1))
        if database.daysMigratedToRows {
            database.days = [:]
            database.clearDerivedTables()
        } else {
            database.rebuildDerivedTables(todayKey: todayKey, recentDays: recent)
        }
        return recent
    }

    /// Persists an edit to a single (typically past) day: writes/deletes its row, keeps any
    /// pre-migration blob copy of that day consistent with the edit, and refreshes the blob's
    /// row-derived tables.
    ///
    /// - Returns: `false` when the row write or blob save fails, so the caller retries.
    public func updateDay(_ sanitized: SanitizedDay, for dateKey: String, todayKey: String) -> Bool {
        let day = sanitized.day
        // Guards, not asserts: in Release a `day.date != dateKey` mismatch would persist a day
        // payload under the WRONG synced row key — silent history corruption, not a caught
        // programmer error. False routes into the caller's existing retry contract.
        guard !dateKey.isEmpty, !todayKey.isEmpty, day.date == dateKey else {
            assertionFailure("day key mismatch")
            FernletAuditLog.log("coredata.updateDay.rejected", context: ["dateKey": dateKey])
            return false
        }
        noticeOutsideChange()
        var database = loadDatabase(todayKey: todayKey)
        if !isPersistenceBlocked {
            guard writeDayRow(sanitized, for: dateKey) else {
                // Row write failed — surface it so the caller retries instead of treating a lost edit as
                // durable. Nothing was written to the blob for this day (updateDay never does), so the
                // day's prior row/blob copy is untouched.
                return false
            }
        }
        // Pre-migration, the blob still holds un-migrated days and is loadDay's fallback (item B), and
        // migrateDaysToRowsIfNeeded later fans its days into rows. An edit-to-empty of a blob-only day writes
        // NO row (item G deletes instead), so without this the stale non-empty blob copy would survive and
        // resurrect the pre-edit content on the next read/migration. Keep any blob copy of THIS day consistent
        // with the edit — only for keys the blob already holds, so an old past-day edit still can't GROW the
        // blob. Once migrated (blob days cleared), this is a no-op.
        if !database.daysMigratedToRows, database.days[dateKey] != nil {
            if day.hasLoggedContent {
                database.days[dateKey] = day
            } else {
                database.days[dateKey] = nil
            }
        }
        // The edited day lives in its row; refresh the derived tables + detection summary from rows (and,
        // once migrated, keep the blob's days cleared).
        let recent = refreshRowDerivedState(&database, todayKey: todayKey, justWrote: storedDay(day))
        guard saveDatabase(database, invalidatesDayCache: false) else { return false }
        refreshTierTwo(from: recent, goals: database.goals, settings: database.settings)
        return true
    }

    /// Persists one sanitized day to this device's row for it (G9-1). The row store records a tombstone
    /// for every element the day lost, so a day that BECOMES empty keeps a row of tombstones (the other
    /// device must not bring its entries back) — and a day with nothing to record still writes no row
    /// (item G: a device that merely launched the app stamps no `DayRecord` that would make every other
    /// device read "existing cloud data"). Returns whether the underlying write succeeded (false → the
    /// caller must not treat the save as durable). Also patches the warm day-history memo in place, with
    /// the day as it is now stored, so the summary rebuild reuses it without a re-fetch.
    private func writeDayRow(_ sanitized: SanitizedDay, for dateKey: String) -> Bool {
        let ok = dayRecordRepository.upsert([DayRecordUpsert(sanitized: sanitized, updatedAt: Date())])
        guard ok else { return false }
        // What the row now holds can differ from the copy just saved: an element the person did not touch
        // here keeps the other device's later version, and water is the sum. So the memo takes the stored day.
        if cachedAllDays != nil {
            let stored = dayRecordRepository.load(dateKeys: [dateKey])[dateKey]
            cachedAllDays?[dateKey] = stored.flatMap { $0.hasLoggedContent ? $0 : nil }
        }
        return true
    }

    /// The day just written as it is now stored, keyed by its date, when the memo holds it (the stored day
    /// can hold more than the copy that was saved); otherwise the copy itself.
    private func storedDay(_ day: FernletDay) -> (dateKey: String, day: FernletDay) {
        (day.date, cachedAllDays?[day.date] ?? day)
    }

    /// Human-readable storage label shown in settings.
    public func storageDescription() -> String {
        "Core Data + iCloud"
    }

    /// Drops every in-memory memo and notifies subscribers, forcing the next read to hit the store.
    public func invalidateCache() {
        cachedDatabase = nil
        cachedAllDays = nil
        cachedRecordUpdatedAt = nil
        remoteChangeSubject.send()
    }

    #if DEBUG
    /// Test hook: makes the next primary-record fetch fail with `error`, exercising the
    /// read-only-recovery path without corrupting a real store. DEBUG-only (R6) — it has no
    /// shipping caller and must not be reachable in a Release binary.
    public func forceNextFetchFailureForTesting(_ error: Error = CocoaError(.fileReadUnknown)) {
        forcedFetchFailureForTesting = error
    }
    #endif

    /// Looks for a change from outside now: the app came to the front, where a notification may have
    /// been missed or is still on its way.
    public func checkForOutsideChange() {
        noticeOutsideChange()
    }

    /// Remote-change handler, also run before every save: when the record moved, when two records were
    /// joined, or when anything else in the store changed from outside (a day row, a saved recipe),
    /// drops the memos and tells the store layer. This app's own saves are not outside changes.
    private func noticeOutsideChange() {
        let joined = joinDuplicateRecords()
        let latestUpdatedAt = fetchRecordUpdatedAt()
        let recordMoved = latestUpdatedAt != cachedRecordUpdatedAt
        let arrived = outsideTransactionsSinceLastLook()
        guard joined || recordMoved || arrived else { return }

        // Days now live in per-record DayRecords, so NSPersistentCloudKitContainer merges day edits per
        // record: different-day edits on two devices both persist (the old whole-blob union that dropped
        // same-day remote edits is gone), and a same-day conflict resolves by the store's merge policy.
        // A remote change therefore just drops the cached aggregate; day rows are re-read fresh (and
        // duplicate-collapsed) on the next access, so no bespoke merge or feedback-loop guard is needed.
        if joined || recordMoved { cachedDatabase = nil }
        cachedAllDays = nil
        cachedRecordUpdatedAt = latestUpdatedAt
        remoteChangeSubject.send()
    }

    /// Whether the store's history holds a transaction on one of this store's entities, made by anyone
    /// but this app, since the last look. The look moves forward every time. A history that cannot be
    /// read (pruned past the token, a store just reloaded) answers true: one reload too many is harmless.
    private func outsideTransactionsSinceLastLook() -> Bool {
        let context = controller.container.viewContext
        let request = NSPersistentHistoryChangeRequest.fetchHistory(after: historyToken)
        request.resultType = .transactionsAndChanges
        do {
            let result = try context.execute(request) as? NSPersistentHistoryResult
            let transactions = result?.result as? [NSPersistentHistoryTransaction] ?? []
            if let last = transactions.last { historyToken = last.token }
            // R2: bounded by the transactions since the last look.
            return transactions.contains { transaction in
                transaction.author != PersistenceController.appTransactionAuthor
                    && (transaction.changes ?? []).contains { Self.isStoredEntity($0.changedObjectID.entity.name) }
            }
        } catch {
            PersistenceFailureAudit.record("coredata.history.failed", error: error)
            historyToken = controller.container.persistentStoreCoordinator.currentPersistentHistoryToken(fromStores: nil)
            return true
        }
    }

    /// Whether `name` is one of this app's synced entities. The mirror keeps tables of its own in the
    /// same store and writes them with every export; those are not a change to anything the app reads.
    private static func isStoredEntity(_ name: String?) -> Bool {
        name.map { syncedEntityNames.contains($0) } ?? false
    }

    private static let syncedEntityNames: Set<String> = [
        "FernletDatabaseRecord", "SavedRecipeRecord", "CustomItemRecord", "CoinLedgerRecord",
        "MilestoneLedgerRecord", "DayRecord", "MemoryRecord", "BookItemRecord"
    ]

    /// Joins the records two first launches left (each device made one before the other's arrived)
    /// into the newest, and returns whether it did.
    ///
    /// Nothing is dropped: what only the older record holds is laid into the newer one, and where both
    /// changed the same value from its default the newer one's is kept. The older record is renamed
    /// (``joinedRecordID``), not deleted: two devices join at their own moment and could each pick the
    /// other's record as the older one, and two deletions would leave none. If no primary record is left
    /// the joined ones are brought back (``fetchRecordResult()``). A record that will not decode is left
    /// alone, and so are the others then.
    private func joinDuplicateRecords() -> Bool {
        let context = controller.container.viewContext
        let request = Self.recordsRequest(Self.primaryRecordID)
        do {
            // A count first: this runs before every save, and the records are megabytes.
            guard try context.count(for: request) > 1 else { return false }
            return try join(try context.fetch(request), in: context)
        } catch {
            PersistenceFailureAudit.record("coredata.joinRecords.failed", error: error)
            context.rollback()
            return false
        }
    }

    /// Joins `records` (newest first) into the first, renames the rest and saves.
    private func join(_ records: [NSManagedObject], in context: NSManagedObjectContext) throws -> Bool {
        guard let record = records.first else { return false }
        var decoded: [LocalFernletDatabase] = []
        for record in records {
            guard let payload = record.value(forKey: "payloadData") as? Data else { return false }
            decoded.append(try decoder.decode(LocalFernletDatabase.self, from: payload))
        }
        guard var joined = decoded.first else { return false }
        for older in decoded.dropFirst() {
            joined = try BlobThreeWayMerge.joined(newer: joined, older: older)
        }
        record.setValue(try encoder.encode(joined), forKey: "payloadData")
        record.setValue(Self.primaryRecordID, forKey: "recordID")
        record.setValue(Date(), forKey: "updatedAt")
        for (object, var content) in zip(records, decoded).dropFirst() {
            // Its days and counts are the primary's now: counted twice they would say "more data".
            content.days = [:]
            content.dayContentSummary = DayContentSummary()
            content.memories = []
            object.setValue(try encoder.encode(content), forKey: "payloadData")
            object.setValue(Self.joinedRecordID, forKey: "recordID")
        }
        try context.save()
        FernletAuditLog.log("coredata.records.joined", context: ["count": "\(records.count)"])
        return true
    }

    /// The request for every record with `recordID`, newest first, read from the store rather than from
    /// what the context already holds.
    private static func recordsRequest(_ recordID: String) -> NSFetchRequest<NSManagedObject> {
        let request = NSFetchRequest<NSManagedObject>(entityName: "FernletDatabaseRecord")
        request.predicate = NSPredicate(format: "recordID == %@", recordID)
        request.sortDescriptors = [NSSortDescriptor(key: "updatedAt", ascending: false)]
        request.shouldRefreshRefetchedObjects = true
        return request
    }

    /// Fans the blob's `days` into per-row `DayRecord`s once (idempotent, batched, crash-safe). Called
    /// only after a CLEAN aggregate decode (never under read-only recovery, which would fan out an empty
    /// fallback). On any batch failure it leaves `daysMigratedToRows` false so a later launch resumes —
    /// `upsert` skips rows already written, so the rows themselves are the progress cursor. This permanent
    /// lazy backfill is what makes retiring the blob's `days` safe.
    private func migrateDaysToRowsIfNeeded(_ database: LocalFernletDatabase) -> LocalFernletDatabase {
        guard !database.daysMigratedToRows else { return database }
        let pairs = database.days.sorted { $0.key < $1.key }
        if !pairs.isEmpty {
            // Backfill+MERGE, not backfill+skip. For a dateKey WITHOUT a row: write it. For a key that
            // ALREADY has a row: normally the row is authoritative (another device wrote a fresher edit
            // that synced in, or a prior batch / updateDay wrote it) so we skip — overwriting with the
            // blob's copy, stamped with the blob's single global `updatedAt`, could clobber a newer edit
            // both locally and back over CloudKit. BUT a mixed-version fleet can leave a fresher edit only
            // in the shared blob: an old build re-writes a same-day edit into `days` (its encoder drops the
            // `daysMigratedToRows` key, so this build re-runs migration) — skipping it as "existing" and
            // then clearing the blob would lose that edit. So when the blob day carries STRICTLY MORE logged
            // content than the existing row, prefer it (overwrite the row). This is best-effort: the legacy
            // blob has only one global `updatedAt`, so true per-day freshness is NOT recoverable — logged-
            // content count is the tiebreak for the transient mixed-version window, chosen to preserve
            // rather than drop user data.
            //
            // PRIVACY (S3): legacy blob days from pre-hardening builds may carry cycle/intimate
            // `healthContext` (and, in principle, sealed-journal plaintext) that the normal saveSnapshot/
            // updateDay path strips before a synced row is written. Route EVERY migration write through the
            // same SanitizedDay strip so no unstripped sensitive content lands in the uncapped, CloudKit-
            // synced DayRecord rows. cycle/intimate are always nil'd. Sealed-journal *text* cannot be
            // stripped here: which journal ids are sealed is app-layer state (DiaryStore's sealed-id hook),
            // not reachable in the repository — so we pass an empty sealed set (unsealed text is legitimate
            // blob content and must be preserved). Any residual sealed-journal plaintext in a legacy blob is
            // self-healed by `DiaryStore.mutatePastDay`, which DOES have the sealed set, the next time that
            // day is touched (matching the existing WI-1 historical-scrub behaviour).
            let stamp = database.updatedAt
            let existingRows = dayRecordRepository.load(dateKeys: pairs.map(\.key))
            // Pre-strip each blob day ONCE (privacy barrier), then decide backfill/overwrite by comparing
            // the STRIPPED copy's content — so soon-to-be-stripped sensitive content can't tip the "richer"
            // heuristic. Each survivor is written through the same SanitizedDay it was compared on.
            let toWrite: [DayRecordUpsert] = pairs.compactMap { key, blobDay in
                let sanitized = SanitizedDay.sanitizing(blobDay, sealedJournalIDs: [])
                if let existing = existingRows[key],
                   Self.loggedContentCount(sanitized.day) <= Self.loggedContentCount(existing) {
                    return nil  // existing row is authoritative (not strictly poorer) → skip
                }
                return DayRecordUpsert(sanitized: sanitized, updatedAt: stamp)
            }
            let batchSize = 250
            var index = 0
            while index < toWrite.count {
                let slice = Array(toWrite[index..<min(index + batchSize, toWrite.count)])
                let ok = dayRecordRepository.upsert(slice)
                guard ok else { return database }  // leave the flag false → resume next launch
                index += batchSize
            }
        }
        var migrated = database
        migrated.daysMigratedToRows = true
        // Seed the detection summary from the blob's days, then retire the blob's day cache (the rows just
        // written are authoritative). The `days` field stays decodable so an older build can still lazily
        // backfill from a blob that predates this clearing.
        //
        // TRADEOFF (item J — intentional, do NOT "fix" by re-seeding blob days): clearing `days` closes the
        // Stage-B privacy leak structurally (days-with-healthContext no longer sit in the synced blob). The
        // cost is a transient UX degradation: an OLD-build second device that adopts this cleared blob shows
        // empty recent history UNTIL it upgrades — after which CloudKit re-imports the per-row DayRecords and
        // history returns. This is NOT data loss: the rows are intact and authoritative. Re-populating
        // `days` here to spare the old build would regress the privacy win, so we accept the degradation.
        migrated.dayContentSummary = DayContentSummary(days: Array(database.days.values))
        migrated.days = [:]
        // The "migration complete" state must not be cached as if it were persisted: returning the
        // UN-migrated value keeps `daysMigratedToRows` false in memory too, so the next load retries
        // the backfill rather than trusting a flag that was never written (R7).
        guard saveDatabase(migrated) else {
            FernletAuditLog.log("coredata.dayMigration.saveFailed")
            return database
        }
        return migrated
    }

    /// The bounded recent-day window, oldest-first, for derived-table rebuilds — so a rebuild never scans
    /// the whole (now uncapped) history.
    ///
    /// When the day-history memo (`cachedAllDays`) is warm and migration is complete, the window is built
    /// from that in-memory cache (patched with the just-written `patching` day) — avoiding the per-save
    /// `loadRecent(370)` fetch + decode that defeated the memo on the hottest path. When the cache is cold
    /// or migration is still pending (rows aren't yet authoritative), it falls back to the row fetch,
    /// overlaying the just-written day so a not-yet-persisted-here edit still shows in the derived tables.
    private func recentDayPairs(patching: (dateKey: String, day: FernletDay)? = nil) -> [(String, FernletDay)] {
        if let cache = cachedAllDays, cachedDatabase?.daysMigratedToRows == true {
            var byKey = cache
            if let patching {
                byKey[patching.dateKey] = patching.day
            }
            return boundedRecentPairs(from: byKey)
        }
        var byKey = Dictionary(
            dayRecordRepository.loadRecent(limit: FernletLimits.derivedLogWindowDays).map { ($0.date, $0) },
            uniquingKeysWith: { _, new in new }
        )
        if let patching {
            byKey[patching.dateKey] = patching.day
        }
        return boundedRecentPairs(from: byKey)
    }

    /// The newest `derivedLogWindowDays` days from a day set, oldest-first — the derived tables and
    /// detection summary read this bounded window regardless of history depth.
    ///
    /// Sorts the key/value PAIRS rather than the keys, so there is no second dictionary lookup to
    /// force-unwrap (R5) — identical output, and it cannot rot if the key list is ever filtered
    /// separately from the dictionary.
    private func boundedRecentPairs(from byKey: [String: FernletDay]) -> [(String, FernletDay)] {
        byKey.sorted { $0.key > $1.key }
            .prefix(FernletLimits.derivedLogWindowDays)
            .map { ($0.key, $0.value) }
            .sorted { $0.0 < $1.0 }
    }

    /// Loads the entire day history (rows, overlaid with any not-yet-migrated blob-only days),
    /// memoizing the result only once migration has completed and the store is readable.
    public func loadAllDays() -> [String: FernletDay] {
        if let cached = cachedAllDays { return cached }
        return readAllDays().days
    }

    /// The entire day history like ``loadAllDays()``, naming the day rows that would not decode, and
    /// not accounting for every row under read-only recovery (the blob's fetch or decode failed), after
    /// a day-row fetch that failed, or with a row that has no date key (see `DayHistoryRead`). A memo
    /// installed from a read that did not account for every row is dropped and read again — a failed
    /// fetch must not keep answering "no days" to the one caller that asked to be told.
    public func loadAllDaysWithUnreadable() -> DayHistoryRead {
        if let cached = cachedAllDays, let unreadable = cachedUnreadableDayKeys {
            return DayHistoryRead(days: cached, unreadableDayKeys: unreadable, accountsForEveryRow: !isPersistenceBlocked)
        }
        cachedAllDays = nil
        return readAllDays()
    }

    /// The uncached read behind ``loadAllDays()`` and ``loadAllDaysWithUnreadable()``: the rows (with
    /// the ones that would not decode, and whether every one was accounted for), the blob-only days
    /// overlaid, and the memo installed under the rules below, with its unreadable days.
    private func readAllDays() -> DayHistoryRead {
        let database = loadDatabase(todayKey: FernletDate.dayKey(for: .now))  // ensure decoded + migration attempted
        let rows = dayRecordRepository.loadAllWithUnreadable()
        var all = rows.days
        // Blob fallback (safety net for the not-fully-migrated state): if migration hasn't completed (a
        // failed batch leaves `daysMigratedToRows` false), a day may live ONLY in the blob with no row yet.
        // Overlay those blob-only days so history doesn't read short — mirroring loadDay/snapshot(from:).
        // Rows are authoritative where both exist, so only fill keys the row store is missing.
        // Post-migration `database.days` is empty, so this is a no-op there.
        if !database.daysMigratedToRows {
            for (key, day) in database.days where all[key] == nil {
                all[key] = day
            }
        }
        // Only memoize once migration has completed and the store is readable. Caching a partially-migrated
        // set (a failed batch leaves `daysMigratedToRows` false) would short-circuit the resume-on-next-load
        // and strand the un-backfilled days.
        if cachedDatabase?.daysMigratedToRows == true, !isPersistenceBlocked {
            if all.count <= Self.maxMemoizedDayRows {
                cachedAllDays = all
                cachedUnreadableDayKeys = rows.accountsForEveryRow ? rows.unreadableDayKeys : nil
            } else {
                FernletAuditLog.log("coredata.dayMemo.skipped", context: [
                    "days": "\(all.count)",
                    "cap": "\(Self.maxMemoizedDayRows)"
                ])
            }
        }
        return DayHistoryRead(
            days: all,
            unreadableDayKeys: rows.unreadableDayKeys,
            accountsForEveryRow: rows.accountsForEveryRow && !isPersistenceBlocked
        )
    }

    /// Reads the Tier-2 memory records from the device-local sidecar — never the mirrored blob, which
    /// has carried none since 2026-09-23. Read-only here: the save path is the sidecar's only writer.
    public func loadTierTwoMemories() -> [TierTwoMemoryRecord] {
        tierTwoMemoryStore.load()
    }

    /// The synchronous blob load: serves the memo, or fetches/decodes the primary record —
    /// migrating from the legacy JSON store on first launch, retrying the blob→row backfill
    /// whenever it is incomplete, and latching read-only recovery on fetch/decode failure.
    ///
    /// Every stage except the decode is the shared pipeline it has in common with
    /// ``loadSnapshotAsync(todayKey:)``; only the decode differs (synchronous, on the main actor,
    /// under its own signpost).
    private func loadDatabase(todayKey: String) -> LocalFernletDatabase {
        switch beginStagedBlobLoad(todayKey: todayKey) {
        case .resolved(let database):
            return database
        case .needsDecode(let payload, let recordUpdatedAt):
            do {
                let decoded = try StartupTiming.timed("CoreDataFernletRepository.loadDatabase.decode") {
                    try decoder.decode(LocalFernletDatabase.self, from: payload)
                }
                return finishStagedBlobLoad(decoded: decoded, recordUpdatedAt: recordUpdatedAt)
            } catch {
                // Record exists but is corrupt. Do NOT overwrite with legacy data.
                return stagedBlobDecodeFailed(error)
            }
        }
    }

    /// What the pre-decode stages of an aggregate-blob load produced.
    ///
    /// The sync (`loadDatabase`) and async (`loadSnapshotAsync`) entry points differ ONLY in how they
    /// decode the payload — off the main actor in the async case. Everything around that decode (the
    /// cache check, the fetch three-way, first-launch legacy migration, the payload-nil guard, the
    /// read-only-recovery latches) was previously written twice and drifted apart, so it is staged
    /// here and this type is the seam the two decode strategies plug into.
    private enum StagedBlobLoad {
        /// A database is already in hand: the warm memo, a first-launch legacy migration, or the empty
        /// read-only-recovery fallback. Nothing left to decode.
        case resolved(LocalFernletDatabase)
        /// The primary record was found and carries a payload the caller must decode, along with the
        /// record's `updatedAt` read BEFORE any decode (see `beginStagedBlobLoad(todayKey:)`).
        case needsDecode(payload: Data, recordUpdatedAt: Date?)
    }

    /// Stages an aggregate-blob load up to (but not including) the payload decode.
    ///
    /// Resolves in one of four ways:
    /// - **warm memo** — served straight back, retrying the blob→row backfill first when a prior
    ///   migration attempt didn't finish (the permanent lazy backfill that makes retiring the blob's
    ///   `days` safe);
    /// - **no record** — first launch or fresh install: clear the recovery latches, migrate from the
    ///   legacy JSON store, fan its days into rows, and persist (unless the migration's own save
    ///   already installed a cache);
    /// - **fetch failed** — latch read-only recovery and hand back the empty fallback, never the
    ///   legacy store (a transient Core Data error must not be mistaken for a fresh install);
    /// - **record found** — return its payload for the caller to decode.
    ///
    /// `recordUpdatedAt` is read here, before the decode, on purpose. The async path MUST capture it
    /// before its `await` (the managed object may not be touched across a suspension the same way),
    /// and reading it eagerly on the sync path too keeps the two identical: the value is only ever
    /// consumed when the decode installs a fresh cache, and `migrateDaysToRowsIfNeeded`'s save either
    /// succeeds (in which case the cache is already installed and this value goes unused) or rolls the
    /// context back (restoring the stamp we read).
    private func beginStagedBlobLoad(todayKey: String) -> StagedBlobLoad {
        assert(!todayKey.isEmpty, "today key required")

        if let cached = cachedDatabase {
            // Permanent lazy backfill: if a prior migration attempt didn't finish, retry on every load
            // until the rows are written (the flag flips true) — what makes retiring the blob safe.
            return .resolved(moveBlobMemoriesToRows(cached.daysMigratedToRows ? cached : migrateDaysToRowsIfNeeded(cached)))
        }

        // Stage 1: Check if a record exists at all (two records left by two first launches are one first).
        _ = joinDuplicateRecords()
        let record: NSManagedObject
        switch fetchRecordResult() {
        case .found(let fetchedRecord):
            record = fetchedRecord
        case .missing:
            // No record — first launch or fresh install. Migrate from legacy, then fan its days to rows.
            clearReadOnlyRecoveryFlags()
            var migrated = migrateDatabase(todayKey: todayKey)
            migrated = migrateDaysToRowsIfNeeded(migrated)
            migrated = moveBlobMemoriesToRows(migrated)
            if cachedDatabase == nil, !saveDatabase(migrated) {
                FernletAuditLog.log("coredata.legacyMigration.saveFailed")
            }
            return .resolved(migrated)
        case .failed(let error):
            markPersistenceBlockedByFetchFailure(error)
            return .resolved(LocalFernletDatabase())
        }

        // Stage 2: Record exists — hand its payload to the caller's decode strategy.
        guard let payload = record.value(forKey: "payloadData") as? Data else {
            print("[Fernlet] Core Data record exists but payloadData is nil; entering read-only recovery mode.")
            markPersistenceBlockedByDecodeFailure()
            return .resolved(LocalFernletDatabase())
        }
        return .needsDecode(payload: payload, recordUpdatedAt: record.value(forKey: "updatedAt") as? Date)
    }

    /// The post-decode stage shared by both entry points: a clean decode clears the read-only-recovery
    /// latches, retries the blob→row backfill, and installs the memo — but only if nothing else already
    /// did (the backfill's own `saveDatabase` installs a cache, and on the async path a concurrent save
    /// may have raced us; in both cases the existing cache is the fresher one and must not be replaced).
    private func finishStagedBlobLoad(decoded: LocalFernletDatabase, recordUpdatedAt: Date?) -> LocalFernletDatabase {
        clearReadOnlyRecoveryFlags()
        // The record decoded, so the first-launch migration is done and the legacy JSON can never be read
        // again (only a `.missing` record reads it). Left behind, it is stale data a store reset would revive.
        legacyRepository.retireMigratedDatabaseFile()
        let database = moveBlobMemoriesToRows(migrateDaysToRowsIfNeeded(decoded))
        if cachedDatabase == nil {
            cachedDatabase = database
            cachedRecordUpdatedAt = recordUpdatedAt
        }
        return database
    }

    /// The one corruption policy for both entry points: a record that exists but will not decode
    /// latches read-only recovery (dropping every memo, so nothing half-read is served) and yields the
    /// empty fallback. It is NEVER overwritten with legacy data, and `saveDatabase` then refuses to
    /// write until a later load succeeds — that latch is what stops a transient failure from being
    /// persisted over real data.
    private func stagedBlobDecodeFailed(_ error: Error) -> LocalFernletDatabase {
        print("[Fernlet] Core Data record decode failed; entering read-only recovery mode: \(error.localizedDescription)")
        markPersistenceBlockedByDecodeFailure()
        return LocalFernletDatabase()
    }

    /// True while the aggregate store is in read-only recovery (a failed fetch/decode returned the empty
    /// fallback). Day-row writes are skipped in this state so a no-op save can't corrupt a day's row.
    private var isPersistenceBlocked: Bool {
        persistenceBlockedByDecodeFailure || persistenceBlockedByFetchFailure
    }

    /// Whether the snapshot most recently returned by `loadSnapshotAsync` / `loadSnapshot` is the
    /// read-only-recovery fallback (a transient Core Data / CloudKit fetch or a payload decode
    /// failed), rather than real data. The fallback's blob-held aggregates are EMPTY; its `day` may
    /// still be real — `snapshot(from:)` sources today from its per-row store, a separate store that
    /// a corrupt blob does not take down. A remote-change reload MUST consult this before applying
    /// the returned snapshot over live in-memory state — applying the fallback blanks every
    /// aggregate-backed screen until the next successful reload. The latch is cleared by the next
    /// successful load, so reading it immediately after a load reflects that load's outcome.
    public var isInReadOnlyRecovery: Bool { isPersistenceBlocked }

    private func markPersistenceBlockedByDecodeFailure() {
        persistenceBlockedByDecodeFailure = true
        cachedDatabase = nil
        cachedAllDays = nil
        cachedRecordUpdatedAt = nil
    }

    private func markPersistenceBlockedByFetchFailure(_ error: Error) {
        persistenceBlockedByFetchFailure = true
        cachedDatabase = nil
        cachedAllDays = nil
        print("[Fernlet] Core Data record fetch failed; entering read-only recovery mode: \(error.localizedDescription)")
    }

    /// Clears the read-only recovery latches once the store is readable again. A transient
    /// fetch/decode failure must not permanently block saves for the rest of the session:
    /// the latches only need to hold while the in-memory state may be a failure fallback.
    private func clearReadOnlyRecoveryFlags() {
        persistenceBlockedByDecodeFailure = false
        persistenceBlockedByFetchFailure = false
    }

    /// Erases every persisted day row, the snapshot blob record, the legacy JSON store, the
    /// device-local Tier-2 sidecar, and every in-memory memo of them.
    ///
    /// All of them must go together. The per-row `DayRecord` store is the authoritative source of
    /// truth, so clearing only the blob leaves the whole history intact; clearing only the rows leaves
    /// the blob's `days` cache to repopulate them; and leaving the legacy JSON file behind lets the
    /// blob→row migration re-seed rows from it on a later launch. The memos must be dropped too, or the
    /// next read serves the data we just deleted straight back.
    ///
    /// When iCloud sync is on, these deletions propagate as ordinary CloudKit deletes. The Tier-2
    /// sidecar never reached iCloud, so its delete is purely local — and it is purged here explicitly
    /// even though the legacy repository's purge also takes the same file, so the wipe cannot come to
    /// depend on the two sharing it.
    public func purgeAllPersistedData() -> Bool {
        var succeeded = dayRecordRepository.deleteAll()
        if !tierTwoMemoryStore.purge() { succeeded = false }
        // G9-3: memory rows and their tombstones go too (a wipe is not a forget: nothing to keep out).
        if !memoryRepository.deleteAll() { succeeded = false }
        // Steps 2 and 3: every book item row and deletion mark go too.
        if !bookItems.deleteAll() { succeeded = false }
        deletedBookItems = nil
        knownBookItems = [:]
        knownBookSlices = nil
        bookItemsReadable = false
        adoptedRecordStamp = nil
        memoryRowBytes = [:]
        pendingBlobMemoryIDs = []

        let context = controller.container.viewContext
        let request = NSFetchRequest<NSManagedObject>(entityName: "FernletDatabaseRecord")
        do {
            for record in try context.fetch(request) { context.delete(record) }
            if context.hasChanges { try context.save() }
        } catch {
            PersistenceFailureAudit.record("coredata.purge.failed", error: error)
            context.rollback()
            succeeded = false
        }

        if !legacyRepository.purgeAllPersistedData() { succeeded = false }

        cachedDatabase = nil
        cachedRecordUpdatedAt = nil
        cachedAllDays = nil
        // What the app holds after a wipe is its own fresh start, not a change to the record that is gone.
        appCopy = nil
        servedCopy = nil
        // A decode/fetch failure earlier in the session latches writes off. The stores are empty now, so
        // the latch must clear or the user could not save anything after wiping.
        persistenceBlockedByDecodeFailure = false
        persistenceBlockedByFetchFailure = false
        return succeeded
    }

    /// Deletes the device-local Tier-2 sidecar only (G9-3 "Forget patterns", or a remote change that
    /// brought a newer learn-from date); the next save rebuilds it from the days that date allows.
    public func purgeTierTwoMemories() -> Bool {
        tierTwoMemoryStore.purge()
    }

    /// Encodes and persists the aggregate blob to its single Core Data record, refusing while a
    /// read-only-recovery latch is set; on success the memo is updated with the known-good state,
    /// on failure the context is rolled back and every memo is dropped.
    private func saveDatabase(_ database: LocalFernletDatabase, invalidatesDayCache: Bool = true) -> Bool {
        assert(database.schemaVersion >= 1, "schema version invalid")
        // Most saves (e.g. migration) may have changed the day history underneath the memo, so
        // drop it — the next read re-decodes the fresh rows. saveSnapshot/updateDay instead patch the memo
        // in place for the single day they wrote (item H) and pass `invalidatesDayCache: false`, so a normal
        // save no longer re-fetches and re-decodes the whole (uncapped) history on the hot path.
        if invalidatesDayCache {
            cachedAllDays = nil
        }
        guard !persistenceBlockedByDecodeFailure else {
            print("[Fernlet] Refusing to save after Core Data database decode failed.")
            return false
        }
        guard !persistenceBlockedByFetchFailure else {
            print("[Fernlet] Refusing to save after Core Data record fetch failed.")
            return false
        }
        if let cached = cachedDatabase, cachedRecordUpdatedAt != nil, cached.hasSameContent(as: database) {
            // Nothing in the record changed: writing it would only make a newer version of the same
            // content, over whatever the other device is about to send.
            return true
        }
        let data: Data
        do {
            data = try encoder.encode(database)
        } catch {
            // Audited, not asserted: a non-finite number reaching JSON is a runtime data
            // condition. `false` is the caller's existing not-durable signal.
            PersistenceFailureAudit.record("coredata.encode.failed", error: error)
            return false
        }

        let context = controller.container.viewContext
        let record: NSManagedObject
        switch fetchRecordResult() {
        case .found(let fetchedRecord):
            record = fetchedRecord
        case .missing:
            record = NSEntityDescription.insertNewObject(
                forEntityName: "FernletDatabaseRecord",
                into: context
            )
        case .failed(let error):
            markPersistenceBlockedByFetchFailure(error)
            return false
        }
        record.setValue(Self.primaryRecordID, forKey: "recordID")
        record.setValue(data, forKey: "payloadData")
        record.setValue(Date(), forKey: "updatedAt")

        do {
            if context.hasChanges {
                try context.save()
            }
            cachedDatabase = database  // Update cache with known-good state
            let before = cachedRecordUpdatedAt
            cachedRecordUpdatedAt = record.value(forKey: "updatedAt") as? Date
            // A copy that was in step with the record before this save is in step with it after.
            if appCopy?.stamp == before { appCopy?.stamp = cachedRecordUpdatedAt }
            if servedCopy?.stamp == before { servedCopy?.stamp = cachedRecordUpdatedAt }
            return true
        } catch {
            PersistenceFailureAudit.record("coredata.save.failed", error: error)
            context.rollback()
            cachedDatabase = nil  // Invalidate on failure
            cachedAllDays = nil   // …and the day memo, so a caller that patched it in place re-reads fresh
            return false
        }
    }

    /// The stored record's stamp, read from the store itself: what the context holds may lag an import
    /// that has just landed.
    private func fetchRecordUpdatedAt() -> Date? {
        let request = NSFetchRequest<NSDictionary>(entityName: "FernletDatabaseRecord")
        request.predicate = NSPredicate(format: "recordID == %@", Self.primaryRecordID)
        request.sortDescriptors = [NSSortDescriptor(key: "updatedAt", ascending: false)]
        request.resultType = .dictionaryResultType
        request.propertiesToFetch = ["updatedAt"]
        request.fetchLimit = 1
        do {
            return try controller.container.viewContext.fetch(request).first?["updatedAt"] as? Date
        } catch {
            markPersistenceBlockedByFetchFailure(error)
            return cachedRecordUpdatedAt
        }
    }

    /// Three-way outcome of the primary aggregate-record fetch.
    ///
    /// Distinguishing `missing` (first launch — safe to migrate from the legacy store) from
    /// `failed` (store unreadable — must latch read-only recovery and never migrate) is what
    /// keeps a transient Core Data error from being treated as a fresh install.
    private enum FetchRecordResult {
        case found(NSManagedObject)
        case missing
        case failed(Error)
    }

    /// Fetches the primary aggregate record: the newest, when two are there for a moment (they are joined
    /// by ``joinDuplicateRecords()``, never dropped here). With none left but joined ones, which two
    /// devices joining at once can cause, those become the primary again.
    private func fetchRecordResult() -> FetchRecordResult {
        #if DEBUG
        if let forcedFetchFailureForTesting {
            self.forcedFetchFailureForTesting = nil
            return .failed(forcedFetchFailureForTesting)
        }
        #endif

        let context = controller.container.viewContext
        do {
            if let primary = try context.fetch(Self.recordsRequest(Self.primaryRecordID)).first {
                return .found(primary)
            }
            let joined = try context.fetch(Self.recordsRequest(Self.joinedRecordID))
            guard let record = joined.first else { return .missing }
            if try !join(joined, in: context) {
                record.setValue(Self.primaryRecordID, forKey: "recordID")
                try context.save()
            }
            return .found(record)
        } catch {
            context.rollback()
            return .failed(error)
        }
    }

    /// First-launch migration source: loads the legacy local-JSON database wholesale.
    private func migrateDatabase(todayKey: String) -> LocalFernletDatabase {
        assert(!todayKey.isEmpty, "today key required")
        return legacyRepository.loadDatabaseForMigration(todayKey: todayKey)
    }

    /// Assembles the `FernletSnapshot` handed to the store: blob-held aggregates (via the shared
    /// `FernletSnapshot.assembled(todayKey:day:from:)` slice mapping) plus today's day from its
    /// row (with the pre-migration blob fallback described inline).
    private func snapshot(from database: LocalFernletDatabase, todayKey: String) -> FernletSnapshot {
        // Today's day comes from its row (the authoritative day store). While migration is incomplete (a
        // failed/lagging backfill leaves `daysMigratedToRows` false) the row may not be written yet, so fall
        // back to the blob's copy — which still holds the day until migration clears `days` — before
        // returning an empty day. Otherwise an empty today would surface and the next save would clobber the
        // real entries. Post-migration `database.days` is empty, so this fallback is a no-op there.
        let day = dayRecordRepository.load(dateKeys: [todayKey])[todayKey]
            ?? database.days[todayKey]
            ?? FernletDay(date: todayKey)
        var snapshot = FernletSnapshot.assembled(todayKey: todayKey, day: day, from: database)
        // G9-3: memories come from their own rows (the blob's `memories` is empty once moved).
        snapshot.memories = servedMemories(from: database)
        return snapshot
    }

    /// A coarse count of logged items on a day, used ONLY as the migration content-merge tiebreak (item D)
    /// when two same-day copies compete and the legacy blob has no per-day freshness stamp. Counts discrete
    /// entries plus one point each for sleep, water, and real HealthKit content — enough to tell "richer"
    /// from "sparser" without needing FernletDay to be Equatable. Not a durability metric; a heuristic.
    nonisolated private static func loggedContentCount(_ day: FernletDay) -> Int {
        day.meals.count + day.workouts.count + day.plannedWorkouts.count + day.journals.count
            + day.hygiene.count + day.completedPersonalCareTaskIDs.count
            + (day.sleep == nil ? 0 : 1)
            + (day.bottleCount > 0 ? 1 : 0)
            + ((day.healthContext?.hasContent ?? false) ? 1 : 0)
    }

    nonisolated private static func decodeDatabaseAsync(from data: Data) async throws -> LocalFernletDatabase {
        let signpostID = StartupTiming.begin("CoreDataFernletRepository.loadDatabase.decode.async")
        defer { StartupTiming.end("CoreDataFernletRepository.loadDatabase.decode.async", signpostID: signpostID) }

        let decoder = RowPayloadCoders.makeDecoder()
        return try decoder.decode(LocalFernletDatabase.self, from: data)
    }
}
