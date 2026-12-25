import FernletCoachLink
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Everything a plan needs decided, on one page. Nothing is chosen beforehand; the button counts what is
/// left and saves only once every question has an answer.
struct CoachLinkDecideView: View {
    let decision: CoachLinkDecision
    let sex: BiologicalSex
    let onSaved: (CoachLinkSavedPlan) -> Void
    let onLeave: () -> Void
    /// Whether the last tap on the way out could not be written.
    @State private var couldNotKeep = false

    var body: some View {
        CoachLinkSheetPage(title: title, hasRule: true) {
            if isFromYourCoach { intro } else { CoachLinkStartCard(decision: decision) }
            CoachLinkBlockersCard(blockers: decision.blockers)
            questions
            if !isFromYourCoach { caution }
        } footer: {
            if let problem {
                CoachLinkNote(problem, fill: CoachLinkPalette.yellow).accessibilityIdentifier("coachLink.problem")
            }
            CoachLinkButton(title: buttonTitle, sprite: decision.canSave && !isOnlyChange ? WorldSprites.check : nil, identifier: "coachLink.save", action: save)
                .disabled(!decision.canSave)
            CoachLinkTextButton(title: leaveTitle, identifier: isFromYourCoach ? "coachLink.later" : "coachLink.dontKeep", action: leave)
        }
        .accessibilityIdentifier("coachLink.decide")
    }

    // MARK: The page

    private var isFromYourCoach: Bool {
        if case .yourCoach = decision.standing { return true }
        return false
    }

    /// Whether all there is to decide is a workout both changed.
    private var isOnlyChange: Bool {
        !decision.changeQuestions.isEmpty && decision.exerciseQuestions.isEmpty && decision.dayQuestions.isEmpty
    }

    private var title: String {
        if isOnlyChange && isFromYourCoach {
            return String(localized: "coachLink.change.title", defaultValue: "You both changed it",
                          comment: "Title of the page when the person and their coach both changed one workout")
        }
        return isFromYourCoach
            ? String(localized: "coachLink.decide.title", defaultValue: "Needs your decision",
                     comment: "Title of the page with the questions about a coach's plan")
            : String(localized: "coachLink.keep.title", defaultValue: "Before you keep it",
                     comment: "Title of the page with the questions about a plan that was not made for the person")
    }

    /// The sentence over the questions of the person's own coach's plan.
    @ViewBuilder private var intro: some View {
        let count = decision.exerciseQuestions.count + decision.dayQuestions.count + decision.changeQuestions.count
        let coach = CoachLinkCopy.called(decision.standing.coachName ?? "")
        if !isOnlyChange, count > 0 {
            CoachLinkText(count == decision.dayQuestions.count && count > 1
                ? CoachLinkCopy.daysIntro(count, coach: coach) : CoachLinkCopy.intro(count, coach: coach))
        } else if count == 0 {
            CoachLinkText(decision.reviewedPlan.title)
        }
    }

    @ViewBuilder private var questions: some View {
        let days = decision.dayQuestions
        let count = decision.exerciseQuestions.count + (days.count > 1 ? 0 : days.count)
        if !isFromYourCoach, count > 0 { SectionLabel(verbatim: CoachLinkCopy.chooseThese(count)) }
        ForEach(decision.exerciseQuestions) { CoachLinkExerciseCard(decision: decision, question: $0, sex: sex) }
        if days.count > 1 {
            CoachLinkDaysSection(decision: decision)
        } else {
            ForEach(days) { CoachLinkDayCard(decision: decision, question: $0) }
        }
        ForEach(decision.changeQuestions) { CoachLinkChangeSection(decision: decision, question: $0) }
        if isOnlyChange {
            CoachLinkText(String(localized: "coachLink.change.legend", defaultValue: "What’s different is in bold. Only this day changes.",
                                 comment: "Under the two versions of one workout"), isQuiet: true)
        }
        if !days.isEmpty, isFromYourCoach || days.count > 1 {
            CoachLinkNote(String(localized: "coachLink.decide.doneStays", defaultValue: "Workouts you’ve already done never change.",
                                 comment: "Under the days of a coach's plan that already have a workout"))
        }
    }

    /// What Fernlet can't check for somebody else's plan.
    private var caution: some View {
        let isStranger = decision.standing.isStranger
        return CoachLinkText(isStranger
            ? String(localized: "coachLink.keep.cautionStranger",
                     defaultValue: "Not made for you, so the sets and reps may be too much. Go lighter at first.",
                     comment: "Under a plan from somebody nothing vouches for, before it is kept")
            : String(localized: "coachLink.keep.caution",
                     defaultValue: "Made for someone else, so the sets and reps may be too much. Go lighter at first.",
                     comment: "Under a plan the coach made for somebody else, before it is kept"), isQuiet: true)
    }

    // MARK: The buttons

    private var buttonTitle: String {
        if decision.unansweredCount > 0 { return CoachLinkCopy.leftToChoose(decision.unansweredCount) }
        if isOnlyChange, decision.changeQuestions.count == 1, let question = decision.changeQuestions.first {
            return decision.answer(to: question) == .keepMine
                ? CoachLinkChangeSection.keepMine : CoachLinkCopy.useTheirs(coach: decision.standing.coachName)
        }
        return String(localized: "coachLink.decide.save", defaultValue: "Save the plan", comment: "Button: puts a coach's plan on the calendar")
    }

    private var leaveTitle: String {
        isFromYourCoach
            ? String(localized: "coachLink.decide.later", defaultValue: "Decide later",
                     comment: "Button: puts a coach's plan aside, to be decided from the Move page")
            : CoachLinkReviewCopy.dontKeep
    }

    private func save() {
        couldNotKeep = false
        guard let saved = decision.save() else {
            FernletFeedback.system.play(.failed)
            return
        }
        FernletFeedback.system.play(.done)
        onSaved(saved)
    }

    /// "Decide later" and "Don't keep it" both close the page once the inbox has it right.
    private func leave() {
        let isWritten = isFromYourCoach ? decision.decideLater() : decision.dontKeep()
        guard isWritten else {
            couldNotKeep = true
            return
        }
        onLeave()
    }

    /// Why the last tap did nothing.
    private var problem: String? {
        if couldNotKeep { return Self.notWritten }
        switch decision.saveProblem {
        case nil, .blocked: return nil
        case .questionsLeft:
            guard decision.unansweredCount > 0 else { return nil }
            return String(localized: "coachLink.problem.changed", defaultValue: "Your calendar changed, so there is something new to choose.",
                          comment: "A coach's plan was not saved: a new question came up as it was being saved")
        case .nothingLeft:
            return String(localized: "coachLink.problem.empty", defaultValue: "Everything is left out, so there is nothing to save.",
                          comment: "A coach's plan was not saved: the person's choices leave no workout in it")
        case .notSaved: return Self.notWritten
        }
    }

    private static var notWritten: String {
        String(localized: "coachLink.problem.notSaved", defaultValue: "Fernlet couldn’t save this. Nothing was changed, so you can try again.",
               comment: "A coach's plan was not saved, or could not be put aside: the phone could not be written to")
    }
}

/// What stops a plan altogether, in the importer's own words. Nothing without blockers.
struct CoachLinkBlockersCard: View {
    let blockers: [CoachPlanIssue]

    var body: some View {
        if !blockers.isEmpty {
            CoachLinkCard(fill: CoachLinkPalette.yellow, spacing: 8) {
                Text("Can't add this plan yet")
                    .font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(blockers.enumerated()), id: \.offset) { CoachLinkText($0.element.detail) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("coachLink.blockers")
        }
    }
}

extension CoachLinkStanding {
    /// The coach's name where something vouches for it: never a name a link only claims.
    var coachName: String? {
        switch self {
        case .yourCoach(let name): name
        case .someoneElse(let coachName): coachName
        case .stranger: nil
        }
    }
}
