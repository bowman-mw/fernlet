import SwiftUI

/// A page Start opens before a workout outdoors (watch plan step 10, picks A and B).
enum WatchOutdoorStep: Hashable {
    /// "Going outside?"
    case question
    /// Location is off, or only approximate (`isApproximate`): the workout can still start, without a distance.
    case locationOff(isApproximate: Bool)
}

/// One of the four answers to "Going outside?", in the iPhone's words.
enum WatchOutdoorPick: CaseIterable {
    case run, walk, ride, inside

    /// What the run starts as; nil inside.
    var activity: GuidedOutdoorActivity? {
        switch self {
        case .run: .run
        case .walk: .walk
        case .ride: .ride
        case .inside: nil
        }
    }

    /// The button's word.
    var label: LocalizedStringResource {
        switch self {
        case .inside:
            LocalizedStringResource("guidedOutdoor.pick.inside", defaultValue: "Inside",
                                    comment: "Guided workout start screen, 'Going outside?': not outdoors, so nothing is measured")
        case .run:
            LocalizedStringResource("guidedOutdoor.pick.run", defaultValue: "Run",
                                    comment: "Guided workout start screen, 'Going outside?': a run outdoors")
        case .walk:
            LocalizedStringResource("guidedOutdoor.pick.walk", defaultValue: "Walk",
                                    comment: "Guided workout start screen, 'Going outside?': a walk outdoors")
        case .ride:
            LocalizedStringResource("guidedOutdoor.pick.ride", defaultValue: "Ride",
                                    comment: "Guided workout start screen, 'Going outside?': a bike ride outdoors")
        }
    }
}

/// "Going outside?" after Start, every time and never remembered (pick A): Run, Walk, Ride and Inside, two to a row,
/// nothing picked for the person. Inside starts the workout at once with nothing measured; the first outdoor tap has
/// watchOS ask about location (pick B), and a "no" or approximate location opens the page that says so.
struct WatchOutdoorQuestionView: View {
    let title: String
    /// Opens the next page.
    let open: (WatchOutdoorStep) -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    /// watchOS's question is up.
    @State private var isAsking = false

    var body: some View {
        WatchPage {
            Text(LocalizedStringResource("guidedOutdoor.question", defaultValue: "Going outside?",
                                         comment: "Guided workout start screen: asked over the choice of Run, Walk, Ride or Inside")).watchHeading()
        } buttons: {
            HStack(spacing: 5) { button(.run); button(.walk) }
            HStack(spacing: 5) { button(.ride); button(.inside) }
        }
        .disabled(isAsking)
        .modifier(WatchTitle(title: Text(verbatim: title), isOpened: true))
    }

    private func button(_ pick: WatchOutdoorPick) -> some View {
        Button { Task { await choose(pick) } } label: { Text(pick.label) }
            .buttonStyle(WatchButtonStyle())
            .accessibilityIdentifier("watch.outdoor.\(pick)")
    }

    /// Starts the workout as `pick` says, once location allows it.
    private func choose(_ pick: WatchOutdoorPick) async {
        guard let activity = pick.activity else {
            _ = keeper.start()
            return
        }
        isAsking = true
        let access = await keeper.askLocation()
        isAsking = false
        switch access {
        case .precise: _ = keeper.start(outdoor: activity)
        case .approximate: open(.locationOff(isApproximate: true))
        case .off, .notAsked: open(.locationOff(isApproximate: false))
        }
    }
}

/// Location is off, or only approximate (pick B): said once, with where to turn it on, and the workout starts without
/// a distance. The watch can't open its own Settings. The system's Back returns to the question.
struct WatchLocationOffView: View {
    let title: String
    let isApproximate: Bool
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        // At the largest text sizes the line gives way first (the approved page); at the others the letters get smaller
        // first, so the line stays (in Spanish it gave way at the usual size on both watches).
        WatchPage(yielding: size.isAccessibilitySize ? 1 : 0) {
            heading.watchHeading()
            WatchLocationOffLine()
        } buttons: {
            Button { _ = keeper.start() } label: { Text("Start") }
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.outdoor.startWithout")
        }
        .modifier(WatchTitle(title: Text(verbatim: title), isOpened: true))
    }

    private var heading: Text {
        isApproximate
            ? Text("Precise location is off", comment: "Apple Watch, after 'Going outside?': only approximate location is allowed for Fernlet, so the workout has no distance.")
            : Text("Location is off", comment: "Apple Watch, after 'Going outside?': location is off for Fernlet, so the workout has no distance.")
    }
}

/// Where to turn location on, under the page's heading; the row that gives way first.
struct WatchLocationOffLine: View {
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        if givenWay < 1 {
            Text("Turn it on for Fernlet in Settings on this watch. This workout won’t have a distance.",
                 comment: "Apple Watch, under 'Location is off' or 'Precise location is off': where to turn location on (the watch can't open Settings itself), and that the workout will start without a distance. 'Settings' is the watch's Settings app.")
                .watchLine()
        }
    }
}

/// The line under a cardio part's countdown: its round, and outdoors the distance so far beside it (pick C), "Round 3 of
/// 8 · 2.4 km"; the distance alone with no rounds, and "– km" before the first good reading. Miles or kilometres as the
/// iPhone shows them. VoiceOver says the iPhone's "so far", or "Finding where you are…" in its place. A view of its own,
/// so a new reading redraws this line and nothing else. On a run measured whole it stands, not centred, where "Take it
/// at your own pace." would (owner, 2026-12-21).
struct WatchRoundLine: View {
    let run: GuidedWorkoutRunState
    let reach: WatchReachNote
    var isCentred = true
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.locale) private var locale

    var body: some View {
        let place = WatchWords.place(of: run)
        if keeper.showsDistance(of: run) {
            let imperial = keeper.carrier.usesImperial
            let distance = keeper.metres.map { OutdoorDistance.text(metres: $0, imperial: imperial, locale: locale) }
            WatchStatusLine(line: WatchWords.besideRound(place, distance ?? OutdoorDistance.finding(imperial: imperial)),
                            reach: reach, isCentred: isCentred, spoken: WatchWords.spokenDistance(place, distance))
        } else {
            WatchStatusLine(line: place, reach: reach, isCentred: isCentred)
        }
    }
}
