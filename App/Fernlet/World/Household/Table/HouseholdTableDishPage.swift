// HouseholdTableDishPage.swift
// Fernlet
//
// One dish of the shared table (step 3b): what it is, when it was cooked and by whom, and the recipe it came with, to read or
// to cook from. The recipe is here while the dish is, and there is no button to copy it: the cook can share the recipe itself.
// A dish somebody else cooked can be reported, which also blocks its cook. Once the dish has left, the page closes.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import FoodCatalog
import SwiftUI

/// A dish's page. **Equatable, and whoever pushes it applies `.equatable()`** (see `HouseholdTablePage`).
struct HouseholdTableDishPage: View, Equatable {
    var store: FernletStore
    /// The dish as it was when it was tapped: what the page draws while it slides away after the dish has gone.
    let dish: HouseholdTableDish
    /// Hears which meals were added, for the logged strip.
    var reporter = MealLogReporter.none
    /// What opens with the page in a DEBUG test scene, and the moment it plays at.
    var opening: HouseholdTableOpening?
    var fixedNow: Date?

    /// Equal on which dish it is; the closures are the host's, and how the dish stands is read from the board.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.store === rhs.store && lhs.dish.key == rhs.dish.key && lhs.opening == rhs.opening && lhs.fixedNow == rhs.fixedNow
    }

    @State private var amounts: HouseholdTableAmountsAsk?
    @State private var asksToReport = false
    @State private var hasOpened = false
    /// One pot makes one tub: somebody else put the dish away first (step 4d).
    @State private var alreadyIn: HouseholdFridgeAlreadyIn?
    @State private var showsFridge = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fernletToastPresenter) private var toasts

    private var household: HouseholdState { store.household }
    private var board: HouseholdTableBoard { store.household.table }
    /// The dish as it stands now; `nil` once it has left.
    private var live: HouseholdTableDish? { board.isOn ? board.table.dish(dish.key) : nil }

    var body: some View {
        let shown = live ?? dish
        HouseholdPageColumn {
            header(shown)
            if let alreadyIn {
                HouseholdFridgeAlreadyInCard(notice: alreadyIn) { (self.alreadyIn, showsFridge) = (nil, true) }
            }
            ingredients(shown)
            steps(shown)
            HouseholdTableDishButtons(dish: shown, isCleared: board.table.cleared.contains { $0.key == dish.key }, isOnPage: true, handlers: handlers)
            HouseholdNote(text: Text(HouseholdTableCopy.recipeIsHere))
            if !shown.isMine { reportLink }
        }
        .fernletPushedPage(HouseholdTableCopy.dish)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $amounts) { ask in
            HouseholdTableAmountsSheet(household: household, dishes: ask.dishes, reporter: reporter, now: fixedNow ?? Date()).worldDesignLanguage()
        }
        .fernletPrompt(Text(HouseholdTableCopy.reportTitle), isPresented: $asksToReport, tone: .serious) {
            FernletPromptButton("Report", role: .destructive, identifier: "table.report.go") { report(shown) }
            FernletPromptButton("Cancel", role: .cancel) { asksToReport = false }
        } message: {
            Text(HouseholdTableCopy.reportLine(HouseholdTableWording.cook(shown, in: board), household: board.household))
        }
        .navigationDestination(isPresented: $showsFridge) { HouseholdFridgePage(store: store, reporter: reporter, fixedNow: fixedNow).equatable() }
        .onAppear(perform: opened)
        .onChange(of: live == nil, initial: true) { _, hasLeft in if hasLeft { leave() } }
        .accessibilityIdentifier("table.dishPage")
    }

    private func opened() {
        guard !hasOpened else { return }
        hasOpened = true
        switch opening {
        case .report: asksToReport = true
        case .amounts: amounts = HouseholdTableAmountsAsk(dishes: [dish])
        case nil: break
        }
    }

    private func leave() {
        amounts = nil
        asksToReport = false
        dismiss()
    }

    private var handlers: HouseholdTableDishHandlers {
        .over(household, toasts: toasts, alreadyIn: { alreadyIn = $0 }) { amounts = HouseholdTableAmountsAsk(dishes: [$0]) }
    }

    // MARK: - What it is

    private func header(_ dish: HouseholdTableDish) -> some View {
        FernletCard {
            AdaptiveStack(spacing: 12, horizontalAlignment: .leading, verticalAlignment: .top) {
                HouseholdTableDishPicture(icon: HouseholdTableWording.icon(dish), size: 110, scale: 6)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: dish.name)
                        .font(RecipeType.display(25))
                        .foregroundStyle(WorldPalette.bark)
                        .fernletWrappingText()
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("table.dishPage.name")
                    Text(verbatim: HouseholdTableWording.cooked(dish.cookedAt, now: fixedNow ?? Date()))
                        .font(FernletFramedFont.keyValueBold)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                    HouseholdRecipeChip(face: board.cook(dish)?.look, isMe: board.cook(dish)?.isMe == true, text: Text(HouseholdTableWording.cookedBy(dish, in: board)))
                }
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Its recipe

    @ViewBuilder private func ingredients(_ dish: HouseholdTableDish) -> some View {
        let lines = HouseholdTableDishLines.ingredients(of: dish)
        if !lines.isEmpty {
            FernletCard {
                VStack(alignment: .leading, spacing: 6) {
                    SectionLabel("Ingredients")
                    // R2: bounded by a dish's own lines.
                    ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                        RecipeIngredientRow(name: line.name, amount: line.amount, artName: line.artName, showsRule: index > 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private func steps(_ dish: HouseholdTableDish) -> some View {
        let steps = HouseholdTableDishLines.steps(of: dish)
        if !steps.isEmpty {
            FernletCard {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel("Steps")
                    // R2: bounded by a dish's own steps.
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in RecipeStepRow(number: index + 1, step: step) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Reporting

    private var reportLink: some View {
        Button { asksToReport = true } label: {
            Text(HouseholdTableCopy.report)
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(Color.terracottaInk)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("table.dishPage.report")
    }

    /// The dish stops showing once it is reported, and the page with it.
    private func report(_ dish: HouseholdTableDish) {
        asksToReport = false
        let actions = household.tableActions
        Task { @MainActor in
            if await !actions.report(dish.key) { FernletFeedback.system.play(.failed) }
        }
    }
}

/// A dish's recipe as its page lists it: the amounts for what was cooked, the steps with those of the recipes inside it first.
enum HouseholdTableDishLines {
    /// One thing in it.
    struct Line: Equatable {
        let name: String
        let amount: String
        /// The name its icon is chosen from; `nil` while the food didn't come along.
        var artName: String?
    }

    /// What is in it: a web recipe's lines as its page wrote them, otherwise the foods that came with the dish, for the
    /// servings that were cooked.
    static func ingredients(of dish: HouseholdTableDish) -> [Line] {
        let recipe = dish.content.recipe
        if let page = recipe.webImport, !page.ingredientLines.isEmpty { return page.ingredientLines.map { Line(name: $0, amount: "") } }
        let isScaled = RecipeScaling.isScalable(recipe) && dish.yield != nil && dish.yield != recipe.servings
        let cooked = isScaled ? RecipeScaling.scaledIngredients(recipe, forYield: dish.yield ?? recipe.servings) : recipe.ingredients
        // R2: bounded by a recipe's lines.
        return cooked.map { line in
            let food = dish.content.food(line.foodItemId)
            return Line(name: RecipeIngredientLine.displayName(food.map { FoodNames.shown($0) }), amount: amount(line), artName: food?.name)
        }
    }

    /// "2 tbsp", and for whole things the number alone: "3" garlic.
    private static func amount(_ line: RecipeIngredient) -> String {
        guard line.householdMeasure == nil, RecipeUnit.normalized(line.unit) == .each else { return line.amountText }
        return AmountNumber.display(line.quantity)
    }

    /// How it is made: the steps of the recipes it uses, then its own.
    static func steps(of dish: HouseholdTableDish) -> [RecipeStep] {
        let all = dish.content.blocks + [dish.content.recipe]
        return dish.content.recipe.cookingSteps(graph: RecipeNestingGraph(recipes: all), recipesByID: Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
            .map(\.step)
    }
}
