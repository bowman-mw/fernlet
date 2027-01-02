// SessionKind.swift
// FernletDomainWire

import Foundation

/// The kind of training session (strength, full-body, cardio, mobility, sport).
///
/// Cardio/mobility sessions render their conditioning descriptor directly; the others are filled
/// from the catalog via slots.
public nonisolated enum SessionKind: String, CaseIterable, Sendable {
    case strength
    case fullBody
    case cardio
    case mobility
    case sport
}
