// HouseholdTodayRoster.swift
// FernletHousehold
//
// What the roster says to a board: who may write, and who may hand a row to whom. The questions are the
// roster's own (`HouseholdRosterView`); this only looks each device up once.

import Foundation

/// Where the device that signed a row stands.
nonisolated enum HouseholdTodayStanding: Int, Sendable {
    /// The roster knows the device as somebody else's: the row is nobody's.
    case somebodyElses
    /// The roster never knew the device: the row waits.
    case unknown
    /// The device was its person's and is out: its row is taken only where nothing is held.
    case out
    /// The device is in, as the person who signed.
    case current
}

/// The roster, looked up by device.
nonisolated struct HouseholdTodayRoster {
    private var currentOwner: [Data: Set<HouseholdMemberID>] = [:]
    private var everOwner: [Data: Set<HouseholdMemberID>] = [:]
    /// The people who are in, in id order.
    let members: [HouseholdMemberID]

    init(_ view: HouseholdRosterView) {
        members = view.currentMembers
        // R2: bounded by the roster's statements (HouseholdBounds.maxRosterStatements).
        for membership in view.memberships {
            everOwner[membership.keys.signing, default: []].insert(membership.member)
            if membership.endedAt == nil { currentOwner[membership.keys.signing, default: []].insert(membership.member) }
        }
    }

    func standing(of device: Data, as member: HouseholdMemberID) -> HouseholdTodayStanding {
        if currentOwner[device]?.contains(member) == true { return .current }
        guard let ever = everOwner[device] else { return .unknown }
        return ever.contains(member) ? .out : .somebodyElses
    }

    func isCurrent(_ device: Data) -> Bool { currentOwner[device] != nil }

    func isCurrent(_ device: Data, of member: HouseholdMemberID) -> Bool { currentOwner[device]?.contains(member) == true }

    /// Whose device it is, while it is in.
    func member(of device: Data) -> HouseholdMemberID? { currentOwner[device]?.min() }

    /// Whether the device `from` may hand this row to the device `to`. The sender asks it, and the receiver
    /// asks it again, since it knows for certain who is at the other end.
    func mayPass(_ row: HouseholdTodayRow, from: Data, to: Data) -> Bool {
        guard isCurrent(from), isCurrent(to) else { return false }
        switch row.header.passing {
        case .anyone: return true
        case .ownersDevices: return isCurrent(from, of: row.header.owner) || isCurrent(to, of: row.header.owner)
        case .writerOnly: return from == row.device
        }
    }
}
