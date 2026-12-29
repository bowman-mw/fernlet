//
//  GuidedFinishCards.swift
//  Fernlet
//
//  What the guided runner's finish screen asks and tells (watch plan step 5, B, E and F): the distance and climb of a run
//  outdoors (step 6, C; `GuidedOutdoorCards.swift`), a higher maximum heart rate, then one optional question. Only cardio: "How did it feel?".
//  Anything else: "How hard was the workout?",
//  1 to 10, after "How was the last rep?" when a lift ended the workout (`GuidedLastRepViews.swift`). Never both. The answer goes on the row the run logged, through the same `updateWorkout` the Edit sheet
//  uses.
//

import SwiftUI
import FernletDomainModel
import FernletFoundation
import FernletUI

extension FernletStore {
    /// Writes how a cardio workout felt onto the row `run` logged; nil clears it.
    /// - Returns: false when the row cannot be found or the store refused the edit.
    func saveCardioFeel(_ feel: ExerciseEffort?, forGuidedRun run: GuidedWorkoutRunState) -> Bool {
        answerFinish(of: run) { $0.cardioFeel = feel }
    }

    /// Writes how hard the workout was, 1 to 10, onto the row `run` logged, in the field a typed workout's effort
    /// uses, so Apple Health gets it the same way; nil clears it.
    /// - Returns: false when the row cannot be found or the store refused the edit.
    func saveWorkoutEffort(_ effort: Int?, forGuidedRun run: GuidedWorkoutRunState) -> Bool {
        guard effort.map(GuidedEffortCard.scale.contains) ?? true else { return false }
        return answerFinish(of: run) { $0.effort = effort }
    }

    private func answerFinish(of run: GuidedWorkoutRunState, _ answer: (inout Workout) -> Void) -> Bool {
        guard var workout = loggedWorkout(forGuidedRun: run) else { return false }
        answer(&workout)
        return updateWorkout(workout, date: run.committedDayKey)
    }
}

/// The finish screen's cards for a finished run: the distance and climb when it was measured outdoors, the maximum heart
/// rate's, when there is something to say, then how the last lift's last rep went, and the workout's one question.
struct GuidedFinishCards: View {
    let run: GuidedWorkoutRunState
    var store: FernletStore

    var body: some View {
        // Always a stack, so its onAppear runs with nothing in it too.
        VStack(spacing: 16) {
            if let logged = store.loggedWorkout(forGuidedRun: run),
               GuidedOutdoorFinishCard.isShown(for: logged, outdoorRaw: run.outdoorRaw, hasRoute: store.hasWorkoutRoute(logged.id)) {
                GuidedOutdoorFinishCard(workout: logged)
            }
            if let notice = store.maxHeartRateCard(after: run) {
                GuidedMaxHeartRateCard(notice: notice, store: store)
            }
            if let logged = store.loggedWorkout(forGuidedRun: run) {
                if run.isCardioOnly {
                    GuidedCardioFeelCard(run: run, store: store, saved: logged.cardioFeel)
                } else {
                    GuidedFinishLastRepCards(run: run, store: store, logged: logged)
                    GuidedEffortCard(run: run, store: store, saved: logged.effort)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear { store.noteMaxHeartRate(after: run) }
    }
}

/// "Your max heart rate looks higher" with "Got it" and "Undo", or, over a maximum the person typed, "Your max
/// may be higher than 180" with "Use 188" and "Keep 180".
struct GuidedMaxHeartRateCard: View {
    let notice: MaxHeartRateNotice
    var store: FernletStore
    @Environment(\.fernletFramedLook) private var look

    private var isSuggestion: Bool { notice.kind == .suggested }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            title
                .font(look == nil ? .fernlet(.headerMedium) : FernletFramedFont.cardTitle)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            message
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()
            Button { store.acceptMaxHeartRate(notice) } label: {
                (isSuggestion ? Text("Use \(notice.higher)", comment: "Finish screen: uses the suggested maximum heart rate in place of the one the person typed. The number is beats per minute.")
                    : Text("Got it"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .accessibilityIdentifier("workout.guided.maxHeartRate.accept")
            Button { store.declineMaxHeartRate(notice) } label: {
                (isSuggestion ? Text("Keep \(notice.current)", comment: "Finish screen: keeps the maximum heart rate the person typed. The number is beats per minute.")
                    : Text("Undo"))
                    .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                    .foregroundStyle(look?.link ?? Color.slate)
                    .frame(maxWidth: .infinity)
                    .fernletTapTarget()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("workout.guided.maxHeartRate.decline")
        }
        .modifier(GuidedFinishCardFrame())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("workout.guided.maxHeartRate")
    }

    private var title: Text {
        isSuggestion
            ? Text("Your max may be higher than \(notice.current)", comment: "Finish screen card title, when the person typed their own maximum heart rate. The number is beats per minute.")
            : Text("Your max heart rate looks higher", comment: "Finish screen card title, when Fernlet raised its estimate of the maximum heart rate.")
    }

    private var message: Text {
        isSuggestion
            ? Text("Three days of hard cardio point to \(notice.higher) bpm. You entered \(notice.current).", comment: "Finish screen card. The suggested maximum heart rate, then the one the person typed.")
            : Text("Three days of hard cardio point to \(notice.higher) bpm, up from an estimate of \(notice.current). Your zones use it from now on.", comment: "Finish screen card. The new maximum heart rate, then the estimate before it.")
    }
}

/// Workout setup's line under "My max heart rate": "Fernlet uses 188 bpm, from your hard cardio." with "Back to
/// 180". Only while a learned maximum is in use and the field is empty, since a typed one wins.
struct LearnedMaxHeartRateLine: View {
    /// The learned maximum, in the sheet's draft; nil for the estimate.
    @Binding var learned: Int?
    /// What the field holds.
    let typed: String
    /// The age estimate "Back to" returns to.
    let estimate: Int
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let learned, typed.trimmingCharacters(in: .whitespaces).isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Fernlet uses \(learned) bpm, from your hard cardio.", comment: "Workout setup, under My max heart rate: the learned maximum heart rate in use.")
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                Button { self.learned = nil } label: {
                    Text("Back to \(estimate)", comment: "Workout setup: uses the maximum heart rate estimated from age again. The number is beats per minute.")
                        .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                        .foregroundStyle(look?.link ?? Color.slate)
                        .fernletTapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("workout.setup.maxHeartRate.back")
            }
            // The form spaces its sections; this belongs to the field above it.
            .padding(.top, -14)
        }
    }
}

/// "How did it feel?" after a cardio-only workout: the chips a lift has. Optional; the same chip again clears it.
struct GuidedCardioFeelCard: View {
    let run: GuidedWorkoutRunState
    var store: FernletStore
    @State private var answer: ExerciseEffort?

    /// - Parameter saved: What the row says already, so the card drawn again keeps the answer.
    init(run: GuidedWorkoutRunState, store: FernletStore, saved: ExerciseEffort?) {
        self.run = run
        self.store = store
        _answer = State(initialValue: saved)
    }

    private var selection: Binding<ExerciseEffort?> {
        Binding {
            answer
        } set: { feel in
            // A row that cannot be changed keeps showing what it has.
            if store.saveCardioFeel(feel, forGuidedRun: run) { answer = feel }
        }
    }

    var body: some View {
        SetEffortChips(selected: selection, identifier: "workout.guided.feel")
            .modifier(GuidedFinishCardFrame())
    }
}

/// "How hard was the workout?": 1 to 10 in two rows of five, with what each end means. Optional, nothing
/// preselected; the same number again clears it.
struct GuidedEffortCard: View {
    /// The numbers offered, Apple Health's own scale.
    static let scale = 1...10

    let run: GuidedWorkoutRunState
    var store: FernletStore
    @State private var answer: Int?
    @Environment(\.fernletFramedLook) private var look

    /// - Parameter saved: What the row says already, so the card drawn again keeps the answer.
    init(run: GuidedWorkoutRunState, store: FernletStore, saved: Int?) {
        self.run = run
        self.store = store
        _answer = State(initialValue: saved)
    }

    private var selection: Binding<Int?> {
        Binding {
            answer
        } set: { effort in
            // A row that cannot be changed keeps showing what it has.
            if store.saveWorkoutEffort(effort, forGuidedRun: run) { answer = effort }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("How hard was the workout?", comment: "Finish screen after a guided workout, over the numbers 1 to 10. Optional.")
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            EqualColumnGrid(columns: 5, horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Self.scale, id: \.self) { number in
                    GuidedEffortSquare(number: number, selected: selection)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                Text("1 is very easy", comment: "Finish screen: what the low end of the 1 to 10 scale means.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("10 is all out", comment: "Finish screen: what the high end of the 1 to 10 scale means.")
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
            .foregroundStyle(look?.dim ?? Color.slate)
            .fernletWrappingText()
        }
        .modifier(GuidedFinishCardFrame())
    }
}

/// One number of the 1 to 10 scale: a framed square, filled when it is the answer.
private struct GuidedEffortSquare: View {
    let number: Int
    @Binding var selected: Int?
    @Environment(\.fernletFramedLook) private var look

    private var isSelected: Bool { selected == number }

    /// The number in the person's own digits.
    private var digits: String { number.formatted() }

    private var ink: Color {
        guard let look else { return isSelected ? .parchment : .bark }
        return isSelected ? look.onAccent : look.text
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        Button { FernletFeedback.system.select(isSelected ? nil : number, in: &selected) } label: {
            Text(verbatim: digits)
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.chip)
                .foregroundStyle(ink)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isSelected ? (look?.accent ?? Color.bark) : (look?.raised ?? Color.cream), in: shape)
                .overlay(shape.strokeBorder(look?.ink ?? Color.bark.opacity(0.3), lineWidth: look == nil ? 1 : FernletFramedLook.frameWidth))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keepsWholeWords(digits, font: look == nil ? .fernlet(.label) : FernletFramedFont.chip)
        .accessibilityLabel(Text("\(number) of 10"))
        .accessibilityInputLabels([Text(verbatim: digits)])
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("workout.guided.effort.\(number)")
    }
}

/// The finish screen's card, and the Ready screen's: the runner's framed paper, its content from the leading edge.
struct GuidedFinishCardFrame: ViewModifier {
    @Environment(\.fernletFramedLook) private var look

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? 16 : 14))
    }
}
