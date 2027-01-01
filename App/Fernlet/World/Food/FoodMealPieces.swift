import FernletDomainModel
import FernletLook
import FernletUI
import FoodCatalog
import SwiftUI

/// The meal-type dropdown every meal screen shares (Batch 3 draft 2, the owner's "meal type is one
/// dropdown"): Auto first, stating what it would choose ("Auto · Dinner"), then the six slots. Nil is
/// Auto. It replaced the seven chips on Log meal.
///
/// Under the World look Log meal now draws the five meal cells in its place (``MealTypeSection``, owner
/// 2026-12-02), on the same `selection` and `inferred`; the dropdown stays for the sheet without the look.
struct FoodMealTypeDropdown: View {
    @Binding var selection: MealType?
    /// The slot Auto would file the meal under now (`MealParser.classifyMealType`). Nil when Auto
    /// can't tell (Log meal for another day with no slot word typed): the Auto row then asks for a pick.
    let inferred: MealType?

    var body: some View {
        FernletDropdown("Meal type", selection: $selection, options: Self.options) { option in
            if let option {
                Text(verbatim: option.displayName)
            } else if let inferred {
                Text("Auto \u{00B7} \(inferred.displayName)")
            } else {
                Text("Pick a meal")
            }
        }
        .accessibilityIdentifier("mealComposer.mealType")
    }

    /// Auto, then every slot in the domain's order.
    static let options: [MealType?] = [nil] + MealType.allCases.map { Optional($0) }
}

/// A field's caption and its content on a sheet: under the World look the framed section label
/// (`■ WHAT DID YOU EAT?`, Batch 3's sheets), today's `SheetField` caption without it.
struct FoodSheetField<Content: View>: View {
    let label: LocalizedStringKey
    @ViewBuilder let content: () -> Content
    @Environment(\.fernletFramedLook) private var look

    init(_ label: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.label = label
        self.content = content
    }

    var body: some View {
        if look != nil {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(label)
                content()
            }
        } else {
            SheetField(label) { content() }
        }
    }
}

/// The moss camera at the end of "What did you eat?" (`b3-meal` draft 2): one tap opens the camera, which
/// reads a barcode or a nutrition label by itself and otherwise takes a meal photo. 56 pt, the scan mark
/// (``FoodSprites/scan``) on the accent in an ink frame: the paper camera it drew read as a folder.
struct FoodCaptureCameraButton: View {
    let action: () -> Void

    /// Its spoken name; the button draws only the camera.
    static let label = LocalizedStringResource("mealComposer.camera", defaultValue: "Camera: scan a barcode or label, or take a meal photo",
                                               comment: "Log meal sheet: the camera button beside the description field. It reads barcodes and nutrition labels by itself, or takes a meal photo")

    var body: some View {
        Button(action: action) { FoodCaptureCameraFace() }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(Self.label))
            .accessibilityInputLabels([Text("Camera"), Text("Capture")])
            .accessibilityIdentifier("mealComposer.camera")
    }
}

/// What the capture camera button draws: the scan mark on the accent in an ink frame, 56 pt.
struct FoodCaptureCameraFace: View {
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10)
        WorldSpriteView(sprite: FoodSprites.scan, scale: 3)
            .frame(width: 56, height: 56)
            .background(look?.accent ?? Color.mossFill, in: shape)
            .overlay { if let look { shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth) } }
            .background { if let look { shape.fill(look.shadow).offset(y: 3) } }
            .contentShape(Rectangle())
    }
}

/// One of Log meal's three small helpers (Recent, Import, By hand): a pixel icon and a word on raised
/// paper in an ink frame, sharing the row equally. `isOn` fills it with the accent (By hand while the
/// macro rows are open).
struct FoodHelperButton: View {
    let title: LocalizedStringKey
    let sprite: WorldSprite
    var isOn = false
    let action: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                WorldPlaqueIcon(sprite: sprite, scale: 2, tint: isOn ? (look?.onAccent ?? Color.onMoss) : nil)
                Text(title)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(isOn ? .primary : .secondary, size: .small))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// What a tap on Log meal's Import does (owner's form answer 43, 2026-10-25: Import shows always, and
/// asks for web-lookup consent on the tap when lookup is off). Import is a web lookup end to end, so
/// nothing leaves the phone until the person allows it here or in Settings.
nonisolated enum FoodImportTap: Equatable, Sendable {
    /// Web nutrition lookup is on: open Import.
    case open
    /// Lookup is off and AI features are on: ask first; allowing turns lookup on and opens Import, "Not
    /// now" keeps it off and stays on Log meal. The tap is the person's own request, so it asks even after
    /// an earlier "Not now".
    case askFirst
    /// AI features are off, which closes the whole web-nutrition lane (no consent can open it): the tap
    /// says which Settings switches turn it on (``aiOffNotice``) and opens nothing.
    case explainAIOff

    /// The tap's outcome under `settings`.
    static func resolve(for settings: FernletSettings) -> FoodImportTap {
        if settings.allowsWebNutritionLookup { return .open }
        return settings.aiStatus == .off ? .explainAIOff : .askFirst
    }

    /// What is off and where to turn it on, while AI features are off (Import's own notice too).
    static var aiOffNotice: String {
        String(localized: "productImport.notice.lookupOffWithAI",
               defaultValue: "Web nutrition lookup is off. Turn on AI features and Web nutrition lookup in Settings to search the web.",
               comment: "Import product screen: web nutrition lookup is off and AI features are off too. Names the two Settings switches.")
    }
}

/// A catalog match under "What did you eat?" (`b3-meal`): the food's name, its source as a tag (USDA,
/// Your foods), one serving and its grams, and a framed + (a ✓ once chosen). The whole row picks it.
struct FoodCatalogMatchRow: View {
    let foodItem: FoodItem
    var isChosen = false
    var onSelect: (() -> Void)?
    @Environment(\.fernletFramedLook) private var look
    /// Whose the food is, in a household (step 2e).
    @Environment(\.householdOfSearch) private var household

    /// A custom food typed as 3.4 g shows "3.4"; every whole-gram food reads as before. A generic dish
    /// stored per 100 g shows one whole item of it instead (``FoodItem/oneItemGrams``), the amount a
    /// pick starts on: a burrito reads 220 g, not 100.
    private var grams: (protein: String, carbs: String, fat: String) {
        if let item = oneItem {
            let scaled = foodItem.scaledMacros(by: item / foodItem.servingSize)
            return ("\(scaled.protein)", "\(scaled.carbs)", "\(scaled.fat)")
        }
        let exact = foodItem.exactMacros
        return (MacroGramEntry.display(exact.protein), MacroGramEntry.display(exact.carbs),
                MacroGramEntry.display(exact.fat))
    }

    /// One whole item's grams, rounded, when the row is shown as one (``grams``).
    private var oneItem: Double? {
        foodItem.oneItemGrams.map { RecipeUnit.gram.tidyAmount($0) }
    }

    /// The amount the serving line names: one whole item's grams, or the row's own serving.
    private var servingText: String {
        if let oneItem { return "\(RecipeQuantityDisplay.display(oneItem)) g" }
        return "\(RecipeQuantityDisplay.display(foodItem.servingSize)) \(foodItem.servingUnit)"
    }

    /// The same amount as VoiceOver says it: "220 grams" for one whole item, the row's serving otherwise.
    private var spokenServing: Text {
        if let oneItem { return Text("\(RecipeQuantityDisplay.display(oneItem)) grams") }
        return Text(verbatim: "\(RecipeQuantityDisplay.display(foodItem.servingSize)) \(foodItem.servingUnit)")
    }

    var body: some View {
        if let onSelect {
            Button(action: onSelect) { content }
                .buttonStyle(.plain)
                .accessibilityInputLabels([Text(verbatim: FoodNames.shown(foodItem))])
        } else {
            content
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isSelected)
        }
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: FoodNames.shown(foodItem))
                    .font(FoodFont.rowName)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                FlowLayout(spacing: 6) {
                    FernletTag(text: Text(verbatim: household.sourceLabel(foodItem)))
                    servingLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FernletIconTile(size: 36, isControl: true) {
                FernletIcon(isChosen ? .check : .plus, scale: 2)
            }
            .accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var servingLine: some View {
        Text("\(servingText) · P\(grams.protein)g C\(grams.carbs)g F\(grams.fat)g")
            .font(FernletFramedFont.rowDetail)
            .foregroundStyle(look?.dim ?? Color.slate)
            .padding(.vertical, 3)
            // "P0g C25g F0g" is a glance format; spoken letter by letter it is noise.
            .accessibilityLabel(Text("\(spokenServing), protein \(grams.protein) grams, carbs \(grams.carbs) grams, fat \(grams.fat) grams"))
            // Voice Control says the food's name, which the row's button carries too.
            .accessibilityInputLabels([Text(verbatim: FoodNames.shown(foodItem))])
    }
}

/// The person's own saved recipe under "What did you eat?", first above the catalog matches, when
/// the typed words are its full name (F15's whole-text rule, `SavedRecipeMatch`): "Your recipe:
/// Chicken noodle soup", the servings when a count was typed, and the framed + (a ✓ once chosen).
/// Without it a catalog dish of the same name was the only row to tap, and a tap logged that dish.
struct FoodRecipeMatchRow: View {
    let pick: SavedRecipeMatch.Pick
    var isChosen = false
    var onSelect: (() -> Void)?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if let onSelect {
            Button(action: onSelect) { content }
                .buttonStyle(.plain)
                .accessibilityInputLabels([Text(verbatim: pick.recipe.name)])
        } else {
            content
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isSelected)
        }
    }

    private var content: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your recipe: \(pick.recipe.name)")
                    .font(FoodFont.rowName)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                // Once chosen, the amount row under it says how much.
                if pick.servings != 1, !isChosen {
                    Text("\(RecipeQuantityDisplay.display(pick.servings)) servings")
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(look?.dim ?? Color.slate)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            FernletIconTile(size: 36, isControl: true) {
                FernletIcon(isChosen ? .check : .plus, scale: 2)
            }
            .accessibilityHidden(true)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

/// One macro typed by hand (`b3-meal-macros` draft 2): the macro's coloured square and name, the amount
/// in moss you tap to type, and a framed − + stepper. Whole grams inside `range`, steps of 1.
struct FoodMacroAmountRow: View {
    let kind: FoodMacroKind
    @Binding var grams: Int
    let range: ClosedRange<Int>
    @State private var isEditing = false
    @State private var textValue = ""
    @FocusState private var isFocused: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 12) {
            kind.colour
                .frame(width: 14, height: 14)
                .overlay(Rectangle().strokeBorder(look?.ink ?? Color.bark, lineWidth: 2))
                .accessibilityHidden(true)
            Text(name)
                .font(FoodFont.rowName)
                .foregroundStyle(look?.text ?? Color.bark)
            Spacer(minLength: 8)
            amount
            FernletStepper(name, value: $grams, in: range, step: 1)
                .accessibilityValue(Text(verbatim: "\(grams)g"))
        }
        .frame(minHeight: 44)
        .onChange(of: grams) { _, _ in
            if isEditing { isFocused = false; isEditing = false }
        }
    }

    /// The macro's name: the shipped "Protein", "Carbs", "Fat" keys.
    private var name: LocalizedStringKey {
        switch kind {
        case .protein: "Protein"
        case .carbs: "Carbs"
        case .fat: "Fat"
        }
    }

    /// The amount: a moss underlined figure, a number field once tapped.
    @ViewBuilder private var amount: some View {
        if isEditing {
            TextField(text: $textValue, prompt: .fieldPrompt(name)) { Text(name) }
                .keyboardType(.numberPad)
                .textContentType(.none)
                .multilineTextAlignment(.trailing)
                .font(FoodFont.fieldBold)
                .frame(width: 64)
                .focused($isFocused)
                .accessibilityLabel(Text(name))
                .onAppear { isFocused = true }
                .onChange(of: isFocused) { _, focused in if !focused { commit() } }
        } else {
            Button {
                textValue = "\(grams)"
                isEditing = true
            } label: {
                Text(verbatim: "\(grams)g")
                    .font(FoodFont.fieldBold)
                    .foregroundStyle(look?.link ?? Color.moss)
                    .underline()
                    .monospacedDigit()
            }
            .buttonStyle(.plain)
            .fernletTapTarget()
            .accessibilityLabel(Text(name))
            .accessibilityValue(Text(verbatim: "\(grams)g"))
            .accessibilityHint("Double-tap to type an amount.")
        }
    }

    private func commit() {
        let bounds = Double(range.lowerBound)...Double(range.upperBound)
        if let parsed = MacroGramEntry.parse(textValue, in: bounds, allowsDecimals: false) {
            grams = Macros.clampedInt(parsed)
        }
        isEditing = false
    }
}

/// One nutrition figure on Confirm product (`b3-product-review`): a framed card with the macro's
/// coloured square (none for calories), its name, and the value in bold at the end.
struct FoodProductMacroPill: View {
    let kind: FoodMacroKind?
    let title: LocalizedStringKey
    let value: LocalizedStringKey
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FernletCard {
            // The name beside its number while both fit; a longer name ("Kohlenhydrate") takes the width, the number under it.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    swatch
                    titleText
                    Spacer(minLength: 4)
                    valueText
                }
                VStack(alignment: .leading, spacing: 4) {
                    titleText
                    HStack(spacing: 8) {
                        swatch
                        valueText
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var swatch: some View {
        if let kind {
            kind.colour
                .frame(width: 12, height: 12)
                .overlay(Rectangle().strokeBorder(look?.ink ?? Color.bark, lineWidth: 2))
                .accessibilityHidden(true)
        }
    }

    private var titleText: some View {
        Text(title)
            .font(FoodFont.rowName)
            .foregroundStyle(look?.text ?? Color.bark)
    }

    private var valueText: some View {
        Text(value)
            .font(FoodFont.rowNameBold)
            .foregroundStyle(look?.text ?? Color.bark)
            .monospacedDigit()
    }
}

/// A total under a list of items ("Total", "New total"): the word, then the macros as coloured tags.
struct FoodMacroTotalRow: View {
    let title: LocalizedStringKey
    let macros: Macros
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        // One line while it fits; the tags drop under the word at the largest sizes.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                titleText
                Spacer(minLength: 0)
                FoodMacroTagRow(macros: macros, wraps: false)
            }
            VStack(alignment: .leading, spacing: 8) {
                titleText
                FoodMacroTagRow(macros: macros)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var titleText: some View {
        Text(title)
            .font(FoodFont.rowName)
            .foregroundStyle(look?.text ?? Color.bark)
    }
}

/// A matched item on Check this meal and Adjust meal (`b3-meal-review`, `b3-meal-adjust` draft 2): its
/// name, the amount in a small framed field with its unit, a framed − + stepper, and its scaled macros as
/// coloured tags. A low-confidence match is framed in gold; `footer` holds the item's own actions.
struct FoodMatchedItemCard<Footer: View>: View {
    @Binding var component: MealComponentCorrectionInput
    var isLowConfidence = false
    /// The tick of a food read from a photo (``MealPhotoReviewSheet``), before its name; nil everywhere else.
    var tick: Binding<Bool>?
    @ViewBuilder let footer: () -> Footer
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The amount field's widest, growing with the text so "150" never truncates.
    @ScaledMetric(relativeTo: .body) private var amountWidth: CGFloat = 64

    /// The amount's step: 5 g for grams, a quarter of anything else.
    private var step: Double {
        component.unit == RecipeUnit.gram.rawValue ? 5 : 0.25
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        // The amount drops under the name at the largest sizes.
        let header = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        VStack(alignment: .leading, spacing: 10) {
            header {
                if let tick {
                    HStack(alignment: .center, spacing: 10) {
                        MealPhotoTick(name: FoodNames.shown(component.name), isOn: tick)
                        nameText
                    }
                } else {
                    nameText
                }
                amountField
            }
            controls
            footer()
        }
        .padding(14)
        .background(look?.raised ?? Color.parchment.opacity(0.7), in: shape)
        .overlay(shape.strokeBorder(frameColour, lineWidth: isLowConfidence ? 2.5 : FernletFramedLook.frameWidth))
    }

    private var nameText: some View {
        Text(verbatim: FoodNames.shown(component.name))
            .font(FoodFont.rowName)
            .foregroundStyle(look?.text ?? Color.bark)
            .fernletWrappingText()
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Ink, or the gold that says "look at this one" without shouting (FOOD-05).
    private var frameColour: Color {
        isLowConfidence ? WorldPalette.carbs : (look?.ink ?? Color.clear)
    }

    /// The stepper beside the tags while they fit on one line; the tags drop under it otherwise (the
    /// largest sizes, a long figure).
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                stepper
                Spacer(minLength: 0)
                FoodMacroTagRow(macros: component.snapshot.macros, wraps: false)
            }
            VStack(alignment: .leading, spacing: 8) {
                stepper
                FoodMacroTagRow(macros: component.snapshot.macros)
            }
        }
    }

    private var stepper: some View {
        FernletStepper("Amount of \(FoodNames.shown(component.name))", value: $component.quantity, in: 0...2000, step: step)
            .accessibilityValue(Text(component.quantity, format: .number.precision(.fractionLength(0...1))))
    }

    /// The typeable amount, so a wrong amount can be corrected directly, then its unit in moss.
    private var amountField: some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        return HStack(spacing: 6) {
            TextField("Qty", value: $component.quantity, format: .number.precision(.fractionLength(0...1)),
                      prompt: .fieldPrompt("Qty"))
                .keyboardType(.decimalPad)
                .textContentType(.none)
                .multilineTextAlignment(.center)
                .font(FoodFont.fieldStrong)
                .foregroundStyle(look?.text ?? Color.bark)
                .frame(minWidth: 30, maxWidth: amountWidth)
                .padding(.horizontal, 8)
                .padding(.vertical, 7)
                .background(look?.paper ?? Color.cream, in: shape)
                .overlay { if let look { shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth) } }
                .fixedSize()
                .accessibilityLabel(Text("Amount of \(FoodNames.shown(component.name))"))
            Text(verbatim: component.unit)
                .font(FoodFont.rowName)
                .foregroundStyle(look?.link ?? Color.moss)
        }
    }
}
