// WorkoutRunReadouts.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The numbers a guided run shows beside its current step: the heart-rate cue and the load line. The Live
// Activity carries them in its content state (`WorkoutActivityAttributes.ContentState.Zone` / `.Load` are
// these types), so their field names are FROZEN tokens. Foundation only, so the Apple Watch app can draw
// the same numbers.

import Foundation

/// The numbers behind a cardio segment's heart-rate cue: the zone its pace aims for, and the
/// live reading with the zone's range when there is one (comparison report idea 9).
///
/// Numbers only, never text: the widget words them in its own locale
/// (``WorkoutActivityZoneText``). Every field is optional, so a payload missing one — or the
/// whole `zone` key — still decodes. With `target` alone the cue is the talk test; with `bpm`,
/// `low` and `high` as well it is the live reading ("118 bpm · aim 110–125"). Four scalars:
/// Live Activity payloads are small, and the heart rate itself is never stored anywhere.
nonisolated struct WorkoutRunZone: Codable, Hashable {
    /// The zone the segment's pace aims for (2 for easy and steady, 4 for hard).
    var target: Int?
    /// The latest live heart rate, in beats per minute; nil without a live reading.
    var bpm: Int?
    /// The target zone's range, in beats per minute; nil without a live reading.
    var low: Int?
    var high: Int?

    /// Where a live reading sits against the range — always said in words, never colour alone.
    nonisolated enum Band: String, Hashable {
        /// Under the range: "a little low".
        case low
        /// Within the range: "in range".
        case inRange
        /// Over the range: "a little high".
        case high
    }

    /// Where `bpm` sits against `range`.
    static func band(bpm: Int, range: ClosedRange<Int>) -> Band {
        if bpm < range.lowerBound { return .low }
        return bpm > range.upperBound ? .high : .inRange
    }

    /// The target range, when the cue carries one in order.
    var range: ClosedRange<Int>? {
        guard let low, let high, low <= high else { return nil }
        return low...high
    }

    /// Where the live reading sits, or nil without one — the cue is then the talk test.
    var band: Band? {
        guard let bpm, let range else { return nil }
        return Self.band(bpm: bpm, range: range)
    }

    /// Whether the cue carries a live reading to draw.
    var isLive: Bool { band != nil }
}

/// The time a paused run stands at, drawn as its countdown was ("1:24") in the locale's digits: the
/// runner's grey time and the Lock Screen's "rest 1:24 left".
nonisolated enum GuidedPausedTime {
    /// `seconds` as minutes and seconds, or with hours from an hour up.
    static func clock(_ seconds: Int) -> String {
        let time = Duration.seconds(max(0, seconds))
        return seconds < 3600 ? time.formatted(.time(pattern: .minuteSecond)) : time.formatted(.time(pattern: .hourMinuteSecond))
    }
}

/// The numbers behind the set's load line: the weight the runner shows, the engine's range,
/// and last time's sets, reps and weight.
///
/// Numbers and unit tokens, never text: the widget formats them in its own locale
/// (``WorkoutActivityLoadText``). Every field is optional, so a payload missing one — or the
/// whole `load` key — still decodes. Kept to nine scalars: Live Activity payloads are small.
nonisolated struct WorkoutRunLoad: Codable, Hashable {
    /// The weight the runner shows for this set: the suggestion, preselected, until the lifter
    /// picks another in the app (`GuidedWorkoutRunState.Tracking.selected`).
    var weight: Double?
    /// The engine's suggestion, so the spoken line says "Suggested weight" only while
    /// `weight` still is it.
    var suggested: Double?
    /// The prescribed range, when the engine gave one.
    var rangeLow: Double?
    var rangeHigh: Double?
    /// "lb" | "kg" — the domain `LoadUnit` raw value of `weight` and the range.
    var unitRaw: String?
    /// Last time's sets, reps (as logged: "8", "8-10") and weight for this lift.
    var lastSets: Int?
    var lastReps: String?
    var lastWeight: Double?
    /// "lb" | "kg" for `lastWeight`, or nil when the logged line never said.
    var lastUnitRaw: String?
    /// A dumbbell in each hand: the weights read "20 lb each". Nil otherwise, and from an older app.
    var perHand: Bool?

    /// Nothing to draw: no weight, no range and no last-time numbers.
    var isEmpty: Bool {
        weight == nil && rangeLow == nil && rangeHigh == nil && lastSets == nil && lastWeight == nil
    }
}

/// How far a guided workout outdoors has gone and climbed, beside its current part (hike Live Activity step 6).
///
/// Numbers only, never a place or a piece of the line, and a climb only, never a descent. Every field is optional,
/// so a payload missing one, or the whole `outdoor` key, still decodes. The widget words them as the walk card does
/// (`WalkCardText`). The app fills them from memory at each update of the card and stores them nowhere.
nonisolated struct WorkoutRunOutdoor: Codable, Hashable {
    /// The metres covered so far; nil before the first good reading.
    var metres: Double?
    /// The metres climbed; nil until the heights can be trusted (never a guess).
    var up: Double?
    /// Whether the card reads miles and feet (the app's locale rule), else kilometres and metres.
    var imperial: Bool?

    /// Whether there is a distance to draw.
    var isDrawn: Bool { metres != nil }
}
