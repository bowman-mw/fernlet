import FernletDomainModel
import FernletUI
import SwiftUI

/// What the amount sheet is asked about: the dish or product, its nutrition per serving, and what it may
/// offer beside the amount.
struct HowMuchQuestion {
    /// The dish's or product's name, already in the person's language.
    let name: String
    /// What its amount is of; a dish weighed on the sheet gains that weight.
    var subject: AmountSubject
    /// The macros of a number of servings.
    let macros: (Double) -> Macros
    /// The amount the sheet opens on.
    var initial = ChosenAmount.oneServing
    /// One serving in the product's own words ("1 bar (40 g)").
    var servingLine: String?
    /// Whether the dish was just cooked: its line then counts the servings cooked.
    var isCooked = false
    /// Whether the sheet may ask what the whole dish weighs (a recipe with no "Makes" yet).
    var asksWeight = false
    /// The meal the sheet files under, when it asks: Auto's pick. Nil leaves the meal to whoever opened it.
    var mealType: MealType?

    /// A question about nothing: what a binding reads once there is none.
    static let nothing = HowMuchQuestion(name: "", subject: AmountSubject(dishServings: nil, measure: nil),
                                         macros: { _ in Macros(protein: 0, carbs: 0, fat: 0) })
}

/// What else the amount sheet says about a product of the person's household (household step 2e): whose it is under the name,
/// what can be done with it under the amount, and a line over Log. Empty everywhere else, and the sheet is then as it was.
struct HowMuchExtras {
    /// Who added it.
    var tag: AnyView?
    /// Who else saved it, and The label looks different.
    var more: AnyView?
    /// "Only you see how much you had."
    var note: Text?
}

/// "How much?" (owner, 2026-12-03, review page F7y3NznvgrXdvhHGwowksR, section 2): any amount of a recipe
/// or product, in servings, shares of the whole dish, or the weight or volume one serving is known by. The
/// scanner's "How many servings?" step grew into it, so every amount is chosen on one sheet.
struct HowMuchSheet: View {
    let question: HowMuchQuestion
    /// The save bar's word: Log where it logs, Done where it hands the amount back.
    var saveLabel: LocalizedStringKey = "Log"
    /// What a household adds (``HowMuchExtras``).
    var extras = HowMuchExtras()
    /// The weight of one serving, once the person has said what the whole dish weighs, to keep with the recipe.
    var onWeighed: ((ServingMeasure) -> Void)?
    let onCancel: () -> Void
    /// The amount, and the meal when the sheet asked for it.
    let onSave: (LoggedAmount, MealType?) -> Void

    @State private var subject: AmountSubject
    @State private var choice: ChosenAmount
    @State private var mealPick: MealType?
    /// Whether the weight question is up in place of the amount.
    @State private var isWeighing = false
    /// Log is one-shot, so a fast second tap while the sheet leaves logs nothing again.
    @State private var didSave = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    init(question: HowMuchQuestion, saveLabel: LocalizedStringKey = "Log", extras: HowMuchExtras = HowMuchExtras(),
         onWeighed: ((ServingMeasure) -> Void)? = nil, onCancel: @escaping () -> Void,
         onSave: @escaping (LoggedAmount, MealType?) -> Void) {
        self.question = question
        self.saveLabel = saveLabel
        self.extras = extras
        self.onWeighed = onWeighed
        self.onCancel = onCancel
        self.onSave = onSave
        _subject = State(initialValue: question.subject)
        _choice = State(initialValue: question.initial.isLoggable(for: question.subject) ? question.initial : .oneServing)
    }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text("How much?"), subtitle: Text(verbatim: question.name), onCancel: onCancel)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let tag = extras.tag { tag }
                    FernletCard {
                        VStack(alignment: .leading, spacing: 12) {
                            if segments.count > 1 { unitPicker }
                            if isWeighing, let dish = subject.dishServings {
                                HowMuchWeightQuestion(dishServings: dish) { useWeight($0) }
                            } else {
                                HowMuchAmountFields(choice: $choice, subject: subject, question: question)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let inferred = question.mealType {
                        MealTypeSection(selection: $mealPick, inferred: inferred)
                    }
                    if let more = extras.more { more }
                    // At the accessibility sizes the note scrolls: over Log it would take the room the amount needs.
                    if dynamicTypeSize.isAccessibilitySize, let note = extras.note { HouseholdJoinNoteText(text: note) }
                }
                .padding(.horizontal, 18)
                .padding(.top, 4)
                .padding(.bottom, 10)
            }
            if !dynamicTypeSize.isAccessibilitySize, let note = extras.note { HouseholdJoinNoteText(text: note).padding(.horizontal, 18).padding(.top, 8) }
            SheetSaveBar(label: saveLabel, disabled: isWeighing || !choice.isLoggable(for: subject)) {
                guard !didSave else { return }
                didSave = true
                onSave(LoggedAmount(choice, of: subject), question.mealType.map { mealPick ?? $0 })
            }
        }
        .foodSheetBackground()
        // Its own presentation, so it inherits neither the presenting sheet's tint nor its keyboard
        // accessory: the decimal pad had no Done and floated over the save bar.
        .tint(Color.moss)
        .keyboardDoneToolbar()
        .accessibilityIdentifier("howMuch")
        // Another product took this one's place on the sheet (somebody else's of the same barcode): the amount stays where
        // the new one counts in the same unit.
        .onChange(of: question.subject) { _, now in
            // A dish that was just weighed here keeps what the person said (``useWeight(_:)``).
            guard now.dishServings == nil else { return }
            subject = now
            if !choice.isLoggable(for: now) { choice = .oneServing }
        }
    }

    // MARK: Units

    /// One segment: a unit, or the weight still to be asked.
    private enum Segment: Hashable {
        case unit(AmountUnit)
        case weight
    }

    private var segments: [Segment] {
        let units = subject.units.map(Segment.unit)
        return question.asksWeight && subject.measure == nil && subject.dishServings != nil ? units + [.weight] : units
    }

    private var unitPicker: some View {
        FernletSegmentedPicker("Unit", selection: Binding(
            get: { isWeighing ? .weight : .unit(choice.unit) },
            set: { select($0) }
        ), options: segments) { segment in
            switch segment {
            case .unit(let unit): AmountText.title(of: unit)
            case .weight: Text("Weight")
            }
        }
        .accessibilityIdentifier("howMuch.unit")
    }

    /// Changing the unit keeps the same amount of food, counted the new way.
    private func select(_ segment: Segment) {
        switch segment {
        case .weight:
            isWeighing = true
        case .unit(let unit):
            isWeighing = false
            guard unit != choice.unit else { return }
            choice = choice.converted(to: unit, of: subject)
        }
    }

    /// The whole dish has been weighed: the recipe keeps it, and the amount turns to that weight.
    private func useWeight(_ measure: ServingMeasure) {
        subject = AmountSubject(dishServings: subject.dishServings, measure: measure)
        isWeighing = false
        choice = choice.converted(to: .measure(measure.unit), of: subject)
        onWeighed?(measure)
    }
}

/// The amount itself: the number to type or step, the quick fractions, what it comes to and its macros.
private struct HowMuchAmountFields: View {
    @Binding var choice: ChosenAmount
    let subject: AmountSubject
    let question: HowMuchQuestion
    /// What is in the field while it is being typed; nil shows the amount as it is written.
    @State private var typed: String?
    @FocusState private var isTyping: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            numberRow
            if quickAmounts.isEmpty == false { quickChips }
            if let line {
                Text(verbatim: line)
                    .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.softTaupe)
                    .fernletWrappingText()
            }
            FoodMacroTagRow(macros: question.macros(choice.isLoggable(for: subject) ? choice.servings(of: subject) : 0))
        }
        .onChange(of: isTyping) { _, typing in
            if !typing { typed = nil }
        }
        // Another unit's number replaces what was being typed.
        .onChange(of: choice.unit) { typed = nil }
    }

    /// The number in big Fraunces, its unit's symbol, and the framed − +; the − + under the number at the
    /// accessibility sizes.
    private var numberRow: some View {
        AdaptiveStack(spacing: 8, horizontalAlignment: .leading) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                // The field is as wide as what it holds, so the unit follows the number; a number too wide
                // for the row shrinks in both.
                Text(verbatim: field.wrappedValue.isEmpty ? "0" : field.wrappedValue)
                    .font(Self.numberFont)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(.trailing, 6)
                    .frame(minWidth: 48, alignment: .leading)
                    .hidden()
                    .overlay(alignment: .leading) { numberField }
                if case .measure(let unit) = choice.unit {
                    Text(verbatim: AmountText.symbol(of: unit))
                        .font(FoodFont.rowName)
                        .foregroundStyle(look?.link ?? Color.moss)
                        .accessibilityHidden(true)
                }
            }
            Spacer(minLength: 8)
            FernletStepper(
                "How much?",
                canDecrement: choice.stepped(up: false, of: subject) != nil,
                canIncrement: choice.stepped(up: true, of: subject) != nil,
                onDecrement: { move(to: choice.stepped(up: false, of: subject)?.quantity) },
                onIncrement: { move(to: choice.stepped(up: true, of: subject)?.quantity) }
            )
            .accessibilityValue(Text(verbatim: AmountText.text(choice)))
            .accessibilityIdentifier("howMuch.stepper")
        }
    }

    private static let numberFont = Font.custom(FernletFontName.frauncesSemiBold, size: 52, relativeTo: .largeTitle)

    private var numberField: some View {
        TextField("Amount", text: field, prompt: .fieldPrompt(verbatim: "0"))
            .keyboardType(.decimalPad)
            .textContentType(.none)
            .font(Self.numberFont)
            .foregroundStyle(look?.text ?? Color.bark)
            .minimumScaleFactor(0.4)
            .focused($isTyping)
            .accessibilityLabel(Text("Amount"))
            .accessibilityIdentifier("howMuch.value")
    }

    /// The field's text: the amount as written, or what is being typed. Anything that is not a number
    /// leaves nothing to log until it is one.
    private var field: Binding<String> {
        Binding {
            typed ?? AmountText.field(choice)
        } set: { text in
            typed = text
            choice.quantity = AmountNumber.parse(text) ?? 0
        }
    }

    private func move(to quantity: Double?) {
        guard let quantity else { return }
        typed = nil
        choice.quantity = quantity
    }

    /// The quick fractions for servings and shares; a weight has none.
    private var quickAmounts: [Double] {
        switch choice.unit {
        case .servings: AmountLadder.quick
        case .wholeDish: AmountLadder.quick.filter { $0 <= 1 }
        case .measure: []
        }
    }

    private var quickChips: some View {
        FlowLayout(spacing: 6) {
            ForEach(quickAmounts, id: \.self) { quantity in
                let isChosen = AmountLadder.isAt(quantity, choice.quantity)
                Button {
                    FernletFeedback.system.play(.tick)
                    move(to: quantity)
                } label: {
                    Text(verbatim: AmountNumber.display(quantity)).frame(minWidth: 14)
                }
                .buttonStyle(ChipButtonStyle(selected: isChosen))
                .accessibilityLabel(Text(verbatim: AmountText.text(ChosenAmount(quantity: quantity, unit: choice.unit))))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }

    /// The dish's line, or one serving in the product's words.
    private var line: String? {
        if let servingLine = question.servingLine, subject.dishServings == nil {
            return String(localized: "One serving: \(servingLine)")
        }
        guard choice.isLoggable(for: subject) else { return nil }
        return AmountText.context(choice, of: subject, isCooked: question.isCooked)
    }
}

/// "What does the whole dish weigh?": asked once for a recipe with no "Makes" amount, and kept with it.
private struct HowMuchWeightQuestion: View {
    let dishServings: Double
    let onUse: (ServingMeasure) -> Void
    @State private var typed = ""
    @State private var unit = RecipeUnit.gram
    @Environment(\.fernletFramedLook) private var look

    private static let units: [RecipeUnit] = [.gram, .kilogram, .ounce, .pound]

    /// Grams in one of `unit` (one of ``units``).
    private static func grams(in unit: RecipeUnit) -> Double {
        switch unit {
        case .kilogram: 1000
        case .ounce: 28.35
        case .pound: 453.6
        default: 1
        }
    }

    /// The heaviest dish taken, in any of the units: a slip of the decimal, not a meal.
    private static let mostGrams = 50_000.0

    /// One serving's weight, once the whole dish's is a usable one.
    private var measure: ServingMeasure? {
        guard let weight = AmountNumber.parse(typed), weight > 0, weight * Self.grams(in: unit) <= Self.mostGrams else { return nil }
        return ServingMeasure(unit: unit, perServing: weight / dishServings)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What does the whole dish weigh?")
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(look?.text ?? Color.bark)
                .fernletWrappingText()
            AdaptiveStack(spacing: 10) {
                TextField("Amount", text: $typed, prompt: .fieldPrompt(verbatim: "1000"))
                    .keyboardType(.decimalPad)
                    .textContentType(.none)
                    .sheetTextInput()
                    .accessibilityLabel(Text("What does the whole dish weigh?"))
                    .accessibilityInputLabels([Text("Weight")])
                    .accessibilityIdentifier("howMuch.dishWeight")
                FernletDropdown("Unit", selection: $unit, options: Self.units, showsLabel: false) { Text(verbatim: $0.label) }
            }
            Text("Asked once. It's kept with the recipe as what it makes.")
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.note)
                .foregroundStyle(look?.dim ?? Color.softTaupe)
                .fernletWrappingText()
            Button {
                guard let measure else { return }
                onUse(measure)
            } label: {
                Text("Use this weight").frame(maxWidth: .infinity)
            }
            .buttonStyle(ActionPillButtonStyle(.secondary))
            .disabled(measure == nil)
            .opacity(measure == nil ? 0.55 : 1)
            .accessibilityIdentifier("howMuch.useWeight")
        }
    }
}
