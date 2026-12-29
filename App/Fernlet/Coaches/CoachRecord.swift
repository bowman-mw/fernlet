import CryptoKit
import FernletCoachPairing
import Foundation

/// A coach this phone is paired with.
///
/// Known by ``coachKey`` and, once they have handed something over, by the id in ``standing``. Never by
/// ``name``: two coaches can have the same one, and a coach can change theirs.
nonisolated struct CoachRecord: Codable, Equatable, Identifiable, Sendable {
    /// This phone's own random id for the record, and the account its key is kept under. It says nothing about the coach.
    let id: UUID
    /// The coach's public signing key, 32 bytes.
    let coachKey: Data
    /// What the coach's device called them at the last pairing. Only drawn.
    var name: String
    /// When they were last paired.
    var pairedAt: Date
    /// What the coach's device last said about them; nil until the first hand-over.
    var standing: CoachStoredStanding?
    /// "Receive plans and recipes" until the coach's id is known. After that only ``CoachLinkReceivingChoices`` counts.
    var isReceivingBeforeKnown = true
    /// What the coach calls this person, a random id of theirs: a link with it is for this phone. Nil until a hand-over said it.
    var address: UUID?
    /// The receiving key that a notice brought and the person typed the number of. It stands beside ``standing``, never in it: which of the two
    /// counts is for `AcceptedKey.current(for:_:)` to say.
    var acceptedKey: CoachStoredKey?
    /// What this phone remembers of the check-ins for them; nil before the first is begun. Never what was in one.
    var checkIns: CoachCheckInMemory?
    /// Which phone the coach was last met on (``CoachBook/currentPhoneMark()``). Another one means a new phone.
    var phoneMark: String

    /// The coach's own id, once known.
    var coachID: UUID? { standing?.value.coach }
}

/// A pairing that isn't saved: the person has to say first whether it is a coach they have. Only in memory, so it is gone with the app.
nonisolated struct CoachHeldPairing: Sendable {
    let record: CoachRecord
    /// The key this phone made for it.
    let key: Curve25519.Signing.PrivateKey
}

/// A `CoachStanding` as it is written in the file. One that breaks the rules can't be read, and with it the
/// whole file: read as "none yet", it would let a removed device back in.
nonisolated struct CoachStoredStanding: Codable, Equatable, Sendable {
    /// The standing.
    let value: CoachStanding

    init(_ value: CoachStanding) { self.value = value }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let marks = try fields.decode([Data].self, forKey: .removedDevices)
        let devices = Set(marks.compactMap(CoachDeviceMark.init))
        guard devices.count == marks.count,
              let value = CoachStanding(coach: try fields.decode(UUID.self, forKey: .coach),
                                        edition: try fields.decode(UInt32.self, forKey: .edition),
                                        receivingKey: try fields.decodeIfPresent(Data.self, forKey: .receivingKey),
                                        removedDevices: devices) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a standing"))
        }
        self.value = value
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(value.coach, forKey: .coach)
        try fields.encode(value.edition, forKey: .edition)
        try fields.encodeIfPresent(value.receivingKey, forKey: .receivingKey)
        try fields.encode(value.removedDevices.map(\.bytes), forKey: .removedDevices)
    }

    /// The file's keys. FROZEN.
    private enum CodingKeys: String, CodingKey { case coach, edition, receivingKey, removedDevices }
}

/// An `AcceptedKey` as it is written in the file, with the coach's key that vouched for it. As with ``CoachStoredStanding``, one that can't be right
/// makes the whole file unreadable: read as "none", check-ins would go on being locked to an older key.
nonisolated struct CoachStoredKey: Codable, Equatable, Sendable {
    /// The key.
    let value: AcceptedKey

    init(_ value: AcceptedKey) { self.value = value }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let signer = try fields.decode(Data.self, forKey: .coachKey)
        guard signer.count == Self.signerBytes, let key = ReceivingKey(try fields.decode(Data.self, forKey: .key)) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a key"))
        }
        value = AcceptedKey(signedBy: signer, coach: try fields.decode(UUID.self, forKey: .coach),
                            edition: try fields.decode(UInt32.self, forKey: .edition), key: key)
    }

    func encode(to encoder: Encoder) throws {
        var fields = encoder.container(keyedBy: CodingKeys.self)
        try fields.encode(value.coachKey, forKey: .coachKey)
        try fields.encode(value.coach, forKey: .coach)
        try fields.encode(value.edition, forKey: .edition)
        try fields.encode(value.key.bytes, forKey: .key)
    }

    private static let signerBytes = 32
    /// The file's keys. FROZEN.
    private enum CodingKeys: String, CodingKey { case coachKey, coach, edition, key }
}

/// Why ``CoachBook`` did nothing. Nothing changed in any of these.
nonisolated enum CoachBookProblem: Error, Equatable, Sendable {
    /// The file is there and can't be read. It is left alone.
    case unreadable
    /// The file could not be written.
    case notWritten
    /// The keychain could not be read, written or cleared.
    case keychain
    /// ``CoachBook/maxCoaches`` are saved already.
    case full
    /// No such record.
    case unknownCoach
    /// The standing or the key names another coach's id, or not the one this coach had.
    case notThisCoach
    /// The standing or the key is older than the saved one.
    case olderStanding
}

/// Whether this phone can still meet a coach, as far as it can tell.
nonisolated enum CoachPhoneState: Equatable, Sendable {
    /// It can.
    case ready
    /// The record came over to a new phone and its key did too. So until the first hand-over here.
    case isOnNewPhone
    /// There is no key here, so the coach has to be paired again.
    case needsPairingAgain
    /// The keychain can't be read right now.
    case cannotTell
}

/// How much has come from one coach.
nonisolated struct CoachReceivedCounts: Equatable, Sendable {
    /// Plans, one sent again counted once.
    var plans = 0
    /// Recipes that are still in the book.
    var recipes = 0
}
