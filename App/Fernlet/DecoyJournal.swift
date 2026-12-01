//
//  DecoyJournal.swift
//  Fernlet
//
//  The duress decoy's journal: entries written while the decoy is open, held in memory only and
//  dropped when it ends (owner's pick 2026-11-30, "believable empty"). The spec's rule is that the
//  decoy persists nothing (Docs/FernletSpecificationV3.md, Duress PIN); before this, a decoy entry
//  was sealed under the device key into the REAL day, and an edit or delete reached the real entry.
//

import Foundation
import FernletDomainModel

/// Journal entries written during one duress decoy, by day, in memory only.
///
/// A plain value with no reference to the store, the sealed repository or any key, so nothing it
/// holds can reach disk by construction. ``FernletStore`` keeps one in ``FernletStore/decoyJournal``,
/// routes every journal write there while ``FernletStore/duressSessionActive`` is set, and replaces
/// it with an empty one on both edges of the decoy — neither side ever sees the other's entries.
struct DecoyJournal: Equatable {
    /// The most entries one decoy keeps (R2/R3): far beyond a believable session, and a bound on
    /// what a long-running decoy can hold in memory.
    static let maxEntries = 200

    /// Entries by `yyyy-MM-dd` day key, each day oldest first — the order `FernletDay.journals` uses.
    private(set) var entriesByDay: [String: [JournalEntry]] = [:]

    /// Every entry held, across all days.
    var count: Int { entriesByDay.values.reduce(0) { $0 + $1.count } }

    /// The entries written for `dayKey`, oldest first; empty for a day the decoy never wrote.
    func entries(on dayKey: String) -> [JournalEntry] {
        entriesByDay[dayKey] ?? []
    }

    /// Every entry held, newest first by entry date — the decoy's stand-in for
    /// `FernletStore.previousJournals`, which also leads with today's entries.
    ///
    /// - Parameter limit: The most entries returned.
    func recent(limit: Int) -> [JournalEntry] {
        let all = entriesByDay.values.flatMap { $0 }
        return Array(all.sorted { $0.date > $1.date }.prefix(limit))
    }

    /// Adds `entry` to `dayKey`. Refused past ``maxEntries``.
    ///
    /// - Returns: Whether it was kept.
    @discardableResult
    mutating func append(_ entry: JournalEntry, on dayKey: String) -> Bool {
        guard count < Self.maxEntries else { return false }
        entriesByDay[dayKey, default: []].append(entry)
        return true
    }

    /// Replaces the held entry with `entry.id` on `dayKey`. An id the decoy did not write is left
    /// alone: the real entries are never in reach of a decoy edit.
    ///
    /// - Returns: Whether an entry was replaced.
    @discardableResult
    mutating func replace(_ entry: JournalEntry, on dayKey: String) -> Bool {
        guard var day = entriesByDay[dayKey],
              let index = day.firstIndex(where: { $0.id == entry.id }) else { return false }
        day[index] = entry
        entriesByDay[dayKey] = day
        return true
    }

    /// Removes the held entry `id` from `dayKey`; a no-op for an id the decoy did not write.
    mutating func remove(id: UUID, on dayKey: String) {
        guard var day = entriesByDay[dayKey] else { return }
        day.removeAll { $0.id == id }
        entriesByDay[dayKey] = day.isEmpty ? nil : day
    }
}
