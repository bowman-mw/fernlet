// HouseholdTodayBounds.swift
// FernletHousehold
//
// Every cap on the rows that pass only in person (household step 3a): dishes on the table, what became
// of them, and walks. Kept apart from `HouseholdBounds` because none of these is a shelf's: no carrier
// and no lasting row ever meets one.

import Foundation

/// The named limits of today rows, of the board that holds them and of the swap that passes them on.
public nonisolated enum HouseholdTodayBounds {
    // MARK: - The row (frozen: the next three are inside every reader)

    /// The largest body, in bytes: a 64 KB recipe with its foods, a 40 KB picture, and room.
    public static let maxBodyBytes = 108 * 1024
    /// The longest a row may be kept after its stamp, in milliseconds: 7 days. A row that asks for more is
    /// no row.
    public static let maxKeepMilliseconds: UInt64 = 7 * 24 * 60 * 60 * 1000
    /// How many bytes the one signature a row carries is (Ed25519).
    static let signatureByteCount = 64
    /// Everything in a row but its kind's token and its body, signature included.
    static let fixedRowBytes = 1 + 2 + 2 + 1 + 16 + 1 + 16 + 32 + 16 + 16 + HouseholdStamp.byteCount + 8 + 1 + 1 + 1 + 4
        + 2 + signatureByteCount
    /// The largest a whole row can be.
    public static let maxRowBytes = fixedRowBytes + HouseholdBounds.maxKindBytes + maxBodyBytes
}
