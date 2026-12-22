// FernletWatchWidgetsBundle.swift
// FernletWatchWidgets
//
// What Fernlet puts on an Apple Watch face, in the Smart Stack and in Control Center (watch plan step 11, approved
// 2026-12-21: picks B to F): Sprout, Water, Next workout and Breathe, and the Water and Breathe controls. They read the one
// small file the watch app shares with them (`WatchShared`) and nothing else: no network, no Apple Health, no place, and
// nothing private is in that file. `WatchBoundaryTests` holds what this target compiles, links and imports.

import SwiftUI
import WidgetKit

/// Every piece, card and control of the watch. One that is not listed here is never offered.
@main
struct FernletWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SproutPieceWidget()
        WaterPieceWidget()
        WorkoutPieceWidget()
        BreathePieceWidget()
        WatchWaterControl()
        WatchBreatheControl()
    }
}
