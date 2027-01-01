import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

extension OfflineAddPlaceModel {
    /// The screen over the app's own maps: it opens over the person's first home, or over the whole world when they
    /// marked none (never over where they are, which this screen does not read); Apple's search; the store's keeper.
    convenience init(store: FernletStore) {
        let home = store.duressSessionActive ? nil : store.worldHomes.bases.first?.point
        self.init(start: home ?? GeoPoint(20, 0), distance: home == nil ? WidePinCamera.distanceRange.upperBound : WidePinCamera.openingDistance,
                  searcher: ApplePlaceSearch(), isDecoy: { store.duressSessionActive },
                  offer: { await store.worldMaps.offer(round: $0) },
                  add: { store.worldMaps.addPlace(name: $0, at: $1) != nil })
    }
}

/// Settings › Home map › Offline maps › **Add a place** (drawings `phone-pin`, `phone-ready`, `phone-none`): Apple's
/// muted map without fog under a pin fixed in its middle, a search field over it, and a sheet at the bottom that says
/// what the place would bring. Only where ``WatchTopoFeature`` is on, as the row that opens it.
///
/// VoiceOver reads the search field, its results, then the map as one element, then the sheet. At the accessibility
/// text sizes the sheet and the results scroll inside their share of the screen, so no word is cut.
struct OfflineAddPlacePage: View {
    @State private var model: OfflineAddPlaceModel
    /// What the map shows, once it said so.
    @State private var viewport: MapViewport?
    /// The screen's own size under the plate, which the map fills.
    @State private var size: CGSize = .zero
    /// The sheet's height, which lifts the pin and Apple's credit clear of it.
    @State private var sheetHeight: CGFloat = 0
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    /// The screen's two text fields.
    private enum Field: Hashable {
        /// "Search for a place".
        case search
        /// The place's name.
        case name
    }

    /// How far above the pin's tip its sprite's middle stands, in points (the sprite is 28 points tall).
    private static let pinLift: CGFloat = 14
    /// The share of the screen the sheet may take before it scrolls: most of it, so at the largest text the button
    /// under the words is still on screen.
    private static let share: CGFloat = 0.72
    /// The room the search field takes above its results, in points, at the usual text size.
    private static let fieldRoom: CGFloat = 80

    /// The screen for `model`, made once and kept while the screen is open.
    init(model: @autoclosure @escaping () -> OfflineAddPlaceModel) {
        _model = State(wrappedValue: model())
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            map(in: size)
            VStack(spacing: 8) {
                searchField
                results(limit: size.height - sheetHeight - Self.fieldRoom)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            sheet(limit: size.height * Self.share)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { sheetHeight = $0 }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        .fernletPushedPage(OfflineMapsCopy.add)
        .task(id: model.look) { await model.runLook() }
        .task(id: model.query) { await model.runSearch() }
        .accessibilityIdentifier("screen.settings.offlineMaps.add")
    }

    // MARK: The map

    /// Apple's map, the outline of the squares and the pin, read by VoiceOver as one element.
    private func map(in size: CGSize) -> some View {
        // On the picked point once there is one, wherever the map put it (a found place lands near the middle, and the
        // sheet growing does not carry it along); until then in the middle of the map above the sheet.
        let picked = model.stage.point.flatMap { point in viewport.map { $0.screenPoint(for: point, in: size) } }
        let pin = picked ?? pinPoint(in: size)
        return ZStack {
            AppleWidePinMap(camera: model.camera, darkStyle: colorScheme == .dark, bottomInset: sheetHeight,
                            onViewport: { viewport = $0 }, onPersonMove: { model.personMovedMap() })
            if let viewport {
                OfflineSquaresOutline(squares: model.stage.outlined, viewport: viewport)
                    .allowsHitTesting(false)
            }
            WorldSpriteView(sprite: WorldSprites.pin, scale: 4)
                .position(x: pin.x, y: pin.y - Self.pinLift)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(OfflineMapsCopy.mapLabel))
        .accessibilityIdentifier("settings.offlineMaps.add.map")
    }

    /// Where the pin's tip stands while the map is moved under it: the middle of the map above the sheet.
    private func pinPoint(in size: CGSize) -> CGPoint {
        CGPoint(x: size.width / 2, y: max(size.height - sheetHeight, 0) / 2)
    }

    // MARK: Search

    /// "Search for a place". Only Return searches: typing asks nobody.
    private var searchField: some View {
        HStack(spacing: 10) {
            WorldSpriteView(sprite: WorldSprites.search, scale: 2).accessibilityHidden(true)
            TextField(text: $model.words, prompt: .fieldPrompt(verbatim: AddressedCopy.plain(OfflineMapsCopy.search))) {
                Text(OfflineMapsCopy.search)
            }
            .textFieldStyle(.plain)
            .font(FernletFramedFont.field)
            .foregroundStyle(WorldPalette.bark)
            .submitLabel(.search)
            .focused($focus, equals: .search)
            .onSubmit { model.submitSearch(area: viewport) }
            .accessibilityIdentifier("settings.offlineMaps.add.search")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 2))
    }

    /// What the search found, under the field: up to five places, or one line saying there are none or no answer came.
    @ViewBuilder
    private func results(limit: CGFloat) -> some View {
        switch model.search {
        case .idle:
            EmptyView()
        case .searching:
            resultsBox { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12) }
        case .none:
            resultsBox { resultLine(OfflineMapsCopy.searchNone) }
        case .failed:
            resultsBox { resultLine(OfflineMapsCopy.searchFailed) }
        case .hits(let hits):
            resultsBox {
                OfflineFittedScroll(limit: max(limit, 120)) {
                    VStack(spacing: 0) {
                        // Bounded: WorldPlaceSearchRules.maxHits.
                        ForEach(hits) { hit in
                            if hit.id != hits.first?.id { Divider().overlay(WorldPalette.ink.opacity(0.16)) }
                            Button { picked(hit) } label: {
                                FernletRowLabel(title: Text(verbatim: hit.name), detail: hit.detail.isEmpty ? nil : Text(verbatim: hit.detail))
                                    .padding(.vertical, 7)
                            }
                            .buttonStyle(FernletRowButtonStyle(showsChevron: false))
                            .accessibilityIdentifier("settings.offlineMaps.add.hit")
                        }
                    }
                }
            }
        }
    }

    private func resultsBox(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, 12)
            .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(WorldPalette.ink, lineWidth: 2))
    }

    private func resultLine(_ words: LocalizedStringResource) -> some View {
        Text(words)
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
    }

    private func picked(_ hit: WorldPlaceSearchHit) {
        focus = nil
        model.pick(hit)
    }

    // MARK: The sheet

    /// The sheet at the bottom: what to do, or what the place under the pin would bring.
    private func sheet(limit: CGFloat) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18)
        return OfflineFittedScroll(limit: limit) {
            VStack(alignment: .leading, spacing: 10) { sheetContent }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 14)
        }
        .background { shape.fill(WorldPalette.paper).ignoresSafeArea(edges: .bottom) }
        .overlay { shape.stroke(WorldPalette.ink, lineWidth: 2).ignoresSafeArea(edges: .bottom) }
    }

    @ViewBuilder private var sheetContent: some View {
        switch model.stage {
        case .moving:
            line(OfflineMapsCopy.move)
            wideButton(OfflineMapsCopy.dropPin, .primary, id: "drop") { dropPin() }
                .disabled(viewport == nil)
        case .checking:
            HStack(spacing: 10) {
                ProgressView().accessibilityHidden(true)
                line(OfflineMapsCopy.checking)
            }
            .padding(.vertical, 8)
            .accessibilityElement(children: .combine)
        case .ready:
            readyContent
        case .none:
            heading(OfflineMapsCopy.noMap)
            line(OfflineMapsCopy.noMapDetail)
            wideButton(OfflineMapsCopy.another, .secondary, id: "another") { model.chooseAnother() }
        case .failed:
            heading(OfflineMapsCopy.failed)
            wideButton(OfflineMapsCopy.retry, .secondary, id: "retry") { model.retry() }
        }
    }

    /// The name field (owner's pick 3: Download waits for a name), the line about the outline, and Download.
    @ViewBuilder private var readyContent: some View {
        SectionLabel(verbatim: AddressedCopy.plain(WorldHomeCopy.nameLabel))
        TextField(text: $model.name, prompt: .fieldPrompt(verbatim: AddressedCopy.plain(WorldHomeCopy.nameLabel))) {
            Text(WorldHomeCopy.nameLabel)
        }
        .sheetTextInput()
        .submitLabel(.done)
        .focused($focus, equals: .name)
        .accessibilityIdentifier("settings.offlineMaps.add.name")
        line(OfflineMapsCopy.covers)
        wideButton(OfflineMapsCopy.download(OfflineMapsCopy.size(model.downloadBytes)), .primary, id: "download") { download() }
            .disabled(!model.canDownload)
    }

    private func heading(_ words: LocalizedStringResource) -> some View {
        Text(words)
            .font(FernletFramedFont.cardTitle)
            .foregroundStyle(WorldPalette.bark)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func line(_ words: LocalizedStringResource) -> some View {
        Text(words)
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.bark)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func wideButton(_ words: LocalizedStringResource, _ kind: FernletActionPillKind, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(words).multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(kind))
        .accessibilityIdentifier("settings.offlineMaps.add.\(id)")
    }

    /// Picks the place under the pin, read from what the map shows.
    private func dropPin() {
        guard let viewport, size.width > 0, size.height > 0 else { return }
        focus = nil
        model.dropPin(at: viewport.geo(at: pinPoint(in: size), in: size))
    }

    private func download() {
        focus = nil
        let added = model.download()
        FernletFeedback.system.play(added ? .done : .failed)
        if added { dismiss() }
    }
}

/// The outline of the topographic squares a place would bring, drawn over the map from what the map shows. Each
/// square is one degree a side; its corners go through the same projection as every other layer (``MapViewport``).
struct OfflineSquaresOutline: View {
    /// The squares to outline.
    let squares: Set<MapStoreSquare>
    /// What the map under it shows.
    let viewport: MapViewport

    var body: some View {
        Canvas { context, size in
            // Bounded: the squares round one point, a handful.
            for square in squares.prefix(Self.maxSquares) {
                let rect = Self.frame(of: square, in: viewport, size: size)
                guard WorldLayerGuard.accepts(rect, in: size) else { continue }
                let path = Path(rect)
                context.fill(path, with: .color(Color.moss.opacity(0.18)))
                context.stroke(path, with: .color(WorldPalette.ink), lineWidth: 2.5)
            }
        }
        .accessibilityHidden(true)
    }

    /// The most squares drawn: more than any one point brings.
    static let maxSquares = 64

    /// Where `square` falls in a view of `size` showing `viewport`.
    static func frame(of square: MapStoreSquare, in viewport: MapViewport, size: CGSize) -> CGRect {
        let half = 0.5, south = Double(square.south) * half, west = Double(square.west) * half, side = Double(square.side) * half
        let topLeft = viewport.screenPoint(for: GeoPoint(min(south + side, 85), west), in: size)
        let bottomRight = viewport.screenPoint(for: GeoPoint(max(south, -85), west + side), in: size)
        // East of the date line the square's east edge is one side right of its west edge, whatever the longitude wraps to.
        let width = viewport.isUsable ? side / 360 / viewport.width * Double(size.width) : 0
        return CGRect(x: topLeft.x, y: topLeft.y, width: width, height: bottomRight.y - topLeft.y)
    }
}

/// A scroll view as tall as what it holds, up to `limit`: the sheet and the results stay their own height at the usual
/// text sizes and scroll at the largest, so nothing is cut and the map keeps its share of the screen.
struct OfflineFittedScroll<Content: View>: View {
    /// The most height it takes, in points.
    let limit: CGFloat
    private let content: Content
    @State private var height: CGFloat = 0

    /// A scroll view of `content`, at most `limit` points tall.
    init(limit: CGFloat, @ViewBuilder content: () -> Content) {
        self.limit = limit
        self.content = content()
    }

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(height, 1), max(limit, 1)))
    }
}
