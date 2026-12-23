import SwiftUI
import FernletDomainModel
import FernletUI

// MARK: - Formatting

/// Weight-unit words for the set editor, from the system's measurement formatter so they follow the
/// person's language with no catalog strings of their own ("lb" / "kg" drawn, "pounds" /
/// "kilograms" spoken).
enum SetLoadFormat {
    /// The unit as drawn beside a weight field ("lb"): the unit's own symbol, the same in every
    /// language (the formatter's medium style spelled it out as "pounds", which crowded each set row).
    static func symbol(_ unit: LoadUnit) -> String {
        unit == .kg ? UnitMass.kilograms.symbol : UnitMass.pounds.symbol
    }

    /// The unit as VoiceOver says it ("pounds").
    static func spokenName(_ unit: LoadUnit) -> String {
        name(unit, style: .long)
    }

    private static func name(_ unit: LoadUnit, style: Formatter.UnitStyle) -> String {
        let formatter = MeasurementFormatter()
        formatter.unitStyle = style
        formatter.unitOptions = .providedUnit
        return formatter.string(from: unit == .kg ? UnitMass.kilograms : UnitMass.pounds)
    }
}

// MARK: - One lift

/// One lift's set-by-set editor: a row per set (reps on a stepper, the weight typed), Add set and
/// Repeat last set, the weight unit, and — where the lift records them — how it felt and why the
/// weight left the prescribed range.
///
/// Shared by the Edit sheet (correcting a logged lift) and the Log sheet's set-by-set entry, so the
/// two can never disagree about what a row means. Every control names its set for VoiceOver and
/// Voice Control ("Set 2 weight"), and each row stacks at accessibility sizes so no number is cut.
///
/// World build (`b3-workout-exercise`): one framed card, the lift's name with the lb / kg switch
/// beside it, each set one row split by dotted rules, Add set and Repeat last set side by side, then
/// "How did it feel?" under its section label.
struct ExerciseSetsEditor: View {
    @Binding var draft: ExerciseSetsDraft
    /// Prefix of this editor's accessibility identifiers ("workout.edit.sets.0").
    let identifier: String
    /// Shows the lift's name as a heading — off in the Log sheet, whose picker already names it.
    var showsName = true
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if look != nil {
            FernletCard { framedContent }
        } else {
            plainContent
        }
    }

    /// Today's editor: the name, the unit, the rows, the buttons and the questions, stacked.
    private var plainContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsName {
                Text(verbatim: ExerciseHowToCatalog.displayName(for: draft.name))
                    .font(.fernlet(.headerMedium))
                    .foregroundStyle(Color.bark)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
            }
            unitPicker
            setRows
            setButtons
            questions
        }
    }

    /// The World card's contents.
    private var framedContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
                Text(verbatim: ExerciseHowToCatalog.displayName(for: draft.name))
                    .font(MoveFont.rowTitle)
                    .foregroundStyle(look?.text ?? Color.bark)
                    .fernletWrappingText()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                FernletSegmentedPicker("Weight unit", selection: $draft.unit, options: LoadUnit.allCases) { unit in
                    Text(verbatim: SetLoadFormat.symbol(unit))
                }
                .frame(maxWidth: 120)
                .accessibilityIdentifier("\(identifier).unit")
            }
            FernletDottedRule()
            setRows
            setButtons
            questions
        }
    }

    /// One row per set, dotted rules between them under the look.
    private var setRows: some View {
        ForEach($draft.rows) { $row in
            let index = draft.rows.firstIndex { $0.id == row.id } ?? 0
            VStack(alignment: .leading, spacing: 10) {
                SetRowEditor(
                    row: $row, number: index + 1, unit: draft.unit,
                    inheritedWeight: draft.inheritedWeight(before: index), canRemove: draft.rows.count > 1,
                    identifier: "\(identifier).set\(index + 1)"
                ) { draft.removeSet(id: row.id) }
                if look != nil { FernletDottedRule() }
            }
        }
    }

    /// How the last rep went, and why the weight left the range, where they apply.
    @ViewBuilder private var questions: some View {
        if draft.asksLastRep {
            LastRepQuestion(selected: draft.lastRep, nextRep: (draft.rows.last?.reps ?? 0) + 1, identifier: "\(identifier).lastRep") { note in
                FernletFeedback.system.select(note, in: &draft.lastRep)
            }
        }
        if draft.hasRange {
            SetOverrideReasonChips(selected: $draft.overrideReason, identifier: "\(identifier).reason")
        }
    }

    /// lb / kg, for every weight in this lift.
    private var unitPicker: some View {
        SheetField("Weight unit", namesControl: true) {
            Picker(selection: $draft.unit) {
                ForEach(LoadUnit.allCases, id: \.self) { unit in
                    Text(verbatim: SetLoadFormat.symbol(unit))
                        .accessibilityLabel(Text(verbatim: SetLoadFormat.spokenName(unit)))
                        .tag(unit)
                }
            } label: {
                Text("Weight unit")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 200)
            .accessibilityIdentifier("\(identifier).unit")
        }
    }

    /// Add set (a row at the last reps, its weight repeating the set above) and Repeat last set.
    private var setButtons: some View {
        AdaptiveStack(spacing: 8, horizontalAlignment: .leading) {
            Button { draft.addSet() } label: { Text("Add set").frame(maxWidth: look == nil ? nil : .infinity) }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .disabled(draft.rows.count >= ExerciseResult.maxSets)
                .accessibilityIdentifier("\(identifier).addSet")
            Button { draft.repeatLastSet() } label: { Text("Repeat last set").frame(maxWidth: look == nil ? nil : .infinity) }
                .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
                .disabled(draft.rows.count >= ExerciseResult.maxSets)
                .accessibilityIdentifier("\(identifier).repeatLast")
        }
    }
}

// MARK: - One set

/// One set's row: "Set 2" with its remove button, then its reps on a stepper and its weight.
///
/// The reps and the weight sit side by side at standard sizes and stack at accessibility sizes
/// (`AdaptiveStack`), where each gets the full width and the numbers wrap rather than truncate.
/// The visible "Set 2" and "8 reps" are hidden from VoiceOver because the stepper already says both
/// ("Set 2: 8 reps").
///
/// World build (`b3-workout-exercise`): one line — "Set 1" over "10 reps", the framed − + stepper, the
/// framed weight field with its unit, and a small framed ✕ that removes the set.
struct SetRowEditor: View {
    @Binding var row: SetRowDraft
    let number: Int
    let unit: LoadUnit
    /// What a blank weight will repeat — shown as the field's prompt.
    let inheritedWeight: Double?
    let canRemove: Bool
    let identifier: String
    let onRemove: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        if look != nil {
            framedRow
        } else {
            plainRow
        }
    }

    /// Today's two-line row.
    private var plainRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Set \(number)")
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.bark)
                    .fernletWrappingText()
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                if canRemove { removeButton }
            }
            AdaptiveStack(spacing: 12, horizontalAlignment: .leading) {
                repsControl
                weightField
            }
        }
    }

    /// The World row: everything on one line, stacked at accessibility sizes.
    private var framedRow: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Set \(number)")
                        .font(MoveFont.rowTitle)
                    Text("\(row.reps) reps")
                        .font(FernletFramedFont.rowDetail)
                }
                .foregroundStyle(look?.text ?? Color.bark)
                .fixedSize()
                .accessibilityHidden(true)
                FernletStepper("Set \(number) reps", value: $row.reps, in: 0...LoggedSet.maxReps, step: 1)
                    .accessibilityValue(Text("\(row.reps) reps"))
                    .accessibilityInputLabels([Text("Set \(number) reps")])
                    .accessibilityIdentifier("\(identifier).reps")
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                weightField
                if canRemove { removeButton }
            }
        }
    }

    /// The remove button: a minus glyph today, a small framed ✕ under the World look.
    private var removeButton: some View {
        Button(action: onRemove) {
            if look != nil {
                FernletIcon(.close, scale: 2).frame(width: 30, height: 44)
            } else {
                Image(systemName: "minus.circle")
                    .font(.fernlet(.label))
                    .foregroundStyle(Color.slate)
            }
        }
        .buttonStyle(.plain)
        .fernletIconButton("Remove set \(number)")
        .accessibilityInputLabels([Text("Remove set \(number)")])
        .accessibilityIdentifier("\(identifier).remove")
    }

    /// "8 reps" and the − / + stepper that changes it.
    private var repsControl: some View {
        HStack(spacing: 8) {
            Text("\(row.reps) reps")
                .font(.fernlet(.stat))
                .foregroundStyle(Color.bark)
                .fernletWrappingText()
                .accessibilityHidden(true)
            Stepper(value: $row.reps, in: 0...LoggedSet.maxReps) {
                Text("Set \(number): \(row.reps) reps")
            }
            .labelsHidden()
            .accessibilityInputLabels([Text("Set \(number) reps")])
            .accessibilityIdentifier("\(identifier).reps")
        }
    }

    /// The weight, typed on the decimal pad, with the unit beside it. Blank repeats the set above,
    /// which the prompt shows.
    private var weightField: some View {
        HStack(spacing: 6) {
            TextField("Weight", text: $row.weight, prompt: .fieldPrompt(verbatim: promptText))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(look == nil ? .leading : .trailing)
                .sheetTextInput(font: .fernlet(.label))
                .frame(minWidth: look == nil ? 80 : 64, maxWidth: look == nil ? nil : 76)
                // The unit beside the field is drawn only, so the spoken name carries it.
                .accessibilityLabel(Text("Set \(number) weight, \(SetLoadFormat.spokenName(unit))"))
                .accessibilityInputLabels([Text("Set \(number) weight")])
                .accessibilityIdentifier("\(identifier).weight")
            Text(verbatim: SetLoadFormat.symbol(unit))
                .font(.fernlet(.label))
                .foregroundStyle(look?.dim ?? Color.slate)
                .fixedSize()
                .accessibilityHidden(true)
        }
    }

    /// The prompt: the weight a blank repeats, or "Weight" on a first set.
    private var promptText: String {
        guard let inheritedWeight else {
            return String(localized: "workout.sets.weightPrompt", defaultValue: "Weight",
                          comment: "Prompt in an empty per-set weight field (Edit workout, Log workout set by set).")
        }
        return SetRowDraft.text(for: inheritedWeight)
    }
}

// MARK: - A line with no sets

/// One of a logged workout's lines with no sets to correct ("Back squat 3 sets"), with a button that takes
/// it out of the log; no button when it is the only exercise left.
struct WorkoutPlainLineRow: View {
    let line: String
    let onRemove: (() -> Void)?
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        HStack(spacing: 6) {
            WorkoutExerciseRow(exercise: line)
                .accessibilityIdentifier("workout.edit.plainLine")
            if let onRemove {
                Button(action: onRemove) {
                    if look != nil {
                        FernletIcon(.close, scale: 2).frame(width: 30, height: 44)
                    } else {
                        Image(systemName: "minus.circle")
                            .font(.fernlet(.label))
                            .foregroundStyle(Color.slate)
                    }
                }
                .buttonStyle(.plain)
                .fernletIconButton("Remove \(WorkoutMeasurementEntry.drawnLine(line))")
                .accessibilityInputLabels([Text("Remove \(WorkoutMeasurementEntry.drawnLine(line))"), Text("Remove")])
                .accessibilityIdentifier("workout.edit.plainLine.remove")
            }
        }
    }
}

// MARK: - Effort and reason

/// "How did it feel?" — Easy · Good · Tough, optional, tap again to clear: asked after a workout of cardio
/// alone. A lift is asked ``LastRepQuestion`` instead. World build: the question is a section label over framed chips.
struct SetEffortChips: View {
    @Binding var selected: ExerciseEffort?
    let identifier: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if look != nil {
                SectionLabel("How did it feel?")
            } else {
                Text("How did it feel?")
                    .font(.fernlet(.labelSmall))
                    .foregroundStyle(Color.slate)
                    .fernletWrappingText()
            }
            FlowLayout(spacing: 8) {
                ForEach(ExerciseEffort.allCases, id: \.self) { effort in
                    Button { FernletFeedback.system.select(selected == effort ? nil : effort, in: &selected) } label: {
                        Self.label(effort)
                    }
                    .buttonStyle(ChipButtonStyle(selected: selected == effort))
                    .accessibilityIdentifier("\(identifier).\(effort.rawValue)")
                }
            }
        }
    }

    private static func label(_ effort: ExerciseEffort) -> Text {
        switch effort {
        case .easy: Text("Easy")
        case .good: Text("Good")
        case .tough: Text("Tough")
        }
    }
}

/// Why the weight left the prescribed range — the runner's override question, answerable or
/// correctable after the fact. Offered only for a lift that had a range.
struct SetOverrideReasonChips: View {
    @Binding var selected: OverrideReason?
    let identifier: String
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("If you went outside the range, why?")
                .font(.fernlet(.labelSmall))
                .foregroundStyle(look?.dim ?? Color.slate)
                .fernletWrappingText()
            FlowLayout(spacing: 8) {
                ForEach(OverrideReason.allCases, id: \.self) { reason in
                    Button { FernletFeedback.system.select(selected == reason ? nil : reason, in: &selected) } label: {
                        GuidedOverrideReasonPicker.label(reason)
                    }
                    .buttonStyle(ChipButtonStyle(selected: selected == reason))
                    .accessibilityIdentifier("\(identifier).\(reason.rawValue)")
                }
            }
        }
    }
}

// MARK: - "Is that weight right?" (w2)

extension SetWeightQuestion {
    /// The typed weight with its unit, in the person's number format ("500 lb").
    var weightText: String {
        GuidedLoadFormat.weight(weight, unit: unit == .kg ? .kilograms : .pounds)
    }

    /// The question itself: "500 lb? Last time was 50." or "500 lb? Your next heaviest set is 50."
    var titleText: String {
        let usualText = SetRowDraft.text(for: usual)
        switch reference {
        case .lastTime:
            return String(localized: "\(weightText)? Last time was \(usualText).",
                          comment: "Alert title before saving a typed set weight far above last time's. Arguments: the typed weight with its unit ('500 lb'), then last time's weight as a bare number ('50').")
        case .otherSets:
            return String(localized: "\(weightText)? Your next heaviest set is \(usualText).",
                          comment: "Alert title before saving a typed set weight far above the lift's other sets. Arguments: the typed weight with its unit ('500 lb'), then the next heaviest set's weight as a bare number ('50').")
        }
    }

    /// "Keep 500" — saves the weight as typed.
    var keepText: String {
        String(localized: "Keep \(SetRowDraft.text(for: weight))",
               comment: "Alert button that saves a typed set weight as it is. Argument: the weight as a bare number ('Keep 500').")
    }
}

extension View {
    /// The one calm question before a typed set weight far above the rest is saved (w2,
    /// ``SetWeightCheck``): "Keep 500" runs `onKeep` — the save the question interrupted — and
    /// "Fix it" goes back to the rows. Never a block: either answer leaves the person in charge.
    ///
    /// An `alert`, like every confirmation here (see `discardConfirmation`): on iOS 26 a confirmation
    /// dialog can hide its cancel button. The caller marks the value settled when it raises the
    /// question, so the same value is never asked about twice.
    func setWeightQuestion(_ question: Binding<SetWeightQuestion?>, onKeep: @escaping () -> Void) -> some View {
        fernletPrompt(
            Text(verbatim: question.wrappedValue?.titleText ?? ""),
            isPresented: Binding(get: { question.wrappedValue != nil }, set: { if !$0 { question.wrappedValue = nil } }),
            presenting: question.wrappedValue,
            tone: .ask
        ) { asked in
            FernletPromptButton(
                Text("Fix it", comment: "Alert button that goes back to the set rows so a mistyped weight can be corrected."),
                role: .cancel, identifier: "workout.sets.weightQuestion.fix")
            FernletPromptButton(Text(verbatim: asked.keepText), identifier: "workout.sets.weightQuestion.keep",
                                action: onKeep)
        }
    }
}

extension FernletStore {
    /// The weight `lift` was last logged at, read in `unit` — what a typed set weight is measured
    /// against before it is saved (w2). Nil for a lift never logged with a weight. One history rollup,
    /// so call it on Save, not while typing.
    func lastLoggedWeight(for lift: String, in unit: LoadUnit) -> Double? {
        let entry = exerciseHistoryEntry(named: lift)
        return SetWeightCheck.weight(entry?.lastWeight, unitToken: entry?.weightUnit, in: unit)
    }
}
