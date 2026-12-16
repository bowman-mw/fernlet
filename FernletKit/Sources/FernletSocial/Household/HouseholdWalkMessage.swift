// HouseholdWalkMessage.swift
// FernletSocial/Household
//
// Household step 4c, "walks together" (Household-4c-Walks-Build-Design-2026-12-15, section 2): the one body the
// `fernlet.household.walk.v1` token carries between two phones linked directly in a hangout, and the values the
// walk exchange hands the app. The body says only that a walk is open, is over, or was joined: an opaque walk id
// and when it started, never a place, a route, a distance, a kind of walk or a name. Its spelling (`k`, `w`, `s` and
// the three kinds) is wire, so it never localizes.

import Foundation

/// One walk message: `{"k":"offer"|"over"|"join","w":"<32 lowercase hex>","s":<start, ms since 1970>}`, at most
/// ``maxBytes`` bytes, with exactly those three keys. Anything else is refused by ``decoded(from:)``.
public nonisolated struct HouseholdWalkMessage: Equatable, Sendable, Encodable {

    /// The most bytes a walk message may be, either way.
    public static let maxBytes = 256
    /// The length of a walk id in hex characters (16 random bytes).
    public static let walkIDLength = 32

    /// What a walk message says. Its raw values are wire tokens.
    public enum Kind: String, Sendable, CaseIterable {
        /// A walk just started, which the person it is sent to may join.
        case offer
        /// That walk is over (ended, or full), so its offer goes.
        case over
        /// The sender joined the recipient's walk.
        case join
    }

    /// What it says.
    public let kind: Kind
    /// The walk's id: 32 lowercase hex characters.
    public let walk: String
    /// When the walk started, in whole milliseconds since 1970; never negative.
    public let startMilliseconds: Int64

    /// A message; nil when the walk id is not 32 lowercase hex characters or the start is negative.
    ///
    /// - Parameters:
    ///   - kind: What it says.
    ///   - walk: The walk's id.
    ///   - startMilliseconds: When the walk started, in milliseconds since 1970.
    public init?(kind: Kind, walk: String, startMilliseconds: Int64) {
        guard Self.isWalkID(walk), startMilliseconds >= 0 else { return nil }
        self.kind = kind
        self.walk = walk
        self.startMilliseconds = startMilliseconds
    }

    /// A message for a walk that started at `startedAt` (before 1970 counts as 1970).
    ///
    /// - Parameters:
    ///   - kind: What it says.
    ///   - walk: The walk's id.
    ///   - startedAt: When the walk started.
    init?(kind: Kind, walk: String, startedAt: Date) {
        let milliseconds = (startedAt.timeIntervalSince1970 * 1000).rounded(.down)
        guard milliseconds.isFinite, milliseconds < Double(Int64.max) else { return nil }
        self.init(kind: kind, walk: walk, startMilliseconds: max(0, Int64(milliseconds)))
    }

    /// When the walk started.
    public var startedAt: Date { Date(timeIntervalSince1970: Double(startMilliseconds) / 1000) }

    /// Whether `walk` is a walk id: exactly 32 characters, each 0-9 or a-f.
    public static func isWalkID(_ walk: String) -> Bool {
        let bytes = Array(walk.utf8)
        guard bytes.count == walkIDLength else { return false }
        // R2: bounded by the 32 bytes just checked.
        return bytes.allSatisfy { (0x30 ... 0x39).contains($0) || (0x61 ... 0x66).contains($0) }
    }

    // MARK: - Wire

    /// The wire keys, the only three a message has.
    private enum CodingKeys: String, CodingKey {
        /// The kind.
        case k
        /// The walk id.
        case w
        /// The start, in milliseconds.
        case s
    }

    /// Encodes the three keys (the mesh's feature send encodes it this way).
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind.rawValue, forKey: .k)
        try container.encode(walk, forKey: .w)
        try container.encode(startMilliseconds, forKey: .s)
    }

    /// The message's bytes as the feature send makes them; nil if they would not fit ``maxBytes`` (they always do).
    public func encoded() -> Data? {
        do {
            let data = try JSONEncoder().encode(self)
            return data.count <= Self.maxBytes ? data : nil
        } catch {
            return nil
        }
    }

    /// The message `data` is, or nil: empty or over ``maxBytes``, not a JSON object, a key other than `k`, `w` and
    /// `s` or one missing, an unknown kind, a walk id that is not 32 lowercase hex characters, or a start that is
    /// not a whole, non-negative number of milliseconds.
    public static func decoded(from data: Data) -> HouseholdWalkMessage? {
        guard !data.isEmpty, data.count <= maxBytes, let object = jsonObject(data),
              object.count == 3, let kindToken = object["k"] as? String, let kind = Kind(rawValue: kindToken),
              let walk = object["w"] as? String, let start = object["s"] as? NSNumber,
              let milliseconds = wholeMilliseconds(start) else { return nil }
        return HouseholdWalkMessage(kind: kind, walk: walk, startMilliseconds: milliseconds)
    }

    /// `data` as a JSON object, or nil when it is not one.
    private static func jsonObject(_ data: Data) -> [String: Any]? {
        do {
            return try JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        } catch {
            return nil
        }
    }

    /// `number` as whole milliseconds, or nil: a Bool, a fraction, a negative or a value past `Int64`.
    private static func wholeMilliseconds(_ number: NSNumber) -> Int64? {
        guard CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let value = number.doubleValue
        guard value.isFinite, value >= 0, value.rounded(.down) == value, value < Double(Int64.max) else { return nil }
        let whole = number.int64Value
        return Double(whole) == value ? whole : nil
    }
}

/// A walk someone linked directly in the hangout offered this phone: who (by their slot, their verified signing
/// key and the name the hangout shows), which walk, and when it started. Kept at most 15 minutes from that start.
public nonisolated struct HouseholdWalkHangoutOffer: Equatable, Sendable, Identifiable {
    /// The hangout slot the walker is linked through; one offer per slot.
    public let slotID: UUID
    /// The walker's verified signing key (a household membership key is this same key).
    public let signingKey: Data
    /// The walker's first name as the hangout shows it (or its placeholder). Display text, never sent.
    public let name: String
    /// The walk's id: 32 lowercase hex characters.
    public let walk: String
    /// When the walk started (never later than when the offer came).
    public let startedAt: Date

    /// The offer's identity: its slot.
    public var id: UUID { slotID }

    /// An offer.
    public init(slotID: UUID, signingKey: Data, name: String, walk: String, startedAt: Date) {
        self.slotID = slotID
        self.signingKey = signingKey
        self.name = name
        self.walk = walk
        self.startedAt = startedAt
    }
}

/// A person this phone is linked to directly in the hangout, as the walk exchange needs them: the slot, the verified
/// key and fingerprint, and the name the hangout shows.
public nonisolated struct HouseholdWalkLink: Equatable, Sendable {
    /// The slot the link is.
    public let slotID: UUID
    /// The peer's verified signing key.
    public let signingKey: Data
    /// The peer's verified fingerprint.
    public let fingerprint: String
    /// The peer's first name as the hangout shows it (or its placeholder).
    public let name: String

    /// A link.
    public init(slotID: UUID, signingKey: Data, fingerprint: String, name: String) {
        self.slotID = slotID
        self.signingKey = signingKey
        self.fingerprint = fingerprint
        self.name = name
    }
}
