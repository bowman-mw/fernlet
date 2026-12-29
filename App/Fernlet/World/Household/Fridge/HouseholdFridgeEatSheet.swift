// HouseholdFridgeEatSheet.swift
// Fernlet
//
// Eat, on a tub of the household's fridge (step 4d): the tub, how much the person had (one serving to start), what that adds, the
// meal it goes in as and when (now), the recipe and its ingredients where the tub came with one, and Add to my day. Only this
// person sees the amount; the tub stays for everyone else. A tub that somebody says is gone meanwhile says so over the amount,
// and can still be added.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet.
struct HouseholdFridgeEatSheet: View {
    let household: HouseholdState
    /// The tub as it was when Eat was tapped.
    let tub: HouseholdFridgeTub
    /// Hears which meal was added, for the logged strip.
    var reporter = MealLogReporter.none
    /// The moment the sheet opened: when the meal goes in, and what its meal is.
    var now = Date()
    /// Runs once the meal is added: Log meal closes behind it.
    var onEaten: () -> Void = {}
    @State private var choice = ChosenAmount.oneServing
    @State private var meal: MealType?
    @State private var showsOther = false
    @State private var showsRecipe = false
    @State private var hasAddedIngredients = false
    /// Add is for one tap.
    @State private var isDone = false
    @Environment(\.dismiss) private var dismiss

    private var board: HouseholdFridgeBoard { household.fridge }
    /// The tub as it stands now; `nil` once it has gone.
    private var live: HouseholdFridgeTub? { board.tub(tub.key) }
    private var shown: HouseholdFridgeTub { live ?? tub }
    private var dish: HouseholdTableDish { shown.asDish }
    private var mealType: MealType { meal ?? HouseholdTableDraft.meal(at: now) }

    var body: some View {
        HouseholdJoinSheetBody {
            HouseholdFridgeTubHeader(tub: shown, board: board, now: now)
            if live == nil {
                HouseholdNoticeCard(sprite: TubArt.tub, title: Text(HouseholdFridgeCopy.isGone(tub.name)), detail: Text(HouseholdTableCopy.canStillAdd))
                    .accessibilityIdentifier("fridge.eat.gone")
            }
            amount
            FernletFramedSection {
                mealRow
                whenRow
            }
            if shown.showsRecipeLinks { links }
        } footer: {
            footer
        }
        .safeAreaInset(edge: .top, spacing: 0) { SheetCancelBar { dismiss() } }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("fridge.eat")
        .sheet(isPresented: $showsOther) { otherAmount.worldDesignLanguage() }
        .sheet(isPresented: $showsRecipe) { HouseholdFridgeRecipeSheet(tub: shown).worldDesignLanguage() }
        // The fridge closed under it: paused, left, the duress code.
        .onChange(of: board.isOn, initial: true) { _, isOn in if !isOn { dismiss() } }
    }

    // MARK: - How much

    @ViewBuilder private var amount: some View {
        Text("How much did you have?")
            .font(FernletFramedFont.bodyBold)
            .foregroundStyle(WorldPalette.bark)
            .fernletWrappingText()
            .accessibilityAddTraits(.isHeader)
        AmountRow(choice: $choice, subject: dish.amountSubject, spokenName: "How much did you have?") { showsOther = true }
        if let line = AmountText.context(choice, of: dish.amountSubject) {
            Text(verbatim: line)
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
        HouseholdTableMacroChips(macros: dish.macros(servings: choice.servings(of: dish.amountSubject)))
    }

    /// Other…: today's amount sheet.
    private var otherAmount: some View {
        HowMuchSheet(question: HowMuchQuestion(name: shown.name, subject: dish.amountSubject, macros: { [dish] in dish.macros(servings: $0) }, initial: choice),
                     saveLabel: "Done", onCancel: { showsOther = false }) { picked, _ in
            choice = picked.choice
            showsOther = false
        }
        .fernletSheet()
    }

    // MARK: - Meal and when

    private var mealRow: some View {
        Menu {
            // R2: the six meal types.
            ForEach(MealType.allCases) { type in
                Button { meal = type } label: { Text(verbatim: type.displayName) }
            }
        } label: {
            FernletRowLabel(title: Text("Meal"), value: Text(verbatim: mealType.displayName))
        }
        .menuStyle(.button)
        .buttonStyle(FernletRowButtonStyle(showsChevron: true))
        .accessibilityIdentifier("fridge.eat.meal")
    }

    private var whenRow: some View {
        FernletRowLabel(title: Text(HouseholdFridgeCopy.when), value: Text(HouseholdFridgeCopy.now(HouseholdTableWording.time(now))))
            .padding(.vertical, 13)
            .frame(minHeight: 44)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("fridge.eat.when")
    }

    // MARK: - Its recipe

    private var links: some View {
        VStack(alignment: .leading, spacing: 2) {
            link(HouseholdFridgeCopy.openRecipe, "openRecipe") { showsRecipe = true }
            link(HouseholdFridgeCopy.addIngredients, "addIngredients") {
                guard !hasAddedIngredients else { return }
                hasAddedIngredients = true
                household.fridgeActions.addIngredients(tub.key)
                FernletFeedback.system.play(.done)
            }
            .disabled(hasAddedIngredients)
        }
    }

    private func link(_ title: LocalizedStringResource, _ identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(WorldPalette.mossInk)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("fridge.eat." + identifier)
    }

    // MARK: - Adding it

    @ViewBuilder private var footer: some View {
        AdaptiveStack(spacing: 9, horizontalAlignment: .leading) {
            WorldPlaqueIcon(sprite: WorldSprites.lock, scale: 2).accessibilityHidden(true)
            Text(HouseholdFridgeCopy.onlyYou)
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("fridge.eat.onlyYou")
        HouseholdJoinWideButton(title: Text(HouseholdTableCopy.add), identifier: "fridge.eat.add", action: add)
    }

    private func add() {
        guard !isDone, choice.isLoggable(for: dish.amountSubject) else { return }
        isDone = true
        let helping = HouseholdTableHelping(key: tub.key, amount: LoggedAmount(choice, of: dish.amountSubject), meal: mealType, time: now)
        let actions = household.fridgeActions
        dismiss()
        actions.eat(helping, reporter)
        onEaten()
    }
}

/// A tub at the top of a sheet or of its page: its picture, its name, its age, who cooked it, and its tags.
struct HouseholdFridgeTubHeader: View {
    let tub: HouseholdFridgeTub
    let board: HouseholdFridgeBoard
    let now: Date

    var body: some View {
        let days = HouseholdFridgeWording.age(tub.cookedAt, now: now)
        FernletCard {
            AdaptiveStack(spacing: 12, horizontalAlignment: .leading, verticalAlignment: .top) {
                HouseholdTubPicture(kind: TubArt.kind(of: tub.content), lid: board.lid(of: tub), size: 72, scale: 2.6)
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: tub.name)
                        .font(RecipeType.display(25))
                        .foregroundStyle(WorldPalette.bark)
                        .fernletWrappingText()
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("fridge.header.name")
                    Text(HouseholdFridgeWording.age(words: days))
                        .font(FernletFramedFont.keyValueBold)
                        .foregroundStyle(days >= HouseholdFridgeBoard.lastDay ? Color.terracottaInk : WorldPalette.dim)
                        .fernletWrappingText()
                    HouseholdRecipeChip(face: tub.cook.look, isMe: tub.cook.isMe, text: Text(HouseholdFridgeWording.cookedBy(tub)))
                    let tags = HouseholdFridgeWording.tags(tub)
                    // R2: two tags at most.
                    ForEach(Array(tags.enumerated()), id: \.offset) { _, tag in HouseholdTableTag(text: Text(tag)) }
                }
                .padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// A tub's recipe, to read: what is in it, and how it is made. Done closes it.
struct HouseholdFridgeRecipeSheet: View {
    let tub: HouseholdFridgeTub
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let dish = tub.asDish
        let lines = HouseholdTableDishLines.ingredients(of: dish), steps = HouseholdTableDishLines.steps(of: dish)
        VStack(spacing: 0) {
            SheetHeader(title: Text(verbatim: tub.name), onDone: { dismiss() }) { EmptyView() }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
            }
        }
        .fernletSheet()
        .accessibilityIdentifier("fridge.recipe")
    }
}
