//
//  RecipeIngredientRecipes.swift
//  Fernlet
//
//  Recipes as building blocks, step 3 (Docs/Recipes-As-Building-Blocks-Design-2026-11-15.md §2, §6,
//  §11): the recipe editor's ways to use a saved recipe as an ingredient — the "Your recipes" group
//  above food results, the "From your recipes" list, the amount a recipe line is typed in, the
//  recipe's own optional "Makes" amount, and the "Used in" note on a recipe others use.
//

import SwiftUI
import FernletDomainModel
import FoodCatalog
import FernletUI

/// What the recipe editor's ingredient rows need to offer saved recipes: the recipes this recipe may
/// use, every recipe by id (a bound row's servings and "Makes" amount), and the way to prepare a
/// picked recipe's recipe food. ``none`` offers nothing (the multipart parts editor, which is retired
/// in favour of separate recipes).
struct RecipeIngredientRecipeSource {
    let choices: [RecipeDefinition]
    let recipesByID: [UUID: RecipeDefinition]
    let prepare: (RecipeDefinition) -> FoodItem?
    /// Why `prepare` returned nil for a recipe, for the alert a refused pick shows.
    var gap: (RecipeDefinition) -> RecipeFoodGap? = { _ in nil }
    /// "Make a recipe for it" on a row nothing matched (owner pick P11a), or nil where it is not offered.
    var makeRecipe: ((ManualRecipeIngredientInput) -> Void)? = nil

    static let none = RecipeIngredientRecipeSource(choices: [], recipesByID: [:], prepare: { _ in nil })

    /// The store's recipes for a recipe being edited (`editing` nil while it is new).
    @MainActor
    static func from(
        _ store: FernletStore, editing: UUID?, makeRecipe: ((ManualRecipeIngredientInput) -> Void)? = nil
    ) -> RecipeIngredientRecipeSource {
        let all = store.allRecipesForNesting
        return RecipeIngredientRecipeSource(
            choices: store.recipeIngredientChoices(editing: editing),
            recipesByID: Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }),
            prepare: { store.prepareRecipeFood(for: $0) },
            gap: { store.recipeFoodGap(for: $0) },
            makeRecipe: makeRecipe
        )
    }
}

/// What a new recipe opened by "Make a recipe for it" starts with (owner pick P12a): the line's name,
/// and its amount as the recipe's "Makes" when that is a mass or volume, so the line uses the whole batch.
struct NewRecipeSeed {
    let name: String
    let makes: RecipeYield?

    init(row: ManualRecipeIngredientInput) {
        let trimmed = row.trimmedName
        name = trimmed.prefix(1).uppercased() + trimmed.dropFirst()
        makes = RecipeYield(quantity: row.quantity, unit: row.unit).validated
    }
}

/// "Make a recipe for it": opens a new recipe named after a line nothing matched; its save binds the
/// line to it (owner picks P11a, P12a).
struct MakeRecipeForItButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Make a recipe for it", systemImage: "plus.circle")
                .font(.fernlet(.label))
                .foregroundStyle(Color.moss)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("recipeIngredient.makeRecipe")
    }
}

/// The short "Your recipes" group above food results (owner pick P10a): at most three saved recipes
/// whose names hold the typed words.
struct RecipeSuggestionGroup: View {
    let recipes: [RecipeDefinition]
    let onPick: (RecipeDefinition) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Your recipes")
                .font(FernletFramedFont.rowDetailBold)
                .foregroundStyle(WorldPalette.dim)
                .accessibilityAddTraits(.isHeader)
            ForEach(recipes) { recipe in
                RecipeChoiceRow(recipe: recipe) { onPick(recipe) }
            }
        }
        .accessibilityIdentifier("recipeIngredient.recipeResults")
    }
}

/// One saved recipe offered as an ingredient: its name and what it makes.
struct RecipeChoiceRow: View {
    let recipe: RecipeDefinition
    let onPick: () -> Void

    var body: some View {
        Button(action: onPick) {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.pen, scale: 1)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: recipe.name)
                        .font(.fernlet(.body))
                        .foregroundStyle(Color.bark)
                    Text(RecipeMakesText.summary(for: recipe))
                        .font(.fernlet(.labelSmall))
                        .foregroundStyle(Color.slate)
                }
                Spacer(minLength: 8)
                Image(systemName: "plus.circle")
                    .foregroundStyle(Color.moss)
                    .accessibilityHidden(true)
            }
            .padding(10)
            .background(Color.parchment.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels([Text(verbatim: recipe.name)])
    }
}

/// The plain words for what a recipe makes, shown under its name wherever it is offered as an
/// ingredient and on a line that uses it.
enum RecipeMakesText {
    /// "4 servings" or "4 servings · makes 2 cups".
    static func summary(for recipe: RecipeDefinition) -> String {
        let servings = String(localized: "\(recipe.servings) servings",
                              comment: "How many servings a saved recipe makes, under its name when it is offered as an ingredient of another recipe")
        guard let makes = recipe.makes?.validated else { return servings }
        let amount = amountText(makes.quantity, unit: makes.recipeUnit)
        return String(localized: "\(servings) · makes \(amount)",
                      comment: "Under a saved recipe offered as an ingredient: its servings, then how much the whole recipe makes, e.g. '4 servings · makes 2 cups'")
    }

    /// The amount of a line that uses `recipe`, saved as `servings` of it, in the unit of the recipe's
    /// "Makes": 0.12 servings of a recipe that makes 250 ml in one serving is 30 ml. The figure is
    /// tidied for reading (`RecipeUnit.tidyAmount`). Nil when the recipe states no Makes, and the line
    /// then reads in servings.
    static func madeAmount(forServings servings: Double, of recipe: RecipeDefinition) -> (quantity: Double, unit: RecipeUnit)? {
        guard servings.isFinite, servings > 0, let makes = recipe.makes?.validated, let unit = makes.recipeUnit else { return nil }
        let amount = RecipeAmountUnit.makes(makes).amount(forServings: servings, of: recipe)
        return (unit.tidyAmount(amount), unit)
    }

    /// "2 cup", "1.5 batch" style amount text: the number in the person's locale and the unit's label.
    static func amountText(_ quantity: Double, unit: RecipeUnit?) -> String {
        let number = RecipeQuantityDisplay.display(quantity)
        guard let unit else { return number }
        return "\(number) \(unit.label)"
    }
}

/// The amount a line using a saved recipe is typed in: servings, batches, or the recipe's "Makes"
/// unit (owner pick P02a). The line is always saved in servings (`RecipeFood`); the field shows and
/// takes the amount in the chosen unit and says what it is in servings.
struct RecipeAmountRow: View {
    @Binding var ingredient: ManualRecipeIngredientInput
    let recipe: RecipeDefinition
    @Binding var unit: RecipeAmountUnit

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                TextField("Qty", value: amount, format: .number, prompt: .fieldPrompt("Qty"))
                    .keyboardType(.decimalPad)
                    .textContentType(.none)
                    .sheetTextInput()
                    .frame(maxWidth: 92)
                    .accessibilityIdentifier("recipeIngredient.recipeAmount")
                FernletDropdown("Unit", selection: $unit, options: RecipeAmountUnit.choices(for: recipe),
                                showsLabel: false, fullWidth: true) { choice in
                    Text(label(for: choice))
                }
            }
            if unit != .servings {
                Text("That's \(RecipeQuantityDisplay.display(ingredient.quantity)) servings of \(recipe.name).")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            }
        }
    }

    /// The typed amount in `unit`, written back as servings.
    private var amount: Binding<Double> {
        Binding(
            get: { unit.amount(forServings: ingredient.quantity, of: recipe) },
            set: { typed in
                let servings = typed * unit.servingsPerUnit(of: recipe)
                guard servings.isFinite, servings > 0 else { return }
                ingredient.quantity = min(servings, SharedRecipeLimits.maxQuantity)
                ingredient.unit = RecipeUnit.serving.rawValue
            }
        )
    }

    private func label(for choice: RecipeAmountUnit) -> String {
        switch choice {
        case .servings:
            String(localized: "servings", comment: "Unit choice for a line that uses another saved recipe: servings of that recipe")
        case .batches:
            String(localized: "batches", comment: "Unit choice for a line that uses another saved recipe: whole batches of that recipe, e.g. '½ batches'")
        case .makes(let yield):
            yield.recipeUnit?.label ?? yield.unit
        }
    }
}

/// The recipe's own optional "Makes" amount, under Servings (owner pick P02a): how much the whole
/// recipe makes, so another recipe can use "1 cup" of it.
struct RecipeMakesField: View {
    @Binding var quantity: Double?
    @Binding var unit: String

    /// Mass and volume units only: a count is what Servings already says.
    private static let units = RecipeUnit.allCases.filter { $0.dimension == .mass || $0.dimension == .volume }.map(\.rawValue)

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("Makes (optional)")
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                Text("How much the whole recipe makes, so other recipes can use it by the cup or gram.")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
                HStack(spacing: 10) {
                    TextField("Amount", value: $quantity, format: .number, prompt: .fieldPrompt(verbatim: "2"))
                        .keyboardType(.decimalPad)
                        .textContentType(.none)
                        .sheetTextInput()
                        .frame(maxWidth: 92)
                        .accessibilityIdentifier("recipeEditor.makesAmount")
                    FernletDropdown("Makes unit", selection: $unit, options: Self.units,
                                    showsLabel: false, fullWidth: true) { token in
                        Text(verbatim: RecipeUnit(rawValue: token)?.label ?? token)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "Used in Pasta and 2 more. They'll use the new version." on a recipe other recipes use (owner
/// pick P05a), shown while it is edited so the person sees it before saving.
struct RecipeUsedInNote: View {
    let users: [RecipeDefinition]

    var body: some View {
        if let first = users.first {
            FernletNotice(text: text(first: first.name)) {
                WorldSpriteView(sprite: WorldSprites.pen, scale: 2)
            }
            .accessibilityIdentifier("recipeEditor.usedIn")
        }
    }

    private func text(first: String) -> Text {
        let others = users.count - 1
        if others == 0 {
            return Text("Used in \(first). It will use the new version.")
        }
        return Text("Used in \(first) and \(others) more. They'll use the new version.")
    }
}

/// "From your recipes": every saved recipe this recipe may use, with a search field (owner pick P10a).
struct RecipeChoicesSheet: View {
    let choices: [RecipeDefinition]
    /// Binds the picked recipe; false when it cannot stand in as an ingredient, which keeps the sheet
    /// open and shows why (`gap`).
    let onPick: (RecipeDefinition) -> Bool
    /// Why a refused pick's recipe has no recipe food.
    let gap: (RecipeDefinition) -> RecipeFoodGap?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var refused: RecipeDefinition?

    private var shown: [RecipeDefinition] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return choices }
        let words = FoodItemSearch.normalized(trimmed).split(separator: " ").map(String.init)
        return choices.filter { recipe in
            let name = FoodItemSearch.normalized(recipe.name).split(separator: " ").map(String.init)
            return words.allSatisfy { word in name.contains { $0.hasPrefix(word) } }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 9) {
                        FernletIcon(.search, scale: 2)
                        TextField("Search your recipes", text: $query, prompt: .fieldPrompt("Search your recipes"))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .accessibilityIdentifier("recipeChoices.search")
                    }
                    .sheetTextInput()
                    if choices.isEmpty {
                        Text("No saved recipe can go in this one yet. A recipe can't use itself, a recipe that uses it, or a chain more than three recipes deep.")
                            .font(.fernlet(.bodySmall))
                            .foregroundStyle(Color.slate)
                            .fernletWrappingText()
                    }
                    ForEach(shown) { recipe in
                        RecipeChoiceRow(recipe: recipe) {
                            if onPick(recipe) { dismiss() } else { refused = recipe }
                        }
                    }
                }
                .padding(18)
            }
            .background(WorldPalette.paper.ignoresSafeArea())
            .fernletDraftGuard(isDirty: false, title: "From your recipes") { dismiss() }
            .modifier(RecipeFoodRefusalAlert(refused: $refused, gap: gap))
        }
    }
}

/// The alert a recipe pick shows when that recipe cannot stand in as an ingredient (release review
/// 2026-11-18, F1): the reason, from `RecipeFood.gap(in:foodItems:)`, where the pick used to do
/// nothing at all. The recipe's name is the person's own text, shown inside the localized sentence.
struct RecipeFoodRefusalAlert: ViewModifier {
    @Binding var refused: RecipeDefinition?
    let gap: (RecipeDefinition) -> RecipeFoodGap?

    func body(content: Content) -> some View {
        content.fernletPrompt(
            "This recipe can't be an ingredient yet",
            isPresented: Binding(get: { refused != nil }, set: { if !$0 { refused = nil } }),
            presenting: refused,
            tone: .problem
        ) { _ in
            FernletPromptButton("OK", role: .cancel) {}
        } message: { recipe in
            Self.message(name: recipe.name, gap: gap(recipe))
        }
    }

    /// The alert's sentence for `gap`.
    static func message(name: String, gap: RecipeFoodGap?) -> Text {
        switch gap {
        case .noIngredients:
            Text("“\(name)” has no ingredients to add up. Add its ingredients, then pick it again.")
        case .unresolvedLine(let foodName?):
            Text("In “\(name)”, the amount of \(FoodNames.shown(foodName)) can't be added up. Open that recipe, check the amount and unit, then pick it again.")
        case .unresolvedLine(nil):
            Text("One of the ingredients in “\(name)” is missing. Open that recipe, check its ingredients, then pick it again.")
        case nil:
            Text("Fernlet couldn't add up “\(name)”. Open that recipe, check its ingredients, then pick it again.")
        }
    }
}

/// The delete confirmation's body for a recipe other recipes use (owner pick P06a): who uses it, and
/// what they keep.
enum RecipeDeleteUsersText {
    static func message(users: [RecipeDefinition]) -> LocalizedStringKey {
        let first = users.first?.name ?? ""
        let others = users.count - 1
        if others <= 0 {
            return "\(first) uses this recipe. It keeps it as a fixed ingredient with today's nutrition, and this recipe's steps are copied into it. Meals you already logged stay in your diary. Fernlet can't undo this."
        }
        return "\(first) and \(others) more use this recipe. They keep it as a fixed ingredient with today's nutrition, and this recipe's steps are copied into them. Meals you already logged stay in your diary. Fernlet can't undo this."
    }
}

/// The recipe book's one-time note after this build turned recipe parts into recipes of their own
/// (owner pick P07a), with its Dismiss.
struct RecipePartsMigratedNote: View {
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            FernletNotice("Your recipe parts are now their own recipes. A dressing you made as a part is a recipe of its own, and the recipe that used it lists it as an ingredient, with its steps first.") {
                WorldSpriteView(sprite: WorldSprites.pen, scale: 2)
            }
            Button("Got it", action: onDismiss)
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("recipeBook.partsMigratedDismiss")
        }
        .accessibilityIdentifier("recipeBook.partsMigratedNote")
    }
}
