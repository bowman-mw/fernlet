// HouseholdGroceryAddRow.swift
// Fernlet
//
// The bottom of the Groceries page (step 3c): the field that adds one thing, which list it goes to, and the share button. What
// is typed goes to the side that is lit. With most meals that is All to begin with; with the basics it is Me, unless what is
// typed is one of the basics. A side the person picks stays picked.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The field, All and Me, and Share.
struct HouseholdGroceryAddRow: View {
    let board: HouseholdGroceryBoard
    let actions: HouseholdGroceryActions
    let share: () -> Void
    /// Hears whether what was typed went on its list. What didn't stays in the field.
    let added: (HouseholdGroceryChange) -> Void
    @State private var text = ""
    /// The side the person picked; `nil` until they do.
    @State private var picked: HouseholdGroceryList?
    @FocusState private var isTyping: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let large = dynamicTypeSize.isAccessibilitySize
        let layout = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            field
            HStack(spacing: 8) {
                sides
                shareButton
            }
            .fixedSize(horizontal: !large, vertical: true)
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            WorldSpriteView(sprite: WorldSprites.plus, scale: 1.6)
            TextField(AddressedCopy.plain(HouseholdGroceryCopy.addSomething), text: $text,
                      prompt: .fieldPrompt(verbatim: AddressedCopy.plain(HouseholdGroceryCopy.addSomething)))
                .submitLabel(.done)
                .focused($isTyping)
                .onSubmit(add)
                .accessibilityIdentifier("groceries.add")
        }
        .sheetTextInput()
    }

    /// The side that is lit.
    private var side: HouseholdGroceryList {
        if let picked { return picked }
        guard board.sharing == .basics else { return .everyones }
        let names = HouseholdGroceryWording.basicNames(inField: text)
        return !names.isEmpty && actions.isBasic(names) ? .everyones : .mine
    }

    private var sides: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        return HStack(spacing: 0) {
            choice(.everyones, HouseholdGroceryCopy.all, spoken: HouseholdGroceryCopy.addToEveryones)
            choice(.mine, HouseholdGroceryCopy.me, spoken: HouseholdGroceryCopy.addToJustYou)
        }
        .background(WorldPalette.paperLight)
        .clipShape(shape)
        .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
        .accessibilityElement(children: .contain)
    }

    private func choice(_ list: HouseholdGroceryList, _ word: LocalizedStringResource, spoken: LocalizedStringResource) -> some View {
        let isOn = side == list
        return Button {
            FernletFeedback.system.play(.tick)
            picked = list
        } label: {
            Text(word)
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(isOn ? WorldPalette.onAccent : WorldPalette.bark)
                .padding(.horizontal, 11)
                .frame(minWidth: 44, minHeight: 46)
                .background(isOn ? WorldPalette.accent : WorldPalette.paperLight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(spoken))
        .accessibilityInputLabels([Text(word), Text(spoken)])
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("groceries.side.\(list.rawValue)")
    }

    private var shareButton: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        return Button(action: share) {
            WorldSpriteView(sprite: WorldSprites.share, scale: 2)
                .frame(width: 46, height: 46)
                .background(WorldPalette.paperLight, in: shape)
                .overlay(shape.strokeBorder(WorldPalette.ink, lineWidth: FernletFramedLook.frameWidth))
                .background { shape.fill(WorldPalette.ink.opacity(0.25)).offset(y: 2) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(HouseholdGroceryList.allCases.allSatisfy { board.shelf.open($0).isEmpty })
        .accessibilityLabel(Text("Share"))
        .accessibilityIdentifier("groceries.share")
    }

    /// Puts what was typed on the list, and keeps the keyboard for the next thing.
    private func add() {
        guard let typed = HouseholdGroceryWording.typed(text) else { return }
        let thing = HouseholdGroceryNew(name: typed.name, amount: typed.amount, matchNames: HouseholdGroceryWording.basicNames(inField: text))
        let outcome = actions.addTyped(thing, side)
        added(outcome)
        isTyping = true
        guard outcome != .refused else { return }
        FernletFeedback.system.play(.tick)
        text = ""
    }
}
