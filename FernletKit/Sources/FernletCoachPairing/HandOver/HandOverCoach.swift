import Foundation

/// What happens on the coach's device in a hand-over.
public enum HandOverCoachEvent: Sendable {
    /// A phone is connected: a new one, or the one that was paired just now.
    case connected(ConnectionMark)
    /// Bytes as they came.
    case received(Data, over: ConnectionMark)
    case dropped(ConnectionMark)
    /// Something more to hand over. An id that was given before is given once, and nothing is taken after "Finish".
    case give(HandOverItem)
    /// The coach taps "Finish". It doesn't wait for what is still going: ``HandOverCoach/unanswered`` says what is left.
    case finish
    case cancel
    /// To be sent every second or so while a phone is connected.
    case timePassed
}

/// What the coach's app has to do, in this order.
public enum HandOverCoachAction: Equatable, Sendable {
    case send(Data, over: ConnectionMark)
    case hangUp(ConnectionMark)
    /// The phone has this standing saved.
    case phoneKnows(CoachStanding)
    /// What the phone says became of an item. A ``HandOverReply/waiting`` may be followed by another.
    case answered(UUID, HandOverReply)
}

/// What the coach's screen shows.
public enum HandOverCoachStage: Equatable, Sendable {
    /// For a phone, or for one to say who it is.
    case waiting
    /// With the phone that has this lasting key, which it proved. `allHandedOver` once the phone has said something about
    /// everything given, if only that the trainee still has to decide.
    case connected(phone: Data, allHandedOver: Bool)
    /// That phone has asked the trainee whether this is the coach it knows under an earlier key, and waits for them as long as it takes.
    /// If the connection goes now, the phone keeps nothing of the pairing, unless the trainee had just said yes.
    case phoneAsks(phone: Data)
    /// The connection to that phone was lost. Only the same phone can come back, and what has no final answer goes again.
    case lost(phone: Data)
    /// Which doesn't say that everything arrived. ``HandOverCoach/unanswered`` tells.
    case finished
    case ended(HandOverEnding, by: PairingSide)
}

/// The coach's side of a hand-over: the rules alone, without a radio or a store. It can't be copied, as ``CoachSide`` can't.
///
/// One item goes at a time, and the next once the phone has said something about it.
public struct HandOverCoach: ~Copyable, Sendable {
    /// Items one hand-over takes, as many as ``HandOverPhone`` lets come.
    public static let mostItems = 200

    /// With a phone that has proved who it is.
    private struct Open {
        let connection: ConnectionMark
        /// The item the phone has said nothing about yet.
        var underWay: (id: UUID, clock: Countdown)?
        /// Sent over this connection.
        var sent: Set<UUID> = []
        var saidAllHere = false
        /// The phone has said that it has this standing. It says so once.
        var knows = false
        /// The trainee has a question to answer first, and no clock runs. The phone asks once.
        var asks = false, isAsking = false
    }

    /// How far it has come over the connection there is now.
    private enum State {
        case waiting
        case greeted(ConnectionMark, OneTimeNumber, Countdown)
        case proved(Greeting, Countdown)
        case open(Open)
        /// The coach tapped "Finish", and the phone may still say what became of the last things.
        case closing(Open, Countdown)
        case finished
        case ended(HandOverEnding, PairingSide)
    }

    private let key: OwnKey
    private let device: CoachDeviceMark
    private let standing: CoachStanding
    private var state = State.waiting
    /// The phones this hand-over is for. Once one has proved who it is, only that one.
    private var phones: Set<Data>
    private var phone: Data?

    /// Everything given, in the order it goes.
    public private(set) var items: [HandOverItem] = []
    /// What the phone last said about each, over every connection.
    public private(set) var replies: [UUID: HandOverReply] = [:]
    /// Why the last caller was sent away while this waited. It is only what somebody near by did or said: a note for the screen, not a reason to stop.
    public private(set) var lastSentAway: HandOverEnding?

    /// - Parameters:
    ///   - key: The key these phones were paired with. A coach who has two has to say which phones belong to which.
    ///   - device: This device, as ``CoachStanding/removedDevices`` would name it.
    ///   - phones: ``PairedPhone/key`` of the trainees this hand-over is for. The first of them to prove who it is gets everything that
    ///     is given, so what is meant for one trainee goes with that one key.
    public init(key: CoachLastingKey, device: CoachDeviceMark, standing: CoachStanding, phones: Set<Data>) {
        (self.key, self.device, self.standing, self.phones) = (key.own, device, standing, phones)
    }

    /// Empty, and needed: with it only this module takes one apart. Without it an optimised app does so itself, asks for the private `State`, and
    /// doesn't link (Swift 6.4).
    deinit {}

    public var stage: HandOverCoachStage {
        switch state {
        case .waiting, .greeted, .proved: phone.map { .lost(phone: $0) } ?? .waiting
        case .open(let open) where open.isAsking: phone.map { .phoneAsks(phone: $0) } ?? .waiting
        case .open, .closing: phone.map { .connected(phone: $0, allHandedOver: items.allSatisfy { replies[$0.id] != nil }) } ?? .waiting
        case .finished: .finished
        case .ended(let ending, let side): .ended(ending, by: side)
        }
    }

    /// Everything the phone has given no final answer about, also after the end.
    public var unanswered: [HandOverItem] { items.filter { replies[$0.id]?.isFinal != true } }

    private var takesMore: Bool {
        switch state {
        case .waiting, .greeted, .proved, .open: true
        case .closing, .finished, .ended: false
        }
    }

    private var connection: ConnectionMark? {
        switch state {
        case .greeted(let connection, _, _): connection
        case .proved(let greeting, _): greeting.connection
        case .open(let open), .closing(let open, _): open.connection
        case .waiting, .finished, .ended: nil
        }
    }

    /// Takes what happened, at a reading of the clock, and gives back what to do. ``stage`` may have changed.
    public mutating func handle(_ event: HandOverCoachEvent, at now: ContinuousClock.Instant) -> [HandOverCoachAction] {
        let late = lookAtClock(now)
        do throws(HandOverEnding) {
            return try late + take(event, now)
        } catch {
            return late + end(error)
        }
    }

    private mutating func lookAtClock(_ now: ContinuousClock.Instant) -> [HandOverCoachAction] {
        switch state {
        case .greeted(let connection, let number, var clock):
            guard clock.isGood(at: now) else { return sendAway(.noAnswer) }
            state = .greeted(connection, number, clock)
        case .proved(let greeting, var clock):
            guard clock.isGood(at: now) else { return sendAway(.noAnswer) }
            state = .proved(greeting, clock)
        case .open(var open):
            guard !open.isAsking, var underWay = open.underWay else { return [] }
            guard underWay.clock.isGood(at: now) else { return end(.noAnswer) }
            open.underWay = underWay
            state = .open(open)
        case .closing(let open, var clock):
            guard clock.isGood(at: now) else {
                state = .finished
                return [.hangUp(open.connection)]
            }
            state = .closing(open, clock)
        case .waiting, .finished, .ended: break
        }
        return []
    }

    private mutating func take(_ event: HandOverCoachEvent, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverCoachAction] {
        switch event {
        case .connected(let connection):
            guard connection != self.connection else { return [] }
            guard case .waiting = state else { return [.hangUp(connection)] }
            let number = OneTimeNumber()
            state = .greeted(connection, number, Countdown(HandOverWait.hello, from: now))
            return [.send(CoachHandOverMessage.greets(number).bytes, over: connection)]
        case .received(let bytes, let connection):
            guard connection == self.connection else { return [.hangUp(connection)] }
            return try read(bytes, now)
        case .dropped(let connection):
            if connection == self.connection { lose() }
            return []
        case .give(let item):
            guard takesMore, !items.contains(where: { $0.id == item.id }), items.count < Self.mostItems else { return [] }
            items.append(item)
            return goOn(now)
        case .finish: return finish(now)
        case .cancel:
            switch state {
            case .finished, .ended: return []
            default: throw .cancelled
            }
        case .timePassed: return []
        }
    }

    // MARK: Going away, and ending

    private mutating func lose() {
        switch state {
        case .greeted, .proved, .open: state = .waiting
        case .closing: state = .finished
        case .waiting, .finished, .ended: break
        }
    }

    /// Somebody who hasn't proved to be one of the phones can't end anything. They are told why, and the waiting goes on.
    private mutating func sendAway(_ ending: HandOverEnding, tell: Bool = true) -> [HandOverCoachAction] {
        guard let connection else { return [] }
        lastSentAway = ending
        state = .waiting
        return (tell ? [.send(CoachHandOverMessage.stops(ending).bytes, over: connection)] : []) + [.hangUp(connection)]
    }

    private mutating func end(_ ending: HandOverEnding) -> [HandOverCoachAction] {
        let open = connection
        state = .ended(ending, .thisDevice)
        return open.map { [.send(CoachHandOverMessage.stops(ending).bytes, over: $0), .hangUp($0)] } ?? []
    }

    private mutating func finish(_ now: ContinuousClock.Instant) -> [HandOverCoachAction] {
        switch state {
        case .open(let open):
            state = .closing(open, Countdown(HandOverWait.goodbye, from: now))
            return [.send(CoachHandOverMessage.done.bytes, over: open.connection)]
        case .waiting: state = .finished
        case .greeted, .proved:
            let actions = sendAway(.cancelled)
            state = .finished
            return actions
        case .closing, .finished, .ended: break
        }
        return []
    }

    // MARK: Handing over

    /// Sends the next item if nothing is under way, or says once that there are no more.
    private mutating func goOn(_ now: ContinuousClock.Instant) -> [HandOverCoachAction] {
        guard case .open(var open) = state, open.underWay == nil else { return [] }
        let next = unanswered.first { !open.sent.contains($0.id) }
        guard next != nil || !open.saidAllHere else { return [] }
        open.saidAllHere = next == nil
        if let next {
            open.sent.insert(next.id)
            open.underWay = (next.id, Countdown(HandOverWait.reply, from: now))
        }
        state = .open(open)
        return [.send((next.map { .item($0) } ?? CoachHandOverMessage.allHere).bytes, over: open.connection)]
    }

    // MARK: What the phone says

    private mutating func read(_ bytes: Data, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverCoachAction] {
        let message: PhoneHandOverMessage
        do throws(WireFailure) { message = try PhoneHandOverMessage(bytes: bytes) } catch {
            let ending = if case .otherVersion(let theirs) = error { HandOverEnding(theirVersion: theirs) } else { HandOverEnding.outOfTurn }
            return try refuse(ending)
        }
        switch (message, state) {
        case (.answers(let number), .greeted(let connection, let own, _)):
            let greeting = Greeting(connection: connection, coachNumber: own, phoneNumber: number)
            state = .proved(greeting, Countdown(HandOverWait.hello, from: now))
            return [.send(CoachHandOverMessage.proves(signature: try signature(over: greeting)).bytes, over: connection)]
        case (.proves(let bytes, let signature), .proved(let greeting, _)): return try open(greeting, bytes, signature, now)
        case (.stops(let ending), .greeted), (.stops(let ending), .proved): return sendAway(ending, tell: false)
        case (.stops(let ending), _):
            let open = connection
            state = .ended(ending, .theOther)
            return open.map { [.hangUp($0)] } ?? []
        case (.knows(let mark), .open(var open)):
            try hearsKnown(mark, &open)
            if open.isAsking {
                open.isAsking = false
                open.underWay?.clock = Countdown(HandOverWait.reply, from: now)
            }
            state = .open(open)
            return [.phoneKnows(standing)]
        case (.knows(let mark), .closing(var open, let clock)):
            try hearsKnown(mark, &open)
            open.isAsking = false
            state = .closing(open, clock)
            return [.phoneKnows(standing)]
        case (.asks, .open(var open)):
            try hearsQuestion(&open)
            state = .open(open)
            return []
        case (.asks, .closing(var open, let clock)):
            // It crossed with "Finish". The phone hears that next, and says that it keeps nothing.
            try hearsQuestion(&open)
            state = .closing(open, clock)
            return []
        case (.replies(let id, let reply), .open(let open)): return try heard(reply, about: id, open, now)
        case (.replies(let id, let reply), .closing(var open, let clock)):
            try check(reply, about: id, &open)
            state = .closing(open, clock)
            return note(reply, about: id)
        case (.done, .closing(let open, _)):
            state = .finished
            return [.hangUp(open.connection)]
        default: return try refuse(.outOfTurn)
        }
    }

    /// Before a phone has proved who it is, only that caller goes. After, the hand-over ends.
    private mutating func refuse(_ ending: HandOverEnding) throws(HandOverEnding) -> [HandOverCoachAction] {
        switch state {
        case .greeted, .proved: return sendAway(ending)
        default: throw ending
        }
    }

    private func signature(over greeting: Greeting) throws(HandOverEnding) -> Data {
        do throws(PairingEnding) { return try key.sign(greeting.byCoach(key.publicHalf)) } catch { throw .couldNotSign }
    }

    /// The phone's proof. Only then does it hear anything about the coach that isn't in the pairing.
    private mutating func open(_ greeting: Greeting, _ bytes: Data, _ signature: Data, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverCoachAction] {
        guard let theirs = PublicHalf(bytes), theirs.signed(greeting.byPhone(theirs, to: key.publicHalf), by: signature) else { return try refuse(.notGenuine) }
        guard phones.contains(theirs.bytes) else { return try refuse(.unknownPhone) }
        (phone, phones, lastSentAway) = (theirs.bytes, [theirs.bytes], nil)
        state = .open(Open(connection: greeting.connection))
        return [.send(CoachHandOverMessage.standing(standing, from: device).bytes, over: greeting.connection)] + goOn(now)
    }

    private mutating func heard(_ reply: HandOverReply, about id: UUID, _ open: Open, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverCoachAction] {
        var open = open
        try check(reply, about: id, &open)
        state = .open(open)
        return note(reply, about: id) + goOn(now)
    }

    /// The phone says once that it has this very standing, and never names another.
    private func hearsKnown(_ mark: Data, _ open: inout Open) throws(HandOverEnding) {
        guard mark == standing.mark, !open.knows else { throw .outOfTurn }
        open.knows = true
    }

    /// The phone asks before it says anything about the coach or an item.
    private func hearsQuestion(_ open: inout Open) throws(HandOverEnding) {
        guard !open.asks, !open.knows, open.underWay != nil || open.sent.isEmpty else { throw .outOfTurn }
        (open.asks, open.isAsking) = (true, true)
    }

    /// Only the item that is under way may be answered, or one that the trainee still had to decide about.
    private func check(_ reply: HandOverReply, about id: UUID, _ open: inout Open) throws(HandOverEnding) {
        guard open.sent.contains(id), !open.isAsking else { throw .outOfTurn }
        if open.underWay?.id == id { open.underWay = nil } else {
            guard replies[id] == .waiting, reply.isFinal else { throw .outOfTurn }
        }
    }

    /// A final answer stays.
    private mutating func note(_ reply: HandOverReply, about id: UUID) -> [HandOverCoachAction] {
        guard replies[id]?.isFinal != true else { return [] }
        replies[id] = reply
        return [.answered(id, reply)]
    }
}
