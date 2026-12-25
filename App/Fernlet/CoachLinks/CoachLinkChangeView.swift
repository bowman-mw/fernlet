import FernletCoachLink
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// A workout both sides changed: the two versions, one under the other, with what is different in bold.
struct CoachLinkChangeSection: View {
    let decision: CoachLinkDecision
    let question: CoachLinkChangeQuestion

    var body: some View {
        let lines = CoachLinkVersions.lines(of: question)
        let chosen = decision.answer(to: question)
        let coach = decision.standing.coachName
        VStack(alignment: .leading, spacing: 14) {
            CoachLinkText(CoachLinkCopy.whichOne(question.dayKey, workoutName))
            CoachLinkVersionCard(title: Self.keepMine, detail: nil, lines: lines.mine, removed: Self.youRemoved,
                                 isChosen: chosen == .keepMine, identifier: "coachLink.keepMine") { decision.answer(question, .keepMine) }
            CoachLinkVersionCard(title: CoachLinkCopy.useTheirs(coach: coach),
                                 detail: coach.map { CoachLinkCopy.changedByCoach($0, made: decision.link.made) },
                                 lines: lines.theirs, removed: Self.coachRemoved,
                                 isChosen: chosen == .useTheirs, identifier: "coachLink.useTheirs") { decision.answer(question, .useTheirs) }
        }
    }

    private var workoutName: String {
        question.theirs.map(CoachLinkCopy.name) ?? question.mine?.displayedName ?? String(localized: "Workout")
    }

    static var keepMine: String {
        String(localized: "coachLink.change.keepMine", defaultValue: "Keep mine",
               comment: "Choice between two versions of a workout, and the button that saves it: the person's own")
    }

    private static var youRemoved: String {
        String(localized: "coachLink.change.youRemoved", defaultValue: "You took this workout out.",
               comment: "In place of the person's version of a workout: they deleted it")
    }

    private static var coachRemoved: String {
        String(localized: "coachLink.change.coachRemoved", defaultValue: "The new plan leaves this workout out.",
               comment: "In place of the plan's version of a workout: the plan no longer has it")
    }
}

/// One version of a workout, a button as a whole. The chosen one is green, has a thicker ring and a check.
struct CoachLinkVersionCard: View {
    let title: String
    let detail: String?
    let lines: [CoachLinkVersionLine]
    /// Stands in for the lines when this side has none.
    let removed: String
    let isChosen: Bool
    let identifier: String
    let onChoose: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        Button(action: onChoose) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: title).font(FernletFramedFont.cardTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                        if let detail {
                            Text(verbatim: detail).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ShoppingCheckbox(isOn: isChosen)
                }
                if lines.isEmpty { CoachLinkText(removed, isQuiet: true) }
                ForEach(lines) { line in
                    WorldPalette.rule.frame(height: 1)
                    row(line)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(isChosen ? CoachLinkPalette.green : WorldPalette.paperLight, in: shape)
            .modifier(MoveInsetCardFrame())
            .overlay { if isChosen { shape.inset(by: -2).strokeBorder(look?.accent ?? WorldPalette.moss, lineWidth: 5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func row(_ line: CoachLinkVersionLine) -> some View {
        WholeWordsStack(alignment: .firstTextBaseline, stackSpacing: 2) {
            Text(verbatim: line.name)
                .font(line.isDifferent ? FernletFramedFont.bodyBold : FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
                .keepsWholeWords(line.name, font: FernletFramedFont.bodyBold)
            Text(verbatim: line.amount)
                .font(line.isDifferent ? FernletFramedFont.rowValueBold : FernletFramedFont.rowValue)
                .foregroundStyle(line.isDifferent ? WorldPalette.bark : WorldPalette.dim)
                .layoutPriority(1)
        }
    }

    /// The card in words, with "different" said where the page draws it bold.
    private var spoken: String {
        let rows = lines.map { line in
            let text = [line.name, line.amount].filter { !$0.isEmpty }.joined(separator: " ")
            guard line.isDifferent else { return text }
            return String(localized: "coachLink.change.different", defaultValue: "\(text), different",
                          comment: "VoiceOver, one line of a workout that is not the same in the other version. Argument: 'Box squat 3 × 8'.")
        }
        return ([title] + [detail].compactMap(\.self) + (rows.isEmpty ? [removed] : rows)).joined(separator: ". ")
    }
}
