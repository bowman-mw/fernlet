// HouseholdStartSheet.swift
// Fernlet
//
// Start a household (`start`) and How does Maple Street share food? (`share`), household spec section 15,
// approved 2026-12-03. The start sheet opens from the hangout menu's Start a household: the name, the people here
// with you now (everyone ticked to begin with), how you share food, what a household shares, and Ask Rae and Sam.
// Nothing is made here: the ask goes out through `onAsk`, and Maple Street starts with the first yes.

import FernletHousehold
import FernletLook
import FernletSocial
import FernletUI
import SwiftUI

/// Start a household (`start`): a full-height sheet with Cancel, the household's name, the people here with you
/// now as ticked rows, the row that opens How you share food, the three rows of what a household shares, the
/// iCloud note and Ask Rae and Sam. VoiceOver reads it in the drawing's order, one stop per row.
struct HouseholdStartSheet: View {
    /// Everyone in the hangout whose phone is linked to this one.
    let candidates: [HouseholdJoinCandidate]
    /// Closes the sheet; nothing is asked.
    let onCancel: () -> Void
    /// Asks the ticked people: the household's name, how it shares food, and their fingerprints.
    let onAsk: (_ name: String, _ sharing: HouseholdSharing, _ fingerprints: [String]) -> Void
    @State private var name: String
    @State private var ticked: Set<String>
    @State private var sharing: HouseholdSharing = .mostMeals
    @State private var choosesSharing = false

    /// The sheet for `candidates`, the name field holding `name` to begin with.
    init(candidates: [HouseholdJoinCandidate], name: String = "", onCancel: @escaping () -> Void,
         onAsk: @escaping (_ name: String, _ sharing: HouseholdSharing, _ fingerprints: [String]) -> Void) {
        self.candidates = candidates
        self.onCancel = onCancel
        self.onAsk = onAsk
        _name = State(initialValue: String(name.prefix(HouseholdJoinAsk.maxNameLength)))
        _ticked = State(initialValue: Set(candidates.filter(\.canBeAsked).map(\.id)))
    }

    var body: some View {
        HouseholdJoinSheetBody {
            HouseholdJoinBodyText(text: Text(HouseholdJoinCopy.startLine))
            nameField
            if !candidates.isEmpty { people }
            FernletFramedSection(header: Text(HouseholdJoinCopy.howYouShareFood)) {
                Button { choosesSharing = true } label: {
                    AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
                        HouseholdJoinIconTile(sprite: HouseholdJoinSprites.pot)
                        HouseholdJoinRowWords(title: sharing.joinChoiceTitle, bold: false)
                    }
                }
                .buttonStyle(FernletRowButtonStyle())
                .accessibilityIdentifier("household.start.sharing")
            }
            whatItShares
        } footer: {
            HouseholdJoinNoteText(text: Text(HouseholdJoinCopy.syncedNote))
            HouseholdJoinWideButton(title: Text(HouseholdJoinWording.askButton(tickedNames)), identifier: "household.start.ask") {
                onAsk(HouseholdJoinWording.householdName(name), sharing, tickedIDs)
            }
            .disabled(tickedIDs.isEmpty || HouseholdJoinWording.householdName(name).isEmpty)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdJoinCopy.startTitle), onCancel: onCancel)
        }
        .fernletSheet()
        .sheet(isPresented: $choosesSharing) {
            HouseholdShareFoodSheet(householdName: HouseholdJoinWording.householdName(name), sharing: sharing,
                                    onCancel: { choosesSharing = false }) { picked in
                sharing = picked
                choosesSharing = false
            }
        }
        .accessibilityIdentifier("household.start")
    }

    /// The ticked people's fingerprints, in the rows' order.
    private var tickedIDs: [String] {
        candidates.filter { $0.canBeAsked && ticked.contains($0.id) }.map(\.id)
    }

    /// The ticked people's first names, in the rows' order.
    private var tickedNames: [String] {
        candidates.filter { $0.canBeAsked && ticked.contains($0.id) }.map(\.face.name)
    }

    /// "Name" over the household's name field. VoiceOver: "Name, Maple Street, text field".
    private var nameField: some View {
        VStack(alignment: .leading, spacing: FernletFrameRule.labelGap) {
            SectionLabel(Text(HouseholdJoinCopy.nameLabel)).padding(.horizontal, 4)
            TextField(text: Binding(get: { name }, set: { name = String($0.prefix(HouseholdJoinAsk.maxNameLength)) }),
                      prompt: .fieldPrompt(verbatim: HouseholdJoinCopy.plain(HouseholdJoinCopy.nameLabel))) {
                Text(HouseholdJoinCopy.nameLabel)
            }
            .sheetTextInput()
            .submitLabel(.done)
            .accessibilityIdentifier("household.start.name")
        }
    }

    /// Here with you now: each person ticked or not.
    private var people: some View {
        FernletFramedSection(header: Text(HouseholdJoinCopy.hereWithYouNow)) {
            ForEach(candidates) { candidate in
                HouseholdJoinPersonRow(candidate: candidate, isTicked: ticked.contains(candidate.id)) {
                    toggle(candidate.id)
                }
            }
        }
    }

    /// What a household shares: kept in sync, only when you're together, never.
    private var whatItShares: some View {
        FernletFramedSection(header: Text(HouseholdJoinCopy.whatItShares)) {
            HouseholdJoinFactRow(sprite: WorldSprites.diary, title: Text(HouseholdJoinCopy.keptInSync),
                             detail: Text(HouseholdJoinCopy.keptInSyncDetail))
            HouseholdJoinFactRow(sprite: HouseholdJoinSprites.pot, title: Text(HouseholdJoinCopy.onlyTogether),
                             detail: Text(HouseholdJoinCopy.onlyTogetherDetail))
            HouseholdJoinFactRow(sprite: WorldSprites.lock, title: Text(HouseholdJoinCopy.never),
                             detail: Text(HouseholdJoinCopy.neverDetail))
        }
    }

    /// Ticks or unticks one person, with the choice's tick.
    private func toggle(_ id: String) {
        guard candidates.contains(where: { $0.id == id && $0.canBeAsked }) else { return }
        if ticked.contains(id) { ticked.remove(id) } else { ticked.insert(id) }
        FernletFeedback.system.play(.tick)
    }
}

/// How does Maple Street share food? (`share`): the line, the two choices as cards, the note and Done. Done hands
/// the pick back; Cancel keeps the one before. The household page's "We share most meals" row opens it too.
struct HouseholdShareFoodSheet: View {
    /// The household's name, or empty before it has one.
    let householdName: String
    /// Closes the sheet; the choice stays as it was.
    let onCancel: () -> Void
    /// Hands the choice back.
    let onDone: (HouseholdSharing) -> Void
    /// The household's basics and the way to them (step 3c), where its groceries show here: a row while the basics are picked.
    var basics: (held: [HouseholdGroceryBasic], open: () -> Void)?
    @State private var picked: HouseholdSharing

    /// The sheet for `householdName`, with `sharing` picked to begin with.
    init(householdName: String, sharing: HouseholdSharing, basics: (held: [HouseholdGroceryBasic], open: () -> Void)? = nil,
         onCancel: @escaping () -> Void, onDone: @escaping (HouseholdSharing) -> Void) {
        self.householdName = householdName
        self.basics = basics
        self.onCancel = onCancel
        self.onDone = onDone
        _picked = State(initialValue: sharing)
    }

    var body: some View {
        HouseholdJoinSheetBody {
            HouseholdJoinBodyText(text: Text(HouseholdJoinCopy.shareLine))
            VStack(spacing: 14) {
                HouseholdJoinChoiceCard(title: Text(HouseholdJoinCopy.mostMeals), detail: Text(HouseholdJoinCopy.mostMealsDetail),
                                    isOn: picked == .mostMeals) { pick(.mostMeals) }
                    .accessibilityIdentifier("household.share.mostMeals")
                HouseholdJoinChoiceCard(title: Text(HouseholdJoinCopy.basics), detail: Text(HouseholdJoinCopy.basicsDetail),
                                    isOn: picked == .basics) { pick(.basics) }
                    .accessibilityIdentifier("household.share.basics")
            }
            if let basics, picked == .basics { HouseholdGroceryBasicsRow(basics: basics.held, open: basics.open) }
        } footer: {
            HouseholdJoinNoteText(text: Text(HouseholdJoinCopy.shareNote))
            HouseholdJoinWideButton(title: Text(HouseholdJoinCopy.done), identifier: "household.share.done") { onDone(picked) }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdJoinWording.shareTitle(householdName)), onCancel: onCancel)
        }
        .fernletSheet()
        .accessibilityIdentifier("household.share")
    }

    /// Picks `choice`, with the choice's tick.
    private func pick(_ choice: HouseholdSharing) {
        guard choice != picked else { return }
        picked = choice
        FernletFeedback.system.play(.tick)
    }
}

extension HouseholdSharing {
    /// The choice's name: "We share most meals", "We share the basics".
    var joinChoiceTitle: Text {
        switch self {
        case .mostMeals: Text(HouseholdJoinCopy.mostMeals)
        case .basics: Text(HouseholdJoinCopy.basics)
        }
    }
}
