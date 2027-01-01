// WalkActivityAttributes.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The ActivityKit contract for the walk's Live Activity (hike Live Activity step 2, 2026-12-30): how far a
// walk started on the World map has gone and how much it has climbed, on the Lock Screen and in the Dynamic
// Island. The APP target requests and updates the activity; the WIDGET target renders it (`WalkLiveActivity`).
// Both compile this file through the FernletWidgets folder's build-file exception set, as
// CookingActivityAttributes.swift is.
//
// S3 wall: plain Codable/Hashable value types only, no app or FernletKit imports. The card carries numbers
// and nothing else: never a place, a name or a line of the map. The time ticks by itself
// (`Text(timerInterval:)` from ``WalkActivityAttributes/started``), so the content changes only when a shown
// number does (`WalkCardRule`).

import ActivityKit
import Foundation

/// The ActivityKit contract for a walk's Live Activity: when it started and which units it reads in, plus the
/// ``ContentState`` snapshot of its distance and climb.
///
/// `nonisolated`, with its nested types, so the app target's default main-actor isolation does not make its
/// `ActivityAttributes` conformance an isolated one (see ``CookingActivityAttributes``).
nonisolated struct WalkActivityAttributes: ActivityAttributes {
    /// What is recorded. The raw values are frozen tokens (they cross to the widget's process).
    nonisolated enum Kind: String, Codable, Hashable, Sendable {
        /// A walk, and Walk or run together until its pace decides at the end.
        case walk
        /// A saved run route again, or an outing whose pace made it a run.
        case run
    }

    /// When the walk started: the lower end of the card's ticking time.
    var started: Date
    /// Whether the card reads miles and feet (the app's locale rule when the walk started), else kilometres and
    /// metres.
    var imperial: Bool

    /// The walk so far, or its totals once it is over.
    nonisolated struct ContentState: Codable, Hashable {
        /// Whether the walk still records. The raw values are frozen tokens.
        nonisolated enum Phase: String, Codable, Hashable, Sendable {
            /// Recording: the time ticks.
            case walking
            /// Over: "Walk done" with the totals.
            case done
        }

        /// A walk or a run. In the state, not the attributes: Walk or run together is a walk until its pace
        /// decides at the end, and the "done" card names what was logged.
        var kind: Kind
        /// The line's length in metres.
        var metres: Double
        /// The metres climbed and gone down; nil until the heights can be trusted (never a guess).
        var up: Double?
        var down: Double?
        /// The hill so far: at most ``WalkCardState/maxColumns`` heights, oldest first, 0 the lowest and 255 the
        /// highest; empty until there is a climb to draw.
        var profile: [UInt8]
        /// Walking, or done.
        var phase: Phase
        /// When the walk ended; nil while it records.
        var ended: Date?
    }
}
