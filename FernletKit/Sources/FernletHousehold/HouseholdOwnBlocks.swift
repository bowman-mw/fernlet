// HouseholdOwnBlocks.swift
// FernletHousehold
//
// The seam between what passes in person and the person's own blocks zone (spec section 20). What passes in person
// names nothing of the drawer (`HouseholdDrawerWallTests`); it sees only the sealed-for-the-device bytes of the rows of
// whom this person blocked, and hands back what another device of theirs sent. The drawer alone decides what those are.

import Foundation

/// Whom one person blocked and unblocked, as their blocks zone holds it on this device.
public protocol HouseholdOwnBlocksKeeping: Sendable {
    /// The rows to hand to another device of the person's own.
    func inPersonBlockRows(now: Date) async -> [Data]
    /// Takes in the rows another device of the person's own handed over, and writes them down here. Returns whether any
    /// was taken.
    func takeInPerson(_ rows: [Data], now: Date) async -> Bool
}

extension HouseholdDrawerSession: HouseholdOwnBlocksKeeping {}
