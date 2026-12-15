// HouseholdDay.swift
// FernletHousehold
//
// A local day as a number (household step 4b): what a plant's drink and a pet's walk line say of when, and nothing finer. The
// number is whole days from 1970-01-01 to the date's start of day in the given calendar (the device's), so two people in one
// home, whose devices keep the same calendar, count the same day. A day-flag stamp made of it is UTC midnight of that number:
// inside the core's 24 h hold either way.

import Foundation

/// The day number of a date in a calendar.
public nonisolated enum HouseholdDay {
    /// Whole days from 1970-01-01 to the start of the day `date` falls on in `calendar`. A date before 1970 counts as day 0.
    public static func number(of date: Date, calendar: Calendar) -> UInt32 {
        let start = calendar.startOfDay(for: date)
        // The local start of day, moved by the zone's offset there, is UTC midnight of the same date in any calendar.
        let seconds = start.timeIntervalSince1970 + Double(calendar.timeZone.secondsFromGMT(for: start))
        guard seconds.isFinite, seconds > 0 else { return 0 }
        let days = (seconds / 86_400).rounded(.down)
        guard days < Double(UInt32.max) else { return UInt32.max }
        return UInt32(days)
    }
}
