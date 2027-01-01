import SwiftUI

/// The map with what stands on it (pick E): + and − on the left edge, a plate under the clock, and the scale bar or
/// another plate at the bottom. Everything keeps its place at every text size, only the plates grow, and nothing scrolls
/// or drags: the map follows the person, and the Crown and the two buttons zoom (pick F). Sideways swipes pass through.
struct WatchMapPage<Top: View, Bottom: View, Right: View>: View {
    @Binding var zoom: WatchMapZoom
    /// The workout under way; nil on the first screen.
    let run: GuidedWorkoutRunState?
    /// Whether this is the page turned to, and whether something is opened over it.
    let isInFront: Bool
    let isCovered: Bool
    @ViewBuilder var top: Top
    @ViewBuilder var bottom: Bottom
    @ViewBuilder var right: Right
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.isLuminanceReduced) private var isWristDown
    @Environment(WatchConnection.self) private var connection
    @State private var saysNoStreets = false
    /// The last loss of the streets this page told of.
    @State private var lossSaid = 0
    /// This page, to the keeper.
    @State private var page = UUID()
    /// How tall the plates under the clock and along the bottom are.
    @State private var topPlate = 0.0
    @State private var plate = 0.0
    /// The credits that stood their time on this map: the forest's, and the topographic map's.
    @State private var creditsSeen: Set<String> = []
    /// The topographic map's pictures (step 10c); nothing in it without a cut from the iPhone.
    @State private var topo = WatchTopoBook()
    /// The change between the forest's map and the topographic one that is playing (build step 9).
    @State private var change: WatchTopoChange?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { room in
            let safe = room.safeAreaInsets
            ZStack {
                let across = room.size.width + safe.leading + safe.trailing
                WatchMapGround(zoom: zoom, run: run, isConnected: connection.isConnected, credit: credit(across: across), topo: topo,
                               showsTopo: showsTopo, change: change,
                               controls: WatchMapControls(top: safe.top, topPlate: topPlate, bottomPlate: plate, left: hasMountain ? 3 : 2,
                                                          right: run == nil ? 0 : 2))
                WatchMapTopCredit(isShown: showsCredit, words: creditWords, top: safe.top)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: showsCredit)
                WatchMapSpoken(isWorkout: run != nil)
                controls(across: across)
            }
        }
        .modifier(WatchMapCrown(zoom: $zoom, isOn: isInFront && !isCovered))
        .onChange(of: readsLocation, initial: true) {
            keeper.showMap($1, on: page)
        }
        // A quick swipe away and back can end without a change to tell above, after `onDisappear` said the map had gone.
        .onAppear { keeper.showMap(readsLocation, on: page) }
        .onDisappear { keeper.showMap(false, on: page) }
        .task(id: isInFront && !connection.isConnected && !showsTopo) { await sayNoStreets() }
        .task(id: showsCredit ? creditWords : nil) { await countCredit() }
        .onChange(of: revealsTopo, initial: true) { if $1 { revealTopo() } }
        .onChange(of: showsTopo) { fadeTopo(isComing: $1) }
        .task(id: change) { await endChange() }
    }

    /// Whether the topographic map stands in for the streets and the forest (picks O and Q).
    private var showsTopo: Bool {
        WatchTopoRules.stands(isReady: topo.isReady, isWorkout: run != nil, keeper.topo.choice)
    }

    /// Whether it is to reveal itself now: the first time in a workout, while the map is in sight.
    private var revealsTopo: Bool {
        WatchTopoRules.reveals(isReady: topo.isReady, isWorkout: run != nil, isInSight: readsLocation, keeper.topo.choice)
    }

    /// Whether the mountain button stands under + and −.
    private var hasMountain: Bool { WatchTopoRules.hasButton(isHere: topo.isHere, isWorkout: run != nil) }

    /// The forest ripples open, or with Reduce Motion on fades, and the map stays until the workout ends.
    private func revealTopo() {
        change = WatchTopoChange(kind: reduceMotion ? .calm : .ripple, isComing: true, start: .now)
        keeper.topo.reveal()
    }

    /// The map in sight became the other one: a quick fade, unless a change that way is playing already (the reveal).
    private func fadeTopo(isComing: Bool) {
        if change?.isComing != isComing { change = WatchTopoChange(kind: .fade, isComing: isComing, start: .now) }
    }

    /// The change has played: the map that went is let go.
    private func endChange() async {
        guard let playing = change else { return }
        do { try await Task.sleep(for: .seconds(playing.seconds)) } catch { return }
        if change == playing { change = nil }
    }

    /// A tap on the mountain button: a quick fade, also in the middle of the reveal.
    private func flipTopo() {
        let was = showsTopo
        keeper.topo.flip()
        if showsTopo != was { change = WatchTopoChange(kind: .fade, isComing: !was, start: .now) }
    }

    /// Whose map is drawn: OpenStreetMap's, and on the topographic map who measured the heights.
    private var creditWords: String { (showsTopo ? topo.credit : nil) ?? WatchMapRules.credit }

    /// Whether the credit stands under the name now: the forest and its water are drawn once both are known.
    private var showsCredit: Bool {
        WatchMapRules.showsCredit(drawsPiece: (keeper.mapArea != nil && keeper.position != nil) || showsTopo, isInSight: readsLocation,
                                  wasSeen: creditsSeen.contains(creditWords))
    }

    /// Takes the credit away once it has stood its time in one go.
    private func countCredit() async {
        guard showsCredit else { return }
        let words = creditWords
        do { try await Task.sleep(for: .seconds(WatchMapRules.creditSeconds)) } catch { return }
        creditsSeen.insert(words)
    }

    private var readsLocation: Bool {
        WatchMapRules.readsLocation(isPageInFront: isInFront, isCovered: isCovered, isWristDown: isWristDown)
    }

    /// Apple's "Legal": above the first screen's plate on the right, where nothing else is, or low on the left in a workout.
    private func credit(across: Double) -> WatchMapCredit {
        run == nil ? WatchMapCredit(foot: plate + WatchMapPlaces.bottom, lead: across - WatchMapCredit.room) : WatchMapCredit()
    }

    private func controls(across: Double) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) { top }.frame(maxWidth: .infinity)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { topPlate = $0 }
            Spacer(minLength: 0)
            WatchMapFoot(zoom: zoom, across: across, saysNoStreets: saysNoStreets)
            VStack(spacing: 0) { bottom }.onGeometryChange(for: Double.self) { $0.size.height } action: { plate = $0 }
        }
        .padding(.horizontal, 12)
        .padding(.bottom, WatchMapPlaces.bottom)
        .overlay { WatchMapEdges(zoom: $zoom, mountain: hasMountain ? WatchMapMountain(isOn: !keeper.topo.choice.isOff, flip: flipTopo) : nil) { right } }
        .ignoresSafeArea(.container, edges: [.bottom, .horizontal])
    }

    /// "No street map here. Your line still works." for four seconds, once each time the streets go (pick H). Not over the
    /// topographic map, which needs no connection.
    private func sayNoStreets() async {
        guard isInFront, !showsTopo, WatchMapRules.saysNoStreets(isConnected: connection.isConnected, isWorkout: run != nil,
                                                     losses: connection.losses, said: lossSaid) else {
            saysNoStreets = false
            return
        }
        lossSaid = connection.losses
        saysNoStreets = true
        WatchAnnouncer.say(WatchWords.noStreets)
        do { try await Task.sleep(for: .seconds(WatchMapRules.noStreetsSeconds)) } catch { return }
        saysNoStreets = false
    }
}

extension WatchMapPage where Right == EmptyView {
    /// A map with nothing on its right edge: the first screen's.
    init(zoom: Binding<WatchMapZoom>, run: GuidedWorkoutRunState?, isInFront: Bool, isCovered: Bool,
         @ViewBuilder top: () -> Top, @ViewBuilder bottom: () -> Bottom) {
        self.init(zoom: zoom, run: run, isInFront: isInFront, isCovered: isCovered, top: top, bottom: bottom) { EmptyView() }
    }
}

/// The map as VoiceOver reads it: one element, with where the person is, the way they face and how far they came. A view
/// of its own, so a turn of the wrist draws nothing again.
struct WatchMapSpoken: View {
    let isWorkout: Bool
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.locale) private var locale

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(Text(WatchWords.map))
            .accessibilityValue(Text(said))
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("watch.map")
    }

    private var said: LocalizedStringResource {
        guard keeper.position != nil else { return WatchWords.finding }
        let distance = isWorkout ? keeper.metres.map { OutdoorDistance.text(metres: $0, imperial: keeper.carrier.usesImperial, locale: locale) } : nil
        return WatchWords.youAreHere(facing: WatchCompassPoint(degrees: keeper.heading), distance: distance)
    }
}

/// Where things stand on the map, in points.
enum WatchMapPlaces {
    /// Under the lowest plate: the screen's round corners and the page dots.
    static let bottom = 9.0
    /// A round button as drawn, and the room that answers a finger: more, for a hand that runs.
    static let button = 34.0
    static let reach = CGSize(width: 50, height: 40)
    /// From the screen's edge to a button.
    static let edge = 6.0
}

/// What of the page's controls stands over the map, for the names on the topographic one to keep clear of.
struct WatchMapControls: Hashable {
    /// How much of the top the name and the clock take, in points.
    let top: Double
    /// How tall the plates under the clock and along the bottom are; 0 for none.
    let topPlate: Double
    let bottomPlate: Double
    /// The round buttons on the left edge, + and − and with a topographic map the mountain, and on the right one.
    var left = 2
    let right: Int
}

/// The dark top of the map, and the credit under the name while it stands there (owner's pick B, 2026-12-28; the
/// topographic map's names the source of its heights too, pick 13, 2026-12-29): over the plates and clear of Apple's
/// "Legal", which is always near the bottom. It stops growing at the standard text size, as the scale bar does a little
/// later: the plate under it does not move.
struct WatchMapTopCredit: View {
    let isShown: Bool
    /// "© OpenStreetMap", or "© OpenStreetMap · USGS".
    let words: String
    /// How much of the top the name and the clock take, in points.
    let top: Double

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            WatchMapShade(isDeep: false).opacity(isShown ? 0 : 1)
            WatchMapShade(isDeep: true).opacity(isShown ? 1 : 0)
            if isShown {
                Text(verbatim: words)
                    .font(.custom(BodyFace.medium, size: 9.5, relativeTo: .caption2))
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .foregroundStyle(WatchLook.ink)
                    .lineLimit(1)
                    // Two sources of heights are too long for the smallest watch.
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .offset(y: top - 13)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("watch.map.credit")
                    .transition(.opacity)
            }
        }
    }
}

/// The dark top the name and the clock stand on.
struct WatchMapShade: View {
    /// Whether it is as dark under the name too, for the credit there to be read.
    let isDeep: Bool

    var body: some View {
        GeometryReader { room in
            let top = room.safeAreaInsets.top, height = top + (isDeep ? 14 : 6)
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: isDeep ? top / height : 0.55), .init(color: .clear, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: height)
                .ignoresSafeArea()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The scale bar, or a line in its place: "No street map here…", or that Fernlet is still finding the person.
struct WatchMapFoot: View {
    let zoom: WatchMapZoom
    /// How wide the screen is, in points.
    let across: Double
    let saysNoStreets: Bool
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.isLuminanceReduced) private var isWristDown
    @Environment(\.locale) private var locale

    var body: some View {
        if saysNoStreets {
            WatchPlate { Text(WatchWords.noStreets).multilineTextAlignment(.center) }
        } else if let here = keeper.position {
            let camera = WatchMapCamera(centre: here, zoom: zoom, width: across, height: across)
            if let bar = WatchScaleBar(pointsPerMetre: camera.pointsPerMetre(at: here.latitude), imperial: keeper.carrier.usesImperial) {
                WatchScaleBarView(bar: bar, text: bar.text(locale: locale)).padding(.bottom, 5).accessibilityHidden(true)
                    // Too bright for the always-on screen.
                    .opacity(isWristDown ? 0 : 1)
            }
        } else {
            WatchPlate { Text(WatchWords.finding) }.padding(.bottom, 4)
        }
    }
}

/// "200 m" over a bar as long as that is on the map.
struct WatchScaleBarView: View {
    let bar: WatchScaleBar
    let text: String

    var body: some View {
        VStack(spacing: 1) {
            Text(verbatim: text).font(.custom(BodyFace.bold, size: 12, relativeTo: .caption2)).lineLimit(1).fixedSize()
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
            WatchScaleBarShape().stroke(WatchMapLook.barInk, lineWidth: 2).frame(width: bar.points, height: 4)
        }
        .foregroundStyle(WatchMapLook.barInk)
        .padding(.horizontal, 5)
        .padding(.top, 1)
        .padding(.bottom, 3)
        .background(WatchMapLook.bar, in: .rect(cornerRadius: 5))
    }
}

/// A line with its two ends turned up.
struct WatchScaleBarShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 1, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + 1, y: rect.maxY - 1))
        path.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY - 1))
        path.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.minY))
        return path
    }
}

/// The buttons on the two edges, in the middle of the screen's height. They keep their size and place at every text size.
struct WatchMapEdges<Right: View>: View {
    @Binding var zoom: WatchMapZoom
    /// The topographic map's switch, under + and − (pick Q); nil where there is no such map.
    var mountain: WatchMapMountain?
    @ViewBuilder var right: Right
    @Environment(\.isLuminanceReduced) private var isWristDown

    var body: some View {
        GeometryReader { room in
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    WatchMapButton(symbol: "plus", name: WatchWords.zoomIn, isOff: zoom.closer == nil) { zoom = zoom.closer ?? zoom }
                        .accessibilityIdentifier("watch.map.zoomIn")
                    WatchMapButton(symbol: "minus", name: WatchWords.zoomOut, isOff: zoom.farther == nil) { zoom = zoom.farther ?? zoom }
                        .accessibilityIdentifier("watch.map.zoomOut")
                    if let mountain { WatchMapMountainButton(mountain: mountain) }
                }
                Spacer(minLength: 0)
                VStack(spacing: 0) { right }
            }
            .frame(width: room.size.width, height: room.size.height)
            // The middle of the whole screen, where Sprout is, not of what the clock leaves.
            .offset(y: (room.safeAreaInsets.bottom - room.safeAreaInsets.top) / 2)
        }
        .opacity(isWristDown ? 0 : 1)
    }
}

/// The topographic map's switch: whether it is on, and what a tap does.
struct WatchMapMountain {
    let isOn: Bool
    let flip: () -> Void
}

/// The mountain button (pick Q): lit gold while the topographic map is on, one tap to switch. VoiceOver reads it as a
/// switch, "Topographic map", on or off, in the system's own words.
struct WatchMapMountainButton: View {
    let mountain: WatchMapMountain

    var body: some View {
        WatchMapButton(symbol: "mountain.2.fill", name: WatchWords.topoMap, isLit: mountain.isOn, action: mountain.flip)
            .accessibilityRepresentation {
                Toggle(isOn: Binding(get: { mountain.isOn }, set: { if $0 != mountain.isOn { mountain.flip() } })) { Text(WatchWords.topoMap) }
                    .accessibilityIdentifier("watch.map.topo")
            }
    }
}

/// One round button on the map's edge.
struct WatchMapButton: View {
    let symbol: String
    let name: LocalizedStringResource
    var isLit = false
    var isOff = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(isLit ? WatchLook.gold : WatchLook.ink.opacity(isOff ? 0.4 : 1))
                .frame(width: WatchMapPlaces.button, height: WatchMapPlaces.button)
                .background(isLit ? WatchLook.goldFill.opacity(0.93) : WatchMapLook.plate, in: .circle)
                .overlay { Circle().strokeBorder(isLit ? WatchLook.gold : WatchLook.cardLine, lineWidth: 1.5) }
                .padding(.horizontal, WatchMapPlaces.edge)
                .frame(minWidth: WatchMapPlaces.reach.width, minHeight: WatchMapPlaces.reach.height)
                .contentShape(.rect)
        }
        .buttonStyle(WatchMapButtonStyle())
        .disabled(isOff)
        .accessibilityLabel(Text(name))
    }
}

/// A map button's press. The system's own style would wash a button out that has nothing to do; here only its sign pales.
struct WatchMapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// Words on a plate, all of them: in the person's text size while they stay within `height`, and smaller only when they
/// don't, as ``WatchPage`` does it, so the plates never reach Sprout or the buttons and never cut a name short.
struct WatchFittedText: View {
    let text: Text
    /// The most they may take, in points.
    let height: Double
    var alignment = TextAlignment.center
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ViewThatFits(in: .vertical) {
            ForEach(DynamicTypeSize.allCases.reversed().filter { $0 <= size }, id: \.self) { size in
                text.lineLimit(nil).minimumScaleFactor(1).fixedSize(horizontal: false, vertical: true).dynamicTypeSize(size)
                    .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
            }
            // The longest names, smaller than any text size makes them.
            text.lineLimit(nil).minimumScaleFactor(0.6).dynamicTypeSize(.xSmall)
                .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .center)
        }
        .font(WatchLook.lineBold)
        .multilineTextAlignment(alignment)
        .frame(maxHeight: height)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// A dark plate on the map with a line or two in it, gold for what matters.
struct WatchPlate<Content: View>: View {
    var isGold = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(WatchLook.tag)
            .foregroundStyle(isGold ? WatchLook.gold : WatchLook.ink)
            .lineLimit(3)
            .minimumScaleFactor(0.7)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .padding(.horizontal, 9)
            .padding(.vertical, 2)
            .background(WatchMapLook.plate, in: .rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(isGold ? WatchLook.gold : WatchLook.cardLine, lineWidth: 1.5) }
    }
}

/// A plate that opens something.
struct WatchPlateStyle: ButtonStyle {
    var isGold = false

    func makeBody(configuration: Configuration) -> some View {
        WatchPlate(isGold: isGold) { configuration.label.padding(.vertical, isGold ? 0 : 5).frame(maxWidth: .infinity) }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.rect.inset(by: -4))
    }
}

/// Zooms the map with the Crown, a click for each of the three steps. On only while the map is in front, so the page's
/// swipe and the number dials keep the Crown otherwise.
struct WatchMapCrown: ViewModifier {
    @Binding var zoom: WatchMapZoom
    let isOn: Bool
    @State private var turned = 0.0
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable(isOn)
            .focused($isFocused)
            .digitalCrownRotation($turned, from: 0, through: Double(WatchMapZoom.allCases.count - 1), by: 1, sensitivity: .low,
                                  isContinuous: false, isHapticFeedbackEnabled: true)
            .digitalCrownAccessory(.hidden)
            .onChange(of: turned) { if WatchMapZoom(crown: turned) != zoom { zoom = WatchMapZoom(crown: turned) } }
            .onChange(of: zoom, initial: true) { if WatchMapZoom(crown: turned) != zoom { turned = zoom.crown } }
            .onChange(of: isOn, initial: true) { isFocused = isOn }
    }
}
