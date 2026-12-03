//
//  FernletStore+DecoyLeftovers.swift
//  Fernlet
//
//  What the real journal leaves outside Private (owner's pick, 2026-12-03). The decoy journal is
//  "believably empty" (FernletStore+DecoyJournal.swift), so nothing worked out from the real one may
//  sit beside it: Core memories, day summaries, mood trends, the calendar's mood word, the Stamp
//  book's journal count, the AI log's journal calls and the data export all read through here.
//
//  The other half of the rule: a decoy can't change or delete what it hides. The Core memory controls
//  and the two tracking switches answer on screen and change nothing real (``DecoySwitches``).
//

import Foundation
import FernletDomainModel

/// The settings switches a duress decoy may flip without anything real moving: what they read while the
/// decoy is open. In memory only, and replaced on both edges of the decoy, like the decoy journal.
struct DecoySwitches: Equatable {
    /// "Period tracking". Off, as the hard gate reads in a decoy, until the decoy turns it on.
    var period = false
    /// "Intimacy tracking", on the same terms.
    var intimacy = false
    /// "Let Fernlet remember", once the decoy changed it; nil shows the real setting.
    var remembers: Bool?
}

extension FernletStore {
    // MARK: - Reads

    /// The day history with its journals as a surface may show them: the real days, or — in a decoy —
    /// the same days holding only the decoy's own entries. Never written back.
    func visibleDays() -> [String: FernletDay] {
        let days = loadDays()
        guard duressSessionActive else { return days }
        return days.mapValues(journalMasked)
    }

    /// The Core memories a surface may show: none in a decoy (each one is a journal entry's feeling).
    var visibleMemories: [MemoryNote] { duressSessionActive ? [] : memories }

    /// `score`'s AI day summary as a surface may show it. It is written from the day's feeling, so a
    /// decoy shows none.
    func visibleDaySummary(of score: DailyHealthScore) -> String? {
        duressSessionActive ? nil : score.daySummaryText
    }

    /// The lifetime milestone counts a surface may show: no journal moments in a decoy.
    var visibleMilestoneCounts: [MilestoneEventKind: Int] { hidingJournal(milestoneCounts) }

    /// `counts` by milestone kind without the journal's own in a decoy.
    func hidingJournal(_ counts: [MilestoneEventKind: Int]) -> [MilestoneEventKind: Int] {
        guard duressSessionActive else { return counts }
        return counts.filter { $0.key != .journal }
    }

    // MARK: - Switches

    /// What "Period tracking" reads. In a decoy the surfaces stay hidden whatever it says.
    var shownPeriodTracking: Bool { duressSessionActive ? decoySwitches.period : isPeriodTrackingVisible }

    /// What "Intimacy tracking" reads, on the same terms.
    var shownIntimacyTracking: Bool {
        duressSessionActive ? decoySwitches.intimacy : settings.intimacyTrackingVisible
    }

    /// What "Let Fernlet remember" reads.
    var shownMemoryExtraction: Bool {
        guard duressSessionActive else { return settings.memoryExtractionEnabled }
        return decoySwitches.remembers ?? settings.memoryExtractionEnabled
    }
}
