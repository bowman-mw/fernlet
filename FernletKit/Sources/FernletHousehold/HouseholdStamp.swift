// HouseholdStamp.swift
// FernletHousehold
//
// The stamp every row carries and the clock that hands stamps out (plan section 2: "A stamp is a
// hybrid clock (time, counter, random tie-break). A phone ticks from the highest stamp it has
// applied; a row stamped more than 24 hours ahead is held and not applied until its time comes, so a
// wrong clock neither wins nor is lost.").

import Foundation

/// When a row was written, as its writer's phone saw it: milliseconds, a counter for writes inside
/// one millisecond, and a random tie-break so two phones never share a stamp.
public nonisolated struct HouseholdStamp: Hashable, Comparable, Sendable {
    /// How many bytes a stamp takes in a row.
    static let byteCount = 20

    /// Milliseconds since 1970.
    public let milliseconds: UInt64
    /// Orders writes that share a millisecond.
    public let counter: UInt32
    /// Random, so equal times on two phones still order the same way everywhere.
    public let tieBreak: UInt64

    /// Makes a stamp.
    public init(milliseconds: UInt64, counter: UInt32, tieBreak: UInt64) {
        self.milliseconds = milliseconds
        self.counter = counter
        self.tieBreak = tieBreak
    }

    /// The stamp's time as a date.
    public var date: Date { Date(timeIntervalSince1970: Double(milliseconds) / 1000) }

    /// Time first, then the counter, then the tie-break.
    public static func < (lhs: HouseholdStamp, rhs: HouseholdStamp) -> Bool {
        if lhs.milliseconds != rhs.milliseconds { return lhs.milliseconds < rhs.milliseconds }
        if lhs.counter != rhs.counter { return lhs.counter < rhs.counter }
        return lhs.tieBreak < rhs.tieBreak
    }

    /// Whether the stamp is too far ahead of `now` to apply yet.
    public func isHeld(at now: Date) -> Bool {
        date.timeIntervalSince(now) > HouseholdBounds.stampHoldSeconds
    }

    /// The stamp of a day flag (a pet's walk line): the day and the flag and nothing finer, so the row
    /// carries no clock reading at all. A later day is newer, and on one day `true` is newer than
    /// `false`.
    public static func dayFlag(day: UInt32, flag: Bool) -> HouseholdStamp {
        HouseholdStamp(milliseconds: UInt64(day) * HouseholdStamp.millisecondsPerDay,
                       counter: flag ? 1 : 0, tieBreak: 0)
    }

    /// Whether this is a stamp ``dayFlag(day:flag:)`` could have made.
    var isDayFlag: Bool {
        tieBreak == 0 && counter <= 1 && milliseconds % HouseholdStamp.millisecondsPerDay == 0
    }

    /// The day a day-flag stamp names.
    var dayNumber: UInt32 {
        UInt32(truncatingIfNeeded: milliseconds / HouseholdStamp.millisecondsPerDay)
    }

    static let millisecondsPerDay: UInt64 = 86_400_000

    func write(to writer: inout HouseholdByteWriter) {
        writer.appendUInt64(milliseconds)
        writer.appendUInt32(counter)
        writer.appendUInt64(tieBreak)
    }

    static func read(from reader: inout HouseholdByteReader) throws(HouseholdDecodingError) -> HouseholdStamp {
        let milliseconds = try reader.readUInt64()
        let counter = try reader.readUInt32()
        let tieBreak = try reader.readUInt64()
        return HouseholdStamp(milliseconds: milliseconds, counter: counter, tieBreak: tieBreak)
    }
}

/// One phone's hybrid clock: it never hands out a stamp at or below one it has applied, whatever the
/// wall clock says.
public nonisolated struct HouseholdClock: Equatable, Sendable {
    /// The highest stamp this phone has applied or handed out.
    public private(set) var latest: HouseholdStamp

    /// A clock that has seen nothing.
    public init() {
        latest = HouseholdStamp(milliseconds: 0, counter: 0, tieBreak: 0)
    }

    /// A clock restored from a stored high-water mark.
    public init(latest: HouseholdStamp) {
        self.latest = latest
    }

    /// A fresh stamp, above everything applied so far. A wall clock that ran backwards cannot make
    /// an edit lose: the time is never taken below the last stamp's.
    public mutating func tick(now: Date) -> HouseholdStamp {
        let wall = UInt64(max(0, now.timeIntervalSince1970 * 1000))
        let next: HouseholdStamp
        if wall > latest.milliseconds {
            next = HouseholdStamp(milliseconds: wall, counter: 0, tieBreak: HouseholdRandom.word())
        } else if latest.counter < UInt32.max {
            next = HouseholdStamp(milliseconds: latest.milliseconds, counter: latest.counter + 1,
                                  tieBreak: HouseholdRandom.word())
        } else {
            next = HouseholdStamp(milliseconds: latest.milliseconds + 1, counter: 0,
                                  tieBreak: HouseholdRandom.word())
        }
        latest = next
        return next
    }

    /// Notes a stamp this phone has applied, so later ticks land above it.
    public mutating func observe(_ stamp: HouseholdStamp) {
        if stamp > latest { latest = stamp }
    }
}
