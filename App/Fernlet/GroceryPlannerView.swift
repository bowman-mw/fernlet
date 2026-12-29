//
//  GroceryPlannerView.swift
//  Fernlet
//
//  F3 — grocery list (decision §11.3). Two user-initiated planning surfaces, both inside the
//  Food/recipe area (§582's anti-dashboard rule constrains ambient nudges, not a planner the user
//  opens deliberately):
//
//  - Phase A `ShoppingListBuilderView`: multi-select recipes → aggregate → share. No persistence.
//  - Phase B `WeeklyMealPlannerView`: assign recipes to the week's days (persisted on
//    `FernletDay.plannedRecipeIDs`), then "Create shopping list" runs the week through Phase A.
//
//  Delivery is `ShareLink` with plain text — Notes receives it as a new note; there is no public API
//  to write Notes directly (§11.3), so the share sheet IS the mechanism.
//

import FernletLook
import SwiftUI
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletUI

// MARK: - Phase A — select, aggregate, share

/// The Phase A shopping-list builder: multi-select recipes (with an optional "cook for N" yield per
/// scalable recipe), preview the aggregated list, and share it as plain text.
///
/// Reached from the recipe book and from ``WeeklyMealPlannerView``'s "Create shopping list" (which
/// pre-seeds `initialSelection` with the week's plan, once). Aggregation runs through
/// `FernletStore.groceryListText(for:)` — the pure `GroceryAggregation` engine — and delivery is a
/// `ShareLink` (the share sheet IS the push-to-Notes mechanism). Nothing here persists: the selection
/// and yields are view state, and the list is one-shot text.
struct ShoppingListBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    var store: FernletStore
    /// Recipe ids to pre-select — the week's plan when launched from the planner (Phase B), empty for
    /// a one-off list. Dangling ids simply don't match a recipe and are ignored.
    var initialSelection: [UUID] = []
    /// How many planned dinners the list leaves out because their recipe is a household's and not on this device (step 2d):
    /// the page and the shared text say so.
    var missingDinners = 0

    @State private var selectedIDs: Set<UUID> = []
    @State private var yieldByID: [UUID: Int] = [:]
    @State private var searchText = ""
    /// Seed `selectedIDs` from `initialSelection` exactly once. Keying the seed off `selectedIDs.isEmpty`
    /// re-seeds on every `onAppear` — so deselecting everything, pushing a detail, and popping back would
    /// resurrect the whole week's plan. A one-shot flag makes an empty selection a stable user choice.
    @State private var didSeed = false
    /// Which iPhone Duo screen this is, and the open recipe book this page is in there.
    @Environment(\.duoLayout) private var duo
    @Environment(\.duoBook) private var duoBook

    /// Both recipe stores unioned, exactly as the recipe-book UI does (manual/peer + web-import).
    private var allRecipes: [RecipeDefinition] {
        store.recipesToPlan
    }

    private var filteredRecipes: [RecipeDefinition] {
        guard !searchText.isEmpty else { return allRecipes }
        return allRecipes.filter { $0.name.localizedCaseInsensitiveContains(searchText) }
    }

    private var selections: [FernletStore.GrocerySelection] {
        allRecipes
            .filter { selectedIDs.contains($0.id) }
            .map { FernletStore.GrocerySelection(recipe: $0, yieldOverride: yieldByID[$0.id], foods: store.household.recipes.foods(of: $0.id)) }
    }

    /// The line that says what is left out, when anything is.
    private var missingLine: String? {
        missingDinners > 0 ? AddressedCopy.plain(HouseholdRecipeCopy.dinnersNotCounted(missingDinners, device: store.household.model.thisWord)) : nil
    }

    private var listText: String {
        [store.groceryListText(for: selections), missingLine].compactMap { $0 }.joined(separator: "\n\n")
    }

    /// World build (`b2-shopping`, approved 2026-10-23): pushed under the wooden plate, the line, the
    /// search field, the recipes with framed checkboxes, then the preview and Share once any is picked.
    var body: some View {
        page
        .fernletPageBackground()
        .modifier(DuoToolTitle(title: "Shopping list"))
        .navigationBarTitleDisplayMode(.inline)
        // Always pushed (the recipe book or the planner), so the page declares its own keyboard
        // "Done": one declared outside the stack never reaches a page inside it.
        .keyboardDoneToolbar()
        .onAppear {
            if !didSeed {
                didSeed = true
                selectedIDs = Set(initialSelection)
            }
        }
    }

    /// One column, or on the open iPhone Duo the picking left and the list right (`duo-book-shopping`).
    @ViewBuilder private var page: some View {
        if let foldX = duo.foldX, duoBook != nil {
            DuoBookSpread(tab: .list, foldX: foldX) {
                DuoBookHeading(DuoCopy.pickRecipes)
                picking
            } right: {
                DuoBookHeading(DuoCopy.yourList)
                if !selections.isEmpty {
                    Text(DuoCopy.fromRecipes(selections.count))
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                }
                selectionFooter
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    picking
                    if !allRecipes.isEmpty { selectionFooter }
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
        }
    }

    /// The line, the search and the recipes with their boxes.
    @ViewBuilder private var picking: some View {
        // A pushed page: the plate carries the title.
        Text("Pick recipes, then share the combined list to Notes.")
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("screen.shoppingList")

        if let missingLine { HouseholdNote(text: Text(verbatim: missingLine)).accessibilityIdentifier("shoppingList.missing") }

        if allRecipes.isEmpty {
            EmptyState(text: "No recipes yet. Create one in the recipe book first.")
                .frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 9) {
                FernletIcon(.search, scale: 2)
                TextField("Search recipes", text: $searchText, prompt: .fieldPrompt("Search recipes"))
            }
            .sheetTextInput()

            FernletCard {
                VStack(spacing: 0) {
                    ForEach(Array(filteredRecipes.enumerated()), id: \.element.id) { index, recipe in
                        if index > 0 { FernletDottedRule() }
                        recipeSelectRow(recipe)
                    }
                }
            }
        }
    }

    /// The preview and Share once a recipe is picked; the hint before.
    @ViewBuilder private var selectionFooter: some View {
        if !selections.isEmpty {
            listPreview
            ShareLink(item: listText) {
                HStack(spacing: 8) {
                    WorldSpriteView(sprite: WorldSprites.share, scale: 2, tint: WorldPalette.onAccent)
                    Text("Share shopping list")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .accessibilityIdentifier("shoppingList.share")
        } else {
            Text("Select recipes to build a list.")
                .font(FernletFramedFont.body)
                .foregroundStyle(WorldPalette.dim)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private func recipeSelectRow(_ recipe: RecipeDefinition) -> some View {
        let isSelected = selectedIDs.contains(recipe.id)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                toggle(recipe)
            } label: {
                HStack(spacing: 14) {
                    ShoppingCheckbox(isOn: isSelected)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recipe.name)
                            .font(FernletFramedFont.rowTitle)
                            .foregroundStyle(WorldPalette.bark)
                        Group {
                            if recipe.isWebImport {
                                Text("Imported \u{00B7} free-text ingredients")
                            } else {
                                // Grammar agreement, never an English "s" picked by count.
                                Text("^[\(recipe.servings) serving](inflect: true)")
                            }
                        }
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(WorldPalette.dim)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 54)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // T1-5: a hand-rolled checkbox row — the box's fill is otherwise invisible to VoiceOver
            // and Differentiate Without Color.
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if isSelected, RecipeScaling.isScalable(recipe) {
                let current = yieldByID[recipe.id] ?? recipe.servings
                FernletStepper("Cook for \(current)", value: Binding(
                    get: { yieldByID[recipe.id] ?? recipe.servings },
                    set: { yieldByID[recipe.id] = RecipeScaling.clampedYield($0) }
                ), in: RecipeScaling.yieldRange, step: 1)
                .titled(Text("Cook for \(current)").font(FernletFramedFont.rowDetailBold).foregroundStyle(WorldPalette.bark))
                .padding(.leading, 38)
                .padding(.bottom, 6)
            }
        }
    }

    private var listPreview: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Preview")
            FernletCard {
                Text(listText)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
        }
    }

    private func toggle(_ recipe: RecipeDefinition) {
        if selectedIDs.contains(recipe.id) {
            selectedIDs.remove(recipe.id)
            yieldByID[recipe.id] = nil
        } else {
            selectedIDs.insert(recipe.id)
        }
    }
}

// MARK: - Phase B — weekly meal planner

/// The Phase B weekly meal planner: assign recipes (with a meal slot) to each day of a browsable
/// week, then run the week's de-duplicated plan through ``ShoppingListBuilderView``.
///
/// The plan is the only persisted state in the grocery feature — typed
/// `FernletDay.plannedMeals` entries (recipe id + meal slot) written in parallel with the legacy
/// `plannedRecipeIDs` via `FernletStore.planRecipe(_:mealType:date:)`/`unplanRecipe`, read merged
/// through `FernletDay.plannedMealEntries`. Past/future day rows aren't the observed `store.day`,
/// so the view keeps its own `plannedByDay` copy and reloads it after every mutation and week
/// switch. Dangling ids (recipes since deleted) are dropped silently.
///
/// 2026-08-21 (FOOD-35 / XCUT-21): today's card carries the moss outline, a "N planned" count and
/// per-recipe Log pills that log against the planned meal slot; other days keep remove only, now
/// in the destructive tint. A Log confirms through the meal-logged toast with Undo (2026-10-20,
/// B1), which replaced a quiet inline line that offered no Undo and was never spoken. The planner
/// is pushed from the recipe book: in the Food tab the toast shows over it, and in the book
/// presented from Home the book closes on a log, as it does for every other log made in it.
struct WeeklyMealPlannerView: View {
    var store: FernletStore
    /// The recipe book's toast route (``MealLogReporter``): the Log pill reports what it logged.
    var onMealsLogged: MealLogReporter = .none

    /// A day key wrapped for `.sheet(item:)` identity — avoids a broad retroactive `String: Identifiable`.
    ///
    /// Setting one presents the ``RecipePickerSheet`` for that day; the key doubles as the plan date.
    private struct DayPick: Identifiable { let id: String }

    @State private var weekOffset = 0
    @State private var plannedByDay: [String: [PlannedMealEntry]] = [:]
    /// The planned dinners this device has no recipe for, by day, kept with ``plannedByDay`` (household step 2d).
    @State private var elsewhereByDay: [String: [PlannedDinner]] = [:]
    @State private var pickingForDay: DayPick?
    /// What is being picked for that day. Held here, so an iPhone Duo folding keeps it between the book page and the sheet.
    @State private var picker = RecipePickerDraft()
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Which iPhone Duo screen this is, and the open recipe book this page is in there.
    @Environment(\.duoLayout) private var duo
    @Environment(\.duoBook) private var duoBook

    private let calendar = Calendar.current

    private var weekDayKeys: [String] {
        let base = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: calendar.startOfDay(for: Date())) ?? Date()
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: base) else { return [] }
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: interval.start).map(FernletDate.dayKey(for:))
        }
    }

    private var recipeByID: [UUID: RecipeDefinition] {
        Dictionary(store.recipesToPlan.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private var plannedIDsThisWeek: [UUID] {
        // Union across the visible week, de-duplicated (a recipe planned twice is bought once).
        var seen = Set<UUID>()
        return weekDayKeys.flatMap { plannedByDay[$0] ?? [] }.map(\.recipeID).filter { seen.insert($0).inserted }
    }

    /// Today's plan key — the ONE day whose card gets the moss outline and Log pills.
    private var todayKey: String { FernletDate.dayKey(for: Date()) }

    var body: some View {
        page
        .fernletPageBackground()
        .modifier(DuoToolTitle(title: "Meal planner"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(item: Binding(get: { isSpread ? nil : pickingForDay }, set: { if !isSpread { pickingForDay = $0 } }),
               onDismiss: { if !isSpread { picker = RecipePickerDraft() } }) { pick in
            RecipePickerSheet(store: store, draft: $picker) { recipeID, mealType in
                plan(recipeID, mealType, on: pick.id)
            }
            .fernletSheet()
        }
    }

    /// Whether the week and the picker stand on two pages: the recipe book on the open iPhone Duo.
    private var isSpread: Bool { duo.foldX != nil && duoBook != nil }

    private func plan(_ recipeID: UUID, _ mealType: MealType, on day: String) {
        store.planRecipe(recipeID, mealType: mealType, date: day)
        reload()
    }

    /// One column, or on the open iPhone Duo the week left and the picker for a day right (`duo-book-planner`).
    @ViewBuilder private var page: some View {
        if let foldX = duo.foldX, isSpread {
            let day = pickingForDay?.id ?? todayKey
            DuoBookSpread(tab: .planner, foldX: foldX) {
                week
            } right: {
                Text("Add to \(spokenWeekday(day))")
                    .font(RecipeType.cardTitle)
                    .foregroundStyle(WorldPalette.bark)
                    .accessibilityAddTraits(.isHeader)
                RecipePickerSteps(store: store, draft: $picker) { recipeID, mealType in
                    plan(recipeID, mealType, on: day)
                    picker.pending = nil
                }
                listButton
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    week
                    listButton
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 28)
            }
        }
    }

    /// The line, the week's arrows and its days.
    @ViewBuilder private var week: some View {
        // Pushed page: the plate carries the title, so the body keeps only the line that says
        // what this screen is for.
        Text("Assign recipes to your week, then build one shopping list.")
            .font(FernletFramedFont.body)
            .foregroundStyle(WorldPalette.dim)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("screen.mealPlanner")

        weekSwitcher

        ForEach(weekDayKeys, id: \.self) { key in
            dayCard(key)
        }
    }

    @ViewBuilder private var listButton: some View {
        if store.household.groceries.isOn { addToGroceries } else { createList }
    }

    /// Create shopping list: the week's plan, as one text to share.
    private var createList: some View {
        NavigationLink {
            ShoppingListBuilderView(store: store, initialSelection: plannedIDsThisWeek, missingDinners: missingDinners)
                .environment(\.duoBook, duoBook)
                // Pushed over the planner, so its title is its own.
                .environment(\.duoIsToolPage, false)
        } label: {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.box, scale: 2, tint: WorldPalette.onAccent)
                Text("Create shopping list")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .disabled(plannedIDsThisWeek.isEmpty)
        .accessibilityIdentifier("mealPlanner.createList")
    }

    /// The same place in a household (step 3c): the shared list, with Which dinners? over it, for the week that shows here.
    private var addToGroceries: some View {
        // Taken as the page is drawn: by the time of the tap the days on it may be last week's.
        let shown = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: calendar.startOfDay(for: Date()))
        return NavigationLink {
            HouseholdGroceryPage(store: store, startsPicking: true, plannerWeek: shown).equatable()
        } label: {
            Text(HouseholdGroceryCopy.addToGroceries).frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .accessibilityIdentifier("mealPlanner.addToGroceries")
    }

    /// "‹ This week ›" (`b2-planner`): pixel arrows either side of the week's name in Fraunces.
    private var weekSwitcher: some View {
        HStack {
            Button { weekOffset -= 1; reload() } label: {
                FernletIcon(.back, scale: 2).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fernletIconButton("Previous week")
            Spacer()
            weekLabel
                .font(RecipeType.cardTitle)
                .foregroundStyle(WorldPalette.bark)
            Spacer()
            Button { weekOffset += 1; reload() } label: {
                FernletIcon(.chevron, scale: 2).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fernletIconButton("Next week")
        }
    }

    /// The switcher's heading. `Text`, not `String`: as a `String` it was drawn verbatim and never
    /// reached the catalog, and the counts agree by grammar rather than by an English plural.
    private var weekLabel: Text {
        if weekOffset == 0 { return Text("This week") }
        if weekOffset == 1 { return Text("Next week") }
        if weekOffset == -1 { return Text("Last week") }
        return weekOffset > 0
            ? Text("In ^[\(weekOffset) week](inflect: true)")
            : Text("^[\(-weekOffset) week](inflect: true) ago")
    }

    @ViewBuilder
    private func dayCard(_ key: String) -> some View {
        let entries = plannedByDay[key] ?? []
        let elsewhere = elsewhereByDay[key] ?? []
        let isToday = key == todayKey
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                dayCardHeader(key, plannedCount: entries.count, isToday: isToday)
                if entries.isEmpty {
                    Text("Nothing planned.")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                } else {
                    ForEach(entries) { entry in
                        // A dangling id (recipe since deleted) resolves to nothing and is dropped silently.
                        if let recipe = recipeByID[entry.recipeID] {
                            FernletDottedRule()
                            plannedEntryRow(entry, recipe: recipe, dayKey: key, isToday: isToday)
                        } else if let dinner = elsewhere.first(where: { $0.id == entry.recipeID }) {
                            // A household's recipe this device has not (step 2d): one plain row, with its name.
                            FernletDottedRule()
                            elsewhereRow(dinner, dayKey: key)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Today's card is the one with the moss outline, so it is findable at a glance (FOOD-35,
        // b2-planner draft 2: a 3-pt moss ring outside the frame).
        .overlay(
            RoundedRectangle(cornerRadius: FernletFramedLook.cardRadius + 3, style: .continuous)
                .strokeBorder(isToday ? WorldPalette.moss : Color.clear, lineWidth: 3)
                .padding(-4)
        )
    }

    /// A day card's heading row: the day name (with a "N planned" count on today, beside the name while
    /// both fit, else under it), and the add affordance, under the name where the weekday would break beside
    /// it (large text). The `mealPlanner.add` identifier is a UI-test token and stays on the button.
    private func dayCardHeader(_ key: String, plannedCount: Int, isToday: Bool) -> some View {
        WholeWordsLayout(spacing: 8) {
            // The same two views either way (`SpreadOrStackLayout`), so the audit's text-size pass can
            // follow them; squeezed beside the tag, the day's name broke inside the word.
            SpreadOrStackLayout(spacing: 6, minimumGap: 8, followsFirst: true) {
                dayHeadingText(key, isToday: isToday)
                    .font(RecipeType.cardTitle)
                    .foregroundStyle(WorldPalette.bark)
                    .fixedSize(horizontal: false, vertical: true)
                if isToday, plannedCount > 0 {
                    FernletTag(text: Text("\(plannedCount) planned"))
                }
            }
            .keepsWholeWords(isToday ? spokenWeekday(key) : dayHeading(key), font: RecipeType.cardTitle)
            Button { pickingForDay = DayPick(id: key) } label: {
                RecipeSpriteTile(sprite: WorldSprites.plus, size: 34, isControl: true)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .fernletIconButton("Add a meal to \(dayHeading(key))")
            // Voice Control: one plus per day card, so the weekday is what makes each sayable and
            // unique; the full date in the label is more than anyone should have to dictate.
            .accessibilityInputLabels([Text("Add to \(spokenWeekday(key))"), Text("Add meal \(spokenWeekday(key))")])
            .accessibilityIdentifier("mealPlanner.add")
        }
    }

    /// One planned recipe on a day card: name over its planned meal slot, with a Log pill (today
    /// only — logging Saturday's dinner on Friday is almost always a mis-tap) and the
    /// destructive-tinted remove. At accessibility sizes, and wherever a word of the name would break beside
    /// them, the controls drop to their own line. The same views either way (`WholeWordsLayout`), so the
    /// audit's text-size pass can follow them.
    private func plannedEntryRow(_ entry: PlannedMealEntry, recipe: RecipeDefinition, dayKey: String, isToday: Bool) -> some View {
        WholeWordsLayout(spacing: 12, wordsGap: 24, stacks: dynamicTypeSize.isAccessibilitySize) {
            plannedEntrySummary(entry, recipe: recipe)
                // The name and its slot, both measured in the name's larger font.
                .keepsWholeWords([recipe.name, entry.mealType?.displayName ?? ""].joined(separator: " "),
                                 font: FernletFramedFont.bodyBold,
                                 beside: Self.plannedThumbSize + Self.plannedThumbGap)
            if isToday { logPill(entry, recipe: recipe) }
            removeButton(entry, named: recipe.name, dayKey: dayKey)
        }
    }

    /// A planned dinner whose recipe is not on this device, with the way to take it off the plan.
    private func elsewhereRow(_ dinner: PlannedDinner, dayKey: String) -> some View {
        HStack(spacing: 8) {
            HouseholdPlannedElsewhereRow(dinner: dinner, device: store.household.model.thisWord)
            removeButton(dinner.entry, named: dinner.name ?? AddressedCopy.plain(HouseholdRecipeCopy.plannedNoName), dayKey: dayKey)
        }
    }

    /// A planned row's photo and the gap before its words.
    private static let plannedThumbSize: CGFloat = 44
    private static let plannedThumbGap: CGFloat = 10

    /// The planned recipe's photo (or its bowl tile), its name over its meal slot (the slot omitted for
    /// a legacy slotless entry), as `b2-planner` draft 2 draws a planned meal.
    private func plannedEntrySummary(_ entry: PlannedMealEntry, recipe: RecipeDefinition) -> some View {
        HStack(spacing: Self.plannedThumbGap) {
            RecipePhotoThumb(recipeID: recipe.id, load: { await store.recipePhotoOnScreen(recipe.id) },
                             size: Self.plannedThumbSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.name)
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(WorldPalette.bark)
                    .fixedSize(horizontal: false, vertical: true)
                if let mealType = entry.mealType {
                    Text(verbatim: mealType.displayName)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(WorldPalette.dim)
                }
            }
        }
    }

    /// The Log pill: logs one serving against the meal slot the recipe was planned for — the plan
    /// already knows, so the user isn't asked twice; holding it chooses the amount. A slotless legacy entry
    /// falls back to the by-time "Auto" rule inside `logRecipe`.
    private func logPill(_ entry: PlannedMealEntry, recipe: RecipeDefinition) -> some View {
        PlannedMealLogButton(recipe: recipe, isSaved: isSaved(recipe), mealType: entry.mealType,
                             identifier: "mealPlanner.log", store: store) { mealType, amount in
            logPlanned(recipe, mealType: mealType, amount: amount)
        }
    }

    /// Whether a planned recipe is from the saved half of the book.
    private func isSaved(_ recipe: RecipeDefinition) -> Bool {
        store.isSavedKind(recipe)
    }

    /// The remove control, the framed look's pixel ✕ (`b2-planner` draft 2).
    private func removeButton(_ entry: PlannedMealEntry, named name: String, dayKey: String) -> some View {
        Button {
            store.unplanRecipe(entry.recipeID, date: dayKey)
            reload()
        } label: {
            FernletIcon(.close, scale: 2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fernletIconButton("Remove \(name) from \(dayHeading(dayKey))")
    }

    /// Logs a planned recipe to today through the store half that owns it, then reports the meal to
    /// the toast. The plan entry is kept — a plan describes the day, not a to-do list.
    private func logPlanned(_ recipe: RecipeDefinition, mealType: MealType?, amount: LoggedAmount?) {
        if isSaved(recipe) {
            onMealsLogged([store.logSavedRecipe(recipe, mealType: mealType, amount: amount)])
        } else if let meal = store.logRecipe(recipe, mealType: mealType, amount: amount) {
            onMealsLogged([meal])
        }
    }

    private func dayHeading(_ key: String) -> String {
        guard let date = FernletDate.date(fromDayKey: key) else { return key }
        return date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }

    /// The day's weekday alone ("Friday"): the part of ``dayHeading(_:)`` a Voice Control user says.
    private func spokenWeekday(_ key: String) -> String {
        guard let date = FernletDate.date(fromDayKey: key) else { return key }
        return date.formatted(.dateTime.weekday(.wide))
    }

    /// The card's heading: "Today · Friday" for today (FOOD-35's at-a-glance marker beside the
    /// moss outline), the full formatted date for every other day.
    private func dayHeadingText(_ key: String, isToday: Bool) -> Text {
        guard isToday, let date = FernletDate.date(fromDayKey: key) else {
            return Text(verbatim: dayHeading(key))
        }
        return Text("Today \u{00B7} \(date, format: .dateTime.weekday(.wide))")
    }

    /// Reloads the visible week's plan from the store — the MERGED typed+legacy read
    /// (`plannedMealEntries`), so a plan written by an older build still renders. Past/future day
    /// rows aren't the observed `store.day`, so the view holds its own copy and refreshes it after
    /// every mutation.
    private func reload() {
        var next: [String: [PlannedMealEntry]] = [:]
        for key in weekDayKeys {
            next[key] = store.loadDay(for: key).plannedMealEntries
        }
        plannedByDay = next
        elsewhereByDay = next.mapValues(store.plannedElsewhere(in:))
    }

    /// How many different dinners of the week the shopping list leaves out.
    private var missingDinners: Int { Set(elsewhereByDay.values.flatMap { $0 }.map(\.id)).count }
}

// MARK: - Recipe picker (assign to a day)

/// The searchable "Add a meal" sheet the planner presents to assign one recipe to a day.
///
/// Two steps (2026-08-21, FOOD-35): tapping a recipe row opens the meal-slot chip step inline in
/// place of the list, and choosing a slot fires `onPick` with the recipe id AND the meal type,
/// then dismisses — the owning ``WeeklyMealPlannerView`` performs the actual `planRecipe` write
/// and reload. Lists both recipe stores unioned A–Z (matching the recipe book).
private struct RecipePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: FernletStore
    @Binding var draft: RecipePickerDraft
    var onPick: (UUID, MealType) -> Void

    /// World build (`b3-planner-picker`, approved 2026-10-24): the sheet frame with Done top right and
    /// the title inside, the search field, the recipes with framed +, and once one is tapped, its card
    /// with "Plan it for" and the meal chips under the list.
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    RecipePickerSteps(store: store, draft: $draft) { onPick($0, $1); dismiss() }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .background(WorldPalette.paper)
            .fernletSheetToolbar(title: "Add a meal", onDone: { dismiss() })
            // The search field's keyboard "Done", on the stack's root page: one declared on the
            // stack itself would reach no page in it.
            .keyboardDoneToolbar()
        }
    }
}

/// What is being picked for a day: the search, and the recipe awaiting its meal.
private struct RecipePickerDraft {
    var searchText = ""
    /// The recipe awaiting its meal-slot choice; non-nil shows the chip step.
    var pending: RecipeDefinition?
}

/// The picker's two steps, in its sheet or on the right page of the open iPhone Duo's book.
private struct RecipePickerSteps: View {
    var store: FernletStore
    @Binding var draft: RecipePickerDraft
    var onPick: (UUID, MealType) -> Void

    private var recipes: [RecipeDefinition] {
        let all = store.recipesToPlan
        guard !draft.searchText.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(draft.searchText) }
    }

    var body: some View {
        recipeListStep
        if let pending = draft.pending {
            mealTypeStep(pending)
        }
    }

    /// Step 1: the searchable A–Z recipe list. Tapping a row opens the meal-slot step under it.
    @ViewBuilder private var recipeListStep: some View {
        HStack(spacing: 9) {
            FernletIcon(.search, scale: 2)
            TextField("Search recipes", text: $draft.searchText, prompt: .fieldPrompt("Search recipes"))
        }
        .sheetTextInput()
        if recipes.isEmpty {
            EmptyState(text: "No recipes to add.")
                .frame(maxWidth: .infinity)
        } else {
            FernletCard {
                VStack(spacing: 0) {
                    ForEach(Array(recipes.enumerated()), id: \.element.id) { index, recipe in
                        if index > 0 { FernletDottedRule() }
                        recipeRow(recipe)
                    }
                }
            }
        }
    }

    private func recipeRow(_ recipe: RecipeDefinition) -> some View {
        Button {
            draft.pending = recipe
        } label: {
            HStack(spacing: 10) {
                Text(recipe.name)
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RecipeSpriteTile(sprite: WorldSprites.plus, size: 32)
            }
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(draft.pending?.id == recipe.id ? .isSelected : [])
    }

    /// Step 2: the meal-slot chips for the chosen recipe — the choice the plan carries so logging
    /// it later never asks again. "Back to recipes" closes the step without planning anything.
    private func mealTypeStep(_ recipe: RecipeDefinition) -> some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: recipe.name)
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                SectionLabel("Plan it for")
                FlowLayout(spacing: 8) {
                    ForEach(MealType.allCases) { type in
                        Button { onPick(recipe.id, type) } label: {
                            Text(verbatim: type.displayName)
                        }
                        .buttonStyle(ChipButtonStyle(selected: false))
                    }
                }
                Button("Back to recipes") { draft.pending = nil }
                    .buttonStyle(.plain)
                    .font(FernletFramedFont.sheetControl)
                    .foregroundStyle(WorldPalette.mossInk)
                    .frame(maxWidth: .infinity)
                    .fernletTapTarget()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
