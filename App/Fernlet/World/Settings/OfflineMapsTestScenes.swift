// OfflineMapsTestScenes.swift
// Fernlet
//
// DEBUG test scenes for Settings › Home map › Offline maps (watch plan step 10c, build step 10), one a drawing of build step 6, so
// each state can be drawn on a simulator without an Apple Watch, a download or a map host. `FERNLET_UI_TEST_OFFLINE_MAPS=<scene>`
// names one; ``OfflineMapsTestSceneHost`` draws the app's own page for a fixed ``OfflineMapsModel``. Nothing real is read, asked
// or kept: the switch acts on a keeper over an empty folder of its own. The `add…` scenes draw the Add a place screen with
// fixed answers for the edition and the search; its map is the real one, so its tiles come from Apple for the drawing's
// place (Ouray, Colorado), never for where the simulator or a person is.
//
// The whole file is DEBUG only: none of it is in a shipping build.

#if DEBUG
import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// The Offline maps page's DEBUG test scenes.
enum OfflineMapsTestScenes {
    /// The scene asked for at launch, if any (`UITestSupport.offlineMapsScene`).
    static var requested: String? { UITestSupport.offlineMapsScene.flatMap { names.contains($0) ? $0 : nil } }

    /// Every scene's name: the drawings `phone-auto`, `phone-fetching`, `phone-failed`, `phone-delete`, `phone-off`,
    /// `phone-nowatch` and `phone-row-a`, and `none` (no place added yet).
    nonisolated static let names = ["auto", "fetching", "failed", "delete", "off", "nowatch", "none", "row"] + addNames

    /// The Add a place screen's scenes: the drawings `phone-pin` (`add`), `phone-ready` (`add-ready`) and `phone-none`
    /// (`add-none`); a pin dropped with no name yet (`add-unnamed`); the wait (`add-checking`); no edition to be had
    /// (`add-failed`); and the search's list, its nothing found and its no answer.
    nonisolated static let addNames = ["add", "add-checking", "add-ready", "add-unnamed", "add-none", "add-failed", "add-search",
                                       "add-search-none", "add-search-failed"]

    /// The drawing's place: Ouray, Colorado.
    nonisolated static let ourayPoint = GeoPoint(38.0251, -107.6656)
    /// What the drawing's edition offers round Ouray: its own square and the one to its south, 5.3 MB together.
    nonisolated static let ourayOffer = OfflineOffer.squares([.topo(south: 38, west: -108): 2_700_000, .topo(south: 37, west: -108): 2_600_000])
    /// What the fixed search finds.
    nonisolated static let hits = [
        WorldPlaceSearchHit(id: 0, name: "Ouray", detail: "Ouray, CO, United States", point: ourayPoint),
        WorldPlaceSearchHit(id: 1, name: "Ouray Perimeter Trail", detail: "Ouray, CO, United States", point: GeoPoint(38.0296, -107.6712)),
        WorldPlaceSearchHit(id: 2, name: "Ouray Ice Park", detail: "Ouray, CO, United States", point: GeoPoint(38.0165, -107.6745)),
    ]

    /// The Add a place screen of scene `name`, brought to the state the scene shows.
    @MainActor static func addModel(named name: String) -> OfflineAddPlaceModel {
        let search = FixedPlaceSearch(answer: name == "add-search" ? hits : name == "add-search-none" ? [] : nil)
        let model = OfflineAddPlaceModel(start: ourayPoint, distance: 260_000, searcher: search, isDecoy: { false }, offer: { _ in
            switch name {
            case "add-none": return OfflineOffer.none
            case "add-failed": return .unknown
            case "add-checking":
                // Bounded: the scene's picture is taken long before.
                do {
                    try await Task.sleep(for: .seconds(600))
                } catch {
                    return .unknown
                }
                return .unknown
            default: return ourayOffer
            }
        }, add: { _, _ in false })
        switch name {
        case "add": break
        case "add-search", "add-search-none", "add-search-failed":
            model.words = "Ouray"
            model.submitSearch(area: nil)
        default:
            model.dropPin(at: ourayPoint)
            if name == "add-ready" { model.name = "Ouray, Colorado" }
        }
        return model
    }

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
                if name == "row" {
                    row
                } else if OfflineMapsTestScenes.addNames.contains(name) {
                    OfflineAddPlacePage(model: OfflineMapsTestScenes.addModel(named: name))
                } else {
                    page
                }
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
        } addPlace: {
            OfflineAddPlacePage(model: OfflineMapsTestScenes.addModel(named: "add"))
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

/// A search with one fixed answer, which asks nobody: the scenes', and the tests'.
struct FixedPlaceSearch: WorldPlaceSearching {
    /// What every search finds; nil for no answer.
    let answer: [WorldPlaceSearchHit]?

    func places(matching words: String, within area: MapViewport?) async -> [WorldPlaceSearchHit]? {
        answer
    }
}
#endif
