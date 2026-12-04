// HouseholdZoneNames.swift
// FernletHousehold
//
// The names of a person's own zones (plan section 18, "The shelf's name, and deleting it"): a prefix
// and an HMAC of which zone, whose, and a generation number, under the household's name key. Every
// device of the person works out the same names, so two devices make or find one shelf, and no two
// shelves of a household look related to whoever stores them. Frozen: a build that names zones another
// way would make a second shelf.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation

/// The three zones a person owns in their own storage.
public nonisolated enum HouseholdOwnZone: UInt8, CaseIterable, Sendable {
    /// Shared with the household, read-only to everyone else.
    case shelf = 1
    /// Private household things that follow the person while their own sync is on. Never shared.
    case drawer = 2
    /// Who this person has blocked, whatever the sync switch says. Never shared.
    case blocks = 3

    /// What a zone's name begins with.
    public var prefix: String {
        switch self {
        case .shelf: return "hh-"
        case .drawer: return "ho-"
        case .blocks: return "hb-"
        }
    }
}

extension HouseholdRecordNamer {
    /// How many bytes of the HMAC a zone's name keeps.
    static let zoneNameByteCount = 16

    /// The name of one of `member`'s own zones. The generation is 0 except where a carrier has to move
    /// a shelf (``HouseholdTransportPlan/rotationIsDue``), when it is the number of goings.
    public func zoneName(_ zone: HouseholdOwnZone, of member: HouseholdMemberID, generation: UInt32 = 0) -> String {
        var writer = HouseholdByteWriter()
        // purpose: the zone-name label leads the HMAC message.
        writer.appendPurpose(FernletCryptoPurpose.HMAC.householdZoneNameV1)
        writer.appendByte(zone.rawValue)
        writer.appendFixed(member.bytes)
        writer.appendUInt32(generation)
        // purpose: FernletCryptoPurpose.HMAC.householdZoneNameV1, the first field of the message.
        let code = HMAC<SHA256>.authenticationCode(for: writer.bytes, using: SymmetricKey(data: nameKey))
        return zone.prefix + HouseholdHex.string(Data(code).prefix(Self.zoneNameByteCount))
    }
}

extension HouseholdRosterView {
    /// How many comings-in have ended: the generation a moved shelf is named by.
    public var goingCount: Int {
        memberships.reduce(0) { $0 + ($1.endedAt == nil ? 0 : 1) }
    }
}

extension HouseholdReplica {
    /// The names of this person's own zones, as a carrier needs them.
    public var ownZoneNames: HouseholdOwnZoneNames {
        let goings = roster.view.goingCount
        let first = max(1, goings - HouseholdBounds.maxMovedShelves + 1)
        let moved = goings == 0 ? [] : (first ... goings).map {
            namer.zoneName(.shelf, of: me, generation: UInt32(truncatingIfNeeded: $0))
        }
        return HouseholdOwnZoneNames(shelf: namer.zoneName(.shelf, of: me), movedShelves: moved,
                                     drawer: namer.zoneName(.drawer, of: me), blocks: namer.zoneName(.blocks, of: me))
    }
}
