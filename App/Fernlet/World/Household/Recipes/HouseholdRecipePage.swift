// HouseholdRecipePage.swift
// Fernlet
//
// The recipe page in a household (step 2d, spec section 16): whose it is under the name; the switch Share with Maple Street
// under Log it, Share and Edit; on somebody else's, that only they can change it, the versions people made, and Report;
// the link a version keeps to its original, and one card when that changed; and the one question about a change made on
// another device. `RecipeDetailView` draws these among its own cards. Nothing here draws with no household, in a decoy or
// with recipes switched off, so the page is then exactly today's.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// How one recipe stands in the household, for its page.
nonisolated struct HouseholdRecipePage: Equatable, Sendable {
    /// The household's name, and this device's word.
    let household: String, device: String
    /// Whether the household is paused here.
    let isPaused: Bool
    /// The recipe's place in the household, when it has one.
    let entry: HouseholdRecipeEntry?
    /// Where the person's own recipe stands; nil for somebody else's.
    let standing: HouseholdOwnRecipeStanding?
    /// Whose tag it carries; nil for one that is just the person's.
    let tag: HouseholdAddedBy?
    /// What it is a version of.
    let versionOf: HouseholdOriginal?
    /// The versions people shared of it.
    let versions: [HouseholdRecipeEntry]
    /// The person holding this device.
    let me: HouseholdAddedBy?
    /// The companions known here.
    let looks: [HouseholdMemberID: CompanionAppearance]

    /// Whether the person's book holds it. One of theirs that only the household has shows like this too: read, cooked, and
    /// changed by Edit, which puts it back in the book first; notes, a photo and the switch are there once it is.
    var isInTheBook = true

    /// Whether somebody else shared it: nothing on it can be changed here.
    var isOthers: Bool { standing == nil }
    /// Whether the person may open Edit.
    var mayEdit: Bool { !isOthers && standing?.needsUpdate != true }

    /// The tag under the name: "Your version", "Added by Rae", "You"; nil for one that is just the person's.
    var tagLine: LocalizedStringResource? {
        if !isOthers, versionOf != nil { return HouseholdRecipeCopy.yourVersion }
        guard let tag else { return nil }
        return tag.isMe ? HouseholdRecipeCopy.you : HouseholdRecipeCopy.addedBy(HouseholdRecipeBoard.name(tag))
    }

    /// Whose the tag is.
    private var tagPerson: HouseholdAddedBy? { tag ?? (isOthers ? nil : me) }

    /// The companion beside it.
    var tagLook: CompanionAppearance? { tagPerson.flatMap { looks[$0.member] } }

    /// Whether that companion is the person's own.
    var tagIsMine: Bool { tagPerson?.isMe == true }

    /// "Only Rae can change this recipe.", or that nobody can once Rae has gone; nil on the person's own.
    var whoChangesIt: LocalizedStringResource? {
        guard isOthers, let tag else { return nil }
        if !tag.hasLeft, tag.name == nil { return HouseholdRecipeCopy.onlyTheSharer }
        return tag.hasLeft ? HouseholdRecipeCopy.nobodyCanChange : HouseholdRecipeCopy.onlyCanChange(HouseholdRecipeBoard.name(tag))
    }
}

nonisolated extension HouseholdRecipeBoard {
    /// The page of the recipe `id`; nil with no household, and for a recipe this one has nothing to do with.
    func page(_ id: UUID, isOwn: Bool) -> HouseholdRecipePage? {
        guard isOn else { return nil }
        let entry = entry(id)
        let isOthers = entry.map { !$0.addedBy.isMe } ?? false
        guard isOwn || entry != nil else { return nil }
        let standing = isOthers ? nil : standing(id)
        return HouseholdRecipePage(household: household, device: device, isPaused: isPaused, entry: entry, standing: standing,
                                   tag: tag(id), versionOf: isOthers ? entry?.versionOf : standing?.versionOf,
                                   versions: versions(of: entry?.key), me: listing.me, looks: looks, isInTheBook: isOwn && !isOthers)
    }
}

// MARK: - The switch

/// Share with Maple Street (`shr`): the house, the household's name, what on or off means or why it waits, and the switch.
struct HouseholdShareRow: View {
    /// The household's name.
    let household: String
    /// The line under the name.
    let line: LocalizedStringResource
    @Binding var isOn: Bool

    var body: some View {
        FernletFramedSection {
            Toggle(isOn: $isOn) {
                HouseholdRowLabel(icon: .sprite(YourSpacesSprites.house), title: Text(HouseholdRecipeCopy.shareWith(household)),
                                  detail: Text(line))
            }
            .accessibilityIdentifier("recipe.household.share")
        }
    }
}

// MARK: - Versions and the original

/// The link a version keeps to the recipe it came from: a row that opens it, or a line that it isn't shared any more.
struct HouseholdOriginalCard: View {
    let original: HouseholdOriginal
    let look: CompanionAppearance?
    let open: (UUID) -> Void

    var body: some View {
        FernletFramedSection {
            if original.isThere {
                HouseholdButtonRow(label: HouseholdRowLabel(icon: .face(look, isMe: original.addedBy.isMe), title: Text(verbatim: HouseholdRecipeWording.theirs(original)),
                                                            detail: Text(HouseholdRecipeCopy.theOriginal))) { open(original.key.item.uuid) }
                    .accessibilityIdentifier("recipe.household.original")
            } else {
                HouseholdStillRow(label: HouseholdRowLabel(title: Text(verbatim: HouseholdRecipeWording.from(original)),
                                                           detail: Text(HouseholdRecipeCopy.originalGone)))
            }
        }
    }
}

/// Versions (`vers`): everyone's shared versions of this recipe, each a row that opens it.
struct HouseholdVersionsCard: View {
    let versions: [HouseholdRecipeEntry]
    let looks: [HouseholdMemberID: CompanionAppearance]
    let open: (HouseholdRecipeKey) -> Void

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(Text(HouseholdRecipeCopy.versions))
                ForEach(versions) { version in
                    HouseholdButtonRow(label: HouseholdRowLabel(icon: .face(looks[version.addedBy.member], isMe: version.addedBy.isMe),
                                                                title: Text(verbatim: HouseholdRecipeBoard.name(version)),
                                                                detail: Text(Self.whose(version.addedBy)))) { open(version.key) }
                        .accessibilityIdentifier("recipe.household.version")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// "Your version", "Sam's version".
    nonisolated static func whose(_ person: HouseholdAddedBy) -> LocalizedStringResource {
        person.isMe ? HouseholdRecipeCopy.yourVersion : HouseholdRecipeCopy.theirVersion(HouseholdRecipeBoard.name(person))
    }
}

/// "Rae changed the original" (`chg1`, `chg2`): what changed, in words, with Keep mine and Use it here too. With more than
/// one thing, the buttons stack and See what changed opens the list. Where the person changed each of those things themself,
/// nothing would come along, and Keep mine is the one answer.
struct HouseholdOriginalChangedCard: View {
    let offer: HouseholdVersionOffer
    let original: HouseholdOriginal
    let look: CompanionAppearance?
    let keepMine: () -> Void
    let useIt: () -> Void
    @State private var showsList = false

    var body: some View {
        HouseholdNoticeCard(face: look, isMe: original.addedBy.isMe, title: Text(HouseholdRecipeCopy.changedOriginal(HouseholdRecipeBoard.name(original.addedBy))),
                            detail: Text(verbatim: HouseholdRecipeWording.changed(offer.changes)), buttons: {
            HouseholdNoticeButtons(stacks: offer.changes.count > 1) {
                if offer.changes.count > 1 {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.seeWhatChanged)) { showsList = true }
                        .accessibilityIdentifier("recipe.household.seeChanges")
                }
                HouseholdSmallButton(title: Text(HouseholdRecipeCopy.keepMine), action: keepMine)
                    .accessibilityIdentifier("recipe.household.keepMine")
                if HouseholdRecipeWording.bringsAnything(offer.changes) {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.useItHereToo), action: useIt)
                        .accessibilityIdentifier("recipe.household.useIt")
                }
            }
        })
        .accessibilityIdentifier("recipe.household.originalChanged")
        .sheet(isPresented: $showsList) {
            HouseholdChangesSheet(offer: offer, original: original, look: look, keepMine: keepMine, useIt: useIt)
                .worldDesignLanguage()
        }
    }
}

/// What Rae changed (`chg3`): one row for each thing, and the same two answers.
struct HouseholdChangesSheet: View {
    let offer: HouseholdVersionOffer
    let original: HouseholdOriginal
    let look: CompanionAppearance?
    let keepMine: () -> Void
    let useIt: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HouseholdJoinSheetBody(pinsFooter: true) {
            HouseholdRecipeChip(face: look, isMe: original.addedBy.isMe, text: Text(verbatim: HouseholdRecipeWording.from(original)))
            FernletFramedSection {
                ForEach(Array(offer.changes.enumerated()), id: \.offset) { _, change in
                    let words = HouseholdRecipeWording.row(change)
                    HouseholdJoinFactRow(sprite: Self.sprite(change.kind), title: Text(verbatim: words.title), detail: Text(verbatim: words.detail))
                }
            }
        } footer: {
            HouseholdJoinNoteText(text: Text(HouseholdRecipeCopy.changeNote))
            EqualColumnsOrStackLayout(spacing: 10) {
                HouseholdJoinWideButton(title: Text(HouseholdRecipeCopy.keepMine), isMain: false, identifier: "recipe.household.changes.keep") {
                    keepMine()
                    dismiss()
                }
                if HouseholdRecipeWording.bringsAnything(offer.changes) {
                    HouseholdJoinWideButton(title: Text(HouseholdRecipeCopy.useItHereToo), identifier: "recipe.household.changes.use") {
                        useIt()
                        dismiss()
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdRecipeCopy.whatChangedTitle(HouseholdRecipeBoard.name(original.addedBy))), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipe.household.changes")
    }

    /// An ingredient's own icon; the book for what is about the whole recipe.
    private static func sprite(_ kind: HouseholdOriginalChange.Kind) -> WorldSprite {
        switch kind {
        case .added(let line), .removed(let line), .amount(let line, _), .numbers(let line):
            RecipeIngredientArt.sprite(forIngredientNamed: line.name)
        case .steps, .name, .servings, .makes: WorldSprites.diary
        }
    }
}

// MARK: - One's own, changed elsewhere

/// The cards about the person's own shared recipe: a change made on another device, asked once; and a change that stays in
/// the book until Fernlet is updated here.
struct HouseholdOwnRecipeCards: View {
    let page: HouseholdRecipePage
    let actions: HouseholdRecipeActions

    var body: some View {
        if let question = page.standing?.question, case .changedOnAnotherDevice = question.kind {
            HouseholdNoticeCard(sprite: HouseholdPageSprites.pad, title: Text(HouseholdRecipeCopy.changedElsewhere),
                                detail: Text(HouseholdRecipeCopy.changedElsewhereLine(page.household)), buttons: {
                HouseholdNoticeButtons(stacks: true) {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.shareTheChange), kind: .primary) { actions.shareChange(question) }
                        .accessibilityIdentifier("recipe.household.shareChange")
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.leaveIt)) { Task { await actions.leaveChange(question) } }
                        .accessibilityIdentifier("recipe.household.leaveChange")
                }
            })
        }
        if let standing = page.standing, standing.needsUpdate, standing.isWaiting {
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdRecipeCopy.onlyInBook),
                                detail: Text(HouseholdRecipeCopy.onlyInBookLine(page.household)))
        }
    }
}

// MARK: - The photo

/// Somebody else's photo, or the dish's picture while there is none or it is still on its way: nothing to tap.
struct HouseholdRecipePhotoSlot: View {
    let photo: UIImage?
    /// The dish, for the picture that stands in.
    let icon: DishArt.Icon
    @Environment(\.fernletFramedLook) private var look
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFill().accessibilityIgnoresInvertColors()
            } else {
                WorldPalette.rgb(colorScheme == .dark ? icon.tint.dark : icon.tint.light)
                    .overlay { WorldSpriteView(sprite: icon.sprite, scale: 6) }
            }
        }
        .frame(width: 110, height: 110)
        .clipShape(shape)
        .overlay(shape.strokeBorder(look?.ink ?? WorldPalette.ink, lineWidth: 2))
        .accessibilityElement()
        .accessibilityLabel(Text(HouseholdRecipeCopy.photoOfRecipe))
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(photo == nil)
    }
}
