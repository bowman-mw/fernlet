//
//  FernletStore+DecoyJournal.swift
//  Fernlet
//
//  The journal half of the duress decoy (state-map gap 1, 2026-11-30; owner's pick "believable
//  empty"). While `duressSessionActive` is set the journal shows no real entry, date or feeling,
//  and every write goes to `decoyJournal`, in memory only. The real day, its sealed narrative and
//  Core Memory are never touched, so the real passcode brings everything back exactly as it was.
//

import Foundation
import FernletDomainModel

extension FernletStore {
    // MARK: - Reads: what a surface may show

    /// The journal entries a surface shows for `day`, oldest first: the day's own, or — in a duress
    /// decoy — only the entries the decoy wrote for that day.
    ///
    /// The one question every journal surface asks instead of reading `day.journals`: the Journal
    /// page, the mood row, Home's journal card and the companion's mood all go through it, so a
    /// decoy shows none of the real entries anywhere.
    func visibleJournals(of day: FernletDay) -> [JournalEntry] {
        duressSessionActive ? decoyJournal.entries(on: day.date) : day.journals
    }

    /// Today's entries as a surface may show them (``visibleJournals(of:)`` for the live day).
    var todayJournals: [JournalEntry] { visibleJournals(of: day) }

    /// The recent entries, newest first, as a surface may show them: `previousJournals`, or the
    /// decoy's own in a decoy.
    var visiblePreviousJournals: [JournalEntry] {
        duressSessionActive ? decoyJournal.recent(limit: 30) : previousJournals
    }

    /// `day` with its journals as a surface may show them — for the calendar and the day page,
    /// which take whole days. Never written back: the real day is only ever read here.
    func journalMasked(_ day: FernletDay) -> FernletDay {
        guard duressSessionActive else { return day }
        var masked = day
        masked.journals = decoyJournal.entries(on: day.date)
        return masked
    }

    // MARK: - Writes: the decoy's own journal

    /// `appendJournalEntry`'s decoy branch: the entry joins the decoy journal and nothing else —
    /// no seal, no day row, no recent strip, no memory.
    func appendDecoyJournalEntry(_ entry: JournalEntry, date: String) {
        decoyJournal.append(entry, on: date)
    }

    /// `logQuickMood`'s decoy branch, with the same rule: change today's last check-in in place when
    /// it is one, otherwise add a new one.
    func logDecoyQuickMood(_ tag: FeelingTag) {
        if let last = decoyJournal.entries(on: todayKey).last, last.isQuickMood, last.text.isEmpty {
            guard last.tag != tag else { return }
            var updated = last
            updated.tag = tag
            decoyJournal.replace(updated, on: todayKey)
        } else {
            decoyJournal.append(JournalEntry(text: "", tag: tag, isQuickMood: true), on: todayKey)
        }
    }

    /// `updateJournal`'s decoy branch: the same trimming and quick-mood rule, applied to the decoy's
    /// own entry. An id the decoy did not write is left alone.
    func updateDecoyJournal(_ entry: JournalEntry, text: String, tag: FeelingTag, date: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updated = entry
        updated.text = trimmed
        updated.tag = tag
        updated.isQuickMood = false
        decoyJournal.replace(updated, on: date)
    }

    /// `deleteJournal`'s decoy branch: forgets the decoy's own entry; a real one is out of reach.
    func deleteDecoyJournal(_ entry: JournalEntry, date: String) {
        decoyJournal.remove(id: entry.id, on: date)
    }
}
