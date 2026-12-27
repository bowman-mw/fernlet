import Foundation

/// How long each side of a hand-over waits.
enum HandOverWait {
    /// For a device to answer the next step of the hello.
    static let hello = Duration.seconds(10)
    /// For the first word of a coach's device that the phone has just connected to.
    static let greeting = Duration.seconds(30)
    /// For the phone to say something about an item: that it is saved, or that the trainee has to decide.
    static let reply = Duration.seconds(60)
    /// For the phone to say goodbye.
    static let goodbye = Duration.seconds(5)
}

/// What happens on the trainee's phone in a hand-over.
public enum HandOverPhoneEvent: Sendable {
    /// It is connected to a coach's device. Straight after a pairing the coach may still be saying who this is, so then the phone waits as long
    /// as it takes.
    case connected(ConnectionMark, afterPairing: Bool)
    /// Bytes as they came.
    case received(Data, over: ConnectionMark)
    case dropped(ConnectionMark)
    /// What came of ``HandOverPhoneAction/keep(_:)``.
    case kept, couldNotKeep
    /// What became of an item, for ``HandOverPhoneAction/take(_:)``: at once, if only ``HandOverReply/waiting``, and later the final answer.
    case replies(UUID, HandOverReply)
    case cancel
    /// To be sent every second or so while connected.
    case timePassed
}

/// What Fernlet has to do, in this order.
public enum HandOverPhoneAction: Equatable, Sendable {
    case send(Data, over: ConnectionMark)
    case hangUp(ConnectionMark)
    /// Save this with the coach, in place of what is there. The app answers with ``HandOverPhoneEvent/kept`` or ``HandOverPhoneEvent/couldNotKeep``.
    case keep(CoachStanding)
    /// Read this item, and save it or ask the trainee. The app answers with ``HandOverPhoneEvent/replies(_:_:)``.
    case take(HandOverItem)
}

/// What the phone's screen shows.
public enum HandOverPhoneStage: Equatable, Sendable {
    case connecting
    /// The coach's device has proved who it is. `everythingIsHere` once it says there is nothing more for now.
    case connected(everythingIsHere: Bool)
    case lost
    /// The coach finished. What the trainee still has to decide stays with them.
    case finished
    case ended(HandOverEnding, by: PairingSide)
}

/// A coach as the phone has saved them.
public struct KnownCoach: Equatable, Sendable {
    /// ``PairedCoach/key``.
    public let key: Data
    /// Nil until the first hand-over.
    public let standing: CoachStanding?

    public init(key: Data, standing: CoachStanding?) { (self.key, self.standing) = (key, standing) }
}

/// The trainee's side of a hand-over: the rules alone, without a radio or a store. It can't be copied, as ``PhoneSide`` can't.
public struct HandOverPhone: ~Copyable, Sendable {
    /// With the coach, who has proved it.
    private struct Open {
        let connection: ConnectionMark
        /// The app hasn't said anything about it yet, and until then nothing else may come.
        var underWay: UUID?
        /// Every item that came over this connection, and the last word on it.
        var came: [UUID: HandOverReply?] = [:]
        var everythingIsHere = false
    }

    /// How far it has come over the connection there is now.
    private enum State {
        case ready
        /// Nil waits without an end.
        case greeting(ConnectionMark, Countdown?)
        case checking(Greeting, Countdown)
        /// This phone has proved who it is as well, and hears first how the coach stands.
        case proved(ConnectionMark, Countdown)
        case open(Open)
        case lost
        case finished
        case ended(HandOverEnding, PairingSide)
    }

    private let coachKey: PublicHalf?
    private let key: OwnKey
    /// What this phone has saved, or is about to.
    private var standing: CoachStanding?
    /// The one the app is saving now.
    private var keeping: CoachStanding?
    private var state = State.ready

    /// - Parameters:
    ///   - coach: The coach the trainee picked, or was paired with just now.
    ///   - key: The key this phone made for that coach.
    public init(coach: KnownCoach, key: PhoneLastingKey) {
        (coachKey, standing, self.key) = (PublicHalf(coach.key), coach.standing, key.own)
    }

    public var stage: HandOverPhoneStage {
        switch state {
        case .ready, .greeting, .checking, .proved: .connecting
        case .open(let open): .connected(everythingIsHere: open.everythingIsHere)
        case .lost: .lost
        case .finished: .finished
        case .ended(let ending, let side): .ended(ending, by: side)
        }
    }

    private var connection: ConnectionMark? {
        switch state {
        case .greeting(let connection, _), .proved(let connection, _): connection
        case .checking(let greeting, _): greeting.connection
        case .open(let open): open.connection
        case .ready, .lost, .finished, .ended: nil
        }
    }

    /// Takes what happened, at a reading of the clock, and gives back what to do. ``stage`` may have changed.
    public mutating func handle(_ event: HandOverPhoneEvent, at now: ContinuousClock.Instant) -> [HandOverPhoneAction] {
        do throws(HandOverEnding) {
            try lookAtClock(now)
            return try take(event, now)
        } catch {
            return end(error)
        }
    }

    private mutating func lookAtClock(_ now: ContinuousClock.Instant) throws(HandOverEnding) {
        switch state {
        case .greeting(let connection, .some(var clock)):
            guard clock.isGood(at: now) else { throw .noAnswer }
            state = .greeting(connection, clock)
        case .checking(let greeting, var clock):
            guard clock.isGood(at: now) else { throw .noAnswer }
            state = .checking(greeting, clock)
        case .proved(let connection, var clock):
            guard clock.isGood(at: now) else { throw .noAnswer }
            state = .proved(connection, clock)
        default: break
        }
    }

    private mutating func take(_ event: HandOverPhoneEvent, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverPhoneAction] {
        switch event {
        case .connected(let connection, let afterPairing):
            guard connection != self.connection else { return [] }
            switch state {
            case .ready, .lost: state = .greeting(connection, afterPairing ? nil : Countdown(HandOverWait.greeting, from: now))
            default: return [.hangUp(connection)]
            }
            return []
        case .received(let bytes, let connection):
            guard connection == self.connection else { return [.hangUp(connection)] }
            return try hear(try read(bytes), now)
        case .dropped(let connection):
            if connection == self.connection { state = .lost }
            return []
        case .kept: return kept()
        case .couldNotKeep:
            keeping = nil
            return []
        case .replies(let id, let reply): return say(reply, about: id)
        case .cancel:
            switch state {
            case .finished, .ended: return []
            default: throw .cancelled
            }
        case .timePassed: return []
        }
    }

    private mutating func end(_ ending: HandOverEnding) -> [HandOverPhoneAction] {
        let open = connection
        state = .ended(ending, .thisDevice)
        return open.map { [.send(PhoneHandOverMessage.stops(ending).bytes, over: $0), .hangUp($0)] } ?? []
    }

    // MARK: What Fernlet says

    /// The coach's device is told only of what is saved.
    private mutating func kept() -> [HandOverPhoneAction] {
        guard let saved = keeping else { return [] }
        (standing, keeping) = (saved, nil)
        guard case .open(let open) = state else { return [] }
        return [.send(PhoneHandOverMessage.knows(saved.mark).bytes, over: open.connection)]
    }

    /// An answer about something that didn't come over this connection goes nowhere: the coach's device gives the item again next time.
    private mutating func say(_ reply: HandOverReply, about id: UUID) -> [HandOverPhoneAction] {
        guard case .open(var open) = state, let last = open.came[id] else { return [] }
        guard last == nil || last == .waiting && reply.isFinal else { return [] }
        open.came[id] = .some(reply)
        if open.underWay == id { open.underWay = nil }
        state = .open(open)
        return [.send(PhoneHandOverMessage.replies(id, reply).bytes, over: open.connection)]
    }

    // MARK: What the coach's device says

    /// Nothing long is read from somebody who hasn't proved to be the coach.
    private func read(_ bytes: Data) throws(HandOverEnding) -> CoachHandOverMessage {
        let isProven = if case .open = state { true } else if case .proved = state { true } else { false }
        do throws(WireFailure) {
            return try CoachHandOverMessage(bytes: bytes, most: isProven ? HandOverWire.longestMessage : HandOverWire.mostBeforeProof)
        } catch {
            if case .otherVersion(let theirs) = error { throw HandOverEnding(theirVersion: theirs) }
            throw .outOfTurn
        }
    }

    private mutating func hear(_ message: CoachHandOverMessage, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverPhoneAction] {
        switch (message, state) {
        case (.greets(let theirs), .greeting(let connection, _)):
            let own = OneTimeNumber()
            state = .checking(Greeting(connection: connection, coachNumber: theirs, phoneNumber: own), Countdown(HandOverWait.hello, from: now))
            return [.send(PhoneHandOverMessage.answers(own).bytes, over: connection)]
        case (.proves(let signature), .checking(let greeting, _)): return try prove(greeting, signature, now)
        case (.standing(let theirs, let device), .proved(let connection, _)):
            let news = try look(at: theirs, from: device)
            state = .open(Open(connection: connection))
            return news ?? [.send(PhoneHandOverMessage.knows(theirs.mark).bytes, over: connection)]
        case (.item(let item), .open(var open)):
            guard open.underWay == nil, open.came[item.id] == nil, open.came.count < HandOverCoach.mostItems else { throw .outOfTurn }
            open.came[item.id] = .some(nil)
            (open.underWay, open.everythingIsHere) = (item.id, false)
            state = .open(open)
            return [.take(item)]
        case (.allHere, .open(var open)) where open.underWay == nil && !open.everythingIsHere:
            open.everythingIsHere = true
            state = .open(open)
            return []
        case (.done, .open(let open)):
            state = .finished
            return [.send(PhoneHandOverMessage.done.bytes, over: open.connection)]
        case (.stops(let ending), _):
            let open = connection
            state = .ended(ending, .theOther)
            return open.map { [.hangUp($0)] } ?? []
        default: throw .outOfTurn
        }
    }

    /// Only once the coach's device has proved to have the coach's key does this phone say who it is.
    private mutating func prove(_ greeting: Greeting, _ signature: Data, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverPhoneAction] {
        guard let coachKey, coachKey.signed(greeting.byCoach(coachKey), by: signature) else { throw .notGenuine }
        let own: Data
        do throws(PairingEnding) { own = try key.sign(greeting.byPhone(key.publicHalf, to: coachKey)) } catch { throw .couldNotSign }
        state = .proved(greeting.connection, Countdown(HandOverWait.hello, from: now))
        return [.send(PhoneHandOverMessage.proves(key: key.publicHalf.bytes, signature: own).bytes, over: greeting.connection)]
    }

    /// What to do about how the coach stands now: save it if it is newer, nothing if this phone has something newer, and nil if it has the same.
    /// A device the coach took off is refused, whether this phone knew it before or hears it now.
    private mutating func look(at theirs: CoachStanding, from device: CoachDeviceMark) throws(HandOverEnding) -> [HandOverPhoneAction]? {
        guard standing.map({ $0.coach == theirs.coach }) ?? true else { throw .notGenuine }
        guard standing?.removedDevices.contains(device) != true, !theirs.removedDevices.contains(device) else { throw .removedDevice }
        guard let standing else { return keep(theirs) }
        if standing == theirs { return nil }
        return theirs.replaces(standing) ? keep(theirs) : []
    }

    private mutating func keep(_ standing: CoachStanding) -> [HandOverPhoneAction] {
        keeping = standing
        return [.keep(standing)]
    }
}
