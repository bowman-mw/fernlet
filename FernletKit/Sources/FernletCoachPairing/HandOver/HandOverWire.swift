import Foundation

/// How large a message of a hand-over may be. Both apps give ProximityKit's session ``longestMessage`` as its limit.
public enum HandOverWire {
    /// The most one message has: an item with the largest document. A piece of a file is smaller.
    public static let longestMessage = WireFrame.headLength + itemHead + HandOverItem.mostBytes
    /// An item's id and kind.
    static let itemHead = WireLength.id + 1
    /// Until the other device has proved who it is.
    static let mostBeforeProof = 1_024

    fileprivate static func bytes(_ kind: UInt8, _ rest: Data...) -> Data {
        WireFrame.bytes(.handOver, version: HandOverVersion.current, kind: kind, rest.reduce(Data(), +))
    }

    fileprivate static func frame(_ bytes: Data, most: Int) throws(WireFailure) -> WireFrame {
        try WireFrame(bytes, of: .handOver, version: HandOverVersion.current, most: most)
    }
}

/// What stands for each message. The phone's are below 0x80 and the coach's above. ``FileWord`` has 0x10 to 0x1F and 0x90 to 0x9F for itself, and
/// 0x20 to 0x2F and 0xA0 to 0xAF are free. **A number here is never changed or used again.**
private enum HandOverKind {
    static let answers: UInt8 = 0x01, phoneProves: UInt8 = 0x02, knows: UInt8 = 0x03, replies: UInt8 = 0x04, asks: UInt8 = 0x05, hasAddress: UInt8 = 0x06, phoneDone: UInt8 = 0x0E, phoneStops: UInt8 = 0x0F
    static let greets: UInt8 = 0x81, coachProves: UInt8 = 0x82, standing: UInt8 = 0x83, item: UInt8 = 0x84, allHere: UInt8 = 0x85, address: UInt8 = 0x86
    static let coachDone: UInt8 = 0x8E, coachStops: UInt8 = 0x8F
    /// Where the words about files start, and how many numbers they have.
    static let phoneFiles: UInt8 = 0x10, coachFiles: UInt8 = 0x90, forFiles: UInt8 = 0x10

    /// The word's own number if `kind` is one about files that starts at `base`.
    static func fileNumber(_ kind: UInt8, from base: UInt8) -> UInt8? { (base..<base + forFiles).contains(kind) ? kind - base : nil }
}

/// What the coach's device sends in a hand-over.
enum CoachHandOverMessage: Equatable, Sendable {
    /// The first word of a hand-over: a number, and nothing about who it is.
    case greets(OneTimeNumber)
    /// The coach's lasting key signs the connection and both numbers.
    case proves(signature: Data)
    /// Only to a phone that has proved who it is.
    case standing(CoachStanding, from: CoachDeviceMark)
    /// What this coach calls the trainee whose phone this is. Only to a phone that has proved who it is, and once.
    case address(UUID)
    case item(HandOverItem)
    case file(FileWord)
    /// There is nothing more for now.
    case allHere
    case done
    case stops(HandOverEnding)

    var bytes: Data {
        switch self {
        case .greets(let number): HandOverWire.bytes(HandOverKind.greets, number.bytes)
        case .proves(let signature): HandOverWire.bytes(HandOverKind.coachProves, signature)
        case .standing(let standing, let device): HandOverWire.bytes(HandOverKind.standing, device.bytes, standing.wireBytes)
        case .address(let id): HandOverWire.bytes(HandOverKind.address, id.wireBytes)
        case .file(let word): HandOverWire.bytes(HandOverKind.coachFiles + word.number, word.rest)
        case .item(let item): HandOverWire.bytes(HandOverKind.item, item.id.wireBytes, Data([item.kind.rawValue]), item.document)
        case .allHere: HandOverWire.bytes(HandOverKind.allHere)
        case .done: HandOverWire.bytes(HandOverKind.coachDone)
        case .stops(let ending): HandOverWire.bytes(HandOverKind.coachStops, Data([ending.wireNumber]))
        }
    }

    /// What the coach's device may send.
    static let files: Set<HandOverFile.Kind> = [.coachVideo, .clip]

    init(bytes: Data, most: Int) throws(WireFailure) {
        var frame = try HandOverWire.frame(bytes, most: most)
        if let number = HandOverKind.fileNumber(frame.kind, from: HandOverKind.coachFiles) {
            self = .file(try FileWord(number: number, rest: &frame.rest, kinds: Self.files))
            try frame.rest.end()
            return
        }
        switch frame.kind {
        case HandOverKind.greets: self = .greets(try frame.rest.oneTimeNumber())
        case HandOverKind.coachProves: self = .proves(signature: try frame.rest.take(WireLength.signature))
        case HandOverKind.standing:
            guard let device = CoachDeviceMark(try frame.rest.take(CoachDeviceMark.length)) else { throw .malformed }
            self = .standing(try frame.rest.standing(), from: device)
        case HandOverKind.item:
            let id = try frame.rest.id()
            guard let kind = HandOverItem.Kind(rawValue: UInt8(truncatingIfNeeded: try frame.rest.number(in: 1))),
                  let item = HandOverItem(id: id, kind: kind, document: try frame.rest.take(frame.rest.left)) else { throw .malformed }
            self = .item(item)
        case HandOverKind.address: self = .address(try frame.rest.id())
        case HandOverKind.allHere: self = .allHere
        case HandOverKind.coachDone: self = .done
        case HandOverKind.coachStops: self = .stops(try frame.rest.handOverEnding())
        default: throw .unknownKind
        }
        try frame.rest.end()
    }
}

/// What the phone sends in a hand-over.
enum PhoneHandOverMessage: Equatable, Sendable {
    /// A number of its own, and nothing about who it is.
    case answers(OneTimeNumber)
    /// The phone's lasting key signs the connection, both numbers and the coach's key. It goes only to who has proved to be the coach.
    case proves(key: Data, signature: Data)
    /// The standing that is saved on this phone, by its mark.
    case knows(Data)
    /// The id this coach calls the trainee by is saved on this phone.
    case hasAddress(UUID)
    case replies(UUID, HandOverReply)
    /// It has the id in the standing under another key, and asks the trainee whether this is the same coach. Yes is ``knows(_:)``, once that is
    /// saved, and no is ``HandOverEnding/notKept``.
    case asks
    case file(FileWord)
    case done
    case stops(HandOverEnding)

    var bytes: Data {
        switch self {
        case .answers(let number): HandOverWire.bytes(HandOverKind.answers, number.bytes)
        case .proves(let key, let signature): HandOverWire.bytes(HandOverKind.phoneProves, key, signature)
        case .knows(let mark): HandOverWire.bytes(HandOverKind.knows, mark)
        case .hasAddress(let id): HandOverWire.bytes(HandOverKind.hasAddress, id.wireBytes)
        case .file(let word): HandOverWire.bytes(HandOverKind.phoneFiles + word.number, word.rest)
        case .replies(let id, let reply): HandOverWire.bytes(HandOverKind.replies, id.wireBytes, Data([reply.wireNumber]))
        case .asks: HandOverWire.bytes(HandOverKind.asks)
        case .done: HandOverWire.bytes(HandOverKind.phoneDone)
        case .stops(let ending): HandOverWire.bytes(HandOverKind.phoneStops, Data([ending.wireNumber]))
        }
    }

    /// What the phone may send.
    static let files: Set<HandOverFile.Kind> = [.checkIn]

    init(bytes: Data, most: Int) throws(WireFailure) {
        var frame = try HandOverWire.frame(bytes, most: most)
        if let number = HandOverKind.fileNumber(frame.kind, from: HandOverKind.phoneFiles) {
            self = .file(try FileWord(number: number, rest: &frame.rest, kinds: Self.files))
            try frame.rest.end()
            return
        }
        switch frame.kind {
        case HandOverKind.answers: self = .answers(try frame.rest.oneTimeNumber())
        case HandOverKind.phoneProves: self = .proves(key: try frame.rest.take(WireLength.key), signature: try frame.rest.take(WireLength.signature))
        case HandOverKind.knows: self = .knows(try frame.rest.take(WireLength.hash))
        case HandOverKind.hasAddress: self = .hasAddress(try frame.rest.id())
        case HandOverKind.replies: self = .replies(try frame.rest.id(), try frame.rest.reply())
        case HandOverKind.asks: self = .asks
        case HandOverKind.phoneDone: self = .done
        case HandOverKind.phoneStops: self = .stops(try frame.rest.handOverEnding())
        default: throw .unknownKind
        }
        try frame.rest.end()
    }
}

// MARK: The parts

extension CoachStanding {
    /// The id, the edition, whether there is a receiving key and the key, how many devices were removed and each one.
    var wireBytes: Data {
        let key = receivingKey.map { Data([1]) + $0 } ?? Data([0])
        return coach.wireBytes + WireBytes.number(Int(edition), in: 4) + key + WireBytes.number(removedDevices.count, in: 1) + removedDevices.reduce(Data()) { $0 + $1.bytes }
    }
}

extension UUID {
    var wireBytes: Data {
        let all = uuid
        return Data([all.0, all.1, all.2, all.3, all.4, all.5, all.6, all.7, all.8, all.9, all.10, all.11, all.12, all.13, all.14, all.15])
    }
}

extension WireReader {
    mutating func id() throws(WireFailure) -> UUID {
        let all = [UInt8](try take(WireLength.id))
        guard all.count == WireLength.id else { throw .malformed }
        return UUID(uuid: (all[0], all[1], all[2], all[3], all[4], all[5], all[6], all[7], all[8], all[9], all[10], all[11], all[12], all[13], all[14], all[15]))
    }

    /// One standing has one spelling: the devices have to be in order, each of them once.
    fileprivate mutating func standing() throws(WireFailure) -> CoachStanding {
        let coach = try id(), edition = try number(in: 4)
        let hasKey = try number(in: 1)
        guard hasKey <= 1 else { throw .malformed }
        let key = hasKey == 1 ? try take(ReceivingKey.length) : nil
        let count = try number(in: 1)
        guard count <= CoachStanding.mostRemoved else { throw .malformed }
        var devices: [CoachDeviceMark] = []
        for _ in 0..<count {
            guard let device = CoachDeviceMark(try take(CoachDeviceMark.length)), devices.last.map({ $0 < device }) ?? true else { throw .malformed }
            devices.append(device)
        }
        guard let standing = CoachStanding(coach: coach, edition: UInt32(clamping: edition), receivingKey: key, removedDevices: Set(devices)) else { throw .malformed }
        return standing
    }

    fileprivate mutating func reply() throws(WireFailure) -> HandOverReply {
        let byte = try number(in: 1)
        guard let reply = HandOverReply.allCases.first(where: { Int($0.wireNumber) == byte }) else { throw .malformed }
        return reply
    }

    fileprivate mutating func handOverEnding() throws(WireFailure) -> HandOverEnding {
        let byte = try number(in: 1)
        guard let ending = HandOverEnding.allCases.first(where: { Int($0.wireNumber) == byte }) else { throw .malformed }
        return ending
    }
}

extension HandOverReply {
    /// **Never changed or used again.**
    fileprivate var wireNumber: UInt8 {
        switch self {
        case .saved: 1
        case .waiting: 2
        case .leftOut: 3
        case .alreadyHad: 4
        case .receivingOff: 5
        case .noRoom: 6
        case .couldNotSave: 7
        case .needsUpdate: 8
        case .cannotRead: 9
        }
    }
}

extension HandOverEnding {
    /// **Never changed or used again.**
    fileprivate var wireNumber: UInt8 {
        switch self {
        case .cancelled: 1
        case .notGenuine: 2
        case .outOfTurn: 3
        case .thisIsTooOld: 4
        case .otherIsTooOld: 5
        case .noAnswer: 6
        case .unknownPhone: 7
        case .removedDevice: 8
        case .couldNotSign: 9
        case .notKept: 10
        }
    }
}
