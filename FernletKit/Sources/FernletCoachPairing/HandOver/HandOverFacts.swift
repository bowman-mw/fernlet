import CryptoKit
import Foundation

/// The version of the hand-over's rules and bytes. As with ``PairingVersion``, both devices must have the same one.
///
/// 1 had plans, recipes and the coach's standing. 2 has files, check-ins, copies, the trainee's id and a real receiving key as well.
public enum HandOverVersion {
    public static let current = 2
}

/// What a signed or hashed text of a hand-over is for. **A word here is never changed.**
enum HandOverUse: String, CaseIterable {
    case coachProves = "coach-proves"
    case phoneProves = "phone-proves"
    /// Worked out, never signed.
    case standing = "standing"
}

/// What both devices know once each has sent its number. Both numbers are new for every connection, because the mark isn't: it stays
/// the same when two devices that lost each other connect again.
struct Greeting: Equatable, Sendable {
    let connection: ConnectionMark
    let coachNumber: OneTimeNumber, phoneNumber: OneTimeNumber

    /// What the coach's lasting key signs. It doesn't say which phone, because the coach's device doesn't know yet.
    func byCoach(_ coachKey: PublicHalf) -> PairingText { text(.coachProves).adding(coachKey.bytes) }

    /// What the phone's lasting key signs.
    func byPhone(_ phoneKey: PublicHalf, to coachKey: PublicHalf) -> PairingText { text(.phoneProves).adding(coachKey.bytes, phoneKey.bytes) }

    private func text(_ use: HandOverUse) -> PairingText {
        PairingText(use, version: HandOverVersion.current).adding(connection.bytes, coachNumber.bytes, phoneNumber.bytes)
    }
}

/// Stands for one of the coach's own devices. The coach's app chooses the 32 bytes, always the same for one device.
public struct CoachDeviceMark: Hashable, Comparable, Sendable {
    public static let length = 32

    public let bytes: Data

    public init?(_ bytes: Data) {
        guard bytes.count == Self.length else { return nil }
        self.bytes = Data(bytes)
    }

    public static func < (one: CoachDeviceMark, other: CoachDeviceMark) -> Bool { one.bytes.lexicographicallyPrecedes(other.bytes) }
}

/// What a trainee's phone keeps about the coach beside their key: who they are, where check-ins go, and which of the coach's devices no longer
/// count. The coach's device says it at every hand-over, so that a new receiving key or a removed device is told in person by itself.
public struct CoachStanding: Equatable, Sendable {
    /// More than a coach takes off in years. The coach's app leaves the oldest out.
    public static let mostRemoved = 64

    /// The coach's stable id. The phone knows a coach by this and by the key, never by a name.
    public let coach: UUID
    /// One higher each time the coach changes something in here, on whichever device: when the receiving key is made or replaced, and when a
    /// device is taken off. Nothing else raises it.
    ///
    /// Two devices that hadn't heard of each other may make the same edition with different things in it. The device that finds out makes one more, higher
    /// than both, with the newest key and every device that was taken off.
    public let edition: UInt32
    /// The public key that check-ins are locked to, ``ReceivingKey/bytes``. Nil while the coach has none.
    public let receivingKey: Data?
    /// In one order, so that the same standing is always the same bytes.
    public let removedDevices: [CoachDeviceMark]

    /// Nil when the key isn't a ``ReceivingKey`` or there are too many devices.
    public init?(coach: UUID, edition: UInt32, receivingKey: Data?, removedDevices: Set<CoachDeviceMark>) {
        guard receivingKey.map({ ReceivingKey($0) != nil }) ?? true, removedDevices.count <= Self.mostRemoved else { return nil }
        (self.coach, self.edition, self.receivingKey) = (coach, edition, receivingKey.map { Data($0) })
        self.removedDevices = removedDevices.sorted()
    }

    /// Stands for all of it. The phone answers with it, so the coach's device knows what the phone has.
    var mark: Data { PairingText(.standing, version: HandOverVersion.current).adding(wireBytes).hash }

    /// The higher edition counts. Two devices that each made the same edition give two standings, and then the larger mark counts, so that every
    /// phone ends up with the same one.
    func replaces(_ other: CoachStanding) -> Bool {
        edition == other.edition ? other.mark.lexicographicallyPrecedes(mark) : edition > other.edition
    }
}

/// A plan, a recipe or a copy on its way to the phone, small enough for one message.
public struct HandOverItem: Equatable, Sendable {
    /// What it is. The same bytes as in a text link.
    public enum Kind: UInt8, Sendable {
        case plan = 0x50, recipe = 0x52
        /// What the trainee gets of their own: a ``CopyDocument``. Its clips follow as files. There is no text link for one.
        case copy = 0x43
    }

    /// The largest document that fits in one message.
    public static let mostBytes = 240 * 1_024

    /// The id of the document. The phone knows by it that it has something already, so handing over the same thing again keeps it.
    public let id: UUID
    public let kind: Kind
    /// For a plan or a recipe the document of a text link, as `CoachLinkDocuments` writes and reads it, and for a copy what
    /// ``CopyDocument/data()`` makes. The hand-over doesn't look inside.
    public let document: Data

    /// Nil when the document is empty or too large.
    public init?(id: UUID, kind: Kind, document: Data) {
        guard (1...Self.mostBytes).contains(document.count) else { return nil }
        (self.id, self.kind, self.document) = (id, kind, Data(document))
    }
}

/// What became of an item on the trainee's phone.
public enum HandOverReply: Hashable, CaseIterable, Sendable {
    case saved
    /// The trainee has to decide something first. The only answer that another may follow.
    case waiting
    /// The trainee said no to it.
    case leftOut
    case alreadyHad
    /// The trainee switched off getting plans and recipes from this coach.
    case receivingOff
    case noRoom
    case couldNotSave
    /// It was made for a newer Fernlet.
    case needsUpdate
    /// It can't be read, or isn't from this coach.
    case cannotRead

    /// Whether nothing more comes about this item.
    public var isFinal: Bool { self != .waiting }
}

/// Why a hand-over stopped before it was finished.
///
/// The other device can say any of these, true or not.
public enum HandOverEnding: Error, Hashable, CaseIterable, Sendable {
    case cancelled
    /// A signature or a key that isn't right, or another id than the one this coach had.
    case notGenuine
    /// Not what should come now, or nothing that can be read.
    case outOfTurn
    /// This app is the older one.
    case thisIsTooOld
    /// The other app is the older one.
    case otherIsTooOld
    /// The other device didn't answer in time.
    case noAnswer
    /// The phone isn't one that this hand-over is for.
    case unknownPhone
    /// The coach took that device of theirs off.
    case removedDevice
    case couldNotSign
    /// The phone had to ask whether this is a coach it knows, and keeps nothing of the pairing: the trainee said no or closed the question,
    /// or it couldn't be saved. The coach's app may take the phone off again.
    case notKept

    init(theirVersion: Int) { self = theirVersion > HandOverVersion.current ? .thisIsTooOld : .otherIsTooOld }
}
