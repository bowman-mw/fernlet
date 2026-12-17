// HouseholdDrawer+Reading.swift
// FernletHousehold
//
// Taking in what a carrier read from a drawer zone: any order, any loss, any repeat.

import FernletDomainModel
import Foundation

/// What one reading of a drawer zone did.
public nonisolated struct HouseholdDrawerReading: Equatable, Sendable {
    /// Whether the question is answered: the zone was read to the end, or Apple said there is none.
    public var isAnswered = false
    /// Rows taken as the best copy of their item.
    public var rowsTaken = 0
    /// Records that did not open, did not parse, or were not what their name and zone say.
    public var recordsRefused = 0
    /// Rows stamped more than a day ahead, waiting for their time.
    public var rowsHeld = 0
    /// Records of a newer Fernlet that this one cannot read at all.
    public var recordsFromNewer = 0
    /// Rows forgotten because the zone once showed them and, after 60 days, does not.
    public var rowsForgotten = 0
}

extension HouseholdDrawer {
    /// How many bytes a record's name is: the hex of an HMAC.
    static let nameByteCount = 64

    /// Whether bytes have the form of a record's name.
    static func isRecordName(_ bytes: Data) -> Bool {
        bytes.count == nameByteCount && bytes.allSatisfy { (48 ... 57).contains($0) || (97 ... 102).contains($0) }
    }

    /// Takes in one reading, and tries again everything that was waiting.
    public mutating func ingest(_ changes: HouseholdDrawerChanges, now: Date) -> HouseholdDrawerReading {
        var reading = HouseholdDrawerReading()
        guard isActive else { return reading }
        noteCarrierDate(changes.newestDate)
        switch changes.state {
        case .unreachable:
            break
        case .absent, .gone:
            noteNoZone(isGone: changes.state == .gone || hasSeenZone, now: now)
            reading.isAnswered = true
        case .readable:
            takeIn(changes, now: now, reading: &reading)
        }
        return reading
    }

    // MARK: - The zone

    /// There is no zone. One nobody has seen is made by the first write. One this device saw, by its own
    /// memory or the carrier's, went away: nothing of it is a removal and all of it would go up again.
    private mutating func noteNoZone(isGone: Bool, now: Date) {
        if isGone {
            zoneWentAway()
            self.isGone = !makesAgain
        }
        guard !self.isGone else { return }
        // Nothing to read is a whole reading.
        lastReadAt = now
        lastWholeReadAt = now
        needsEverything = false
        turnedAway = false
    }

    /// Nothing is known to be in the zone any more, and nothing was seen in the one that may follow it.
    mutating func zoneWentAway() {
        pending.formUnion(rows.keys)
        holdings = [:]
        seen = []
        isGone = true
        needsEverything = true
    }

    private mutating func takeIn(_ changes: HouseholdDrawerChanges, now: Date, reading: inout HouseholdDrawerReading) {
        isGone = false
        makesAgain = false
        hasSeenZone = true
        if changes.isComplete { turnedAway = false }
        noteAbsent(changes)
        let names = Set(changes.changed.map(\.name))
        for (name, record) in waiting where !names.contains(name) {
            waiting[name] = nil
            consider(record, isNew: false, now: now, reading: &reading)
        }
        // R2: bounded by what one zone may hold and have waiting, twice over (two devices that could not
        // meet may each have filled it). What is past that is asked for again a day later.
        let limit = 2 * Self.maxHoldings
        for record in changes.changed.prefix(limit) {
            consider(record, isNew: true, now: now, reading: &reading)
        }
        if changes.changed.count > limit { turnedAway = true }
        settle(isWhole: changes.isComplete, now: now, reading: &reading)
    }

    /// Notes what the zone no longer holds. The rows stay.
    private mutating func noteAbsent(_ changes: HouseholdDrawerChanges) {
        var absent = changes.removedNames
        if changes.isComplete {
            let present = Set(changes.changed.map(\.name))
            absent += holdings.keys.filter { !present.contains($0) }
            absent += waiting.keys.filter { !present.contains($0) }
        }
        for name in absent {
            holdings[name] = nil
            waiting[name] = nil
        }
    }

    /// The end of a reading: whether it was the whole one a device needs after 60 days, and what it then
    /// forgets.
    private mutating func settle(isWhole: Bool, now: Date, reading: inout HouseholdDrawerReading) {
        if isBackFromAbsence(now: now) {
            guard isWhole else { return }
            reading.rowsForgotten = forgetWhatTheZoneNoLongerShows(now: now)
        }
        seen = seen.filter { rows[$0] != nil || holdings[$0] != nil }
        lastReadAt = now
        if isWhole {
            lastWholeReadAt = now
            needsEverything = false
        }
        reading.isAnswered = !needsEverything
    }

    /// After 60 days with no reading: a row once seen in the zone that it no longer shows was removed on
    /// another device, which has since dropped the removal. The person's own edit of it made meanwhile
    /// stays, unless that edit is itself 60 days old. A row the zone never showed stays too: a list kept
    /// with sync off must not go when it is turned on.
    private mutating func forgetWhatTheZoneNoLongerShows(now: Date) -> Int {
        var forgotten = 0
        for name in seen where holdings[name] == nil {
            guard let row = rows[name] else { continue }
            if pending.contains(name), !isOld(row, now: now) { continue }
            forget(name)
            forgotten += 1
        }
        return forgotten
    }

    // MARK: - One record

    /// Opens one record and merges it, or lets it wait. `isNew` says that the zone holds it now; a record
    /// that was waiting says nothing new about the zone.
    mutating func consider(_ record: HouseholdSealedDrawerRecord, isNew: Bool, now: Date, reading: inout HouseholdDrawerReading) {
        guard Self.isRecordName(Data(record.name.utf8)) else {
            reading.recordsRefused += 1
            return
        }
        if isNew { waiting[record.name] = nil }
        switch sealer.open(record) {
        case .refused:
            reading.recordsRefused += 1
            if isNew { noteRefused(record, now: now) }
        case .newer:
            if isNew {
                remember(HouseholdDrawerHolding(digest: nil, stamp: nil, changeTag: record.changeTag, isNewer: true, since: now),
                         name: record.name)
            }
            if wait(record) { reading.recordsFromNewer += 1 }
        case .row(let row):
            take(row, from: record, isNew: isNew, now: now, reading: &reading)
        }
    }

    /// Merges a row that opened.
    private mutating func take(_ row: HouseholdDrawerRow, from record: HouseholdSealedDrawerRecord, isNew: Bool, now: Date,
                               reading: inout HouseholdDrawerReading) {
        let name = record.name
        let held = rows[name]
        // What this device wrote itself, with a clock that was ahead and has been set right since, does
        // not wait for its time: it is already here.
        if row.stamp.isHeld(at: now), held?.bytes != row.bytes {
            if isNew { noteInZone(row, name: name, changeTag: record.changeTag, now: now) }
            if wait(record) { reading.rowsHeld += 1 }
            return
        }
        guard held != nil || rows.count < Self.maxRows else {
            turnedAway = true
            return
        }
        if isNew { noteInZone(row, name: name, changeTag: record.changeTag, now: now) }
        clock.observe(row.stamp)
        if let held {
            // Ours is better: the zone's copy differs from it, so it goes up.
            guard row.beats(held) else {
                if held.bytes == row.bytes { pending.remove(name) }
                return
            }
        }
        rows[name] = row
        // A row that waited while its zone went away is not in the one that follows: it goes up too.
        if holdings[name]?.digest == row.digest { pending.remove(name) } else { pending.insert(name) }
        reading.rowsTaken += 1
    }

    /// Notes what the zone holds under a name.
    mutating func noteInZone(_ row: HouseholdDrawerRow, name: String, changeTag: String?, now: Date) {
        let digest = row.digest
        var since = now
        // A clock set back since must not keep a removal for longer than its time.
        if let known = holdings[name], known.digest == digest { since = min(known.since, now) }
        remember(HouseholdDrawerHolding(digest: digest, stamp: row.stamp, changeTag: changeTag, isNewer: false, since: since),
                 name: name)
        seen.insert(name)
    }

    /// Notes something that opened to nothing under a name this device holds a row for, so that the row
    /// is written over it.
    private mutating func noteRefused(_ record: HouseholdSealedDrawerRecord, now: Date) {
        holdings[record.name] = nil
        guard rows[record.name] != nil else { return }
        remember(HouseholdDrawerHolding(digest: nil, stamp: nil, changeTag: record.changeTag, isNewer: false, since: now),
                 name: record.name)
    }

    /// Keeps a holding, within the bound.
    private mutating func remember(_ holding: HouseholdDrawerHolding, name: String) {
        guard holdings[name] != nil || rows[name] != nil || holdings.count < Self.maxHoldings else { return }
        holdings[name] = holding
    }

    /// Keeps a record as it arrived, to try again at each reading. Within the bound.
    private mutating func wait(_ record: HouseholdSealedDrawerRecord) -> Bool {
        guard waiting[record.name] != nil || waiting.count < Self.maxWaiting else {
            turnedAway = true
            return false
        }
        waiting[record.name] = record
        return true
    }
}
