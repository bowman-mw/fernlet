//
//  RecipePortionMenu.swift
//  Fernlet
//
//  Ingredient-search round F4b (Docs/Ingredient-Search-Deep-Research-2026-09-29.md §6.3 Rung A, §8 F4b;
//  owner decision 2026-09-30): the recipe editor's per-food amount menu. A bound ingredient's unit menu
//  lists what the food itself says one of something weighs — "1 medium (118 g)", "1 cup, sliced
//  (150 g)" — then a USDA typical size where the food states none (badged as an estimate the person
//  may correct), then the units that convert. Units that cannot convert are hidden. Every rule behind
//  the list lives in `RecipePortionPicker`; this file is the SwiftUI half.
//

import FernletLook
import SwiftUI
import FernletDomainModel

#if canImport(UIKit)
import FernletUI
#endif

/// The unit menu of a recipe ingredient row bound to a catalog food: the paper menu (`FernletMenu`)
/// with one row per choice in `RecipePortionPicker/Choices`, the held one checked, sectioned into the
/// food's own portions, the person's own sizes, USDA typical sizes (estimates) and units.
///
/// The row holds a choice one of two ways (`ManualRecipeIngredientInput/portion`): a unit — including
/// a portion that is one of a unit, such as a banana's "medium" for "each", held as that unit so the
/// line saves exactly as a typed "1 each" always has — or a named portion, whose amount is saved as its
/// grams. Where nothing on the menu counts, it also asks "How many grams is one?" (report §6.3 Rung E,
/// fix round 1), which ``RecipePortionAskGramsRow`` answers.
///
/// VoiceOver reads the control as "Unit" with the current choice as its value — "1 fruit (136 g),
/// USDA typical size, estimate" — as the `Picker` it replaced did (fix round 1).
struct RecipePortionMenu: View {
    @Binding var ingredient: ManualRecipeIngredientInput
    let choices: RecipePortionPicker.Choices
    /// The label the editor is asking the grams of (Rung E), or nil.
    @Binding var askingGramsFor: String?

    var body: some View {
        FernletMenu {
            for section in sections {
                FernletMenuSection(header(for: section.source)) {
                    for option in section.options {
                        FernletMenuButton(RecipePortionMenuItem.title(for: option),
                                          isSelected: option.id == selection.wrappedValue) {
                            selection.wrappedValue = option.id
                        }
                    }
                }
            }
            if offersGramsForOne {
                FernletMenuSection {
                    FernletMenuButton("How many grams is one?", identifier: "recipeIngredient.askGramsForOne") {
                        askingGramsFor = RecipePortionPicker.gramsForOneLabel
                    } icon: {
                        WorldSpriteView(sprite: WorldStampArt.weight, scale: 2)
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                RecipePortionMenuLabel(option: currentOption, count: ingredient.quantity)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
            }
            .font(.fernlet(.label))
            .foregroundStyle(Color.moss)
            .frame(minHeight: 44)
        }
        .accessibilityLabel("Unit")
        .accessibilityValue(RecipePortionMenuItem.spokenValue(for: currentOption, heldUnit: ingredient.unit))
        .accessibilityIdentifier("recipeIngredient.unit")
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A section's heading: typical sizes and the person's own sizes have one, the others none.
    private func header(for source: RecipePortionOption.Source) -> Text? {
        switch source {
        case .typicalSize: return Text("USDA typical size, estimate")
        case .agreedSize: return Text("Rough estimate")
        case .personal: return Text("Your size")
        case .unit, .usdaPortion: return nil
        }
    }

    /// Rung E: nothing on the menu counts, and the row is not already counted in the person's own size.
    private var offersGramsForOne: Bool {
        choices.asksGramsForOne && ingredient.portion?.source != .personal
    }

    /// The options in menu order, plus the row's current choice when the menu no longer lists it (a
    /// unit a legacy line was typed in that cannot convert) so the picker always shows what is held.
    private var options: [RecipePortionOption] {
        guard let current = currentOption, !choices.options.contains(current) else { return choices.options }
        return choices.options + [current]
    }

    /// The options grouped by where their weight comes from, in menu order.
    private var sections: [RecipePortionMenuSection] {
        let order: [RecipePortionOption.Source] = [.usdaPortion, .personal, .typicalSize, .agreedSize, .unit]
        return order.compactMap { source in
            let matching = options.filter { $0.source == source }
            return matching.isEmpty ? nil : RecipePortionMenuSection(source: source, options: matching)
        }
    }

    /// The option the row holds: its named portion, else the option shown for its unit.
    private var currentOption: RecipePortionOption? {
        if let portion = ingredient.portion { return portion }
        guard let unit = RecipeUnit.normalized(ingredient.unit) else { return nil }
        return choices.option(for: unit) ?? RecipePortionOption(unit: unit)
    }

    private var selection: Binding<String> {
        Binding(
            get: { currentOption?.id ?? "" },
            set: { choose($0) }
        )
    }

    /// Applies a menu pick: a unit, or a portion that is one of a unit, is held as that unit; any other
    /// named portion is held as the portion (its amount counted in it, saved as grams). The amount is
    /// carried over by ``RecipePortionPicker/quantity(afterChoosing:standingIn:from:unit:portion:heldGramsPerOne:)``,
    /// which keeps a count's weight when a mass unit is picked. A pick ends any Rung E question.
    private func choose(_ id: String) {
        guard let option = options.first(where: { $0.id == id }), option != currentOption else { return }
        let standIn = choices.unit(standingIn: option)
        askingGramsFor = nil
        ingredient.quantity = RecipePortionPicker.quantity(
            afterChoosing: option, standingIn: standIn, from: ingredient.quantity, unit: ingredient.unit,
            portion: ingredient.portion,
            heldGramsPerOne: choices.gramsPerOne(heldAs: ingredient.unit, portion: ingredient.portion)
        )
        if let unit = option.unit ?? standIn {
            ingredient.portion = nil
            ingredient.unit = unit.rawValue
        } else {
            ingredient.portion = option
            ingredient.unit = RecipeUnit.gram.rawValue
        }
    }
}

/// One section of ``RecipePortionMenu``: the options whose weight comes from one source.
struct RecipePortionMenuSection: Identifiable {
    /// Where the section's weights come from.
    let source: RecipePortionOption.Source
    /// The section's options, in menu order.
    let options: [RecipePortionOption]

    var id: RecipePortionOption.Source { source }
}

/// One menu item: a unit by its name, a named portion as one of it with its grams — "1 medium
/// (118 g)". The portion words are USDA's (or a curated token), drawn in the app's language
/// (`RecipePortionWords`).
struct RecipePortionMenuItem: View {
    let option: RecipePortionOption

    var body: some View {
        Self.title(for: option)
    }

    /// The item's words as a `Text`, for a row of the paper menu. An option with neither a unit nor
    /// grams has no words.
    static func title(for option: RecipePortionOption) -> Text {
        if let unit = option.unit { return Text(unit.label) }
        guard let grams = option.gramsPerOne else { return Text(verbatim: "") }
        let one = RecipePortionWords.shown(option.label, count: 1)
        return Text("1 \(one) (\(grams, format: .number.precision(.fractionLength(0...1))) g)")
    }

    /// What VoiceOver reads as the closed menu's value (fix round 1, findings s2-C-F4B-C5 and
    /// s2-L-F4b-DT-4): the unit's name, or one of the portion with its grams — and, for a typical size,
    /// an agreed size or the person's own, which it is, since the badge beneath is a separate element. A unit the menu
    /// does not know (a legacy line's own word) is read as saved.
    static func spokenValue(for option: RecipePortionOption?, heldUnit: String) -> Text {
        guard let option else { return Text(verbatim: heldUnit) }
        if let unit = option.unit { return Text(unit.label) }
        let one = RecipePortionWords.shown(option.label, count: 1)
        guard let grams = option.gramsPerOne else { return Text(verbatim: one) }
        let rounded = grams.formatted(.number.precision(.fractionLength(0...1)))
        switch option.source {
        case .typicalSize: return Text("1 \(one) (\(rounded) g), USDA typical size, estimate")
        case .personal: return Text("1 \(one) (\(rounded) g), your size")
        case .agreedSize:
            return Text("1 \(one) (\(rounded) g), rough estimate",
                        comment: "VoiceOver: a recipe ingredient counted by a weight that is an estimate: the portion's name, its grams")
        case .unit, .usdaPortion: return Text("1 \(one) (\(rounded) g)")
        }
    }
}

/// The menu's closed label: the unit's name, or the portion's words ("medium", "cup, sliced").
struct RecipePortionMenuLabel: View {
    let option: RecipePortionOption?
    /// The amount beside it, so that the portion's noun agrees.
    let count: Double

    var body: some View {
        if let unit = option?.unit {
            Text(unit.label)
        } else if let option {
            Text(verbatim: RecipePortionWords.shown(option.label, count: count))
        } else {
            Text("Unit")
        }
    }
}

/// Beneath the menu when the row is counted in a USDA typical size, an agreed size or the person's own size: the
/// badge that says which, and the grams one weighs, which the person may correct. A corrected typical or agreed
/// size becomes the person's own size for that food, remembered when the recipe is saved
/// (``RecipePortionGramsMemory``).
struct RecipePortionGramsRow: View {
    @Binding var ingredient: ManualRecipeIngredientInput

    var body: some View {
        if let portion = ingredient.portion, portion.hasEditableGrams {
            let one = RecipePortionWords.shown(portion.label, count: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text(badge(of: portion.source))
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.slate)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.parchment, in: Capsule())
                    .accessibilityIdentifier("recipeIngredient.portionBadge")
                HStack(spacing: 8) {
                    Text("1 \(one) =")
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.bark)
                    TextField("Grams", value: grams, format: .number, prompt: .fieldPrompt("Grams"))
                        .keyboardType(.decimalPad)
                        .font(.fernlet(.label))
                        .frame(maxWidth: 80, minHeight: 44)
                        .accessibilityLabel("Grams in one \(one)")
                        .accessibilityIdentifier("recipeIngredient.portionGrams")
                    Text("g")
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.slate)
                }
            }
        }
    }

    /// The badge of a size: whose it is, or that it is an estimate.
    private func badge(of source: RecipePortionOption.Source) -> LocalizedStringKey {
        switch source {
        case .agreedSize: "Rough estimate"
        case .personal: "Your size"
        case .typicalSize, .unit, .usdaPortion: "USDA typical size, estimate"
        }
    }

    /// The grams one weighs; an edit that changes them makes the portion the person's own size. A
    /// value that is not a usable weight is ignored.
    private var grams: Binding<Double> {
        Binding(
            get: { ingredient.portion?.gramsPerOne ?? 0 },
            set: { newValue in
                guard let portion = ingredient.portion, newValue.isFinite, newValue > 0,
                      newValue <= RecipeConversionLimits.maxGrams,
                      abs(newValue - (portion.gramsPerOne ?? 0)) > 0.0001 else { return }
                ingredient.portion = RecipePortionOption(source: .personal, label: portion.label,
                                                         gramsPerOne: newValue, dimension: portion.dimension)
            }
        )
    }
}

/// The note beneath a SAVED recipe line whose household amount is a curated USDA typical size (fix
/// round 1, finding s2-L-F4b-DT-2): the recipe page and cooking mode keep the editor's "USDA typical
/// size, estimate" badge, so "1 fruit (136 g)" of a Hass avocado never reads like the food's own USDA
/// portion. Worked out when the line is shown (`RecipeIngredient/isTypicalSizeEstimate(using:)`); the
/// saved line itself is unchanged.
struct RecipeTypicalSizeEstimateNote: View {
    var body: some View {
        Text("USDA typical size, estimate")
            .font(.fernlet(.labelSmall))
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
            .accessibilityIdentifier("recipe.ingredient.typicalSizeEstimate")
    }
}

/// The note beneath a SAVED recipe line counted by an agreed weight (a head of garlic, a can of beans, 2026-12-03),
/// worked out when the line is shown (`RecipeIngredient/isAgreedSizeEstimate(using:)`).
struct RecipeAgreedSizeEstimateNote: View {
    var body: some View {
        Text("Rough estimate")
            .font(.fernlet(.labelSmall))
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
            .accessibilityIdentifier("recipe.ingredient.agreedSizeEstimate")
    }
}

/// Which estimate note a saved recipe line shows, on the recipe page and in cooking mode.
enum RecipeSizeEstimate {
    /// The note on a line whose household amount is a USDA typical size or an agreed weight; nil on the food's own portion.
    @MainActor static func note(for ingredient: RecipeIngredient, of item: FoodItem?) -> AnyView? {
        guard let item else { return nil }
        if ingredient.isTypicalSizeEstimate(using: item) { return AnyView(RecipeTypicalSizeEstimateNote()) }
        return ingredient.isAgreedSizeEstimate(using: item) ? AnyView(RecipeAgreedSizeEstimateNote()) : nil
    }
}

/// Report §6.3 Rung E (fix round 1, findings s2-C-F4B-C6 and s2-L-F4b-DT-5): "How many grams is
/// one?" — where a food states nothing to count, or a line's unit does not convert, the person says what
/// one weighs. The row is then counted in that size as their own ("1 item = 150 g"), and the recipe's
/// save remembers it for the food (``RecipePortionGramsMemory``), so the next recipe offers it under
/// "Your size". Nothing changes until the person finishes typing a usable weight — the answer is read
/// when the field loses focus or is submitted, never per keystroke (typing "150" must not count "1").
struct RecipePortionAskGramsRow: View {
    @Binding var ingredient: ManualRecipeIngredientInput
    /// The label being asked about, or nil when the row is not asking.
    @Binding var askingGramsFor: String?
    /// The typed grams, applied when the field is left with a usable weight.
    @State private var grams: Double?
    /// Whether the grams field has focus; leaving it applies the answer.
    @FocusState private var isEditing: Bool

    var body: some View {
        if let label = askingGramsFor {
            let one = RecipePortionWords.shown(label, count: 1)
            VStack(alignment: .leading, spacing: 6) {
                Text("How many grams is one?")
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.slate)
                HStack(spacing: 8) {
                    Text("1 \(one) =")
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.bark)
                    TextField("Grams", value: $grams, format: .number, prompt: .fieldPrompt("Grams"))
                        .keyboardType(.decimalPad)
                        .font(.fernlet(.label))
                        .frame(maxWidth: 80, minHeight: 44)
                        .focused($isEditing)
                        .onSubmit { apply(grams, label: label) }
                        .accessibilityLabel("Grams in one \(one)")
                        .accessibilityIdentifier("recipeIngredient.askGrams")
                    Text("g")
                        .font(.fernlet(.bodySmall))
                        .foregroundStyle(Color.slate)
                    Button("Cancel") {
                        grams = nil
                        askingGramsFor = nil
                    }
                        .buttonStyle(.plain)
                        .font(.fernlet(.label))
                        .foregroundStyle(Color.moss)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .onChange(of: isEditing) { _, editing in
                if !editing { apply(grams, label: label) }
            }
        }
    }

    /// Counts the row in the person's own size once `typed` is a usable weight: one of it, from a mass
    /// or serving amount; the same count, from a count or volume ("2 cup" stays two cups).
    private func apply(_ typed: Double?, label: String) {
        guard let typed, typed.isFinite, typed > 0, typed <= RecipeConversionLimits.maxGrams else { return }
        let size = RecipePortionOption(source: .personal, label: label, gramsPerOne: typed,
                                       dimension: RecipePortionOption.dimension(ofLabel: label))
        ingredient.quantity = RecipePortionPicker.quantity(
            afterChoosing: size, standingIn: nil, from: ingredient.quantity, unit: ingredient.unit,
            portion: ingredient.portion, heldGramsPerOne: nil
        )
        ingredient.portion = size
        ingredient.unit = RecipeUnit.gram.rawValue
        askingGramsFor = nil
        grams = nil
    }
}

/// The "Counted as …" caption under a recipe line whose amount is saved as grams beside a household
/// choice (F4a, F4b): "Counted as 2 eggs (100.6 g)", "Counted as 2 cups, sliced (300 g)", "Counted as 2
/// medium (236 g)". The noun agrees with the count through automatic grammar agreement
/// (`^[…](inflect: true)`) where the label ends in one; a size word stays as it is — "2 medium", never
/// "2 mediums" (`RecipeHouseholdMeasure/headTakesPlural`).
enum RecipeHouseholdCaption {
    /// The caption for a SAVED line (`RecipeIngredient/savingHouseholdAsGrams(using:)`), or nil when
    /// the line is not grams beside a household choice.
    static func caption(for line: RecipeIngredient, locale: Locale = .autoupdatingCurrent) -> AttributedString? {
        guard let measure = line.householdMeasure, measure.isValid, RecipeUnit.normalized(line.unit) == .gram,
              line.quantity.isFinite, line.quantity > 0 else { return nil }
        let count = line.quantity / measure.gramsPerUnit
        let grams = line.quantity
        // A language with a word of its own has it already agreeing with the count.
        let translated = RecipePortionWords.translated(measure.label, count: count)
        let head = translated ?? measure.labelHead
        let qualifier = translated == nil ? measure.labelQualifier : ""
        guard translated == nil, measure.headTakesPlural else {
            return AttributedString(
                localized: "Counted as \(count, format: .number.precision(.fractionLength(0...2))) \(head)\(qualifier) (\(grams, format: .number.precision(.fractionLength(0...1))) g)",
                locale: locale
            )
        }
        return AttributedString(
            localized: "Counted as ^[\(count, format: .number.precision(.fractionLength(0...2))) \(head)](inflect: true)\(qualifier) (\(grams, format: .number.precision(.fractionLength(0...1))) g)",
            locale: locale
        )
    }
}
