import Foundation

/// The pages beside each other outside a workout (watch plan step 11, pick G).
nonisolated enum WatchHomeSide: Hashable, Sendable {
    /// The map, or today's workout when there is no map to show.
    case first
    /// The Today page, one swipe to the right.
    case today
}

/// A page the Today page opens.
nonisolated enum WatchTodayStep: String, CaseIterable, Hashable, Sendable {
    case water, feeling, breathe, grounding
}

/// A page Start opens before a workout outdoors (watch plan step 10, picks A and B).
nonisolated enum WatchOutdoorStep: Hashable, Sendable {
    /// "Going outside?"
    case question
    /// Location is off, or only approximate (`isApproximate`): the workout can still start, without a distance.
    case locationOff(isApproximate: Bool)
}

/// What a tap on one of the first page's plates tells.
nonisolated enum WatchPlateNote: Int, Identifiable, Sendable {
    case noWorkout, waiting
    var id: Int { rawValue }
}

/// Where the watch app stands outside a workout: the page turned to, what is opened over it, and the note over the map.
///
/// Compiled into the iPhone app too, whose tests run it. Plain values and no clock.
nonisolated struct WatchHomeRoute: Hashable, Sendable {
    /// A page opened over the two.
    enum Step: Hashable, Sendable {
        case outdoor(WatchOutdoorStep)
        case today(WatchTodayStep)
    }

    var side = WatchHomeSide.first
    var path: [Step] = []
    var note: WatchPlateNote?

    /// Whether the map is what the person sees. Off, it reads no location and leaves the Crown alone.
    var isFirstInFront: Bool { side == .first && !isCovered }
    /// Whether something is open over the two pages.
    var isCovered: Bool { !path.isEmpty || note != nil }

    /// A face's piece, a card or a control asked for `door`. Back from Water or Breathe leads to Today, where their buttons
    /// are. The page that is open already stays as it is, so a tap on Breathe does not end the breathing under way.
    mutating func open(_ door: WatchDoor) {
        note = nil
        switch door {
        case .workout: side = .first; path = []
        case .today: side = .today; path = []
        case .water: side = .today; path = [.today(.water)]
        case .breathe: side = .today; path = [.today(.breathe)]
        }
    }

    /// A button of the Today page.
    mutating func open(_ step: WatchTodayStep) { path = [.today(step)] }

    /// A workout began or went: its screens are the whole app, and the first page follows them.
    mutating func runChanged() { self = WatchHomeRoute() }

    /// There is no longer a workout to start, so the pages before it go. A page of today stays.
    mutating func cannotStart() {
        path.removeAll { if case .outdoor = $0 { true } else { false } }
    }
}

/// Where the person is in grounding's steps (pick J): at their own pace, in memory alone, and it tells nobody.
nonisolated struct WatchGroundingWalk: Hashable, Sendable {
    /// Five things to see, four to touch, three to hear, two to smell, one to taste.
    static let steps = 5
    /// The step, from 0; ``steps`` is the end page.
    private(set) var place = 0

    var isAtEnd: Bool { place == Self.steps }

    mutating func next() { place = min(place + 1, Self.steps) }

    /// Goes back a step. False on the first one, where back leaves the page.
    mutating func back() -> Bool {
        guard place > 0 else { return false }
        place -= 1
        return true
    }

    mutating func beginAgain() { place = 0 }
}
