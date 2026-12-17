// HouseholdDrawer+Sending.swift
// FernletHousehold
//
// What goes up to a drawer zone and comes out of it. Every save names the version it replaces, so two
// devices cannot overwrite each other unseen: a refused one hands back the zone's copy, which is merged
// before the next try.

import FernletDomainModel
import Foundation

/// One batch for a drawer zone.
public nonisolated struct HouseholdDrawerOutbox: Equatable, Sendable {
    /// Sealed records to write, each with the version mark of the copy it replaces.
    public var records: [HouseholdSealedDrawerRecord] = []
    /// Names to take out of the zone: removals that have been there for their 60 days.
    public var removals: [String] = []
    /// The rows the records were sealed from, by name.
    var rows: [String: HouseholdDrawerRow] = [:]

    /// Whether there is nothing to do.
    public var isEmpty: Bool { records.isEmpty && removals.isEmpty }
}

extension HouseholdDrawer {
    /// The next batch to write, the latest edits first. Also the moment old removals are forgotten.
    public mutating func outbox(now: Date) -> HouseholdDrawerOutbox {
        var out = HouseholdDrawerOutbox()
        guard mayWrite(now: now) else { return out }
        dropOldRemovals(now: now)
        let unsent = rows.filter { needsSending($0.value, name: $0.key, now: now) }
            .sorted { ($1.value.stamp, $0.key) < ($0.value.stamp, $1.key) }
        for (name, row) in unsent.prefix(Self.batch) {
            do {
                out.records.append(try sealer.seal(row, changeTag: holdings[name]?.changeTag))
                out.rows[name] = row
            } catch {
                // A row that is held always fits: its body was bounded when it was written or read.
                continue
            }
        }
        out.removals = Array(namesToTakeOut(now: now).prefix(Self.batch))
        return out
    }

    /// Whether the zone has to hear of a row. A live one the zone lost goes up again, since nothing
    /// missing is a removal. Never over a record of a newer Fernlet, and never over a row that is held
    /// for its time and will win then.
    private func needsSending(_ row: HouseholdDrawerRow, name: String, now: Date) -> Bool {
        guard let holding = holdings[name] else { return row.state == .live || pending.contains(name) }
        guard holding.digest != row.digest, !holding.isNewer else { return false }
        if let stamp = holding.stamp, stamp.isHeld(at: now), row.stamp < stamp { return false }
        return true
    }

    /// Removals the zone has held for 60 days: every device has had that long to read them, and one that
    /// had no reading meanwhile reads everything before it writes.
    private func namesToTakeOut(now: Date) -> [String] {
        rows.compactMap { name, row -> String? in
            guard row.state != .live, isOld(row, now: now), let holding = holdings[name], holding.digest == row.digest,
                  now.timeIntervalSince(holding.since) >= HouseholdBounds.removalKeepSeconds else { return nil }
            return name
        }.sorted()
    }

    /// Takes in what a save did. `sent` is the batch it was given: a row edited since goes up again.
    public mutating func apply(_ outcome: HouseholdDrawerSaveOutcome, sent: HouseholdDrawerOutbox,
                               now: Date) -> HouseholdDrawerReading {
        var reading = HouseholdDrawerReading()
        noteCarrierDate(outcome.newestDate)
        for record in outcome.saved {
            guard let row = sent.rows[record.name] else { continue }
            isGone = false
            makesAgain = false
            hasSeenZone = true
            waiting[record.name] = nil
            noteInZone(row, name: record.name, changeTag: record.changeTag, now: now)
            if rows[record.name]?.bytes == row.bytes { pending.remove(record.name) }
        }
        let asked = Set(sent.removals)
        for name in outcome.removedNames where asked.contains(name) {
            holdings[name] = nil
            if let row = rows[name], row.state != .live, isOld(row, now: now) { forget(name) }
        }
        if outcome.failure == .shelfGone {
            // Made and gone again counts as gone: it takes the person's word once more.
            zoneWentAway()
            makesAgain = false
        }
        // R2: bounded by the batch, since a carrier refuses only what it was given.
        for record in outcome.conflicts.prefix(Self.batch) {
            consider(record, isNew: outcome.failure != .shelfGone, now: now, reading: &reading)
        }
        return reading
    }
}
