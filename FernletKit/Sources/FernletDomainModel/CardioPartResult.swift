// CardioPartResult.swift
// FernletDomainModel
//
// What was done in each part of a guided cardio session, and the one way a synced row keeps the keys a
// newer build wrote (watch plan step 2, owner-approved 2026-12-19).

import Foundation
import FernletFoundation

/// One part of a guided cardio session as it was done: its pace, how long it was held, and what Fernlet
/// measured over it.
///
/// Persisted on ``Workout/cardioPartResults``, so it syncs. It therefore holds nothing read from Apple
/// Health: no heart rate, and a distance or climb only when Fernlet measured it itself.
public nonisolated struct CardioPartResult: Codable, Equatable, Sendable {
    /// Keys a decoded part parks at most (R3).
    public static let maxParkedKeys = 16
    /// The longest part, in seconds (a day). A longer one is corrupt and reads as no time.
    public static let maxSeconds = 86_400
    /// The longest distance or climb a row may carry, in meters.
    public static let maxMeters = 1_000_000.0

    /// The part's pace as its frozen ``CardioPace`` token; nil for a part with none. A token a newer build
    /// wrote reads as nil through ``pace`` and is kept as written.
    public var paceToken: String?
    /// Seconds the part was held, its pauses and lead-in left out.
    public var seconds: Int
    /// Meters covered, as Fernlet measured them; nil when it did not.
    public var distanceMeters: Double?
    /// Meters climbed, as Fernlet measured them; nil when it did not.
    public var elevationGainMeters: Double?
    /// Keys a newer build wrote that this one does not know, kept verbatim and written back on encode.
    public var parkedUnknownKeys: [String: JSONValue] = [:]

    /// The part's pace, or nil for none or one this build does not know.
    public var pace: CardioPace? { paceToken.flatMap(CardioPace.init(rawValue:)) }

    /// Creates a part, dropping a time or a length out of bounds.
    public init(paceToken: String?, seconds: Int, distanceMeters: Double? = nil, elevationGainMeters: Double? = nil) {
        self.paceToken = paceToken
        self.seconds = (0...Self.maxSeconds).contains(seconds) ? seconds : 0
        self.distanceMeters = Self.validMeters(distanceMeters)
        self.elevationGainMeters = Self.validMeters(elevationGainMeters)
    }

    /// Decodes through the bounding initializer; every key may be absent.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            paceToken: try c.decodeIfPresent(String.self, forKey: .paceToken),
            seconds: try c.decodeIfPresent(Int.self, forKey: .seconds) ?? 0,
            distanceMeters: try c.decodeIfPresent(Double.self, forKey: .distanceMeters),
            elevationGainMeters: try c.decodeIfPresent(Double.self, forKey: .elevationGainMeters)
        )
        parkedUnknownKeys = try ParkedKey.unknown(in: decoder, known: Self.knownKeys, limit: Self.maxParkedKeys)
    }

    /// Writes the known keys (optionals only when set), then every parked key back beside them.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(paceToken, forKey: .paceToken)
        try c.encode(seconds, forKey: .seconds)
        try c.encodeIfPresent(distanceMeters, forKey: .distanceMeters)
        try c.encodeIfPresent(elevationGainMeters, forKey: .elevationGainMeters)
        try ParkedKey.write(parkedUnknownKeys, to: encoder, known: Self.knownKeys)
    }

    /// The persisted keys. Renaming a case is a data-format break.
    private enum CodingKeys: String, CodingKey, CaseIterable {
        case paceToken, seconds, distanceMeters, elevationGainMeters
    }

    /// Every key this build reads or writes on a part.
    private static var knownKeys: Set<String> { Set(CodingKeys.allCases.map(\.stringValue)) }

    /// Meters within bounds, or nil for none, a negative or an implausible value.
    static func validMeters(_ meters: Double?) -> Double? {
        guard let meters, meters.isFinite, (0...maxMeters).contains(meters) else { return nil }
        return meters
    }
}

/// A top-level key of a synced value that this build does not know, so a newer build's field survives an
/// edit made here.
nonisolated struct ParkedKey: CodingKey {
    let stringValue: String
    let intValue: Int?
    init(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
    init(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }

    /// Every key in `decoder`'s value that is not in `known`, with its raw value: at most `limit`, taken in
    /// key order so the same input always parks the same keys.
    static func unknown(in decoder: Decoder, known: Set<String>, limit: Int) throws -> [String: JSONValue] {
        let container = try decoder.container(keyedBy: ParkedKey.self)
        let keys = container.allKeys.filter { !known.contains($0.stringValue) }
            .sorted { $0.stringValue < $1.stringValue }.prefix(max(0, limit))
        var parked: [String: JSONValue] = [:]
        for key in keys { parked[key.stringValue] = try container.decode(JSONValue.self, forKey: key) }
        return parked
    }

    /// Writes `parked` back beside the known keys. Nothing is touched when there is nothing parked, so a
    /// value with none keeps its exact shape.
    static func write(_ parked: [String: JSONValue], to encoder: Encoder, known: Set<String>) throws {
        guard !parked.isEmpty else { return }
        var container = encoder.container(keyedBy: ParkedKey.self)
        for (key, value) in parked.sorted(by: { $0.key < $1.key }) where !known.contains(key) {
            try container.encode(value, forKey: ParkedKey(stringValue: key))
        }
    }
}
