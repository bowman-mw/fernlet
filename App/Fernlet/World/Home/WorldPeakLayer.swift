import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// What Home shares about its peaks and park names (heights build plan, step 9): what stands near the view, read from the
/// downloaded land files off the main actor, and where Home's own buttons are. In memory only, and only while Home shows
/// them: nothing is counted, nothing is saved, and the passport never hears of it.
@MainActor
@Observable
final class WorldPeakModel {
    /// One of Home's own things that a peak keeps clear of.
    enum Control: Hashable {
        /// The status plate with its Today tab, the photo prints, everything down the left column, and the buttons at the
        /// bottom with an open card; and the word that slides out beside the blue button, while it is out.
        case status, prints, column, buttons, buttonWord
    }

    /// What stands near the view.
    private(set) var ground = WorldPeakGround.none
    /// Where each control is, in the window.
    private(set) var controls: [Control: CGRect] = [:]

    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var pending: (source: WorldPeakSource, ask: WorldPeakAsk)?
    /// The parks with a name, once made for the files of one change.
    @ObservationIgnored private var parks: (change: Int, index: WorldParkIndex)?

    /// A read still running ends with the model (the memory wall's ML1).
    isolated deinit {
        task?.cancel()
    }

    /// Reads what stands round `ask` in `source`; with neither, forgets it all, and a read under way comes to nothing.
    func update(_ source: WorldPeakSource?, ask: WorldPeakAsk?) {
        guard let source, let ask else {
            forget()
            return
        }
        guard task == nil else {
            pending = (source, ask)
            return
        }
        run(source, ask)
    }

    /// Lets everything read go.
    func forget() {
        task?.cancel()
        task = nil
        pending = nil
        parks = nil
        if !ground.isEmpty { ground = .none }
    }

    /// Notes where `control` is; nil once it is gone.
    func note(_ control: Control, at frame: CGRect?) {
        guard WorldPeaksFeature.isOn, controls[control] != frame else { return }
        controls[control] = frame
    }

    /// One read off the main actor, then the newest waiting one.
    private func run(_ source: WorldPeakSource, _ ask: WorldPeakAsk) {
        let known = parks?.change == source.change ? parks?.index : nil, language = WorldViewNames.language
        task = Task { [weak self] in
            let (index, ground) = await Task.detached(priority: .userInitiated) {
                let index = known ?? WorldParkIndex(regions: source.regions) { !$0.name.local.isEmpty }
                return (index, WorldPeakGround.read(source.regions, parks: index, round: ask, language: language))
            }.value
            guard let self, !Task.isCancelled else { return }
            self.finish(ground, parks: (source.change, index))
        }
    }

    /// Keeps what was read and starts the waiting read, if any.
    private func finish(_ read: WorldPeakGround, parks index: (change: Int, index: WorldParkIndex)) {
        parks = index
        task = nil
        if read != ground { ground = read }
        guard let next = pending else { return }
        pending = nil
        run(next.source, next.ask)
    }
}

/// Mountain peaks and the name of the park the map is in, over Home's fog (heights build plan, step 9; the approved
/// pictures 6 and 7): a drawn mountain with its name on a small plate, and the park's name in wide capitals. Below the kept
/// places and Sprout, and never in their way: ``WorldPeakLayout`` has the rules. They show, and are read, only while a walk or
/// hike is under way (``WorldPeakOuting``; owner, 2026-12-31). They take no touch, and nothing happens
/// on arriving at one.
///
/// To VoiceOver each peak on screen is one element, "Longs Peak, mountain", and the park's name one, "Hixon Forest, park".
struct WorldPeakLayer: View {
    let store: FernletStore
    let explore: WorldExploreState
    let model: WorldPeakModel
    let viewport: MapViewport
    let size: CGSize
    /// Where Sprout's feet stand.
    let companion: CGPoint
    /// Buildings, name tags, prints and friends already on the map (``WorldMapHome``'s own).
    let places: [CGRect]
    /// Where the open iPhone Duo's item bar goes.
    let barPlacement: DuoBarPlacement
    @Environment(\.duoLayout) private var duo

    /// When to read again.
    private struct Need: Equatable {
        let ask: WorldPeakAsk?
        let change: Int?
    }

    var body: some View {
        let onFoot = WorldPeakOuting.isUnderWay(mapWalk: store.worldLocation.isWalking, guided: store.guidedRunState)
        let source = store.duressSessionActive || !onFoot ? nil : WorldPeakSource.live(store.worldFog.atlas)
        let ask = WorldPeakAsk(viewport)
        ZStack(alignment: .topLeading) {
            if source != nil, !model.ground.isEmpty {
                WorldPeakMarks(ground: model.ground, viewport: viewport, size: size, standing: standing)
                    // Map art: it grows with Larger Text up to xxxLarge, then stays, so the plates don't bury the map.
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .onChange(of: Need(ask: ask, change: source?.change), initial: true) { model.update(source, ask: ask) }
        .onDisappear { model.forget() }
    }

    /// Everything a peak or a park's name keeps clear of.
    private var standing: WorldPeakStanding {
        // The closed iPhone Duo's map starts left of the screen (``DuoLayout/mapLead``).
        let controls = model.controls.mapValues { $0.offsetBy(dx: duo.mapLead, dy: 0) }
        let top = max(controls[.status]?.maxY ?? 0, controls[.prints]?.maxY ?? 0)
        var standing = WorldPeakStanding(taken: places + landmarks + cities, feet: companion)
        standing.taken += [controls[.status], controls[.prints], controls[.buttons], controls[.buttonWord]].compactMap { $0 }
        standing.taken += WorldPeakControls.bars(duo, placement: barPlacement, size: size)
        // The column is as wide as the screen, so it counts only where something (the walk bar, a notice) hangs below the plates.
        if let column = controls[.column], column.maxY > top + WorldPeakControls.columnSlack {
            standing.taken.append(CGRect(x: column.minX, y: top, width: column.width, height: column.maxY - top))
        }
        // The open Duo's fold is no place for a name: it goes on the leading half.
        let width = duo.foldX ?? (duo.isPhone ? size.width : duo.size.width - DuoLayout.railWidth - DuoLayout.railTrailingGap)
        standing.pin = CGPoint(x: duo.mapLead + width / 2, y: max(top, controls[.column]?.maxY ?? 0) + 8)
        standing.width = controls.isEmpty ? 0 : width - 24
        if duo.foldX != nil {
            standing.fold = (duo.mapLead + duo.leadingHalf.upperBound)...(duo.mapLead + duo.trailingHalf.lowerBound)
        }
        return standing
    }

    /// The landmarks near the view: the art, and a found one's plate, which Sprout may have moved below its feet.
    private var landmarks: [CGRect] {
        let book = WorldExploreState.book(store)
        return explore.memo.landmarks(in: store.worldFog.atlas.landmarks, near: viewport, size: size).flatMap { landmark -> [CGRect] in
            let point = viewport.screenPoint(for: landmark.point, in: size)
            guard WorldExploreSelection.isOnScreen(point, size: size) else { return [] }
            let look = WorldLandmarkLook(found: book.isFound(landmark), dark: false), scale = explore.images.mapScale(for: landmark)
            let art = explore.images.image(for: landmark, look: look).map { CGSize(width: CGFloat($0.width) * scale, height: CGFloat($0.height) * scale) } ?? .zero
            let foot = look.found ? point.y - WorldLandmarkPlateRule.plateHeight - 3 : point.y
            let drawn = CGRect(x: point.x - art.width / 2, y: foot - art.height, width: art.width, height: art.height)
            guard look.found else { return [drawn] }
            let name = WorldExploreCopy.name(of: landmark), plate = WorldLandmarkPlateRule.plateRect(name: name, at: point)
            guard WorldLandmarkPlateRule.sproutCovers(plate: name, at: point, feet: companion) else { return [drawn, plate] }
            let middle = WorldLandmarkPlateRule.belowFeet(companion, landmark: point, size: size)
            return [drawn, CGRect(x: middle.x - plate.width / 2, y: middle.y - plate.height / 2, width: plate.width, height: plate.height)]
        }
    }

    /// The found cities' markers when zoomed out, or the city view's plate at the bottom.
    private var cities: [CGRect] {
        guard let atlas = store.worldFog.atlas.openedAtlas else { return [] }
        let book = WorldExploreState.book(store)
        guard WorldExploreSelection.isZoomedOut(viewport) else {
            guard explore.memo.foundCity(at: viewport.center, atlas: atlas, book: book) != nil else { return [] }
            return [CGRect(x: size.width / 2 - 130, y: size.height - WorldCityViewPlate.bottomOffset - 17, width: 260, height: 34)]
        }
        return explore.memo.cities(in: book, atlas: atlas, near: viewport, size: size).map { city in
            let point = viewport.screenPoint(for: city.point, in: size)
            return CGRect(x: point.x - 45, y: point.y - 60, width: 90, height: 60)
        }
    }
}

/// The room Home's own things take, for ``WorldPeakLayer``.
enum WorldPeakControls {
    /// How far the left column may reach below the plates with nothing in it, in points.
    static let columnSlack: CGFloat = 30

    /// How far the item bar's Log disc rises over it, and the disc's width with its frame.
    static let disc = CGSize(width: 78, height: 34)

    /// The item bar with its raised Log disc, or the closed Duo's rail, on a map of `size`.
    static func bars(_ duo: DuoLayout, placement: DuoBarPlacement, size: CGSize) -> [CGRect] {
        let height = WorldItemBar.height + disc.height
        let bottom = (duo.isPhone ? size.height : duo.size.height) - duo.barBottomGap
        let bar = { (x: CGFloat, width: CGFloat) in CGRect(x: x + duo.mapLead, y: bottom - height, width: width, height: height) }
        switch duo.screen {
        case .phone:
            return [CGRect(x: 0, y: bottom - WorldItemBar.height, width: size.width, height: WorldItemBar.height),
                    bar((size.width - disc.width) / 2, disc.width)]
        case .outer:
            let x = duo.size.width - DuoLayout.railWidth - DuoLayout.railTrailingGap
            return [CGRect(x: x + duo.mapLead, y: DuoLayout.railTop, width: DuoLayout.railWidth, height: max(duo.size.height - DuoLayout.railTop, 0))]
        case .inner:
            let end = duo.size.width - DuoLayout.sideGap
            switch placement {
            case .split:
                return [bar(DuoLayout.sideGap, DuoLayout.splitLeadingWidth), bar(end - DuoLayout.splitTrailingWidth, DuoLayout.splitTrailingWidth)]
            case .left: return [bar(DuoLayout.sideGap, DuoLayout.sideBarWidth)]
            case .right: return [bar(end - DuoLayout.sideBarWidth, DuoLayout.sideBarWidth)]
            }
        }
    }

    /// The room a kept place's building takes at `point`, with its `tag` when that shows.
    static func place(at point: CGPoint, tag: String?) -> [CGRect] {
        [WorldNameTagLayout.buildingFrame(at: point)] + (tag.map { [WorldNameTagLayout.tagFrame(at: point, name: $0)] } ?? [])
    }

    /// The room a home's house or a hotel takes, its spot at `point`; the household's house is the bigger one.
    static func home(at point: CGPoint, house: WorldHomeMarkerView.House?) -> CGRect {
        let offset = WorldHomeMarkerView.baseOffset(house: house)
        let side: CGFloat = if case .households = house { 2 * abs(offset.height) } else { 72 }
        return square(side, at: CGPoint(x: point.x + offset.width, y: point.y + offset.height))
    }

    /// The room something `side` points wide and high takes round `point`.
    static func square(_ side: CGFloat, at point: CGPoint) -> CGRect {
        CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
    }

    /// The room `count` friends beside Sprout take, a companion and a name tag each.
    static func friends(_ count: Int, beside feet: CGPoint) -> [CGRect] {
        [92.0, -92.0].prefix(count).map { CGRect(x: feet.x + $0 - 40, y: feet.y - 10, width: 80, height: 100) }
    }
}

/// The peaks and the park's name of one screen, laid out for the text size they are drawn at.
struct WorldPeakMarks: View {
    let ground: WorldPeakGround
    let viewport: MapViewport
    let size: CGSize
    let standing: WorldPeakStanding
    @ScaledMetric(relativeTo: .caption) private var textScale: CGFloat = 1
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let layout = WorldPeakLayout(ground, viewport: viewport, size: size, standing: standing, scale: textScale)
        ZStack(alignment: .topLeading) {
            ForEach(layout.peaks) { shown in
                if let foot = shown.foot, let art = WorldViewMountainArt.home(shown.peak.variant, dark: colorScheme == .dark) {
                    Image(decorative: art, scale: WorldViewMountainArt.scale)
                        .shadow(color: WorldPalette.rgb(0x281408).opacity(0.3), radius: 0, x: 0, y: 2)
                        .worldMapPinned(at: CGPoint(x: foot.x, y: foot.y + WorldViewMountainArt.homeFoot), .bottom)
                }
                WorldPeakPlate(lines: [WorldViewLandMarks.cut(shown.peak.name, to: WorldPeakLayout.maxLetters)],
                               spoken: WorldViewCopy.peakSpoken(shown.peak.name))
                    .accessibilityIdentifier("world.peak")
                    .worldMapPinned(at: shown.plate, .top)
            }
            if let park = layout.park {
                WorldPeakPlate(lines: park.lines, spoken: WorldViewCopy.parkSpoken(park.name), isPark: true)
                    .accessibilityIdentifier("world.park")
                    .worldMapPinned(at: park.plate, .top)
            }
        }
    }
}

/// A peak's or a park's name on Home: a smaller plate than a kept place's tag, in the tag's light and dark colours. A
/// park's is in capitals with wide spacing, so it reads as the name of an area.
struct WorldPeakPlate: View {
    let lines: [String]
    /// What VoiceOver says: the whole name, and what it is.
    let spoken: String
    var isPark = false

    var body: some View {
        Text(verbatim: lines.joined(separator: "\n"))
            .font(.custom(FernletFontName.dmSansBold, size: 12, relativeTo: .caption))
            .tracking(isPark ? 1.6 : 0)
            .textCase(isPark ? .uppercase : nil)
            .multilineTextAlignment(.center)
            .foregroundStyle(WorldPalette.bark)
            .fixedSize()
            .padding(.horizontal, isPark ? 11 : 9)
            .padding(.vertical, 4)
            .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(WorldPalette.ink, lineWidth: 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: spoken))
    }
}

extension View {
    /// Tells `model` where this is on screen while it shows, so no peak stands behind it. Nothing with ``WorldPeaksFeature`` off.
    func worldPeaksKeepClear(_ control: WorldPeakModel.Control, _ model: WorldPeakModel) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.note(control, at: $0) }
            .onDisappear { model.note(control, at: nil) }
    }
}
