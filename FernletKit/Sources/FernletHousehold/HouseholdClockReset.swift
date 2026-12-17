// HouseholdClockReset.swift
// FernletHousehold
//
// A clock that was set far ahead for a while and has been set right since (switch-on review, finding 9). The
// hybrid clock never goes below the last stamp it handed out, so without this everything the phone wrote after
// would be dated like that too, and every other phone would hold it until that date came.
//
// - WHEN. The last stamp is more than a day ahead of the clock. That looks the same on a phone whose clock is
//   now BEHIND, and there the rule must not change: its stamps have to go on above what everyone has applied, or
//   its edits would lose and its rows would be dated back. Two things tell the cases apart: the newest date the
//   carrier itself put on a record this phone read or wrote, and the rows other people signed, which a right clock
//   does not take far ahead of their time. (It does take roster statements and key wraps. They count all the same:
//   in a household just begun nothing else says it, and counting one too many only leaves things as they were.) If either is ahead of this clock too, the clock is behind and nothing is let go.
// - WHAT. The clock begins again from the rows that are not ahead. What this phone holds that is ahead is dated
//   now, oldest first: rows everybody may write at once, its person's own by drafts its identity signs. An edit of
//   such a row takes its place whatever the stamps say. Roster statements and key wraps are left: nobody holds
//   them for their date.
// - NOT KNOWN. Whether somebody changed the same line while it was held. Dated now, this phone's version, the one
//   its person sees, wins.

import Foundation

extension HouseholdStamp {
    /// Whether this stamp is so far ahead of `other` that a phone reading at `other`'s time would hold it.
    func isFarAhead(of other: HouseholdStamp) -> Bool { isHeld(at: other.date) }
}

extension HouseholdClock {
    /// Whether the carrier's own date says that a clock showing `now` is behind.
    static func isBehind(_ now: Date, carrierDate: Date?) -> Bool {
        carrierDate.map { $0.timeIntervalSince(now) > HouseholdBounds.stampHoldSeconds } ?? false
    }

    /// A clock that has seen only those of `stamps` that are not far ahead of `now`.
    static func beginningAgain(from stamps: some Sequence<HouseholdStamp>, now: Date) -> HouseholdClock {
        var clock = HouseholdClock()
        // R2: bounded by the rows one phone holds.
        for stamp in stamps where !stamp.isHeld(at: now) { clock.observe(stamp) }
        return clock
    }
}

extension HouseholdReplica {
    /// The most of this person's own rows dated again in one refresh, as for rows signed again.
    static let redateBatch = resignBatch

    /// A stamp for something this phone writes now: above everything it has applied, unless that is only a clock
    /// that was far ahead (see the file's head).
    mutating func nextStamp(now: Date) -> HouseholdStamp {
        if clock.latest.isHeld(at: now), !clockIsBehind(now: now) { beginClockAgain(now: now) }
        return clock.tick(now: now)
    }

    /// Whether this phone's clock is behind, as far as it can tell: the carrier's date or somebody else's row is
    /// more than a day ahead of it.
    func clockIsBehind(now: Date) -> Bool {
        if HouseholdClock.isBehind(now, carrierDate: carrierDate) { return true }
        return rows.values.contains { row in
            guard let author = row.author, author != me else { return false }
            return row.header.stamp.isHeld(at: now)
        }
    }

    private mutating func beginClockAgain(now: Date) {
        let stamps = rows.values.lazy.filter {
            $0.header.kind.known != .roster && $0.header.kind.known?.mergeRule != .dayFlag
        }.map(\.header.stamp)
        clock = .beginningAgain(from: stamps, now: now)
    }

    /// Notes the newest date the carrier put on a record. It only moves on.
    mutating func noteCarrierDate(_ date: Date?) {
        guard let date, carrierDate.map({ $0 < date }) ?? true else { return }
        carrierDate = date
        isDirty = true
    }

    /// Dates now what this phone holds that is dated far ahead, once its clock is right again. Rows everybody may
    /// write are written at once; the person's own come back as drafts for this phone's identity to sign, and
    /// ``commit(_:)`` puts them in place. Nothing while the clock is behind, and nothing in an ordinary refresh.
    public mutating func redateWhatIsAhead(now: Date) -> [HouseholdAuthoredDraft] {
        guard status == .active, roster.view.isCurrent(device: device.signing, of: me) else { return [] }
        let ahead = rows.filter { $0.value.header.stamp.isHeld(at: now) && mayRedate($0.value) }
        guard !ahead.isEmpty, !clockIsBehind(now: now) else { return [] }
        var drafts: [HouseholdAuthoredDraft] = []
        // R2: bounded by the rows one phone holds.
        for (name, row) in ahead.sorted(by: { ($0.value.header.stamp, $0.key) < ($1.value.header.stamp, $1.key) }) {
            switch row {
            case .joint(let joint): redate(joint, name: name, now: now)
            case .authored(let authored):
                guard drafts.count < Self.redateBatch else { continue }
                let header = authored.header.dated(nextStamp(now: now))
                if let draft = try? HouseholdAuthoredDraft(header: header, author: me, device: device.signing, body: authored.body) {
                    drafts.append(draft)
                }
            }
        }
        return drafts
    }

    /// Whether a row that is ahead is this phone's to date again: never a newer Fernlet's, whose form this one
    /// cannot write; of the person's own, not one a phone that is out signed (that is signed again first), and a
    /// device's own row only by that device.
    private func mayRedate(_ row: HouseholdLastingRow) -> Bool {
        guard let kind = row.header.kind.known, kind != .roster, kind != .keyWrap,
              !HouseholdReplica.isFromANewerFernlet(row) else { return false }
        guard case .authored(let authored) = row else { return true }
        guard authored.author == me, !isByAPhoneThatIsOut(row) else { return false }
        return kind != .device || authored.device == device.signing
    }

    /// Writes a joint row again, dated now. A day flag says nothing finer than its day: one for a day far ahead
    /// gives way to an unset one for the day before, which any flag somebody sets replaces.
    private mutating func redate(_ row: HouseholdJointRow, name: String, now: Date) {
        let isDayFlag = row.header.kind.known?.mergeRule == .dayFlag
        let day = HouseholdStamp(milliseconds: UInt64(max(0, now.timeIntervalSince1970 * 1000)), counter: 0, tieBreak: 0).dayNumber
        let stamp = isDayFlag ? .dayFlag(day: max(day, 1) - 1, flag: false) : nextStamp(now: now)
        guard let again = try? HouseholdJointRow(header: row.header.dated(stamp), body: row.body) else { return }
        pendingOwn.insert(name)
        _ = replace(name, with: .joint(again))
        isDirty = true
    }
}
