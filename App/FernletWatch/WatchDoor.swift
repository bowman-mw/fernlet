import Foundation
import Observation

/// What a face's piece, a Smart Stack card or a control opens in the watch app (watch plan step 11): Sprout the Today page,
/// the others their own. Compiled into the iPhone app too, whose tests run it, and into the watch's widgets, which link to
/// it. No clock and no network: the address is only ever handed from the widgets to the app beside them.
nonisolated enum WatchDoor: String, CaseIterable, Hashable, Sendable {
    /// The Today page.
    case today
    case water
    /// The first page, where a workout ready to start is; the run while one is under way.
    case workout
    case breathe

    private static let scheme = "fernletwatch"
    private static let host = "open"

    /// The address a piece carries.
    var url: URL? { URL(string: "\(Self.scheme)://\(Self.host)/\(rawValue)") }

    /// The one `url` names; nil for any address that is not one of these, word for word.
    init?(_ url: URL) {
        guard let door = Self.allCases.first(where: { $0.url == url }) else { return nil }
        self = door
    }
}

/// Holds what was tapped until the first screen looks: the app may be closed when a piece is tapped, and a control's tap
/// runs just before the app comes on screen.
@MainActor @Observable
final class WatchDoorway {
    /// The app's one. A control has nothing else to reach it by.
    static let shared = WatchDoorway()
    /// What was tapped last, until ``answer(duringWorkout:)`` takes it.
    private(set) var asked: WatchDoor?

    /// A piece, a card or a control was tapped.
    func ask(for door: WatchDoor) { asked = door }

    /// Takes what was tapped, once. Nil when nothing was, and during a workout: its screens are the whole app then (pick
    /// G), so a tap shows the workout and nothing opens later, when it ends.
    func answer(duringWorkout: Bool) -> WatchDoor? {
        defer { if asked != nil { asked = nil } }
        return duringWorkout ? nil : asked
    }
}
