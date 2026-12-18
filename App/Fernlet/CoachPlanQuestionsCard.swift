//
//  CoachPlanQuestionsCard.swift
//  Fernlet
//
//  The review screen's questions about a pasted plan's exercise names (2026-12-18): each name Fernlet
//  couldn't place, with the person's closest exercises to pick from, or leaving it out.
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// Asks what each unplaced exercise name means. The plan can't be added until every one is answered.
struct CoachPlanQuestionsCard: View {
    let questions: [CoachPlanNameMatches.Question]
    @Binding var answers: [String: CoachPlanNameAnswer]
    @Environment(\.fernletFramedLook) private var look

    private var dimInk: Color { look?.dim ?? Color.slate }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if look != nil {
                SectionLabel("Which exercise is this?")
            } else {
                Text("Which exercise is this?").font(.fernlet(.label)).foregroundStyle(dimInk)
            }
            Text("Fernlet doesn't know these names. Pick the one it means, or leave it out.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(dimInk)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(questions) { question in
                row(question)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .modifier(MoveInsetCardFrame(cornerRadius: look == nil ? FernletMetrics.radiusMd : FernletFramedLook.cardRadius))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachPlan.questions")
    }

    private func row(_ question: CoachPlanNameMatches.Question) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: question.name)
                .font(.fernlet(.body))
                .foregroundStyle(look?.text ?? Color.bark)
                .fixedSize(horizontal: false, vertical: true)
            if let problem = question.problem {
                Text(verbatim: problem)
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(dimInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FernletMenu {
                for name in question.candidates {
                    FernletMenuButton(Text(verbatim: ExerciseHowToCatalog.displayName(for: name)),
                                      isSelected: answers[question.id] == .same(as: name)) {
                        answers[question.id] = .same(as: name)
                    }
                }
                FernletMenuButton("Leave it out", isSelected: answers[question.id] == .leftOut) {
                    answers[question.id] = .leftOut
                }
            } label: {
                Self.answerText(answers[question.id])
            }
            .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            .accessibilityLabel(Text(verbatim: question.name))
            .accessibilityValue(Self.answerText(answers[question.id]))
            .accessibilityIdentifier("coachPlan.question")
        }
    }

    /// The answer so far, as the menu's button draws it.
    private static func answerText(_ answer: CoachPlanNameAnswer?) -> Text {
        switch answer {
        case .same(let name): Text(verbatim: ExerciseHowToCatalog.displayName(for: name))
        case .leftOut: Text("Leave it out")
        case nil: Text("Choose an exercise")
        }
    }
}
