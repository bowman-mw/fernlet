import Foundation
import WidgetKit

/// Redraws the faces, the cards and the Water control when what they show has changed (watch plan step 11). watchOS lets a
/// face redraw only so many times a day, so each change asks for the pieces it touches and no other: a set done in a workout
/// never redraws Water. The one file of the watch app that speaks to WidgetKit.
@MainActor
enum WatchPieceReloads {
    /// The keeper of the watch app, with every change of its everyday side followed from the start.
    static func followedKeeper() -> WatchRunKeeper {
        // Read first: the keeper puts right what the last launch left, such as a run that is gone, as it is made.
        let left = WatchWater.shared()
        let keeper = WatchRunKeeper()
        var shown = left ?? keeper.everyday.shared
        let follow = { [weak everyday = keeper.everyday] in
            guard let now = everyday?.shared else { return }
            reload(WatchPiece.changed(from: shown, to: now, at: Date()))
            shown = now
        }
        keeper.everyday.onChange = follow
        follow()
        return keeper
    }

    private static func reload(_ pieces: Set<WatchPiece>) {
        for piece in pieces { WidgetCenter.shared.reloadTimelines(ofKind: piece.rawValue) }
        if pieces.contains(.water) { ControlCenter.shared.reloadControls(ofKind: WatchPiece.waterControl) }
        // The bedtime moved, so the half hour before it did.
        if pieces.contains(.breathe) { WidgetCenter.shared.invalidateRelevance(ofKind: WatchPiece.breathe.rawValue) }
    }
}
