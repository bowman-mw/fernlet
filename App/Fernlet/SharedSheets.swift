import FernletLook
import SwiftUI
import FernletDomainModel
import FernletScoring
import FernletUI

/// Quick-log sheet for hydration: a transactional bottle-count editor (2026-08-21 redesign,
/// artboards 2c/2d/2c·AX5).
///
/// The sheet edits a **draft**: the stepper changes only local state, Done (top-right) commits,
/// and Cancel reverts — an accidental +3 followed by Cancel now costs nothing, where the old
/// live-writing sheet made it unrecoverable. Done commits the draft's **delta** against the seeded
/// baseline onto the LIVE committed count via ``FernletStore/setTodayBottleCount(_:)`` (floored at
/// 0 here, clamped 0…30 at the store boundary), so a bottle that arrived while the sheet was open —
/// the widget's `+1` drained on foreground, another device's sync, or Home's live-writing `+1`
/// overlay — is preserved rather than overwritten by a stale absolute, and a sheet held across
/// midnight applies only the delta to the new day. Swipe-dismiss is blocked while the draft differs
/// from that seeded baseline (never the live count, so an external bump cannot re-block the swipe),
/// leaving the two explicit exits as the only ones for a real edit. Bottle size and daily target
/// come from settings and are edited in ``SettingsSheet``, not here.
struct WaterSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var store: FernletStore
    /// Nil until seeded on appear so a re-render before `onAppear` shows the committed count.
    @State private var draftCount: Int?
    /// The committed count captured when the draft was seeded — the baseline the commit delta and
    /// the dirty check are both measured against, so an external write while the sheet is open is
    /// neither erased by Done nor treated as the user's own edit.
    @State private var seededCount: Int?

    private var committed: Int { store.day.bottleCount }
    private var draft: Int { draftCount ?? committed }
    /// The seeded baseline; equal to `draft` until `onAppear` seeds, so the sheet opens clean.
    private var seeded: Int { seededCount ?? draft }
    private var target: Int { store.settings.hydrationTarget }
    private var totalOz: Int { draft * store.settings.bottleOz }

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(
                title: "Water",
                subtitle: "\(store.settings.bottleOz) oz each · target \(target) bottles",
                onCancel: { dismiss() },
                onDone: {
                    // The DELTA against the seeded baseline, applied to the live count — never
                    // the drafted absolute, which goes stale the moment an external write lands.
                    store.setTodayBottleCount(max(0, committed + (draft - seeded)))
                    dismiss()
                }
            )
            ScrollView {
                VStack(spacing: 18) {
                    heroCount
                    // 2c·AX5: at AX5 everything between the hero and the stepper gives way — no
                    // glyphs, no oz total, no target line; the count states itself once. The
                    // .isAccessibilitySize branch below is the milder AX3 tier (2d).
                    if dynamicTypeSize < .accessibility5 {
                        if dynamicTypeSize.isAccessibilitySize {
                            accessibilityCountLines
                        } else {
                            bottleRow
                        }
                    }
                    stepper
                    if !dynamicTypeSize.isAccessibilitySize {
                        totalLine
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(20)
                .padding(.bottom, 10)
            }
            // VoiceOver's escape is Cancel here too; the swipe block below otherwise swallows it once
            // the count has moved, leaving the scrub silently dead. On the scrolling content, not the
            // whole sheet: SwiftUI copies an action on a plain container onto every child, and on the
            // header that made its small subtitle read as actionable to the audit (measured
            // 2026-10-18). The header's Cancel is one swipe away.
            .accessibilityAction(.escape) { dismiss() }
        }
        // World (b3-water): the sheet's paper.
        .fernletSheetStyle()
        // Keyed to the seeded baseline, not the live count: an external +1 must not re-block the
        // swipe (the draft it would "discard" is not an edit of the user's).
        .interactiveDismissDisabled(draft != seeded)
        .onAppear {
            if draftCount == nil {
                draftCount = committed
                seededCount = committed
            }
        }
    }

    /// The hero numeral IS the stepper's value, so the count is stated exactly once (2c).
    ///
    /// **T2-2 (accessibility-size degradation) convention.** The oz total (``totalLine``) is
    /// dropped at accessibility sizes and the whole size/target caption disappears at AX5 — and a
    /// view that is never *drawn* never enters the accessibility tree, so a user running Larger
    /// Text **and** VoiceOver lost both facts from speech too. They are re-attached here as
    /// `.accessibilityCustomContent`, which puts them on VoiceOver's More Content rotor.
    ///
    /// Attached at EVERY size rather than only the accessibility ones, deliberately: custom
    /// content at default importance is never spoken as part of the utterance, so it cannot
    /// double up with the drawn line, and an unbranched modifier cannot drift out of step with
    /// the layout branch it mirrors.
    private var heroCount: some View {
        VStack(spacing: 2) {
            // World (b3-water): today's bottles in Fraunces 76 over the word in dim ink.
            Text("\(draft)")
                .font(.custom(FernletFontName.frauncesSemiBold, size: 76, relativeTo: .largeTitle))
                .foregroundStyle(WorldPalette.bark)
                .contentTransition(.numericText())
            // Two keys on purpose: the number is drawn above the word, and the catalog's compiler refuses
            // a plural variation that does not show its number.
            Text(draft == 1 ? "bottle" : "bottles")
                .font(FernletFramedFont.field)
                .foregroundStyle(WorldPalette.dim)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityCustomContent("Total today", Text("\(totalOz) oz"))
        .accessibilityCustomContent("Target", Text("\(target) bottles"))
        // The count is this sheet's whole task, so it is ONE adjustable element: VoiceOver's swipe
        // up / down adds or removes a bottle and speaks the new value itself. Before, the number
        // was a label on a static element and the two buttons below changed it in silence.
        .accessibilityLabel("Water today")
        .accessibilityValue(countText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: step(by: 1)
            case .decrement: step(by: -1)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("water.count")
    }

    /// "1 bottle" / "N bottles" for the draft — the hero's spoken value, and the value the two
    /// stepper buttons carry so a double-tap on either is followed by the count it produced.
    /// One key, plural on the number: the catalog has "1 bottle".
    private var countText: Text {
        Text("\(draft) bottles")
    }

    /// The day's bottle cap, the same one `DiaryStore.addBottle` clamps to.
    static let maximumBottles = 30

    /// Moves the draft one bottle, inside `0...maximumBottles`, and plays how that step feels
    /// (``stepEvent(after:)``). The −/+ buttons and VoiceOver's adjustable action share it, so a
    /// swipe feels like a tap.
    private func step(by delta: Int) {
        let after = min(max(draft + delta, 0), Self.maximumBottles)
        draftCount = after
        FernletFeedback.system.play(Self.stepEvent(after: after))
    }

    /// What one −/+ step feels like: a `tick` per bottle, and `limit` at either end — on the step
    /// that reaches 0 or the cap (the button that would go further disables there), and on an
    /// adjust that can't move. Reaching the day's target is an ordinary tick: no goal is ever felt.
    static func stepEvent(after: Int) -> FernletFeedbackEvent {
        after <= 0 || after >= maximumBottles ? .limit : .tick
    }

    /// Bottles as a row of glyphs with a goldenrod tick after the target position — the target is
    /// a marker, never a second number masquerading as intake (2c).
    private var bottleRow: some View {
        HStack(spacing: 8) {
            ForEach(0..<glyphCount, id: \.self) { index in
                // Filled for each bottle in the draft, outlined for the rest: the count is carried by
                // shape at full strength. World (b3-water): pixel bottles, a gold mark after the target.
                WorldSpriteView(sprite: index < draft ? WorldSprites.bottle : WorldSprites.bottleEmpty, scale: 4)
                if index == target - 1 && target < glyphCount {
                    Rectangle()
                        .fill(WorldPalette.carbs)
                        .frame(width: 3, height: 28)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    /// At accessibility sizes up to AX4 the glyph row gives way to words: the count states itself
    /// once and the size/target caption merges into one line (2d). At AX5 these lines give way
    /// too (2c·AX5) — the body never renders this view there.
    private var accessibilityCountLines: some View {
        VStack(spacing: 4) {
            Text("\(draft) bottles · \(totalOz) oz")
                .font(.fernlet(.body))
                .foregroundStyle(Color.bark)
            Text(draft >= target
                 ? "\(store.settings.bottleOz) oz each. Target \(target), met."
                 : "\(store.settings.bottleOz) oz each. Target \(target).")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(Color.slate)
                .fernletWrappingText()
                .multilineTextAlignment(.center)
        }
    }

    /// Centred stepper directly under the bottle row: plus carries the moss fill because adding is
    /// what people come here to do; minus is the cream sibling, not a destructive control (2c).
    private var stepper: some View {
        HStack(spacing: 22) {
            stepButton(
                systemImage: "minus", accessibilityLabel: "Remove a bottle",
                fill: Color.cream, ink: Color.bark, stroke: 0.12, disabled: draft <= 0
            ) { step(by: -1) }
            .accessibilityValue(countText)
            stepButton(
                systemImage: "plus", accessibilityLabel: "Add a bottle",
                fill: Color.mossFill, ink: Color.onMoss, stroke: 0, disabled: draft >= Self.maximumBottles
            ) { step(by: 1) }
            .accessibilityValue(countText)
        }
        .frame(maxWidth: .infinity)
    }

    /// One circular stepper target: 56pt, 64pt at accessibility sizes (2d), 96pt at AX5 — where
    /// the stepper is nearly the whole sheet, the targets grow rather than shrink (2c·AX5).
    private func stepButton(
        systemImage: String,
        accessibilityLabel: LocalizedStringKey,
        fill: Color,
        ink: Color,
        stroke: Double,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let side: CGFloat
        if dynamicTypeSize >= .accessibility5 {
            side = 96
        } else if dynamicTypeSize.isAccessibilitySize {
            side = 64
        } else {
            side = 56
        }
        return Button {
            withAnimation(FernletMotion.fast) { action() }
        } label: {
            // World (b3-water): big framed squares, − on paper in moss ink, + on moss in white.
            Image(systemName: systemImage)
                .font(.title2.weight(.heavy))
                .foregroundStyle(systemImage == "plus" ? WorldPalette.onAccent : WorldPalette.mossInk)
                .frame(width: max(side, 64), height: max(side, 64))
                .background((systemImage == "plus" ? WorldPalette.accent : WorldPalette.paperLight)
                    .opacity(disabled ? 0.45 : 1), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(WorldPalette.ink, lineWidth: 2.5))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .fernletIconButton(accessibilityLabel)
    }

    /// The one italic total line — "Plenty." only once the target is met (2c).
    private var totalLine: some View {
        Text(draft >= target ? "\(totalOz) oz today. Plenty." : "\(totalOz) oz today.")
            .font(FernletFramedFont.field)
            .foregroundStyle(WorldPalette.dim)
    }

    /// Enough glyphs to show the target and the count, floored at 4 and capped at 12 (2c keeps the
    /// row decorative — beyond 12 the words carry the number).
    private var glyphCount: Int {
        max(4, min(max(target, draft), 12))
    }
}

/// Quick-log sheet for sleep: a quality picker plus optional hours and note fields.
///
/// Presented from the main view's quick-log flow. Pre-fills from today's existing sleep entry on
/// appear (so reopening edits rather than resets) and commits everything in one
/// `FernletStore.setSleep` call on Save — a swipe-down with unsaved edits raises the shared discard
/// confirmation rather than throwing the draft away. Chrome is the 2026-08-21 template: the
/// draft-guard header carries Cancel and the title; Save commits bottom-right.
struct SleepSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: FernletStore
    @State private var hours = ""
    @State private var quality: SleepQuality = .ok
    @State private var note = ""
    /// What `prefillFromToday` landed, so the dirty guard fires on real edits only (and never on the
    /// pre-fill itself).
    @State private var original = Draft()
    /// World build: the quality picker draws its moons under the framed look.
    @Environment(\.fernletFramedLook) private var sleepLook

    /// The three editable fields as one comparable value — the dirty check for the draft guard.
    private struct Draft: Equatable {
        var hours = ""
        var quality: SleepQuality = .ok
        var note = ""
    }

    private var draft: Draft { Draft(hours: hours, quality: quality, note: note) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    qualityPicker

                    // Side by side below accessibility sizes; stacked at them, where "(OPTIONAL)"
                    // alone is wider than half the sheet and both captions were cut mid-word.
                    AdaptiveStack(spacing: 12, horizontalAlignment: .leading, verticalAlignment: .top) {
                        SheetField("Hours (optional)", namesControl: true) {
                            TextField("7.5", text: $hours, prompt: .fieldPrompt("7.5"))
                                // A decimal pad, not the full alphabetic keyboard: "7.5" is the
                                // expected value and there are no letters in it.
                                .keyboardType(.decimalPad)
                                // The Vietnamese face is shorter at this size, too short a target: it takes the note's.
                                .sheetTextInput(font: FernletLanguage.app == .vietnamese ? nil : .fernlet(.label))
                        }
                        SheetField("Note (optional)") {
                            TextField("woke up twice...", text: $note, prompt: .fieldPrompt("woke up twice..."))
                                .submitLabel(.done)
                                .onSubmit { save() }
                                .sheetTextInput()
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 10)
                .logSheetFitHeight()
            }
            .onAppear(perform: prefillFromToday)

            SheetSaveBar { save() }
        }
        // World (b3-sleep): the sheet's paper.
        .fernletSheetStyle()
        .fernletDraftGuard(isDirty: draft != original, title: "Sleep") { dismiss() }
    }

    /// The four quality options, with the chosen option's description as a single line beneath.
    ///
    /// World look (owner, 2026-12-02): four framed slots in one row, each a moon that fills as the
    /// night gets better, over the quality's name (``LogSheetSlot``). Without the look, today's
    /// wrapping row of chips.
    private var qualityPicker: some View {
        SheetField("Quality") {
            VStack(alignment: .leading, spacing: 8) {
                if sleepLook != nil {
                    qualitySlots
                } else {
                    qualityChips
                }
                Text(quality.description)
                    .font(FernletFramedFont.field)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
        }
    }

    /// The four moons, Poor to Great, in equal columns (one under another at the accessibility text
    /// sizes). A tap feels as a chip's does.
    private var qualitySlots: some View {
        LogSheetSlotRow {
            ForEach(SleepQuality.allCases) { option in
                LogSheetSlot(sprite: Self.moon(for: option), label: Text(verbatim: option.label),
                             isSelected: quality == option) {
                    FernletFeedback.system.select(option, in: &quality)
                }
            }
        }
    }

    /// The quality options as one wrapping row of chips (no framed look).
    ///
    /// Four two-line cards pushed "Great", Hours and Note below the fold of a medium sheet (and left
    /// 1.5 options visible at accessibility sizes); chips fit the whole choice on one or two rows.
    /// ``ChipButtonStyle`` also carries the `.isSelected` trait, which the checkmark-only rows never
    /// exposed to VoiceOver.
    private var qualityChips: some View {
        FlowLayout(spacing: 8) {
            ForEach(SleepQuality.allCases) { option in
                Button(option.label) { FernletFeedback.system.select(option, in: &quality) }
                    .buttonStyle(ChipButtonStyle(selected: quality == option))
            }
        }
    }

    /// A sleep quality's moon: the lit part grows from a thin edge (Poor) to the full moon (Great).
    static func moon(for quality: SleepQuality) -> WorldSprite {
        switch quality {
        case .poor: LogSheetSprites.moonPoor
        case .ok: LogSheetSprites.moonOk
        case .good: LogSheetSprites.moonGood
        case .great: LogSheetSprites.moonGreat
        }
    }

    private func save() {
        store.setSleep(hours: validatedHours, quality: quality, note: note)
        // Game feel item 10: sleep lands like water, a soft tap and the pop with Game sounds on.
        FernletFeedback.system.play(.logLanded)
        dismiss()
    }

    /// Pre-fills the draft from today's existing sleep entry so reopening edits rather than resets.
    private func prefillFromToday() {
        guard let sleep = store.day.sleep else { return }
        let recordedHours = sleep.hours.map { String($0) } ?? ""
        quality = sleep.quality
        note = sleep.note
        hours = recordedHours
        // The baseline the discard prompt compares against — the values just landed, so an untouched
        // reopen of an existing entry is clean and dismisses without a dialog.
        original = Draft(hours: recordedHours, quality: sleep.quality, note: sleep.note)
    }

    /// The typed hours, validated at this boundary (R5): `Double("nan")` is NaN and `Double("1e400")`
    /// is infinity, and a non-finite value in the day record makes the snapshot's `JSONEncoder` throw
    /// — losing the whole day's save. Out-of-range or unparseable text saves as "no hours recorded"
    /// rather than as a number nothing downstream can use.
    private var validatedHours: Double? {
        guard let parsed = LocaleTolerantNumber.double(from: hours),
              parsed.isFinite, (0...24).contains(parsed) else { return nil }
        return parsed
    }
}

/// What Plan goals' one bottom button does, worked out from the draft.
nonisolated enum GoalsSheetStep: Equatable, Sendable {
    /// Only the goal type changed: save it and close.
    case saveGoalType
    /// Craft a goal set from the level, interests and constraints.
    case craft
    /// Commit the crafted set, and the goal type if it changed.
    case accept

    /// - Parameters:
    ///   - hasProposal: A crafted set is on screen.
    ///   - changedGoalType: The goal type differs from the saved one.
    ///   - editedPlan: The level, interests or constraints were touched.
    static func next(hasProposal: Bool, changedGoalType: Bool, editedPlan: Bool) -> GoalsSheetStep {
        if hasProposal { return .accept }
        return changedGoalType && !editedPlan ? .saveGoalType : .craft
    }
}

/// Move's goal sheet: the goal type (Wellness, Strength…), and a two-phase plan for the goals under it:
/// describe level/interests/constraints, then review and accept the crafted set.
///
/// Presented from Move's Goal segment. The goal type is the one Settings › Goal & nutrition sets, with the
/// same summary lines, because it changes nutrition targets as well as workouts. "Craft" runs
/// `WorkoutPlanner.defaultGoals` on-device (the copy says so explicitly — health details never leave the
/// phone). Everything here is a draft: only "Save" (when just the goal type changed) or "Accept" commits,
/// the latter replacing the store's goals wholesale via `FernletStore.replaceGoals`. Dismissing at
/// either phase changes nothing. The draft-guard header carries Cancel and the phase title.
struct GoalsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: FernletStore
    /// Kept in sync with `isDirty`'s untouched-level check below.
    @State private var level = "intermediate"
    @State private var interests = ""
    @State private var constraints = ""
    @State private var proposed: [FitnessGoal] = []
    /// The goal type picked here, not saved until the sheet's button commits it. Nil until one is picked.
    @State private var pickedGoal: GoalType?
    /// World build (`b3-goals`): the sheet's paper under the framed look.
    @Environment(\.fernletFramedLook) private var goalsLook
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if proposed.isEmpty {
                        goalTypeField

                        SheetField("Current level") { levelPicker }

                        SheetField("Interests") {
                            TextField("strength, running, mobility", text: $interests,
                                      prompt: .fieldPrompt("strength, running, mobility"))
                                .sheetTextInput()
                        }

                        SheetField("Constraints") {
                            TextField("shoulder issues, hotel gyms only", text: $constraints,
                                      prompt: .fieldPrompt("shoulder issues, hotel gyms only"))
                                .sheetTextInput()
                        }

                        // World build (`b3-goals`): a framed notice with the pixel lock.
                        FernletNotice("Goals are crafted entirely on your device — your health details never leave your phone.") {
                            FernletIcon(.lock)
                        }
                    } else {
                        VStack(spacing: 8) {
                            ForEach(proposed) { goal in
                                GoalRow(goal: goal)
                            }
                        }
                    }
                }
                .padding(20)
                .padding(.bottom, 10)
                .logSheetFitHeight()
            }

            stepBar
        }
        .background((goalsLook?.paper ?? Color.parchment).ignoresSafeArea())
        .fernletDraftGuard(
            isDirty: isDirty,
            title: proposed.isEmpty ? "Plan goals" : "Review goals"
        ) { dismiss() }
    }

    /// The goal type on show: the one picked here, else the saved one.
    private var goalType: GoalType { pickedGoal ?? store.settings.selectedGoal }

    /// Whether the sheet holds a goal type that is not the saved one.
    private var changedGoalType: Bool { goalType != store.settings.selectedGoal }

    /// The goal type as a dropdown, with what the choice sets up under it (the Settings card's own lines).
    private var goalTypeField: some View {
        SheetField("Goal") {
            VStack(alignment: .leading, spacing: 10) {
                FernletDropdown("Goal", selection: Binding(get: { goalType }, set: { pickedGoal = $0 }),
                                options: GoalType.allCases, showsLabel: false, fullWidth: true) {
                    Text(verbatim: $0.displayName)
                }
                .accessibilityIdentifier("goals.goalType")
                GoalTypeSummary(goal: goalType, weightManagementDeficitPercent:
                    NutritionTargetCalculator.weightManagementDeficitPercent(for: store.settings))
            }
        }
    }

    /// The bottom button for this moment (``GoalsSheetStep``).
    @ViewBuilder
    private var stepBar: some View {
        switch GoalsSheetStep.next(hasProposal: !proposed.isEmpty, changedGoalType: changedGoalType,
                                   editedPlan: editedPlan) {
        case .saveGoalType:
            SheetSaveBar {
                commitGoalType()
                dismiss()
            }
        case .craft:
            SheetSaveBar(label: "Craft") {
                proposed = WorkoutPlanner.defaultGoals(level: level, interests: interests, constraints: constraints)
            }
        case .accept:
            SheetSaveBar(label: "Accept") {
                commitGoalType()
                store.replaceGoals(proposed)
                dismiss()
            }
        }
    }

    /// Saves a changed goal type the way Settings does, Bodybuilding's one-time Bathroom tile included.
    private func commitGoalType() {
        guard changedGoalType else { return }
        store.setSelectedGoal(goalType)
        store.seatBathroomTileIfNeeded()
    }

    /// The level choice. World look (owner, 2026-12-02): three steps, Beginner to Advanced, with a flag
    /// on the chosen one (``GoalLevelSteps``). At the accessibility text sizes, and without the look,
    /// today's chips: a step's name has a third of the sheet's width, too little for large text.
    @ViewBuilder
    private var levelPicker: some View {
        if goalsLook != nil, !dynamicTypeSize.isAccessibilitySize {
            // `level` holds the frozen token WorkoutPlanner.defaultGoals parses; a step draws the
            // level's localized name.
            GoalLevelSteps(selected: level) { option in
                FernletFeedback.system.select(option.rawValue, in: &level)
            }
        } else {
            FlowLayout(spacing: 8) {
                // `level` holds the frozen token WorkoutPlanner.defaultGoals parses; the
                // chip draws the level's localized name (it drew `rawValue.capitalized`).
                ForEach(ExperienceLevel.allCases) { option in
                    Button(option.displayName) { FernletFeedback.system.select(option.rawValue, in: &level) }
                        .buttonStyle(ChipButtonStyle(selected: level == option.rawValue))
                }
            }
        }
    }

    /// Anything typed, picked, or crafted but not yet accepted. A crafted-but-unaccepted set counts:
    /// swiping the sheet away there silently discards the plan the user just asked for.
    private var isDirty: Bool {
        !proposed.isEmpty || changedGoalType || editedPlan
    }

    /// Whether anything that shapes the crafted goals was touched.
    private var editedPlan: Bool {
        level != "intermediate"
            || !interests.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !constraints.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Plan goals' level choice as three steps (owner, 2026-12-02): Beginner, Intermediate and Advanced
/// are blocks of rising height on one ink baseline, the chosen block in the accent with a flag standing
/// on it, and each level's name under its block (the chosen name bold, in the link ink).
///
/// One `Button` per level: the whole column is the touch target, VoiceOver hears the level's name and
/// "selected" on the chosen one, and the art says nothing. The steps play no feedback: the caller does.
struct GoalLevelSteps: View {
    /// The chosen level's frozen token (`ExperienceLevel.rawValue`).
    let selected: String
    /// What a tap on a level does.
    let onSelect: (ExperienceLevel) -> Void
    @Environment(\.fernletFramedLook) private var look

    /// The flag's points per sprite pixel.
    private static let flagScale: CGFloat = 2
    /// The frame's width, and how far neighbouring steps overlap so their sides are one line.
    private static let frameWidth = FernletFramedLook.frameWidth

    /// A level's block height in points: each step 20 pt above the last.
    static func blockHeight(for level: ExperienceLevel) -> CGFloat {
        switch level {
        case .beginner: 18
        case .intermediate: 38
        case .advanced: 58
        }
    }

    /// The room every column keeps above the baseline: the tallest block, the flag on it, and 2 pt of air.
    static var stageHeight: CGFloat {
        blockHeight(for: .advanced) + CGFloat(WorldSprites.flag.height) * flagScale + 2
    }

    var body: some View {
        HStack(alignment: .top, spacing: -Self.frameWidth) {
            ForEach(ExperienceLevel.allCases) { level in
                step(level)
            }
        }
    }

    /// One level: its block on the baseline (the flag on it when chosen) over its name.
    private func step(_ level: ExperienceLevel) -> some View {
        let isChosen = selected == level.rawValue
        return Button { onSelect(level) } label: {
            VStack(spacing: 6) {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    if isChosen {
                        WorldSpriteView(sprite: WorldSprites.flag, scale: Self.flagScale)
                    }
                    block(height: Self.blockHeight(for: level), isChosen: isChosen)
                }
                .frame(height: Self.stageHeight)
                .frame(maxWidth: .infinity)
                // The shared baseline: each column draws its stretch of it over its block's bottom edge.
                .overlay(alignment: .bottom) {
                    (look?.ink ?? WorldPalette.ink).frame(height: Self.frameWidth)
                }
                Text(verbatim: level.displayName)
                    .font(isChosen ? FernletFramedFont.rowValueBold : FernletFramedFont.rowValue)
                    .foregroundStyle(isChosen ? (look?.link ?? WorldPalette.mossInk) : (look?.text ?? WorldPalette.bark))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: level.displayName))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// A step's block: raised paper, or the accent when chosen, framed in ink with rounded top corners.
    private func block(height: CGFloat, isChosen: Bool) -> some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5)
        return shape
            .fill(isChosen ? (look?.accent ?? WorldPalette.accent) : (look?.raised ?? WorldPalette.paperLight))
            .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: Self.frameWidth))
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }
}

/// Quick-log sheet for personal care: the user's tasks grouped by time of day, each a tap-to-toggle
/// note on a pin board.
///
/// Presented from the main view's quick-log flow. Toggles commit to ``FernletStore`` immediately
/// (`togglePersonalCareTask`), so this is a live-editing sheet under the 2026-08-21 template: Done
/// sits top-right in the header and is the whole exit — no bottom bar. The task list itself is
/// authored in ``SettingsSheet``'s personal-care section; this sheet only checks things off.
///
/// World look (owner, 2026-12-02): the tasks are paper notes on a felt board (``CarePinBoard``), and a
/// tap stamps one. The sheet shows no count and marks nothing as skipped; a fresh board comes every
/// morning. Without the framed look it draws the rows it drew before.
struct HygieneSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// World build: the pin board is drawn under the framed look.
    @Environment(\.fernletFramedLook) private var careLook
    var store: FernletStore

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: "Personal care", onDone: { dismiss() })
            ScrollView {
                Group {
                    if let careLook {
                        board(careLook)
                    } else {
                        careRows
                    }
                }
                .padding(20)
                .padding(.bottom, 10)
                .logSheetFitHeight()
            }
        }
        // World (b3-hygiene): the sheet's paper.
        .fernletSheetStyle()
    }

    /// The pin board, and under it the two lines that say how it works.
    private func board(_ look: FernletFramedLook) -> some View {
        let tasks = store.personalCareTasks
        let doneIDs = Set(tasks.filter { store.isPersonalCareTaskCompleted($0) }.map(\.id))
        return VStack(alignment: .leading, spacing: 14) {
            CarePinBoard(groups: CareBoardRules.groups(of: tasks), doneIDs: doneIDs, look: look, onToggle: toggle)
                .environment(\.careTaskCounts, Dictionary(uniqueKeysWithValues: tasks.filter(\.isCounter).map { ($0.id, store.personalCareCount($0)) }))
            VStack(alignment: .leading, spacing: 4) {
                Text("Fresh board every morning. Nothing carries over.")
                    .fernletWrappingText()
                Text("Change the notes in Settings › Personal care tasks.")
                    .fernletWrappingText()
            }
            .font(FernletFramedFont.note)
            .foregroundStyle(look.dim)
        }
    }

    /// Stamps a note, or lifts its stamp, and plays what the Home care card plays for the same tap.
    private func toggle(_ task: PersonalCareTask) {
        let wasDone = store.isPersonalCareTaskCompleted(task)
        store.togglePersonalCareTask(task)
        // A counter's tap counts one more (a stamp landing) until the tap that starts it over.
        if task.isCounter {
            FernletFeedback.system.play(store.personalCareCount(task) == 0 ? .tick : .logged)
            return
        }
        guard let event = Self.toggleEvent(wasDone: wasDone, isDone: store.isPersonalCareTaskCompleted(task)) else { return }
        FernletFeedback.system.play(event)
    }

    /// What a tap on a note feels like: `logged` when it stamped the note (a check-off landed in
    /// place), `tick` when it lifted the stamp (just a changed choice), nothing when the tap changed
    /// nothing. The Home care card's pair (B11).
    static func toggleEvent(wasDone: Bool, isDone: Bool) -> FernletFeedbackEvent? {
        guard wasDone != isDone else { return nil }
        return isDone ? .logged : .tick
    }

    /// The rows the sheet drew before the pin board, one framed section per group (no framed look).
    private var careRows: some View {
        VStack(alignment: .leading, spacing: 22) {
            // Typed `CareGroup` rather than the raw `groups` strings: the heading now
            // renders the localized label while the filter still matches the FROZEN
            // persisted token, which is the whole point of the fork.
            ForEach(PersonalCareTask.groupCases) { group in
                let tasks = store.personalCareTasks.filter { $0.careGroup == group }
                if !tasks.isEmpty {
                    SheetField(verbatim: group.label) {
                        VStack(spacing: 6) {
                            ForEach(tasks) { task in
                                careTaskRow(task)
                            }
                        }
                    }
                }
            }
        }
    }

    /// One tap-to-toggle completion row with the checkmark state exposed to VoiceOver. World
    /// (b3-hygiene): a framed row with the task's pixel icon; a done row turns moss with a framed tick.
    private func careTaskRow(_ task: PersonalCareTask) -> some View {
        let isDone = store.isPersonalCareTaskCompleted(task)
        return Button { store.togglePersonalCareTask(task) } label: {
            HStack(spacing: 12) {
                // At accessibility sizes the glyph gives way (the unwell row's convention): beside
                // it, a one-word task like "Deodorant" was wider than the space left and was cut.
                // Only the glyph is conditional, so the title stays the same view at every size.
                if !dynamicTypeSize.isAccessibilitySize {
                    WorldPlaqueIcon(sprite: PersonalCareSprites.sprite(forSymbol: task.systemImage), scale: 2,
                                    tint: PersonalCareSprites.tint(forSymbol: task.systemImage))
                        .frame(minWidth: 20)
                }
                Text(task.displayLabel)
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark)
                Spacer()
                if task.isCounter {
                    Text(verbatim: "\(store.personalCareCount(task))/\(task.targetCount)")
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(WorldPalette.bark)
                }
                CareTickBox(isDone: isDone)
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 54)
            .background(isDone ? WorldPalette.sage : WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(isDone ? WorldPalette.moss : WorldPalette.ink, lineWidth: 2.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        // The checkmark glyph was the only "done" cue and it carries no label, so VoiceOver read a
        // finished task identically to an unfinished one.
        .accessibilityValue(isDone ? "completed" : "not done yet")
        .accessibilityAddTraits(isDone ? [.isSelected] : [])
    }
}
