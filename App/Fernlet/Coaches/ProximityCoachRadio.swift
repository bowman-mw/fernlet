import FernletCoachPairing
import FernletConnections
import Foundation
import Observation
import ProximityKit

/// The real radio: a guest of the hosted session that the coach's device runs.
///
/// ProximityKit does the joining, the sealing and the coming back after a drop. ``CoachRadioTrail`` puts what it shows in order. The six
/// digits that ProximityKit offers to compare are never shown: the safety code is the pairing rules' own.
///
/// ProximityKit 0.5.0 doesn't say when the local network was refused. Nothing is listed then, as when nobody is near.
@MainActor final class ProximityCoachRadio: CoachMeetingRadio {
    /// The same message size as in the Coach app: a larger message ends the connection. No files.
    static let limits = ProximityHostedLimits(messageBytes: HandOverWire.longestMessage, fileBytes: 0)
    /// How long a person is left waiting.
    static let patience = ProximityGuestPatience(dial: .seconds(30), answer: .seconds(6), extraDials: 2, return: .seconds(60))

    private let guest: ProximityGuestSession
    private let trail: CoachRadioTrail
    private var watch: Task<Void, Never>?

    /// A radio that is off until ``look()``.
    init() {
        let guest = ProximityGuestSession(namespace: .coachMeeting, limits: Self.limits, patience: Self.patience)
        let trail = CoachRadioTrail { guest.coachRadioLook }
        (self.guest, self.trail) = (guest, trail)
        guest.pair.onMessage = { [weak trail] in trail?.received($0) }
        let looks = Observations { guest.coachRadioLook }
        watch = Task { [weak trail] in
            for await _ in looks { trail?.catchUp() }
        }
    }

    isolated deinit {
        watch?.cancel()
        guest.stopBrowsing()
        guest.leave()
    }

    var listings: [CoachListing] { trail.listings }

    var onEvent: ((CoachRadioEvent) -> Void)? {
        get { trail.onEvent }
        set { trail.onEvent = newValue }
    }

    func look() throws {
        try guest.startBrowsing()
        trail.catchUp()
    }

    func stopLooking() {
        guest.stopBrowsing()
        trail.catchUp()
    }

    func dial(_ id: String, as name: String) throws {
        trail.catchUp()
        guard !trail.isUnderWay else { throw ProximityHostedError.busy }
        guard let row = guest.listings.first(where: { $0.id == id }) else { throw ProximityHostedError.listingGone }
        try guest.dial(row, as: name)
        trail.dialled()
        trail.catchUp()
    }

    func send(_ message: Data) throws {
        guard trail.isUpToDate else { throw ProximityHostedError.notConnected }
        try guest.pair.send(message)
    }

    func leave() {
        guest.leave()
        trail.catchUp()
    }

    func appBecameActive() {
        guest.appBecameActive()
        trail.catchUp()
    }
}

extension ProximityGuestSession {
    /// The session as it is now, in Fernlet's words.
    fileprivate var coachRadioLook: CoachRadioLook {
        CoachRadioLook(
            listings: listings.map { CoachListing(id: $0.id, name: $0.name, number: $0.number) },
            link: pair.coachRadioLink,
            end: coachRadioEnd
        )
    }

    private var coachRadioEnd: CoachRadioEnd? {
        guard case .ended(let end) = phase else { return nil }
        return CoachRadioEnd(end)
    }
}

extension ProximityHostedPair {
    /// The live connection, with `binding` as its mark: the pairing rules rest on it.
    fileprivate var coachRadioLink: CoachRadioLook.Link? {
        guard isConnected, let route, let binding, let mark = ConnectionMark(binding) else { return nil }
        return CoachRadioLook.Link(mark: mark, interfaces: route.interfaces, secondsToJoin: route.secondsToJoin, isReturn: route.isReturn)
    }
}

extension CoachRadioEnd {
    /// ProximityKit's reasons, as far as the screens tell them apart.
    init(_ end: ProximityGuestEnd) {
        self = switch end {
        case .left: .left
        case .hostEnded: .coachEnded
        case .refused: .refused
        case .timedOut, .listingWithdrawn, .failed: .notReached
        case .hostNotFound: .lostForGood
        }
    }
}
