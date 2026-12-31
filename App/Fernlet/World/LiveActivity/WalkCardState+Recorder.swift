// WalkCardState+Recorder.swift
// Fernlet (app target).
//
// The walk card's snapshot from the walk recorder's own values (hike Live Activity step 2, 2026-12-30). The
// widget extension links no FernletKit product, so the part that reads `RoutePoint` and `WorldWalkRecorder`
// lives here; everything it decides is `WalkCardState.make` in the shared file.

import Foundation
import WorldMapStore

nonisolated extension WalkActivityAttributes.Kind {
    /// The card's kind for the recorder's.
    init(_ kind: WorldWalkRecorder.Kind) {
        switch kind {
        case .walk: self = .walk
        case .run: self = .run
        }
    }
}

nonisolated extension WalkCardState {
    /// The card while the walk records, from the recorder's `points`, `liveClimb` and `kind`: the live climb is
    /// the part later readings can't take back, so the card's number never goes down.
    static func walking(points: [RoutePoint], liveClimb: (up: Double, down: Double)?,
                        kind: WorldWalkRecorder.Kind) -> WalkActivityAttributes.ContentState {
        make(kind: WalkActivityAttributes.Kind(kind), metres: WorldRouteCodec.length(of: points), climb: liveClimb,
             altitudes: points.map(\.altitude))
    }

    /// The card's fixed part for a walk that started at `started` (the recorder's), in the app's units.
    static func attributes(started: Date, imperial: Bool) -> WalkActivityAttributes {
        WalkActivityAttributes(started: started, imperial: imperial)
    }
}

extension WalkCardState {
    /// The "done" card for a finished walk: its logged numbers (`Walk.climb`, never less than the last live one).
    /// On the main actor, as the finished walk's own numbers are.
    @MainActor
    static func done(_ walk: WorldWalkRecorder.Walk) -> WalkActivityAttributes.ContentState {
        make(kind: WalkActivityAttributes.Kind(walk.kind), metres: walk.metres, climb: walk.climb,
             altitudes: walk.points.map(\.altitude), phase: .done, ended: walk.ended)
    }
}
