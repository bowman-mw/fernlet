import Foundation

/// What two devices say about files. Both say the same words, each about the files it sends and about those that come.
enum FileWord: Equatable, Sendable {
    // By the device that has the file.
    case offers(HandOverFile)
    case piece(Data, of: UUID, at: Int)
    case takesBack(UUID)
    // By the device it is for.
    /// It has everything before `from`, and the rest may come.
    case wants(UUID, from: Int)
    /// It has saved everything before `upTo`.
    case got(UUID, upTo: Int)
    case replies(UUID, HandOverFileReply)

    /// What stands for each word, added to 0x10 for the phone and 0x90 for the coach's device. **A number here is never changed or used again.**
    private enum Number {
        static let offers: UInt8 = 0, piece: UInt8 = 1, takesBack: UInt8 = 2
        static let wants: UInt8 = 8, got: UInt8 = 9, replies: UInt8 = 10
    }

    /// A file's id and where the piece starts.
    static let pieceHead = WireLength.id + offsetLength
    private static let offsetLength = 4

    var number: UInt8 {
        switch self {
        case .offers: Number.offers
        case .piece: Number.piece
        case .takesBack: Number.takesBack
        case .wants: Number.wants
        case .got: Number.got
        case .replies: Number.replies
        }
    }

    /// Everything after the kind and the length.
    var rest: Data {
        switch self {
        case .offers(let file): file.id.wireBytes + [file.kind.rawValue] + WireBytes.number(file.bytes, in: Self.offsetLength) + file.hash
        case .piece(let bytes, let id, let offset): id.wireBytes + WireBytes.number(offset, in: Self.offsetLength) + bytes
        case .takesBack(let id): id.wireBytes
        case .wants(let id, let offset), .got(let id, let offset): id.wireBytes + WireBytes.number(offset, in: Self.offsetLength)
        case .replies(let id, let reply): id.wireBytes + [reply.wireNumber ?? 0]
        }
    }

    /// - Parameter kinds: What the device that says it may send.
    init(number: UInt8, rest: inout WireReader, kinds: Set<HandOverFile.Kind>) throws(WireFailure) {
        switch number {
        case Number.offers:
            let id = try rest.id()
            guard let kind = HandOverFile.Kind(rawValue: UInt8(truncatingIfNeeded: try rest.number(in: 1))), kinds.contains(kind),
                  let file = HandOverFile(id: id, kind: kind, bytes: try rest.number(in: Self.offsetLength), hash: try rest.take(WireLength.hash)) else { throw .malformed }
            self = .offers(file)
        case Number.piece:
            let id = try rest.id(), offset = try rest.number(in: Self.offsetLength)
            guard (1...HandOverFile.pieceBytes).contains(rest.left) else { throw .malformed }
            self = .piece(try rest.take(rest.left), of: id, at: offset)
        case Number.takesBack: self = .takesBack(try rest.id())
        case Number.wants: self = .wants(try rest.id(), from: try rest.number(in: Self.offsetLength))
        case Number.got: self = .got(try rest.id(), upTo: try rest.number(in: Self.offsetLength))
        case Number.replies:
            let id = try rest.id(), byte = try rest.number(in: 1)
            guard byte > 0, let reply = HandOverFileReply.allCases.first(where: { $0.wireNumber.map(Int.init) == byte }) else { throw .malformed }
            self = .replies(id, reply)
        default: throw .unknownKind
        }
    }
}

extension HandOverFileReply {
    /// **Never changed or used again.** Nil for what one device can only say to its own app.
    var wireNumber: UInt8? {
        switch self {
        case .saved: 1
        case .alreadyHad: 2
        case .notWanted: 3
        case .receivingOff: 4
        case .noRoom: 5
        case .couldNotSave: 6
        case .damaged: 7
        case .cannotOpen: 8
        case .needsUpdate: 9
        case .notGenuine: 10
        case .noKeyYet: 11
        case .takenBack: nil
        }
    }
}

/// One thing that follows from an event about files: something to say to the other device, or something for the app.
enum FileStep: Equatable, Sendable {
    case say(FileWord)
    case app(HandOverFileAction)
}

/// How much goes at once.
enum FileLane {
    /// Files one hand-over sends each way. A longer list goes on at the next meeting.
    static let mostFiles = 100
    /// Offers over one connection, each file that is given again among them. Neither side goes beyond it, or listens beyond it.
    static let mostOffers = 1_000
    /// Pieces that are on their way or not yet saved. It keeps the line full, and it is all that either device has to hold in memory.
    static let mostAtOnce = 4
}
