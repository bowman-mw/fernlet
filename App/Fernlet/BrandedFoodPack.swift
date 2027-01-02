import BackgroundAssets
import FernletFoundation
import Foundation
import System

/// Where the branded food database comes from: the pack's local file, its download and its removal.
///
/// ``BrandedCatalogResourceLoader`` decides when; this only does. The app uses ``AppleHostedFoodPack``,
/// and `BrandedFoodPackTests` a double, since a real pack needs App Store Connect behind it.
nonisolated protocol BrandedFoodPack: Sendable {
    /// The database's file when this build's version of it is on the device, else nil. Asked again for
    /// every open and never stored: the system may move the file when it updates the pack.
    ///
    /// `@concurrent`: it runs off the caller's actor. The caller is on the main actor, where iOS warns that
    /// asking where a pack is can hang; without the mark an async function stays on its caller's actor.
    @concurrent func localDatabase() async -> URL?
    /// Downloads the newest pack, or throws (offline, no such pack, no space). `progress` hears the
    /// part that has arrived, 0 to 1, as it grows.
    func download(progress: @escaping @Sendable (Double) async -> Void) async throws
    /// Deletes the pack from the device. The caller has closed the database first.
    func remove() async throws
}

/// The branded food database as an Apple-hosted Background Assets pack (`BrandedFoodPack/README.md`).
///
/// The App Store hosts the pack and the system downloads and unpacks it; Fernlet names the pack and
/// sends nothing else. The only file that talks to `AssetPackManager` for this pack (`BrandedFoodPackTests`).
///
/// **Versions.** Every installed version of the app is served the same live pack, and a new pack can
/// arrive while the app holds the old database open. So each published database has a file name of its
/// own, a file name's contents never change, and a pack keeps the files that app versions still in use
/// ask for. A build that finds no file under its name has no pack, and uses the bundled foods.
nonisolated struct AppleHostedFoodPack: BrandedFoodPack {
    /// The pack's id in App Store Connect and in `BrandedFoodPack/Manifest.json`.
    static let packID = "branded-foods"
    /// This build's database inside the pack. A new database gets a new name (see the type's comment).
    static let databasePath = "Foods/BrandedFoods-v2.sqlite"
    /// What the pack takes to download, for Settings: the size of the archive `make-pack.sh` builds. Apple
    /// gives a pack's size only over the network, and the button has to say it before that.
    static let downloadBytes: Int64 = 36_254_057

    @concurrent func localDatabase() async -> URL? {
        let url: URL
        do {
            url = try AssetPackManager.shared.url(for: FilePath(Self.databasePath))
        } catch {
            FernletAuditLog.log("brandedCatalog.pack.noURL", context: ["error": error.localizedDescription])
            return nil
        }
        // Apple returns a URL whether or not a pack holds the file, so the file itself is the answer.
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    func download(progress: @escaping @Sendable (Double) async -> Void) async throws {
        let manager = AssetPackManager.shared
        let reports = Task {
            for await update in manager.statusUpdates(forAssetPackWithID: Self.packID) {
                guard case .downloading(_, let arrived) = update else { continue }
                await progress(arrived.fractionCompleted)
            }
        }
        defer { reports.cancel() }
        // A manifest without the pack throws, as any other failed download does.
        guard let pack = try await manager.manifest.assetPack(withID: Self.packID) else {
            throw CocoaError(.fileNoSuchFile)
        }
        // Asked for only when this build's file is missing, which an older pack already on the device
        // can also mean: it must be brought up to date, not merely be there.
        try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: true)
    }

    func remove() async throws {
        try await AssetPackManager.shared.remove(assetPackWithID: Self.packID)
    }
}
