import FernletCoachPairing
import Foundation

/// A coach's device that can be seen near by: a row of the list. Anyone can list any name and any number.
nonisolated struct CoachListing: Identifiable, Equatable, Sendable {
    /// The radio's own. A device that lists itself again has a new one.
    let id: String
    /// As the radio lists it. The pairing rules take it unchanged.
    let name: String
    /// The digits that tell two coaches of one name apart.
    let number: String
}

/// How a meeting ended on the radio's side. What the two apps said to each other is not in it.
nonisolated enum CoachRadioEnd: Equatable, Sendable, CaseIterable {
    /// This phone left.
    case left
    /// The coach's device ended it.
    case coachEnded
    /// The coach's device is with somebody already, or wouldn't let this phone in.
    case refused
    /// It never came to a connection.
    case notReached
    /// The connection was lost, and the coach's device didn't turn up again.
    case lostForGood
}

/// What the radio tells. The events come one after the other, never one inside another.
nonisolated enum CoachRadioEvent: Equatable, Sendable {
    /// ``CoachMeetingRadio/listings`` changed.
    case listings
    /// The coach's device that was dialled is there, or is there again. It has the same mark then.
    case connected(ConnectionMark)
    /// A message, as it came.
    case received(Data, over: ConnectionMark)
    /// That connection is over. It always comes before the next ``connected(_:)`` and before ``ended(_:)``, and nothing of that connection
    /// comes after it. The radio looks for the same device again by itself, until it says ``connected(_:)`` or ``ended(_:)``.
    case dropped(ConnectionMark)
    /// Nothing more comes of that dial.
    case ended(CoachRadioEnd)
}

/// The radio a trainee's phone meets a coach's device with. The phone only looks and dials: nobody can see it.
///
/// Whoever owns one makes sure first that ``CoachMeetingFeature`` is on and that this is no decoy session.
@MainActor protocol CoachMeetingRadio: AnyObject {
    /// The coaches' devices that can be seen now, while it looks.
    var listings: [CoachListing] { get }
    /// Whoever listens. It must not hold on to the radio.
    var onEvent: ((CoachRadioEvent) -> Void)? { get set }

    /// Starts to look. iOS asks for the local network the first time.
    func look() throws
    /// Stops looking and empties ``listings``. A connection stays.
    func stopLooking()
    /// Connects to a row of ``listings``.
    ///
    /// - Parameter name: What this phone calls its owner. Only that device hears it.
    func dial(_ id: String, as name: String) throws
    /// Sends a message over the connection that ``CoachRadioEvent/connected(_:)`` told of last. It throws when that one is over, also before
    /// ``CoachRadioEvent/dropped(_:)`` has said so: a message made for one connection never goes over the next.
    func send(_ message: Data) throws
    /// Ends the connection or the dial, and tells the coach's device. What was sent before still goes out.
    func leave()
    /// Fernlet is in front again.
    func appBecameActive()
}
