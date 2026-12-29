import Foundation

/// Which of the two things a coach's device and a phone say to each other.
public enum CoachWireProtocol: UInt8, Sendable {
    /// Pairing: ``CoachSide`` and ``PhoneSide``. "P".
    case pairing = 0x50
    /// A hand-over: ``HandOverCoach`` and ``HandOverPhone``. "H".
    case handOver = 0x48

    /// Which one `message` says it belongs to, by its first three bytes. Nil for anything else. It proves nothing: it only says which side to
    /// give the bytes to.
    public init?(of message: Data) {
        let start = [UInt8](message.prefix(WireFrame.start.count + 1))
        guard start.count == WireFrame.start.count + 1, Array(start.dropLast()) == WireFrame.start, let which = start.last else { return nil }
        self.init(rawValue: which)
    }
}

/// Why bytes aren't a message. It holds nothing of what they said.
public enum WireFailure: Error, Equatable, Sendable {
    /// They don't start as a message of this protocol does.
    case notThisProtocol
    /// Another version wrote them. Nothing after the version was read.
    case otherVersion(Int)
    /// More than a message of this protocol may have. Nothing of them was read.
    case tooLong
    /// A kind this version doesn't know, or one that the other side sends.
    case unknownKind
    /// Too short, too long for what it holds, or holding something that can't be.
    case malformed
}

/// One message on the wire. The first five bytes stay as they are in every version, so that any two versions can tell each other apart:
///
///     [0x46 0x43 "FC"] [protocol: 0x50 pairing, 0x48 hand-over] [version: 2 bytes]
///     [kind: 1 byte] [length of the rest: 4 bytes] [the rest]
///
/// Numbers have their largest byte first.
struct WireFrame {
    static let start: [UInt8] = [0x46, 0x43]
    /// What stands before the rest.
    static let headLength = 10

    let kind: UInt8
    var rest: WireReader

    /// The frame in `bytes`, all of them and nothing after.
    ///
    /// - Parameter most: The most bytes a message may have now. It is looked at before anything else.
    init(_ bytes: Data, of kindOfTalk: CoachWireProtocol, version: Int, most: Int) throws(WireFailure) {
        guard bytes.count <= most else { throw .tooLong }
        var reader = WireReader(bytes)
        guard try reader.take(Self.start.count) == Data(Self.start), try reader.number(in: 1) == Int(kindOfTalk.rawValue) else { throw .notThisProtocol }
        let theirs = try reader.number(in: 2)
        guard theirs > 0 else { throw .malformed }
        guard theirs == version else { throw .otherVersion(theirs) }
        kind = UInt8(truncatingIfNeeded: try reader.number(in: 1))
        guard try reader.number(in: 4) == reader.left else { throw .malformed }
        rest = reader
    }

    static func bytes(_ kindOfTalk: CoachWireProtocol, version: Int, kind: UInt8, _ rest: Data...) -> Data {
        let all = rest.reduce(Data(), +)
        return Data(start) + [kindOfTalk.rawValue] + WireBytes.number(version, in: 2) + [kind] + WireBytes.number(all.count, in: 4) + all
    }
}

/// Numbers as bytes, the largest first.
enum WireBytes {
    static func number(_ value: Int, in count: Int) -> Data {
        let bits = UInt64(clamping: value)
        return Data((0..<count).reversed().map { UInt8(truncatingIfNeeded: bits >> UInt64($0 * 8)) })
    }
}

/// Takes bytes from the front, and never more than there are.
struct WireReader {
    private var bytes: Data

    init(_ bytes: Data) { self.bytes = bytes }

    var left: Int { bytes.count }

    mutating func take(_ count: Int) throws(WireFailure) -> Data {
        guard count >= 0, count <= bytes.count else { throw .malformed }
        let taken = Data(bytes.prefix(count))
        bytes = bytes.dropFirst(count)
        return taken
    }

    /// At most four bytes, so that it always fits.
    mutating func number(in count: Int) throws(WireFailure) -> Int {
        guard (1...4).contains(count) else { throw .malformed }
        return try take(count).reduce(0) { $0 << 8 | Int($1) }
    }

    /// Everything has to have been read: a message with something after it isn't one.
    func end() throws(WireFailure) {
        guard bytes.isEmpty else { throw .malformed }
    }
}
