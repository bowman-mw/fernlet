// HouseholdTableAmountsSheet.swift
// Fernlet
//
// "On the table" (step 3b): how much this person had of each dish, every one on None until an amount is chosen. It opens from
// the card that asks, with every dish they haven't been asked about, and from a dish's own button, with that one. Done with
// everything on None adds nothing and isn't asked again; Add to my day logs what isn't None, each dish when it was cooked, or
// today for one that was cooked yesterday and had today.
//
// A dish that somebody finishes meanwhile says so over its card and can still be added. One that is taken off goes.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet.
struct HouseholdTableAmountsSheet: View {
    let household: HouseholdState
    /// The dishes it opens with, as they were then.
    let dishes: [HouseholdTableDish]
    /// Hears which meals were added, for the logged strip.
    var reporter = MealLogReporter.none
    /// The moment the sheet opened: what Today means, and where the clock stands.
    var now = Date()
    @State private var drafts: [HouseholdDishKey: HouseholdTableDraft]
    /// The dish whose amount is being chosen on the sheet for other amounts.
    @State private var other: HouseholdTableDish?
    /// Add and Done are for one tap.
    @State private var isDone = false
    @Environment(\.dismiss) private var dismiss

    init(household: HouseholdState, dishes: [HouseholdTableDish], reporter: MealLogReporter = .none, now: Date = Date(),
         drafts: [HouseholdDishKey: HouseholdTableDraft] = [:]) {
        self.household = household
        self.dishes = dishes
        self.reporter = reporter
        self.now = now
        _drafts = State(initialValue: drafts)
    }

    private var board: HouseholdTableBoard { household.table }
    /// What is still there to say something about: on the table, or all eaten and not answered.
    /// As it stands now: this person may have answered on their other device since.
    private var shown: [HouseholdTableDish] { Self.standing(dishes, in: board.table) }
    private var helpings: [HouseholdTableHelping] { shown.compactMap { draft($0).helping(of: $0, now: now) } }

    var body: some View {
        let shown = shown, helpings = helpings
        HouseholdJoinSheetBody {
            HouseholdTableScene(people: board.people, dishes: shown.map { HouseholdTableWording.icon($0) })
            // R2: bounded by the dishes a household has within 2 days.
            ForEach(shown) { dish in
                if board.table.cleared.contains(where: { $0.key == dish.key }) {
                    HouseholdNoticeCard(sprite: HouseholdJoinSprites.pot, title: Text(HouseholdTableCopy.isAllEaten(dish.name)), detail: Text(HouseholdTableCopy.canStillAdd))
                        .accessibilityIdentifier("table.amounts.allEaten")
                }
                HouseholdTableAmountCard(dish: dish, board: board, now: now, draft: binding(dish),
                                         wasHadMeanwhile: Self.wasHadMeanwhile(dish, openedWith: dishes)) { other = dish }
            }
        } footer: {
            footer(shown, helpings)
        }
        .safeAreaInset(edge: .top, spacing: 0) { SheetHeader(title: Text(HouseholdTableCopy.onTheTable), onCancel: { dismiss() }) }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table.amounts")
        .sheet(item: $other) { dish in otherAmount(dish).worldDesignLanguage() }
        // The table closed under it (paused, left, the duress code), or its last dish was taken off.
        .onChange(of: board.isOn && !shown.isEmpty, initial: true) { _, isThere in if !isThere { dismiss() } }
    }

    /// The dishes the sheet opened with, as they are now; one that is there no more is left out.
    static func standing(_ dishes: [HouseholdTableDish], in table: HouseholdTable) -> [HouseholdTableDish] {
        dishes.compactMap { table.dish($0.key) }
    }

    /// Whether this person had some of it since the sheet opened: on their other device.
    static func wasHadMeanwhile(_ dish: HouseholdTableDish, openedWith dishes: [HouseholdTableDish]) -> Bool {
        dish.said == .had && dishes.first { $0.key == dish.key }?.said != .had
    }

    @ViewBuilder private func footer(_ shown: [HouseholdTableDish], _ helpings: [HouseholdTableHelping]) -> some View {
        AdaptiveStack(spacing: 9, horizontalAlignment: .leading) {
            WorldPlaqueIcon(sprite: WorldSprites.lock, scale: 2).accessibilityHidden(true)
            Text(HouseholdTableCopy.onlyYou)
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("table.amounts.onlyYou")
        if let alsoAsking = board.alsoAsking {
            HouseholdJoinNoteText(text: Text(HouseholdTableCopy.alsoAsking(board.device, other: alsoAsking))).accessibilityIdentifier("table.amounts.alsoAsking")
        }
        HouseholdJoinNoteText(text: Text(HouseholdTableWording.goesIn(helpings) ?? HouseholdTableCopy.noneIsFine)).accessibilityIdentifier("table.amounts.note")
        if helpings.isEmpty {
            HouseholdJoinWideButton(title: Text("Done"), identifier: "table.amounts.done") { finish(shown, []) }
        } else {
            HouseholdJoinWideButton(title: Text(HouseholdTableCopy.add), identifier: "table.amounts.add") { finish(shown, helpings) }
        }
    }

    /// Adds what isn't None, and notes the rest as none.
    private func finish(_ shown: [HouseholdTableDish], _ helpings: [HouseholdTableHelping]) {
        guard !isDone else { return }
        isDone = true
        let added = Set(helpings.map(\.key))
        // Somebody who had some, and opened this for more, still had some.
        let rest = shown.filter { !added.contains($0.key) && $0.said != .had }.map(\.key)
        let actions = household.tableActions
        if !rest.isEmpty { actions.hadNone(rest) }
        dismiss()
        if !helpings.isEmpty { actions.add(helpings, reporter) }
    }

    // MARK: - Drafts

    private func draft(_ dish: HouseholdTableDish) -> HouseholdTableDraft { drafts[dish.key] ?? HouseholdTableDraft() }

    private func binding(_ dish: HouseholdTableDish) -> Binding<HouseholdTableDraft> {
        Binding(get: { draft(dish) }, set: { drafts[dish.key] = $0 })
    }

    /// Other…: today's amount sheet, without the question what the whole dish weighs, for the recipe is somebody else's.
    private func otherAmount(_ dish: HouseholdTableDish) -> some View {
        HowMuchSheet(question: HowMuchQuestion(name: dish.name, subject: dish.amountSubject, macros: { dish.macros(servings: $0) }, initial: draft(dish).choice),
                     saveLabel: "Done", onCancel: { other = nil }) { amount, _ in
            var draft = draft(dish)
            (draft.choice, draft.isNone) = (amount.choice, false)
            drafts[dish.key] = draft
            other = nil
        }
        .fernletSheet()
    }
}

/// One dish in the sheet: what it is, how much of it, what that comes to, and for one cooked yesterday when it was had.
struct HouseholdTableAmountCard: View {
    let dish: HouseholdTableDish
    let board: HouseholdTableBoard
    let now: Date
    @Binding var draft: HouseholdTableDraft
    /// Whether the person had some on their other device since the sheet opened: it says so, so that it isn't added twice.
    var wasHadMeanwhile = false
    /// Opens the sheet for other amounts.
    let onOther: () -> Void

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 10) {
                HouseholdTableDishRow(dish: dish, board: board, now: now, showsTags: false)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: HouseholdTableWording.spoken(dish, in: board, now: now, withTags: false)))
                    .accessibilityIdentifier("table.amounts.dish")
                // In the dish's own words for VoiceOver already.
                if wasHadMeanwhile { HouseholdTableTag(text: Text(HouseholdTableCopy.youHadSome)).accessibilityHidden(true) }
                FernletDottedRule()
                Text("How much did you have?")
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                AmountRow(choice: $draft.choice, subject: dish.amountSubject, spokenName: "How much did you have?", isNone: $draft.isNone, onOther: onOther)
                if !draft.isNone { amountLines }
                if !draft.isNone, HouseholdTableDraft.asksWhen(dish, now: now) { whenQuestion }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .contain)
    }

    /// "1½ of the 4 servings it makes." and what that adds.
    @ViewBuilder private var amountLines: some View {
        if let line = AmountText.context(draft.choice, of: dish.amountSubject) {
            Text(verbatim: line)
                .font(FernletFramedFont.note)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
                .accessibilityIdentifier("table.amounts.context")
        }
        HouseholdTableMacroChips(macros: dish.macros(servings: draft.choice.servings(of: dish.amountSubject)))
    }

    private var whenQuestion: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(HouseholdTableCopy.when)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            EqualColumnsOrStackLayout(spacing: 8) {
                whenChoice(Text(verbatim: HouseholdTableWording.yesterdays(HouseholdTableDraft.meal(at: dish.cookedAt))), isToday: false, identifier: "yesterday")
                whenChoice(Text("Today"), isToday: true, identifier: "today")
            }
        }
    }

    private func whenChoice(_ title: Text, isToday: Bool, identifier: String) -> some View {
        let isChosen = draft.isToday == isToday
        return Button {
            FernletFeedback.system.play(.tick)
            draft.isToday = isToday
        } label: {
            title.frame(maxWidth: .infinity).fernletWrappingText().multilineTextAlignment(.center)
        }
        .buttonStyle(ChipButtonStyle(selected: isChosen))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("table.amounts." + identifier)
    }
}

/// What an amount adds, as the logged strip's chips say it: "+45 P".
struct HouseholdTableMacroChips: View {
    let macros: Macros

    var body: some View {
        FlowLayout(spacing: 6) {
            chip(Text("+\(macros.protein) P"), .protein)
            chip(Text("+\(macros.carbs) C"), .carbs)
            chip(Text("+\(macros.fat) F"), .fat)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("table.amounts.macros")
    }

    private func chip(_ text: Text, _ kind: FoodMacroKind) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        return text
            .font(FernletFramedFont.tag.monospacedDigit())
            .foregroundStyle(WorldPalette.bark)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(kind.colour.opacity(kind.tagFillOpacity), in: shape)
            .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: 1.5))
    }
}
