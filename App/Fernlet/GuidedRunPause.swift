//
//  GuidedRunPause.swift
//  Fernlet
//
//  Pausing a guided workout in the runner (watch plan step 3; the look approved by the owner, 2026-12-19):
//  a small pause button beside the ✕, the time standing still in grey while paused, and one main button,
//  "Resume". A pause stops the rest timer, the hold countdown, the cues and the hands-free advance, and
//  the paused time is left out of the logged length (`GuidedRunDuration`).
//
//  The run state owns the rule (`GuidedWorkoutRunState.pause(now:)` / `resume(now:)`); this file is the
//  store's two calls and the pieces the runner draws.
//

import SwiftUI
import FernletUI

extension FernletStore {
    /// Pauses the live run from the runner. Nothing for a run already paused or over.
    func guidedPause() {
        guard let state = guidedRunState, !state.isPaused, state.isWorking || state.isResting else { return }
        if askWatch(GuidedWorkoutRunState.RequestToken.pause) { return }
        moveGuidedRun { $0.pause(now: Date()) }
    }

    /// Goes on from a pause, from the same second.
    func guidedResume() {
        guard let state = guidedRunState, state.isPaused else { return }
        if askWatch(GuidedWorkoutRunState.RequestToken.resume) { return }
        moveGuidedRun { $0.resume(now: Date()) }
    }
}

/// The runner's pause button, beside its ✕ and framed like it.
struct GuidedPauseButton: View {
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: action) {
            if let look {
                FernletIcon(.pause, scale: 2)
                    .frame(width: 44, height: 44)
                    .background(look.raised, in: RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
                    .contentShape(Rectangle())
            } else {
                Image(systemName: "pause.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.slate)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Pause")
        .accessibilityIdentifier("workout.guided.pause")
    }
}

/// A paused rest: its ring in grey, the time left standing still over "Paused".
struct GuidedPausedRest: View {
    /// The whole seconds left, or nil for a rest with no timer.
    let secondsLeft: Int?
    /// The rest between two lifts, which leaves room for the question and the next lift.
    var isSmall = false
    @Environment(\.fernletFramedLook) private var look

    /// The ring's width, running or paused, so pausing moves nothing.
    static func diameter(isSmall: Bool) -> CGFloat { isSmall ? 130 : 210 }
    /// The size of the time in it.
    static func timeSize(isSmall: Bool) -> CGFloat { isSmall ? 42 : 66 }

    var body: some View {
        FernletRing(diameter: Self.diameter(isSmall: isSmall), rim: look?.dim) {
            VStack(spacing: 2) {
                if let secondsLeft {
                    FernletBigTime(Text(verbatim: GuidedPausedTime.clock(secondsLeft)).foregroundStyle(look?.dim ?? Color.slate), size: Self.timeSize(isSmall: isSmall))
                }
                Text("Paused")
                    .font(look == nil ? .fernlet(.label) : FernletFramedFont.rowTitleBold)
                    .foregroundStyle(look?.text ?? Color.bark)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.guided.paused")
    }
}

/// A paused set on the exercise card: "Paused", over the hold or cardio part's time left when it has one.
struct GuidedPausedSet: View {
    /// The whole seconds left of a timed step; nil for a set counted in reps.
    let secondsLeft: Int?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Paused")
                .font(look == nil ? .fernlet(.labelSmall) : MoveFont.caption)
                .tracking(0.6)
                .textCase(.uppercase)
                .foregroundStyle(look?.dim ?? Color.slate)
            if let secondsLeft {
                FernletBigTime(Text(verbatim: GuidedPausedTime.clock(secondsLeft)).foregroundStyle(look?.dim ?? Color.slate),
                               size: 54, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workout.guided.paused")
    }
}

extension View {
    /// Takes a runner control away while the workout is paused, keeping its room so nothing else moves.
    ///
    /// Faded in place, as "Skip to next exercise" is on the last exercise. A `hidden()` branch beside a plain one
    /// rebuilt the control on "Resume" and left the button above it with a VoiceOver frame covering both.
    func keepingItsRoom(whilePaused paused: Bool) -> some View {
        opacity(paused ? 0 : 1)
            .disabled(paused)
            .accessibilityHidden(paused)
    }
}
