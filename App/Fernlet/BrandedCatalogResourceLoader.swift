import Foundation
import FernletDomainModel
import FernletFoundation
import FoodCatalog

/// Where the full packaged-food list stands on this iPhone: the four states Settings shows
/// (``SettingsPackagedFoodsSection``, owner's picks of 2026-12-12).
enum PackagedFoodListState: Equatable {
    /// Attached to search and scans, with how many foods it holds and the space it takes.
    case onThisPhone(foods: Int, bytes: Int64)
    /// Being opened or downloaded, with the part that has arrived (0 to 1).
    case downloading(Double)
    /// Removed by the person, and kept off until they download it again.
    case removed
    /// The last attempt did not bring it.
    case failed
}

/// Loads the full branded food database (364,457 products) and attaches it to the live `FoodCatalog` as
/// a secondary source, so barcode scans and search resolve the full branded set.
///
/// The database is an Apple-hosted Background Assets pack (``AppleHostedFoodPack``), so it is *not* part
/// of the base install. When it is absent the catalog falls back to its bundled base source (generics +
/// the curated branded floor) plus the user's own remembered items — nothing here ever blocks launch or
/// crashes on failure.
///
/// A pack already on the device is opened without asking the network anything. Otherwise it is
/// downloaded just after launch, and a failed download is tried again on a later foreground. A file with
/// no rows, or in a layout this build does not know (`FoodCatalogLayout`), counts as no pack.
///
/// iOS never clears a pack by itself, so the person can (``remove(from:)``). A list they removed stays
/// removed: no launch, foreground or app update brings it back, only ``downloadAgain(into:)`` does.
@Observable
@MainActor
final class BrandedCatalogResourceLoader {
    /// The person removed the list on this iPhone. Device-local: another device keeps its own copy.
    /// A FROZEN persisted token.
    static let removedKey = "fernlet.packagedFoods.removed"

    /// The scale-tuned config for the branded source: it is 100% one `data_type`, so the priority
    /// `ORDER BY` is a wasted full-match-set sort — skip it, and cap candidates tightly (we only ever
    /// display a handful) so a broad prefix over ~364k rows stays a few milliseconds.
    private static let candidateCap = 600

    /// The least time between two retries after a failed request: a foreground activation inside it
    /// does nothing, so switching apps back and forth never queues download after download.
    static let retryInterval: TimeInterval = 5 * 60

    /// What Settings shows.
    private(set) var state: PackagedFoodListState = .downloading(0)

    @ObservationIgnored private let pack: any BrandedFoodPack
    @ObservationIgnored private let defaults: UserDefaults
    /// The attached database, kept to answer which of a recipe's foods only it holds.
    @ObservationIgnored private var source: SQLiteBundledFoodSource?
    /// The single in-flight load. R3 (task fan-out): overlapping calls await this one instead of each
    /// starting a download.
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    /// When the last download failed (offline, no space), so a later foreground can try again (roadmap
    /// G1, F10: a failure used to wait for the next cold launch).
    @ObservationIgnored private var lastFailure: Date?
    /// Set when the newest pack is here and holds no database this build can read: asking again by
    /// itself cannot help, so the retry never runs.
    @ObservationIgnored private var packUnusable = false

    init(pack: any BrandedFoodPack = AppleHostedFoodPack(), defaults: UserDefaults = .standard) {
        self.pack = pack
        self.defaults = defaults
        if defaults.bool(forKey: Self.removedKey) { state = .removed }
    }

    /// Best-effort attach of the branded catalog. Safe to call more than once (no-op once attached, and
    /// a concurrent call joins the one in flight), never throws, never blocks launch. Leaves the catalog
    /// on base + user items on any failure, and when the person removed the list.
    func loadBrandedCatalog(into catalog: FoodCatalog) async {
        if let inFlight {
            await inFlight.value
            return
        }
        guard source == nil, !catalog.hasBrandedSource else { return }
        let task = Task { await self.performLoad(into: catalog) }
        inFlight = task
        await task.value
        inFlight = nil
    }

    /// Tries the load again when the last attempt FAILED at least ``retryInterval`` ago (roadmap G1,
    /// F10), and reopens a list whose file is gone. Otherwise a no-op once attached, before any attempt, after an unusable pack, after a removal, and
    /// inside the interval. Called on every foreground activation
    /// (`FernletStore.retryBrandedCatalogIfNeeded()`).
    func retryIfNeeded(into catalog: FoodCatalog, now: Date = Date()) async {
        await reopenIfDead(in: catalog)
        guard source == nil, !packUnusable, let lastFailure,
              now.timeIntervalSince(lastFailure) >= Self.retryInterval else { return }
        await loadBrandedCatalog(into: catalog)
    }

    /// Opens the list again when its file went away under it: iOS can replace the pack while the app is in
    /// the background, and a new pack may not hold the old file.
    private func reopenIfDead(in catalog: FoodCatalog) async {
        guard inFlight == nil, let open = source else { return }
        let answers = await Task.detached { open.stillAnswers() }.value
        guard !answers, source === open else { return }
        FernletAuditLog.log("brandedCatalog.pack.reopening")
        catalog.detachBrandedSource()
        source = nil
        await loadBrandedCatalog(into: catalog)
    }

    /// The person asked for the list: after removing it, or after a failed download.
    func downloadAgain(into catalog: FoodCatalog) async {
        defaults.removeObject(forKey: Self.removedKey)
        packUnusable = false
        await loadBrandedCatalog(into: catalog)
    }

    /// The person removed the list: takes it out of search and scans at once, and deletes the pack.
    ///
    /// The choice is stored first. If iOS does not delete the pack now, the next launch asks again
    /// (``performLoad(into:)``), and the list stays out of the app meanwhile.
    func remove(from catalog: FoodCatalog) async {
        guard inFlight == nil else { return }
        defaults.set(true, forKey: Self.removedKey)
        catalog.detachBrandedSource()
        source = nil
        lastFailure = nil
        state = .removed
        await deletePack()
    }

    /// "Delete everything" makes this a fresh install, which gets the list at its next launch.
    func forgetRemoval() {
        defaults.removeObject(forKey: Self.removedKey)
    }

    /// Which of `ids` name foods that only the full list holds, for the count in the removal's question.
    func foodsOnlyInTheList(among ids: Set<UUID>) -> Set<UUID> {
        guard let source, !ids.isEmpty else { return [] }
        return Set(source.items(ids: Array(ids)).map(\.id))
    }

    /// The actual acquisition, run inside the single in-flight task (see `loadBrandedCatalog`).
    private func performLoad(into catalog: FoodCatalog) async {
        if defaults.bool(forKey: Self.removedKey) {
            state = .removed
            // A removal iOS did not finish, or a pack an update brought back.
            if await pack.localDatabase() != nil { await deletePack() }
            return
        }
        state = .downloading(0)
        if let url = await pack.localDatabase(), attach(from: url, into: catalog) { return }
        do {
            try await pack.download { [weak self] part in
                await self?.noteProgress(part)
            }
        } catch {
            lastFailure = Date()
            state = .failed
            // Recovery: stay on base coverage until a later foreground retries (`retryIfNeeded`). Logged
            // unconditionally so a Release install can say WHY it is on the base catalog.
            FernletAuditLog.log(
                "brandedCatalog.pack.unavailable",
                context: ["error": error.localizedDescription]
            )
            return
        }
        lastFailure = nil
        guard let url = await pack.localDatabase(), attach(from: url, into: catalog) else {
            FernletAuditLog.log("brandedCatalog.pack.unusable")
            packUnusable = true
            state = .failed
            return
        }
    }

    /// Moves the bar while a download runs; a late report after it ended changes nothing.
    private func noteProgress(_ part: Double) {
        guard case .downloading = state else { return }
        state = .downloading(min(max(part, 0), 1))
    }

    private func deletePack() async {
        do {
            try await pack.remove()
        } catch {
            FernletAuditLog.log("brandedCatalog.pack.removeFailed", context: ["error": error.localizedDescription])
        }
    }

    private func attach(from url: URL, into catalog: FoodCatalog) -> Bool {
        guard let source = SQLiteBundledFoodSource(
            url: url,
            skipPriorityOrder: true,
            candidateCap: Self.candidateCap
        ) else { return false }
        // A file with no `food` table opens fine and counts zero rows; attaching it would put a source
        // that answers nothing ahead of the fallback.
        guard source.count > 0 else { return false }
        catalog.attachBrandedSource(source)
        self.source = source
        state = .onThisPhone(foods: source.count, bytes: Self.fileBytes(url))
        return true
    }

    /// The file's size, or 0 when the system will not say.
    private static func fileBytes(_ url: URL) -> Int64 {
        do {
            return Int64(try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        } catch {
            FernletAuditLog.log("brandedCatalog.pack.sizeUnknown", context: ["error": error.localizedDescription])
            return 0
        }
    }
}
