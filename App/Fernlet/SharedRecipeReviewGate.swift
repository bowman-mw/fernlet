//
//  SharedRecipeReviewGate.swift
//  Fernlet
//
//  When the review of a recipe shared into Fernlet may open (state-map `shared-recipe-review#0`).
//

import Foundation
import UIKit

/// Decides whether the root may present the review of a waiting share now, must wait for a full-screen
/// view to close, or does nothing (owner pick 2026-12-01: "wait, then open").
///
/// The root checked only its own sheets. Cooking mode, a workout, the camera or the passport are
/// full-screen covers presented from inside a tab; a root sheet cannot present over them, so the
/// review's item stayed set, every later request returned early, and its `onDismiss` (which clears
/// the share and opens the next) never fired. Now a share waits in its inbox while anything is
/// presented over the tab tree, and the root re-checks on a short, bounded interval until it closes.
enum SharedRecipeReviewGate {
    /// What the root does with a waiting share.
    enum Decision: Equatable {
        /// Open the review now.
        case present
        /// A full-screen view (or a tab's own sheet) is up: keep the share and check again shortly.
        case waitForCover
        /// Not now, and nothing to re-check: the launch has not finished, a root sheet or the review is
        /// already up (their own dismissals ask again), or a decoy session must show nothing real.
        case hold
    }

    /// How often the root re-checks while a share waits on a full-screen view.
    static let coverRecheckInterval: Duration = .seconds(2)

    /// The most re-checks one wait makes: two hours at ``coverRecheckInterval``, longer than a cook.
    /// After it, the share still waits in its inbox for the next foreground or root sheet.
    static let coverRecheckLimit = 3_600

    /// The decision for the root's state right now.
    static func decide(
        launcherDone: Bool, rootSheetUp: Bool, reviewShowing: Bool, decoySession: Bool, coverUp: Bool
    ) -> Decision {
        guard launcherDone, !rootSheetUp, !reviewShowing, !decoySession else { return .hold }
        return coverUp ? .waitForCover : .present
    }

    /// Whether anything is presented over the root's tab tree: a tab's full-screen cover or sheet.
    /// The root's own sheets are counted separately (`rootSheetIsCoveringTabs`), and none is up when
    /// this is read, so whatever is presented here belongs to a tab.
    static var somethingCoversTheTabs: Bool {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        let root = windows.first(where: \.isKeyWindow)?.rootViewController
        return root?.presentedViewController != nil
    }
}
