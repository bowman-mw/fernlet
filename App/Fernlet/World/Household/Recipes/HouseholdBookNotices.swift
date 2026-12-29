// HouseholdBookNotices.swift
// Fernlet
//
// What the recipe book says at its top in a household (step 2d, spec section 16): a recipe that came in without the editor
// and started shared, with Keep it just mine; a shared recipe that is gone from the book, asked once; and, after leaving,
// that the copies are there. One card each, no badge and no pop-up. The "added" line stays until the book is left, the
// others until they are answered or closed. Nothing is drawn with no household and no copies.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The cards at the top of the recipe book.
struct HouseholdBookNotices: View {
    let store: FernletStore
    /// The recipes whose "added" line this visit to the book shows; the book holds them, so they go when it is left.
    @Binding var arrivals: [HouseholdCameIn]
    @State private var choosing = false

    private var board: HouseholdRecipeBoard { store.household.recipes }
    private var actions: HouseholdRecipeActions { store.household.recipeActions }

    var body: some View {
        Group {
            // Taken out on its page meanwhile, it is not shared any more, and the line would say it is.
            ForEach(arrivals.filter { board.standing($0.id).isShared }) { arrivalCard($0) }
            goneCard
            copiesCard
        }
        .sheet(isPresented: $choosing) {
            HouseholdGoneSheet(gone: board.listing.goneFromTheBook, household: board.household, actions: actions)
                .worldDesignLanguage()
        }
    }

    /// "“Overnight oats” added to your recipes and shared with Maple Street." with Keep it just mine.
    private func arrivalCard(_ recipe: HouseholdCameIn) -> some View {
        HouseholdNoticeCard(sprite: YourSpacesSprites.house,
                            title: Text(HouseholdRecipeCopy.cameInShared(recipe.name, household: board.household)), buttons: {
            HouseholdSmallButton(title: Text(HouseholdRecipeCopy.keepJustMine)) {
                actions.keepJustMine(recipe.id)
                arrivals.removeAll { $0.id == recipe.id }
            }
            .accessibilityIdentifier("recipeBook.keepJustMine")
        })
        .accessibilityIdentifier("recipeBook.cameIn")
    }

    /// One missing recipe with its three answers, or several behind one button.
    @ViewBuilder private var goneCard: some View {
        let gone = board.listing.goneFromTheBook
        if gone.count > 1 {
            HouseholdNoticeCard(sprite: WorldSprites.diary, title: Text(HouseholdRecipeCopy.goneSeveral(gone.count)),
                                detail: Text(HouseholdRecipeCopy.goneSeveralLine(board.household)), buttons: {
                HouseholdSmallButton(title: Text(HouseholdRecipeCopy.chooseWhat)) { choosing = true }
                    .accessibilityIdentifier("recipeBook.gone.choose")
            })
            .accessibilityIdentifier("recipeBook.gone")
        } else if let question = gone.first {
            HouseholdNoticeCard(sprite: WorldSprites.diary, title: Text(Self.title(question)),
                                detail: Text(HouseholdRecipeCopy.goneLine(board.household)), buttons: {
                HouseholdNoticeButtons(stacks: true) {
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.putItBack)) { Task { _ = await actions.putBack(question.item) } }
                        .accessibilityIdentifier("recipeBook.gone.putBack")
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.keepItThere(board.household))) {
                        Task { await actions.keepSharing(question) }
                    }
                    .accessibilityIdentifier("recipeBook.gone.keep")
                    HouseholdSmallButton(title: Text(HouseholdRecipeCopy.removeIt), kind: .destructive) { actions.removeForEveryone(question) }
                        .accessibilityIdentifier("recipeBook.gone.remove")
                }
            })
            .accessibilityIdentifier("recipeBook.gone")
        }
    }

    /// "Banana bread is gone from your book", or "You deleted Banana bread on another device" where that is known.
    nonisolated static func title(_ question: HouseholdRecipeQuestion) -> LocalizedStringResource {
        if case .goneFromTheBook(personDeletedIt: true) = question.kind { return HouseholdRecipeCopy.deletedTitle(question.name) }
        return HouseholdRecipeCopy.goneTitle(question.name)
    }

    /// "15 recipes from Maple Street are in your book", for the newest household left, until it is closed.
    @ViewBuilder private var copiesCard: some View {
        if let group = board.listing.copyGroups.first, group.isRead != true, !group.copies.isEmpty {
            HouseholdNoticeCard(sprite: WorldSprites.diary,
                                title: Text(HouseholdRecipeCopy.copiesTitle(group.copies.count, household: HouseholdCopyGroups.name(group))),
                                detail: Text(HouseholdRecipeCopy.copiesLine), onClose: { actions.copiesWereRead() })
                .accessibilityIdentifier("recipeBook.copies")
        }
    }
}

/// Gone from your book (`gone4`): the missing recipes, all ticked to begin with, and one answer for the ticked ones.
struct HouseholdGoneSheet: View {
    /// The missing recipes.
    let gone: [HouseholdRecipeQuestion]
    /// The household's name.
    let household: String
    let actions: HouseholdRecipeActions
    /// The ones unticked: every recipe starts ticked.
    @State private var unticked: Set<HouseholdItemID> = []
    @Environment(\.dismiss) private var dismiss

    private var chosen: [HouseholdRecipeQuestion] { gone.filter { !unticked.contains($0.id) } }

    var body: some View {
        HouseholdJoinSheetBody(pinsFooter: true) {
            HouseholdJoinBodyText(text: Text(HouseholdRecipeCopy.goneSheetLine(household)))
            FernletFramedSection {
                ForEach(gone) { question in
                    HouseholdTickRow(title: Text(verbatim: question.name), sprite: DishArt.icon(forDishNamed: question.name, mainIngredient: nil).sprite,
                                     isOn: !unticked.contains(question.id)) {
                        if unticked.remove(question.id) == nil { unticked.insert(question.id) }
                    }
                }
            }
        } footer: {
            VStack(spacing: 10) {
                answer(Text(HouseholdRecipeCopy.putThemBack), id: "putBack") { _ = await actions.putBack($0.item) }
                answer(Text(HouseholdRecipeCopy.keepThemThere(household)), id: "keep") { await actions.keepSharing($0) }
                answer(Text(HouseholdRecipeCopy.removeThem), kind: .destructive, id: "remove") { actions.removeForEveryone($0) }
            }
            .disabled(chosen.isEmpty)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: Text(HouseholdRecipeCopy.goneSheet), onCancel: { dismiss() })
        }
        .fernletSheet()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipeBook.goneSheet")
    }

    /// One answer for every ticked recipe; the sheet closes once none is left to answer.
    private func answer(_ title: Text, kind: FernletActionPillKind = .secondary, id: String,
                        _ act: @escaping @MainActor (HouseholdRecipeQuestion) async -> Void) -> some View {
        Button {
            let answered = chosen
            Task {
                // R2: bounded by the recipes that are missing.
                for question in answered { await act(question) }
                if answered.count == gone.count { dismiss() }
            }
        } label: { title.frame(maxWidth: .infinity) }
            .buttonStyle(ActionPillButtonStyle(kind))
            .accessibilityIdentifier("recipeBook.goneSheet.\(id)")
    }
}

/// A row with a tick box, an icon and a name (`row({ bx, ic, t })`): a button that ticks it, one stop to VoiceOver.
struct HouseholdTickRow: View {
    let title: Text
    /// The icon before the name, if any.
    var sprite: WorldSprite?
    /// Whether the name is bold, as Choose all is.
    var bold = false
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button {
            FernletFeedback.system.play(.tick)
            toggle()
        } label: {
            AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
                HStack(spacing: 12) {
                    HouseholdJoinTickBox(isOn: isOn)
                    if let sprite { HouseholdJoinIconTile(sprite: sprite) }
                }
                HouseholdJoinRowWords(title: title, bold: bold)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
