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
    /// How many people's shares a board holds: everyone who may be in, and four more, since two hosts can each
    /// let an eighth person in at one moment. So 12 MB at the very most, and 8 in a household within its limits.
    /// Someone who has gone has a share only where a place is free.
    static let maxShares = HouseholdBounds.maxMembers + 4
    /// What one person has said became of dishes, the newest: far more dishes than one person clears up in the
    /// days a dish and its states are kept.
    static let maxStatesPerMember = 64
    /// Rows by a device the roster never knew that may wait for it to be put in.
    static let maxRowsForTheRoster = 64
    /// How many bytes of them.
    static let maxBytesForTheRoster = 1024 * 1024
    /// Rows this device refused and remembers, so that it can say so.
    static let maxRefused = 384
    /// How long a refusal is remembered: after that the row may be sent once more.
    static let refusalSeconds: TimeInterval = 6 * 60 * 60
    /// The largest body a state may carry: only a "fridge" state carries one, the tub's own small copy of its dish (step 4d), and
    /// a person's states are 64 at most (``maxStatesPerMember``), so that is 1 MB of them a person at most.
    public static let maxStateBodyBytes = 16 * 1024
    /// How much longer than its dish a state is kept, in milliseconds: a day, so that a late copy of the
    /// dish cannot come back without its "gone".
    static let stateOutlivesDishMilliseconds: UInt64 = 24 * 60 * 60 * 1000
    /// The longest a dish is written to be kept, so that its states can be kept that day longer.
    static let maxDishKeepMilliseconds = maxKeepMilliseconds - stateOutlivesDishMilliseconds
    /// The most rows a board's block may say it holds.
    static let maxStoredRows = maxShares * (maxItemsPerMember + maxStatesPerMember)

    // MARK: - The swap

    /// Devices one device looks for: seven people's three each, one's own other two, and one place more.
    public static let maxPartners = HouseholdBounds.maxMembers * HouseholdBounds.maxDevicesPerMember
    /// Lines in a list of what a phone holds: every row a board may hold, and room for some it refused.
    static let maxEntries = 1_200
    /// Key wraps passed on for each device that is in: those of the two newest keys.
    static let maxWrapsPerDevice = 2
    /// Key wraps in one list and in one swap: 48.
    static let maxWraps = HouseholdBounds.maxMembers * HouseholdBounds.maxDevicesPerMember * maxWrapsPerDevice
    /// The largest row with a key wrap in it that is passed on.
    static let maxWrapRowBytes = 4 * 1024
    /// Bytes of roster statements in one swap.
    static let maxStatementBytes = 1024 * 1024
    /// The largest `who`: the fields, 512 ids, and a kilobyte less those fields for what a later build adds.
    static let maxWhoBytes = 1024 + HouseholdBounds.maxRosterStatements * 16
    /// The largest `done`: its two bytes, and room for what a later build adds.
    static let maxDoneBytes = 64
    /// The largest `statements`: the rows, and a length for each.
    static let maxStatementsMessageBytes = 16 + maxStatementBytes + HouseholdBounds.maxRosterStatements * 4
    /// The largest `have`: under 56 KB.
    static let maxHaveBytes = 16 + maxWraps * 16 + maxEntries * HouseholdTodayEntry.byteCount
    /// The largest `rows`, the length of each row in it included.
    public static let maxPartBytes = 256 * 1024
    /// Bytes of wraps and rows in one swap. What is left over goes in another one.
    public static let maxSwapBytes = 4 * 1024 * 1024
    /// Parts of one swap. Every part but the last is filled until the next row does not fit, so 4 MB never
    /// takes as many.
    static let maxParts = 32
    /// Messages that may wait while this device writes down what came before them: the partner is never
    /// further ahead than its rows and its `done`, or than its blocks and its `have`.
    static let maxQueuedMessages = maxParts + 2
    /// How many bytes of them.
    static let maxQueuedBytes = maxSwapBytes + maxPartBytes
    /// Rows in one `blocks`, between two devices of the same person: one for each person a roster can ever name.
    static let maxOwnBlocks = HouseholdBounds.maxRosterStatements
    /// The largest row in a `blocks`: a block's row is under 100 bytes, its body empty.
    static let maxOwnBlockRowBytes = 256
    /// The largest `blocks`, the length of each row in it included.
    static let maxOwnBlocksBytes = 16 + maxOwnBlocks * (4 + maxOwnBlockRowBytes)
    /// The largest message of any kind: what a radio should refuse before it hands anything on.
    public static let maxMessageBytes = maxStatementsMessageBytes
    /// How long a device that went is still handed the roster, so that one with no iCloud learns of it.
    public static let goodbyeSeconds: TimeInterval = 7 * 24 * 60 * 60
}
