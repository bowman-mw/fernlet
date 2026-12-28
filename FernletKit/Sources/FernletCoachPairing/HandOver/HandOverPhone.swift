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
    /// This standing is saved, for ``HandOverPhoneAction/keep(_:)``. It may come late, even after a lost connection.
    case kept(CoachStanding)
    /// This one couldn't be saved.
    case couldNotKeep(CoachStanding)
    /// What became of an item, for ``HandOverPhoneAction/take(_:)``: at once, if only ``HandOverReply/waiting``, and later the final answer.
    case replies(UUID, HandOverReply)
    /// A file to send, which is a check-in, or the app's answer about one that is sent or comes.
    case file(HandOverFileEvent)
    /// This id is saved, for ``HandOverPhoneAction/keepAddress(_:)``. If it couldn't be, the app says nothing, and hears it again next time.
    case keptAddress(UUID)
    /// The trainee's answer to ``HandOverPhoneAction/ask(_:)``: it is the coach with this id.
    case isSameCoach(UUID)
    /// It isn't, or they can't tell.
    case isAnotherCoach(UUID)
    case cancel
    /// To be sent every second or so while connected.
    case timePassed
}

/// What Fernlet has to do, in this order.
public enum HandOverPhoneAction: Equatable, Sendable {
    case send(Data, over: ConnectionMark)
    case hangUp(ConnectionMark)
    /// Save this with the coach, in place of what is there. Several are saved in the order they come. The app answers each with
    /// ``HandOverPhoneEvent/kept(_:)`` or ``HandOverPhoneEvent/couldNotKeep(_:)``.
    case keep(CoachStanding)
    /// Read this item, and save it or ask the trainee. The app answers with ``HandOverPhoneEvent/replies(_:_:)``.
    /// The same item doesn't come twice while the app has said nothing about it, not even after a lost connection.
    case take(HandOverItem)
    /// Save this with the coach, in place of what is there: the id they call this trainee by. A link with it is for this phone.
    /// It comes after ``keep(_:)`` has been answered, and at every hand-over until it is saved.
    case keepAddress(UUID)
    /// Something to do for a file. A coach's video or a clip comes after everything else.
    case file(HandOverFileAction)
    /// Ask the trainee whether this is their coach with this id, whom the phone has under another key. Until they say yes the coach who was paired
    /// isn't that coach, and nothing of theirs is taken. After yes comes ``keep(_:)``, which then puts the new key and this standing in the place of
    /// the old ones, all or nothing.
    case ask(UUID)
}

/// What the phone's screen shows.
public enum HandOverPhoneStage: Equatable, Sendable {
    case connecting
    /// The coach's device has proved who it is. `everythingIsHere` once it says there is nothing more for now.
    case connected(everythingIsHere: Bool)
    /// The trainee has to say whether this is their coach with this id, or said yes and it is being saved.
    case asking(UUID)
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
    /// The ids of all the other coaches this phone has. A coach says their own id, and nothing proves it, so one that belongs to
    /// somebody else here is never just taken.
    ///
    /// A coach who made a new key and was paired again comes with the id the phone has under the old key. The rules ask the trainee then
    /// (``HandOverPhoneAction/ask(_:)``), so Fernlet leaves no id out.
    public let otherCoaches: Set<UUID>
    /// What this coach calls the trainee, as ``HandOverPhoneAction/keepAddress(_:)`` said. Nil before the first hand-over that said it, which
    /// for a phone paired by an earlier version is its next one.
    public let address: UUID?

    public init(key: Data, standing: CoachStanding?, otherCoaches: Set<UUID>, address: UUID? = nil) {
        (self.key, self.standing, self.otherCoaches, self.address) = (key, standing, otherCoaches, address)
    }
}

/// The trainee's side of a hand-over: the rules alone, without a radio or a store. It can't be copied, as ``PhoneSide`` can't.
public struct HandOverPhone: ~Copyable, Sendable {
    /// With the coach, who has proved it.
    private struct Open {
        let connection: ConnectionMark
        /// How the coach stands, as the device on this connection says.
        let said: CoachStanding
        /// The app hasn't said anything about it yet, and until then nothing else may come.
        var underWay: UUID?
        /// Every item that came over this connection, and the last word on it.
        var came: [UUID: HandOverReply?] = [:]
        var everythingIsHere = false
        /// The trainee hasn't answered yet whether this is a coach the phone has.
        var isAsking = false
        /// What came before their answer was saved.
        var held: HandOverItem?
        var heldFile: HandOverFile?
        /// What the coach's device calls the trainee, and whether the app has it already.
        var address: UUID?, isAddressDone = false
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
    private var otherCoaches: Set<UUID>
    /// What this phone has saved.
    private var standing: CoachStanding?
    /// The newest one the app is still saving. It counts already: a slow save must not let an older one, or a removed device, in between.
    private var keeping: CoachStanding?
    /// The trainee said that this is a coach the phone has, and the app is still putting the new key in place. Without it there is no pairing.
    private var isReplacing = false
    /// Items the app has said nothing about yet, whichever connection they came over.
    private var withApp: Set<UUID> = []
    /// What this phone has saved as the coach's id for the trainee.
    private var address: UUID?
    private var sender = FileSender(kinds: PhoneHandOverMessage.files), receiver = FileReceiver()
    private var state = State.ready

    /// - Parameters:
    ///   - coach: The coach the trainee picked, or was paired with just now.
    ///   - key: The key this phone made for that coach.
    public init(coach: KnownCoach, key: PhoneLastingKey) {
        (coachKey, standing, otherCoaches, self.key) = (PublicHalf(coach.key), coach.standing, coach.otherCoaches, key.own)
        address = coach.address
    }

    /// Empty, and needed: with it only this module takes one apart. Without it an optimised app does so itself, asks for the private `State`, and
    /// doesn't link (Swift 6.4).
    deinit {}

    public var stage: HandOverPhoneStage {
        switch state {
        case .ready, .greeting, .checking, .proved: .connecting
        case .open(let open) where open.isAsking || isReplacing: .asking(open.said.coach)
        case .open(let open): .connected(everythingIsHere: open.everythingIsHere)
        case .lost: .lost
        case .finished: .finished
        case .ended(let ending, let side): .ended(ending, by: side)
        }
    }

    /// Every check-in the coach's device has said nothing final about, also after the end.
    public var unansweredFiles: [HandOverFile] { sender.unanswered }
    /// The file that is going, and the one that is coming.
    public var sending: HandOverFileProgress? { sender.progress }
    public var receiving: HandOverFileProgress? { receiver.progress }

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
        case .open:
            guard sender.isInTime(at: now), receiver.isInTime(at: now) else { throw .noAnswer }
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
            guard connection == self.connection else { return [] }
            state = isAsking ? .ended(.notKept, .thisDevice) : .lost
            sender.drop()
            receiver.drop()
            return []
        case .kept(let saved): return kept(saved) + goOn(now)
        case .keptAddress(let id): return keptAddress(id)
        case .file(let event): return hear(event, now)
        case .couldNotKeep(let lost): return try couldNotKeep(lost)
        case .isSameCoach(let coach): return isSame(coach)
        case .isAnotherCoach(let coach):
            guard isAsking, said?.coach == coach else { return [] }
            throw .notKept
        case .replies(let id, let reply): return say(reply, about: id)
        case .cancel:
            switch state {
            case .finished, .ended: return []
            default: throw isAsking ? .notKept : .cancelled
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

    /// The coach's device is told only of what is saved, and only if that is what it said itself.
    private mutating func kept(_ saved: CoachStanding) -> [HandOverPhoneAction] {
        if keeping == saved { keeping = nil }
        guard standing.map({ saved.coach == $0.coach && saved.replaces($0) }) ?? true else { return [] }
        (standing, isReplacing) = (saved, false)
        let held = takeHeld()
        guard case .open(let open) = state, open.said == saved else { return held }
        return [.send(PhoneHandOverMessage.knows(saved.mark).bytes, over: open.connection)] + held
    }

    /// A coach the phone has goes on under what is saved. For one with a new key nothing is, and then there is no pairing.
    private mutating func couldNotKeep(_ lost: CoachStanding) throws(HandOverEnding) -> [HandOverPhoneAction] {
        guard keeping == lost else { return [] }
        keeping = nil
        guard isReplacing else { return [] }
        isReplacing = false
        switch state {
        case .finished, .ended: return []
        default: throw .notKept
        }
    }

    /// The question is open on the connection there is now.
    private var isAsking: Bool { if case .open(let open) = state { open.isAsking } else { false } }
    private var said: CoachStanding? { if case .open(let open) = state { open.said } else { nil } }

    /// The new key is a new beginning: how the coach stands now counts, whatever the phone had under the old one.
    private mutating func isSame(_ coach: UUID) -> [HandOverPhoneAction] {
        guard case .open(var open) = state, open.isAsking, open.said.coach == coach else { return [] }
        open.isAsking = false
        state = .open(open)
        otherCoaches.remove(coach)
        isReplacing = true
        return keep(open.said)
    }

    /// What waited until it was saved who this is.
    private mutating func takeHeld() -> [HandOverPhoneAction] {
        guard case .open(var open) = state else { return [] }
        let item = open.held
        open.held = nil
        state = .open(open)
        return lookAtAddress() + (item.map { withApp.insert($0.id).inserted ? [.take($0)] : [] } ?? [])
    }

    /// Whether nothing is sent or taken yet, because the trainee hasn't said who this is, or it isn't saved.
    private var isUnsure: Bool { isAsking || isReplacing }

    /// Has the app save the id, unless this phone has it already.
    private mutating func lookAtAddress() -> [HandOverPhoneAction] {
        guard case .open(var open) = state, !isUnsure, let said = open.address, !open.isAddressDone else { return [] }
        // The standing first: without it there is no coach to save this with.
        guard standing != nil, keeping == nil else { return [] }
        open.isAddressDone = true
        state = .open(open)
        guard address == said else { return [.keepAddress(said)] }
        return [.send(PhoneHandOverMessage.hasAddress(said).bytes, over: open.connection)]
    }

    private mutating func keptAddress(_ id: UUID) -> [HandOverPhoneAction] {
        guard address != id else { return [] }
        address = id
        guard case .open(let open) = state, open.address == id, open.isAddressDone else { return [] }
        return [.send(PhoneHandOverMessage.hasAddress(id).bytes, over: open.connection)]
    }

    // MARK: Files

    /// What Fernlet says about files. Before it is connected, and after the end, a check-in can still be given or taken back.
    private mutating func hear(_ event: HandOverFileEvent, _ now: ContinuousClock.Instant) -> [HandOverPhoneAction] {
        let steps = FileDesk.take(event, &sender, &receiver, now)
        guard case .open(let open) = state else { return steps.compactMap { if case .app(let action) = $0 { .file(action) } else { nil } } }
        return actions(steps, over: open.connection) + goOn(now)
    }

    /// Offers the next check-in once it is sure who this is.
    private mutating func goOn(_ now: ContinuousClock.Instant) -> [HandOverPhoneAction] {
        guard case .open(var open) = state, !isUnsure else { return [] }
        var steps: [FileStep] = []
        if let file = open.heldFile {
            open.heldFile = nil
            state = .open(open)
            steps = [.app(.look(file))]
        }
        return actions(steps + sender.goOn(now), over: open.connection)
    }

    private func actions(_ steps: [FileStep], over connection: ConnectionMark) -> [HandOverPhoneAction] {
        steps.map { step in
            switch step {
            case .say(let word): .send(PhoneHandOverMessage.file(word).bytes, over: connection)
            case .app(let action): .file(action)
            }
        }
    }

    /// While it isn't sure who this is, the app isn't asked about a file. Nothing of one comes until it has answered.
    private mutating func hear(_ word: FileWord, _ now: ContinuousClock.Instant) throws(HandOverEnding) -> [HandOverPhoneAction] {
        let steps = try FileDesk.hear(word, &sender, &receiver, now)
        guard case .open(var open) = state else { return [] }
        if case .offers = word { open.everythingIsHere = false }
        let isUnsure = isUnsure
        for case .app(.look(let file)) in steps where isUnsure { open.heldFile = file }
        for case .app(.takenBack) in steps { open.heldFile = nil }
        state = .open(open)
        return isUnsure ? [] : actions(steps, over: open.connection) + goOn(now)
    }

    /// An answer about something that didn't come over this connection goes nowhere: the coach's device gives the item again next time.
    private mutating func say(_ reply: HandOverReply, about id: UUID) -> [HandOverPhoneAction] {
        withApp.remove(id)
        // One that is held goes to the app after the yes, and only what is said then counts.
        guard case .open(var open) = state, open.held?.id != id, let last = open.came[id] else { return [] }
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
            if try isQuestion(theirs, from: device) {
                state = .open(Open(connection: connection, said: theirs, isAsking: true))
                return [.send(PhoneHandOverMessage.asks.bytes, over: connection), .ask(theirs.coach)]
            }
            let news = try look(at: theirs, from: device)
            state = .open(Open(connection: connection, said: theirs))
            return (news ?? [.send(PhoneHandOverMessage.knows(theirs.mark).bytes, over: connection)]) + goOn(now)
        case (.address(let id), .open(var open)):
            guard open.address == nil else { throw .outOfTurn }
            open.address = id
            state = .open(open)
            return lookAtAddress()
        case (.file(let word), .open): return try hear(word, now)
        case (.item(let item), .open(var open)):
            guard open.underWay == nil, open.came[item.id] == nil, open.came.count < HandOverCoach.mostItems else { throw .outOfTurn }
            open.came[item.id] = .some(nil)
            (open.underWay, open.everythingIsHere) = (item.id, false)
            let isEarly = open.isAsking || isReplacing
            if isEarly { open.held = item }
            state = .open(open)
            guard !isEarly else { return [] }
            return withApp.insert(item.id).inserted ? [.take(item)] : []
        case (.allHere, .open(var open)) where open.underWay == nil && receiver.isIdle && !open.everythingIsHere:
            open.everythingIsHere = true
            state = .open(open)
            return []
        case (.done, .open) where isAsking: throw .notKept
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

    /// Whether the trainee has to say first who this is: a coach whose id isn't known yet says one that the phone has under another key. One
    /// whose id is known can't become somebody else.
    private func isQuestion(_ theirs: CoachStanding, from device: CoachDeviceMark) throws(HandOverEnding) -> Bool {
        guard otherCoaches.contains(theirs.coach) else { return false }
        guard standing == nil, keeping == nil else { throw .notGenuine }
        guard !theirs.removedDevices.contains(device) else { throw .removedDevice }
        return true
    }

    /// What to do about how the coach stands now: save it if it is newer, nothing if this phone has something newer or is saving the same, and
    /// nil if it has the same. A device the coach took off is refused, whether this phone knew it before or hears it now.
    private mutating func look(at theirs: CoachStanding, from device: CoachDeviceMark) throws(HandOverEnding) -> [HandOverPhoneAction]? {
        guard !theirs.removedDevices.contains(device) else { throw .removedDevice }
        guard let newest = keeping ?? standing else { return keep(theirs) }
        guard newest.coach == theirs.coach else { throw .notGenuine }
        guard !newest.removedDevices.contains(device) else { throw .removedDevice }
        if theirs == newest { return keeping == nil ? nil : [] }
        return theirs.replaces(newest) ? keep(theirs) : []
    }

    private mutating func keep(_ standing: CoachStanding) -> [HandOverPhoneAction] {
        keeping = standing
        return [.keep(standing)]
    }
}
