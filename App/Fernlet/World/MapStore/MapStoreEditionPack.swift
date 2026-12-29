import BackgroundAssets
import FernletFoundation
import Foundation
import System

/// Where the map edition (the key, the list of regions and their checksums) comes from. The app uses
/// ``AppleHostedMapEdition``, tests a double.
nonisolated protocol MapEditionSource: Sendable {
    /// The edition on this iPhone, or nil.
    func localEdition() -> Data?
    /// Has Apple bring the newest edition here; throws when it can't (offline, no such pack).
    func requestNewest() async throws
}

/// The map edition as an Apple-hosted Background Assets pack (`MapEditionPack/README.md`).
///
/// It comes through Apple and never through the map host, which therefore isn't given the key. The pack is on demand:
/// nothing asks for it until the person chose "Download maps". The only file that talks to `AssetPackManager` for this
/// pack (`BrandedFoodPackTests` pins them).
nonisolated struct AppleHostedMapEdition: MapEditionSource {
    /// The pack's id in App Store Connect and in `MapEditionPack/Manifest.json`.
    static let packID = "map-edition"
    /// The pack's folder, asked for whole (as the workout pack's is).
    static let folderPath = "Maps"
    /// This build's file in it. A new format gets a new name.
    static let fileName = "edition-v1.bin"

    func localEdition() -> Data? {
        do {
            let folder = try AssetPackManager.shared.url(for: FilePath(Self.folderPath))
            return try Data(contentsOf: folder.appending(path: Self.fileName, directoryHint: .notDirectory))
        } catch {
            return nil
        }
    }

    func requestNewest() async throws {
        let manager = AssetPackManager.shared
        guard let pack = try await manager.manifest.assetPack(withID: Self.packID) else { throw CocoaError(.fileNoSuchFile) }
        try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: true)
    }
}
