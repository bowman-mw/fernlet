import SwiftUI

/// "Your heart rate is staying high" on the watch (owner, 2026-12-20, pick B): the iPhone's card (`GuidedEasingCard`), as
/// a page of its own in the rest it was offered in, with the iPhone's words. The rest's countdown goes on underneath,
/// and the keeper still taps the wrist when it runs out. No tap of its own: it is there when the person looks.
///
/// Any answer ends it for the workout, as on the iPhone. No scrolling: the line under the title gives way first, then
/// the letters shrink (``WatchPage``); at the largest sizes the buttons go one under another. "Use 15 lb" is left out
/// when there is nothing lighter.
struct WatchEasingPage: View {
    let run: GuidedWorkoutRunState

    var body: some View {
        WatchPage(yielding: 1) {
            Text("Your heart rate is staying high", comment: "Guided workout, a card during a rest between sets of a lift: its title. Shown at most once in a workout.")
                .watchHeading()
            WatchEasingLine()
        } buttons: {
            WatchEasingButtons(run: run)
        }
        .accessibilityIdentifier("watch.run.easing")
    }
}

/// The line under the title, the first row to give way.
struct WatchEasingLine: View {
    @Environment(\.watchRowsGivenWay) private var givenWay

    var body: some View {
        if givenWay < 1 {
            Text("Take a longer rest or a lighter weight if you like.", comment: "Guided workout, the line under 'Your heart rate is staying high'. Both are optional.")
                .watchLine()
        }
    }
}

/// "Rest 1 more minute", then "Use 15 lb" and "Not now" side by side, or one under another at the largest sizes.
struct WatchEasingButtons: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Button(action: restMore) {
            Text("Rest 1 more minute", comment: "Guided workout, a button that lengthens the rest going on by one minute.")
        }
        .buttonStyle(WatchButtonStyle(kind: .main))
        .handGestureShortcut(.primaryAction)
        .accessibilityIdentifier("watch.run.easing.rest")
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 6))
        layout {
            if let tracking = run.currentExercise?.tracking, let weight = GuidedEasing.lighterWeight(in: run, fineStep: nil) {
                let shown = WatchWords.weight(weight, tracking)
                Button { useLess(weight, shown: shown) } label: {
                    Text("Use \(shown)", comment: "Guided workout, a button that picks a lighter weight for the sets still to do. The argument is the weight, e.g. '15 lb'.")
                }
                .buttonStyle(WatchButtonStyle(kind: .main, fills: true))
                .accessibilityIdentifier("watch.run.easing.lighter")
            }
            Button("Not now") { keeper.tap { $0.settleEasing() } }
                .buttonStyle(WatchButtonStyle(fills: true))
                .accessibilityIdentifier("watch.run.easing.notNow")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Lengthens the rest by a minute and answers the offer. At the rest's ten-minute limit only the answer is kept.
    private func restMore() {
        var moved = false
        keeper.tap { run in
            moved = run.adjustRest(by: GuidedWorkoutRunState.easingRestSeconds, now: Date())
            run.settleEasing()
        }
        guard moved else { return }
        WatchAnnouncer.say(LocalizedStringResource("Added 1 minute of rest.", comment: "VoiceOver, guided workout: said after 'Rest 1 more minute'."))
    }

    /// Takes `weight` for the sets of this lift still to do, and answers the offer.
    private func useLess(_ weight: Double, shown: String) {
        let stepID = run.currentExercise?.id
        keeper.tap { run in
            // The iPhone may have moved the run on meanwhile: the weight belongs to the lift it was offered for.
            guard let exercise = run.currentExercise, exercise.id == stepID else { return }
            run.selectWeight(weight, forExercise: exercise.id, asPicked: false)
            run.settleEasing()
        }
        WatchAnnouncer.say(LocalizedStringResource("Your next set is \(shown).", comment: "VoiceOver, guided workout: said after a lighter weight was picked. The argument is the weight, e.g. '15 lb'."))
    }
}
