import FernletDomainModel
import FernletLook
import SwiftUI

/// The drawn map. Fills the frame it is given; purely decorative (hidden from accessibility, no hit testing).
///
/// Design review "Fernlet Onboarding Walk" (2026-12-02): Home's first-day meadow under a morning mist, eight
/// stepping stones, and Sprout walking them one onboarding step at a time. Back to front: the meadow, the dotted
/// trail and the stones, one prop behind every finished stone, Sprout, the mist, and the stones still ahead showing
/// through it. ``OnboardingMapLayout`` says where everything goes, anchored from the top with `walkHeight`, so a
/// taller frame only shows more meadow below.
///
/// **Motion.** A change of step hops Sprout to its new stone with the live map's own leap (``OnboardingMapHop``);
/// a second change mid-hop sends it on to the latest stone from where it is. As it lands the mist rolls back round
/// the new stone and the finished stone's prop appears. Nothing here takes a touch, so a hop never holds up the
/// step. With Reduce Motion there is no hop and no rolling mist: Sprout and the mist cross-fade to the new state.
/// At rest the scene is still but for Sprout's breath.
struct OnboardingMapScene: View {
    /// What the map shows now.
    private let state: OnboardingMapState
    /// The height the walk is laid out for; a taller frame only shows more meadow below it.
    private let walkHeight: CGFloat
    /// The bottom edge of the Back and "N of 8" chips, in this view's space.
    private let topInset: CGFloat
    /// Reduce Motion: no hop and no rolling mist, a cross-fade instead.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Day or night: the meadow, the stones, the trail and the mist follow it.
    @Environment(\.colorScheme) private var colorScheme
    /// Increase Contrast: the meadow's darker seams and outlines, as on Home.
    @Environment(\.colorSchemeContrast) private var contrast
    /// The stone Sprout stands on, or is hopping to.
    @State private var standing: Int
    /// The furthest stone the trail, the props and the mist show: `state.furthest` once Sprout has landed.
    @State private var revealed: Int
    /// The mist's level (``OnboardingMapMist``): ``revealed``, animated from stone to stone.
    @State private var mistLevel: Double
    /// The furthest stone asked for, shown when the hop in the air lands.
    @State private var wanted: Int
    /// The hop in the air, or the last one.
    @State private var hop: OnboardingMapHop?

    /// Seconds the mist takes to roll back round one stone.
    static let rollSeconds = 0.5
    /// Seconds a Reduce Motion cross-fade takes.
    static let fadeSeconds = 0.3

    /// The map for `state`, its walk laid out for `walkHeight` and its props kept below `topInset` (the bottom
    /// edge of the Back and "N of 8" chips, in this view's space) where they can be.
    init(state: OnboardingMapState, walkHeight: CGFloat, topInset: CGFloat) {
        self.state = state
        self.walkHeight = walkHeight
        self.topInset = topInset
        let target = OnboardingMapTarget(state)
        _standing = State(initialValue: target.stone)
        _revealed = State(initialValue: target.furthest)
        _mistLevel = State(initialValue: Double(target.furthest))
        _wanted = State(initialValue: target.furthest)
    }

    var body: some View {
        GeometryReader { proxy in
            let layout = OnboardingMapLayout(width: proxy.size.width, walkHeight: walkHeight, topInset: topInset)
            let dark = colorScheme == .dark
            ZStack(alignment: .topLeading) {
                OnboardingMapMeadow(palette: NatureFogPalette(dark: dark, highContrast: contrast == .increased),
                                    corridor: layout.corridor, path: layout.path)
                    .equatable()
                OnboardingMapGround(layout: layout, furthest: revealed, dark: dark)
                    .equatable()
                props(layout)
                sprout(layout)
                OnboardingMapMistLayer(level: mistLevel, rolls: !reduceMotion, furthest: revealed, layout: layout, dark: dark)
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            .onChange(of: OnboardingMapTarget(state)) { _, target in follow(target, layout: layout) }
        }
        .clipped()
        .task(id: hop) { await land() }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    /// One prop behind every finished stone, the flowers in Sprout's body colour; a new one fades in.
    private func props(_ layout: OnboardingMapLayout) -> some View {
        let body = WorldCompanionLook(appearance: state.appearance, state: .thriving, asleep: false).body
        let shown = layout.props(furthest: revealed, passcodeSet: state.passcodeSet, syncsToICloud: state.syncsToICloud)
        return ForEach(shown) { prop in
            WorldSpriteView(sprite: OnboardingMapArt.sprite(prop.kind, body: body), scale: OnboardingMapLayout.art)
                .offset(x: prop.frame.minX, y: prop.frame.minY)
                .transition(.opacity)
        }
    }

    /// Sprout on its stone, or along its hop: the hop clock ticks only until the hop has landed, then stops. With
    /// Reduce Motion each stone's Sprout is its own view, so a change of stone cross-fades.
    private func sprout(_ layout: OnboardingMapLayout) -> some View {
        let look = WorldCompanionLook(appearance: state.appearance, state: .thriving, asleep: false)
        let flight = reduceMotion ? nil : hop
        let until = flight.map { Date(timeIntervalSinceReferenceDate: $0.end) } ?? .distantPast
        return TimelineView(WorldHopSchedule(until: until)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let live = flight.flatMap { now < $0.end ? $0 : nil }
            OnboardingMapSprout(look: look, feet: live?.feet(at: now) ?? layout.sproutFeet(on: standing),
                                pose: live?.pose(at: now) ?? .rest)
        }
        .id(reduceMotion ? standing : -1)
        .transition(.opacity)
    }

    /// Follows a change of step: a hop to the new stone, from mid-air if one is under way (the mist and the props
    /// wait for the landing); with Reduce Motion, one cross-fade to the new state.
    private func follow(_ target: OnboardingMapTarget, layout: OnboardingMapLayout) {
        wanted = target.furthest
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: Self.fadeSeconds)) {
                hop = nil
                standing = target.stone
                reveal(target.furthest)
            }
            return
        }
        let now = Date.now.timeIntervalSinceReferenceDate
        let flight = hop.flatMap { $0.isFlying(at: now) ? $0 : nil }
        guard target.stone != standing else {
            if flight == nil { roll(to: target.furthest) }
            return
        }
        hop = OnboardingMapHop(from: flight?.feet(at: now) ?? layout.sproutFeet(on: standing), to: layout.sproutFeet(on: target.stone),
                               begin: now, stones: abs(target.stone - standing), startLift: flight?.pose(at: now).lift ?? 0)
        standing = target.stone
    }

    /// Waits for the hop in the air to land, then shows what it reached. A newer hop cancels the wait and starts
    /// its own.
    private func land() async {
        guard let hop, !reduceMotion else { return }
        let wait = hop.begin + hop.airtime - Date.now.timeIntervalSinceReferenceDate
        do {
            try await Task.sleep(for: .seconds(max(0, wait)))
        } catch {
            return
        }
        roll(to: wanted)
    }

    /// Rolls the mist to `furthest`, a stone at a time, and shows the trail and props up to it.
    private func roll(to furthest: Int) {
        guard furthest != revealed else { return }
        let stones = Double(min(abs(furthest - revealed), 3))
        withAnimation(reduceMotion ? nil : .easeOut(duration: Self.rollSeconds * stones)) { reveal(furthest) }
    }

    /// Shows the walk as far as `furthest`.
    private func reveal(_ furthest: Int) {
        revealed = furthest
        mistLevel = Double(furthest)
    }
}

/// Where a state asks Sprout to stand and how far the walk shows, held to the stones.
nonisolated struct OnboardingMapTarget: Equatable, Sendable {
    /// The stone Sprout stands on.
    let stone: Int
    /// The furthest stone reached: never behind ``stone``.
    let furthest: Int

    /// The target `state` asks for.
    init(_ state: OnboardingMapState) {
        stone = OnboardingMapLayout.stone(for: state.step)
        furthest = max(OnboardingMapLayout.stone(for: state.furthest), stone)
    }
}

/// Sprout as the map draws it (``WorldCompanionSprite``: its breath, its ground shadow), thriving, at the map's art
/// pixel, its feet on `feet` and its body in a hop's `pose`.
struct OnboardingMapSprout: View {
    /// Sprout's look.
    let look: WorldCompanionLook
    /// Where the bottom edge of the sprite's lowest row stands, on its centre line.
    let feet: CGPoint
    /// Its body's pose in a hop; rest when standing.
    let pose: WorldHopPose

    var body: some View {
        let scale = OnboardingMapLayout.art
        var sprite = WorldCompanionSprite(state: .thriving, look: look, pixelScale: scale)
        sprite.hop = pose
        return sprite.position(x: feet.x, y: feet.y - (WorldCompanionSprite.size(scale: scale).height + scale) / 2)
    }
}

/// The trail Sprout has walked and the eight stones, on the meadow: cream where reached, grey ahead. Redrawn only
/// when the walk moves on, so it is `Equatable` and the scene marks it `.equatable()`.
struct OnboardingMapGround: View, Equatable {
    /// Where the stones and the trail go.
    let layout: OnboardingMapLayout
    /// The furthest stone reached.
    let furthest: Int
    /// Night colours.
    let dark: Bool

    var body: some View {
        Canvas { context, _ in
            var dots = Path()
            for dot in layout.trailDots(furthest: furthest) { dots.addRect(dot) }
            context.fill(dots, with: .color(dark ? WorldPalette.nightTrail : WorldPalette.trail), style: FillStyle(antialiased: false))
            for index in 0..<OnboardingMapLayout.stoneCount {
                let stone = index <= furthest ? OnboardingMapArt.reachedStone(dark: dark) : OnboardingMapArt.waitingStone(dark: dark)
                OnboardingMapPainter.draw(stone, at: layout.stoneFrame(index).origin, in: &context)
            }
        }
    }
}

/// The morning mist (``OnboardingMapMist``) and, over it, the stones still ahead. Animatable on its level, so one
/// animation rolls the mist back round a newly reached stone, or with Reduce Motion (`rolls` off) fades it where
/// it lifts. It redraws only while that animation runs.
struct OnboardingMapMistLayer: View, Animatable {
    /// The furthest stone reached, between two stones while the mist moves.
    var level: Double
    /// Whether the mist rolls back (else it fades).
    let rolls: Bool
    /// The furthest stone reached: the stones after it show through the mist.
    let furthest: Int
    /// Where the stones are.
    let layout: OnboardingMapLayout
    /// Night colours.
    let dark: Bool

    /// The level, so an animation moves the mist.
    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    var body: some View {
        Canvas { context, size in
            drawMist(in: &context, size: size)
            let stone = OnboardingMapArt.mistedStone(dark: dark)
            for index in 0..<OnboardingMapLayout.stoneCount where index > furthest {
                OnboardingMapPainter.draw(stone, at: layout.stoneFrame(index).origin, in: &context)
            }
        }
    }

    /// The mist's cells as four fills: each tone, at full strength and on its way out.
    private func drawMist(in context: inout GraphicsContext, size: CGSize) {
        let art = OnboardingMapLayout.art
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return }
        let runs = layout.mist.runs(columns: Int((size.width / art).rounded(.up)), rows: Int((size.height / art).rounded(.up)),
                                    level: level, rolls: rolls)
        guard !runs.isEmpty else { return }
        var paths = [Path](repeating: Path(), count: 4)
        for run in runs {
            let slot = (run.tone == 0 ? 0 : 1) + (run.leaving ? 2 : 0)
            paths[slot].addRect(CGRect(x: CGFloat(run.cell.i) * art, y: CGFloat(run.cell.j) * art,
                                       width: CGFloat(run.length) * art, height: art))
        }
        let look = OnboardingMapArt.mist(dark: dark), leaving = OnboardingMapMist.leavingOpacity(level: level)
        for (slot, path) in paths.enumerated() where !path.isEmpty {
            guard let tone = look.tones.indices.contains(slot % 2) ? look.tones[slot % 2] : nil else { continue }
            let strength = look.opacity * (slot >= 2 ? leaving : 1)
            context.fill(path, with: .color(WorldPalette.rgb(tone).opacity(strength)), style: FillStyle(antialiased: false))
        }
    }
}

/// Draws the map's sprites into a canvas, one art pixel a key, hard-edged.
nonisolated enum OnboardingMapPainter {
    /// Draws `sprite` with its top-left corner at `origin`, one path a colour.
    static func draw(_ sprite: WorldSprite, at origin: CGPoint, in context: inout GraphicsContext) {
        let art = OnboardingMapLayout.art
        var paths: [Character: Path] = [:]
        for (y, row) in sprite.rows.enumerated() {
            for (x, key) in row.enumerated() where sprite.palette[key] != nil {
                paths[key, default: Path()].addRect(CGRect(x: origin.x + CGFloat(x) * art, y: origin.y + CGFloat(y) * art,
                                                           width: art, height: art))
            }
        }
        for (key, path) in paths {
            guard let colour = sprite.palette[key] else { continue }
            context.fill(path, with: .color(WorldPalette.rgb(colour)), style: FillStyle(antialiased: false))
        }
    }
}

/// Home's first-day meadow behind the walk: the nature fog's own hex grass, round trees, pines, rocks, long grass
/// and flowers, at Home's zoom and full detail, grown by ``NatureFogGrower`` and painted by ``NatureFogDrawer`` as
/// the map paints them. It grows from a fixed made-up patch of the fog's grid (``OnboardingMeadowPicture/origin``),
/// so it is the same picture on every launch and shows no real place. Trees and rocks are left out of the walk's
/// `corridor`, and long grass and wildflowers off the `path` the stones and the trail lie on; the rest grows as it
/// does on Home.
///
/// Still (nothing sways), and laid out once for a width, a height step and an appearance (``OnboardingMeadowStore``),
/// so a redraw as the frame grows only paints. `Equatable`, and the scene marks it `.equatable()`: a hop or the
/// mist never redraws it.
struct OnboardingMapMeadow: View, Equatable {
    /// The fog's colours for the appearance.
    let palette: NatureFogPalette
    /// The rows kept free of trees and rocks.
    let corridor: ClosedRange<CGFloat>
    /// The rows kept free of long grass and wildflowers.
    let path: ClosedRange<CGFloat>
    /// The last layout, kept between redraws.
    @State private var store = OnboardingMeadowStore()

    /// Alike when the colours and the kept-free rows are: the store only remembers the last layout.
    static func == (lhs: OnboardingMapMeadow, rhs: OnboardingMapMeadow) -> Bool {
        lhs.palette == rhs.palette && lhs.corridor == rhs.corridor && lhs.path == rhs.path
    }

    var body: some View {
        Canvas(opaque: true) { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(cgColor: palette.color(.grassA))))
            store.picture(size: size, palette: palette, corridor: corridor, path: path)?.paint(&context)
        }
    }
}

/// Remembers the meadow's last layout, so only a new width, height step, appearance or kept-free rows lay it out again.
final class OnboardingMeadowStore {
    /// What the kept picture was laid out for.
    private var key: OnboardingMeadowPicture.Key?
    /// The kept picture.
    private var picture: OnboardingMeadowPicture?

    /// The meadow for a canvas of `size`; nil when the size can't be drawn.
    func picture(size: CGSize, palette: NatureFogPalette, corridor: ClosedRange<CGFloat>,
                 path: ClosedRange<CGFloat>) -> OnboardingMeadowPicture? {
        guard let wanted = OnboardingMeadowPicture.Key(size: size, palette: palette, corridor: corridor, path: path) else { return nil }
        if wanted != key {
            key = wanted
            picture = OnboardingMeadowPicture(wanted)
        }
        return picture
    }
}

/// One laid-out meadow: the fog's layout over the view, with the atlas its pieces are drawn from.
nonisolated struct OnboardingMeadowPicture {
    /// What one layout is for.
    struct Key: Equatable {
        /// The view's width, in whole points.
        let width: Int
        /// The height laid out: the view's, up to the next ``heightStep``.
        let height: Int
        /// The fog's colours.
        let palette: NatureFogPalette
        /// The rows no tree or rock reaches into.
        let corridor: ClosedRange<CGFloat>
        /// The rows no long grass or wildflowers are centred on.
        let path: ClosedRange<CGFloat>

        /// The key for a canvas of `size`; nil when the size isn't finite or is empty.
        init?(size: CGSize, palette: NatureFogPalette, corridor: ClosedRange<CGFloat>, path: ClosedRange<CGFloat>) {
            guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1, size.width < 4_000,
                  size.height < 8_000 else { return nil }
            width = Int(size.width.rounded(.up))
            height = Int((size.height / CGFloat(OnboardingMeadowPicture.heightStep)).rounded(.up)) * OnboardingMeadowPicture.heightStep
            self.palette = palette
            self.corridor = corridor
            self.path = path
        }
    }

    /// Where the view's top-left corner sits on the fog's grid, in the grid's points: a made-up spot, chosen for a
    /// meadow with a few trees along its top. Changing it changes the picture.
    static let origin = CGPoint(x: 38_400, y: 23_600)
    /// The height is laid out in steps of this many points: one layout serves the map at its normal height and
    /// grown to fill any phone's screen, so the growing frame only repaints.
    static let heightStep = 1_024
    /// Home's own zoom, at full detail.
    static let scale = NatureFogScale(radius: NatureFogScale.todayRadius, reduced: false)

    /// The ground and the pieces over the view, as the fog lays them out.
    let layout: NatureFogLayout
    /// The pre-drawn pieces the layout places.
    let atlas: NatureFogAtlas
    /// The colours it is painted in.
    let palette: NatureFogPalette

    /// Grows the meadow for `key`, leaving out the trees and rocks whose pictures reach into the corridor and the
    /// long grass and wildflowers centred on the path.
    init(_ key: Key) {
        let atlas = NatureFogAtlas(palette: key.palette)
        let area = CGRect(origin: Self.origin, size: CGSize(width: key.width, height: key.height))
        var layout = NatureFogGrower(scale: Self.scale, clearing: NatureFogClearing(), atlas: atlas).layout(in: area)
        layout.pieces.removeAll { piece in
            let frame = piece.frame.offsetBy(dx: -Self.origin.x, dy: -Self.origin.y)
            guard Self.standsTall(piece.sprite) else { return key.path.contains(frame.midY) }
            return frame.maxY > key.corridor.lowerBound && frame.minY < key.corridor.upperBound
        }
        self.layout = layout
        self.atlas = atlas
        palette = key.palette
    }

    /// Whether `sprite` is a tree, a rock or anything else that stands up from the ground (not grass or flowers).
    static func standsTall(_ sprite: NatureSprite) -> Bool {
        switch sprite {
        case .grass, .flowers: false
        default: true
        }
    }

    /// Paints the ground, then the pieces, as the map's fog paints them.
    func paint(_ context: inout GraphicsContext) {
        context.withCGContext { cgContext in
            NatureFogDrawer.drawGround(layout, scale: Self.scale, palette: palette, in: cgContext, origin: Self.origin)
            NatureFogDrawer.drawPieces(layout, atlas: atlas, in: cgContext, origin: Self.origin)
        }
    }
}
