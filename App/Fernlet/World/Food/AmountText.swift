import FernletDomainModel
import FernletUI
import SwiftUI

/// The words for an amount ("½ serving", "⅓ of the dish", "310 g"): the strip, the meal's card, Recent,
/// the amount row and the amount sheet all read them here.
enum AmountText {
    /// `choice` in words.
    static func text(_ choice: ChosenAmount) -> String {
        switch choice.unit {
        case .servings: servings(choice.quantity)
        case .wholeDish: dish(choice.quantity)
        case .measure(let unit): measure(choice.quantity, unit: unit)
        }
    }

    /// What a meal was logged with, in words; nil for a meal with no amount of its own.
    static func text(for meal: Meal) -> String? { meal.loggedAmount.map { text($0.choice) } }

    /// The amount as a sentence of its own, without its full stop: "The whole dish".
    static func sentence(for meal: Meal) -> String? {
        text(for: meal).map { $0.prefix(1).localizedUppercase + $0.dropFirst() }
    }

    /// Whether a quantity is one as it is written, so its noun agrees with the number on screen.
    private static func readsAsOne(_ quantity: Double) -> Bool { abs(quantity - 1) < 0.005 }

    /// "½ serving", "1 serving", "1½ servings": one or less is one serving.
    static func servings(_ quantity: Double) -> String {
        let number = AmountNumber.display(quantity)
        return quantity <= 1 || readsAsOne(quantity)
            ? String(localized: "\(number) serving", comment: "An amount of a recipe or product of one serving or less, e.g. '½ serving' or '1 serving'. The number is already formatted.")
            : String(localized: "\(number) servings", comment: "An amount of more than one serving, e.g. '1½ servings'. The number is already formatted.")
    }

    /// "⅓ of the dish", "the whole dish", "2 whole dishes".
    private static func dish(_ quantity: Double) -> String {
        let number = AmountNumber.display(quantity)
        if readsAsOne(quantity) {
            return String(localized: "the whole dish", comment: "An amount: everything the recipe makes")
        }
        return quantity < 1
            ? String(localized: "\(number) of the dish", comment: "An amount: a share of everything the recipe makes, e.g. '⅓ of the dish'")
            : String(localized: "\(number) whole dishes", comment: "An amount: more than everything the recipe makes, e.g. '1½ whole dishes'")
    }

    /// "310 g", "0.5 cups", "40 g": a weight's or volume's symbol, or the unit's own word.
    static func measure(_ quantity: Double, unit: RecipeUnit) -> String {
        let number = unit.tidyAmount(quantity).formatted(.number.precision(.fractionLength(0...2)))
        return "\(number) \(symbol(of: unit))"
    }

    /// A weight's or volume's symbol ("g"), or the unit's own word in the person's language ("cups").
    static func symbol(of unit: RecipeUnit) -> String {
        switch unit {
        case .milligram, .gram, .kilogram, .milliliter, .liter, .ounce, .pound: unit.rawValue
        default: unit.label.localizedLowercase
        }
    }

    /// `choice`'s number as the amount sheet's field shows it: fractions for servings and shares, a plain
    /// ungrouped decimal for a weight or volume, so what is shown reads back as itself.
    static func field(_ choice: ChosenAmount) -> String {
        switch choice.unit {
        case .servings, .wholeDish: AmountNumber.display(choice.quantity)
        case .measure: RecipeQuantityDisplay.display(choice.quantity)
        }
    }

    /// A unit's name on the amount sheet's control.
    static func title(of unit: AmountUnit) -> Text {
        switch unit {
        case .servings: Text("Servings")
        case .wholeDish: Text("Whole dish")
        case .measure(let recipeUnit): Text(verbatim: recipeUnit.label)
        }
    }

    /// The line under an amount of a dish: what share of it that is, or what it weighs.
    static func context(_ choice: ChosenAmount, of subject: AmountSubject, isCooked: Bool = false) -> String? {
        guard let dish = subject.dishServings else { return nil }
        switch choice.unit {
        case .servings:
            // "1 of the 1 servings" says nothing.
            guard dish > 1 else { return nil }
            let had = AmountNumber.display(choice.quantity)
            let made = AmountNumber.display(dish)
            return isCooked
                ? String(localized: "\(had) of the \(made) servings you cooked.", comment: "Under the amount on cooking mode's All done page, e.g. '1 of the 6 servings you cooked.'")
                : String(localized: "\(had) of the \(made) servings it makes.", comment: "Under an amount of a recipe, e.g. '1½ of the 4 servings it makes.'")
        case .wholeDish:
            let amount = servings(choice.servings(of: subject))
            return String(localized: "That's \(amount).", comment: "Under a share of the whole dish: the same amount in servings, e.g. 'That's 1⅓ servings.'")
        case .measure(let unit):
            guard let measure = subject.measure else { return nil }
            let whole = self.measure(measure.perServing * dish, unit: unit)
            let one = self.measure(measure.perServing, unit: unit)
            return String(localized: "It makes \(whole), so \(one) is 1 serving.", comment: "Under a weight or volume of a recipe, e.g. 'It makes 1,240 g, so 310 g is 1 serving.'")
        }
    }
}
