// HouseholdTablePage.swift
// Fernlet
//
// The table, in a household (step 3b): everyone who lives here around it, and every dish that was put on it within 2 days, with
// who cooked it and when. Its cook takes a dish off; anyone says it's all eaten; either can be undone on the strip. A dish that
// was finished before this person said what they had of it waits under All eaten until they do.
//
// The page is there only while there is a table: paused, left, or after the duress code, it closes.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// What the table's page and a dish's page can have open over them.
nonisolated enum HouseholdTableOpening: Equatable, Sendable {
    /// The sheet for how much of these dishes.
    case amounts([HouseholdDishKey])
    /// The question before a dish is reported.
    case report
}

/// The table's page.
///
/// **Equatable, and whoever pushes it applies `.equatable()`:** the stack rebuilds a pushed page from its destination closure on
/// each of its updates, with new closures; this one has a destination of its own, and would loop (see `HouseholdGroceryPage`).
struct HouseholdTablePage: View, Equatable {
    var store: FernletStore
    /// Hears which meals were added, for the logged strip.
    var reporter = MealLogReporter.none
    /// Opens the recipe book where the page stands on Food; without it the book opens over the page.
    var openRecipeBook: (() -> Void)?
    /// What opens with the page, and the dish whose page does, in a DEBUG test scene; and the moment it plays at.
    var opening: HouseholdTableOpening?
    var openingDish: HouseholdDishKey?
    var fixedNow: Date?

    /// Equal on what it draws; the closures are the host's and do not count.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.store === rhs.store && lhs.opening == rhs.opening && lhs.openingDish == rhs.openingDish && lhs.fixedNow == rhs.fixedNow
    }

    /// The dish whose page is open, and that dish as it was when it was tapped.
    @State private var dishKey: HouseholdDishKey?
    @State private var tapped: HouseholdTableDish?
    @State private var amounts: HouseholdTableAmountsAsk?
    @State private var showsBook = false
    @State private var hasOpened = false
    /// One pot makes one tub: somebody else put a dish away first (step 4d). And the fridge's page, open from there.
    @State private var alreadyIn: HouseholdFridgeAlreadyIn?
    @State private var showsFridge = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.fernletToastPresenter) private var toasts

    private var household: HouseholdState { store.household }
    private var board: HouseholdTableBoard { store.household.table }

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            let now = fixedNow ?? timeline.date
            HouseholdPageColumn {
                HouseholdTableScene(people: board.people, dishes: board.table.dishes.map { HouseholdTableWording.icon($0) })
                if let notice = board.notice {
                    HouseholdTableNoticeCard(notice: notice, device: board.device) {
                        Task { if await !household.tableActions.turnOnCatchUp() { FernletFeedback.system.play(.failed) } }
                    }
                }
                if let alreadyIn {
                    HouseholdFridgeAlreadyInCard(notice: alreadyIn) { (self.alreadyIn, showsFridge) = (nil, true) }
                }
                if board.table.dishes.isEmpty, board.table.cleared.isEmpty { nothing } else { dishes(now) }
            }
        }
        .fernletPushedPage(HouseholdTableCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $dishKey) { key in
            if let dish = board.table.dish(key) ?? tapped {
                HouseholdTableDishPage(store: store, dish: dish, reporter: reporter, opening: openingDish == nil ? nil : opening, fixedNow: fixedNow).equatable()
            }
        }
        .sheet(item: $amounts) { ask in
            HouseholdTableAmountsSheet(household: household, dishes: ask.dishes, reporter: reporter, now: fixedNow ?? Date()).worldDesignLanguage()
        }
        .navigationDestination(isPresented: $showsFridge) { HouseholdFridgePage(store: store, reporter: reporter, fixedNow: fixedNow).equatable() }
        .modifier(HouseholdTableBookSheets(store: store, isPresented: $showsBook, reporter: reporter))
        .onAppear(perform: opened)
        .onChange(of: board.isOn, initial: true) { _, isOn in if !isOn { leave() } }
        .accessibilityIdentifier("table.page")
    }

    private func opened() {
        household.tableActions.pageOpened()
        guard !hasOpened else { return }
        hasOpened = true
        if let openingDish {
            open(board.table.dish(openingDish))
        } else if case .amounts(let keys) = opening {
            amounts = HouseholdTableAmountsAsk(dishes: keys.compactMap { board.table.dish($0) })
        }
    }

    /// Opens a dish's page.
    private func open(_ dish: HouseholdTableDish?) {
        (tapped, dishKey) = (dish, dish?.key)
    }

    private func leave() {
        amounts = nil
        showsBook = false
        dismiss()
    }

    // MARK: - The dishes

    @ViewBuilder private func dishes(_ now: Date) -> some View {
        // R2: bounded by the dishes a household puts on within 2 days.
        ForEach(board.table.dishes) { card($0, now) }
        if household.fridge.isOn, !board.table.dishes.isEmpty {
            HouseholdNote(text: Text(HouseholdFridgeCopy.putAwayNote)).accessibilityIdentifier("table.putAwayNote")
        }
        if board.table.cleared.isEmpty {
            HouseholdNote(text: Text(HouseholdTableCopy.rule)).accessibilityIdentifier("table.rule")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(Text(HouseholdTableCopy.allEaten))
                ForEach(board.table.cleared) { card($0, now, isCleared: true) }
            }
            HouseholdNote(text: Text(HouseholdTableCopy.untilYouSay)).accessibilityIdentifier("table.untilYouSay")
        }
    }

    private func card(_ dish: HouseholdTableDish, _ now: Date, isCleared: Bool = false) -> some View {
        HouseholdTableDishCard(dish: dish, board: board, now: now, isCleared: isCleared, handlers: handlers) { open(dish) }
    }

    private var handlers: HouseholdTableDishHandlers {
        HouseholdTableDishHandlers.over(household, toasts: toasts, alreadyIn: { alreadyIn = $0 }) { amounts = HouseholdTableAmountsAsk(dishes: [$0]) }
    }

    // MARK: - Nothing on it

    private var nothing: some View {
        VStack(spacing: 10) {
            HouseholdHeading(text: Text(HouseholdTableCopy.nothing))
            Text(board.sharing == .mostMeals ? HouseholdTableCopy.nothingMostMeals : HouseholdTableCopy.nothingBasics)
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.bark)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
                .accessibilityIdentifier("table.nothing")
            if board.sharing == .mostMeals {
                Button { if let openRecipeBook { openRecipeBook() } else { showsBook = true } } label: {
                    HStack(spacing: 8) {
                        WorldSpriteView(sprite: WorldSprites.diary, scale: 2)
                        Text(HouseholdTableCopy.openRecipeBook).fernletWrappingText().multilineTextAlignment(.center)
                    }
                }
                .buttonStyle(ActionPillButtonStyle(.secondary))
                .accessibilityIdentifier("table.openRecipeBook")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 6)
    }
}

/// The dishes a sheet for amounts opens with.
struct HouseholdTableAmountsAsk: Identifiable {
    let id = UUID()
    let dishes: [HouseholdTableDish]
}

extension HouseholdTableDishHandlers {
    /// The buttons over the household's actions: what they did is said on the strip, with Undo. `then` runs once a dish has
    /// left the table.
    @MainActor
    static func over(_ household: HouseholdState, toasts: FernletToastPresenter?, then: @escaping () -> Void = {},
                     alreadyIn: @escaping (HouseholdFridgeAlreadyIn) -> Void = { _ in },
                     have: @escaping (HouseholdTableDish) -> Void) -> HouseholdTableDishHandlers {
        func clear(_ dish: HouseholdTableDish, _ words: LocalizedStringResource, _ act: @escaping @MainActor (HouseholdDishKey) async -> Bool) {
            Task { @MainActor in
                guard await act(dish.key) else {
                    FernletFeedback.system.play(.failed)
                    return
                }
                toasts?.show(household.tableStrip(words, dish: dish))
                then()
            }
        }
        return HouseholdTableDishHandlers(
            have: have,
            takeOff: { clear($0, HouseholdTableCopy.takenOff, household.tableActions.takeOff) },
            allEaten: { clear($0, HouseholdTableCopy.allEaten, household.tableActions.allEaten) },
            keepBoth: { household.tableActions.keepBoth($0.key) },
            removeMeal: { household.tableActions.removeMeal($0) },
            putAway: household.fridge.isOn ? { household.putAway($0, toasts: toasts, alreadyIn: alreadyIn) } : nil)
    }
}

/// The recipe book over the table's page where that stands on the household page. A recipe opened for editing in it comes up
/// once the book has gone, as it does from Home.
private struct HouseholdTableBookSheets: ViewModifier {
    let store: FernletStore
    @Binding var isPresented: Bool
    let reporter: MealLogReporter
    @State private var picked: RecipeDefinition?
    @State private var pickedSaved: RecipeDefinition?
    @State private var editing: RecipeDefinition?
    @State private var editingSaved: RecipeDefinition?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: edit) {
                RecipeBookSheet(store: store, editingRecipe: $picked, editingSavedRecipe: $pickedSaved, onMealsLogged: reporter).worldDesignLanguage()
            }
            .sheet(item: $editing) { recipe in RecipeSheet(store: store, recipe: recipe).worldDesignLanguage() }
            .sheet(item: $editingSaved) { recipe in SavedRecipeNotesSheet(store: store, recipe: recipe).worldDesignLanguage() }
    }

    private func edit() {
        (editing, editingSaved) = (picked, pickedSaved)
        (picked, pickedSaved) = (nil, nil)
    }
}
