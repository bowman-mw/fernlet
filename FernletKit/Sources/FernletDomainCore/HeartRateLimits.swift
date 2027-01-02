// HeartRateLimits.swift
// FernletDomainCore
//
// The two heart-rate numbers the core's own counters need. `HeartRateZones.plausibleBPM` and
// `MaxHeartRateLearning.sustainedSeconds` in FernletDomainModel are these, by their older names.

import Foundation

/// The limits a live heart-rate reading is held to, wherever it is counted.
public nonisolated enum HeartRateLimits {
    /// The live readings taken as real heart rates, in beats per minute; anything else is sensor noise.
    public static let plausibleBPM: ClosedRange<Int> = 25...250
    /// How long a rate must be held to count, in seconds.
    public static let sustainedSeconds = 15
}
