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

    // MARK: - The board

    /// Dishes, walks and other things with a body one person may have on a board.
    public static let maxItemsPerMember = 24
    /// How many bytes of them.
    public static let maxBytesPerMember = 1024 * 1024
    /// A person's next thing is still taken while what counts more of theirs is no larger than this, so
    /// the share never passes ``maxBytesPerMember``.
    static let bytesPerMemberBeforeTheLast = maxBytesPerMember - maxRowBytes
    /// How many people's shares a board holds: everyone who may be in, so 8 MB in all. Someone who has
    /// gone has one only where a place is free.
    static let maxShares = HouseholdBounds.maxMembers
    /// States that wait for their dish, for each person who wrote them: 256 in all.
    static let maxWaitingStatesPerMember = 32
    /// Rows by a device the roster never knew that may wait for it to be put in.
    static let maxRowsForTheRoster = 64
    /// How many bytes of them.
    static let maxBytesForTheRoster = 1024 * 1024
    /// Rows this device refused and remembers, so that it can say so.
    static let maxRefused = 384
    /// How long a refusal is remembered: after that the row may be sent once more.
    static let refusalSeconds: TimeInterval = 6 * 60 * 60
    /// How much longer than its dish a state is kept, in milliseconds: a day, so that a late copy of the
    /// dish cannot come back without its "gone".
    static let stateOutlivesDishMilliseconds: UInt64 = 24 * 60 * 60 * 1000
    /// The most rows a board's block may say it holds.
    static let maxStoredRows = maxShares * (maxItemsPerMember * 2 + maxWaitingStatesPerMember)

    // MARK: - What two phones tell each other

    /// Lines in a list of what a phone holds.
    static let maxEntries = 768
}
