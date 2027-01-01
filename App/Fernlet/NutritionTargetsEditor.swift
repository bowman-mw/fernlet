import SwiftUI
import FernletDomainModel
import FernletUI

/// The Settings card for macro *targets*. It used to be a read-only summary that said targets "update
/// automatically" — testers wanted to set their own. Calories, protein and fat are each editable;
/// leaving a field blank (or typing 0) reverts it to the value Fernlet derives from goal + profile.
/// Carbs is never edited here: it is the residual of the other three against the calorie total, so it
/// is shown live and rebalances as the user types. While Weight Management is the goal, the card also
/// carries the user's calorie deficit (``WeightManagementDeficitRow``) above the Calories row.
struct NutritionTargetsEditor: View {
    @Bindable var store: FernletStore
    /// The World's framed look (`b3-targets`); nil keeps today's card.
    @Environment(\.fernletFramedLook) private var look

    /// The plan actually in effect (overrides applied). Its `carbs` is the live residual, and each of
    /// its macros is the grey placeholder for the matching row. Placeholders MUST come from here, not a
    /// "clear every override and re-derive" plan: a blank field shows its placeholder precisely when its
    /// own override is nil, and then `applied.<macro>` is the exact value in effect — the same number
    /// the Home/Food/Journal rings show. Fat derives from calories, so a "fully-derived" placeholder
    /// would show `fatTarget(derivedCalories)` while the rings used `fatTarget(overriddenCalories)`,
    /// making this very card contradict itself the moment a user pinned calories and left fat blank.
    private var applied: NutritionTargets { store.nutritionTargets }

    private var hasAnyOverride: Bool {
        store.settings.calorieTargetOverride != nil
            || store.settings.proteinTargetOverride != nil
            || store.settings.fatTargetOverride != nil
    }

    /// True when the protein + fat targets in effect alone meet or exceed the calorie target — the
    /// strongest over-budget case, where the carbs residual bottoms out well below its floor.
    private var proteinAndFatExceedCalories: Bool {
        applied.protein * 4 + applied.fat * 9 > applied.calories
    }

    /// True whenever the macros THIS CARD SHOWS sum above the stated calorie target by more than
    /// rounding. See ``totalsExceedCalories(_:)``.
    private var totalsExceedCalories: Bool {
        Self.totalsExceedCalories(applied)
    }

    /// How far above the stated calories the four macros may sum from rounding alone. Carbs are the
    /// residual rounded to a whole gram, which moves their calories by up to 2 kcal (0.5 g × 4).
    static let carbRoundingAllowanceKilocalories = 2

    /// Whether `targets`' macros sum above its calorie target by more than the carbs' rounding. The
    /// carbs floor (30% of calories / 50 g) kicks in long before protein + fat alone fill the budget
    /// (from roughly 70%), so this is the honest trigger for "the totals read high", keyed to the same
    /// `macroTotals.calories` math the rings use rather than to the protein + fat extreme only.
    ///
    /// The allowance matters since the deficit became adjustable (2026-09-24). Without it the default
    /// profile at a 20% deficit (2,125 kcal, carbs 255.5 g shown as 256 g, totals 2,127) was told its
    /// protein and fat "leave less room than the carb minimum", which was not true.
    static func totalsExceedCalories(_ targets: NutritionTargets) -> Bool {
        targets.macroTotals.calories > targets.calories + carbRoundingAllowanceKilocalories
    }

    /// The plan Fernlet would derive with every override cleared — the "back to automatic" values, so a
    /// very low manual target can be disclosed against what the app would otherwise pick.
    private var derivedTargets: NutritionTargets {
        // The EFFECTIVE settings: the same body profile the rings use (this device's HealthKit
        // import included), or "automatic" would be computed from a different body than "applied".
        var settings = store.effectiveSettings
        settings.calorieTargetOverride = nil
        settings.proteinTargetOverride = nil
        settings.fatTargetOverride = nil
        return NutritionTargetCalculator.targets(for: settings)
    }

    /// The caution when the displayed totals read above the stated calories, a `LocalizedStringKey` (as a
    /// `String` every variant was drawn verbatim): strongest when protein + fat alone clear the target, a
    /// softer variant when only the carb minimum pushes the sum over. Nil when they don't, and then
    /// ``derivationNote`` explains the residual. A caution is always drawn whole.
    private var totalsCaution: LocalizedStringKey? {
        if proteinAndFatExceedCalories {
            return "Your protein and fat alone are above your calorie target, so carbs sit at a gentle minimum and the totals come out a little higher than your calories."
        }
        if totalsExceedCalories {
            return "Your protein and fat leave less room than the carb minimum, so the totals come out a little above your calories."
        }
        return nil
    }

    /// Where the numbers come from: a short line, with the whole explanation behind More.
    private var derivationNote: SettingsMoreText {
        let font = look == nil ? Font.fernlet(.bodySmall) : FernletFramedFont.body
        return hasAnyOverride
            ? SettingsMoreText(short: "Clear a field to let Fernlet set it again.", full: derivationText, font: font)
            : SettingsMoreText(short: "These come from your goal and profile. Type a number to set your own.", full: derivationText, font: font)
    }

    /// The whole explanation. It is honest about the residual without promising the numbers always add up
    /// exactly.
    private var derivationText: LocalizedStringKey {
        // With Show calories off, the footnote never talks about "your calories" — the card above
        // promised not to put calorie figures in front of the user, and the two must agree.
        guard store.settings.showCalories else {
            return hasAnyOverride
                ? "Carbs fill in the room your protein and fat leave. Clear a field to let Fernlet set it from your goal and profile again."
                : "These come from your goal, profile, activity and eating pattern. Type a number to set your own — carbs fill in the room your protein and fat leave."
        }
        return hasAnyOverride
            ? "Carbs fill in the calories your protein and fat leave room for. Clear a field to let Fernlet set it from your goal and profile again."
            : "These come from your goal, profile, activity and eating pattern. Type a number to set your own — carbs fill in the calories your protein and fat leave room for."
    }

    /// A gentle, non-blocking note when a manual target sits implausibly low (`LocalizedStringKey`, as above). It discloses and points at
    /// the derived value — it never blocks or hard-floors the input; staying in control is the point.
    private var lowTargetNote: LocalizedStringKey? {
        if let calories = store.settings.calorieTargetOverride, calories < 1_200 {
            return "That's a very low daily target — your derived value is about \(derivedTargets.calories) cal. Gentle fueling helps your companion too."
        }
        if let protein = store.settings.proteinTargetOverride, protein < max(derivedTargets.protein / 2, 20) {
            return "That's quite low on protein — your derived value is about \(derivedTargets.protein) g. Gentle, steady fueling helps your companion too."
        }
        return nil
    }

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel("Nutrition targets")
                    Spacer()
                    if hasAnyOverride {
                        Button {
                            store.settings.calorieTargetOverride = nil
                            store.settings.proteinTargetOverride = nil
                            store.settings.fatTargetOverride = nil
                            store.scheduleSnapshotSave()
                        } label: {
                            Text("Reset")
                                .font(look == nil ? .fernlet(.label) : FernletFramedFont.button)
                                .foregroundStyle(look?.link ?? Color.moss)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("nutritionTargets.reset")
                    }
                }

                // Weight Management only: the deficit moves the Calories row's derived value, so it sits
                // directly above it (owner, 2026-09-24).
                if WeightManagementDeficitControl(settings: store.settings).isShown {
                    WeightManagementDeficitRow(store: store)
                    FernletDottedRule()
                }

                MacroTargetRow(label: "Calories", identifier: "nutritionTargets.calories", unit: "cal", placeholder: applied.calories,
                               maxValue: 9_999, value: binding(\.calorieTargetOverride))
                FernletDottedRule()
                MacroTargetRow(label: "Protein", identifier: "nutritionTargets.protein", unit: "g", placeholder: applied.protein,
                               maxValue: 999, value: binding(\.proteinTargetOverride))
                FernletDottedRule()
                MacroTargetRow(label: "Fat", identifier: "nutritionTargets.fat", unit: "g", placeholder: applied.fat,
                               maxValue: 999, value: binding(\.fatTargetOverride))
                FernletDottedRule()

                // Carbs — the residual, never directly editable. Shown live so pinning the others reads
                // as "carbs rebalanced", not "carbs ignored".
                carbsRow

                footer

                if let note = lowTargetNote {
                    Text(note)
                        .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.body)
                        .foregroundStyle(look?.text ?? Color.bark)
                        .fernletWrappingText()
                        .accessibilityIdentifier("nutritionTargets.lowTargetNote")
                }

                caloriesOffNote
            }
        }
    }

    /// The note under the figures: the caution, whole, when there is one, else where the numbers come from.
    private var footer: some View {
        Group {
            if let caution = totalsCaution {
                Text(caution)
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.body)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
            } else {
                derivationNote
            }
        }
        .accessibilityIdentifier("nutritionTargets.footer")
    }

    /// Says why a calorie figure is on screen while "Show calories" is off, and offers the one tap
    /// that makes the two surfaces agree.
    ///
    /// Sits at the FOOT of the card, beside the derivation footnote it belongs with, rather than
    /// wedged under the Calories row: `showCalories` defaults to off, so inline it added a paragraph
    /// and a 44pt button above the protein/fat rows on every fresh install and pushed the rows —
    /// and the Reset affordance above them — off a short viewport.
    ///
    /// The row itself stays: this number is the budget the protein/fat/carb split is derived FROM, so
    /// hiding it would leave the card unable to explain where its own macros come from — and the
    /// shipped targets UI test drives this field directly. What it must not do is read as Fernlet
    /// putting calorie counting in front of someone who opted out, so it says so plainly.
    /// Carbs, which fill the room the other targets leave: a figure, not a field.
    private var carbsRow: some View {
        HStack {
            Text("Carbs")
                .font(look == nil ? .fernlet(.body) : FoodFont.rowName)
                .foregroundStyle(look?.text ?? Color.bark)
            Spacer()
            Text("\(applied.carbs)g")
                .font(look == nil ? .fernlet(.stat) : FoodFont.fieldBold)
                .foregroundStyle(look?.text ?? Color.slate)
                // Lines up with the typed figures above it, before their unit column.
                .padding(.trailing, look == nil ? 0 : 36)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nutritionTargets.carbs")
    }

    @ViewBuilder private var caloriesOffNote: some View {
        if !store.settings.showCalories {
            VStack(alignment: .leading, spacing: 6) {
                Text("Calorie figures stay hidden everywhere else — this one only shapes your protein, fat and carb split.")
                    .font(look == nil ? .fernlet(.bodySmall) : FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? Color.slate)
                    .fernletWrappingText()
                Button("Show calories in Fernlet") {
                    store.settings.showCalories = true
                    store.scheduleSnapshotSave()
                }
                .buttonStyle(.plain)
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.button)
                .foregroundStyle(look?.link ?? Color.moss)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityIdentifier("nutritionTargets.showCalories")
            }
        }
    }

    /// A saving binding for one override keypath. The setter reassigns `store.settings` (which drives
    /// observation) and schedules the debounced snapshot save — the explicit persist every store
    /// mutation does, since a bare settings binding wouldn't otherwise be flushed on background.
    private func binding(_ keyPath: WritableKeyPath<FernletSettings, Int?>) -> Binding<Int?> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                store.settings[keyPath: keyPath] = newValue
                store.scheduleSnapshotSave()
            }
        )
    }
}

/// One editable target row. The text field shows the override when set and, when blank, the value
/// actually in effect for this macro as a grey placeholder — so an untouched field reads as "Fernlet's
/// pick: 150" and matches the ring, and typing over it makes it yours. Blank or 0 maps back to `nil`
/// (derived); anything else is clamped to `maxValue` so a fat-fingered "99999" can't overflow the row
/// or the residual math.
private struct MacroTargetRow: View {
    /// Drawn beside the field AND used as the field's accessibility name. `LocalizedStringKey`,
    /// not `String`: a `String` here binds `Text.init(_: some StringProtocol)` — the verbatim
    /// overload — so the word was neither localized nor even harvested into the catalog (T2-1).
    let label: LocalizedStringKey
    /// The row's stable automation id, passed explicitly rather than derived from ``label``.
    ///
    /// It used to be built as `"nutritionTargets.\(label.lowercased())"`. The moment `label`
    /// localizes, that id becomes `nutritionTargets.kalorien` and five UI-test hooks break — and
    /// because the suite runs in English, CI would stay green until the first localized run, far
    /// from the cause. A display string can never be an identifier.
    let identifier: String
    /// The unit beside the field ("cal", "g"). `LocalizedStringKey`: "cal" is an English abbreviation
    /// a translation renders its own way, and as a `String` it was drawn verbatim.
    let unit: LocalizedStringKey
    let placeholder: Int
    let maxValue: Int
    @Binding var value: Int?
    @Environment(\.fernletFramedLook) private var look

    /// The figure's field: a framed field on raised paper in the World look (`.fld`, `b3-targets`),
    /// today's soft parchment well without it.
    @ViewBuilder private var fieldShape: some View {
        let shape = RoundedRectangle(cornerRadius: look == nil ? 8 : 10)
        if let look {
            shape.fill(look.raised).overlay(shape.strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
        } else {
            shape.fill(Color.parchment.opacity(0.65))
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(label)
                .font(look == nil ? .fernlet(.body) : FoodFont.rowName)
                .foregroundStyle(look?.text ?? Color.bark)
            Spacer()
            // The prompt is the target in effect, information rather than a hint, so it takes the text
            // ink (italic still marks it as Fernlet's number): slate read 4.08:1 on dark raised paper.
            TextField("\(placeholder)", text: text, prompt: .fieldPrompt("\(placeholder)", ink: look?.text ?? Color.bark))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .font(look == nil ? .fernlet(.stat) : FernletFramedFont.field)
                .foregroundStyle(look?.text ?? Color.bark)
                .frame(width: 72)
                .padding(.vertical, look == nil ? 7 : 9)
                .padding(.horizontal, 10)
                .background(fieldShape)
                // T2-8: the placeholder is Fernlet's suggested NUMBER, so the field announced as
                // "150, text field" with nothing saying which macro it is. The drawn word beside
                // it becomes the field's name.
                //
                // A matching `.accessibilityValue` is deliberately NOT set. A blank field reports
                // its PLACEHOLDER as its accessibility value, and that placeholder is the derived
                // target — the number the row is actually telling the user about. Overriding the
                // value replaces it with the (nil) override, which both silences that number for
                // VoiceOver and breaks `NutritionTargetsEditorUITests`, which reads the derived
                // target through exactly that channel.
                .accessibilityLabel(Text(label))
                .accessibilityIdentifier(identifier)
            Text(unit)
                .font(look == nil ? .fernlet(.labelSmall) : FernletFramedFont.rowValue)
                .foregroundStyle(look?.dim ?? Color.slate)
                // At least the column's width: "kcal" (German, Spanish) is wider than "cal" and stays on one line.
                .fixedSize()
                .frame(minWidth: 26, alignment: .leading)
        }
    }

    private var text: Binding<String> {
        Binding(
            get: { value.map(String.init) ?? "" },
            set: { raw in
                let digits = raw.filter(\.isNumber)
                if let typed = Int(digits), typed > 0 {
                    value = min(typed, maxValue)
                } else {
                    value = nil
                }
            }
        )
    }
}
