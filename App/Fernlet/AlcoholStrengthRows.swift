//
//  AlcoholStrengthRows.swift
//  Fernlet
//
//  The "Alcohol %" row (owner decision 2026-11-30, alcohol calories step two, choice 1B). A hand-made
//  drink had nowhere to say it has alcohol, so a typed beer counted about 60 of its 150 kcal. The
//  recipe editor's hand-typed row and the custom food editor now take the strength printed on the
//  bottle, behind a small "Add alcohol %" link so the three gram fields stay the default.
//
//  The rules (grams from percent and amount, which amounts can be measured, what a row shows) live in
//  `AlcoholStrength` in FernletDomainModel; this file is the SwiftUI half. Alcohol grams are never
//  drawn or spoken here: a row that carries alcohol says "Alcohol counted" and nothing more.
//

import SwiftUI
import FernletDomainModel
import FernletUI

/// The one sentence both editors show under the percent field, and speak with it.
enum AlcoholStrengthCopy {
    /// What the percent is and what it does. One literal, so the drawn line and the VoiceOver hint
    /// can never say different things.
    static var caption: Text {
        Text("The strength printed on the bottle or can. It adds to this food's calories and isn't shown anywhere else.")
    }
}

/// The small "Add alcohol %" link under the gram fields. A word link, not a button pill, so the three
/// fields stay the default and a food with no alcohol is not asked about it.
struct AddAlcoholPercentLink: View {
    /// Opens the percent field.
    var action: () -> Void

    var body: some View {
        Button("Add alcohol %", action: action)
            .buttonStyle(.plain)
            .font(.fernlet(.label))
            .foregroundStyle(Color.moss)
            .fernletTapTarget()
            // The link's own words are its name (Voice Control says what it sees); the hint is the
            // line the field will show, so a VoiceOver user knows what is being asked before opening it.
            .accessibilityHint(AlcoholStrengthCopy.caption)
            .accessibilityIdentifier("alcoholStrength.add")
    }
}

/// "Alcohol [5] %": the strength as printed on the bottle or can, typed as text so a decimal comma
/// works (`AlcoholStrength.percent(typed:locale:)` reads it by the gram fields' rule).
///
/// VoiceOver hears one element, "Alcohol percent", with the caption as its hint; the drawn word and
/// the "%" beside the field are the same information and are not read twice. At accessibility text
/// sizes the word goes above and the field takes the row, so neither clips.
struct AlcoholPercentField: View {
    @Binding var text: String
    /// The caller's focus flag, so it can open the keypad with the field and see it close.
    var focus: FocusState<Bool>.Binding
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                             : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text("Alcohol")
                .font(.fernlet(.label))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
                .accessibilityHidden(true)
            if !stacked { Spacer(minLength: 0) }
            field(wide: stacked)
        }
    }

    private func field(wide: Bool) -> some View {
        HStack(spacing: 6) {
            TextField("Alcohol percent", text: $text, prompt: .fieldPrompt(verbatim: "5"))
                .keyboardType(.decimalPad)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .textContentType(.none)
                .multilineTextAlignment(.trailing)
                .sheetTextInput()
                .frame(minWidth: 72, maxWidth: wide ? .infinity : 92)
                .focused(focus)
                .accessibilityHint(AlcoholStrengthCopy.caption)
                .accessibilityIdentifier("alcoholStrength.percent")
            Text(verbatim: "%")
                .font(.fernlet(.label))
                .foregroundStyle(Color.bark)
                .accessibilityHidden(true)
        }
    }
}

/// The line under the percent field, in the caller's caption type.
struct AlcoholStrengthCaption: View {
    var font: Font

    var body: some View {
        AlcoholStrengthCopy.caption
            .font(font)
            .foregroundStyle(Color.slate)
            .fernletWrappingText()
            .accessibilityIdentifier("alcoholStrength.caption")
    }
}

/// "Alcohol counted", with "Change" and "Remove": what a row that already carries alcohol shows.
///
/// It never shows the percent or the grams. The row stores whole grams, and a percent worked back
/// from them drifts (a 40 % shot would read 40.3 %), so the honest thing to say is that it counts.
struct AlcoholCountedRow: View {
    /// Opens the percent field empty; nil when the row's amount is not a volume or a weight, so a
    /// percent would have nothing to multiply.
    var change: (() -> Void)?
    /// Stops counting alcohol on the row.
    var remove: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                             : AnyLayout(HStackLayout(spacing: 16))
        layout {
            Text("Alcohol counted")
                .font(.fernlet(.label))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
                .accessibilityIdentifier("alcoholStrength.counted")
            if !stacked { Spacer(minLength: 0) }
            if let change {
                changeButton(change)
            }
            removeButton
        }
    }

    // "Change" and "Remove" alone are names other controls on the editor share ("Remove ingredient"),
    // so each says what it acts on, and Voice Control still takes the word drawn.
    private func changeButton(_ change: @escaping () -> Void) -> some View {
        Button("Change", action: change)
            .buttonStyle(.plain)
            .font(.fernlet(.label))
            .foregroundStyle(Color.moss)
            .fernletTapTarget()
            .accessibilityLabel("Change alcohol percent")
            .accessibilityInputLabels([Text("Change"), Text("Change alcohol percent")])
            .accessibilityIdentifier("alcoholStrength.change")
    }

    private var removeButton: some View {
        Button("Remove", action: remove)
            .buttonStyle(.plain)
            .font(.fernlet(.label))
            .foregroundStyle(Color.terracottaInk)
            .fernletTapTarget()
            .accessibilityLabel("Remove alcohol")
            .accessibilityInputLabels([Text("Remove"), Text("Remove alcohol")])
            .accessibilityIdentifier("alcoholStrength.remove")
    }
}

/// The hand-typed nutrition of an unbound recipe row: the gram fields it is given, and under them
/// the alcohol line (`AlcoholStrength.RowState`: nothing, the link, the percent field, or
/// "Alcohol counted").
///
/// It wraps the gram fields, not just the alcohol line, so its change handlers are always in the
/// hierarchy: while the percent field is open, a new amount or unit recounts the grams from the typed
/// percent, including when the amount passes through one that cannot be measured (typing "0.5"
/// passes through 0) and the field is out of sight for a moment.
///
/// The percent lives here as typed text and is gone when the row closes; the model stores grams only
/// (`ManualRecipeIngredientInput.alcohol`). A percent that is cleared or cannot be read puts back the
/// grams the row had when the field opened, so emptying the field undoes what was typed into it.
/// Shown only for an unbound row: a row bound to a catalog food reads that food's own alcohol.
struct RecipeManualNutritionFields<GramRows: View>: View {
    @Binding var ingredient: ManualRecipeIngredientInput
    let gramRows: GramRows
    /// True once the link or "Change" opened the percent field.
    @State private var isTypingPercent = false
    /// The strength as typed.
    @State private var percentText = ""
    /// The row's alcohol when the field opened: what an empty or unreadable percent leaves.
    @State private var gramsBeforeTyping = 0.0
    /// The grams this view last wrote. Any other value on the row was put there by someone else (a
    /// label scan replaces the row's numbers), and the field then closes to show what the row holds.
    @State private var gramsWrittenHere: Double?
    /// Set when the person opens the field, so only that opening takes the keyboard, never a field
    /// that comes back into sight while they type an amount.
    @State private var focusWhenShown = false
    @FocusState private var percentFocused: Bool

    init(ingredient: Binding<ManualRecipeIngredientInput>, @ViewBuilder gramRows: () -> GramRows) {
        _ingredient = ingredient
        self.gramRows = gramRows()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            gramRows
            alcoholLine
        }
        .onChange(of: percentText) { _, _ in countTypedPercent() }
        .onChange(of: ingredient.quantity) { _, _ in countTypedPercent() }
        .onChange(of: ingredient.unit) { _, _ in countTypedPercent() }
        .onChange(of: ingredient.alcohol) { _, grams in
            if isTypingPercent, grams != gramsWrittenHere { closeField() }
        }
        .onChange(of: percentFocused) { _, isFocused in
            // Left with nothing usable typed: back to what the row holds (the link, or "Alcohol counted").
            if !isFocused, typedPercent == nil { closeField() }
        }
    }

    @ViewBuilder private var alcoholLine: some View {
        switch ingredient.alcoholRowState(isTypingPercent: isTypingPercent) {
        case .hidden:
            EmptyView()
        case .offer:
            AddAlcoholPercentLink(action: { openField() })
        case .typing:
            percentEntry
        case .counted(let canChange):
            AlcoholCountedRow(change: changeAction(offered: canChange), remove: { removeAlcohol() })
        }
    }

    /// "Change" reopens the percent field; nil (no button) when the row's amount cannot be measured.
    private func changeAction(offered: Bool) -> (() -> Void)? {
        guard offered else { return nil }
        return { openField() }
    }

    private var percentEntry: some View {
        VStack(alignment: .leading, spacing: 6) {
            AlcoholPercentField(text: $percentText, focus: $percentFocused)
                .onAppear(perform: focusIfJustOpened)
            AlcoholStrengthCaption(font: .fernlet(.bodySmall))
        }
    }

    /// The typed strength, or nil while the field is empty or holds something that is not one.
    private var typedPercent: Double? {
        AlcoholStrength.percent(typed: percentText)
    }

    private func openField() {
        gramsBeforeTyping = ingredient.alcohol
        gramsWrittenHere = ingredient.alcohol
        percentText = ""
        focusWhenShown = true
        isTypingPercent = true
    }

    private func focusIfJustOpened() {
        guard focusWhenShown else { return }
        focusWhenShown = false
        percentFocused = true
    }

    private func closeField() {
        isTypingPercent = false
        focusWhenShown = false
        percentFocused = false
        percentText = ""
    }

    private func removeAlcohol() {
        closeField()
        ingredient.removeAlcohol()
    }

    /// Counts the typed percent against the row's amount as it now stands. Nothing happens while the
    /// field is closed or the amount cannot be measured: the row keeps the grams it has.
    private func countTypedPercent() {
        guard isTypingPercent, ingredient.canMeasureAlcohol else { return }
        var row = ingredient
        if let percent = typedPercent {
            row.setAlcohol(percent: percent)
        } else {
            row.alcohol = gramsBeforeTyping
        }
        gramsWrittenHere = row.alcohol
        if ingredient.alcohol != row.alcohol {
            ingredient.alcohol = row.alcohol
        }
    }
}

/// What the custom food editor holds while a person adds alcohol to a food: the two typed values
/// and the size's unit. View state only; the food stores grams (`grams`), never these.
///
/// That editor's food is fixed at "1 serving", which says nothing about volume, so it asks the drink's
/// size beside its strength. Both are needed before any alcohol is counted.
nonisolated struct CustomFoodAlcoholEntry: Equatable {
    /// True once "Add alcohol %" opened the two fields.
    var isAdding = false
    /// The strength as typed ("5", "4,5").
    var percentText = ""
    /// The drink's size as typed, in `sizeUnit`.
    var sizeText = ""
    /// Millilitres or US fluid ounces; starts by the region's measurement system.
    var sizeUnit = AlcoholStrength.defaultDrinkSizeUnit()

    /// Grams of alcohol for the food, or 0 until both values are usable.
    var grams: Double {
        guard isAdding else { return 0 }
        return AlcoholStrength.grams(typedPercent: percentText, typedDrinkSize: sizeText, unit: sizeUnit)
    }

    /// True when something is typed and it does not yet make an amount of alcohol: a percent with
    /// no size, a size with no percent, or a value neither field can read. The editor holds its save
    /// until this is false, so a typed strength is never dropped without a word. Emptying both fields
    /// is the way back to a food with no alcohol.
    var isIncomplete: Bool {
        guard isAdding else { return false }
        let blank = percentText.trimmingCharacters(in: .whitespaces).isEmpty
            && sizeText.trimmingCharacters(in: .whitespaces).isEmpty
        return !blank && grams <= 0
    }
}

/// The custom food editor's alcohol lines: the link, then "Alcohol [5] %", "Drink size [330]" with
/// ml or fl oz, and the caption.
struct CustomFoodAlcoholFields: View {
    @Binding var entry: CustomFoodAlcoholEntry
    @FocusState private var percentFocused: Bool

    var body: some View {
        if entry.isAdding {
            VStack(alignment: .leading, spacing: 10) {
                AlcoholPercentField(text: $entry.percentText, focus: $percentFocused)
                    .onAppear { percentFocused = true }
                DrinkSizeField(text: $entry.sizeText, unit: $entry.sizeUnit)
                AlcoholStrengthCaption(font: FernletFramedFont.note)
            }
        } else {
            AddAlcoholPercentLink { entry.isAdding = true }
        }
    }
}

/// "Drink size [330]" with its unit, ml or fl oz. The example in the empty field follows the unit: a
/// 330 ml bottle, a 12 fl oz can.
private struct DrinkSizeField: View {
    @Binding var text: String
    @Binding var unit: RecipeUnit
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let stacked = dynamicTypeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
                             : AnyLayout(HStackLayout(spacing: 10))
        layout {
            Text("Drink size")
                .font(.fernlet(.label))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
                .accessibilityHidden(true)
            if !stacked { Spacer(minLength: 0) }
            TextField("Drink size", text: $text, prompt: .fieldPrompt(verbatim: unit == .fluidOunce ? "12" : "330"))
                .keyboardType(.decimalPad)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .textContentType(.none)
                .multilineTextAlignment(.trailing)
                .sheetTextInput()
                .frame(minWidth: 72, maxWidth: stacked ? .infinity : 92)
                .accessibilityIdentifier("alcoholStrength.drinkSize")
            unitMenu
        }
    }

    /// The same framed dropdown the recipe row's unit uses, with the two short names a label prints.
    private var unitMenu: some View {
        FernletDropdown("Unit", selection: $unit, options: AlcoholStrength.drinkSizeUnits, showsLabel: false) { choice in
            choice == .fluidOunce ? Text("fl oz") : Text("ml")
        }
        .accessibilityIdentifier("alcoholStrength.drinkSizeUnit")
    }
}
