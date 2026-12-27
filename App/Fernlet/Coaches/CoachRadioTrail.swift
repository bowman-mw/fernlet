import FernletCoachPairing
import Foundation

/// What a radio shows of itself at one moment.
nonisolated struct CoachRadioLook: Equatable, Sendable {
    /// One connection. The mark stays the same when two devices find each other again, so only how it came up tells one from the next.
    struct Link: Equatable, Sendable {
        let mark: ConnectionMark
        let interfaces: [String]
        let secondsToJoin: Double
        let isReturn: Bool
    }

    var listings: [CoachListing] = []
    /// The connection there is now.
    var link: Link?
    /// How the last dial ended, if it has.
    var end: CoachRadioEnd?
}

/// Turns looks at a radio into events in the right order.
///
/// Watching a radio skips: two changes close together are seen as one, so a connection can go and be back without anyone having seen it gone.
/// This keeps what was told last, compares it with what is there now, and tells everything in between.
@MainActor final class CoachRadioTrail {
    var onEvent: ((CoachRadioEvent) -> Void)?
    /// As told last.
    private(set) var listings: [CoachListing] = []
    /// A dial was made, and its end hasn't been told yet.
    private(set) var isUnderWay = false

    /// The connection that was told of and hasn't been told gone.
    private var told: CoachRadioLook.Link?
    private var isTelling = false
    private let look: () -> CoachRadioLook
    /// More than can happen between two looks. What is left over waits for the next one.
    private static let mostAtOnce = 16

    /// - Parameter look: Reads the radio as it is now.
    init(_ look: @escaping () -> CoachRadioLook) { self.look = look }

    /// Whether the connection that was told of last is the one there is now.
    var isUpToDate: Bool { told != nil && told == look().link }

    /// A dial was made just now. An end from before it is not this one's.
    func dialled() { isUnderWay = true }

    /// Tells what happened since the last time. Called from inside an event it does nothing, because the rest is told right after that event.
    func catchUp() {
        guard !isTelling else { return }
        isTelling = true
        defer { isTelling = false }
        for _ in 0..<Self.mostAtOnce {
            // It looks again each time: whoever heard the last event may have left meanwhile.
            guard let event = next(look()) else { return }
            onEvent?(event)
        }
    }

    /// A message came over the connection there is now, maybe before anyone has looked and seen that connection.
    func received(_ message: Data) {
        catchUp()
        guard let told, isUpToDate else { return }
        isTelling = true
        onEvent?(.received(message, over: told.mark))
        isTelling = false
        catchUp()
    }

    private func next(_ now: CoachRadioLook) -> CoachRadioEvent? {
        if let told, told != now.link {
            self.told = nil
            return .dropped(told.mark)
        }
        if told == nil, let link = now.link {
            told = link
            return .connected(link.mark)
        }
        if isUnderWay, let end = now.end {
            isUnderWay = false
            return .ended(end)
        }
        guard listings != now.listings else { return nil }
        listings = now.listings
        return .listings
    }
}
