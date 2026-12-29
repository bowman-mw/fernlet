// HouseholdGroceryLineSheet.swift
// Fernlet
//
// One line of the list, held open (step 3c): its name, how much for each dinner it is for, whose list it is on, and Take it off
// the list. Nothing is saved until Save. While it is open the line lives on for the others: when somebody ticks it or takes it
// off, the sheet says so and asks what to do with the person's change.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet.
struct HouseholdGroceryLineSheet: View {
    var store: FernletStore
    /// The line as it was when it was held.
    let line: HouseholdGroceryLine
    /// Hears that Save moved it to the other list.
    let moved: (HouseholdGroceryList) -> Void

    /// One amount on the sheet, for the rows it stands for: a dinner's, or all of a typed line's.
    private struct Field: Identifiable {
        let id: Int
        /// The dinner's name; `nil` for a line nobody's dinner is named on.
        let title: String?
        let items: [HouseholdItemID]
        let start: String
    }

    @State private var name: String
    @State private var amounts: [String]
    @State private var list: HouseholdGroceryList
    /// What Save answered, where the line went meanwhile: the board may say so a moment later.
    @State private var answer = HouseholdGroceryChange.done
    /// What the sheet said when the person was done with it: what the board says while it slides away is their own doing.
    @State private var closedAs: HouseholdGroceryChange?
    private let fields: [Field]
    @Environment(\.dismiss) private var dismiss

    init(store: FernletStore, line: HouseholdGroceryLine, moved: @escaping (HouseholdGroceryList) -> Void) {
        self.store = store
        self.line = line
        self.moved = moved
        fields = Self.fields(of: line)
        _name = State(initialValue: HouseholdGroceryWording.name(line))
        _amounts = State(initialValue: fields.map(\.start))
        _list = State(initialValue: line.list)
    }

    private var actions: HouseholdGroceryActions { store.household.groceryActions }

    /// What happened to the line while it was open; `.done` while it is still there.
    private var meanwhile: HouseholdGroceryChange {
        Self.meanwhile(answer: answer, standing: store.household.groceries.standing(of: line), closedAs: closedAs)
    }

    /// The same, of what Save answered, where the line stands now, and what the sheet said when it was closed.
    static func meanwhile(answer: HouseholdGroceryChange, standing: HouseholdGroceryBoard.Standing, closedAs: HouseholdGroceryChange?) -> HouseholdGroceryChange {
        if let closedAs { return closedAs }
        if answer == .tickedMeanwhile || answer == .goneMeanwhile { return answer }
        return switch standing {
        case .open: .done
        case .inBasket: .tickedMeanwhile
        case .gone: .goneMeanwhile
        }
    }

    var body: some View {
        HouseholdJoinSheetBody {
            notice
            nameField
            if fields.count == 1, fields[0].title == nil { amountField } else { dinnerAmounts }
            if meanwhile == .done {
                whoseList
                HouseholdFoodTextLink(title: HouseholdGroceryCopy.takeItOff, id: "groceries.line.takeOff") {
                    closedAs = meanwhile
                    actions.remove(line)
                    dismiss()
                }
            }
        } footer: {
            footer
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(verbatim: HouseholdGroceryWording.name(line)), onCancel: { dismiss() })
        }
        .fernletSheet()
        .keyboardDoneToolbar()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("groceries.lineSheet")
    }

    // MARK: - What it holds

    /// An amount for each dinner; one for a line that is for none, or whose dinner may not be named.
    private static func fields(of line: HouseholdGroceryLine) -> [Field] {
        func start(_ amount: HouseholdGroceryAmount) -> String { HouseholdGroceryWording.amount(amount) ?? "" }
        guard line.parts.contains(where: \.isForADinner) || line.parts.contains(where: { $0.dinnerName != nil }) else {
            return [Field(id: 0, title: nil, items: line.parts.map(\.item), start: start(line.amount))]
        }
        return line.parts.enumerated().map { Field(id: $0.offset, title: $0.element.dinnerName, items: [$0.element.item], start: start($0.element.amount)) }
    }

    private func amount(_ index: Int) -> Binding<String> {
        Binding(get: { amounts.indices.contains(index) ? amounts[index] : "" },
                set: { if amounts.indices.contains(index) { amounts[index] = String($0.prefix(HouseholdGroceryWording.maxAmountCharacters)) } })
    }

    private var nameField: some View {
        VStack(alignment: .leading, spacing: 6) {
            label(Text("Name"))
            TextField("Name", text: $name, prompt: .fieldPrompt("Name")).sheetTextInput().accessibilityIdentifier("groceries.line.name")
        }
    }

    private var amountField: some View {
        VStack(alignment: .leading, spacing: 6) {
            label(Text("Amount"))
            TextField("Amount", text: amount(0), prompt: .fieldPrompt("Amount")).sheetTextInput().accessibilityIdentifier("groceries.line.amount")
        }
    }

    private func label(_ words: Text) -> some View {
        words.font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).accessibilityHidden(true)
    }

    private var dinnerAmounts: some View {
        FernletFramedSection(header: Text(HouseholdGroceryCopy.howMuch)) {
            ForEach(fields) { field in
                HouseholdGroceryAmountRow(title: field.title.map { Text(verbatim: $0) } ?? Text("Amount"), amount: amount(field.id))
            }
        }
    }

    private var whoseList: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(Text(HouseholdGroceryCopy.whoseList))
            EqualColumnsOrStackLayout(spacing: 8) {
                side(.everyones, HouseholdGroceryCopy.everyonesList)
                side(.mine, HouseholdGroceryCopy.justYouList)
            }
        }
    }

    private func side(_ choice: HouseholdGroceryList, _ words: LocalizedStringResource) -> some View {
        Button {
            FernletFeedback.system.play(.tick)
            list = choice
        } label: { Text(words).frame(maxWidth: .infinity) }
            .buttonStyle(ChipButtonStyle(selected: list == choice))
            .accessibilityAddTraits(list == choice ? .isSelected : [])
            .accessibilityIdentifier("groceries.line.list.\(choice.rawValue)")
    }

    // MARK: - Meanwhile

    @ViewBuilder private var notice: some View {
        if answer == .refused {
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdGroceryCopy.cantSave)).accessibilityIdentifier("groceries.line.cantSave")
        }
        switch meanwhile {
        case .tickedMeanwhile:
            HouseholdNoticeCard(sprite: WorldSprites.basket, title: Text(HouseholdGroceryCopy.inTheBasketNow), detail: Text(HouseholdGroceryCopy.tickedMeanwhile))
                .accessibilityIdentifier("groceries.line.ticked")
        case .goneMeanwhile:
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdGroceryCopy.offTheListNow), detail: Text(HouseholdGroceryCopy.takenOffMeanwhile))
                .accessibilityIdentifier("groceries.line.gone")
        case .done, .refused: EmptyView()
        }
    }

    @ViewBuilder private var footer: some View {
        if meanwhile == .done {
            HouseholdJoinWideButton(title: Text("Save"), identifier: "groceries.line.save", action: save).disabled(trimmedName.isEmpty)
        } else {
            HouseholdJoinWideButton(title: Text(HouseholdGroceryCopy.putBackWithChange), isMain: false, identifier: "groceries.line.putBack") {
                finish(actions.putBackWithChange(line, edit))
            }
            .disabled(trimmedName.isEmpty)
            HouseholdJoinWideButton(title: Text(meanwhile == .tickedMeanwhile ? HouseholdGroceryCopy.leaveInBasket : HouseholdGroceryCopy.leaveItOff),
                                    identifier: "groceries.line.leave") { dismiss() }
        }
    }

    // MARK: - Saving

    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The line as the sheet says it now. A name or an amount nobody touched stays exactly as it was saved.
    private var edit: HouseholdGroceryEdit {
        var edit = HouseholdGroceryEdit(line)
        if trimmedName != HouseholdGroceryWording.name(line) { edit.name = String(trimmedName.prefix(HouseholdGroceryWording.maxNameCharacters)) }
        // R2: bounded by the line's rows.
        for (field, typed) in zip(fields, amounts) where typed != field.start {
            for item in field.items { edit.amounts[item] = HouseholdGroceryWording.amount(from: typed) }
        }
        edit.list = list
        return edit
    }

    private func save() {
        let edit = edit
        guard edit != HouseholdGroceryEdit(line) else { return dismiss() }
        finish(actions.save(line, edit))
    }

    private func finish(_ outcome: HouseholdGroceryChange) {
        // In one go with the answer: the board says that the line moved a moment later.
        if outcome == .done { closedAs = meanwhile }
        answer = outcome
        guard outcome == .done else { return }
        if list != line.list { moved(list) }
        dismiss()
    }
}

/// One dinner's amount: its name, and the amount in a small framed field at the end of the row.
private struct HouseholdGroceryAmountRow: View {
    let title: Text
    @Binding var amount: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8)
        HStack(spacing: 12) {
            title.font(FernletFramedFont.rowTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            TextField(text: $amount, prompt: .fieldPrompt(verbatim: "0")) { title }
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(WorldPalette.bark)
                .multilineTextAlignment(.center)
                .textFieldStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .frame(minWidth: 44, minHeight: 38)
                .padding(.horizontal, 6)
                .background(WorldPalette.paperLight, in: shape)
                .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
                .accessibilityIdentifier("groceries.line.dinnerAmount")
        }
        .padding(.vertical, 7)
    }
}
