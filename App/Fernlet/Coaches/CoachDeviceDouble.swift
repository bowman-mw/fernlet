#if DEBUG
import CryptoKit
import FernletCoachPairing
import Foundation

/// DEBUG-only: the coach's device at the other end of a ``CoachMeetingDouble``. It runs the real rules, ``CoachSide`` for a pairing and then
/// ``HandOverCoach`` over the same connection, and saves what a coach's app would save.
///
/// What the coach does is a call (``accept()``, ``decline()``, ``theyMatch()``, ``give(_:)``, ``finish()``…), or happens by itself with ``isWilling``.
@MainActor final class CoachDeviceDouble {
    private static let mostAtOnce = 32

    /// As the radio lists it.
    let name: ShownName, number: ListNumber
    /// The coach's lasting key. A test that wants a coach who is already saved puts its public half in the record.
    let key: Curve25519.Signing.PrivateKey
    let device: CoachDeviceMark
    /// What the next hand-over says of the coach.
    var standing: CoachStanding
    /// Says yes to whoever asks and "They match" as soon as there is a code to compare.
    var isWilling: Bool
    /// Whether this device can save a phone that was paired.
    var savesPhones = true
    /// Another version of the rules, written into everything this device sends. The first five bytes of a message are the same in every version.
    var speaksVersion: UInt16?

    /// The public keys of the phones this device knows.
    private(set) var phones: Set<Data> = []
    /// What the hand-over brings, also one that hasn't begun.
    private(set) var items: [HandOverItem] = []
    /// The files it hands over after the items, and what is in them.
    private(set) var files: [(file: HandOverFile, content: Data)] = []
    /// How much of each file went out, over every connection.
    private(set) var bytesSent: [UUID: Int] = [:]
    /// Files whose first piece goes out wrong once.
    var damagesOnce: Set<UUID> = []
    /// The check-ins that came whole, and what there is of the others.
    private(set) var checkIns: [UUID: Data] = [:]
    private var checkInParts: [HandOverFile: Data] = [:]
    /// What this device says to a check-in before any of it comes. Nil takes it.
    var refusesCheckIns: HandOverFileReply?
    /// What this coach calls the trainee, whichever phone it is with.
    var trainee = UUID()
    /// The id a phone said it has saved for its owner.
    private(set) var phoneHasAddress: UUID?
    /// The standing a phone said it has saved.
    private(set) var phoneKnows: CoachStanding?
    /// The row this device is listed as. Nil while it is with a phone, holds the place for one, or is done.
    private(set) var listing: CoachListing?

    /// The clock of the rules, before ``letTimePass(_:)``. A test that waits for things to arrive stops it, or a machine that is slow for
    /// longer than a step may take ends the hand-over.
    var clock: () -> ContinuousClock.Instant = { .now }

    /// Set by the radio.
    var onSend: ((Data) -> Void)?, onHangUp: (() -> Void)?, onListing: (() -> Void)?

    private var side: CoachSide?
    private var handOver: HandOverCoach?
    private var connection: ConnectionMark?
    private var hasSaidYes = false
    private var timesListed = 0
    /// How far this device's clock was put forward.
    private var ahead = Duration.zero

    /// A coach whom no phone knows, unless a test gives the key of one who is saved. Nil when the rules don't take the name or the number.
    ///
    /// - Parameter standing: Without one, a new coach id in its first edition.
    init?(name: String = "Sam", number: String = "4821", key: Curve25519.Signing.PrivateKey = .init(), standing: CoachStanding? = nil, isWilling: Bool = false) {
        guard let name = ShownName(name), let number = ListNumber(number), let device = CoachDeviceMark(Self.randomBytes()),
              let standing = standing ?? CoachStanding(coach: UUID(), edition: 1, receivingKey: nil, removedDevices: []) else { return nil }
        (self.name, self.number, self.key, self.device) = (name, number, key, device)
        (self.standing, self.isWilling) = (standing, isWilling)
    }

    // MARK: What the coach does

    /// "Pair with a trainee": lists this device, for a phone it doesn't know.
    func waitForNewPhone() {
        side = CoachSide(name: name, key: CoachLastingKey(key), listNumber: number)
        handOver = nil
        hasSaidYes = false
        relist()
    }

    /// Lists this device for a hand-over with the phones it knows.
    func waitForKnownPhone() {
        side = nil
        hasSaidYes = false
        startHandOver(with: phones)
        relist()
    }

    /// Knows a phone from an earlier pairing.
    ///
    /// - Parameter phoneKey: The public half of the key that phone has for this coach.
    func know(_ phoneKey: Data) { phones.insert(phoneKey) }

    /// Yes, or no, to the phone that asks.
    func accept() { if case .someoneAsks(_, let id) = stage { pairing(.accept(id)) } }
    func decline() { if case .someoneAsks(_, let id) = stage { pairing(.decline(id)) } }
    func showNewCode() { pairing(.showNewCode) }
    func theyMatch() { if let safetyCode { pairing(.theyMatch(safetyCode)) } }
    func theyAreDifferent() { pairing(.theyAreDifferent) }

    /// Hands something over, now or as soon as a phone is there.
    func give(_ item: HandOverItem) {
        items.append(item)
        handingOver(.give(item))
    }

    /// Hands over a file, now or as soon as a phone is there. Nil when the rules don't take it.
    @discardableResult func give(_ content: Data, as kind: HandOverFile.Kind, id: UUID = UUID()) -> HandOverFile? {
        guard let file = HandOverFile(id: id, kind: kind, bytes: content.count, hash: Data(SHA256.hash(data: content))) else { return nil }
        files.removeAll { $0.file.id == id }
        files.append((file, content))
        handingOver(.file(.give(file)))
        return file
    }

    /// "Finish".
    func finish() { handingOver(.finish) }

    /// Stops whatever is going on, and is listed no more.
    func cancel() {
        if handOver == nil { pairing(.cancel) } else { handingOver(.cancel) }
        relist()
    }

    /// Puts this device's clock forward. The code on the screen runs out after five minutes.
    func letTimePass(_ time: Duration) {
        ahead += time
        if handOver == nil { pairing(.timePassed) } else { handingOver(.timePassed) }
    }

    // MARK: What the coach's screen shows

    /// Nil when there is no pairing.
    var stage: CoachStage? { side?.stage }
    /// Nil before a hand-over.
    var handOverStage: HandOverCoachStage? { handOver?.stage }
    /// What the phone last said of each item.
    var replies: [UUID: HandOverReply] { handOver?.replies ?? [:] }
    /// What the phone said of each file.
    var fileReplies: [UUID: HandOverFileReply] { handOver?.fileReplies ?? [:] }
    /// The text of the code on the screen, for the phone's camera.
    var codeText: CodeText? { if case .showingCode(let text) = stage { text } else { nil } }
    /// The six digits on the screen.
    var safetyCode: SafetyCode? { if case .comparing(let code, _) = stage { code } else { nil } }

    // MARK: What the radio tells

    /// Whether only the phone that was here can come back.
    var keepsThePlace: Bool {
        if let handOverStage {
            switch handOverStage {
            case .lost, .connected, .phoneAsks: return true
            case .waiting: return hasSaidYes
            case .finished, .ended: return false
            }
        }
        if case .ended = stage { return false }
        return hasSaidYes
    }

    func called(over mark: ConnectionMark) {
        connection = mark
        relist()
        if handOver == nil { pairing(.called(mark)) } else { handingOver(.connected(mark)) }
    }

    func heard(_ bytes: Data, over mark: ConnectionMark) {
        if handOver != nil, CoachWireProtocol(of: bytes) != .pairing { handingOver(.received(bytes, over: mark)) } else { pairing(.received(bytes, over: mark)) }
    }

    func lost(_ mark: ConnectionMark) {
        connection = nil
        if side != nil { pairing(.dropped(mark)) }
        if handOver != nil { handingOver(.dropped(mark)) }
        relist()
    }

    // MARK: Inside

    private var now: ContinuousClock.Instant { clock() + ahead }

    /// Gives the pairing rules one event, and then whatever follows from it on this device.
    private func pairing(_ first: CoachEvent) {
        var events = [first]
        for _ in 0..<Self.mostAtOnce {
            if events.isEmpty, let own = willingAnswer { events.append(own) }
            guard !events.isEmpty else { break }
            let event = events.removeFirst()
            if case .accept = event { hasSaidYes = true }
            for action in side?.handle(event, at: now) ?? [] {
                switch action {
                case .send(let message, _): send(message.bytes)
                case .hangUp: hangUp()
                case .save(let phone): events.append(save(phone))
                case .takeBack(let phone): phones.remove(phone.key)
                }
            }
        }
        if case .paired(let phone) = stage, handOver == nil, let connection {
            startHandOver(with: [phone.key])
            handingOver(.connected(connection))
        }
    }

    private var willingAnswer: CoachEvent? {
        guard isWilling else { return nil }
        return switch stage {
        case .someoneAsks(_, let id): .accept(id)
        case .comparing(let code, saidSameHere: false): .theyMatch(code)
        default: nil
        }
    }

    private func save(_ phone: PairedPhone) -> CoachEvent {
        guard savesPhones else { return .couldNotSave }
        return .saved(wasNew: phones.insert(phone.key).inserted)
    }

    private func startHandOver(with phones: Set<Data>) {
        handOver = HandOverCoach(key: CoachLastingKey(key), device: device, standing: standing, phones: Dictionary(uniqueKeysWithValues: phones.map { ($0, trainee) }))
        for item in items { handingOver(.give(item)) }
        for (file, _) in files { handingOver(.file(.give(file))) }
    }

    /// Gives the hand-over's rules one event, and then the answers to what they ask about files.
    private func handingOver(_ first: HandOverCoachEvent) {
        var events = [first]
        for _ in 0..<Self.mostAtOnce {
            guard !events.isEmpty else { return }
            for action in handOver?.handle(events.removeFirst(), at: now) ?? [] {
                switch action {
                case .send(let bytes, _): send(bytes)
                case .hangUp: hangUp()
                case .phoneKnows(let standing): phoneKnows = standing
                case .phoneHasAddress(let id): phoneHasAddress = id
                case .file(let action): if let answer = answer(to: action) { events.append(.file(answer)) }
                case .answered: break
                }
            }
        }
    }

    private func answer(to action: HandOverFileAction) -> HandOverFileEvent? {
        switch action {
        case .read(let file, let offset, let count):
            guard let content = files.first(where: { $0.file == file })?.content else { return .takeBack(file.id) }
            var piece = Data(content.dropFirst(offset).prefix(count))
            bytesSent[file.id, default: 0] += piece.count
            if damagesOnce.remove(file.id) != nil, let last = piece.indices.last { piece[last] ^= 0xFF }
            return .read(piece, of: file.id, from: offset)
        case .look(let file):
            if let refusesCheckIns { return .replies(file.id, refusesCheckIns) }
            return checkIns[file.id] == nil ? .has(file.id, bytes: checkInParts[file]?.count ?? 0) : .replies(file.id, .alreadyHad)
        case .write(let bytes, let file, let offset):
            checkInParts[file] = Data((checkInParts[file] ?? Data()).prefix(offset)) + bytes
            return .wrote(file.id, upTo: offset + bytes.count)
        case .check(let file): return .hashed(file.id, Data(SHA256.hash(data: checkInParts[file] ?? Data())))
        case .take(let file):
            checkIns[file.id] = checkInParts.removeValue(forKey: file)
            return .replies(file.id, .saved)
        case .discard(let file), .takenBack(let file): checkInParts[file] = nil
        case .answered: break
        }
        return nil
    }

    private func send(_ bytes: Data) {
        guard let speaksVersion, bytes.count > 5 else {
            onSend?(bytes)
            return
        }
        onSend?(bytes.prefix(3) + [UInt8(speaksVersion >> 8), UInt8(speaksVersion & 0xFF)] + bytes.dropFirst(5))
    }

    private func hangUp() {
        connection = nil
        onHangUp?()
        relist()
    }

    /// Lists this device if it waits for somebody new to call. Each listing has an id of its own.
    private func relist() {
        let isOpen = connection == nil && !keepsThePlace && (stage == .waitingForPhone || handOverStage == .waiting)
        guard isOpen != (listing != nil) else { return }
        timesListed += 1
        listing = isOpen ? CoachListing(id: "coach \(timesListed)", name: name.text, number: number.digits) : nil
        onListing?()
    }

    /// 32 bytes that nobody chose, for a mark.
    static func randomBytes() -> Data { Data((0..<ConnectionMark.length).map { _ in UInt8.random(in: .min ... .max) }) }
}
#endif
