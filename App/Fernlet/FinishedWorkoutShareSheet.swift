//
//  FinishedWorkoutShareSheet.swift
//  Fernlet
//
//  "Share Push day" (owner's picks, 2026-12-12): the lines a friend gets, the "Include your weights"
//  switch, what stays with the person, and the four ways to send it. What each way carries comes from
//  ``FinishedWorkoutShare``, so the list drawn here and the thing sent are the same lines.
//

import FernletDomainModel
import FernletExchange
import FernletFoundation
import FernletUI
import SwiftUI

/// Shares one finished workout from its row in Move or a past day.
///
/// The exercises Fernlet can read always go. A line the person wrote their own way has a tick box and
/// stays out until they tick it. The weights switch writes `FernletSettings.workoutShareIncludesWeights`,
/// so it stays how they left it; it is hidden when no line that would go has a weight.
struct FinishedWorkoutShareSheet: View {
    let share: FinishedWorkoutShare
    /// The workout's name as the screen draws it.
    let name: String
    var store: FernletStore

    @Environment(\.dismiss) private var dismiss
    /// The lines that go, by id.
    @State private var included: Set<Int>

    init(share: FinishedWorkoutShare, name: String, store: FernletStore) {
        self.share = share
        self.name = name
        self.store = store
        _included = State(initialValue: share.readableIDs)
    }

    /// Whether the weights go: the switch, and only while a line that goes has one.
    private var includesWeights: Bool {
        store.settings.workoutShareIncludesWeights && share.hasWeights(including: included)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    FernletFramedSection("What they get") {
                        ForEach(share.lines) { line in
                            if line.isReadable {
                                FinishedWorkoutShareLineRow(line: line, includesWeights: includesWeights)
                            } else {
                                tickRow(line)
                            }
                        }
                    }
                    if share.hasWeights(including: included) {
                        FernletFramedSection { weightsSwitch }
                    }
                    Text("Your notes, how hard it felt, your calories and heart rate, and when you did it stay with you.")
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                        .padding(.horizontal, 6)
                    WorkoutShareWays(
                        name: name, hasNothingToSend: included.isEmpty, store: store,
                        packet: { try share.packet(including: included, includesWeights: includesWeights) },
                        text: { share.text(named: name, including: included, includesWeights: includesWeights) }
                    )
                }
                .padding(.horizontal, 18)
                .padding(.top, 6)
                .padding(.bottom, 24)
            }
            .background(WorldPalette.paper)
            .fernletSheetToolbar(title: Text(verbatim: Self.title(for: name)), onDone: { dismiss() })
        }
    }

    /// "Share Push day". The planned workout's sheet (``PlannedWorkoutShareSheet``) is titled with it too.
    static func title(for name: String) -> String {
        String(localized: "workoutShare.title", defaultValue: "Share \(name)",
               comment: "Title of the sheet that shares a finished workout. Argument: the workout's name, e.g. 'Push day'.")
    }

    /// A line Fernlet can't split into sets: the person's own words, sent only when ticked.
    private func tickRow(_ line: FinishedWorkoutShare.Line) -> some View {
        let isOn = included.contains(line.id)
        return Button {
            if isOn { included.remove(line.id) } else { included.insert(line.id) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                ShoppingCheckbox(isOn: isOn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: line.text)
                        .font(FernletFramedFont.rowTitleBold)
                        .foregroundStyle(WorldPalette.bark)
                        .fernletWrappingText()
                    Text("You wrote this yourself, and Fernlet can't split it into sets. It stays out unless you tick it.")
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(WorldPalette.dim)
                        .fernletWrappingText()
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityInputLabels([Text(verbatim: line.text)])
        .accessibilityIdentifier("workoutShare.line.tick")
    }

    private var weightsSwitch: some View {
        Toggle(isOn: weightsBinding) {
            FernletRowLabel(
                title: Text("Include your weights").font(FernletFramedFont.rowTitleBold),
                detail: store.settings.workoutShareIncludesWeights
                    ? Text("They see what you lifted. Fernlet still works out their own.")
                    : Text("They get the exercises, sets and reps.")
            )
        }
        .padding(.vertical, 8)
        .accessibilityInputLabels([Text("Include your weights")])
        .accessibilityIdentifier("workoutShare.includeWeights")
    }

    /// The setting as a binding that schedules its save, as Settings › Sharing's switches do.
    private var weightsBinding: Binding<Bool> {
        Binding(
            get: { store.settings.workoutShareIncludesWeights },
            set: { newValue in
                store.settings.workoutShareIncludesWeights = newValue
                store.scheduleSnapshotSave()
            }
        )
    }
}

/// One exercise that goes: its name, and its sets and reps with the weight while the weights go. One
/// VoiceOver element, the value under the name at the accessibility text sizes.
struct FinishedWorkoutShareLineRow: View {
    let line: FinishedWorkoutShare.Line
    let includesWeights: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(verbatim: shownName)
                .font(FernletFramedFont.rowTitleBold)
                .foregroundStyle(WorldPalette.bark)
                .fernletWrappingText()
                .frame(maxWidth: .infinity, alignment: .leading)
            if let value = line.sentValue(includesWeights: includesWeights) {
                Text(verbatim: value)
                    .font(FernletFramedFont.rowValue)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
                    .layoutPriority(1)
            }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    /// A timed line ("Rowing machine - 20 min") is drawn as Move draws it; an exercise by its name.
    private var shownName: String {
        line.setsAndReps == nil ? WorkoutMeasurementEntry.drawnLine(line.text) : line.name
    }
}

extension FinishedWorkoutShare.Line {
    /// "3 × 8", or "3 × 8 · 185 lb" when the weights go; nil for a line with no sets.
    func sentValue(includesWeights: Bool) -> String? {
        guard let setsAndReps else { return nil }
        guard includesWeights, let weightText else { return setsAndReps }
        return "\(setsAndReps) · \(weightText)"
    }
}

/// What "Send in Messages" can send for a workout: a card, or its `.fernletplan` when it is too long.
enum FinishedWorkoutMessagesOffer: Equatable {
    /// It fits a Fernlet card.
    case card
    /// Too long for a card; the draft takes the file.
    case file
    /// Neither; the row says to share it as text.
    case unavailable

    /// Tries the card by building its URL, with a planned workout's day in it, then the file.
    init(_ packet: WorkoutPlanExchangePacket, scheduledStartDayKey: String? = nil) {
        do {
            _ = try ExchangeMessageEnvelope(workoutPlan: packet, scheduledStartDayKey: scheduledStartDayKey).messageURL()
            self = .card
        } catch ExchangePacketError.tooLarge, ExchangePacketError.invalidMessageURL,
                ExchangePacketError.invalidCardMetadata {
            do {
                _ = try ExchangeMessageFile(workoutPlan: packet)
                self = .file
            } catch {
                self = .unavailable
            }
        } catch {
            self = .unavailable
        }
    }
}

/// The ways out, each a row of one section: a Messages draft, readable text, the workout's file, and a
/// Fernlet nearby. All four send what the sheet above them lists, for a finished workout or a planned one.
///
/// After a Messages draft closes, one line says "Sent in Messages." or that it failed, spoken and felt
/// as the recipe sheet's is (``RecipeShareElsewhereCard``); a cancelled one says nothing.
struct WorkoutShareWays: View {
    /// The workout's name as the screen draws it.
    let name: String
    /// Whether every line is left out, which turns the ways off.
    var hasNothingToSend = false
    /// A planned workout's day, which its card suggests; nil for a finished one, whose day never goes.
    var scheduledStartDayKey: String?
    var store: FernletStore
    /// The packet every way but text sends.
    let packet: () throws -> WorkoutPlanExchangePacket
    /// The same workout as readable text.
    let text: () -> String

    @State private var composing: ComposedRecipeCard?
    @State private var sharingText: RecipeShareTextItemSource?
    @State private var sharingFile: SharedFile?
    /// The file on disk while its share sheet is up, deleted when that closes however it closes.
    @State private var writtenFile: URL?
    @State private var sendingNearby: NearbyDraft?
    @State private var outcome: Outcome?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FernletFramedSection {
                messagesRow
                    .sheet(item: $composing) { card in
                        RecipeMessageComposer(content: card.content) { finishMessage($0) }
                            .ignoresSafeArea()
                    }
                textRow
                    .sheet(item: $sharingText) { source in
                        ActivityShareView(items: [source]) { sharingText = nil }
                            .presentationDetents([.medium, .large])
                            .ignoresSafeArea()
                    }
                fileRow
                    .sheet(item: $sharingFile, onDismiss: discardFile) { file in
                        ActivityShareView(items: [file.url]) { sharingFile = nil }
                            .presentationDetents([.medium, .large])
                            .ignoresSafeArea()
                    }
                nearbyRow
                    .sheet(item: $sendingNearby) { draft in
                        WorkoutNearbyShareSheet(title: name, packet: draft.packet, store: store)
                            .fernletSheet()
                    }
            }
            .disabled(hasNothingToSend)
            if let outcome {
                Text(outcome.message)
                    .font(FernletFramedFont.note)
                    .foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
                    .padding(.horizontal, 6)
                    .accessibilityIdentifier("workoutShare.outcome")
            }
        }
    }

    // MARK: Messages

    @ViewBuilder private var messagesRow: some View {
        if !RecipeMessageComposer.canSendText {
            noteRow("Messages isn't set up on this iPhone, so share the workout as text.")
        } else {
            switch messagesOffer {
            case .card:
                wayRow("Send in Messages", "A Fernlet workout they can open and change.", sprite: WorldSprites.bubble,
                       identifier: "workoutShare.messages", action: compose)
            case .file:
                wayRow("Send in Messages", "Too long for a card, so it goes as a Fernlet workout file.",
                       sprite: WorldSprites.bubble, identifier: "workoutShare.messagesAsFile", action: composeFile)
            case .unavailable:
                noteRow("This workout can't go on a Messages card. Share it as text instead.")
            }
        }
    }

    /// What Messages can take for the lines that would go. A file this device's Messages won't attach is
    /// no offer. With nothing ticked the row keeps its usual words, dimmed.
    private var messagesOffer: FinishedWorkoutMessagesOffer {
        guard !hasNothingToSend else { return .card }
        do {
            let offer = FinishedWorkoutMessagesOffer(try packet(), scheduledStartDayKey: scheduledStartDayKey)
            return offer == .file && !Self.canSendFile ? .unavailable : offer
        } catch {
            FernletAuditLog.log("workoutShare.messagesCard.unavailable", context: ["error": String(describing: error)])
            return .unavailable
        }
    }

    private static var canSendFile: Bool {
        RecipeMessageComposer.canSend(fileOfType: ExchangeMessageFile.workoutPlanTypeIdentifier)
    }

    /// Opens the draft with the card, after checking Messages AGAIN: presenting a composer on a device
    /// that can't send throws (``RecipeMessageComposer``).
    private func compose() {
        present(when: RecipeMessageComposer.canSendText) {
            .card(try FernletMessagesCard.workoutMessage(for: try packet(), scheduledStartDayKey: scheduledStartDayKey))
        }
    }

    /// Opens the draft with the `.fernletplan` attached, after the same checks.
    private func composeFile() {
        present(when: RecipeMessageComposer.canSendText && Self.canSendFile) {
            .file(try ExchangeMessageFile(workoutPlan: try packet()))
        }
    }

    private func present(when canSend: Bool, _ content: () throws -> RecipeMessageDraftContent) {
        outcome = nil
        guard canSend else {
            report(.messagesFailed)
            return
        }
        do {
            composing = ComposedRecipeCard(content: try content())
        } catch {
            FernletAuditLog.log("workoutShare.messages.buildFailed", context: ["error": String(describing: error)])
            report(.messagesFailed)
        }
    }

    private func finishMessage(_ result: RecipeMessagesSendOutcome) {
        composing = nil
        switch result {
        case .sent: report(.sent)
        case .failed: report(.messagesFailed)
        case .cancelled: outcome = nil
        }
    }

    // MARK: Text, file and nearby

    private var textRow: some View {
        wayRow("Share as text", "For someone without Fernlet.", sprite: WorldSprites.doc, identifier: "workoutShare.text") {
            outcome = nil
            sharingText = RecipeShareTextItemSource(text: text(), title: name)
        }
    }

    private var fileRow: some View {
        wayRow("AirDrop or save as a file", "For someone next to you.", sprite: WorldSprites.share,
               identifier: "workoutShare.file", action: shareFile)
    }

    private func shareFile() {
        outcome = nil
        do {
            let url = try store.writeWorkoutShareFile(try packet())
            writtenFile = url
            sharingFile = SharedFile(url: url)
        } catch {
            FernletAuditLog.log("workoutShare.file.writeFailed", context: ["error": String(describing: error)])
            report(.fileFailed)
        }
    }

    /// Deletes the shared file. A miss is logged; the launch sweep covers it.
    private func discardFile() {
        guard let url = writtenFile else { return }
        writtenFile = nil
        if !store.discardExportedFile(at: url) {
            FernletAuditLog.log("workoutShare.file.discardFailed", context: [:])
        }
    }

    private var nearbyRow: some View {
        wayRow("Send to a Fernlet nearby", "They need the newest Fernlet, open and unlocked.",
               sprite: WorldSprites.waves, identifier: "workoutShare.nearby", action: sendNearby)
    }

    private func sendNearby() {
        outcome = nil
        do {
            sendingNearby = NearbyDraft(packet: try packet())
        } catch {
            FernletAuditLog.log("workoutShare.nearby.buildFailed", context: ["error": String(describing: error)])
            report(.fileFailed)
        }
    }

    // MARK: Rows and outcomes

    /// One way out: its pixel icon, its name, one line on what or who it is for, and a chevron.
    private func wayRow(_ title: LocalizedStringKey, _ caption: LocalizedStringKey, sprite: WorldSprite,
                        identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SettingsIconRowLabel(sprite: sprite, title: Text(title).font(FernletFramedFont.rowTitleBold),
                                 detail: Text(caption))
        }
        .buttonStyle(FernletRowButtonStyle())
        .accessibilityInputLabels([Text(title)])
        .accessibilityIdentifier(identifier)
    }

    /// The line in place of "Send in Messages" when it can't be offered.
    private func noteRow(_ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SettingsRowIcon(sprite: WorldSprites.bubble)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            Text(text)
                .font(FernletFramedFont.rowDetail)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
        }
        .padding(.vertical, 13)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("workoutShare.messagesNote")
    }

    /// Shows the line, speaks it and plays its haptic.
    private func report(_ result: Outcome) {
        outcome = result
        FernletAnnouncer.system.announce(result == .sent ? .success : .error, result.message)
        FernletFeedback.system.play(result == .sent ? .done : .failed)
    }

    /// How a way out ended, when there is something to say.
    private enum Outcome: Equatable {
        case sent, messagesFailed, fileFailed

        var message: LocalizedStringResource {
            switch self {
            case .sent: "Sent in Messages."
            case .messagesFailed: "Messages couldn't send the workout. Try again, or share it as text."
            case .fileFailed: "Fernlet couldn't prepare the workout. Try again, or share it as text."
            }
        }
    }

    /// The workout's file on its way to the system share sheet.
    private struct SharedFile: Identifiable {
        let id = UUID()
        let url: URL
    }

    /// The workout on its way to the nearby sheet.
    private struct NearbyDraft: Identifiable {
        let id = UUID()
        let packet: WorkoutPlanExchangePacket
    }
}
