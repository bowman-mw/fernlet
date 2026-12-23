import SwiftUI

/// One swipe to the side: pause, skip, the exercises, and the end. On a lift with a tempo, "Stop tempo" or "Use tempo"
/// beside the pause (roadmap N15, pick F).
struct WatchControlsPage: View {
    let run: GuidedWorkoutRunState
    /// Goes back to the step once a tap has changed it.
    let back: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var question: WatchQuestion?

    var body: some View {
        WatchPage {
            HStack(spacing: 6) {
                if run.isPaused {
                    Button("Resume") { change { $0.resume(now: Date()) } }
                } else {
                    Button("Pause") { change { $0.pause(now: Date()) } }
                }
                if run.currentExercise?.countedTempo != nil { WatchTempoSwitch(back: back) }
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
                .buttonStyle(WatchButtonStyle(kind: .ending, fills: true))
                .accessibilityIdentifier("watch.controls.end")
        } buttons: {
            EmptyView()
        }
        .buttonStyle(WatchButtonStyle(fills: true))
        .lineLimit(1)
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

/// "Stop tempo", or "Use tempo" once stopped. The watch remembers it for the next workouts.
struct WatchTempoSwitch: View {
    let back: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper

    var body: some View {
        Button {
            keeper.useTempo(!keeper.usesTempo)
            back()
        } label: {
            if keeper.usesTempo {
                Text("Stop tempo", comment: "Apple Watch workout: stops the watch counting a lift's tempo, from now on.")
            } else {
                Text("Use tempo", comment: "Apple Watch workout: has the watch count a lift's tempo again, from now on.")
            }
        }
        .accessibilityIdentifier("watch.controls.tempo")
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
                // The longer question leaves room for one row of buttons.
                let layout = question == .end ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    Button("Keep going") { dismiss() }.buttonStyle(WatchButtonStyle(kind: .main, fills: true))
                    Button(action: go) { question == .end ? Text("End without logging") : Text("Skip and finish") }
                        .buttonStyle(WatchButtonStyle(kind: question == .end ? .ending : .quiet, fills: true))
                        .accessibilityIdentifier("watch.question.go")
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .modifier(WatchTitle(title: Text(verbatim: title), isOpened: true))
        }
    }
}

/// The workout's exercises, a page of them at a time. One that can be done now opens "Do this now".
struct WatchExercisesView: View {
    let back: () -> Void
    @Environment(WatchRunKeeper.self) private var keeper
    @State private var picked: WatchExerciseRow?
    /// The page turned to. Nil until then: the page of the exercise being done.
    @State private var turned: Int?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let pages = WatchExercisePages(keeper.carrier.run.map { WatchExerciseRow.rows(of: $0) } ?? [], isLargeText: size.isAccessibilitySize)
        let shown = pages.place(turned)
        WatchPage {
            VStack(spacing: 4) {
                ForEach(pages.rows(on: shown)) { row in
                    if row.doNow != nil {
                        Button { picked = row } label: { WatchRow(name: row.name, end: end(of: row), isOn: false, isStacked: pages.isStacked) }
                            .buttonStyle(.plain)
                    } else {
                        WatchRow(name: row.name, end: end(of: row), isOn: row.standing == .now, isStacked: pages.isStacked)
                            .accessibilityElement(children: .combine)
                    }
                }
            }
        } buttons: {
            if pages.count > 1 { turner(shown, of: pages.count) }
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

    /// "‹ 1/2 ›". Round: after the last page comes the first.
    private func turner(_ shown: Int, of count: Int) -> some View {
        HStack(spacing: 6) {
            Button { turned = (shown + count - 1) % count } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous page")
                .accessibilityIdentifier("watch.exercises.previous")
            Text(verbatim: "\(shown + 1)/\(count)").watchLine().lineLimit(1).frame(minWidth: 34)
            Button { turned = (shown + 1) % count } label: { Image(systemName: "chevron.right") }
                .accessibilityLabel("Next page")
                .accessibilityIdentifier("watch.exercises.next")
        }
        .buttonStyle(WatchButtonStyle())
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

/// A row: a name, and a word or two at its end or under it.
struct WatchRow: View {
    let name: String
    let end: Text?
    let isOn: Bool
    /// Whether the word goes under the name. Nil: only when the two don't fit on one line.
    var isStacked: Bool?

    var body: some View {
        Group {
            switch isStacked {
            case true?: stack(title.lineLimit(2).minimumScaleFactor(0.7))
            case false?: line(title.lineLimit(1).minimumScaleFactor(0.7))
            case nil:
                ViewThatFits(in: .horizontal) {
                    line(title.lineLimit(1))
                    stack(title.lineLimit(2).fixedSize(horizontal: false, vertical: true))
                }
            }
        }
        .foregroundStyle(isOn ? .white : WatchLook.ink)
        .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(isOn ? WatchLook.mossFill : WatchLook.card, in: .rect(cornerRadius: 11))
        .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(isOn ? WatchLook.mossLine : WatchLook.cardLine, lineWidth: 1.5) }
        .contentShape(.rect(cornerRadius: 11))
    }

    private func line(_ title: some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            title
            Spacer(minLength: 0)
            state.layoutPriority(1)
        }
    }

    private func stack(_ title: some View) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            state
        }
    }

    private var title: some View { Text(verbatim: name).font(WatchLook.lineBold) }

    private var state: some View {
        end?.font(isOn ? WatchLook.lineBold : WatchLook.line).foregroundStyle(isOn ? .white : WatchLook.dim).lineLimit(1)
    }
}
