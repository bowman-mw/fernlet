// HouseholdGroceryBasketSheet.swift
// Fernlet
//
// In the basket (step 3c): what is ticked, each a tap away from being back on the list, and Carry it in now, which empties the
// basket for everyone and leaves what isn't ticked on the list. After a basket was carried in, the same sheet shows what was in
// it until the Groceries page is left ("Put something back").

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet.
struct HouseholdGroceryBasketSheet: View {
    var store: FernletStore
    let list: HouseholdGroceryList
    /// Whether it shows what was carried in, instead of what is in the basket now.
    let showsCarried: Bool
    @State private var showsAll = false
    @Environment(\.dismiss) private var dismiss

    /// How many rows show before "3 more".
    static let shortCount = 5

    private var board: HouseholdGroceryBoard { store.household.groceries }
    private var actions: HouseholdGroceryActions { store.household.groceryActions }
    private var lines: [HouseholdGroceryLine] { showsCarried ? board.carried[list]?.lines ?? [] : board.shelf.basket(list) }

    var body: some View {
        let lines = lines
        // Six rows are drawn rather than five and "1 more".
        let count = showsAll || lines.count <= Self.shortCount + 1 ? lines.count : Self.shortCount
        HouseholdJoinSheetBody(pinsFooter: true) {
            if board.mayWrite { HouseholdJoinBodyText(text: Text(HouseholdGroceryCopy.tapToPutBack)) }
            FernletFramedSection {
                // R2: bounded by the rows a household holds.
                ForEach(lines.prefix(count)) { row($0) }
                if count < lines.count {
                    Button { showsAll = true } label: {
                        HStack(spacing: 8) {
                            HouseholdJoinRowWords(title: Text(HouseholdRecipeCopy.putInMoreRows(lines.count - count)), bold: false)
                            WorldSpriteView(sprite: WorldSprites.chevD, scale: 2)
                        }
                    }
                    .buttonStyle(FernletRowButtonStyle(showsChevron: false))
                    .accessibilityIdentifier("groceries.basket.more")
                }
            }
        } footer: {
            if !showsCarried, board.mayWrite { footer }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdGroceryCopy.inTheBasket), onDone: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("groceries.basketSheet")
        // Nothing in it any more: put back, or carried in by somebody.
        .onChange(of: lines.isEmpty, initial: true) { _, isEmpty in if isEmpty { dismiss() } }
    }

    @ViewBuilder private func row(_ line: HouseholdGroceryLine) -> some View {
        if board.mayWrite {
            Button {
                FernletFeedback.system.play(.tick)
                actions.putBack(line)
            } label: { HouseholdGroceryBasketLine(line: line, showsPutBack: true) }
                .buttonStyle(FernletRowButtonStyle(showsChevron: false))
                .accessibilityLabel(Text(verbatim: spoken(line)))
                .accessibilityInputLabels([Text(verbatim: HouseholdGroceryWording.name(line))])
                .accessibilityIdentifier("groceries.basket.line")
        } else {
            HouseholdGroceryBasketLine(line: line, showsPutBack: false).padding(.vertical, 9).accessibilityElement(children: .combine)
        }
    }

    /// "Ground turkey, 1 lb, Put back".
    private func spoken(_ line: HouseholdGroceryLine) -> String {
        [HouseholdGroceryWording.name(line), HouseholdGroceryWording.amount(line.amount), AddressedCopy.plain(HouseholdGroceryCopy.putBack)]
            .compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder private var footer: some View {
        let left = board.shelf.open(list)
        if left.count == 1, let one = left.first {
            HouseholdJoinNoteText(text: Text(HouseholdGroceryCopy.staysOnTheList(HouseholdGroceryWording.name(one)))).accessibilityIdentifier("groceries.basket.note")
        } else if list == .everyones {
            HouseholdJoinNoteText(text: Text(HouseholdGroceryCopy.emptiesForEveryone)).accessibilityIdentifier("groceries.basket.note")
        }
        Button {
            actions.carryIn(list, lines)
            FernletFeedback.system.play(.done)
            dismiss()
        } label: {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.basket, scale: 2)
                Text(HouseholdGroceryCopy.carryItIn).fernletWrappingText().multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.primary))
        .accessibilityIdentifier("groceries.basket.carry")
    }
}

/// One thing of the basket (`bkRow`): its icon, name, amount, and Put back.
private struct HouseholdGroceryBasketLine: View {
    let line: HouseholdGroceryLine
    let showsPutBack: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let name = HouseholdGroceryWording.name(line)
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HouseholdJoinIconTile(sprite: HouseholdGroceryWording.sprite(line.name))
            WholeWordsStack(alignment: .center, spacing: 12, stackSpacing: 4, stacks: dynamicTypeSize.isAccessibilitySize) {
                Text(verbatim: name).font(FernletFramedFont.rowTitle).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .keepsWholeWords(name, font: FernletFramedFont.rowTitle)
                if let amount = HouseholdGroceryWording.amount(line.amount) {
                    Text(verbatim: amount).font(FernletFramedFont.rowValue).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
                if showsPutBack {
                    Text(HouseholdGroceryCopy.putBack).font(FernletFramedFont.buttonSmall).foregroundStyle(WorldPalette.mossInk).fernletWrappingText()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Share as text: which of the two lists, the text as it will be sent, and the system's share sheet.
struct HouseholdGroceryShareSheet: View {
    let board: HouseholdGroceryBoard
    @State private var lists: Set<HouseholdGroceryList>
    @Environment(\.dismiss) private var dismiss

    /// Starts with Everyone's, or with Just you when there is nothing else.
    init(board: HouseholdGroceryBoard) {
        self.board = board
        _lists = State(initialValue: [board.shelf.everyones.isEmpty ? .mine : .everyones])
    }

    private var lines: [HouseholdGroceryLine] { HouseholdGroceryList.allCases.filter(lists.contains).flatMap(board.shelf.open) }

    var body: some View {
        let text = HouseholdGroceryWording.text(lines)
        HouseholdJoinSheetBody(pinsFooter: true) {
            HouseholdJoinBodyText(text: Text(HouseholdGroceryCopy.shareLine))
            FernletFramedSection {
                if !board.shelf.everyones.isEmpty { choice(.everyones, HouseholdGroceryCopy.everyones(board.shelf.everyones.count)) }
                if !board.shelf.mine.isEmpty { choice(.mine, HouseholdGroceryCopy.justYou(board.shelf.mine.count)) }
            }
            FernletCard {
                Text(verbatim: text)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .lineSpacing(6)
                    .fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("groceries.share.text")
            }
        } footer: {
            ShareLink(item: text) {
                HStack(spacing: 8) {
                    WorldSpriteView(sprite: WorldSprites.share, scale: 2, tint: WorldPalette.onAccent)
                    Text("Share shopping list").fernletWrappingText().multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.primary))
            .disabled(lines.isEmpty)
            .accessibilityIdentifier("groceries.share.go")
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdGroceryCopy.shareAsText), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("groceries.shareSheet")
    }

    private func choice(_ list: HouseholdGroceryList, _ title: LocalizedStringResource) -> some View {
        let isOn = lists.contains(list)
        return Button {
            FernletFeedback.system.play(.tick)
            if isOn { lists.remove(list) } else { lists.insert(list) }
        } label: {
            HStack(spacing: 12) {
                HouseholdJoinTickBox(isOn: isOn)
                HouseholdJoinRowWords(title: Text(title), bold: false)
            }
        }
        .buttonStyle(FernletRowButtonStyle(showsChevron: false))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("groceries.share.\(list.rawValue)")
    }
}
