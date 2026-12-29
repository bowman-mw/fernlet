// HouseholdPetLookChoices.swift
// Fernlet
//
// The tabs of a pet's look and each tab's choices (step 4b; `q3` to `q5`): chips for the kind, the coat's pattern, the ears and the
// size; swatches for the coat's two colours, the eyes and the collar. The chosen chip is moss; the chosen swatch has a moss ring.
// Every chip and swatch is one VoiceOver stop, read by name with selected or not, 44 points at least.

import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The tabs, wrapping as the drawing's do.
struct HouseholdPetLookTabs: View {
    let kind: HouseholdPetKind
    let open: HouseholdPetLookTab
    let choose: (HouseholdPetLookTab) -> Void

    var body: some View {
        PassportFlowLayout(spacing: 8, lineSpacing: 8) {
            // R2: six tabs.
            ForEach(HouseholdPetLookTab.tabs(for: kind), id: \.self) { tab in
                Button { choose(tab) } label: { Text(tab.words) }
                    .buttonStyle(ChipButtonStyle(selected: tab == open))
                    .accessibilityIdentifier("household.pets.look.tab.\(tab)")
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// The open tab's choices.
struct HouseholdPetLookChoices: View {
    let editing: HouseholdPetLookEditing
    let change: ((inout HouseholdPetLook) -> Void) -> Void

    private var look: HouseholdPetLook { editing.look }

    var body: some View {
        switch editing.tab {
        case .kind:
            chips(HouseholdPetKind.allCases, chosen: look.kind, words: { HouseholdPetsCopy.kind($0) }) { kind in change { $0.kind = kind } }
        case .coat:
            coat
        case .ears:
            chips(HouseholdPetEars.allCases, chosen: look.ears, words: { HouseholdPetLookCopy.ears($0) }) { ears in change { $0.ears = ears } }
        case .eyes:
            HouseholdPetSwatches(title: HouseholdPetLookCopy.eyes, swatches: HouseholdPetSprites.eyes, chosen: look.eyes, id: "eyes") { index in
                change { $0.eyes = index }
            }
        case .collar:
            collar
        case .size:
            VStack(alignment: .leading, spacing: 8) {
                heading(HouseholdPetLookCopy.size)
                chips(HouseholdPetSize.allCases, chosen: look.size, words: { HouseholdPetLookCopy.size($0) }) { size in change { $0.size = size } }
            }
        }
    }

    /// Pattern, Main color, Second color.
    private var coat: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                heading(HouseholdPetLookCopy.pattern)
                chips(HouseholdPetCoat.coats(for: look.kind), chosen: look.coat, words: { HouseholdPetLookCopy.coat($0) }) { coat in
                    change { $0.coat = coat }
                }
            }
            HouseholdPetSwatches(title: HouseholdPetLookCopy.mainColor, swatches: HouseholdPetSprites.mainSwatches(look.kind), chosen: look.main,
                                 id: "main") { index in change { $0.main = index } }
            HouseholdPetSwatches(title: HouseholdPetLookCopy.secondColor, swatches: HouseholdPetSprites.secondSwatches(look.kind),
                                 chosen: look.second, id: "second") { index in change { $0.second = index } }
        }
    }

    /// No collar, then its colours.
    private var collar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { change { $0.collar = 0 } } label: { Text(HouseholdPetLookCopy.noCollar) }
                .buttonStyle(ChipButtonStyle(selected: look.collar == 0))
                .accessibilityIdentifier("household.pets.look.collar.none")
            HouseholdPetSwatches(title: HouseholdPetLookCopy.collar, swatches: HouseholdPetSprites.collars, chosen: look.collar - 1, id: "collar") { index in
                change { $0.collar = index + 1 }
            }
        }
    }

    private func heading(_ words: LocalizedStringResource) -> some View {
        HouseholdPetLookHeading(words: words)
    }

    private func chips<Choice: Hashable>(_ choices: [Choice], chosen: Choice?, words: @escaping (Choice) -> LocalizedStringResource,
                                         pick: @escaping (Choice) -> Void) -> some View {
        PassportFlowLayout(spacing: 8, lineSpacing: 8) {
            // R2: at most four choices.
            ForEach(choices, id: \.self) { choice in
                Button { pick(choice) } label: { Text(words(choice)) }
                    .buttonStyle(ChipButtonStyle(selected: choice == chosen))
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A heading over choices (`rt bold`).
struct HouseholdPetLookHeading: View {
    let words: LocalizedStringResource
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Text(words)
            .font(FernletFramedFont.bodyBold)
            .foregroundStyle(look?.text ?? WorldPalette.bark)
            .fernletWrappingText()
            .accessibilityAddTraits(.isHeader)
    }
}

/// A row of colour swatches under their heading.
struct HouseholdPetSwatches: View {
    let title: LocalizedStringResource
    let swatches: [HouseholdPetSwatch]
    /// The chosen one's number; out of range chooses none.
    let chosen: Int
    /// For the accessibility identifiers.
    let id: String
    let pick: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HouseholdPetLookHeading(words: title)
            PassportFlowLayout(spacing: 8, lineSpacing: 8) {
                // R2: at most six swatches.
                ForEach(swatches.indices, id: \.self) { index in
                    HouseholdPetSwatchButton(swatch: swatches[index], isChosen: index == chosen) { pick(index) }
                        .accessibilityIdentifier("household.pets.look.\(id).\(index)")
                }
            }
        }
    }
}

/// One swatch: 40 points square in a 44-point target, a moss ring when chosen; read as its colour's name.
private struct HouseholdPetSwatchButton: View {
    let swatch: HouseholdPetSwatch
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(WorldPalette.rgb(swatch.colour))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(WorldPalette.ink, lineWidth: 2))
                .frame(width: 40, height: 40)
                .padding(3)
                .overlay {
                    if isChosen { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(WorldPalette.mossInk, lineWidth: 3) }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(swatch.name))
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
    }
}
