import FernletDomainModel
import SwiftUI

/// "How was the last rep?" about the lift just finished, then how far a missed one got. Closing it keeps what was
/// answered so far; no answer counts as clean, as on the iPhone.
struct WatchLiftFeelView: View {
    let name: String
    let title: String
    /// The rep "Missed" is about.
    let nextRep: Int
    /// The rest that goes on meanwhile, when there is one.
    var rest: ClosedRange<Date>?
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var isMissed = false

    var body: some View {
        NavigationStack {
            Group {
                if isMissed { howFar } else { question }
            }
            .buttonStyle(WatchButtonStyle(fills: true))
            .modifier(WatchTitle(title: Text(verbatim: title), isOpened: true))
        }
    }

    private var question: some View {
        WatchPage {
            Text(verbatim: name).watchHeading()
            Text("How was the last rep?").watchLine()
            if let rest {
                Text("Rest \(Text(timerInterval: rest, countsDown: true))", comment: "Apple Watch, under 'How was the last rep?': the rest's time left, e.g. 'Rest 1:24'.")
                    .watchLine()
                    .monospacedDigit()
                    .accessibilityAddTraits(.updatesFrequently)
            }
        } buttons: {
            HStack(spacing: 6) {
                Button("Easy") { keeper.answerLift(.easy) }
                Button { keeper.answerLift(.clean) } label: { Text("Clean", comment: "Answer to 'How was the last rep?': it went up well.") }
            }
            HStack(spacing: 6) {
                Button { keeper.answerLift(.slow) } label: { Text("Slow", comment: "Answer to 'How was the last rep?': it went up slowly.") }
                Button {
                    keeper.answerLift(.missed, asksHowFar: true)
                    isMissed = true
                } label: {
                    Text("Missed", comment: "Apple Watch, answer to 'How was the last rep?': the person tried one more rep and it did not go up.")
                }
                .accessibilityIdentifier("watch.lastRep.missed")
            }
        }
    }

    private var howFar: some View {
        WatchPage {
            Text("How far did rep \(nextRep) get?", comment: "Asked after 'Missed the next one', with the number of the rep that did not go up. The answers are Barely moved, Halfway and Almost. Optional.").watchHeading()
        } buttons: {
            Button { keeper.answerLift(.missedBarely) } label: { Text("Barely moved", comment: "Answer to 'How far did rep 7 get?'") }
            HStack(spacing: 6) {
                Button { keeper.answerLift(.missedHalfway) } label: { Text("Halfway", comment: "Answer to 'How far did rep 7 get?'") }
                Button { keeper.answerLift(.missedAlmost) } label: { Text("Almost", comment: "Answer to 'How far did rep 7 get?': it nearly went up.") }
            }
        }
    }
}

/// After the last step: one question, then where the workout is kept.
struct WatchFinishView: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        if keeper.carrier.isFinishSettled {
            WatchSavedView(run: run)
        } else if run.isCardioOnly {
            WatchPage {
                Text("How did it feel?").watchHeading()
            } buttons: {
                HStack(spacing: 6) {
                    feel("Easy", .easy)
                    feel("Good", .good)
                }
                HStack(spacing: 6) {
                    feel("Tough", .tough)
                    Button("Not now", action: keeper.settleFinish)
                }
            }
            .buttonStyle(WatchButtonStyle(fills: true))
            .modifier(WatchTitle(title: Text("Nicely done")))
        } else {
            WatchEffortView()
        }
    }

    private func feel(_ name: LocalizedStringKey, _ feel: ExerciseEffort) -> some View {
        Button(name) {
            keeper.answerFinish { $0.finishFeelRaw = feel.rawValue }
            keeper.settleFinish()
        }
    }
}

/// "How hard was the workout?", 1 to 10 with the Crown. Kept only with "Save".
struct WatchEffortView: View {
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var dial = WatchNumberDial.effort()

    var body: some View {
        WatchPage {
            Text("How hard was the workout?").watchHeading()
            WatchDialView(dial: $dial, line: Text("Effort · \(Int(dial.value)) of 10"), name: Text("How hard was the workout?"))
        } buttons: {
            HStack(spacing: 6) {
                Button("Not now", action: keeper.settleFinish)
                    .buttonStyle(WatchButtonStyle(fills: true))
                    .accessibilityIdentifier("watch.finish.notNow")
                Button("Save") {
                    keeper.answerFinish { $0.finishEffort = Int(dial.value) }
                    keeper.settleFinish()
                }
                .buttonStyle(WatchButtonStyle(kind: .main, fills: true))
                .accessibilityIdentifier("watch.finish.save")
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .modifier(WatchCrown(dial: $dial))
        .modifier(WatchTitle(title: Text("Nicely done")))
    }
}

/// Where the finished workout is: on this watch until the iPhone has it, then in Fernlet.
struct WatchSavedView: View {
    let run: GuidedWorkoutRunState
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        let carrier = keeper.carrier
        WatchPage {
            if !carrier.isRunWaiting {
                (carrier.savesToHealth
                    ? Text("Saved to Fernlet and Apple Health", comment: "Apple Watch: the iPhone has the finished workout and copies it to Apple Health.")
                    : Text("Saved to Fernlet", comment: "Apple Watch: the iPhone has the finished workout. Shown when workouts are not copied to Apple Health."))
                    .watchHeading()
                Text("\(Text(verbatim: run.title)) · \((run.finishedAt ?? run.updatedAt).formatted(.dateTime.weekday(.wide)))",
                     comment: "Apple Watch: a saved workout's name and day, e.g. 'Full Body A · Tuesday'. Both arrive translated.")
                    .watchLine()
            } else if keeper.isSendingAgain {
                Text("Sending to your iPhone again…", comment: "Apple Watch: a finished workout the iPhone has not confirmed is on its way once more.").watchHeading()
                Text("Your workout is safe on this watch.", comment: "Apple Watch: under 'Sending to your iPhone again…'.").watchLine()
            } else {
                Text("Saved on Apple Watch", comment: "Apple Watch: the finished workout is kept on the watch until the iPhone is back.").watchHeading()
                (carrier.savesToHealth
                    ? Text("Fernlet will add this workout to your history and Apple Health when your iPhone reconnects.", comment: "Apple Watch: under 'Saved on Apple Watch'.")
                    : Text("Fernlet will add this workout to your history when your iPhone reconnects.", comment: "Apple Watch: under 'Saved on Apple Watch', when workouts are not copied to Apple Health."))
                    .watchLine()
                size
            }
        } buttons: {
            Button("OK", action: keeper.close).buttonStyle(WatchButtonStyle()).accessibilityIdentifier("watch.saved.ok")
        }
        .modifier(WatchTitle(title: WatchWords.finished))
    }

    /// "41 min · 6 exercises".
    @ViewBuilder private var size: some View {
        let count = WatchExerciseRow.rows(of: run).count { $0.standing == .done }
        let exercises = Text("\(count) exercises", comment: "Apple Watch: how many exercises a finished workout had.")
        if let minutes = run.minutesTaken {
            Text("\(Text("\(minutes) min")) · \(exercises)", comment: "Apple Watch: a finished workout's length and size, e.g. '41 min · 6 exercises'. Both arrive translated.")
                .watchLine()
                .padding(.top, 4)
        }
    }
}
