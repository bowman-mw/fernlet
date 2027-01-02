// MuscleGroup.swift
// FernletDomainWire
//
// The muscle tokens. Their names for screens and their body region stay in FernletDomainModel.

import Foundation

/// The granular muscle taxonomy exercises target and injuries avoid.
///
/// Persisted in day rows AND in the safety-relevant ``WorkoutProfile`` avoided-muscles set, so
/// both decode tolerantly with parked tokens (dropping an avoided muscle would silently un-avoid
/// it). `fromLegacyString` maps the old coarse strings from early catalogs.
public nonisolated enum MuscleGroup: String, Codable, CaseIterable, Identifiable, Sendable {
    case chest
    case upperBack
    case lats
    case lowerBack
    case traps
    case frontDelts
    case sideDelts
    case rearDelts
    case biceps
    case triceps
    case forearms
    case abs
    case obliques
    case quads
    case hamstrings
    case glutes
    case calves
    case adductors
    case abductors
    case fullBody

    public var id: String { rawValue }
}
