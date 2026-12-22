import SwiftUI

/// The first page (watch plan step 10b, picks K and L): the map with today's workout along its bottom, or today's page as
/// built when there is no map to show. Step 11 puts its own page one swipe to the side of either.
struct WatchFirstPage: View {
    /// Whether a page is open over this one, so location isn't read for a map nobody sees.
    let isCovered: Bool
    /// Opens "Going outside?", for a plan the iPhone would ask about (watch plan step 10).
    let askGoingOutside: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        if WatchMapRules.hasMap(keeper.locationAccess) {
            WatchHomeMap(isCovered: isCovered, start: start)
        } else {
            WatchHomeView(start: start)
        }
    }

    private func start() {
        if keeper.asksGoingOutside { askGoingOutside() } else if !keeper.start() { return }
    }
}

/// Today's workout, ready to start, or what to do to get one. The first page without a map.
struct WatchHomeView: View {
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
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.home.start")
            case .none: WatchNoWorkoutLines()
            case .nothing: EmptyView()
            }
        } buttons: {
            if plates.isNearlyFull { WatchHomeWords.nothingDeleted.watchLine() }
        }
        .modifier(WatchTitle(title: Text("Fernlet"), color: plates.isNearlyFull ? WatchLook.gold : WatchLook.moss))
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
        Text("Approve today’s workout on your iPhone, and it shows up here.", comment: "Apple Watch, first page: under 'No workout ready'.").watchLine()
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
    let isCovered: Bool
    let start: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoom = WatchMapZoom.near
    @State private var explained: WatchPlateNote?

    var body: some View {
        let plates = WatchHomePlates(keeper.carrier, arrival: keeper.arrival)
        WatchMapPage(zoom: $zoom, run: nil, isInFront: true, isCovered: isCovered || explained != nil) {
            if plates.isNearlyFull {
                Button { explained = .waiting } label: { WatchFittedText(text: WatchHomeWords.reconnect, height: 29) }
                    .buttonStyle(WatchPlateStyle(isGold: true))
                    .accessibilityIdentifier("watch.home.waiting")
            }
        } bottom: {
            bottom(plates)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: plates)
        .modifier(WatchTitle(title: Text("Fernlet"), color: plates.isNearlyFull ? WatchLook.gold : WatchLook.moss))
        .sheet(item: $explained) { WatchPlateNoteView(note: $0) }
    }

    @ViewBuilder private func bottom(_ plates: WatchHomePlates) -> some View {
        switch plates.bottom {
        case .start(let title, let canStart, let place):
            Button(action: start) { WatchStartPlate(title: title, place: place, canStart: canStart) }
                .buttonStyle(.plain)
                .disabled(!canStart)
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.home.start")
                .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
                // Arriving somewhere brings a new plate up from the bottom, with no tap on the wrist (pick P).
                .id(place)
        case .none:
            Button { explained = .noWorkout } label: { WatchFittedText(text: WatchHomeWords.noWorkout, height: 41) }
                .buttonStyle(WatchPlateStyle())
                .accessibilityIdentifier("watch.home.noWorkout")
        case .nothing: EmptyView()
        }
    }
}

/// What a tap on one of the first page's plates tells.
enum WatchPlateNote: Int, Identifiable {
    case noWorkout, waiting
    var id: Int { rawValue }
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
