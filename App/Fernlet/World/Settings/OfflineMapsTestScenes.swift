// OfflineMapsTestScenes.swift
// Fernlet
//
// DEBUG test scenes for Settings › Home map › Offline maps (watch plan step 10c, build step 10), one a drawing of build step 6, so
// each state can be drawn on a simulator without an Apple Watch, a download or a map host. `FERNLET_UI_TEST_OFFLINE_MAPS=<scene>`
// names one; ``OfflineMapsTestSceneHost`` draws the app's own page for a fixed ``OfflineMapsModel``. Nothing real is read, asked
// or kept: the switch acts on a keeper over an empty folder of its own.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletLook
import FernletUI
import SwiftUI

/// The Offline maps page's DEBUG test scenes.
enum OfflineMapsTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.offlineMapsScene`).
    static var requested: String? { UITestSupport.offlineMapsScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name: the drawings `phone-auto`, `phone-fetching`, `phone-failed`, `phone-delete`, `phone-off`,
    /// `phone-nowatch` and `phone-row-a`, and `none` (no place added yet).
    nonisolated static let names = ["auto", "fetching", "failed", "delete", "off", "nowatch", "none", "row"]

    /// The drawing's first place.
    nonisolated static let ouray = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    /// The drawing's second place.
    nonisolated static let serene = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))

    /// The drawing's two places, the first standing as `first`.
    nonisolated static func places(_ first: OfflinePlaceStatus = .here(bytes: 5_300_000),
                                   _ second: OfflinePlaceStatus = .here(bytes: 4_000_000)) -> [OfflineMapsModel.Row] {
        [OfflineMapsModel.Row(id: ouray, name: "Ouray, Colorado", status: first),
         OfflineMapsModel.Row(id: serene, name: "Lake Serene, Washington", status: second)]
    }

    /// The page of scene `name`: the drawing's sizes.
    nonisolated static func model(named name: String) -> OfflineMapsModel {
        let storage = { (trail: Int?) in OfflineMapsModel.Storage(worldBytes: 14_200_000, trailBytes: trail, offersDelete: true) }
        let page = { (rows: [OfflineMapsModel.Row], trail: Int) in
            OfflineMapsModel(downloads: name != "off", trail: OfflineMapsModel.Trail(automaticBytes: 2_800_000, places: rows), storage: storage(trail))
        }
        switch name {
        case "fetching": return page(places(.downloading(done: 1_500_000, of: 5_300_000), .waiting), 2_800_000)
        case "failed": return page(places(.failed), 6_800_000)
        case "none": return page([], 2_800_000)
        case "nowatch": return OfflineMapsModel(downloads: true, trail: nil, storage: storage(nil))
        default: return page(places(), 12_100_000)
        }
    }
}

/// Draws one Offline maps scene: the page, or Home map's row for `row`.
struct OfflineMapsTestSceneHost: View {
    /// The scene's name (``OfflineMapsTestScenes/names``).
    let name: String
    @State private var keeper = OfflineMapsTestSceneHost.keeper()

    var body: some View {
        NavigationStack {
            Group {
                if name == "row" { row } else { page }
            }
            .fernletPageBackground()
        }
        .task { keeper.choose(name == "off" ? .standard : .download) }
    }

    /// The page for the scene's model; `delete` opens with the first place's question up.
    private var page: some View {
        let model = OfflineMapsTestScenes.model(named: name)
        return OfflineMapsList(model: model, asking: name == "delete" ? model.trail?.places.first : nil, onDelete: { _ in },
                               onRetry: {}, onDeleteAll: {}) {
            MapDownloadsSwitch(maps: keeper) {}
        }
        .fernletPushedPage(OfflineMapsCopy.title)
    }

    /// Home map's row, by itself in its section.
    private var row: some View {
        ScrollView {
            FernletFramedSection("The map") {
                Button {} label: { OfflineMapsRowLabel(bytes: 26_300_000) }
                    .buttonStyle(FernletRowButtonStyle(showsChevron: true))
            }
            .padding(16)
        }
        .fernletPushedPage("Home map")
    }

    /// A keeper over an empty folder of its own, which asks nobody for anything.
    private static func keeper() -> MapStoreKeeper {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("offline-maps-scene", isDirectory: true)
        return MapStoreKeeper(shelf: MapStoreShelf(folder: folder), source: AppleHostedMapEdition(),
                              defaults: UserDefaults(suiteName: "offline-maps-scene") ?? .standard, bringsLand: false, bringsTopo: false,
                              isDecoy: { false })
    }
}
#endif
