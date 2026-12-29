import CryptoKit
import Foundation

/// What happens on the trainee's phone.
public enum PhoneEvent: Sendable {
    /// It is connected to the coach that was picked.
    case connected(ConnectionMark)
    case heard(CoachMessage, over: ConnectionMark)
    /// Bytes as they came over the connection. What can't be read counts as a message that shouldn't come now.
    case received(Data, over: ConnectionMark)
    case dropped(ConnectionMark)
    /// The camera read a code: its text, as it is.
    case scanned(CodeText)
    /// The trainee saw the same digits on both, and these are the ones this screen showed. A tap for other digits counts for nothing.
    case theyMatch(SafetyCode)
    case theyAreDifferent
    /// What came of ``PhoneAction/save(_:)``.
    case saved, couldNotSave
    case cancel
    /// To be sent every second or so while the coach's device is awaited.
    case timePassed
}

/// What the app has to do, in this order.
public enum PhoneAction: Equatable, Sendable {
    case send(PhoneMessage, over: ConnectionMark)
    case hangUp(ConnectionMark)
    /// Both proofs held, both people said yes and the coach has saved this phone. The only place a lasting key is given out. The app
    /// answers with ``PhoneEvent/saved`` or ``PhoneEvent/couldNotSave``.
    case save(PairedCoach)
}

/// What the phone's screen shows.
public enum PhoneStage: Equatable, Sendable {
    /// Something to say beside the camera.
    public enum ScanNote: Equatable, Sendable { case notACoachCode, codeRanOut }

    case connecting
    case waitingForCoach
    case scanning(ScanNote?)
    /// The code was read and the coach's device checks the proof.
    case checking
    case comparing(SafetyCode, saidSameHere: Bool)
    /// Both people said yes, and the keys are on their way or being saved.
    case finishing
    /// The connection was lost. Once the same coach's device can be seen again, it starts over.
    case lost
    case paired(PairedCoach)
    case ended(PairingEnding, by: PairingSide)
}

/// The trainee's side of one pairing with the coach they picked: the rules alone, without a radio, a camera or a store.
///
/// It can't be copied, as ``CoachSide`` can't.
public struct PhoneSide: ~Copyable, Sendable {
    /// The coach's device that said yes, by its throwaway key.
    private struct Accepted {
        let opening: Opening, coachThrowaway: PublicHalf
        var connection: ConnectionMark { opening.connection }
    }

    /// What this phone keeps to itself after reading a code.
    private struct Hidden {
        let secret: SymmetricKey, number: OneTimeNumber
    }

    /// How far it has come, with all it holds at that point and nothing from before.
    private enum State {
        case ready
        case asking(Opening)
        case scanning(Accepted, PhoneStage.ScanNote?)
        /// This phone's number is covered, and goes to nobody before the coach's key has signed.
        case checking(Accepted, Offer, Hidden, Countdown)
        case comparing(Accepted, Proven, coach: PublicHalf, SaidSame)
        case finishing(Accepted, Proven, coach: PublicHalf, Countdown)
        /// The coach has saved this phone.
        case saving(Accepted, PairedCoach)
        case lost
        /// The connection stays, for what the coach hands over.
        case paired(PairedCoach, ConnectionMark)
        case ended(PairingEnding, PairingSide)
    }

    private let invitation: Invitation
    private let name: ShownName
    private let key: OwnKey
    /// One for the whole pairing, also after a lost connection: the coach's device knows the phone again by it.
    private let throwaway = OwnKey()
    private var state = State.ready
    /// The coach said yes to this phone, and waits for no other from then on.
    private var wasAccepted = false
    /// Codes read, over every connection. Whoever poses as the coach can drop the connection and call the phone back by themselves, and each
    /// code read is another chance that the digits match. This is what keeps them few.
    private var scans = 0
    private static let mostScans = 5

    /// - Parameter invitation: The coach that was picked from the list.
    public init(picking invitation: Invitation, name: ShownName, key: PhoneLastingKey) {
        (self.invitation, self.name, self.key) = (invitation, name, key.own)
        if invitation.version != PairingVersion.current { state = .ended(.otherVersion, .thisDevice) }
    }

    /// Empty, and needed: with it only this module takes one apart. Without it an optimised app does so itself, asks for the private `State`, and
    /// doesn't link (Swift 6.4).
    deinit {}

    public var stage: PhoneStage {
        switch state {
        case .ready: .connecting
        case .asking: .waitingForCoach
        case .scanning(_, let note): .scanning(note)
        case .checking: .checking
        case .comparing(_, let proven, _, let said): .comparing(proven.safetyCode, saidSameHere: said.here)
        case .finishing, .saving: .finishing
        case .lost: .lost
        case .paired(let coach, _): .paired(coach)
        case .ended(let ending, let side): .ended(ending, by: side)
        }
    }

    /// Whether this looks like the coach's device it lost: the mark it sends out for this phone, or, if the coach hadn't said yes yet, the
    /// same name and number as before. It may be someone who repeats either, so nothing is taken as done: the pairing starts over, scan
    /// included.
    public func mayComeBack(to announcement: Announcement) -> Bool {
        guard case .lost = state else { return false }
        return announcement == .comeBack(ComeBackMark(for: throwaway.publicHalf)) || !wasAccepted && announcement == .open(invitation)
    }

    private var connection: ConnectionMark? {
        switch state {
        case .asking(let opening): opening.connection
        case .scanning(let coach, _), .checking(let coach, _, _, _), .comparing(let coach, _, _, _), .finishing(let coach, _, _, _), .saving(let coach, _): coach.connection
        case .paired(_, let connection): connection
        case .ready, .lost, .ended: nil
        }
    }

    /// Takes what happened, at a reading of the clock, and gives back what to do. ``stage`` may have changed.
    public mutating func handle(_ event: PhoneEvent, at now: ContinuousClock.Instant) -> [PhoneAction] {
        do throws(PairingEnding) {
            try lookAtClock(now)
            return try take(event, now)
        } catch {
            return end(error)
        }
    }

    /// The coach's device answers a proof at once, so one that lets the code's time go by isn't waited for. Nor is one that doesn't say it
    /// has saved this phone.
    private mutating func lookAtClock(_ now: ContinuousClock.Instant) throws(PairingEnding) {
        switch state {
        case .checking(let coach, let offer, let hidden, var clock):
            guard clock.isGood(at: now) else { throw .codeExpired }
            state = .checking(coach, offer, hidden, clock)
        case .finishing(let coach, let proven, let key, var clock):
            guard clock.isGood(at: now) else { throw .noAnswer }
            state = .finishing(coach, proven, coach: key, clock)
        default: break
        }
    }

    private mutating func take(_ event: PhoneEvent, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [PhoneAction] {
        switch event {
        case .connected(let connection): return try ask(over: connection)
        case .heard(let message, let connection):
            guard connection == self.connection else { return [.hangUp(connection)] }
            return try hear(message, now)
        case .received(let bytes, let connection):
            guard connection == self.connection else { return [.hangUp(connection)] }
            switch state {
            // Once the coach has saved this phone, what comes is for the hand-over.
            case .saving, .paired: return []
            default: break
            }
            guard let message = CoachMessage(received: bytes) else { throw .outOfTurn }
            return try hear(message, now)
        case .dropped(let connection):
            if connection == self.connection { lose() }
            return []
        case .timePassed: return []
        case .scanned(let text): return try scan(text, now)
        case .theyMatch(let code): return try saySame(code, now)
        case .theyAreDifferent:
            guard case .comparing = state else { return [] }
            throw .saidDifferent
        case .saved:
            if case .saving(let accepted, let coach) = state { state = .paired(coach, accepted.connection) }
            return []
        case .couldNotSave:
            guard case .saving = state else { return [] }
            throw .couldNotSave
        case .cancel:
            switch state {
            case .saving, .paired, .ended: return []
            default: throw .cancelled
            }
        }
    }

    /// What was agreed over the connection goes with it. Once the coach has saved this phone, the rest needs no connection.
    private mutating func lose() {
        switch state {
        case .saving, .paired: return
        default: state = .lost
        }
    }

    private mutating func end(_ ending: PairingEnding) -> [PhoneAction] {
        let open = connection
        state = .ended(ending, .thisDevice)
        return open.map { [.send(.stops(ending), over: $0), .hangUp($0)] } ?? []
    }

    // MARK: What the phone and the trainee do

    private mutating func ask(over connection: ConnectionMark) throws(PairingEnding) -> [PhoneAction] {
        guard connection != self.connection else { return [] }
        switch state {
        case .ready, .lost: break
        default: return [.hangUp(connection)]
        }
        let opening = Opening(connection: connection, coachName: invitation.coachName, listNumber: invitation.listNumber, phoneName: name, phoneThrowaway: throwaway.publicHalf)
        let signature = try throwaway.sign(opening.text(.phoneAsks))
        state = .asking(opening)
        return [.send(.asks(version: PairingVersion.current, name: name.text, throwaway: throwaway.publicHalf.bytes, signature: signature), over: connection)]
    }

    private mutating func scan(_ text: CodeText, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [PhoneAction] {
        guard case .scanning(let coach, _) = state else { return [] }
        let code: PairingCode
        do { code = try PairingCode(scanned: text) } catch {
            if error == .otherVersion { throw .otherVersion }
            state = .scanning(coach, .notACoachCode)
            return []
        }
        guard scans < Self.mostScans else { throw .tooManyTries }
        scans += 1
        let facts = PairingFacts(opening: coach.opening, coachThrowaway: coach.coachThrowaway, fingerprint: code.fingerprint)
        let hidden = Hidden(secret: code.secret, number: OneTimeNumber()), offer = facts.offer(hidden.number, by: hidden.secret)
        state = .checking(coach, offer, hidden, Countdown(Wait.code, from: now))
        return [.send(.proof(offer.proof, commitment: offer.commitment), over: coach.connection)]
    }

    private mutating func saySame(_ code: SafetyCode, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [PhoneAction] {
        guard case .comparing(let coach, let proven, let coachKey, var said) = state, !said.here, code == proven.safetyCode else { return [] }
        let same = PhoneAction.send(.same(signature: try throwaway.sign(proven.text(.phoneSaysSame))), over: coach.connection)
        said.here = true
        state = .comparing(coach, proven, coach: coachKey, said)
        return try [same] + handOverKey(now)
    }

    /// The lasting key leaves the phone only once both people have said yes.
    private mutating func handOverKey(_ now: ContinuousClock.Instant) throws(PairingEnding) -> [PhoneAction] {
        guard case .comparing(let coach, let proven, let coachKey, let said) = state, said.both else { return [] }
        let own = key.publicHalf
        let byThrowaway = try throwaway.sign(proven.text(.phoneKeyFromThrowaway, phoneKey: own))
        let byItself = try key.sign(proven.text(.phoneKeyFromItself, phoneKey: own))
        state = .finishing(coach, proven, coach: coachKey, Countdown(Wait.finishing, from: now))
        return [.send(.lastingKey(own.bytes, byThrowaway: byThrowaway, byItself: byItself), over: coach.connection)]
    }

    // MARK: What the coach's device says

    private mutating func hear(_ message: CoachMessage, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [PhoneAction] {
        switch (message, state) {
        // What comes over the connection now is for the hand-over, not for these rules.
        case (_, .saving), (_, .paired): return []
        case (.stops(let ending), _):
            let open = connection
            state = .ended(ending, .theOther)
            return open.map { [.hangUp($0)] } ?? []
        case (.accepts(let version, let bytes, let signature), .asking(let opening)):
            guard version == PairingVersion.current else { throw .otherVersion }
            guard let coach = PublicHalf(bytes), coach.signed(opening.accepted(coach), by: signature) else { throw .notGenuine }
            wasAccepted = true
            state = .scanning(Accepted(opening: opening, coachThrowaway: coach), nil)
            return []
        case (.codeRanOut, .scanning(let coach, _)), (.codeRanOut, .checking(let coach, _, _, _)):
            state = .scanning(coach, .codeRanOut)
            return []
        case (.signs(let bytes, let number, let signature), .checking(let coach, let offer, let hidden, _)):
            guard let key = PublicHalf(bytes), key.fingerprint(version: PairingVersion.current) == offer.facts.fingerprint,
                  key.signed(offer.signed(adding: number), by: signature),
                  let proven = offer.opened(coachNumber: number, phoneNumber: hidden.number, secret: hidden.secret) else { throw .notGenuine }
            state = .comparing(coach, proven, coach: key, SaidSame())
            return [.send(.opens(hidden.number), over: coach.connection)]
        case (.same(let signature), .comparing(let coach, let proven, let key, var said)) where !said.there:
            guard key.signed(proven.text(.coachSaysSame), by: signature) else { throw .notGenuine }
            said.there = true
            state = .comparing(coach, proven, coach: key, said)
            return try handOverKey(now)
        case (.hasKey(let signature), .finishing(let accepted, let proven, let coachKey, _)):
            guard coachKey.signed(proven.text(.coachHasKey, phoneKey: key.publicHalf), by: signature) else { throw .notGenuine }
            let coach = PairedCoach(key: coachKey, name: invitation.coachName)
            state = .saving(accepted, coach)
            return [.save(coach)]
        default: throw .outOfTurn
        }
    }
}
