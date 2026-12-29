import SwiftUI

/// Grounding (watch plan step 11, pick J): the iPhone's five steps, one page each, at the person's own pace, and "You're
/// here." at the end. No timer runs, and nothing is kept or sent.
struct WatchGroundingPage: View {
    let close: () -> Void
    @State private var walk = WatchGroundingWalk()

    var body: some View {
        Group {
            if walk.isAtEnd {
                WatchGroundingEnd(close: close) { walk.beginAgain() }
            } else {
                WatchGroundingStepView(step: Self.steps[walk.place]) { walk.next() }.id(walk.place)
            }
        }
        .modifier(WatchTitle(title: Text("Grounding"), back: goBack))
    }

    /// The arrow: the step before, or Today from the first one. There is none at the end.
    private var goBack: (() -> Void)? {
        guard !walk.isAtEnd else { return nil }
        return { if !walk.back() { close() } }
    }

    /// One of the five: how many things, what to notice, and a small hint.
    struct Step {
        let count: Int
        let prompt: LocalizedStringKey
        let hint: LocalizedStringKey
    }

    /// The iPhone's (`GroundingView`), word for word: `WatchTodayPagesTests` holds the two together.
    static let steps = [
        Step(count: 5, prompt: "Notice five things you can see", hint: "Anything at all — a corner of the ceiling, the light on your hand."),
        Step(count: 4, prompt: "Notice four things you can touch", hint: "The fabric on your knee, a cool table edge, your own two hands."),
        Step(count: 3, prompt: "Notice three things you can hear", hint: "Near or far — a hum in the walls, a bird, your own breath."),
        Step(count: 2, prompt: "Notice two things you can smell", hint: "Faint is fine — the air itself has a scent, if you let it."),
        Step(count: 1, prompt: "Notice one thing you can taste", hint: "Even just the inside of your mouth counts.")
    ]
}

/// One step. The hint gives way first, so the step and the button always fit.
struct WatchGroundingStepView: View {
    let step: WatchGroundingPage.Step
    let next: () -> Void
    /// VoiceOver goes on at the new step, not at the button that stood in the same place.
    @AccessibilityFocusState private var isRead: Bool

    var body: some View {
        WatchPage(yielding: 1) {
            Text(step.count, format: .number).font(WatchLook.dial).foregroundStyle(WatchLook.gold).lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityHidden(true)
            Text(step.prompt).watchHeading().accessibilityFocused($isRead)
            WatchGroundingHint(hint: step.hint)
        } buttons: {
            Button("Next", action: next)
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.grounding.next")
        }
        .onAppear { isRead = true }
    }
}

/// "You're here."
struct WatchGroundingEnd: View {
    let close: () -> Void
    let again: () -> Void

    var body: some View {
        WatchPage {
            Text("You're here.").watchHeading().padding(.top, 14)
            Text("That's enough. Take the calm with you — there's nothing else to do.").watchLine()
        } buttons: {
            Button("Done", action: close)
                .buttonStyle(WatchButtonStyle(kind: .main))
                .handGestureShortcut(.primaryAction)
                .accessibilityIdentifier("watch.grounding.done")
            Button("Begin again", action: again).buttonStyle(WatchButtonStyle())
                .accessibilityIdentifier("watch.grounding.again")
        }
    }
}

/// The small line under a step, gone when there is no room for it.
struct WatchGroundingHint: View {
    let hint: LocalizedStringKey
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        if givenWay == 0 { Text(hint).font(WatchLook.small).foregroundStyle(WatchLook.dim) }
    }
}
