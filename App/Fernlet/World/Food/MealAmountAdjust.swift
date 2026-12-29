import FernletDomainModel
import FernletUI
import SwiftUI

/// What Adjust meal's save does to a meal's whole amount.
struct MealAmountCorrection: Equatable {
    /// The amount the meal remembers from now on; nil for a meal that never had one of its own.
    let logged: LoggedAmount?
    /// The vitamins and minerals of a meal with no components: the opened meal's, at the amount's share. A
    /// figure, not a factor, so saving twice is saving once.
    let micronutrients: Micronutrients
    /// Whether the amount is all that changed, so what the meal was is not rewritten.
    let isOnlyChange: Bool
}

/// The whole-dish amount Adjust meal offers for a meal logged from a recipe or a product (owner,
/// 2026-12-03): the amount the meal remembers, or, for one logged before amounts were kept, multiples of
/// what was logged.
struct MealAmountBasis: Equatable {
    let subject: AmountSubject
    /// The amount at open.
    let opened: ChosenAmount
    /// False for a meal logged before amounts were kept: its row reads "As logged" and steps from there.
    let isRemembered: Bool

    /// The basis for `meal`; nil for a typed meal, which has no one amount, and for a product logged as one
    /// "serving" item, whose own amount field is already the whole amount.
    static func of(_ meal: Meal) -> MealAmountBasis? {
        if let logged = meal.loggedAmount {
            guard !isOneServingItem(meal) else { return nil }
            return MealAmountBasis(subject: logged.subject, opened: logged.choice, isRemembered: true)
        }
        guard meal.mealSource == .recipe || meal.confidenceToken == .savedProduct, !isOneServingItem(meal) else { return nil }
        return MealAmountBasis(subject: AmountSubject(dishServings: nil, measure: nil), opened: .oneServing, isRemembered: false)
    }

    /// A product logged as a single "serving" component (a scan, a picked food).
    static func isOneServingItem(_ meal: Meal) -> Bool {
        meal.mealSource != .recipe && meal.componentSnapshots.count == 1
            && meal.componentSnapshots[0].unit == RecipeUnit.serving.rawValue
    }

    /// The opened amount in servings.
    var openedServings: Double { opened.servings(of: subject) }

    /// How much of the opened meal `choice` is.
    func scale(to choice: ChosenAmount) -> Double { choice.servings(of: subject) / openedServings }

    /// `items` moved from one amount to another: each keeps its own edits and its frozen base.
    func items(
        _ items: [MealComponentCorrectionInput], from old: ChosenAmount, to new: ChosenAmount
    ) -> [MealComponentCorrectionInput] {
        let ratio = new.servings(of: subject) / old.servings(of: subject)
        guard ratio.isFinite, ratio > 0, ratio != 1 else { return items }
        return items.map { item in
            var moved = item
            moved.quantity *= ratio
            return moved
        }
    }

    /// Whether `items` are the opened meal's own, each at the amount's share, so nothing but the amount moved.
    func itemsFollow(_ items: [MealComponentCorrectionInput], of meal: Meal, at choice: ChosenAmount) -> Bool {
        guard items.count == meal.componentSnapshots.count else { return false }
        let scale = scale(to: choice)
        return zip(items, meal.componentSnapshots).allSatisfy { item, opened in
            item.id == opened.id && abs(item.quantity - opened.quantity * scale) <= 0.001 * max(1, opened.quantity * scale)
        }
    }

    /// What Adjust's save does to `meal` at `choice`.
    ///
    /// - Parameter meal: The logged meal being adjusted.
    /// - Parameter choice: The amount the person chose.
    /// - Parameter editedContents: Whether an item or a macro was changed by hand beside the amount.
    func correction(of meal: Meal, to choice: ChosenAmount, editedContents: Bool) -> MealAmountCorrection {
        let isMoved = choice != opened
        let logged: LoggedAmount? = switch (isRemembered, isMoved) {
        case (false, _): nil
        // Left alone it is kept as it is stored, a newer build's unit included.
        case (true, false): meal.loggedAmount
        case (true, true): LoggedAmount(choice, of: subject)
        }
        return MealAmountCorrection(
            logged: logged,
            micronutrients: meal.micronutrientSnapshot.scaled(by: scale(to: choice)),
            isOnlyChange: isMoved && !editedContents
        )
    }

    /// What Adjust's save does to the amount of a product logged as one "serving" item, whose own amount is
    /// the whole amount; nil for a meal with no amount.
    static func oneItemCorrection(of meal: Meal, items: [MealComponentCorrectionInput]) -> MealAmountCorrection? {
        guard let logged = meal.loggedAmount, let opened = meal.componentSnapshots.first else { return nil }
        let kept = MealAmountCorrection(logged: logged, micronutrients: meal.micronutrientSnapshot, isOnlyChange: false)
        guard items.count == 1, items[0].id == opened.id else {
            return MealAmountCorrection(logged: nil, micronutrients: Micronutrients(), isOnlyChange: false)
        }
        guard items[0].quantity != opened.quantity else { return kept }
        let servings = ChosenAmount(quantity: items[0].quantity, unit: .servings)
        return MealAmountCorrection(
            logged: servings.isLoggable(for: logged.subject) ? LoggedAmount(servings, of: logged.subject) : nil,
            micronutrients: meal.micronutrientSnapshot, isOnlyChange: false)
    }

    /// `choice` in words: the amount itself, or a multiple of what was logged.
    func text(_ choice: ChosenAmount) -> String {
        guard !isRemembered else { return AmountText.text(choice) }
        guard !AmountLadder.isAt(1, choice.quantity) else {
            return String(localized: "As logged", comment: "Adjust meal's amount, for a meal logged before Fernlet kept amounts: no change yet")
        }
        return "\(AmountNumber.display(choice.quantity))\u{00D7}"
    }
}

/// Adjust meal's "How much" card: the amount of the whole dish, "Other…" where the amount is known, and
/// what share of the dish it is.
struct MealAmountCard: View {
    let name: String
    let basis: MealAmountBasis
    @Binding var choice: ChosenAmount
    /// What a number of servings comes to, for the amount sheet.
    let macros: (Double) -> Macros
    @State private var isChoosingOther = false
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                AmountRow(choice: $choice, subject: basis.subject, spokenValue: basis.isRemembered ? nil : basis.text(choice),
                          onOther: basis.isRemembered ? { isChoosingOther = true } : nil)
                if basis.isRemembered, let line = AmountText.context(choice, of: basis.subject) {
                    Text(verbatim: line)
                        .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                        .foregroundStyle(look?.dim ?? Color.softTaupe)
                        .fernletWrappingText()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(isPresented: $isChoosingOther) {
            HowMuchSheet(
                question: HowMuchQuestion(name: name, subject: basis.subject, macros: macros, initial: choice),
                saveLabel: "Done", onCancel: { isChoosingOther = false }
            ) { amount, _ in
                choice = amount.choice
                isChoosingOther = false
            }
            .fernletSheet()
        }
    }
}

/// "4 ingredients", folded: a tap opens the list to change one.
struct MealIngredientsFold: View {
    let count: Int
    @Binding var isOpen: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button {
            isOpen.toggle()
        } label: {
            FernletCard {
                HStack(spacing: 10) {
                    Text("^[\(count) ingredient](inflect: true)")
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fernletWrappingText()
                    Spacer(minLength: 8)
                    FernletIcon(isOpen ? .chevronDown : .chevron, scale: 2)
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityValue(isOpen ? Text("Open") : Text("Folded"))
        .accessibilityIdentifier("mealCorrection.ingredients")
    }
}
