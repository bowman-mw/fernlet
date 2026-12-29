// RowingLog.swift
// FernletDomainModel
//
// A row on a rowing machine, logged the way the monitor shows it (owner's picks 2026-12-11): time to
// the tenth of a second, distance in meters, and the average /500 m split worked out from the two,
// never typed. One piece, or a set of pieces with rest between them (4 × 1000 m with 2:00 rest).

import Foundation

/// One rowing piece: how long it took and how far it went.
///
/// Time is kept to the tenth of a second, as an erg monitor shows it; distance in whole meters. The
/// split is worked out, never stored, so it can never disagree with the time and meters it came from.
public nonisolated struct RowingPiece: Codable, Equatable, Sendable {
    /// The piece's time in seconds, to the tenth.
    public var seconds: Double
    /// The piece's distance in meters.
    public var meters: Int

    /// Creates a piece; the time is rounded to the tenth of a second.
    public init(seconds: Double, meters: Int) {
        self.seconds = RowingClock.roundedToTenth(seconds)
        self.meters = meters
    }

    /// A time and a distance a piece can carry: both above zero and within ``RowingLog``'s bounds.
    public var isValid: Bool {
        seconds.isFinite && seconds > 0 && seconds <= RowingLog.maxPieceSeconds
            && meters > 0 && meters <= RowingLog.maxPieceMeters
    }

    /// The piece's average time per 500 m, in seconds, or nil for a piece without a distance.
    public var splitSeconds: Double? {
        RowingClock.split(seconds: seconds, meters: meters)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Tolerant of missing values: ``RowingLog`` drops a piece that does not read as valid
        // rather than failing the day it lives in.
        seconds = RowingClock.roundedToTenth(try c.decodeIfPresent(Double.self, forKey: .seconds) ?? 0)
        meters = try c.decodeIfPresent(Int.self, forKey: .meters) ?? 0
    }

    /// The persisted keys. Renaming one is a data-format break.
    private enum CodingKeys: String, CodingKey {
        case seconds, meters
    }
}

/// How the pieces of an interval row were set: each one a fixed distance (4 × 1000 m) or a fixed
/// time (8 × 2:00). Only what the entry pre-fills depends on it; every piece records both its time
/// and its meters either way.
///
/// FROZEN tokens: persisted in ``RowingLog/pieceKindToken``. Display words live in the app's catalog.
public nonisolated enum RowingPieceKind: String, Codable, CaseIterable, Sendable {
    /// Every piece is the same distance; its time is what is written down.
    case distance
    /// Every piece is the same time; its meters are what is written down.
    case time
}

/// A row on a rowing machine as the monitor shows it: one piece, or a set of pieces with rest
/// between them.
///
/// Stored on ``Workout/rowingLog``, an additive optional field: nil on every row written before it
/// existed and on every workout that is not a row. The totals — time working, meters, the average
/// /500 m split — are always summed from the pieces. ``Workout/duration`` and
/// ``Workout/distanceMiles`` are filled from the same totals when the whole workout is the row, so
/// scoring, weekly totals and Apple Health keep reading what they always read, and a build that
/// predates this field (and drops it on a re-save) keeps the minutes and the distance.
///
/// Forward compatible: a key a newer build adds is parked verbatim in ``parkedUnknownKeys`` and
/// written back on encode (the ``ExerciseResult`` pattern). Bounded where it enters (R3): at most
/// ``maxPieces`` pieces, and a piece that does not read as valid is dropped.
public nonisolated struct RowingLog: Codable, Equatable, Sendable {
    /// The most pieces one row may hold.
    public static let maxPieces = 30
    /// The longest piece, in seconds (ten hours).
    public static let maxPieceSeconds = 36_000.0
    /// The longest piece, in meters.
    public static let maxPieceMeters = 100_000
    /// The longest rest between two pieces, in seconds.
    public static let maxRestSeconds = 3_600
    /// Unknown keys a decoded log parks at most (R3).
    public static let maxParkedKeys = 16
    /// Meters in a mile, for the distance the workout row keeps in miles.
    public static let metersPerMile = 1_609.344

    /// The pieces in the order they were rowed; one for a single piece.
    public var pieces: [RowingPiece]
    /// The rest between two pieces, in seconds; nil for a single piece or when none was given.
    public var restSeconds: Int?
    /// ``RowingPieceKind`` as its frozen token; nil for a single piece. A token a newer build wrote
    /// reads as nil through ``pieceKind`` and is kept as written.
    public var pieceKindToken: String?
    /// On a guided session's row: the minutes the run itself held before the row's numbers were
    /// added (``Workout/applyRowingLog(_:)`` keeps it from the first entry on). The workout keeps the
    /// longer of these and the row's own, so a warm-up still counts and a corrected row still
    /// shortens a mistyped one. Nil on every row logged by hand.
    public var heldMinutes: Int?
    /// Keys a newer build wrote that this one does not know, kept verbatim and re-emitted on encode.
    public var parkedUnknownKeys: [String: JSONValue] = [:]

    /// The most minutes ``heldMinutes`` may carry (a day).
    public static let maxHeldMinutes = 1_440

    /// Creates a log from its pieces, keeping only valid ones (at most ``maxPieces``), and a rest
    /// within ``maxRestSeconds`` (nil for a single piece).
    public init(pieces: [RowingPiece], restSeconds: Int? = nil, pieceKind: RowingPieceKind? = nil) {
        self.pieces = Self.validPieces(pieces)
        self.restSeconds = self.pieces.count > 1 ? Self.validRest(restSeconds) : nil
        self.pieceKindToken = self.pieces.count > 1 ? pieceKind?.rawValue : nil
    }

    /// How the pieces were set, or nil for a single piece or a token this build does not know.
    public var pieceKind: RowingPieceKind? { pieceKindToken.flatMap(RowingPieceKind.init(rawValue:)) }

    /// Whether the row is a set of pieces rather than one.
    public var isIntervals: Bool { pieces.count > 1 }

    /// Whether there is anything to record.
    public var isEmpty: Bool { pieces.isEmpty }

    /// The time spent rowing, summed from the pieces, in seconds — rest left out.
    public var workSeconds: Double {
        RowingClock.roundedToTenth(pieces.reduce(0) { $0 + $1.seconds })
    }

    /// The meters rowed, summed from the pieces.
    public var totalMeters: Int {
        pieces.reduce(0) { $0 + $1.meters }
    }

    /// The average time per 500 m over every piece, in seconds: the time working over the meters
    /// rowed, so a longer piece weighs more. Nil when nothing was rowed.
    public var averageSplitSeconds: Double? {
        RowingClock.split(seconds: workSeconds, meters: totalMeters)
    }

    /// The whole session, in seconds: the time working and the rests between the pieces.
    public var sessionSeconds: Double {
        let rests = Double((restSeconds ?? 0) * max(0, pieces.count - 1))
        return workSeconds + rests
    }

    /// The whole minutes the workout row keeps (``Workout/duration``): the session rounded to the
    /// nearest minute, at least one; nil when nothing was rowed.
    public var durationMinutes: Int? {
        guard !pieces.isEmpty else { return nil }
        return max(1, Int((sessionSeconds / 60).rounded()))
    }

    /// The distance the workout row keeps in miles (``Workout/distanceMiles``); nil when nothing
    /// was rowed.
    public var distanceMiles: Double? {
        guard totalMeters > 0 else { return nil }
        return Double(totalMeters) / Self.metersPerMile
    }

    /// The pieces that read as valid, at most ``maxPieces`` of them.
    static func validPieces(_ pieces: [RowingPiece]) -> [RowingPiece] {
        Array(pieces.prefix(maxPieces * 2).filter(\.isValid).prefix(maxPieces))
    }

    /// Held minutes within bounds, or nil for none or a value past ``maxHeldMinutes``.
    static func validHeld(_ minutes: Int?) -> Int? {
        guard let minutes, minutes > 0, minutes <= maxHeldMinutes else { return nil }
        return minutes
    }

    /// A rest within bounds, or nil for none, a negative one, or one past ``maxRestSeconds``.
    static func validRest(_ seconds: Int?) -> Int? {
        guard let seconds, seconds > 0, seconds <= maxRestSeconds else { return nil }
        return seconds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stored = try c.decodeIfPresent([RowingPiece].self, forKey: .pieces) ?? []
        pieces = Self.validPieces(stored)
        restSeconds = Self.validRest(try c.decodeIfPresent(Int.self, forKey: .restSeconds))
        pieceKindToken = try c.decodeIfPresent(String.self, forKey: .pieceKindToken)
        heldMinutes = Self.validHeld(try c.decodeIfPresent(Int.self, forKey: .heldMinutes))
        parkedUnknownKeys = try Self.parkedKeys(from: decoder)
    }

    /// Writes the known keys (optionals only when set), then every parked key back at the top level.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pieces, forKey: .pieces)
        try c.encodeIfPresent(restSeconds, forKey: .restSeconds)
        try c.encodeIfPresent(pieceKindToken, forKey: .pieceKindToken)
        try c.encodeIfPresent(heldMinutes, forKey: .heldMinutes)
        guard !parkedUnknownKeys.isEmpty else { return }
        let known = Set(CodingKeys.allCases.map(\.stringValue))
        var parked = encoder.container(keyedBy: RowingParkedKey.self)
        for (key, value) in parkedUnknownKeys.sorted(by: { $0.key < $1.key }) where !known.contains(key) {
            try parked.encode(value, forKey: RowingParkedKey(stringValue: key))
        }
    }

    /// The persisted keys. Renaming a case is a data-format break.
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case pieces, restSeconds, pieceKindToken, heldMinutes
    }

    /// Every top-level key this build does not know, with its raw value — at most ``maxParkedKeys``,
    /// taken in key order so the same input always parks the same keys.
    private static func parkedKeys(from decoder: Decoder) throws -> [String: JSONValue] {
        let known = Set(CodingKeys.allCases.map(\.stringValue))
        let container = try decoder.container(keyedBy: RowingParkedKey.self)
        let unknown = container.allKeys.filter { !known.contains($0.stringValue) }
            .sorted { $0.stringValue < $1.stringValue }
            .prefix(maxParkedKeys)
        var parked: [String: JSONValue] = [:]
        for key in unknown {
            parked[key.stringValue] = try container.decode(JSONValue.self, forKey: key)
        }
        return parked
    }
}

/// A `CodingKey` that admits any string — how ``RowingLog`` finds the keys a newer build added and
/// writes them back by name.
private nonisolated struct RowingParkedKey: CodingKey {
    let stringValue: String
    let intValue: Int?
    init(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
    init(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
}

/// An erg monitor's clock: times to the tenth of a second written "7:32.4" (or "1:02:03.5"), read
/// back from what a person types, and the /500 m split worked out from a time and a distance.
///
/// The written form is the monitor's own, a number format rather than words, so it is the same in
/// every language. Reading is forgiving: a comma works as the decimal mark, and a bare number is
/// minutes, as every other Duration field reads it ("20" is 20:00).
public nonisolated enum RowingClock {
    /// Longest text read, in characters (R2: every parse below is bounded by it).
    public static let maxInputLength = 16

    /// `seconds` rounded to the nearest tenth.
    public static func roundedToTenth(_ seconds: Double) -> Double {
        guard seconds.isFinite else { return 0 }
        return (seconds * 10).rounded() / 10
    }

    /// The time per 500 m for `seconds` over `meters`, to the tenth; nil without a positive time and
    /// distance.
    public static func split(seconds: Double, meters: Int) -> Double? {
        guard seconds.isFinite, seconds > 0, meters > 0 else { return nil }
        return roundedToTenth(seconds * 500 / Double(meters))
    }

    /// `seconds` as the monitor writes it: "7:32.4", "0:45.0", "1:02:03.5".
    public static func text(seconds: Double) -> String {
        let tenths = max(0, Int((roundedToTenth(seconds) * 10).rounded()))
        let hours = tenths / 36_000
        let minutes = (tenths / 600) % 60
        let wholeSeconds = (tenths / 10) % 60
        let tenth = tenths % 10
        let secondsPart = (wholeSeconds < 10 ? "0" : "") + "\(wholeSeconds).\(tenth)"
        guard hours > 0 else { return "\(minutes):\(secondsPart)" }
        return "\(hours):" + (minutes < 10 ? "0" : "") + "\(minutes):\(secondsPart)"
    }

    /// A whole-second rest as the monitor writes it: "2:00", "0:45".
    public static func restText(seconds: Int) -> String {
        let clamped = max(0, seconds)
        let rest = clamped % 60
        return "\(clamped / 60):" + (rest < 10 ? "0" : "") + "\(rest)"
    }

    /// The seconds a typed time stands for, or nil for text that is not a time above zero.
    ///
    /// "7:32.4" and "7:32,4" are 7 min 32.4 s; "1:02:03" is an hour, two minutes and three seconds;
    /// a bare "20" or "7.5" is minutes. Seconds (and minutes under an hour) must be under 60.
    public static func seconds(from text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxInputLength else { return nil }
        let parts = trimmed.replacingOccurrences(of: ",", with: ".").split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        let values = parts.map { Double(String($0)) }
        guard values.allSatisfy({ $0 != nil }) else { return nil }
        let numbers = values.compactMap { $0 }
        guard numbers.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        // Only the last part may carry a fraction: "7.5" is minutes, "7.5:30" is not a time.
        guard numbers.dropLast().allSatisfy({ $0 == $0.rounded() }) else { return nil }
        let total: Double
        switch numbers.count {
        case 1:
            total = numbers[0] * 60
        case 2:
            guard numbers[1] < 60 else { return nil }
            total = numbers[0] * 60 + numbers[1]
        default:
            guard numbers[1] < 60, numbers[2] < 60 else { return nil }
            total = numbers[0] * 3_600 + numbers[1] * 60 + numbers[2]
        }
        let rounded = roundedToTenth(total)
        guard rounded > 0, rounded <= RowingLog.maxPieceSeconds else { return nil }
        return rounded
    }
}

// MARK: - The workout's row

extension RowingLog {
    /// The frozen catalog name of the rowing machine, which a gym session's line starts with
    /// ("Rowing machine - 20 min easy"). Plan text, never localized.
    public static let machineName = "Rowing machine"

    /// Whether a logged or planned line is a row on the rowing machine ("Rowing machine - 20 min",
    /// "Rowing machine").
    public static func namesRowingMachine(_ line: String) -> Bool {
        let written = line.trimmingCharacters(in: .whitespaces).lowercased()
        return ([machineName.lowercased()] + WorkoutExerciseCatalog.otherNames(of: machineName)).contains(where: written.hasPrefix)
    }
}

extension Workout {
    /// Whether the whole workout is the row: a Rowing activity, from the Log sheet or a guided
    /// session on the rowing machine. Its minutes and distance then come from the row's totals.
    public var isWholeRow: Bool { activityType == .rowing }

    /// Whether this workout has a row the person can log the monitor's numbers for: a Rowing
    /// activity, a gym session with a "Rowing machine" line, or one that already carries a log.
    public var offersRowingLog: Bool {
        isWholeRow || rowingLog != nil || exerciseLines.prefix(Self.maxExerciseResults).contains(where: RowingLog.namesRowingMachine)
    }

    /// Records `log` as this workout's row (nil or an empty log clears it).
    ///
    /// When the whole workout is the row (``isWholeRow``) its ``duration`` and ``distanceMiles`` are
    /// filled from the totals, so scoring, weekly totals and Apple Health read the monitor's numbers.
    /// A guided session keeps the longer of the minutes its run held and the row's, since the run's
    /// minutes also count any warm-up: the run's own minutes are kept on the log
    /// (``RowingLog/heldMinutes``) from the first entry, so a corrected row is measured against them,
    /// never against an earlier entry's. On a gym session the row is one line of several: the
    /// session's own minutes and distance are left as they are. Clearing a guided row's log puts
    /// its run's minutes back; any other row's are left as they stand.
    public mutating func applyRowingLog(_ log: RowingLog?) {
        let held = guidedHeldMinutes
        guard var log, !log.isEmpty else {
            if isWholeRow, rowingLog != nil, let held { duration = held }
            rowingLog = nil
            return
        }
        log.heldMinutes = held
        rowingLog = log
        guard isWholeRow else { return }
        if let minutes = log.durationMinutes {
            duration = max(held ?? 0, minutes)
        }
        distanceMiles = log.distanceMiles
    }

    /// The minutes a guided session's run held before any row was entered: kept on the row's log
    /// once there is one, else the row's minutes as they stand. Nil on a row logged by hand.
    private var guidedHeldMinutes: Int? {
        guard loggedFromGuidedSession == true else { return nil }
        if let rowingLog { return rowingLog.heldMinutes }
        return RowingLog.validHeld(duration)
    }
}
