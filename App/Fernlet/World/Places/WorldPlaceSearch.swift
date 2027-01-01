import Foundation
import WorldMapStore

/// One place a search found, in plain values: what the Add a place screen lists under its field.
///
/// Held in memory only, while the list is on screen. Nothing of it is ever written: a place the person adds keeps the
/// name in the name field and the point under the pin at the moment they tap Download, both of which they may have
/// changed (the hotel check-in's rule, owner 2026-12-01, for Apple's terms on storing its map data).
nonisolated struct WorldPlaceSearchHit: Identifiable, Equatable, Sendable {
    /// Its place in the answer, first is 0.
    let id: Int
    /// What the place is called.
    let name: String
    /// A short line that tells it from others of the same name (its town and region), or empty.
    let detail: String
    /// Where it is.
    let point: GeoPoint
}

/// The seam a place is searched for by name through (watch plan step 10c, build step 10; owner's pick 1, 2027-01-01:
/// the search goes through Apple).
///
/// One caller: the Add a place screen of Settings › Home map › Offline maps, on the person's Return in its search
/// field, while that screen is open, never in a decoy and never by itself. The words the person typed go to the search
/// provider, with the area the screen's map is showing as a hint. Phase 1's search is Apple's (`ApplePlaceSearch`, in
/// `AppleMutedBaseMap.swift`, the one MapKit file). Tests stand in fixed answers.
@MainActor
protocol WorldPlaceSearching {
    /// The places called something like `words`, best first, at most ``WorldPlaceSearchRules/maxHits``; empty when
    /// there are none, nil when no answer came (offline, throttled). `area` is what the screen's map shows, as a hint.
    func places(matching words: String, within area: MapViewport?) async -> [WorldPlaceSearchHit]?
}

/// The limits of a place search.
nonisolated enum WorldPlaceSearchRules {
    /// The most places one answer lists.
    static let maxHits = 5
    /// The most characters of the typed words that are sent.
    static let maxWords = 100

    /// `typed` as it is sent: without the space round it and cut to ``maxWords``, or nil when nothing is left.
    static func words(_ typed: String) -> String? {
        let words = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxWords))
        return words.isEmpty ? nil : words
    }
}
