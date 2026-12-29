import CryptoKit
import Foundation

/// The coach's side of one pairing, from waiting for a phone to being paired with it: the rules alone, without a radio or a store.
///
/// It takes one phone at a time and hears nobody else meanwhile. It can't be copied, because a copy would take a used secret again.
public struct CoachSide: ~Copyable, Sendable {
    /// The phone that is connected, and the throwaway key this device made for it alone.
    private struct Caller {
        let opening: Opening
        let id = CallerID(), own = OwnKey()
        var connection: ConnectionMark { opening.connection }
    }

    /// The offer this device signed, with the number it added. The phone's number is still covered.
    private struct Signed {
        let offer: Offer, number: OneTimeNumber, secret: SymmetricKey
    }

    /// How it ended, and on which device.
    private struct End { let ending: PairingEnding, side: PairingSide }

    /// How far it has come, with all it holds at that point and nothing from before.
    private enum State {
        case waiting
        /// Connected, and hasn't said anything that counts.
        case called(ConnectionMark, Countdown)
        case asked(Caller)
        case showing(Caller, PairingCode, Countdown)
        case ranOut(Caller)
        case signed(Caller, Signed, Countdown)
        case comparing(Caller, Proven, SaidSame)
        /// `hasKey` is signed already and waits until the phone is saved.
        case saving(Caller, PairedPhone, hasKey: Data)
        /// The phone went while it was being saved. With no end, the same phone may come back.
        case takingBack(PairedPhone, End?)
        /// The connection stays, for handing things over.
        case paired(PairedPhone, ConnectionMark)
        case ended(End)
    }

    /// More proofs than people can scan codes for. It keeps the list of covers short.
    private static let mostOffers = 16

    private let invitation: Invitation
    private let key: OwnKey
    private var state = State.waiting
    /// The phone the coach said yes to. From then on nobody else gets in.
    private var accepted: PublicHalf?
    /// Every cover a phone sent. None is taken twice.
    private var covers: Set<Data> = []

    /// A phone with another version of these rules called while the coach waited. It is only what somebody near by said: a note for the
    /// screen, not a reason to stop.
    public private(set) var otherVersionCalled = false

    /// After ``CoachStage/paired(_:)``: the phone says that it stopped, so it may not have kept the pairing. A note for the screen, to look at the
    /// phone and pair again if need be. Nothing is deleted for it.
    public private(set) var phoneSaysNotKept = false

    public init(name: ShownName, key: CoachLastingKey, listNumber: ListNumber = .random()) {
        invitation = Invitation(coachName: name, listNumber: listNumber, version: PairingVersion.current)
        self.key = key.own
    }

    /// What to send out near by. Nil says to stop.
    public var announcement: Announcement? {
        guard case .waiting = state else { return nil }
        return accepted.map { .comeBack(ComeBackMark(for: $0)) } ?? .open(invitation)
    }

    /// Empty, and needed: with it only this module takes one apart. Without it an optimised app does so itself, asks for the private `State`, and
    /// doesn't link (Swift 6.4).
    deinit {}

    public var stage: CoachStage {
        switch state {
        case .waiting, .called: accepted == nil ? .waitingForPhone : .waitingForSamePhone
        case .asked(let caller): .someoneAsks(caller.opening.phoneName, caller.id)
        case .showing(_, let code, _): .showingCode(code.text)
        case .ranOut: .codeRanOut
        case .signed: .checking
        case .comparing(_, let proven, let said): .comparing(proven.safetyCode, saidSameHere: said.here)
        case .saving, .takingBack: .saving
        case .paired(let phone, _): .paired(phone)
        case .ended(let end): .ended(end.ending, by: end.side)
        }
    }

    private var connection: ConnectionMark? {
        switch state {
        case .called(let connection, _), .paired(_, let connection): connection
        case .asked(let caller), .showing(let caller, _, _), .ranOut(let caller), .signed(let caller, _, _), .comparing(let caller, _, _), .saving(let caller, _, _):
            caller.connection
        case .waiting, .takingBack, .ended: nil
        }
    }

    /// Takes what happened, at a reading of the clock, and gives back what to do. ``stage`` and ``announcement`` may have changed.
    public mutating func handle(_ event: CoachEvent, at now: ContinuousClock.Instant) -> [CoachAction] {
        let late = lookAtClock(now)
        do throws(PairingEnding) {
            return try late + take(event, now)
        } catch {
            return late + end(error)
        }
    }

    /// Ends whatever has had its time, before anything else is looked at.
    private mutating func lookAtClock(_ now: ContinuousClock.Instant) -> [CoachAction] {
        switch state {
        case .called(let connection, var clock):
            guard clock.isGood(at: now) else { return sendAway(connection) }
            state = .called(connection, clock)
        case .showing(let caller, let code, var clock):
            guard clock.isGood(at: now) else {
                state = .ranOut(caller)
                return [.send(.codeRanOut, over: caller.connection)]
            }
            state = .showing(caller, code, clock)
        case .signed(let caller, let signed, var clock):
            guard clock.isGood(at: now) else { return end(.noAnswer) }
            state = .signed(caller, signed, clock)
        case .waiting, .asked, .ranOut, .comparing, .saving, .takingBack, .paired, .ended: break
        }
        return []
    }

    private mutating func take(_ event: CoachEvent, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [CoachAction] {
        switch event {
        case .called(let connection):
            guard connection != self.connection else { return [] }
            guard case .waiting = state else { return [.hangUp(connection)] }
            state = .called(connection, Countdown(Wait.firstWords, from: now))
            return []
        case .heard(let message, let connection):
            // Someone else's message changes nothing: a third phone mustn't be able to end this.
            guard connection == self.connection else { return [.hangUp(connection)] }
            return try hear(message, now)
        case .received(let bytes, let connection): return try receive(bytes, over: connection, now)
        case .dropped(let connection):
            if connection == self.connection { lose() }
            return []
        case .saved(let wasNew): return saved(wasNew)
        case .couldNotSave: return try notSaved()
        case .timePassed: return []
        case .accept, .decline, .showNewCode, .theyMatch, .theyAreDifferent, .cancel: return try say(event, now)
        }
    }

    // MARK: Going away, and ending

    /// Everything that was agreed over the connection goes with it, the code too. Only a yes from the coach is remembered: a phone that
    /// asked and went before it leaves no trace, or a stranger could take the coach out of everybody's list.
    private mutating func lose() {
        switch state {
        case .called, .asked, .showing, .ranOut, .signed, .comparing: state = .waiting
        case .saving(_, let phone, _): state = .takingBack(phone, nil)
        case .waiting, .takingBack, .paired, .ended: break
        }
    }

    private mutating func sendAway(_ connection: ConnectionMark) -> [CoachAction] {
        lose()
        return [.hangUp(connection)]
    }

    private mutating func end(_ ending: PairingEnding) -> [CoachAction] {
        let open = connection
        finish(End(ending: ending, side: .thisDevice))
        return open.map { [.send(.stops(ending), over: $0), .hangUp($0)] } ?? []
    }

    private mutating func finish(_ end: End) {
        if case .saving(_, let phone, _) = state { state = .takingBack(phone, end) } else { state = .ended(end) }
    }

    // MARK: Saving

    /// Only now is the phone told. If it has gone, it saved nothing, and nor does this device keep what was new.
    private mutating func saved(_ wasNew: Bool) -> [CoachAction] {
        switch state {
        case .saving(let caller, let phone, let hasKey):
            state = .paired(phone, caller.connection)
            return [.send(.hasKey(signature: hasKey), over: caller.connection)]
        case .takingBack(let phone, let end):
            state = end.map { .ended($0) } ?? .waiting
            return wasNew ? [.takeBack(phone)] : []
        default: return []
        }
    }

    private mutating func notSaved() throws(PairingEnding) -> [CoachAction] {
        switch state {
        case .saving(let caller, _, _):
            // Nothing is there to take back.
            state = .ended(End(ending: .couldNotSave, side: .thisDevice))
            return [.send(.stops(.couldNotSave), over: caller.connection), .hangUp(caller.connection)]
        case .takingBack(_, let end): state = end.map { .ended($0) } ?? .waiting
        default: break
        }
        return []
    }

    // MARK: What the coach says

    /// A tap that doesn't belong to what is shown changes nothing: it was on its way when the screen changed.
    private mutating func say(_ event: CoachEvent, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [CoachAction] {
        switch (event, state) {
        case (.accept(let id), .asked(let caller)) where id == caller.id:
            let signature = try caller.own.sign(caller.opening.accepted(caller.own.publicHalf))
            accepted = caller.opening.phoneThrowaway
            state = .showing(caller, PairingCode(for: key.publicHalf), Countdown(Wait.code, from: now))
            return [.send(.accepts(version: PairingVersion.current, throwaway: caller.own.publicHalf.bytes, signature: signature), over: caller.connection)]
        case (.showNewCode, .ranOut(let caller)):
            state = .showing(caller, PairingCode(for: key.publicHalf), Countdown(Wait.code, from: now))
            return []
        case (.theyMatch(let code), .comparing(let caller, let proven, var said)) where !said.here && code == proven.safetyCode:
            let signature = try key.sign(proven.text(.coachSaysSame))
            said.here = true
            state = .comparing(caller, proven, said)
            return [.send(.same(signature: signature), over: caller.connection)]
        case (.decline(let id), .asked(let caller)) where id == caller.id: throw .declined
        case (.theyAreDifferent, .comparing): throw .saidDifferent
        case (.cancel, .takingBack), (.cancel, .paired), (.cancel, .ended): return []
        case (.cancel, _): throw .cancelled
        default: return []
        }
    }

    // MARK: What the phone says

    /// What can't be read is what shouldn't come: before the phone has asked, only that phone is sent away. Once paired, bytes that
    /// aren't these rules' are the hand-over's.
    private mutating func receive(_ bytes: Data, over connection: ConnectionMark, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [CoachAction] {
        guard connection == self.connection else { return [.hangUp(connection)] }
        if let message = PhoneMessage(received: bytes) { return try hear(message, now) }
        switch state {
        case .called: return sendAway(connection)
        case .paired: return []
        default: throw .outOfTurn
        }
    }

    private mutating func hear(_ message: PhoneMessage, _ now: ContinuousClock.Instant) throws(PairingEnding) -> [CoachAction] {
        if case .called(let connection, _) = state { return firstWords(message, over: connection) }
        // What comes over the connection now is for the hand-over, not for these rules, but for a phone that stopped after all.
        if case .paired = state {
            if case .stops = message { phoneSaysNotKept = true }
            return []
        }
        if case .stops(let ending) = message {
            let open = connection
            finish(End(ending: ending, side: .theOther))
            return open.map { [.hangUp($0)] } ?? []
        }
        switch (message, state) {
        case (.proof(let proof, let commitment), .showing(let caller, let code, _)):
            try note(commitment)
            return try check(proof, commitment, of: caller, by: code, now)
        // It was on its way when the time was up, or the code was read from the screen just before.
        case (.proof(_, let commitment), .ranOut(let caller)):
            try note(commitment)
            return [.send(.codeRanOut, over: caller.connection)]
        case (.opens(let number), .signed(let caller, let signed, _)):
            guard let proven = signed.offer.opened(coachNumber: signed.number, phoneNumber: number, secret: signed.secret) else { throw .notGenuine }
            state = .comparing(caller, proven, SaidSame())
            return []
        case (.same(let signature), .comparing(let caller, let proven, var said)) where !said.there:
            guard caller.opening.phoneThrowaway.signed(proven.text(.phoneSaysSame), by: signature) else { throw .notGenuine }
            said.there = true
            state = .comparing(caller, proven, said)
            return []
        case (.lastingKey(let key, let byThrowaway, let byItself), .comparing(let caller, let proven, let said)) where said.both:
            return try pair(caller, proven, key, byThrowaway, byItself)
        default: throw .outOfTurn
        }
    }

    /// Somebody who doesn't ask properly, or isn't the phone the coach said yes to, is sent away, and the waiting goes on.
    private mutating func firstWords(_ message: PhoneMessage, over connection: ConnectionMark) -> [CoachAction] {
        if case .asks(let version, _, _, _) = message, version != PairingVersion.current {
            otherVersionCalled = true
            return [.send(.stops(.otherVersion), over: connection)] + sendAway(connection)
        }
        guard let opening = opening(message, over: connection), accepted == nil || accepted == opening.phoneThrowaway else { return sendAway(connection) }
        otherVersionCalled = false
        state = .asked(Caller(opening: opening))
        return []
    }

    /// Nil unless the phone asks this coach, over this connection, with a throwaway key that is its own.
    private func opening(_ message: PhoneMessage, over connection: ConnectionMark) -> Opening? {
        guard case .asks(PairingVersion.current, let name, let throwaway, let signature) = message,
              let name = ShownName(name), let throwaway = PublicHalf(throwaway) else { return nil }
        let opening = Opening(connection: connection, coachName: invitation.coachName, listNumber: invitation.listNumber, phoneName: name, phoneThrowaway: throwaway)
        return throwaway.signed(opening.text(.phoneAsks), by: signature) ? opening : nil
    }

    /// An honest phone covers a new number for every code it reads.
    private mutating func note(_ commitment: Data) throws(PairingEnding) {
        guard commitment.count == SHA256.byteCount, covers.count < Self.mostOffers, covers.insert(commitment).inserted else { throw .outOfTurn }
    }

    /// Right or wrong, the secret is used: right leaves this state, and wrong ends the pairing. This device's number is made here, after the
    /// phone's cover has come.
    private mutating func check(_ proof: Data, _ commitment: Data, of caller: Caller, by code: PairingCode,
                                _ now: ContinuousClock.Instant) throws(PairingEnding) -> [CoachAction] {
        let facts = PairingFacts(opening: caller.opening, coachThrowaway: caller.own.publicHalf, fingerprint: code.fingerprint)
        guard facts.holds(proof, commitment: commitment, by: code.secret) else { throw .wrongProof }
        let offer = Offer(facts: facts, commitment: commitment, proof: proof), number = OneTimeNumber()
        let signature = try key.sign(offer.signed(adding: number))
        state = .signed(caller, Signed(offer: offer, number: number, secret: code.secret), Countdown(Wait.opening, from: now))
        return [.send(.signs(lastingKey: key.publicHalf.bytes, number: number, signature: signature), over: caller.connection)]
    }

    private mutating func pair(_ caller: Caller, _ proven: Proven, _ bytes: Data, _ byThrowaway: Data, _ byItself: Data) throws(PairingEnding) -> [CoachAction] {
        let throwaway = caller.opening.phoneThrowaway
        guard let phoneKey = PublicHalf(bytes), phoneKey != throwaway, phoneKey != key.publicHalf,
              throwaway.signed(proven.text(.phoneKeyFromThrowaway, phoneKey: phoneKey), by: byThrowaway),
              phoneKey.signed(proven.text(.phoneKeyFromItself, phoneKey: phoneKey), by: byItself) else { throw .notGenuine }
        let phone = PairedPhone(key: phoneKey, name: caller.opening.phoneName)
        state = .saving(caller, phone, hasKey: try key.sign(proven.text(.coachHasKey, phoneKey: phoneKey)))
        return [.save(phone)]
    }
}
