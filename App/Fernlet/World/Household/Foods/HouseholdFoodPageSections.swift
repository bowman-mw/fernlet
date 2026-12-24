// HouseholdFoodPageSections.swift
// Fernlet
//
// The cards of a product's or food's page in a household (step 2e), and the questions it asks: turning the switch off says
// first that it goes for everyone, deleting says for whom, and Edit on one a newer Fernlet saved says to update.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The first card: the food's picture beside its name, its brand (or that it was made by hand), its serving and whose it is.
struct HouseholdFoodHeaderCard: View {
    let entry: HouseholdFoodEntry
    /// The companion on the tag.
    let look: CompanionAppearance?
    @Environment(\.fernletFramedLook) private var framed
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        FernletCard {
            AdaptiveStack(spacing: 14, horizontalAlignment: .leading) {
                picture
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: HouseholdFoodWording.name(entry))
                        .font(RecipeType.pageTitle)
                        .foregroundStyle(framed?.text ?? WorldPalette.bark)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(lines, id: \.self) { line in
                        Text(verbatim: line)
                            .font(FernletFramedFont.bodyBold)
                            .foregroundStyle(framed?.dim ?? WorldPalette.dim)
                            .fernletWrappingText()
                    }
                    if let tag = Self.tagLine(entry) {
                        HouseholdRecipeChip(face: look, isMe: entry.isMine, text: Text(tag)).padding(.top, 2).accessibilityIdentifier("householdFood.tag")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var lines: [String] {
        let first = entry.kind == .byHand ? AddressedCopy.plain(HouseholdFoodCopy.madeByHandOne) : HouseholdFoodWording.brand(entry.food)
        return [first, HouseholdFoodWording.serving(entry.food).map { String(localized: "Serving: \($0)") }].compactMap { $0 }
    }

    /// "Your version", "Added by Rae", "You"; nil for one that is just the person's.
    static func tagLine(_ entry: HouseholdFoodEntry) -> LocalizedStringResource? {
        if entry.isMine, entry.versionOf != nil { return HouseholdRecipeCopy.yourVersion }
        return entry.addedBy.map { HouseholdFoodWording.tag($0) }
    }

    private var picture: some View {
        let icon = HouseholdFoodWording.icon(entry), shape = RoundedRectangle(cornerRadius: 12)
        return WorldPalette.rgb(colorScheme == .dark ? icon.tint.dark : icon.tint.light)
            .overlay { WorldSpriteView(sprite: icon.sprite, scale: 6) }
            .frame(width: 110, height: 110)
            .clipShape(shape)
            .overlay(shape.strokeBorder(framed?.ink ?? WorldPalette.ink, lineWidth: 2))
            .accessibilityHidden(true)
    }
}

/// Under the first card: the link to the original and what changed in it, and the question about a change made elsewhere.
struct HouseholdFoodPageTop: View {
    let entry: HouseholdFoodEntry
    let board: HouseholdFoodBoard
    let actions: HouseholdFoodActions
    let open: (HouseholdFoodAddress) -> Void

    var body: some View {
        if let original = entry.versionOf {
            HouseholdFoodOriginalCard(original: original, look: board.looks[original.addedBy.member]) {
                if let entry = board.entry(original.key) { open(entry.address) }
            }
            if let offer = entry.originalChanged {
                HouseholdFoodOriginalChangedCard(offer: offer, original: original, look: board.looks[original.addedBy.member],
                                                 keepMine: { actions.keepMine(offer.bookID) }, useIt: { _ = actions.useItHereToo(offer.bookID) })
            }
        }
        if let question = entry.question {
            HouseholdNoticeCard(sprite: HouseholdPageSprites.pad, title: Text(HouseholdRecipeCopy.changedElsewhere),
                                detail: Text(HouseholdFoodCopy.changedElsewhereLine(board.household)), buttons: {
                HouseholdNoticeButtons(stacks: true) {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.shareTheChange), kind: .primary) { actions.shareChange(question) }
                        .accessibilityIdentifier("householdFood.shareChange")
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.leaveIt)) { Task { await actions.leaveChange(question) } }
                        .accessibilityIdentifier("householdFood.leaveChange")
                }
            })
            .accessibilityIdentifier("householdFood.question")
        }
    }
}

// MARK: - Versions

/// The link a version keeps to the product it came from: a row that opens it, or a line that it isn't shared any more.
private struct HouseholdFoodOriginalCard: View {
    let original: HouseholdFoodOriginal
    let look: CompanionAppearance?
    let open: () -> Void

    var body: some View {
        FernletFramedSection {
            if original.isThere {
                HouseholdButtonRow(label: HouseholdRowLabel(icon: .face(look, isMe: original.addedBy.isMe), title: Text(verbatim: HouseholdFoodWording.theirs(original)),
                                                            detail: Text(HouseholdFoodCopy.theOriginal)), action: open)
                    .accessibilityIdentifier("householdFood.original")
            } else {
                HouseholdStillRow(label: HouseholdRowLabel(title: Text(verbatim: HouseholdFoodWording.from(original)),
                                                           detail: Text(HouseholdFoodCopy.originalGone)))
                    .accessibilityIdentifier("householdFood.originalGone")
            }
        }
    }
}

/// Everyone's shared versions of this food, each a row that opens it.
struct HouseholdFoodVersionsCard: View {
    let versions: [HouseholdFoodEntry]
    let looks: [HouseholdMemberID: CompanionAppearance]
    let open: (HouseholdFoodAddress) -> Void

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(Text(HouseholdRecipeCopy.versions))
                ForEach(versions) { version in
                    HouseholdButtonRow(label: HouseholdRowLabel(icon: .face(version.addedBy.flatMap { looks[$0.member] }, isMe: version.addedBy?.isMe == true),
                                                                title: Text(verbatim: HouseholdFoodWording.name(version)),
                                                                detail: version.addedBy.map { Text(HouseholdVersionsCard.whose($0)) })) { open(version.address) }
                        .accessibilityIdentifier("householdFood.version")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// "Rae changed the original": what changed, in words, with Keep mine and Use it here too. With more than one thing, the
/// buttons stack and See what changed opens the list. The card the owner approved for recipes, and it works the same way.
private struct HouseholdFoodOriginalChangedCard: View {
    let offer: HouseholdFoodOffer
    let original: HouseholdFoodOriginal
    let look: CompanionAppearance?
    let keepMine: () -> Void
    let useIt: () -> Void
    @State private var showsList = false

    var body: some View {
        let changes = HouseholdFoodWording.changes(offer)
        HouseholdNoticeCard(face: look, isMe: original.addedBy.isMe, title: Text(HouseholdFoodCopy.changedOriginal(HouseholdRecipeBoard.name(original.addedBy))),
                            detail: Text(verbatim: HouseholdFoodWording.changed(changes)), buttons: {
            HouseholdNoticeButtons(stacks: changes.count > 1) {
                if changes.count > 1 {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.seeWhatChanged)) { showsList = true }
                        .accessibilityIdentifier("householdFood.seeChanges")
                }
                HouseholdSmallButton(title: Text(HouseholdRecipeCopy.keepMine), action: keepMine).accessibilityIdentifier("householdFood.keepMine")
                if HouseholdFoodWording.bringsAnything(changes) {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.useItHereToo), action: useIt).accessibilityIdentifier("householdFood.useIt")
                }
            }
        })
        .accessibilityIdentifier("householdFood.originalChanged")
        .sheet(isPresented: $showsList) {
            HouseholdFoodChangesSheet(changes: changes, original: original, look: look, keepMine: keepMine, useIt: useIt).worldDesignLanguage()
        }
    }
}

/// What Rae changed: one row for each thing, and the same two answers.
struct HouseholdFoodChangesSheet: View {
    let changes: [HouseholdFoodWording.Change]
    let original: HouseholdFoodOriginal
    let look: CompanionAppearance?
    let keepMine: () -> Void
    let useIt: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HouseholdJoinSheetBody(pinsFooter: true) {
            HouseholdRecipeChip(face: look, isMe: original.addedBy.isMe, text: Text(verbatim: HouseholdFoodWording.from(original)))
            FernletFramedSection {
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    HouseholdJoinFactRow(sprite: FoodSprites.doc, title: Text(verbatim: change.title), detail: Text(verbatim: HouseholdFoodWording.detail(change)))
                }
            }
        } footer: {
            HouseholdJoinNoteText(text: Text(HouseholdRecipeCopy.changeNote))
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdJoinWideButton(title: Text(HouseholdRecipeCopy.keepMine), isMain: false, identifier: "householdFood.changes.keep") { answer(keepMine) }
                if HouseholdFoodWording.bringsAnything(changes) {
                    HouseholdJoinWideButton(title: Text(HouseholdRecipeCopy.useItHereToo), identifier: "householdFood.changes.use") { answer(useIt) }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdRecipeCopy.whatChangedTitle(HouseholdRecipeBoard.name(original.addedBy))), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("householdFood.changes")
    }

    private func answer(_ act: () -> Void) {
        act()
        dismiss()
    }
}

// MARK: - Small pieces

/// "The label looks different", on somebody else's product: on its page, and on the amount sheet after a scan.
struct HouseholdLabelDifferentButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.doc, scale: 2)
                Text(HouseholdFoodCopy.labelDifferent).fernletWrappingText().multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .accessibilityIdentifier("householdFood.labelDifferent")
    }
}

/// The page's last line (`redl`): Delete this food, or Report this food.
struct HouseholdFoodTextLink: View {
    let title: LocalizedStringResource
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(FernletFramedFont.buttonSmall)
                .foregroundStyle(Color.terracottaInk)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

// MARK: - The questions

extension View {
    /// "Take Oat crunch cereal out of Maple Street?", while `isPresented`.
    func householdFoodTakeOutPrompt(_ isPresented: Binding<Bool>, food: String, household: String, takeOut: @escaping () -> Void) -> some View {
        fernletPrompt(Text(HouseholdFoodCopy.takeOutTitle(food, household: household)), isPresented: isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdFoodCopy.takeItOut), role: .destructive, identifier: "householdFood.takeOut") { takeOut() }
            FernletPromptButton(Text(HouseholdFoodCopy.keepItShared), role: .cancel) {}
        } message: {
            Text(HouseholdFoodCopy.takeOutLine)
        }
    }

    /// "Delete “Oat crunch cereal”?", while `isPresented`: for everyone where it is shared, or still with the others.
    func householdFoodDeletePrompt(_ isPresented: Binding<Bool>, entry: HouseholdFoodEntry, household: String, delete: @escaping () -> Void) -> some View {
        let isForEveryone = entry.goesForEveryone
        return fernletPrompt(Text("Delete “\(HouseholdFoodWording.name(entry))”?"), isPresented: isPresented, tone: .serious) {
            FernletPromptButton(isForEveryone ? Text(HouseholdRecipeCopy.deleteForEveryone) : Text("Delete"), role: .destructive,
                                identifier: "householdFood.delete.yes") { delete() }
            FernletPromptButton("Cancel", role: .cancel) {}
        } message: {
            Text(isForEveryone ? HouseholdFoodCopy.deleteLine(household) : HouseholdFoodCopy.deleteMineLine)
        }
    }

    /// "Update Fernlet to change this", while `isPresented`.
    func householdFoodUpdatePrompt(_ isPresented: Binding<Bool>) -> some View {
        fernletPrompt(Text(HouseholdRecipeCopy.updateToChange), isPresented: isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdJoinCopy.ok), role: .plain, identifier: "householdFood.update.ok") {}
        } message: {
            Text(HouseholdFoodCopy.updateToChangeLine)
        }
    }
}

extension HouseholdFoodEntry {
    /// Whether deleting it takes it from the others too.
    var goesForEveryone: Bool { isShared || isStillOutThere }
}
