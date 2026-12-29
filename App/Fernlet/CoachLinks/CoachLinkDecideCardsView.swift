import FernletDomainModel
import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// One exercise to decide about: what it is, why Fernlet asks, and the answers.
struct CoachLinkExerciseCard: View {
    let decision: CoachLinkDecision
    let question: CoachLinkExerciseQuestion
    let sex: BiologicalSex

    var body: some View {
        let name = CoachLinkCopy.name(of: question.exercise)
        CoachLinkCard(spacing: 10) {
            HStack(spacing: 13) {
                CoachLinkExercisePicture(name: question.exercise.name, sex: sex)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        .accessibilityAddTraits(.isHeader)
                    Text(verbatim: [question.sessionTitle, CoachLinkCopy.day(question.dayKey)].filter { !$0.isEmpty }.joined(separator: ", "))
                        .font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            CoachLinkNote(CoachLinkCopy.sentence(question.reason), fill: CoachLinkPalette.yellow)
            answers
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var answers: some View {
        let chosen = decision.answer(to: question)
        if let backup = question.backup {
            let title = CoachLinkCopy.useBackup(ExerciseHowToCatalog.displayName(for: backup.name), coach: decision.standing.coachName)
            CoachLinkChoiceList(options: [.init(answer: .useBackup, title: title, identifier: "coachLink.useBackup")] + common, chosen: chosen,
                                pictured: backup.name, sex: sex) { decision.answer(question, $0) }
        } else {
            CoachLinkChoiceBar(options: common, chosen: chosen) { decision.answer(question, $0) }
        }
    }

    private var common: [CoachLinkChoiceBar<CoachLinkExerciseAnswer>.Option] {
        [.init(answer: .leaveOut, title: String(localized: "Leave it out"), identifier: "coachLink.leaveOut"),
         .init(answer: .keep, title: CoachLinkReviewCopy.keepAnyway, identifier: "coachLink.keepExercise")]
    }
}

/// "Swap for Sam's" or "Keep both", for one day or for all of them.
struct CoachLinkDayChoice: View {
    let coach: String?
    let chosen: CoachLinkDayAnswer?
    let onChoose: (CoachLinkDayAnswer) -> Void

    var body: some View {
        CoachLinkChoiceBar(options: [
            .init(answer: .swap, title: CoachLinkCopy.swap(coach: coach), identifier: "coachLink.swap"),
            .init(answer: .keepBoth, title: String(localized: "Keep both"), identifier: "coachLink.keepBoth"),
        ], chosen: chosen, onChoose: onChoose)
    }
}

/// What the person has on a day and what the plan brings to it.
struct CoachLinkDayLines: View {
    let question: CoachLinkDayQuestion
    let coach: String?
    var isQuiet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            line(CoachLinkCopy.yours(question.yours.map(CoachLinkCopy.line).formatted(.list(type: .and))))
            line(CoachLinkCopy.theirs(question.theirs.map(CoachLinkCopy.line).formatted(.list(type: .and)), coach: coach))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ text: String) -> some View {
        Text(verbatim: text)
            .font(FernletFramedFont.notice)
            .foregroundStyle(isQuiet ? WorldPalette.dim : WorldPalette.bark)
            .fernletWrappingText()
    }
}

/// The one day of a plan that already has a workout.
struct CoachLinkDayCard: View {
    let decision: CoachLinkDecision
    let question: CoachLinkDayQuestion

    var body: some View {
        CoachLinkCard(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(verbatim: CoachLinkCopy.dayTaken(question.dayKey))
                    .font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                CoachLinkDayLines(question: question, coach: decision.standing.coachName)
            }
            .accessibilityElement(children: .combine)
            CoachLinkDayChoice(coach: decision.standing.coachName, chosen: decision.answer(to: question)) { decision.answer(question, $0) }
        }
        .accessibilityElement(children: .contain)
    }
}

/// Several days that already have a workout: one answer for all of them, or day by day.
struct CoachLinkDaysSection: View {
    let decision: CoachLinkDecision
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let questions = decision.dayQuestions
        let coach = decision.standing.coachName
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(verbatim: CoachLinkCopy.sameForAll(questions.count))
            CoachLinkDayChoice(coach: coach, chosen: shared(questions)) { decision.answerAllDays($0) }
        }
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(verbatim: String(localized: "coachLink.decide.dayByDay", defaultValue: "Or day by day",
                                          comment: "Heading over the days of a plan, each with its own choice, under one choice for all of them"))
            CoachLinkCard(spacing: 14) {
                ForEach(questions) { question in
                    if question.id != questions.first?.id { FernletDottedRule() }
                    row(question, coach: coach)
                }
            }
        }
    }

    private func row(_ question: CoachLinkDayQuestion, coach: String?) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 14))
        return VStack(alignment: .leading, spacing: 10) {
            layout {
                Text(verbatim: CoachLinkCopy.shortDay(question.dayKey))
                    .font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark)
                    .frame(minWidth: 66, alignment: .leading)
                CoachLinkDayLines(question: question, coach: coach, isQuiet: true)
            }
            .accessibilityElement(children: .combine)
            CoachLinkDayChoice(coach: coach, chosen: decision.answer(to: question)) { decision.answer(question, $0) }
        }
        .accessibilityElement(children: .contain)
    }

    /// The answer every day has, or nil while they differ.
    private func shared(_ questions: [CoachLinkDayQuestion]) -> CoachLinkDayAnswer? {
        let given = Set(questions.map { decision.answer(to: $0) })
        return given.count == 1 ? given.first.flatMap(\.self) : nil
    }
}

/// The day a plan starts, with its trail and a calendar to change it.
struct CoachLinkStartCard: View {
    let decision: CoachLinkDecision
    @State private var isPicking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(verbatim: String(localized: "coachLink.decide.start", defaultValue: "When should it start?",
                                          comment: "Heading over the day a plan would start"))
            CoachLinkCard {
                WholeWordsStack(spacing: 10, stackSpacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: CoachLinkCopy.day(decision.startDayKey))
                            .font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        Text(verbatim: detail).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .keepsWholeWords(detail, font: FernletFramedFont.note)
                    changeButton.layoutPriority(1)
                }
                CoachLinkTrailView(days: CoachLinkTrail.days(of: decision.reviewedPlan, startingOn: decision.startDayKey))
            }
        }
    }

    /// How long it is, and that the days are free when they are.
    private var detail: String {
        let days = max(decision.reviewedPlan.days.map(\.dayIndex).max() ?? 0, 1)
        return decision.dayQuestions.isEmpty ? CoachLinkCopy.nothingPlanned(days) : CoachLinkCopy.days(days)
    }

    private var changeButton: some View {
        Button { isPicking = true } label: {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.calendar, scale: 2)
                Text("Change")
            }
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .fixedSize()
        .accessibilityIdentifier("coachLink.changeStart")
        .popover(isPresented: $isPicking) {
            DatePicker(selection: start, in: Date()..., displayedComponents: .date) {
                Text(verbatim: String(localized: "coachLink.decide.start", defaultValue: "When should it start?",
                                                          comment: "Heading over the day a plan would start"))
            }
            .datePickerStyle(.graphical)
            .labelsHidden()
            .tint(WorldPalette.mossInk)
            .frame(width: 320)
            .padding(8)
            .presentationCompactAdaptation(.popover)
        }
    }

    private var start: Binding<Date> {
        Binding {
            FernletDate.date(fromDayKey: decision.startDayKey) ?? Date()
        } set: { picked in
            decision.startDayKey = FernletDate.dayKey(for: picked)
            isPicking = false
        }
    }
}
