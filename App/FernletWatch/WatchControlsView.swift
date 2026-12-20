import SwiftUI

/// One swipe to the side: pause, skip, the exercises, and the end.
struct WatchControlsPage: View {
    let run: GuidedWorkoutRunState
    /// Goes back to the step once a tap has changed it.
    let back: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var question: WatchQuestion?

    var body: some View {
        WatchPage {
            if run.isPaused {
                Button("Resume") { change { $0.resume(now: Date()) } }
            } else {
                Button("Pause") { change { $0.pause(now: Date()) } }
            }
            if let skip = WatchRunSkip(run) {
                Button {
                    if skip == .lastLift { question = .skipLast } else { change { skip.apply(to: &$0, now: Date()) } }
                } label: { Text(WatchWords.skip(skip)) }
                    .accessibilityIdentifier("watch.controls.skip")
            }
            NavigationLink { WatchExercisesView(back: back) } label: { Text("Exercises") }
                .accessibilityIdentifier("watch.controls.exercises")
            Button { question = .end } label: { Text("End workout", comment: "Apple Watch workout: the button that opens the question before ending early.") }
                .buttonStyle(WatchButtonStyle(kind: .ending))
                .accessibilityIdentifier("watch.controls.end")
        } buttons: {
            EmptyView()
        }
        .buttonStyle(WatchButtonStyle())
        .sheet(item: $question) { asked in
            WatchQuestionView(question: asked, title: run.title) {
                question = nil
                change { if asked == .end { $0.end(now: Date()) } else { $0.skipAndFinish(now: Date()) } }
            }
        }
    }

    private func change(_ change: (inout GuidedWorkoutRunState) -> Void) {
        keeper.tap(change)
        back()
    }
}

/// What is asked before a tap that ends the workout.
enum WatchQuestion: Int, Identifiable {
    case end, skipLast
    var id: Int { rawValue }
}

/// "End this session?", or the iPhone's question before skipping the last exercise.
struct WatchQuestionView: View {
    let question: WatchQuestion
    let title: String
    let go: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WatchPage {
                if question == .end {
                    Text("End this session?").watchHeading()
                } else {
                    Text("Skip this exercise and finish?").watchHeading()
                    Text("This exercise is logged as skipped. What you did before it is logged too.").watchLine()
                }
            } buttons: {
                Button("Keep going") { dismiss() }.buttonStyle(WatchButtonStyle(kind: .main))
                Button(action: go) { question == .end ? Text("End without logging") : Text("Skip and finish") }
                    .buttonStyle(WatchButtonStyle(kind: question == .end ? .ending : .quiet))
                    .accessibilityIdentifier("watch.question.go")
            }
            .modifier(WatchTitle(title: Text(verbatim: title), isOpened: true))
        }
    }
}

/// The workout's exercises. One that can be done now opens "Do this now".
struct WatchExercisesView: View {
    let back: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var picked: WatchExerciseRow?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 5) {
                ForEach(keeper.carrier.run.map { WatchExerciseRow.rows(of: $0) } ?? []) { row in
                    if row.doNow != nil {
                        Button { picked = row } label: { WatchRow(name: row.name, end: end(of: row), isOn: false) }.buttonStyle(.plain)
                    } else {
                        WatchRow(name: row.name, end: end(of: row), isOn: row.standing == .now).accessibilityElement(children: .combine)
                    }
                }
            }
            .padding(.horizontal, 4)
        }
        .modifier(WatchTitle(title: Text("Exercises"), isOpened: true))
        .sheet(item: $picked) { row in
            NavigationStack {
                WatchPage {
                    Text(verbatim: row.name).watchHeading()
                    end(of: row)?.watchLine()
                } buttons: {
                    Button("Do this now") { doNow(row) }
                        .buttonStyle(WatchButtonStyle(kind: .main))
                        .accessibilityIdentifier("watch.exercises.doNow")
                }
                .modifier(WatchTitle(title: Text("Exercises"), isOpened: true))
            }
        }
    }

    private func doNow(_ row: WatchExerciseRow) {
        picked = nil
        keeper.tap { run in
            // The list may have changed under the question, so the exercise is found again by its first step.
            guard let index = run.exercises.firstIndex(where: { $0.id == row.id }), run.doNow(stepAt: index, now: Date()) else { return }
        }
        dismiss()
        back()
    }

    private func end(of row: WatchExerciseRow) -> Text? {
        switch row.standing {
        case .now: Text("Now", comment: "Apple Watch workout, Exercises: the exercise being done.")
        case .skipped: Text("Skipped", comment: "Apple Watch workout, Exercises: one exercise that was skipped. Singular.")
        case .done: Text(Image(systemName: "checkmark")).accessibilityLabel(WatchWords.finished)
        case .ahead(let sets): sets > 0 ? Text("\(sets) sets", comment: "Apple Watch workout, Exercises: how many sets an exercise has.") : nil
        }
    }
}

/// A row: a name, and a word or two at its end, or under it when the two don't fit on one line.
struct WatchRow: View {
    let name: String
    let end: Text?
    let isOn: Bool

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                title.lineLimit(1)
                Spacer(minLength: 0)
                state
            }
            VStack(alignment: .leading, spacing: 1) {
                title.fixedSize(horizontal: false, vertical: true)
                state
            }
        }
        .foregroundStyle(isOn ? .white : WatchLook.ink)
        .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isOn ? WatchLook.mossFill : WatchLook.card, in: .rect(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(isOn ? WatchLook.mossLine : WatchLook.cardLine, lineWidth: 1.5) }
        .contentShape(.rect(cornerRadius: 11))
    }

    private var title: some View { Text(verbatim: name).font(WatchLook.lineBold) }

    private var state: some View {
        end?.font(isOn ? WatchLook.lineBold : WatchLook.line).foregroundStyle(isOn ? .white : WatchLook.dim).lineLimit(1)
    }
}
