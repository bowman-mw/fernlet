import SwiftUI

/// The pages outside a workout, side by side (watch plan step 11, pick G): the first page, and Today one swipe to the right.
struct WatchHomePages: View {
    @Binding var route: WatchHomeRoute
    /// Where the pages begin: under the name and the clock.
    @State private var top: CGFloat = 0
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        TabView(selection: $route.side) {
            WatchFirstPage(route: $route).modifier(WatchTopLine(top: top)).tag(WatchHomeSide.first)
            WatchTodayPage { route.open($0) }.modifier(WatchTopLine(top: top)).tag(WatchHomeSide.today)
        }
        .tabViewStyle(.page)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { top = $0 }
        .modifier(WatchTitle(title: isToday ? Text("Today") : Text("Fernlet"), color: isToday || !isNearlyFull ? WatchLook.moss : WatchLook.gold))
        .sheet(item: $route.note) { WatchPlateNoteView(note: $0) }
    }

    private var isToday: Bool { route.side == .today }
    private var isNearlyFull: Bool { WatchHomePlates(keeper.carrier, arrival: nil).isNearlyFull }
}

/// The first page (watch plan step 10b, picks K and L): the map with today's workout along its bottom, or today's workout as
/// built when there is no map to show.
struct WatchFirstPage: View {
    @Binding var route: WatchHomeRoute
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        if WatchMapRules.hasMap(keeper.locationAccess) {
            WatchHomeMap(route: $route, start: start)
        } else {
            WatchHomeView(isInFront: route.isFirstInFront, start: start)
        }
    }

    /// Starts the plan, or opens "Going outside?" for one the iPhone would ask about (watch plan step 10).
    private func start() {
        if keeper.asksGoingOutside { route.path = [.outdoor(.question)] } else if !keeper.start() { return }
    }
}

/// Today's workout, ready to start, or what to do to get one. The first page without a map.
struct WatchHomeView: View {
    /// Whether it is the page turned to, so a double pinch starts the workout from here alone.
    let isInFront: Bool
    let start: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        let plates = WatchHomePlates(keeper.carrier, arrival: nil)
        WatchPage {
            if plates.isNearlyFull { WatchWaitingLines(plates: plates) }
            switch plates.bottom {
            case .start(let title, let canStart, _):
                Button(action: start) {
                    WatchRow(name: title, end: Text("Start"), isOn: canStart)
                }
                .buttonStyle(.plain)
                .disabled(!canStart)
                .handGestureShortcut(.primaryAction, isEnabled: isInFront)
                .accessibilityIdentifier("watch.home.start")
            case .none: WatchNoWorkoutLines()
            case .nothing: EmptyView()
            }
        } buttons: {
            if plates.isNearlyFull { WatchHomeWords.nothingDeleted.watchLine() }
        }
    }
}

/// The first page's lines, said on the page or on the map's plates.
enum WatchHomeWords {
    static var noWorkout: Text { Text("No workout ready", comment: "Apple Watch, first page: there is no workout to start.") }
    static var reconnect: Text {
        Text("Reconnect your iPhone soon", comment: "Apple Watch, first page: finished workouts are waiting for the iPhone and space is running short.")
    }
    static var nothingDeleted: Text {
        Text("Nothing is deleted", comment: "Apple Watch: under 'Reconnect your iPhone soon'. The waiting workouts stay on the watch.")
    }

    /// The word over the workout on arriving (pick P).
    static func place(_ place: WatchContext.Arrival.Place) -> Text {
        switch place {
        case .gym:
            Text(LocalizedStringResource("worldQuickStart.arrival.heading.gym", defaultValue: "At the gym",
                                         comment: "World Home quick-start card heading at a gym the person just arrived at; no place name (Spanish: En el gimnasio)"))
        case .home:
            Text("At home", comment: "Apple Watch, first page: over the workout offered on arriving at a home with a workout space. Never the home's name.")
        }
    }
}

/// "No workout ready", and how to get one.
struct WatchNoWorkoutLines: View {
    var body: some View {
        WatchHomeWords.noWorkout.watchHeading()
        Text("On your iPhone, tap Save for later on today’s workout, and it shows up here.", comment: "Apple Watch, first page: under 'No workout ready'. 'Save for later' is the iPhone button's own label.").watchLine()
    }
}

/// "Reconnect your iPhone soon", how many workouts wait, and how many more fit.
struct WatchWaitingLines: View {
    let plates: WatchHomePlates

    var body: some View {
        WatchHomeWords.reconnect.watchHeading()
        Text("\(plates.waiting) workouts are waiting on this watch.", comment: "Apple Watch, first page: finished workouts the iPhone has not taken in yet.").watchLine()
        if plates.room > 0 {
            Text("There’s room for \(plates.room) more.", comment: "Apple Watch, first page: how many more finished workouts the watch can hold.").watchLine()
        }
    }
}

/// The map as the first page (pick K): + and − on the left edge, the scale bar, and the workout along the bottom.
struct WatchHomeMap: View {
    @Binding var route: WatchHomeRoute
    let start: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoom = WatchMapZoom.near

    var body: some View {
        let plates = WatchHomePlates(keeper.carrier, arrival: keeper.arrival)
        WatchMapPage(zoom: $zoom, run: nil, isInFront: route.side == .first, isCovered: route.isCovered) {
            if plates.isNearlyFull {
                Button { route.note = .waiting } label: { WatchFittedText(text: WatchHomeWords.reconnect, height: 29) }
                    .buttonStyle(WatchPlateStyle(isGold: true))
                    .accessibilityIdentifier("watch.home.waiting")
            }
        } bottom: {
            bottom(plates)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: plates)
    }

    @ViewBuilder private func bottom(_ plates: WatchHomePlates) -> some View {
        switch plates.bottom {
        case .start(let title, let canStart, let place):
            Button(action: start) { WatchStartPlate(title: title, place: place, canStart: canStart) }
                .buttonStyle(.plain)
                .disabled(!canStart)
                .handGestureShortcut(.primaryAction, isEnabled: route.isFirstInFront)
                .accessibilityIdentifier("watch.home.start")
                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                // Arriving somewhere brings a new plate up from the bottom, with no tap on the wrist (pick P).
                .id(place)
        case .none:
            Button { route.note = .noWorkout } label: { WatchFittedText(text: WatchHomeWords.noWorkout, height: 41) }
                .buttonStyle(WatchPlateStyle())
                .accessibilityIdentifier("watch.home.noWorkout")
        case .nothing: EmptyView()
        }
    }
}

/// Today's page's lines, opened from the map's plate.
struct WatchPlateNoteView: View {
    let note: WatchPlateNote
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        NavigationStack {
            WatchPage {
                switch note {
                case .noWorkout: WatchNoWorkoutLines()
                case .waiting: WatchWaitingLines(plates: WatchHomePlates(keeper.carrier, arrival: nil))
                }
            } buttons: {
                if note == .waiting { WatchHomeWords.nothingDeleted.watchLine() }
            }
            .modifier(WatchTitle(title: Text("Fernlet"), color: note == .waiting ? WatchLook.gold : WatchLook.moss, isOpened: true))
        }
    }
}

/// The workout along the bottom of the map: its name, "Start" at the end, and the place over it on arriving. A long name
/// takes two lines, then smaller letters (``WatchFittedText``); "Start" keeps its place.
struct WatchStartPlate: View {
    let title: String
    let place: WatchContext.Arrival.Place?
    let canStart: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                if let place {
                    WatchHomeWords.place(place).font(WatchLook.tag).foregroundStyle(WatchLook.dim).lineLimit(1).minimumScaleFactor(0.7)
                        .dynamicTypeSize(...DynamicTypeSize.large)
                }
                WatchFittedText(text: Text(verbatim: title), height: place == nil ? 41 : 32, alignment: .leading)
                    .foregroundStyle(WatchLook.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text("Start").font(WatchLook.lineBold).foregroundStyle(canStart ? WatchLook.moss : WatchLook.still)
                .lineLimit(1).layoutPriority(1).dynamicTypeSize(...DynamicTypeSize.xLarge)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .frame(minHeight: 34)
        .background(WatchMapLook.plate, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(WatchLook.cardLine, lineWidth: 1.5) }
        .contentShape(.rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
