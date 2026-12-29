// HouseholdGroceryDinnersSheet.swift
// Fernlet
//
// Which dinners? (step 3c): what the person has planned in the week the planner showed (this week's from today on), and any recipe
// of the book. Each has its Cook for; a web recipe goes on as its page wrote it. One that is on the list already starts without a tick,
// and ticking it asks first, so the list never gets a dinner twice by accident. The planner is the person's own: the others see
// what is added from it, never what is planned.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet.
struct HouseholdGroceryDinnersSheet: View {
    let board: HouseholdGroceryBoard
    let actions: HouseholdGroceryActions
    /// A day of the week the planner showed; `nil` is this week.
    var plannerWeek: Date?
    /// When the sheet opened: the week it read is named as it was then.
    @State private var openedAt = Date()
    @State private var week: HouseholdGroceryWeek?
    /// The recipes picked from the book here, after the planned ones.
    @State private var extra: [HouseholdGroceryChoice] = []
    @State private var ticked: Set<String> = []
    @State private var cookFor: [String: Int] = [:]
    /// The dinner whose second time is being asked about.
    @State private var asking: HouseholdGroceryChoice?
    @State private var showsBook = false
    /// The recipes picked from the book that need one that isn't on this device: counted with the planned ones that do.
    @State private var unfound: Set<UUID> = []
    /// Set by the first tap on Add: a second one while the sheet slides away would put every dinner on twice.
    @State private var once = HouseholdGroceryOnce()
    /// Whether the lists could not take them: nothing went on, and the sheet stays as it is.
    @State private var isRefused = false
    @Environment(\.dismiss) private var dismiss

    private var choices: [HouseholdGroceryChoice] { (week?.dinners ?? []) + extra }
    private var picked: [HouseholdGroceryChoice] { choices.filter { ticked.contains($0.id) } }
    private var isEmpty: Bool { week != nil && choices.isEmpty }

    var body: some View {
        HouseholdJoinSheetBody(pinsFooter: true) {
            // R2: one or two lines.
            ForEach(HouseholdGroceryWording.planned(plannerWeek, isEmpty: week?.dinners.isEmpty == true, now: openedAt), id: \.self) { line in
                HouseholdJoinBodyText(text: Text(verbatim: line))
            }
            // R2: a week's meals, and what is picked here.
            ForEach(choices) { choice in
                HouseholdGroceryDinnerCard(choice: choice, isOn: ticked.contains(choice.id), cookFor: cookForBinding(choice)) { toggle(choice) }
            }
            HouseholdPageButton(title: Text(isEmpty ? HouseholdGroceryCopy.pickARecipe : HouseholdGroceryCopy.pickAnother), kind: isEmpty ? .primary : .secondary,
                                sprite: isEmpty ? nil : WorldSprites.diary) { showsBook = true }
                .accessibilityIdentifier("groceries.pick.another")
        } footer: {
            footer
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdGroceryCopy.whichDinners), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("groceries.pick")
        .onAppear(perform: load)
        .sheet(isPresented: $showsBook) { HouseholdGroceryRecipePicker(recipes: actions.recipes(), pick: take).worldDesignLanguage() }
        .householdGroceryAgainPrompt($asking) { ticked.insert($0.id) }
    }

    /// The notes and the button; with nothing to pick from, only that the planner is the person's own.
    @ViewBuilder private var footer: some View {
        if isEmpty {
            HouseholdJoinNoteText(text: Text(HouseholdGroceryCopy.onlyYouSeeYourPlanner))
            if let missing = missingLine { HouseholdJoinNoteText(text: missing) }
        } else {
            if isRefused {
                HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdGroceryCopy.cantSave)).accessibilityIdentifier("groceries.pick.refused")
            }
            HouseholdJoinNoteText(text: missingLine ?? Text(board.sharing == .mostMeals ? HouseholdGroceryCopy.goesToEveryones : HouseholdGroceryCopy.basicsGoToEveryones))
                .accessibilityIdentifier("groceries.pick.note")
            HouseholdJoinWideButton(title: Text(HouseholdGroceryWording.addButton(picked)), identifier: "groceries.pick.add", action: add).disabled(picked.isEmpty || once.isDone)
        }
    }

    /// "1 dinner isn't counted: its recipe isn't on this iPhone."
    private var missingLine: Text? {
        let missing = (week?.missing ?? 0) + unfound.count
        guard missing > 0 else { return nil }
        return Text(HouseholdRecipeCopy.dinnersNotCounted(missing, device: board.device))
    }

    /// Reads the plan once, when the sheet opens: everything that isn't on the list yet starts ticked.
    private func load() {
        guard week == nil else { return }
        let read = actions.week(plannerWeek)
        week = read
        ticked = Set(read.dinners.filter { $0.alreadyOn == nil }.map(\.id))
    }

    /// After a refusal: what can't go on any more, because the household changed under the open sheet, is counted and has no card.
    private func readAgain() {
        week = actions.week(plannerWeek)
        unfound.formUnion(extra.map(\.recipe).filter { !actions.isWhole($0) })
        extra.removeAll { unfound.contains($0.recipe) }
        ticked.formIntersection(choices.map(\.id))
    }

    private func cookForBinding(_ choice: HouseholdGroceryChoice) -> Binding<Int>? {
        guard let start = choice.cookFor else { return nil }
        return Binding(get: { cookFor[choice.id] ?? start }, set: { cookFor[choice.id] = RecipeScaling.clampedYield($0) })
    }

    private func toggle(_ choice: HouseholdGroceryChoice) {
        if ticked.remove(choice.id) == nil {
            guard choice.alreadyOn == nil else {
                asking = choice
                return
            }
            ticked.insert(choice.id)
        }
        FernletFeedback.system.play(.tick)
    }

    /// One picked from the book: its card, ticked, or the question when it is on the list. One that is planned is that card, and
    /// one that needs a recipe that isn't on this device is only counted.
    private func take(_ choice: HouseholdGroceryChoice) {
        showsBook = false
        if let there = choices.first(where: { $0.recipe == choice.recipe }) {
            if !ticked.contains(there.id) { toggle(there) }
            return
        }
        guard actions.isWhole(choice.recipe) else {
            unfound.insert(choice.recipe)
            return
        }
        extra.append(choice)
        toggle(choice)
    }

    private func add() {
        guard once.first() else { return }
        let picks = picked.map { choice in HouseholdGroceryPick(recipe: choice.recipe, cookFor: choice.cookFor.map { cookFor[choice.id] ?? $0 }) }
        isRefused = actions.add(picks) == .refused
        guard !isRefused else {
            once = HouseholdGroceryOnce()
            readAgain()
            FernletFeedback.system.play(.failed)
            FernletAnnouncer.system.announce(.error, resolved: AddressedCopy.plain(HouseholdGroceryCopy.cantSave))
            return
        }
        FernletFeedback.system.play(.logged)
        dismiss()
    }
}

/// Lets the first of several quick taps through.
nonisolated struct HouseholdGroceryOnce: Equatable {
    /// Whether one was.
    private(set) var isDone = false

    /// Whether this is the first.
    mutating func first() -> Bool {
        defer { isDone = true }
        return !isDone
    }
}

/// One dinner's card (`dcard`): its box, picture and name with its day and how many things it needs, and Cook for once ticked.
struct HouseholdGroceryDinnerCard: View {
    let choice: HouseholdGroceryChoice
    let isOn: Bool
    /// `nil` for a web recipe.
    let cookFor: Binding<Int>?
    let toggle: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: FernletFrameRule.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) { face }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityLabel(Text(verbatim: spoken))
                .accessibilityIdentifier("groceries.pick.dinner")
            if isOn { underneath.padding(.leading, dynamicTypeSize.isAccessibilitySize ? 0 : 38).padding(.bottom, 10) }
        }
        .padding(.horizontal, 12)
        .background(WorldPalette.paperLight, in: shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 3) }
    }

    /// "Turkey chili, Monday · 5 things, On the list".
    private var spoken: String {
        [choice.name, HouseholdGroceryWording.detail(choice), choice.alreadyOn.map { _ in AddressedCopy.plain(HouseholdGroceryCopy.onTheList) }]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private var face: some View {
        AdaptiveStack(spacing: 12, horizontalAlignment: .leading) {
            HStack(spacing: 12) {
                HouseholdJoinTickBox(isOn: isOn)
                picture
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: choice.name).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                Text(verbatim: HouseholdGroceryWording.detail(choice)).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                if choice.alreadyOn != nil {
                    Text(HouseholdGroceryCopy.onTheList)
                        .font(FernletFramedFont.tag)
                        .foregroundStyle(WorldPalette.bark)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(WorldPalette.sage, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
    }

    private var picture: some View {
        let icon = DishArt.icon(forDishNamed: choice.name, mainIngredient: nil), shape = RoundedRectangle(cornerRadius: 8)
        return WorldPalette.rgb(colorScheme == .dark ? icon.tint.dark : icon.tint.light)
            .overlay { WorldSpriteView(sprite: icon.sprite, scale: 3) }
            .frame(width: 46, height: 46)
            .clipShape(shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
            .accessibilityHidden(true)
    }

    /// Cook for, or that a web recipe goes on as the page wrote it.
    @ViewBuilder private var underneath: some View {
        if let cookFor {
            FernletStepper("Cook for \(cookFor.wrappedValue)", value: cookFor, in: RecipeScaling.yieldRange, step: 1)
                .titled(Text("Cook for \(cookFor.wrappedValue)").font(FernletFramedFont.rowDetailBold).foregroundStyle(WorldPalette.bark))
                .accessibilityIdentifier("groceries.pick.cookFor")
        } else {
            Text(HouseholdGroceryCopy.asThePageWroteIt).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
        }
    }
}

/// Pick a recipe: every recipe of the book, with a search field. A tap puts it among the dinners.
struct HouseholdGroceryRecipePicker: View {
    let recipes: [HouseholdGroceryChoice]
    let pick: (HouseholdGroceryChoice) -> Void
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss

    private var shown: [HouseholdGroceryChoice] {
        let asked = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return asked.isEmpty ? recipes : recipes.filter { $0.name.localizedCaseInsensitiveContains(asked) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 9) {
                        FernletIcon(.search, scale: 2)
                        TextField("Search recipes", text: $query, prompt: .fieldPrompt("Search recipes")).accessibilityIdentifier("groceries.book.search")
                    }
                    .sheetTextInput()
                    if shown.isEmpty {
                        EmptyState(text: "No recipes to add.").frame(maxWidth: .infinity)
                    } else {
                        FernletFramedSection {
                            // R2: bounded by the recipes of one book.
                            ForEach(shown) { row($0) }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .background(WorldPalette.paper)
            .fernletSheetToolbar(title: LocalizedStringKey(AddressedCopy.plain(HouseholdGroceryCopy.pickARecipe)), onDone: { dismiss() })
            .keyboardDoneToolbar()
        }
        .accessibilityIdentifier("groceries.book")
    }

    private func row(_ recipe: HouseholdGroceryChoice) -> some View {
        Button { pick(recipe) } label: {
            HStack(spacing: 10) {
                HouseholdJoinRowWords(title: Text(verbatim: recipe.name),
                                      detail: recipe.alreadyOn == nil ? nil : Text(HouseholdGroceryCopy.onTheList))
                RecipeSpriteTile(sprite: WorldSprites.plus, size: 32)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(FernletRowButtonStyle(showsChevron: false))
        .accessibilityIdentifier("groceries.book.recipe")
    }
}

extension View {
    /// "Turkey chili is on the list", while one is being asked about: add it again, or leave it.
    func householdGroceryAgainPrompt(_ asking: Binding<HouseholdGroceryChoice?>, again: @escaping (HouseholdGroceryChoice) -> Void) -> some View {
        let shown = asking.wrappedValue
        return fernletPrompt(Text(HouseholdGroceryCopy.isOnTheList(shown?.name ?? "")),
                             isPresented: Binding(get: { asking.wrappedValue != nil }, set: { if !$0 { asking.wrappedValue = nil } }),
                             presenting: shown, tone: .serious) { choice in
            [FernletPromptButton(Text(HouseholdGroceryCopy.addItAgain), role: .plain, identifier: "groceries.again.add") { again(choice) },
             FernletPromptButton(Text(HouseholdGroceryCopy.leaveIt), role: .main, identifier: "groceries.again.leave") {}]
        } message: { choice in
            Text(choice.alreadyOn.map { HouseholdGroceryWording.again($0) } ?? HouseholdGroceryCopy.thereAlready)
        }
    }
}
