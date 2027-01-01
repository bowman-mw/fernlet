import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// What Settings › Home map › Offline maps shows (watch plan step 10c, build step 10; drawings approved 2026-12-29).
///
/// A plain value, so the page draws the same from the store and from a test scene.
nonisolated struct OfflineMapsModel: Equatable, Sendable {
    /// One place the person added.
    struct Row: Identifiable, Equatable, Sendable {
        /// The place's own id.
        let id: UUID
        /// The name the person gave it.
        let name: String
        /// How its trail map stands.
        let status: OfflinePlaceStatus
    }

    /// The Apple Watch's trail maps.
    struct Trail: Equatable, Sendable {
        /// The bytes of the trail maps that came by themselves, round home and trips.
        var automaticBytes: Int
        /// The places added by hand, in the order they were added.
        var places: [Row]
    }

    /// The room the maps take.
    struct Storage: Equatable, Sendable {
        /// The World map's regions and land files, in bytes.
        var worldBytes: Int
        /// The trail maps, in bytes; nil where they have no section.
        var trailBytes: Int?
        /// Whether there is anything to delete.
        var offersDelete: Bool
    }

    /// Whether "Download maps" is on.
    var downloads: Bool
    /// The trail maps' section; nil without Fernlet on a paired Apple Watch (owner's pick 17 A) and in a decoy.
    var trail: Trail?
    /// The storage section; nil in a decoy, which shows nothing of the maps.
    var storage: Storage?

    /// Every map's bytes together: the value of Home map's row.
    var totalBytes: Int { (storage?.worldBytes ?? 0) + (storage?.trailBytes ?? 0) }
}

extension OfflineMapsModel {
    /// The page for `keeper` now. `hasWatchApp` says whether a paired Apple Watch has Fernlet.
    @MainActor
    init?(keeper: MapStoreKeeper?, hasWatchApp: Bool, isDecoy: Bool = false) {
        guard let keeper else { return nil }
        downloads = keeper.choice == .download
        guard !isDecoy else { return }
        let showsTrail = WatchTopoFeature.isOn && hasWatchApp
        if showsTrail {
            // Bounded: OfflinePlaceBook.maxPlaces.
            let rows = keeper.visiblePlaces.map { Row(id: $0.id, name: $0.name, status: keeper.status(of: $0)) }
            trail = Trail(automaticBytes: keeper.automaticTopoBytes, places: rows)
        }
        storage = Storage(worldBytes: keeper.worldBytes, trailBytes: showsTrail ? keeper.topoBytes : nil, offersDelete: keeper.offersDelete)
    }
}

/// Settings › Home map › **Offline maps**: the Download maps switch, the Apple Watch's trail maps, and the room the maps
/// take, with their deletes. Shown only where ``WatchTopoFeature`` is on; elsewhere Home map keeps the switch itself.
struct OfflineMapsPage: View {
    @Bindable var store: FernletStore

    var body: some View {
        OfflineMapsList(model: model, onDelete: delete, onRetry: { store.worldMaps.retryTopo() }, onDeleteAll: deleteAll) {
            MapDownloadsSwitch(maps: store.worldMaps) { store.wantWorldMaps() }
        } addPlace: {
            OfflineAddPlacePage(model: OfflineAddPlaceModel(store: store))
        }
        .fernletPushedPage(OfflineMapsCopy.title)
        .task { await opened() }
        .accessibilityIdentifier("screen.settings.offlineMaps")
    }

    private var model: OfflineMapsModel {
        OfflineMapsModel(keeper: store.worldMaps, hasWatchApp: store.watchLink.transport?.hasCounterpart == true,
                         isDecoy: store.duressSessionActive) ?? OfflineMapsModel(downloads: false)
    }

    /// Reads what is kept, and lets a download that found no connection try again now the person is looking.
    private func opened() async {
        await store.worldMaps.loadIfNeeded()
        guard model.trail?.places.contains(where: { $0.status == .waiting }) == true else { return }
        store.worldMaps.retryTopo()
    }

    private func delete(_ place: OfflineMapsModel.Row) {
        let gone = store.worldMaps.removePlace(place.id, keeping: store.worldMapPoints())
        FernletFeedback.system.play(gone ? .done : .failed)
    }

    private func deleteAll() {
        FernletFeedback.system.play(store.worldMaps.deleteMaps() ? .done : .failed)
    }
}

/// Home map's row into ``OfflineMapsPage``: its name and every map's size together (owner's pick 15 A).
struct OfflineMapsRowLabel: View {
    /// Every map's bytes.
    let bytes: Int
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At the accessibility sizes the size takes the second line, so the name never breaks mid-word.
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let size = bytes > 0 ? Text(verbatim: OfflineMapsCopy.size(bytes)) : nil
        SettingsIconRowLabel(sprite: WorldSprites.pin, title: Text(OfflineMapsCopy.title), detail: isLarge ? size : nil,
                             value: isLarge ? nil : size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(OfflineMapsCopy.title))
            .accessibilityValue(bytes > 0 ? Text(OfflineMapsCopy.rowValue(OfflineMapsCopy.size(bytes))) : Text(verbatim: ""))
    }
}

/// The Offline maps page for one ``OfflineMapsModel``, with the Download maps switch and the Add a place screen the
/// caller hands it.
struct OfflineMapsList<Switch: View, AddPlace: View>: View {
    let model: OfflineMapsModel
    /// Deletes one place's map, once the person said so.
    let onDelete: (OfflineMapsModel.Row) -> Void
    /// Asks again after a failed download.
    let onRetry: () -> Void
    /// Deletes every map, once the person said so.
    let onDeleteAll: () -> Void
    private let downloadSwitch: Switch
    /// The Add a place screen, pushed from the trail section's last row.
    private let addPlace: AddPlace
    /// The place whose delete is being asked about.
    @State private var asking: OfflineMapsModel.Row?
    @State private var isAskingAll = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Whether the text is at an accessibility size: sizes move under their names.
    private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }

    /// The page for `model`. `asking` opens it with one place's delete question up (a test scene's picture).
    init(model: OfflineMapsModel, asking: OfflineMapsModel.Row? = nil, onDelete: @escaping (OfflineMapsModel.Row) -> Void,
         onRetry: @escaping () -> Void, onDeleteAll: @escaping () -> Void, @ViewBuilder downloadSwitch: () -> Switch,
         @ViewBuilder addPlace: () -> AddPlace) {
        self.model = model
        self.onDelete = onDelete
        self.onRetry = onRetry
        self.onDeleteAll = onDeleteAll
        self.downloadSwitch = downloadSwitch()
        self.addPlace = addPlace()
        _asking = State(initialValue: asking)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                FernletFramedSection(header: nil) { downloadSwitch }
                if let trail = model.trail { trailSection(trail) }
                if let storage = model.storage { storageSection(storage) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 30)
        }
        .fernletPageBackground()
        .fernletPrompt(Text(OfflineMapsCopy.deleteQuestion(asking?.name ?? "")), isPresented: isAsking, presenting: asking,
                       tone: .serious) { place in
            FernletPromptButton(Text(OfflineMapsCopy.deleteMap), role: .destructive) { onDelete(place) }
            FernletPromptButton(Text(OfflineMapsCopy.keepMap), role: .cancel)
        } message: { _ in
            Text(OfflineMapsCopy.deleteDetail)
        }
        .fernletPrompt(Text(MapsCopy.deleteQuestion), isPresented: $isAskingAll, tone: .serious) {
            FernletPromptButton(Text(MapsCopy.delete), role: .destructive) { onDeleteAll() }
            FernletPromptButton(Text(MapsCopy.keep), role: .cancel)
        } message: {
            Text(OfflineMapsCopy.deleteAllDetail)
        }
    }

    private var isAsking: Binding<Bool> {
        Binding(get: { asking != nil }, set: { if !$0 { asking = nil } })
    }

    // MARK: Sections

    /// The Apple Watch's trail maps: what came by itself, then each place added, under the note.
    private func trailSection(_ trail: OfflineMapsModel.Trail) -> some View {
        FernletFramedSection(header: Text(OfflineMapsCopy.trail), footer: Text(model.downloads ? OfflineMapsCopy.note : OfflineMapsCopy.offNote)) {
            sizedRow(Text(OfflineMapsCopy.automatic), detail: Text(OfflineMapsCopy.automaticDetail), bytes: trail.automaticBytes)
                .accessibilityIdentifier("settings.offlineMaps.automatic")
            // Bounded: OfflinePlaceBook.maxPlaces.
            ForEach(trail.places) { place in placeRow(place) }
            addRow(trail)
        }
    }

    /// "Add a place", last in the section: dimmed and not to be tapped while Download maps is off (drawing `phone-off`),
    /// and once the list holds as many places as it may.
    private func addRow(_ trail: OfflineMapsModel.Trail) -> some View {
        let isOffered = model.downloads && trail.places.count < OfflinePlaceBook.maxPlaces
        return NavigationLink {
            addPlace
        } label: {
            SettingsIconRowLabel(sprite: WorldSprites.plus, title: Text(OfflineMapsCopy.add))
        }
        .buttonStyle(FernletRowButtonStyle(showsChevron: true))
        .disabled(!isOffered)
        .opacity(isOffered ? 1 : 0.45)
        .accessibilityIdentifier("settings.offlineMaps.add")
    }

    /// How much room the maps take, and Delete maps.
    private func storageSection(_ storage: OfflineMapsModel.Storage) -> some View {
        FernletFramedSection(header: Text(OfflineMapsCopy.onThisPhone)) {
            sizedRow(Text(OfflineMapsCopy.world), detail: nil, bytes: storage.worldBytes)
                .accessibilityIdentifier("settings.offlineMaps.world")
            if let trail = storage.trailBytes {
                sizedRow(Text(OfflineMapsCopy.trail), detail: nil, bytes: trail)
                    .accessibilityIdentifier("settings.offlineMaps.trail")
            }
            Button { isAskingAll = true } label: {
                FernletRowLabel(title: Text(MapsCopy.delete), destructive: true)
            }
            .buttonStyle(FernletRowButtonStyle(showsChevron: false))
            .disabled(!storage.offersDelete)
            .accessibilityIdentifier("settings.offlineMaps.deleteAll")
        }
    }

    // MARK: Rows

    /// A name with its size: beside it, or on the line under it at the accessibility sizes. No size for nothing kept.
    private func sizedRow(_ title: Text, detail: Text?, bytes: Int) -> some View {
        let size = bytes > 0 ? Text(verbatim: OfflineMapsCopy.size(bytes)) : nil
        return VStack(alignment: .leading, spacing: 2) {
            FernletRowLabel(title: title, detail: isLarge ? (detail ?? size) : detail, value: isLarge ? nil : size)
            if isLarge, detail != nil, let size {
                size.font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim)
            }
        }
        .padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    /// One added place: its name and size or what its download is doing, then its delete.
    private func placeRow(_ place: OfflineMapsModel.Row) -> some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 7) {
                placeLabel(place)
                if case .downloading(let done, let total) = place.status {
                    ProgressView(value: Double(min(done, total)), total: Double(max(total, 1)))
                        .tint(Color.moss)
                        .accessibilityHidden(true)
                }
                if place.status == .failed {
                    Button(action: onRetry) { Text(OfflineMapsCopy.retry) }
                        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                        .accessibilityIdentifier("settings.offlineMaps.retry")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { asking = place } label: { FernletIcon(.close) }
                .buttonStyle(.plain)
                .fernletTapTarget(minWidth: 44, minHeight: 44)
                .accessibilityLabel(Text(OfflineMapsCopy.deleteLabel(place.name)))
                .accessibilityIdentifier("settings.offlineMaps.delete")
        }
        .padding(.vertical, 7)
    }

    /// The place's name over what its map is doing, read by VoiceOver as one line.
    private func placeLabel(_ place: OfflineMapsModel.Row) -> some View {
        let name = Text(verbatim: place.name)
        return Group {
            switch place.status {
            case .here(let bytes):
                let size = bytes > 0 ? Text(verbatim: OfflineMapsCopy.size(bytes)) : nil
                FernletRowLabel(title: name, detail: isLarge ? size : nil, value: isLarge ? nil : size)
            case .downloading(let done, let total):
                let sizes = OfflineMapsCopy.progress(done: done, of: total)
                FernletRowLabel(title: name, detail: Text(OfflineMapsCopy.downloading(done: sizes.done, of: sizes.total)))
            case .waiting:
                FernletRowLabel(title: name, detail: Text(OfflineMapsCopy.waiting))
            case .failed:
                FernletRowLabel(title: name, detail: Text(OfflineMapsCopy.failed).foregroundStyle(Color.terracottaInk))
            }
        }
        .accessibilityElement(children: .combine)
    }
}
