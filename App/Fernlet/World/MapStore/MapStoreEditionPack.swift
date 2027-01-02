import BackgroundAssets
import FernletFoundation
import Foundation
import System

/// Where a map edition (the key, the list of regions and their checksums) comes from. The app uses
/// ``AppleHostedMapEdition`` for the World map and ``AppleHostedTopoEdition`` for the watch's topographic map, tests a double.
nonisolated protocol MapEditionSource: Sendable {
    /// The edition on this iPhone, or nil.
    func localEdition() -> Data?
    /// Has Apple bring the newest edition here; throws when it can't (offline, no such pack).
    func requestNewest() async throws
}

/// The map edition as an Apple-hosted Background Assets pack (`MapEditionPack/README.md`).
///
/// It comes through Apple and never through the map host, which therefore isn't given the key. The pack is on demand:
/// nothing asks for it until the person chose "Download maps". The only file that talks to `AssetPackManager` for the
/// map packs (`BrandedFoodPackTests` pins them).
nonisolated struct AppleHostedMapEdition: MapEditionSource {
    /// The pack's id in App Store Connect and in `MapEditionPack/Manifest.json`.
    static let packID = "map-edition"
    /// The pack's folder, asked for whole (as the workout pack's is).
    static let folderPath = "Maps"
    /// The file without the land files' layer, which every app reads. Never renamed: apps already out ask for it.
    static let fileName = "edition-v1.bin"
    /// The file with it. An app from before land files refuses a whole list that names a layer it doesn't know, so the
    /// pack carries both, made in one run with one key (`Scripts/map-store/build_edition.py`).
    static let landFileName = "edition-v2.bin"

    /// Whether to read the list with the land files.
    var bringsLand = WorldHeightsFeature.isOn

    /// The files to look for, the first one there being read: a pack from before land files holds only ``fileName``, and
    /// must go on bringing regions.
    var fileNames: [String] { bringsLand ? [Self.landFileName, Self.fileName] : [Self.fileName] }

    func localEdition() -> Data? {
        do {
            return Self.edition(in: try AssetPackManager.shared.url(for: FilePath(Self.folderPath)), named: fileNames)
        } catch {
            return nil
        }
    }

    /// The first of `names` that can be read in `folder`, or nil. Bounded: the names, two at most.
    static func edition(in folder: URL, named names: [String]) -> Data? {
        for name in names {
            do {
                return try Data(contentsOf: folder.appending(path: name, directoryHint: .notDirectory))
            } catch {
                continue
            }
        }
        return nil
    }

    func requestNewest() async throws {
        try await Self.requestNewest(packID: Self.packID)
    }

    /// Has Apple bring the newest version of the pack `packID` here; throws when it can't.
    static func requestNewest(packID: String) async throws {
        let manager = AssetPackManager.shared
        guard let pack = try await manager.manifest.assetPack(withID: packID) else { throw CocoaError(.fileNoSuchFile) }
        try await manager.ensureLocalAvailability(of: pack, requireLatestVersion: true)
    }
}

/// The watch's topographic edition as an Apple-hosted pack of its own (`TopoEditionPack/README.md`), with its own key.
///
/// It comes as ``AppleHostedMapEdition`` does, and later: ``MapStoreTopoKeeper`` asks for it only when downloads are on, the
/// Fernlet watch app is installed and this is no decoy. Version 1 of the pack (edition 2) is on App Store Connect; a
/// build that finds no pack draws no topographic map.
nonisolated struct AppleHostedTopoEdition: MapEditionSource {
    /// The pack's id in App Store Connect and in `TopoEditionPack/Manifest.json` (owner, 2026-12-29). Permanent: never used
    /// for anything else, never archived.
    static let packID = "topo-edition"
    /// The pack's folder. Not ``AppleHostedMapEdition/folderPath``: iOS shows an app all its packs as one tree.
    static let folderPath = "TopoMaps"
    /// The edition. Never renamed: apps already out ask for it.
    static let fileName = "edition-topo-v1.bin"

    func localEdition() -> Data? {
        do {
            return AppleHostedMapEdition.edition(in: try AssetPackManager.shared.url(for: FilePath(Self.folderPath)), named: [Self.fileName])
        } catch {
            return nil
        }
    }

    func requestNewest() async throws {
        try await AppleHostedMapEdition.requestNewest(packID: Self.packID)
    }
}
