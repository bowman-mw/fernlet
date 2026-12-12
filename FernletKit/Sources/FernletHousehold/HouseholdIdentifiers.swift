// HouseholdIdentifiers.swift
// FernletHousehold
//
// The ids a household is made of. Each is 16 opaque bytes with its own Swift type, so a member id
// cannot be passed where an item id is wanted.

import CryptoKit
import FernletCrypto
import Foundation

/// A 16-byte household identifier with a stable byte form.
///
/// The four id types share this protocol so they share one checked initialiser and one ordering;
/// each stays its own type.
public protocol HouseholdSixteenBytes: Hashable, Comparable, Sendable {
    /// The 16 bytes.
    var bytes: Data { get }
    /// Wraps bytes already known to be 16 long. Callers use ``init(_:)``.
    init(unchecked bytes: Data)
}

extension HouseholdSixteenBytes {
    /// How many bytes an id is.
    public static var byteCount: Int { 16 }

    /// Wraps 16 bytes, or returns `nil` for any other length.
    public init?(_ bytes: Data) {
        guard bytes.count == Self.byteCount else { return nil }
        self.init(unchecked: Data(bytes))
    }

    /// A fresh random id.
    public static func random() -> Self {
        Self(unchecked: HouseholdRandom.bytes(byteCount))
    }

    /// The id of a `UUID` (a recipe's own id is its household item id).
    public init(uuid: UUID) {
        let u = uuid.uuid
        self.init(unchecked: Data([u.0, u.1, u.2, u.3, u.4, u.5, u.6, u.7,
                                   u.8, u.9, u.10, u.11, u.12, u.13, u.14, u.15]))
    }

    /// Lower-case hex, for logs and tests.
    public var hex: String { HouseholdHex.string(bytes) }

    /// Byte-wise order, so every phone sorts ids the same way.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.bytes.lexicographicallyPrecedes(rhs.bytes)
    }
}

/// One household.
public nonisolated struct HouseholdID: HouseholdSixteenBytes {
    /// The 16 bytes.
    public let bytes: Data
    /// Wraps bytes already known to be 16 long.
    public init(unchecked bytes: Data) { self.bytes = bytes }
}

/// One person in a household: a digest of the signing key of the first phone they joined with, and
/// the same when the person comes back or gets a new phone. It says nothing about the person, and
/// only that first phone can be put in under it without anyone having gone first.
public nonisolated struct HouseholdMemberID: HouseholdSixteenBytes {
    /// The 16 bytes.
    public let bytes: Data
    /// Wraps bytes already known to be 16 long.
    public init(unchecked bytes: Data) { self.bytes = bytes }

    /// The id of the person whose first phone signs with `signingKey`.
    public init(firstPhone signingKey: Data) {
        let purpose = FernletCryptoPurpose.Hash.householdIDV1
        bytes = HouseholdDigest.sixteen(purpose, [Data([0x02]), signingKey])
    }
}

/// One thing in a household: a recipe, a product, a grocery line, a pet.
public nonisolated struct HouseholdItemID: HouseholdSixteenBytes {
    /// The 16 bytes.
    public let bytes: Data
    /// Wraps bytes already known to be 16 long.
    public init(unchecked bytes: Data) { self.bytes = bytes }
}

/// One key of a household's key ring.
public nonisolated struct HouseholdKeyID: HouseholdSixteenBytes {
    /// The 16 bytes.
    public let bytes: Data
    /// Wraps bytes already known to be 16 long.
    public init(unchecked bytes: Data) { self.bytes = bytes }
}

/// One phone's two public keys: the key it signs with, which is also how the household names the
/// phone, and the key others seal to.
public nonisolated struct HouseholdDeviceKeys: Hashable, Sendable {
    /// How many bytes each key is.
    public static let keyByteCount = 32
    /// The raw Ed25519 public key.
    public let signing: Data
    /// The raw X25519 public key.
    public let agreement: Data

    /// Wraps two 32-byte keys, or returns `nil` when either is another length.
    public init?(signing: Data, agreement: Data) {
        guard signing.count == Self.keyByteCount, agreement.count == Self.keyByteCount else { return nil }
        self.signing = Data(signing)
        self.agreement = Data(agreement)
    }
}

/// Random bytes from the system generator.
nonisolated enum HouseholdRandom {
    /// `count` random bytes. `SystemRandomNumberGenerator` is the system's secure source.
    static func bytes(_ count: Int) -> Data {
        guard count > 0 else { return Data() }
        var generator = SystemRandomNumberGenerator()
        var out = Data(capacity: count)
        for _ in 0 ..< count {
            out.append(UInt8.random(in: UInt8.min ... UInt8.max, using: &generator))
        }
        return out
    }

    /// A random 64-bit value.
    static func word() -> UInt64 {
        var generator = SystemRandomNumberGenerator()
        return UInt64.random(in: UInt64.min ... UInt64.max, using: &generator)
    }
}

/// Lower-case hex in both directions.
nonisolated enum HouseholdHex {
    private static let digits = Array("0123456789abcdef".utf8)

    /// The bytes lower-case hex stands for, or `nil` for anything else.
    static func bytes(_ hex: String) -> Data? {
        let text = Array(hex.utf8)
        guard text.count.isMultiple(of: 2) else { return nil }
        var out = Data(capacity: text.count / 2)
        for index in stride(from: 0, to: text.count, by: 2) {
            guard let high = digits.firstIndex(of: text[index]), let low = digits.firstIndex(of: text[index + 1]) else { return nil }
            out.append(UInt8(high << 4 | low))
        }
        return out
    }

    /// The bytes as lower-case hex.
    static func string(_ data: Data) -> String {
        var out = [UInt8]()
        out.reserveCapacity(data.count * 2)
        for byte in data {
            out.append(digits[Int(byte >> 4)])
            out.append(digits[Int(byte & 0x0f)])
        }
        return String(decoding: out, as: UTF8.self)
    }
}

/// Labelled SHA-256 digests. Every digest the core takes starts with a registered purpose behind its
/// own length, so two digests under different labels never cover the same bytes.
nonisolated enum HouseholdDigest {
    /// SHA-256 over the purpose (length-prefixed) and the parts in order, each length-prefixed.
    static func full(_ purpose: CryptographicPurpose, _ parts: [Data]) -> Data {
        var writer = HouseholdByteWriter()
        writer.appendPurpose(purpose)
        for part in parts {
            writer.appendData(part)
        }
        return Data(SHA256.hash(data: writer.bytes))
    }

    /// The first 16 bytes of ``full(_:_:)``.
    static func sixteen(_ purpose: CryptographicPurpose, _ parts: [Data]) -> Data {
        Data(full(purpose, parts).prefix(16))
    }
}
