import Foundation

/// A name as one device tells it to the other. It is only what someone typed: it proves nothing about who they are.
///
/// It is never changed here, so nil means that it can't be used: too long, with nothing in it that can be seen, or with
/// characters that break a line or turn the direction of what follows.
public struct ShownName: Hashable, Sendable {
    public static let longest = 200

    public let text: String

    public init?(_ text: String) {
        guard (1...Self.longest).contains(text.utf8.count), text.unicodeScalars.contains(where: Self.isSeen) else { return nil }
        for scalar in text.unicodeScalars {
            let kind = scalar.properties
            guard ![.control, .lineSeparator, .paragraphSeparator].contains(kind.generalCategory), !kind.isBidiControl else { return nil }
        }
        self.text = text
    }

    /// Whether a character draws something by itself. An accent, a joiner or a blank with another name doesn't.
    static func isSeen(_ scalar: Unicode.Scalar) -> Bool {
        let kind = scalar.properties, brailleBlank: Unicode.Scalar = "\u{2800}"
        guard !kind.isWhitespace, !kind.isDefaultIgnorableCodePoint, scalar != brailleBlank else { return false }
        return ![.control, .format, .nonspacingMark, .enclosingMark, .spacingMark, .spaceSeparator, .surrogate, .privateUse, .unassigned].contains(kind.generalCategory)
    }

    var bytes: Data { Data(text.utf8) }

    /// By their bytes: Swift calls two spellings of one character equal, and what is signed doesn't.
    public static func == (one: ShownName, other: ShownName) -> Bool { one.bytes == other.bytes }
    public func hash(into hasher: inout Hasher) { hasher.combine(bytes) }
}

/// The four digits that tell coaches apart in Fernlet's list ("coach number" on the screens). Anyone near by can read and repeat
/// them, so they prove nothing. Not the ``SafetyCode``.
public struct ListNumber: Hashable, Sendable {
    public let digits: String

    public init?(_ digits: String) {
        guard Digits.are(digits, 4) else { return nil }
        self.digits = digits
    }

    private init(value: Int) { digits = Digits.of(UInt64(value), 4) }

    /// A new one for each time the coach waits for someone.
    public static func random() -> ListNumber { ListNumber(value: Int.random(in: 0..<10_000)) }

    var bytes: Data { Data(digits.utf8) }
}

/// The six digits both people compare at the end ("safety code" on the screens), worked out by each device from what it
/// saw. Not the ``ListNumber``.
public struct SafetyCode: Hashable, Sendable {
    public let digits: String

    /// - Parameter mark: At least eight bytes, evenly spread.
    init(from mark: Data) { digits = Digits.six(from: mark) }
}

/// Plain digits, with zeros in front.
enum Digits {
    static func are(_ text: String, _ count: Int) -> Bool {
        text.utf8.count == count && text.utf8.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
    }

    /// Six digits that stand for `mark`, which has at least eight bytes, evenly spread.
    static func six(from mark: Data) -> String { of(mark.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) } % 1_000_000, 6) }

    static func of(_ value: UInt64, _ count: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, count - digits.count)) + digits
    }
}

/// What the transport gives two connected devices and nobody else, and neither of them chose: `ProximityHostedPair.binding` in ProximityKit.
///
/// It belongs to the pair and not to one connection: when the two lose each other and find each other again, it is the same. So it doesn't tell
/// something from before a drop apart. In a pairing the coach's throwaway key and the phone's cover are new after a drop, and in a hand-over both
/// numbers are. The app has to say that a connection dropped before it says that the next one is there, and nothing of the old one after that.
///
/// **Everything rests on this.** Someone between the phones has two connections, and so two marks. A mark either end could choose, such as a
/// session name or a number sent in a message, would let them through.
public struct ConnectionMark: Hashable, Sendable {
    public static let length = 32

    let bytes: Data

    public init?(_ bytes: Data) {
        guard bytes.count == Self.length else { return nil }
        self.bytes = Data(bytes)
    }
}
