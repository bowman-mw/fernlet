import Foundation

/// The news of a coach's new receiving key, for a trainee they don't meet. It goes as a link, and one is the same for every trainee.
///
///     [0x46 0x4B "FK"] [version: 2 bytes] [coach's id: 16] [edition: 4] [the new key: 1,216] [signature: 64]
///
/// By itself it changes nothing. ``answer(for:accepted:)`` says whether it is from the coach this phone knows, and only the right ``KeyNumber``, typed by the
/// trainee, turns it into an ``AcceptedKey``.
public struct NewKeyNotice: Equatable, Sendable {
    /// Of these bytes, and of what the ``KeyNumber`` is worked out from.
    static let version = 1
    static let start: [UInt8] = [0x46, 0x4B]
    static let length = start.count + 2 + WireLength.id + 4 + ReceivingKey.length + WireLength.signature

    /// Why some bytes aren't a notice.
    public enum Unreadable: Error, Equatable, Sendable {
        case notANotice
        case needsUpdate
    }

    /// Why none could be made.
    public enum NotMade: Error, Equatable, Sendable {
        case noReceivingKey
        case couldNotSign
    }

    /// What a phone makes of a notice.
    public enum Answer: Equatable, Sendable {
        /// It is from this coach and new. The trainee types the six digits that the coach tells them.
        case askForNumber
        /// This phone has this very key already, and nobody types anything. The app saves `save` if there is one, in the place of what it had: the coach
        /// said the key again with a higher edition, and one of their devices that never heard of it must not bring an older key back.
        case alreadyHas(save: AcceptedKey?)
        /// This phone has something newer.
        case isOld
        /// It isn't from this coach: another id, or not signed with the key this phone knows them by.
        case notFromThisCoach
    }

    /// Whom it says it is from. Nothing proves it before ``answer(for:accepted:)``.
    public let coach: UUID
    public let edition: UInt32
    public let receivingKey: ReceivingKey
    private let signature: Data

    /// The notice of what `standing` says now. The coach's app raises the edition when it makes the key, as for any standing.
    public init(of standing: CoachStanding, signedBy key: CoachLastingKey) throws(NotMade) {
        guard let new = standing.receivingKey.flatMap(ReceivingKey.init) else { throw .noReceivingKey }
        (coach, edition, receivingKey) = (standing.coach, standing.edition, new)
        do throws(PairingEnding) { signature = try key.own.sign(Self.text(coach, edition, new)) } catch { throw .couldNotSign }
    }

    /// The notice in `bytes`, all of them.
    public init(_ bytes: Data) throws(Unreadable) {
        guard bytes.count <= Self.length else { throw .notANotice }
        var reader = WireReader(bytes)
        do throws(WireFailure) {
            guard try reader.take(Self.start.count) == Data(Self.start) else { throw .malformed }
            let version = try reader.number(in: 2)
            guard version > 0 else { throw .malformed }
            guard version == Self.version else { throw .otherVersion(version) }
            (coach, edition) = (try reader.id(), UInt32(clamping: try reader.number(in: 4)))
            guard let key = ReceivingKey(try reader.take(ReceivingKey.length)) else { throw .malformed }
            (receivingKey, signature) = (key, try reader.take(WireLength.signature))
            try reader.end()
        } catch {
            if case .otherVersion = error { throw .needsUpdate }
            throw .notANotice
        }
    }

    public var bytes: Data {
        Data(Self.start) + WireBytes.number(Self.version, in: 2) + coach.wireBytes + WireBytes.number(Int(edition), in: 4) + receivingKey.bytes + signature
    }

    private static func text(_ coach: UUID, _ edition: UInt32, _ key: ReceivingKey) -> PairingText {
        PairingText(.newKey, version: version).adding(coach.wireBytes, WireBytes.number(Int(edition), in: 4), key.bytes)
    }

    // MARK: On the phone

    /// - Parameters:
    ///   - known: The coach with the id in ``coach``, as this phone has saved them. One who has never handed anything over has no id here yet, and then
    ///     no notice is theirs.
    ///   - accepted: What an earlier notice brought, or nil if there was none. It has to be said, or an older notice would pass for a new one.
    public func answer(for known: KnownCoach, accepted: AcceptedKey?) -> Answer {
        guard let standing = known.standing, standing.coach == coach, let signer = PublicHalf(known.key),
              signer.signed(Self.text(coach, edition, receivingKey), by: signature) else { return .notFromThisCoach }
        let current = AcceptedKey.newest(standing, accepted, signedBy: known.key)
        if current.key == receivingKey {
            return .alreadyHas(save: edition > current.edition ? AcceptedKey(signedBy: known.key, coach: coach, edition: edition, key: receivingKey) : nil)
        }
        // Two of the coach's devices may each have made the same edition. Then the trainee's number decides.
        return edition >= current.edition ? .askForNumber : .isOld
    }

    /// The key to save beside the standing, if the trainee typed the coach's number and ``answer(for:accepted:)`` still asks for it. Nil otherwise,
    /// and then nothing changes.
    public func accept(typed: String, for known: KnownCoach, accepted: AcceptedKey?) -> AcceptedKey? {
        guard answer(for: known, accepted: accepted) == .askForNumber, let signer = PublicHalf(known.key),
              KeyNumber(signer: signer, coach: coach, key: receivingKey).isSame(as: typed) else { return nil }
        return AcceptedKey(signedBy: known.key, coach: coach, edition: edition, key: receivingKey)
    }
}

/// A receiving key this phone took from a ``NewKeyNotice``.
///
/// It is saved beside the ``CoachStanding`` and never in it: a notice doesn't say which devices the coach took off, and the next hand-over still has
/// to tell. ``current(for:_:)`` says which of the two counts.
public struct AcceptedKey: Equatable, Sendable {
    /// The coach's signing key that vouched for it. Once the coach was paired again with a new one, this counts no more.
    public let coachKey: Data
    public let coach: UUID
    public let edition: UInt32
    public let key: ReceivingKey

    /// From what this phone saved of one, or what a notice brought. Nothing that came from anywhere else belongs in here.
    public init(signedBy coachKey: Data, coach: UUID, edition: UInt32, key: ReceivingKey) {
        (self.coachKey, self.coach, self.edition, self.key) = (coachKey, coach, edition, key)
    }

    /// The key a check-in is locked to now: what the coach said in person, unless a notice brought one that is at least as new. At the same edition the
    /// notice counts, because the trainee heard its number from the coach. Nil while the coach has none.
    public static func current(for coach: KnownCoach, _ accepted: AcceptedKey?) -> ReceivingKey? {
        coach.standing.flatMap { newest($0, accepted, signedBy: coach.key).key }
    }

    static func newest(_ standing: CoachStanding, _ accepted: AcceptedKey?, signedBy coachKey: Data) -> (edition: UInt32, key: ReceivingKey?) {
        guard let accepted, accepted.coachKey == coachKey, accepted.coach == standing.coach, accepted.edition >= standing.edition else {
            return (standing.edition, standing.receivingKey.flatMap(ReceivingKey.init))
        }
        return (accepted.edition, accepted.key)
    }
}
