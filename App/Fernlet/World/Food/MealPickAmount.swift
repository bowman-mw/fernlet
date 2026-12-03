import FernletDomainModel
import FernletUI
import SwiftUI

/// The amount under the recipe or food picked in Log meal (owner, 2026-12-03): the amount row and what it
/// gives. "Other…" opens the amount sheet, which hands the amount back here; Log meal's own Save logs it.
struct MealPickAmount: View {
    /// What was picked; a dish weighed on the sheet gains that weight.
    @Binding var question: HowMuchQuestion
    @Binding var choice: ChosenAmount
    /// Keeps a weighed dish's serving with its recipe; nil for a food.
    var onWeighed: ((ServingMeasure) -> Void)?
    @State private var isChoosingOther = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AmountRow(choice: $choice, subject: question.subject) { isChoosingOther = true }
            FoodMacroTagRow(macros: question.macros(choice.servings(of: question.subject)))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 6)
        .sheet(isPresented: $isChoosingOther) {
            HowMuchSheet(question: asked, saveLabel: "Done", onWeighed: keepWeight,
                         onCancel: { isChoosingOther = false }) { amount, _ in
                question.subject = amount.subject
                choice = amount.choice
                isChoosingOther = false
            }
            .fernletSheet()
        }
    }

    /// The weighed dish, kept with the recipe and here too, so a Cancel after weighing doesn't ask again.
    private func keepWeight(_ measure: ServingMeasure) {
        question.subject = AmountSubject(dishServings: question.subject.dishServings, measure: measure)
        question.asksWeight = false
        onWeighed?(measure)
    }

    /// The question, opened on the amount chosen so far. Log meal asks for the meal itself.
    private var asked: HowMuchQuestion {
        var asked = question
        asked.initial = choice
        return asked
    }
}
