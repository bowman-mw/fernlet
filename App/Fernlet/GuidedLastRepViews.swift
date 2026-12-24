//
//  GuidedLastRepViews.swift
//  Fernlet
//
//  "How was the last rep?" (owner, 2026-12-22): one optional tap after a lift's last working set, asked on the step
//  that follows it and, for the last lift, on the finish screen; what it says against last time; and last time's note
//  on the lift's own card. The rules are the domain's (`WorkoutLastRep.swift`).
//

import SwiftUI
import FernletDomainModel
import FernletFoundation
import FernletUI

// MARK: - Store seam

extension FernletStore {
    /// How the last rep of the lift `exerciseID` went; nil clears the answer.
    func guidedSetLastRep(_ note: LastRepNote?, exerciseID: UUID) {
        editGuidedRun { $0.setLastRep(note?.rawValue, effort: note?.effort.rawValue, forExercise: exerciseID) }
    }

    /// The reps the lift's last set really got, every other set as it was.
    func guidedSetLastSetReps(_ reps: Int, exerciseID: UUID) {
        guard let lift = guidedRunState?.exercises.first(where: { $0.id == exerciseID }),
              let result = GuidedRunLoadLog.result(for: lift), let last = result.loggedSets.lastIndex(where: { !$0.isPlannedDrop })
        else { return }
        var sets = result.repsPerSet
        sets[last] = reps
        guidedSetActualReps(sets, exerciseID: exerciseID)
    }

    /// Writes the answer about `lift`, one the finished run ended on, onto the row the run logged, with the last set's reps
    /// when they were put right.
    /// - Returns: the lift's record as saved; nil when it cannot be found or the store refused the edit.
    func saveLastRep(
        _ note: LastRepNote?, reps: Int, for lift: GuidedWorkoutRunState.Exercise, inGuidedRun run: GuidedWorkoutRunState
    ) -> ExerciseResult? {
        guard var workout = loggedWorkout(forGuidedRun: run),
              let index = GuidedRunLoadLog.lastRepRow(of: lift, in: workout), var results = workout.exerciseResults else { return nil }
        let old = results[index]
        if reps != old.ownSets.last?.reps { results[index].recordLastSet(reps: reps) }
        results[index].answerLastRep(note)
        if results[index].loggedLine != old.loggedLine {
            workout.replaceExerciseLine(old.loggedLine, with: results[index].loggedLine)
        }
        workout.exerciseResults = results
        return updateWorkout(workout, date: run.committedDayKey) ? results[index] : nil
    }

    /// Each lift's last session, by normalized name, where that session left a note about its last rep.
    func previousLastReps() -> [String: GuidedWorkoutRunState.PreviousSets] {
        GuidedRunLoadLog.previousSets(in: Array(loadDays().values))
    }
}

extension GuidedRunLoadLog {
    /// The place, among `workout`'s records, of a `lift` the finished run asks about; nil when there is none.
    static func lastRepRow(of lift: GuidedWorkoutRunState.Exercise, in workout: Workout) -> Int? {
        workout.exerciseResults?.lastIndex {
            $0.name == lift.name && $0.calibrationToken == lift.tracking?.calibrationRaw
        }
    }

    /// The newest session of every lift in `days`, strength checks left out, where it has a note. A newer session
    /// without one means last time has nothing to say, so an older note is never passed off as last time's.
    static func previousSets(in days: [FernletDay]) -> [String: GuidedWorkoutRunState.PreviousSets] {
        let dated = days.compactMap { day in FernletDate.date(fromDayKey: day.date).map { (day, $0) } }.sorted { $0.1 < $1.1 }
        return WorkoutLoadContextBuilder.exposures(dated).byLift.compactMapValues { sessions in
            guard let last = sessions.last(where: { $0.calibration == nil }),
                  let session = LastRepSession(last), let note = session.note else { return nil }
            return GuidedWorkoutRunState.PreviousSets(
                reps: session.reps, weights: session.weights, unitRaw: session.unit?.rawValue, noteRaw: note.rawValue
            )
        }
    }
}

extension GuidedWorkoutRunState.Exercise {
    /// The lift's session before this one, to show and to compare with. Nil on a warm-up set and a strength check.
    var lastRepBefore: LastRepSession? {
        guard tracking?.calibrationRaw == nil, let previousSets else { return nil }
        return LastRepSession(reps: previousSets.reps, weights: previousSets.weights,
                              unit: previousSets.unitRaw.flatMap(LoadUnit.init(rawValue:)),
                              note: LastRepNote(rawValue: previousSets.noteRaw))
    }
}

// MARK: - Words

/// Every line the note is drawn and spoken with. A missed rep is named by its number, "rep 7", which reads the same
/// in every language and on the watch.
enum LastRepWords {
    /// An answer's button.
    static func label(_ note: LastRepNote) -> Text {
        switch note {
        case .easy: Text("Easy")
        case .clean: Text("Clean", comment: "Answer to 'How was the last rep?': it went up well.")
        case .slow: Text("Slow", comment: "Answer to 'How was the last rep?': it went up slowly.")
        case .missed: Text("Missed the next one", comment: "Answer to 'How was the last rep?': the person tried one more rep and it did not go up.")
        case .missedBarely: Text("Barely moved", comment: "Answer to 'How far did rep 7 get?'")
        case .missedHalfway: Text("Halfway", comment: "Answer to 'How far did rep 7 get?'")
        case .missedAlmost: Text("Almost", comment: "Answer to 'How far did rep 7 get?': it nearly went up.")
        }
    }

    /// The last set as drawn: "40 lb × 6", "20 lb each × 6", or "6 reps" for a lift with no weight.
    static func set(_ session: LastRepSession, perHand: Bool) -> String {
        guard let weight = session.lastWeight else { return String(localized: "\(session.lastReps) reps") }
        let unit: UnitMass? = session.unit.map { $0 == .kg ? .kilograms : .pounds }
        let drawn = WorkoutActivityLoadText.weight(weight, unit: unit, width: .abbreviated, locale: .current)
        return String(localized: "\(WorkoutActivityLoadText.each(drawn, perHand: perHand)) × \(session.lastReps)",
                      comment: "A set: its weight, formatted with its unit, and its reps, e.g. '40 lb × 6'.")
    }

    /// "Last time: 40 lb × 6, rep 7 got halfway"; nil without a note.
    static func lastTime(_ session: LastRepSession, perHand: Bool) -> LocalizedStringResource? {
        guard let note = session.note else { return nil }
        let set = set(session, perHand: perHand)
        let rep = session.nextRep
        return switch note {
        case .easy: LocalizedStringResource("Last time: \(set), last rep easy", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and how its last rep went.")
        case .clean: LocalizedStringResource("Last time: \(set), last rep clean", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and how its last rep went.")
        case .slow: LocalizedStringResource("Last time: \(set), last rep slow", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and how its last rep went.")
        case .missed: LocalizedStringResource("Last time: \(set), missed rep \(rep)", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and the number of the rep that did not go up.")
        case .missedBarely: LocalizedStringResource("Last time: \(set), rep \(rep) barely moved", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and how far the missed rep got.")
        case .missedHalfway: LocalizedStringResource("Last time: \(set), rep \(rep) got halfway", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and how far the missed rep got.")
        case .missedAlmost: LocalizedStringResource("Last time: \(set), rep \(rep) almost went up", comment: "Guided workout, on a lift's card: the last set of the session before, e.g. '40 lb × 6', and how far the missed rep got.")
        }
    }

    /// The answer just given: "Rep 7 almost went up".
    static func answer(_ note: LastRepNote, rep: Int) -> LocalizedStringResource {
        switch note {
        case .easy: LocalizedStringResource("Last rep easy", comment: "Guided workout: the answer just given to 'How was the last rep?'")
        case .clean: LocalizedStringResource("Last rep clean", comment: "Guided workout: the answer just given to 'How was the last rep?'")
        case .slow: LocalizedStringResource("Last rep slow", comment: "Guided workout: the answer just given to 'How was the last rep?'")
        case .missed: LocalizedStringResource("Missed rep \(rep)", comment: "Guided workout: the answer just given to 'How was the last rep?', with the number of the rep that did not go up.")
        case .missedBarely: LocalizedStringResource("Rep \(rep) barely moved", comment: "Guided workout: the answer just given to 'How far did rep 7 get?'")
        case .missedHalfway: LocalizedStringResource("Rep \(rep) got halfway", comment: "Guided workout: the answer just given to 'How far did rep 7 get?'")
        case .missedAlmost: LocalizedStringResource("Rep \(rep) almost went up", comment: "Guided workout: the answer just given to 'How far did rep 7 get?'")
        }
    }

    /// What this session says against the one before: progress, something to aim past when there is nothing to compare
    /// a missed rep with, or nil. A session that went no better is never remarked on.
    static func remark(_ now: LastRepSession, since last: LastRepSession?, perHand: Bool) -> LocalizedStringResource? {
        switch LastRepComparison(now, since: last) {
        case .cleaner:
            guard now.lastWeight != nil else {
                return LocalizedStringResource("Same reps, with a cleaner last rep. That's progress.", comment: "Guided workout, after a lift with no weight: as many reps as last time, and the last one went better.")
            }
            return LocalizedStringResource("Same \(set(now, perHand: perHand)), with a cleaner last rep. That's progress.", comment: "Guided workout, after a lift: the same set as last time, e.g. '40 lb × 6', and the last rep went better.")
        case .easier:
            guard now.lastWeight != nil else {
                return LocalizedStringResource("Same reps, with an easier last rep. That's progress.", comment: "Guided workout, after a lift with no weight: as many reps as last time, and the last one was easier.")
            }
            return LocalizedStringResource("Same \(set(now, perHand: perHand)), with an easier last rep. That's progress.", comment: "Guided workout, after a lift: the same set as last time, e.g. '40 lb × 6', and the last rep was easier.")
        case .gotFurther(let rep):
            return LocalizedStringResource("Rep \(rep) got further than last time. That's progress.", comment: "Guided workout, after a lift: the rep missed last time was missed again, but moved further.")
        case .gotRep(let rep):
            return LocalizedStringResource("You got rep \(rep) this time. That's progress.", comment: "Guided workout, after a lift: the rep missed last time went up.")
        case .nothingToCompare: return aim(now)
        case .notBetter: return nil
        }
    }

    /// "Rep 7 got halfway. Something to aim past next time."; nil unless a rep was missed and it was said how far it got.
    private static func aim(_ now: LastRepSession) -> LocalizedStringResource? {
        let rep = now.nextRep
        return switch now.note {
        case .missedBarely: LocalizedStringResource("Rep \(rep) barely moved. Something to aim past next time.", comment: "Guided workout, after a lift: how far the missed rep got.")
        case .missedHalfway: LocalizedStringResource("Rep \(rep) got halfway. Something to aim past next time.", comment: "Guided workout, after a lift: how far the missed rep got.")
        case .missedAlmost: LocalizedStringResource("Rep \(rep) almost went up. Something to aim past next time.", comment: "Guided workout, after a lift: how far the missed rep got.")
        case .easy, .clean, .slow, .missed, nil: nil
        }
    }
}

// MARK: - The question

/// "How was the last rep?" and its answers, then, for a missed rep, how far it got. Tapping the chosen answer again
/// clears it. The Log and Edit sheets draw it as it is; the runner puts it on a card.
struct LastRepQuestion: View {
    let selected: LastRepNote?
    /// The rep a miss is about: one more than the last set got.
    let nextRep: Int
    let identifier: String
    /// Puts the last set's reps right, before how far the next one got; nil where the sets are edited beside it.
    var setReps: ((Int) -> Void)?
    /// Keeps an answer, with its touch cue; nil clears it.
    let choose: (LastRepNote?) -> Void
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            heading(Text("How was the last rep?", comment: "Guided workout, Log and Edit workout: asked once a lift's last set is done. The answers are Easy, Clean, Slow and Missed the next one. Optional."))
            chips(LastRepNote.answers, chosen: selected?.answer) { choose($0) }
            if selected?.isMiss == true {
                if setReps != nil { stepper }
                heading(Text("How far did rep \(nextRep) get?", comment: "Asked after 'Missed the next one', with the number of the rep that did not go up. The answers are Barely moved, Halfway and Almost. Optional."))
                chips(LastRepNote.reaches, chosen: selected) { choose($0 ?? .missed) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ text: Text) -> some View {
        text
            .font(look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold)
            .foregroundStyle(look?.text ?? Color.bark)
            .fernletWrappingText()
            .accessibilityAddTraits(.isHeader)
    }

    private func chips(_ notes: [LastRepNote], chosen: LastRepNote?, pick: @escaping (LastRepNote?) -> Void) -> some View {
        // One under another at the largest sizes, where "Missed the next one" needs two lines.
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(FlowLayout(spacing: 8))
        return layout {
            ForEach(notes, id: \.self) { note in
                Button { pick(chosen == note ? nil : note) } label: { LastRepWords.label(note).fernletWrappingText() }
                    .buttonStyle(ChipButtonStyle(selected: chosen == note))
                    .accessibilityIdentifier("\(identifier).\(note.rawValue)")
            }
        }
    }

    /// "Reps you finished": the last set's reps, one fewer than the rep asked about.
    private var stepper: some View {
        let reps = Binding { nextRep - 1 } set: { setReps?($0) }
        return FernletStepper("Reps you finished", value: reps, in: GuidedRepsEditor.repsRange, step: 1,
                              display: Text(verbatim: reps.wrappedValue.formatted()))
            .titled(Text("Reps you finished", comment: "Guided workout, after 'Missed the next one': how many reps the last set got, beside − and +.")
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.text ?? Color.bark))
            .stackingTitleWhenNarrow()
            .accessibilityIdentifier("\(identifier).reps")
    }
}

/// The question about one lift on a card: which lift, the answers, and once answered only what it says. "Change" opens
/// the answers again. A miss stays open until it is said how far the rep got.
struct LastRepCard: View {
    let name: String
    let perHand: Bool
    let now: LastRepSession
    let last: LastRepSession?
    let setReps: (Int) -> Void
    let choose: (LastRepNote?) -> Void
    @State private var isChanging = false
    @Environment(\.fernletFramedLook) private var look

    private var isOpen: Bool { isChanging || now.note == nil || now.note == .missed }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(Text(verbatim: name)) · \(Text(verbatim: LastRepWords.set(now, perHand: perHand)))",
                 comment: "Guided workout: the lift 'How was the last rep?' is about and its last set, e.g. 'Dumbbell press · 40 lb × 6'. Both arrive translated.")
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowDetail)
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()
            if isOpen {
                LastRepQuestion(selected: now.note, nextRep: now.nextRep, identifier: "workout.guided.lastRep",
                                setReps: setReps, choose: chosen)
            } else if let note = now.note {
                answered(note)
            }
        }
    }

    /// What the answer says, the answer itself when that does not repeat it, and "Change".
    @ViewBuilder private func answered(_ note: LastRepNote) -> some View {
        let remark = LastRepWords.remark(now, since: last, perHand: perHand)
        if let remark {
            Text(remark)
                .font(look == nil ? .fernlet(.label) : FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(look?.sage ?? Color.moss.opacity(0.16), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityIdentifier("workout.guided.lastRep.remark")
        }
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            if remark == nil || LastRepComparison(now, since: last).isProgress {
                Text(LastRepWords.answer(note, rep: now.nextRep))
                    .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
            }
            Spacer(minLength: 0)
            Button { isChanging = true } label: {
                Text("Change")
                    .font(look == nil ? .fernlet(.label) : FernletFramedFont.sheetControl)
                    .foregroundStyle(look?.link ?? Color.moss)
            }
            .buttonStyle(.plain)
            .fernletTapTarget()
            .accessibilityLabel(Text("Change how the last rep went", comment: "VoiceOver, guided workout: the button that opens the answers to 'How was the last rep?' again."))
            .accessibilityInputLabels([Text("Change")])
            .accessibilityIdentifier("workout.guided.lastRep.change")
        }
    }

    /// Keeps the answer, then says what it comes to: the card closes under VoiceOver's cursor.
    private func chosen(_ note: LastRepNote?) {
        choose(note)
        GuidedTouchCue.play(.tick)
        guard let note, note != .missed else { return }
        isChanging = false
        guard let answered = LastRepSession(reps: now.reps, weights: now.weights, unit: now.unit, note: note) else { return }
        FernletAnnouncer.system.announce(
            .status, LastRepWords.remark(answered, since: last, perHand: perHand) ?? LastRepWords.answer(note, rep: answered.nextRep)
        )
    }
}

// MARK: - Where it is asked and shown

/// The question about the lift just finished, or about each lift of a superset in turn, in the rest before the next lift, with that lift's "Edit reps". With no
/// such rest it is over the step the run moved on to. Gone once the rest is left, or a set of the next step is done. A run the watch carries is asked there.
struct GuidedLastRepCard: View {
    var store: FernletStore
    let run: GuidedWorkoutRunState

    var body: some View {
        if !run.isCarriedByWatch {
            // Bounded: a superset's lifts.
            ForEach(run.lastRepLifts) { question($0) }
        }
    }

    @ViewBuilder private func question(_ lift: GuidedWorkoutRunState.Exercise) -> some View {
        if let result = GuidedRunLoadLog.result(for: lift), let now = LastRepSession(result) {
            VStack(alignment: .leading, spacing: 6) {
                LastRepCard(name: lift.displayedName, perHand: lift.perHand == true, now: now, last: lift.lastRepBefore) { reps in
                    store.guidedSetLastSetReps(reps, exerciseID: lift.id)
                    GuidedTouchCue.play(.tick)
                } choose: { note in
                    store.guidedSetLastRep(note, exerciseID: lift.id)
                }
                GuidedEditRepsButton(store: store, exercise: lift, label: Text("Edit reps"))
                    // The next lift's own "Edit reps" is on the same screen.
                    .accessibilityLabel(Text("Edit reps for \(lift.displayedName)"))
            }
            .id(lift.id)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .modifier(MoveInsetCardFrame(cornerRadius: 14))
        }
    }
}

/// The question about the workout's last lift, or each lift of the superset it ended on, on the finish screen: the run
/// is logged by then, so an answer goes onto the logged row.
struct GuidedFinishLastRepCards: View {
    let run: GuidedWorkoutRunState
    var store: FernletStore
    let logged: Workout

    var body: some View {
        // Bounded: a superset's lifts.
        ForEach(run.lastRepLifts) { GuidedFinishLastRepCard(lift: $0, run: run, store: store, logged: logged) }
    }
}

/// The question about one lift on the finish screen.
struct GuidedFinishLastRepCard: View {
    let lift: GuidedWorkoutRunState.Exercise
    let run: GuidedWorkoutRunState
    var store: FernletStore
    /// The lift's record as last saved, so a refused edit keeps showing what the row has.
    @State private var saved: ExerciseResult

    /// Nil when `logged` holds no record of the lift.
    init?(lift: GuidedWorkoutRunState.Exercise, run: GuidedWorkoutRunState, store: FernletStore, logged: Workout) {
        guard let index = GuidedRunLoadLog.lastRepRow(of: lift, in: logged), let result = logged.exerciseResults?[index] else { return nil }
        self.lift = lift
        self.run = run
        self.store = store
        _saved = State(initialValue: result)
    }

    var body: some View {
        if let now = LastRepSession(saved) {
            LastRepCard(name: lift.displayedName, perHand: lift.perHand == true, now: now, last: lift.lastRepBefore) { reps in
                save(saved.lastRep, reps: reps)
                GuidedTouchCue.play(.tick)
            } choose: { note in
                save(note, reps: now.lastReps)
            }
            .modifier(GuidedFinishCardFrame())
        }
    }

    private func save(_ note: LastRepNote?, reps: Int) {
        if let result = store.saveLastRep(note, reps: reps, for: lift, inGuidedRun: run) { saved = result }
    }
}

/// "Last time: 40 lb × 6, rep 7 got halfway", on the lift's card at every set. Nothing without a note.
struct GuidedLastRepLine: View {
    let exercise: GuidedWorkoutRunState.Exercise
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let last = exercise.lastRepBefore, let line = LastRepWords.lastTime(last, perHand: exercise.perHand == true) {
            Text(line)
                .font(look == nil ? .fernlet(.body) : FernletFramedFont.body)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
                .accessibilityIdentifier("workout.guided.lastRep.lastTime")
        }
    }
}
