import Foundation

/// One phone that asks, one time. A tap says which it is for, so a yes meant for one that has gone can't let in the next.
public struct CallerID: Hashable, Sendable {
    private let id = UUID()

    init() {}
}

/// What happens on the coach's device.
public enum CoachEvent: Sendable {
    /// A phone connected.
    case called(ConnectionMark)
    case heard(PhoneMessage, over: ConnectionMark)
    /// Bytes as they came over the connection. What can't be read counts as a message that shouldn't come now.
    case received(Data, over: ConnectionMark)
    case dropped(ConnectionMark)
    /// Yes or no to the phone that asks.
    case accept(CallerID), decline(CallerID)
    case showNewCode
    /// The coach saw the same digits on both, and these are the ones this screen showed. A tap for other digits counts for nothing.
    case theyMatch(SafetyCode)
    case theyAreDifferent
    /// What came of ``CoachAction/save(_:)``. `wasNew` is false if this phone's key was there already, from an earlier pairing.
    case saved(wasNew: Bool), couldNotSave
    case cancel
    /// To be sent every second or so while a phone is connected, so that a code, or a phone that says nothing, goes when its time is up.
    case timePassed
}

/// What the app has to do, in this order.
public enum CoachAction: Equatable, Sendable {
    case send(CoachMessage, over: ConnectionMark)
    case hangUp(ConnectionMark)
    /// Both proofs held and both people said yes. The only place a lasting key is given out. The app answers with
    /// ``CoachEvent/saved(wasNew:)`` or ``CoachEvent/couldNotSave``, and the phone isn't told before.
    ///
    /// A phone may pair again with the key it had. The app then leaves the earlier pairing as it is and answers that it wasn't new.
    case save(PairedPhone)
    /// It was saved, but the phone had gone meanwhile and saved nothing. Take out what was just saved. This comes only for what was new, so an
    /// earlier pairing with the same phone is never taken out. If the app is closed before it gets here, the pairing stays, on this side alone.
    case takeBack(PairedPhone)
}

/// What the coach's screen shows.
public enum CoachStage: Equatable, Sendable {
    case waitingForPhone
    case someoneAsks(ShownName, CallerID)
    case showingCode(CodeText)
    case codeRanOut
    /// The phone read the code, and its number is awaited. It takes a moment.
    case checking
    case comparing(SafetyCode, saidSameHere: Bool)
    /// The connection to a phone the coach had said yes to was lost. Only that one can come back, and it starts over.
    case waitingForSamePhone
    case saving
    case paired(PairedPhone)
    case ended(PairingEnding, by: PairingSide)
}
