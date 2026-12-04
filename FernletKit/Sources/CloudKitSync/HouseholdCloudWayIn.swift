// HouseholdCloudWayIn.swift
// CloudKitSync
//
// How a person's shelf is reached, as the bytes a household passes round inside signed roster
// statements: whose account it is, which zone, and the link to its share. The core never reads them.
// Both ways in (plan section 3) travel in the same bytes, so what is handed over in a hangout does not
// depend on which of them the two-account test picks.
//
// Layout, frozen (inside signed statements): u8 version (1), then three fields, each a big-endian u16
// length and that many UTF-8 bytes: the record id Apple made for the owner in this app, the zone's
// name, the link. The owner is the first field in every later version, so a build that cannot read the
// rest still knows whom to let in.

import Foundation

/// How a person's shelf is reached.
public nonisolated struct HouseholdCloudWayIn: Equatable, Sendable {
    /// The layout this build writes.
    static let version: UInt8 = 1
    /// The longest record id, in bytes.
    static let maxOwnerBytes = 255
    /// The longest link, in bytes.
    static let maxLinkBytes = 600

    /// The record id Apple made for the owner in this app. It is not an address or a number.
    public let owner: String
    /// The shelf's zone.
    public let zone: String
    /// The link to its share. Empty while the shelf could not be shared yet (no room, no network): the
    /// person can then be let into the others' shelves by their record id, and nobody can read theirs.
    public let link: String

    /// Makes a way in, or returns `nil` when a part is not one.
    public init?(owner: String, zone: String, link: String) {
        guard Self.isOwner(owner), HouseholdCloudLimits.isZoneName(zone, prefix: HouseholdCloudLimits.shelfPrefix),
              Self.isLink(link) else { return nil }
        self.owner = owner
        self.zone = zone
        self.link = link
    }

    /// Reads a way in, or returns `nil` when the bytes are not one this build can use.
    public init?(_ bytes: Data?) {
        guard let bytes, bytes.count <= HouseholdCloudLimits.maxWayInBytes, bytes.first == Self.version,
              let fields = Self.fields(of: bytes, count: 3) else { return nil }
        self.init(owner: fields[0], zone: fields[1], link: fields[2])
    }

    /// The bytes a household passes round.
    public var bytes: Data {
        var out = Data([Self.version])
        for field in [owner, zone, link] {
            let utf8 = Data(field.utf8)
            out.append(UInt8(truncatingIfNeeded: utf8.count >> 8))
            out.append(UInt8(truncatingIfNeeded: utf8.count))
            out.append(utf8)
        }
        return out
    }

    /// Whose account a way in names, also when a later build wrote it. `nil` when it names nobody.
    public static func owner(in bytes: Data?) -> String? {
        guard let bytes, bytes.count <= HouseholdCloudLimits.maxWayInBytes, let version = bytes.first, version >= Self.version,
              let owner = fields(of: bytes, count: 1)?.first, isOwner(owner) else { return nil }
        return owner
    }

    /// Whether two ways in lead to the same account: then it is one person's two devices, or two
    /// people on one account, who cannot be let into their own share (plan section 18, J2 and J4).
    public static func isSameAccount(_ lhs: Data?, _ rhs: Data?) -> Bool {
        guard let left = owner(in: lhs), let right = owner(in: rhs) else { return false }
        return left == right
    }

    /// The zone the shelf is in, as somebody else's phone names it.
    var sharedZone: HouseholdCloudZone { HouseholdCloudZone(name: zone, owner: owner) }

    private static func isOwner(_ text: String) -> Bool {
        (1 ... maxOwnerBytes).contains(text.utf8.count) && text.utf8.allSatisfy { (33 ... 126).contains($0) }
    }

    /// A link somebody else handed over is followed only where Apple's own share links lead.
    private static func isLink(_ text: String) -> Bool {
        if text.isEmpty { return true }
        guard (1 ... maxLinkBytes).contains(text.utf8.count), let parts = URLComponents(string: text),
              parts.scheme == "https", let host = parts.host?.lowercased() else { return false }
        return ["icloud.com", "icloud.com.cn"].contains { host == $0 || host.hasSuffix("." + $0) }
    }

    private static func fields(of bytes: Data, count: Int) -> [String]? {
        let raw = [UInt8](bytes)
        var offset = 1
        var out: [String] = []
        // R2: bounded by `count`, at most three.
        for _ in 0 ..< count {
            guard offset + 2 <= raw.count else { return nil }
            let length = Int(raw[offset]) << 8 | Int(raw[offset + 1])
            offset += 2
            guard offset + length <= raw.count, let text = String(bytes: raw[offset ..< offset + length], encoding: .utf8) else { return nil }
            out.append(text)
            offset += length
        }
        // Everything this build wrote is read to the end; a later version may have more.
        guard count == 1 || offset == raw.count else { return nil }
        return out
    }
}
