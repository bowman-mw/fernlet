//
//  SharedRecipeReviewGate.swift
//  Fernlet
//
//  When the review of a recipe shared into Fernlet may open (state-map `shared-recipe-review#0`), which
//  waiting share opens by itself, which wait behind the Food page's row, and how a review ends
//  (owner picks 2026-12-03).
//

import AppServices
import FernletUI
import Foundation
import SwiftUI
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
        /// A logged strip is up ("Meal logged", with its Undo): keep the share until the strip has gone,
        /// by itself or by a tap on it, or the review opens over it unread (2026-12-19). The root asks
        /// again at that moment (``LoggedStripGone``).
        case waitForStrip
        /// Not now, and nothing to re-check: the launch has not finished, a root sheet or the review is
        /// already up (their own dismissals ask again), a decoy session must show nothing real, or the
        /// app is in the background (coming to the front asks again).
        case hold
    }

    /// How often the root re-checks while a share waits on a full-screen view.
    static let coverRecheckInterval: Duration = .seconds(2)

    /// The most re-checks one wait makes: two hours at ``coverRecheckInterval``, longer than a cook.
    /// After it, the share still waits in its inbox for the next foreground or root sheet.
    static let coverRecheckLimit = 3_600

    /// The decision for the root's state right now.
    ///
    /// Nothing opens while the app is in the background (`inBackground`): a review opened there was
    /// marked as shown though nobody saw it, and the share behind it then never opened by itself again.
    ///
    /// A full-screen view is answered before a strip (`stripUp`): the strip is behind it, and the root
    /// asks again when the view has gone.
    static func decide(
        launcherDone: Bool, rootSheetUp: Bool, reviewShowing: Bool, decoySession: Bool, coverUp: Bool,
        stripUp: Bool, inBackground: Bool
    ) -> Decision {
        guard launcherDone, !rootSheetUp, !reviewShowing, !decoySession, !inBackground else { return .hold }
        if coverUp { return .waitForCover }
        return stripUp ? .waitForStrip : .present
    }

    /// Whether the app is in the background right now. Asked of UIKit at the moment of the decision:
    /// the root's `scenePhase` is a copy from when a long-lived task began (the launch hand-over, the
    /// wait for a full-screen view), so it can say "active" long after the person has left.
    static var appIsInBackground: Bool {
        UIApplication.shared.applicationState == .background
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

/// Runs `onGone` when the bottom slot's last logged strip has gone: its window ran out (stretched for
/// VoiceOver, and held while its cursor is on the strip) or a tap took it down. The strips' own timers
/// decide; this adds none. One strip taking another's place is not a going.
///
/// A modifier of its own, so a strip of `presenter`'s coming and going redraws this and not the root.
struct LoggedStripGone: ViewModifier {
    /// Whether the meal-logged strip is up.
    let mealStripUp: Bool
    /// The presenter of every other logged strip.
    let presenter: FernletToastPresenter
    /// Run once the slot is empty again.
    let onGone: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: mealStripUp || presenter.current != nil) { _, isUp in
            if !isUp { onGone() }
        }
    }
}

/// Which waiting shares the root opens, and how a share's review ends (owner picks 2026-12-03).
///
/// A share opens by itself once: the first time, when it has just been shared. A share whose review
/// was shown before and never decided (the app was closed with it open) waits behind the Food page's
/// "shared recipes waiting" row and opens only from there, so old shares never come back one after
/// another at a launch. What marks a share as shown is its review note
/// (`AppServices/SharedRecipeReviewNote`), kept beside its record in the inbox.
///
/// A review ends at the person's decision (Cancel, Discard, Save, a flow's end, a swipe), not when
/// the sheet's closing animation is over: ``end(_:in:flush:)`` runs at that moment, so a share that
/// was decided is gone even when the app is closed a moment later.
enum SharedRecipeReviewQueue {
    /// The share whose review opens by itself: the newest one never shown. `records` are oldest first,
    /// as `SharedRecipeInbox.records()` gives them.
    static func next(
        in records: [SharedRecipeInboxRecord], notes: [UUID: SharedRecipeReviewNote]
    ) -> SharedRecipeInboxRecord? {
        records.last { !(notes[$0.id]?.wasOpened ?? false) }
    }

    /// The shares behind the Food page's row, newest first: shown before, never decided, and not the
    /// one whose review is open now (`showing`).
    static func setAside(
        in records: [SharedRecipeInboxRecord], notes: [UUID: SharedRecipeReviewNote], showing: UUID?
    ) -> [SharedRecipeInboxRecord] {
        records.reversed().filter { $0.id != showing && (notes[$0.id]?.wasOpened ?? false) }
    }

    /// Notes that share `id`'s review is being shown, at `now` the first time. A share already noted
    /// keeps its first time.
    static func markOpened(_ id: UUID, in inbox: SharedRecipeInbox, now: Date = Date()) {
        inbox.updateReviewNote(for: id) { note in
            if note.openedAt == nil { note.openedAt = now }
        }
    }

    /// The review of share `id` ended: `flush` writes what was saved to disk first, then the share,
    /// its pictures and its note leave the inbox. In that order, so a recipe saved a moment ago is
    /// never lost together with the share it came from. Safe to call again for the same share (the
    /// decision, the sheet's binding and the sheet's close can each report the same ending).
    ///
    /// - Returns: Whether no file of the share remains.
    @discardableResult
    static func end(_ id: UUID, in inbox: SharedRecipeInbox, flush: () -> Void) -> Bool {
        flush()
        return inbox.remove(id)
    }

    /// Whether the sheet's close must leave the share where it is: the sheet went away while its item
    /// is still set, so nobody decided anything (something was presented in the root's place). The
    /// share stays in the inbox and the item brings its review back.
    static func closeLeavesShare(reviewed: UUID, stillShowing: UUID?) -> Bool {
        reviewed == stillShowing
    }
}
