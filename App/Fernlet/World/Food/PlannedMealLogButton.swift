import FernletDomainModel
import FernletUI
import SwiftUI

/// A planned meal's Log (Planned today, the meal planner): a tap logs one serving as the meal it was
/// planned for, as it always has; a press and hold raises the hold card to choose the amount first (owner,
/// 2026-12-03). VoiceOver and Voice Control get "Choose amount" on the button, so nobody has to hold.
struct PlannedMealLogButton: View {
    let recipe: RecipeDefinition
    let isSaved: Bool
    /// The meal it was planned for; nil files it as Auto would.
    let mealType: MealType?
    let identifier: String
    /// The amount sheet's questions, and where a weighed dish is kept.
    var store: FernletStore
    /// Logs the recipe; a nil amount is one serving, a nil meal Auto's.
    let onLog: (MealType?, LoggedAmount?) -> Void
    @State private var held: RecipeTileHold?
    /// The choice made on the card, run once the card has gone.
    @State private var pending: RecipeTileHoldChoice?
    /// Set by a hold, so letting go is not also a tap.
    @State private var holdFired = false

    var body: some View {
        Button("Log") {
            guard !holdFired else {
                holdFired = false
                return
            }
            onLog(mealType, nil)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
        .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
            holdFired = true
            FernletFeedback.system.play(.held)
            raiseCard()
        })
        .accessibilityLabel("Log \(recipe.name)")
        .accessibilityAction(named: Text("Choose amount")) { raiseCard() }
        .accessibilityIdentifier(identifier)
        .fullScreenCover(item: $held, onDismiss: runPendingChoice) { hold in
            RecipeTileHoldLayer(hold: hold, store: store) { choice in
                pending = choice
                setHeld(nil)
            }
            .presentationBackground(.clear)
        }
    }

    private func raiseCard() {
        setHeld(RecipeTileHold(
            id: "planned-\(recipe.id.uuidString)",
            model: RecipeTileModel.recipe(recipe, kind: isSaved ? .web : .yours, perServing: nil, foods: [:]),
            item: .planned(recipe, isSaved: isSaved, mealType)
        ))
    }

    /// Raises or lowers the card with the cover's slide turned off (the layer draws its own fade).
    private func setHeld(_ hold: RecipeTileHold?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { held = hold }
    }

    /// Runs what was chosen on the card, now that it has gone.
    private func runPendingChoice() {
        holdFired = false
        guard let pending else { return }
        self.pending = nil
        guard case .log(let mealType, let amount) = pending else { return }
        onLog(mealType, amount)
    }
}
