// HouseholdRecipePageSections.swift
// Fernlet
//
// Where the recipe page puts the household's cards (step 2d, spec section 16), and the questions they raise: turning the
// switch off says first that it goes for everyone, Edit on a recipe a newer Fernlet saved says to update, and reporting a
// recipe blocks who shared it. The page hands each section its `HouseholdRecipePage`; with none, none of them is there.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// Under the name: the pause, the link to the original and what changed in it, and the cards about one's own.
struct HouseholdRecipePageTop: View {
    let page: HouseholdRecipePage
    /// The recipe's id in the book, for the answers.
    let recipeID: UUID
    let actions: HouseholdRecipeActions
    /// Opens another recipe of the household.
    let open: (HouseholdRecipeKey) -> Void

    var body: some View {
        if let original = page.versionOf {
            HouseholdOriginalCard(original: original, look: page.looks[original.addedBy.member], open: { _ in open(original.key) })
            if let offer = page.standing?.originalChanged {
                HouseholdOriginalChangedCard(offer: offer, original: original, look: page.looks[original.addedBy.member],
                                             keepMine: { actions.keepMine(recipeID) }, useIt: { _ = actions.useItHereToo(recipeID) })
            }
        }
        HouseholdOwnRecipeCards(page: page, actions: actions)
    }
}

/// "Maple Street is paused", at the top of somebody else's recipe while nothing new comes or goes.
struct HouseholdPausedNotice: View {
    let household: String

    var body: some View {
        HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.pausedTitle(household)),
                            detail: Text(HouseholdRecipeCopy.pausedLine))
    }
}

/// Under Log it, Share and Edit: the switch on one's own, who may change somebody else's, and the versions people made.
struct HouseholdRecipePageMiddle: View {
    let page: HouseholdRecipePage
    let recipeID: UUID
    /// The recipe's name, for the question.
    let name: String
    /// Whether another shared recipe of the person's uses it as an ingredient.
    var isUsedByAnother = false
    let actions: HouseholdRecipeActions
    let open: (HouseholdRecipeKey) -> Void
    /// The question up when the switch is turned off.
    @State var asksToTakeOut = false

    var body: some View {
        if let standing = page.standing {
            HouseholdShareRow(household: page.household,
                              line: HouseholdRecipeWording.switchLine(standing, isOn: standing.isShared, isAVersion: page.versionOf != nil,
                                                                      household: page.household, device: page.device),
                              isOn: Binding(get: { standing.isShared }, set: { isOn in
                                  if isOn { actions.setShared(recipeID, true) } else { asksToTakeOut = true }
                              }))
                .householdTakeOutPrompt($asksToTakeOut, recipe: name, household: page.household, isUsedByAnother: isUsedByAnother) { actions.setShared(recipeID, false) }
        } else if let line = page.whoChangesIt {
            HouseholdNote(text: Text(line))
        }
        if !page.versions.isEmpty {
            HouseholdVersionsCard(versions: page.versions, looks: page.looks, open: open)
        }
    }
}

/// The last line of somebody else's recipe: Report this recipe, and its question.
struct HouseholdRecipeReportLink: View {
    let page: HouseholdRecipePage
    let actions: HouseholdRecipeActions
    /// The report under way.
    @State var subject: PeerReportSubject?

    var body: some View {
        if let entry = page.entry {
            Button {
                subject = Self.subject(entry, household: page.household)
            } label: {
                Text(HouseholdRecipeCopy.report)
                    .font(FernletFramedFont.buttonSmall)
                    .foregroundStyle(Color.terracottaInk)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("recipe.household.report")
            .peerReportFlow($subject, onReport: { _, reason in actions.report(entry.key, reason) })
        }
    }

    /// The report of `entry`'s person, for this recipe.
    static func subject(_ entry: HouseholdRecipeEntry, household: String) -> PeerReportSubject {
        .householdRecipe(entry.key.author, displayName: HouseholdRecipeBoard.name(entry.addedBy), household: household)
    }
}

extension View {
    /// "Take Turkey chili out of Maple Street?" (`un`), while `isPresented`.
    /// `isUsedByAnother` adds that the person's other shared recipes that use it keep a copy.
    func householdTakeOutPrompt(_ isPresented: Binding<Bool>, recipe: String, household: String, isUsedByAnother: Bool = false,
                                takeOut: @escaping () -> Void) -> some View {
        fernletPrompt(Text(HouseholdRecipeCopy.takeOutTitle(recipe, household: household)), isPresented: isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdRecipeCopy.takeItOut), role: .destructive, identifier: "recipe.household.takeOut") { takeOut() }
            FernletPromptButton(Text(HouseholdRecipeCopy.keepItShared), role: .cancel) {}
        } message: {
            HouseholdPromptText.paragraphs([HouseholdRecipeCopy.takeOutLine] + (isUsedByAnother ? [HouseholdRecipeCopy.usedInside] : []))
        }
    }

    /// "Update Fernlet to change this" (`nw1`), while `isPresented`.
    func householdUpdatePrompt(_ isPresented: Binding<Bool>) -> some View {
        fernletPrompt(Text(HouseholdRecipeCopy.updateToChange), isPresented: isPresented, tone: .serious) {
            FernletPromptButton(Text(HouseholdJoinCopy.ok), role: .plain) {}
        } message: {
            Text(HouseholdRecipeCopy.updateToChangeLine)
        }
    }
}

extension HouseholdRecipeBoard {
    /// What deleting the recipe `id` says and does in a household: that it goes for everyone, or, with recipes switched
    /// off here, only from this book. Nil for a recipe nobody else has, and in a decoy: today's question is asked then.
    func deletion(_ id: UUID, isUsedByAnother: Bool = false) -> (message: String, button: LocalizedStringResource)? {
        if listing.sharedWhileOff.contains(id) {
            return (AddressedCopy.plain(HouseholdRecipeCopy.deleteOffLine(device, household: household)), HouseholdRecipeCopy.deleteFromBook)
        }
        guard isOn, standing(id).isShared else { return nil }
        let lines = [HouseholdRecipeCopy.deleteLine(household)] + (isUsedByAnother ? [HouseholdRecipeCopy.usedInside] : [])
        return (lines.map { AddressedCopy.plain($0) }.joined(separator: "\n\n"), HouseholdRecipeCopy.deleteForEveryone)
    }

    /// What deleting the photo of the recipe `id` says when it goes for everyone; nil otherwise.
    func photoDeletion(_ id: UUID) -> String? {
        guard isOn, standing(id).isShared else { return nil }
        return AddressedCopy.plain(HouseholdRecipeCopy.deletePhotoLine(household))
    }

    /// The key's recipe as the screens hold it: an own one by its id in the book.
    func screenID(_ key: HouseholdRecipeKey) -> UUID {
        shown.first { $0.value.key == key }?.key ?? key.item.uuid
    }
}
