//
//  FriendWorkoutReviewSheet.swift
//  Fernlet
//
//  The friend's review of a shared workout (owner's picks, 2026-12-12): its exercises with weights from
//  the friend's own training, each one open to change, and the day it goes on. A trainer's plan keeps
//  its own review (`MessagesWorkoutPlanImportReviewSheet`).
//

import FernletLook
import SwiftUI
import FernletDomainModel
import FernletExchange
import FernletFoundation
import FernletUI

// MARK: - One exercise being changed

/// An exercise's reps while they are stepped: "8", "8-12", or a hold's "30 s".
struct FriendWorkoutReps: Equatable {
    /// The reps, or the lower end of a range; seconds for a hold.
    private(set) var low: Int
    /// The upper end; the same as ``low`` without a range.
    private(set) var high: Int
    /// Whether it is a timed hold.
    let isHold: Bool

    /// Reads `text`, or nil for reps that aren't numbers, which stay as they arrived.
    init?(_ text: String) {
        isHold = text.hasSuffix(" s")
        let numbers = isHold ? String(text.dropLast(2)) : text
        guard let scheme = RepScheme(numbers) else { return nil }
        low = scheme.low
        high = scheme.high
    }

    /// As the plan's line writes it.
    var text: String {
        let numbers = low == high ? "\(low)" : "\(low)-\(high)"
        return isHold ? "\(numbers) s" : numbers
    }

    /// One press of the stepper: a rep, or five seconds of a hold.
    var step: Int { isHold ? 5 : 1 }

    /// Whether `direction` (1 or -1) has room. A count that arrived past a bound can still come back.
    func canStep(_ direction: Int) -> Bool {
        let most = isHold ? 600 : LoggedSet.maxReps
        return direction > 0 ? high + step <= most : low - step >= (isHold ? 5 : 1)
    }

    /// Steps both ends of a range together; nothing past a bound.
    mutating func move(_ direction: Int) {
        guard canStep(direction) else { return }
        low += direction * step
        high += direction * step
    }
}

/// One exercise while it is being changed. The row is written only when the change is done, so a
/// half-typed weight is never read, and typing writes nothing but its own text.
struct FriendWorkoutRowDraft: Equatable {
    /// The row's id.
    let id: Int
    /// The sets on the stepper.
    var sets: Int
    /// The reps on the stepper; nil for reps that can't be stepped.
    var reps: FriendWorkoutReps?
    /// The weight as typed. Empty leaves it to Fernlet.
    var weight: String
    /// The unit the weight is typed in.
    let unit: LoadUnit

    /// A draft of `row`, its weight in the unit the row already shows, else `defaultUnit`.
    init(_ row: FriendWorkoutReview.Row, defaultUnit: LoadUnit) {
        id = row.id
        sets = row.sets
        reps = FriendWorkoutReps(row.reps)
        weight = SetRowDraft.text(for: row.typed?.value)
        unit = row.typed?.unit ?? row.fromTraining?.unit ?? row.theirs?.unit ?? defaultUnit
    }

    /// The typed weight to the tenth a plan's line keeps; nil when blank, unreadable or out of range.
    var typedWeight: FriendWorkoutReview.Weight? {
        guard let value = SetRowDraft.weight(from: weight) else { return nil }
        let kept = (value * 10).rounded() / 10
        return kept > 0 ? FriendWorkoutReview.Weight(value: kept, unit: unit) : nil
    }

    /// `row` with these changes. One left as it was stays exactly as it was.
    func applied(to row: FriendWorkoutReview.Row) -> FriendWorkoutReview.Row {
        guard row.id == id else { return row }
        var changed = row
        changed.sets = sets
        changed.reps = reps?.text ?? row.reps
        if weight != SetRowDraft.text(for: row.typed?.value) { changed.typed = typedWeight }
        return changed
    }
}

// MARK: - The sheet

/// The friend's review of a shared workout: weights from their own training, every exercise open to
/// change, and "Add to plan". Used for a card from Messages, an opened file and a nearby share.
///
/// The review is read once, when the sheet appears, so nothing the friend changed is lost to a redraw.
/// Adding lands as the plan review does (``ImportReviewLanding``). Cancel and a swipe add nothing and
/// leave the waiting copy where it is; a review with changes asks first.
struct FriendWorkoutReviewSheet: View {
    /// The shared workout.
    let packet: WorkoutPlanExchangePacket
    /// Who sent it, for a nearby share; nil for a card or a file.
    let sender: ReceivedShareSender?
    /// The friend's own store: their training, limits and calendar.
    let store: FernletStore
    /// Runs once the workout is saved, and says whether the waiting copy could be cleared.
    let onAdded: () -> Bool
    /// Runs when the review is closed by Cancel, by Discard, or after it landed. Not for a swipe, which
    /// the presenter's own binding already sees.
    let onClosed: () -> Void
    /// Blocks the sender of a nearby share, by the key their ``ReceivedShareSender`` offers.
    let onBlock: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var review: FriendWorkoutReview?
    /// The review as it was read, to tell whether anything changed.
    @State private var original: FriendWorkoutReview?
    @State private var title: String
    @State private var hasLoaded = false
    @State private var draft: FriendWorkoutRowDraft?
    @State private var day: Date
    private let openingDay: Date
    @State private var isAdding = false
    /// Set once the workout is saved, so trying again to clear the waiting copy never adds it twice.
    @State private var hasSaved = false
    @State private var errorMessage: String?
    @State private var landedLine: String?
    @State private var showsDiscard = false
    @State private var keyboardOverlap: CGFloat = 0

    /// A review of `packet`. `suggestedDayKey` is the day the sender planned it for, used when it isn't past.
    init(
        packet: WorkoutPlanExchangePacket, suggestedDayKey: String?, sender: ReceivedShareSender?, store: FernletStore,
        onAdded: @escaping () -> Bool, onClosed: @escaping () -> Void = {}, onBlock: @escaping (Data) -> Void = { _ in }
    ) {
        self.packet = packet
        self.sender = sender
        self.store = store
        self.onAdded = onAdded
        self.onClosed = onClosed
        self.onBlock = onBlock
        let opening = FernletDate.date(fromDayKey: Self.startDayKey(suggested: suggestedDayKey, today: store.todayKey)) ?? .now
        openingDay = opening
        _day = State(initialValue: opening)
        _title = State(initialValue: packet.plan.title)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content }
                        .padding(.horizontal, 18)
                        .padding(.top, 6)
                        .padding(.bottom, 24)
                }
                // Out of the way while a weight is typed: the keyboard's own Done floats where the button is, and
                // the two together hide the field.
                if keyboardOverlap == 0 { footer }
            }
            .fernletKeyboardOverlap($keyboardOverlap)
            .background(WorldPalette.paper)
            // The sender's own words: drawn verbatim, never as a catalog key.
            .fernletSheetToolbar(title: Text(verbatim: title), subtitle: sender.map { Self.sharedBy($0) }, onCancel: cancelAction)
            .modifier(ShareSenderBlock(sender: sender, subject: .workout, isHidden: isAdding, onBlock: onBlock))
            .keyboardDoneToolbar()
        }
        .interactiveDismissDisabled(isAdding || isDirty)
        .discardConfirmation(isPresented: $showsDiscard) { close() }
        .onAppear { loadOnce() }
    }

    /// "Shared by Robin". Its own keys: the recipe's "Shared by" agrees with a feminine noun in Spanish.
    private static func sharedBy(_ sender: ReceivedShareSender) -> Text {
        guard let name = sender.name else {
            return Text(verbatim: String(localized: "friendWorkout.sharedByNearby", defaultValue: "Shared by someone nearby",
                                         comment: "Under a shared workout's name in its review, when the person who shared it showed no name. The workout is what was shared."))
        }
        return Text(verbatim: String(localized: "friendWorkout.sharedBy", defaultValue: "Shared by \(name)",
                                     comment: "Under a shared workout's name in its review. Argument: who shared it. The workout is what was shared."))
    }

    // MARK: Content

    /// The lead line, the notes, the clashes, the day and the exercises.
    @ViewBuilder private var content: some View {
        if let review {
            Group {
                lead(review)
                notesCard(review)
                clashSection(review)
                daySection
                exercisesSection(review)
            }
            .disabled(isAdding || hasSaved)
        } else if hasLoaded {
            Text("Fernlet couldn't prepare this plan for import.")
                .font(FernletFramedFont.body)
                .foregroundStyle(Color.terracottaInk)
                .fernletWrappingText()
        }
    }

    /// Where the weights come from, or that there are none yet.
    private func lead(_ review: FriendWorkoutReview) -> some View {
        Group {
            if review.hasNoTrainingWeights {
                Text("You haven't logged these yet, so the weights are yours to fill in. You can leave them blank and pick when you start.")
            } else {
                Text("Weights come from your own training. Tap an exercise to change it.")
            }
        }
        .font(FernletFramedFont.body)
        .foregroundStyle(WorldPalette.bark)
        .fernletWrappingText()
    }

    /// The sender's notes, when a planned workout carries them.
    @ViewBuilder private func notesCard(_ review: FriendWorkoutReview) -> some View {
        if !review.notes.isEmpty {
            RecipeReviewCard(title: "Notes") {
                Text(verbatim: review.notes)
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
            }
        }
    }

    /// The exercises that clash with the friend's limits or equipment: on until turned off, as in a
    /// trainer's plan.
    @ViewBuilder private func clashSection(_ review: FriendWorkoutReview) -> some View {
        let clashes = review.rows.filter { $0.warning != nil }
        if !clashes.isEmpty {
            FernletFramedSection("Check these against your limits") {
                Text("These don't match what you told Fernlet you avoid or have. Turn one off to leave it out.")
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
                    .padding(.vertical, 12)
                ForEach(clashes) { row in
                    FriendWorkoutToggleRow(row: row, reason: row.warning, isOn: inclusion(of: row.id))
                }
            }
        }
    }

    /// The day it goes on: today or later.
    private var daySection: some View {
        FernletFramedSection {
            DatePicker(selection: $day, in: today..., displayedComponents: .date) {
                Text("Day")
                    .font(MoveFont.rowTitle)
                    .foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
            }
            .tint(Color.moss)
            .accessibilityIdentifier("friendWorkout.day")
        }
    }

    /// The start of today, as the store keeps it.
    private var today: Date { FernletDate.date(fromDayKey: store.todayKey) ?? Calendar.current.startOfDay(for: .now) }

    /// Every exercise in the workout's order. One that clashes and is off shows only in the section above.
    private func exercisesSection(_ review: FriendWorkoutReview) -> some View {
        FernletFramedSection {
            ForEach(review.rows.filter { $0.isIncluded || $0.warning == nil }) { row in
                exerciseRow(row)
            }
        }
    }

    /// One exercise: open for changes, a button that opens it, or a switch when it is off or is a line
    /// Fernlet can't split.
    @ViewBuilder private func exerciseRow(_ row: FriendWorkoutReview.Row) -> some View {
        if let draft, draft.id == row.id {
            FriendWorkoutRowEditor(row: row, draft: draftBinding(draft)) {
                setIncluded(row.id, false)
            } onDone: {
                commitDraft()
            }
        } else if row.isEditable, row.isIncluded {
            FriendWorkoutRowButton(row: row) { open(row) }
        } else {
            FriendWorkoutToggleRow(row: row, reason: nil, isOn: inclusion(of: row.id))
        }
    }

    /// Add to plan, or the "added" line in its place, under anything that went wrong.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let errorMessage {
                FernletNotice(text: Text(verbatim: errorMessage), tone: .warn) { EmptyView() }
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
            }
            if let landedLine {
                ImportLandedLine(text: landedLine)
                    .font(FernletFramedFont.bodyBold)
                    .foregroundStyle(WorldPalette.bark)
                    .padding(18)
            } else if review != nil {
                FernletSheetFooter {
                    Button("Add to plan") { add() }
                        .buttonStyle(ActionPillButtonStyle(.primary))
                        .disabled(isAdding || review?.includedRows.isEmpty != false)
                        .accessibilityIdentifier("friendWorkout.add")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(WorldPalette.paper)
    }

    // MARK: Changing it

    /// Reads the review the first time the sheet appears, and never again.
    private func loadOnce() {
        guard !hasLoaded else { return }
        hasLoaded = true
        let read = store.friendWorkoutReview(for: packet)
        review = read
        original = read
        // Drawn as the planned row will draw it, so a stock name reads in the friend's language.
        title = read?.plannedWorkout()?.displayedName ?? packet.plan.title
    }

    /// Whether closing would lose something the friend changed.
    private var isDirty: Bool {
        guard !hasSaved, let review else { return false }
        return Self.applying(draft, to: review) != original || day != openingDay
    }

    /// Opens `row`'s editor, keeping what was changed in the one that was open.
    private func open(_ row: FriendWorkoutReview.Row) {
        commitDraft()
        draft = FriendWorkoutRowDraft(row, defaultUnit: WorkoutLoadContextBuilder.defaultUnit(for: .current))
    }

    /// Writes the open editor's changes to its row and closes it.
    private func commitDraft() {
        review = review.map { Self.applying(draft, to: $0) }
        draft = nil
    }

    /// `review` with the open editor's changes.
    static func applying(_ draft: FriendWorkoutRowDraft?, to review: FriendWorkoutReview) -> FriendWorkoutReview {
        guard let draft else { return review }
        var changed = review
        changed.rows = review.rows.map { draft.applied(to: $0) }
        return changed
    }

    /// The open editor's draft. A field that writes back after its editor closed changes nothing.
    private func draftBinding(_ fallback: FriendWorkoutRowDraft) -> Binding<FriendWorkoutRowDraft> {
        Binding(get: { draft ?? fallback }, set: { if draft?.id == $0.id { draft = $0 } })
    }

    /// Whether the row `id` goes into the plan.
    private func inclusion(of id: Int) -> Binding<Bool> {
        Binding(get: { review?.rows.first { $0.id == id }?.isIncluded ?? false }, set: { setIncluded(id, $0) })
    }

    /// Puts a row in or leaves it out, keeping what was changed in its editor and closing it.
    private func setIncluded(_ id: Int, _ isIncluded: Bool) {
        if draft?.id == id { commitDraft() }
        guard let index = review?.rows.firstIndex(where: { $0.id == id }) else { return }
        review?.rows[index].isIncluded = isIncluded
    }

    // MARK: Closing and adding

    /// Cancel, which asks first when something was changed; none while the workout is being added.
    private var cancelAction: (() -> Void)? {
        guard !isAdding else { return nil }
        return { if isDirty { showsDiscard = true } else { close() } }
    }

    private func close() {
        onClosed()
        dismiss()
    }

    /// Saves the workout once, then lands as the plan review does. `isAdding` stays set through the
    /// beat, so a second tap, Cancel and the swipe are off until the sheet closes itself.
    private func add() {
        guard !isAdding, let current = review.map({ Self.applying(draft, to: $0) }) else { return }
        isAdding = true
        errorMessage = nil
        review = current
        draft = nil
        if !hasSaved {
            let dayKey = max(FernletDate.dayKey(for: day), store.todayKey)
            hasSaved = store.addFriendWorkout(current, on: dayKey)
        }
        let outcome = Self.outcome(isSaved: hasSaved, title: title, clear: onAdded)
        switch outcome {
        case .added(let line): landedLine = line
        case .caveat(let line), .failed(let line):
            isAdding = false
            errorMessage = line
        }
        Task { @MainActor in
            await ImportReviewLanding().answer(outcome) { close() }
        }
    }

    /// What one Add came to. `clear` runs only for a workout that was saved.
    static func outcome(isSaved: Bool, title: String, clear: () -> Bool) -> ImportReviewOutcome {
        guard isSaved else {
            return MessagesWorkoutPlanImportReviewSheet.outcome(for: ExchangeIntentServiceError.persistenceFailed)
        }
        return clear() ? MessagesWorkoutPlanImportReviewSheet.addedOutcome(title: title)
            : MessagesWorkoutPlanImportReviewSheet.savedNotClearedOutcome
    }

    /// The day the review opens on: the sender's when it is today or later, else today.
    static func startDayKey(suggested: String?, today: String) -> String {
        guard let suggested, suggested > today, FernletDate.date(fromDayKey: suggested) != nil else { return today }
        return suggested
    }
}

// MARK: - Rows

/// An exercise in the review: its sets and reps, and its weight. Tapping opens it.
private struct FriendWorkoutRowButton: View {
    let row: FriendWorkoutReview.Row
    let onOpen: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: onOpen) {
            AdaptiveStack(spacing: 12, horizontalAlignment: .leading) {
                FriendWorkoutRowWords(row: row)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if row.offersWeight { weight }
            }
            .padding(.vertical, 11)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityInputLabels([Text(verbatim: ExerciseHowToCatalog.displayName(for: row.name))])
        .accessibilityIdentifier("friendWorkout.row.\(row.id)")
    }

    /// The weight, tagged when it came from the friend's training; "Add weight" without one.
    private var weight: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if let shown = row.shownWeight {
                Text(verbatim: shown.text)
                    .font(MoveFont.rowTitle)
                    .foregroundStyle(WorldPalette.bark)
                if row.typed == nil { FernletTag("From your training") }
            } else {
                Text("Add weight")
                    .font(MoveFont.rowValue)
                    .foregroundStyle(look?.link ?? Color.mossInk)
            }
        }
    }
}

/// A row's name, its sets and reps, and what the sender lifted when they said.
private struct FriendWorkoutRowWords: View {
    let row: FriendWorkoutReview.Row

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: name)
                .font(MoveFont.rowTitle)
                .foregroundStyle(WorldPalette.bark)
            if row.isEditable {
                Text(verbatim: "\(row.sets) × \(row.reps)")
                if let more = row.moreInLine { Text(verbatim: WorkoutMeasurementEntry.drawnLine(more)) }
                if !row.offersWeight { Text("No weight needed") }
                if let theirs = row.theirs { Text("They did \(theirs.text)") }
            }
        }
        .font(FernletFramedFont.rowDetail)
        .foregroundStyle(WorldPalette.dim)
        .fernletWrappingText()
    }

    /// The catalog's name in the friend's language, or the line as a planned row draws it.
    private var name: String {
        row.isEditable ? ExerciseHowToCatalog.displayName(for: row.name) : WorkoutMeasurementEntry.drawnLine(row.line)
    }
}

/// A row with a switch: one that clashes (with why), one left out, or a line Fernlet can't split.
private struct FriendWorkoutToggleRow: View {
    let row: FriendWorkoutReview.Row
    let reason: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 3) {
                FriendWorkoutRowWords(row: row)
                if let reason {
                    Text(verbatim: reason)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(Color.terracottaInk)
                        .fernletWrappingText()
                }
            }
        }
        .tint(Color.moss)
        .toggleStyle(FernletFramedToggleStyle())
    }
}

/// An exercise open for changes: sets, reps and weight, "Back to Fernlet's 135 lb", Leave it out, Done.
private struct FriendWorkoutRowEditor: View {
    let row: FriendWorkoutReview.Row
    @Binding var draft: FriendWorkoutRowDraft
    let onLeaveOut: () -> Void
    let onDone: () -> Void
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: ExerciseHowToCatalog.displayName(for: row.name))
                .font(FernletFramedFont.cardTitle)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            steppers
            if row.offersWeight {
                weightField
                backToFernlets
            }
            if let theirs = row.theirs {
                Text("They did \(theirs.text)")
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
            }
            buttons
        }
        .padding(.vertical, 14)
    }

    @ViewBuilder private var steppers: some View {
        FernletStepper("Sets", value: $draft.sets, in: 1...ExerciseResult.maxSets, step: 1,
                       display: Text(verbatim: "\(draft.sets)"))
            .titled(label(Text("Sets")))
            .accessibilityIdentifier("friendWorkout.edit.sets")
        if let reps = draft.reps {
            // A hold reads "Reps 30 s", as the workout editor has it.
            FernletStepper("Reps", value: Text(verbatim: reps.text),
                           canDecrement: reps.canStep(-1), canIncrement: reps.canStep(1),
                           onDecrement: { draft.reps?.move(-1) }, onIncrement: { draft.reps?.move(1) })
                .titled(label(Text("Reps")))
                .accessibilityIdentifier("friendWorkout.edit.reps")
        }
    }

    /// The weight, typed on the decimal pad. Blank leaves it to Fernlet, whose weight the prompt shows.
    private var weightField: some View {
        AdaptiveStack(spacing: 12, horizontalAlignment: .leading) {
            label(Text("Weight"))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            HStack(spacing: 6) {
                TextField("Weight", text: $draft.weight, prompt: .fieldPrompt(verbatim: promptText))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .sheetTextInput(font: .fernlet(.label))
                    .frame(minWidth: 84, maxWidth: 110)
                    // The unit beside the field is drawn only, so the spoken name carries it.
                    .accessibilityLabel(Text(verbatim: "\(String(localized: "Weight")), \(SetLoadFormat.spokenName(draft.unit))"))
                    .accessibilityInputLabels([Text("Weight")])
                    .accessibilityIdentifier("friendWorkout.edit.weight")
                Text(verbatim: SetLoadFormat.symbol(draft.unit))
                    .font(FernletFramedFont.body)
                    .foregroundStyle(WorldPalette.dim)
                    .fixedSize()
                    .accessibilityHidden(true)
            }
        }
    }

    /// Fernlet's own weight, which a blank field keeps; "Weight" when there is none.
    private var promptText: String {
        row.fromTraining.map { SetRowDraft.text(for: $0.value) } ?? String(localized: "Weight")
    }

    /// Drops a typed weight that differs from Fernlet's.
    @ViewBuilder private var backToFernlets: some View {
        if let typed = draft.typedWeight, let own = row.fromTraining, typed != own {
            Button("Back to Fernlet's \(own.text)") { draft.weight = "" }
                .buttonStyle(.plain)
                .font(FernletFramedFont.sheetControl)
                .foregroundStyle(look?.link ?? Color.mossInk)
                .fernletTapTarget()
                .accessibilityIdentifier("friendWorkout.edit.back")
        }
    }

    private var buttons: some View {
        AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
            Button { onLeaveOut() } label: { Text("Leave it out").frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.destructive, size: .small))
                .accessibilityIdentifier("friendWorkout.edit.leaveOut")
            Button { onDone() } label: { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
                .accessibilityIdentifier("friendWorkout.edit.done")
        }
    }

    private func label(_ text: Text) -> some View {
        text
            .font(MoveFont.rowTitle)
            .foregroundStyle(WorldPalette.bark)
            .fernletWrappingText()
    }
}
