// HouseholdReplica+Echoes.swift
// FernletHousehold
//
// How long a phone waits before it writes in answer to something it read (plan section 2, "Echoes"),
// so that eight open phones do not all answer one edit at once: 20 to 90 seconds for what belongs on
// every phone's shelf, for kept rows and for tidying, and 2 to 20 for a key and its wraps, each
// counted from when this phone first noticed and written down. Everything is worked out again when
// its time comes: what another phone did meanwhile, and one copy of which is enough, is then no longer
// wanted. The person's own edits, this phone's own statements, its countersigns and the new way to
// its shelf never wait.

import Foundation

extension HouseholdReplica {
    /// The echo that stands for a key that has to be made or wrapped. Not a record name: those are hex.
    static let keysEcho = "keys."
    /// The echo that stands for records to take off this person's shelf.
    static let tidyingEcho = "tidying."
    /// The shortest and longest wait for a row, and for a key or a wrap, in seconds.
    static let rowEchoWait: ClosedRange<Double> = 20 ... 90
    static let keyEchoWait: ClosedRange<Double> = 2 ... 20

    /// Notes what this phone would write in answer to what it has read, and gives each a time the
    /// first time it is noticed. What is no longer wanted is forgotten.
    mutating func noteEchoes(now: Date) {
        var pending: [String: ClosedRange<Double>] = [:]
        if status == .active, !isBackFromAbsence(now: now) {
            let mine = holdings[me] ?? [:]
            let wanted = wantedOnOwnShelf(now: now)
            for (name, entry) in wanted.rows where entry.reason != .edit && mine[name]?.digest != entry.row.digest {
                pending[name] = entry.row.header.kind.known == .keyWrap ? Self.keyEchoWait : Self.rowEchoWait
            }
            if !removals(wanted: wanted, mine: mine).isEmpty { pending[Self.tidyingEcho] = Self.rowEchoWait }
            if needsKeyOrWraps { pending[Self.keysEcho] = Self.keyEchoWait }
        }
        var noted: [String: Date] = [:]
        // What is noticed together goes together: one wait for all of it, and the wait that is already
        // running where a new one could have come out the same. A leaving makes a phone repeat and keep
        // many rows, and each with a wait of its own would be a save, and a push to seven others, each.
        var together: [ClosedRange<Double>: Date] = [:]
        for wait in [Self.rowEchoWait, Self.keyEchoWait] {
            let soonest = now.addingTimeInterval(wait.lowerBound)
            let latest = now.addingTimeInterval(wait.upperBound)
            let running = echoDue.filter { pending[$0.key] == wait && $0.value >= soonest && $0.value <= latest }
            together[wait] = running.values.min() ?? now.addingTimeInterval(.random(in: wait))
        }
        // R2: bounded by what one shelf may hold.
        for (name, wait) in pending.prefix(HouseholdBounds.maxRowsPerShelf) {
            // A clock that was set back since must not keep an echo waiting for longer than any wait.
            let latest = now.addingTimeInterval(wait.upperBound)
            noted[name] = min(echoDue[name] ?? together[wait] ?? latest, latest)
        }
        guard noted != echoDue else { return }
        echoDue = noted
        isDirty = true
    }

    /// Whether an echo's wait is over.
    func echoIsDue(_ name: String, now: Date) -> Bool {
        echoDue[name].map { $0 <= now } ?? false
    }

    /// When the next echo's wait is over.
    public var nextEchoDue: Date? { echoDue.values.min() }

    /// Whether this phone has a key to make, or wraps to write for a phone that has no copy.
    private var needsKeyOrWraps: Bool {
        guard roster.view.isCurrent(device: device.signing, of: me) else { return false }
        return writeKey == nil || hasMissingWraps
    }
}
