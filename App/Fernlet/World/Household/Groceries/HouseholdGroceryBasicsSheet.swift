// HouseholdGroceryBasicsSheet.swift
// Fernlet
//
// What are the basics? (step 3c): the things a household that shares the basics buys for everyone. Only names: there is no
// stock to keep up. Anyone here adds one or takes one off, for everyone, at once. Opened from the list and from the household's
// setting, and there only while the household shares the basics.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet.
struct HouseholdGroceryBasicsSheet: View {
    var store: FernletStore
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    private var board: HouseholdGroceryBoard { store.household.groceries }
    private var actions: HouseholdGroceryActions { store.household.groceryActions }

    var body: some View {
        let basics = board.shelf.basics, suggestions = HouseholdGroceryWording.suggestions(beside: basics)
        HouseholdJoinSheetBody(pinsFooter: true) {
            HouseholdJoinBodyText(text: Text(HouseholdGroceryCopy.basicsLine))
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(Text(HouseholdGroceryCopy.householdsBasics(board.household, count: basics.count)))
                if basics.isEmpty {
                    HouseholdJoinNoteText(text: Text(HouseholdGroceryCopy.noneYet)).accessibilityIdentifier("groceries.basics.none")
                } else {
                    // R2: bounded by the basics a household holds.
                    FlowLayout(spacing: 8) { ForEach(basics) { held($0) } }
                }
            }
            if !suggestions.isEmpty, board.mayWrite {
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(Text(HouseholdGroceryCopy.tapToAdd))
                    FlowLayout(spacing: 8) { ForEach(suggestions) { offered($0) } }
                }
            }
            if board.mayWrite { field }
        } footer: {
            HouseholdJoinNoteText(text: Text(HouseholdGroceryCopy.onlyNames))
            HouseholdJoinWideButton(title: Text("Done"), identifier: "groceries.basics.done") {
                add(text)
                dismiss()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { SheetHeader(title: Text(HouseholdGroceryCopy.whatAreTheBasics)) }
        .fernletSheet()
        .keyboardDoneToolbar()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("groceries.basicsSheet")
        .onChange(of: board.isOn) { _, isOn in if !isOn { dismiss() } }
    }

    /// One that is in: a tap takes it off. "Milk, a basic" to VoiceOver.
    private func held(_ basic: HouseholdGroceryBasic) -> some View {
        let name = HouseholdGroceryWording.basic(basic)
        return Button {
            FernletFeedback.system.play(.tick)
            actions.removeBasic(basic)
        } label: { HouseholdGroceryChip(name: name, isIn: true) }
            .buttonStyle(.plain)
            .disabled(!board.mayWrite)
            .accessibilityLabel(Text(verbatim: [name, AddressedCopy.plain(HouseholdGroceryCopy.aBasic)].joined(separator: ", ")))
            .accessibilityInputLabels([Text(verbatim: name)])
            .accessibilityIdentifier("groceries.basics.held")
    }

    /// One that is suggested: a tap adds it, under its frozen name.
    private func offered(_ suggestion: HouseholdGrocerySuggestion) -> some View {
        Button {
            FernletFeedback.system.play(.tick)
            actions.addBasic(suggestion.token)
        } label: { HouseholdGroceryChip(name: suggestion.word, isIn: false) }
            .buttonStyle(.plain)
            .accessibilityIdentifier("groceries.basics.offered")
    }

    private var field: some View {
        HStack(spacing: 9) {
            WorldSpriteView(sprite: WorldSprites.plus, scale: 1.6)
            TextField(AddressedCopy.plain(HouseholdGroceryCopy.somethingElse), text: $text,
                      prompt: .fieldPrompt(verbatim: AddressedCopy.plain(HouseholdGroceryCopy.somethingElse)))
                .submitLabel(.done)
                .onSubmit { add(text) }
                .accessibilityIdentifier("groceries.basics.field")
        }
        .sheetTextInput()
    }

    /// Adds what was typed; a suggestion typed by hand is added as that suggestion.
    private func add(_ typed: String) {
        let name = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).prefix(HouseholdGroceryWording.maxNameCharacters))
        guard !name.isEmpty, board.mayWrite else { return }
        actions.addBasic(HouseholdGroceryWording.basicNames(name).last ?? name)
        FernletFeedback.system.play(.tick)
        text = ""
    }
}

/// A basic's chip: on sage with a cross while it is in, dashed with a plus while it is offered.
private struct HouseholdGroceryChip: View {
    let name: String
    let isIn: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        HStack(spacing: 7) {
            WorldSpriteView(sprite: isIn ? WorldSprites.xx : WorldSprites.plus, scale: isIn ? 1.5 : 1.6)
            Text(verbatim: name).font(FernletFramedFont.buttonSmall).foregroundStyle(WorldPalette.bark).fernletWrappingText()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .frame(minHeight: 44)
        .background { if isIn { shape.fill(WorldPalette.sage) } }
        .overlay {
            shape.strokeBorder(WorldPalette.ink, style: StrokeStyle(lineWidth: FernletFramedLook.frameWidth, dash: isIn ? [] : [6, 5]))
        }
        .contentShape(shape)
    }
}

/// The row in How does Maple Street share food? that opens the basics: "The basics · 3", and which they are.
struct HouseholdGroceryBasicsRow: View {
    let basics: [HouseholdGroceryBasic]
    let open: () -> Void

    var body: some View {
        FernletFramedSection {
            Button(action: open) {
                AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
                    HouseholdJoinIconTile(sprite: HouseholdGrocerySprites.jar)
                    HouseholdJoinRowWords(title: Text(HouseholdGroceryCopy.basics(basics.count)), detail: HouseholdGroceryWording.list(basics).map { Text(verbatim: $0) })
                }
            }
            .buttonStyle(FernletRowButtonStyle())
            .accessibilityIdentifier("household.share.basicsRow")
        }
    }
}
