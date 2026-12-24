// HouseholdFoodPage.swift
// Fernlet
//
// One product or food in a household (step 2e): what a serving gives, Log it, and below that what is the person's to do with
// it. On their own: Edit, the switch Share with Maple Street, Delete. On somebody else's: The label looks different (My
// version for a food made by hand), that only they can change it, the versions people made, and Report. A version keeps a link
// to its original, and says when that changed. Nothing here says who logged it, when it was scanned or how much anyone had.
//
// Everything that takes a food out for everyone, or deletes it, asks first. The page closes once its food is gone, but not
// while something is open over it.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The page of one product or food.
struct HouseholdFoodPage: View {
    var store: FernletStore
    /// Whose food, and which.
    let food: HouseholdFoodAddress
    /// Where a meal logged here is told.
    var onMealsLogged: MealLogReporter = .none
    /// Opens another food of the household in place of this one: the original, or a version.
    let open: (HouseholdFoodAddress) -> Void
    /// Closes the page: its food is gone.
    let close: () -> Void

    /// The food as it was last there, for the moment it takes to close, and for what is open over the page.
    @State private var lastKnown: HouseholdFoodEntry?
    @State private var editing: HouseholdFoodEditing?
    @State private var otherAmount: AmountRequest?
    @State private var asksToUpdate = false
    @State private var asksToTakeOut = false
    @State private var asksToDelete = false
    /// Who is being reported for this food, and whether the question or the note after it is up.
    @State private var reportSubject: PeerReportSubject?
    @State private var isReporting = false

    private var board: HouseholdFoodBoard { store.household.foods }
    private var actions: HouseholdFoodActions { store.household.foodActions }
    private var live: HouseholdFoodEntry? { board.entry(food) }
    private var hasSomethingOpen: Bool { editing != nil || otherAmount != nil || isReporting || reportSubject != nil }

    var body: some View {
        ZStack {
            if let entry = live ?? lastKnown { presented(entry) } else { FernletDottedPage().ignoresSafeArea() }
        }
        .onChange(of: live, initial: true) { _, now in if let now { lastKnown = now } }
        // With no household on the screens any more (left, switched off, the duress code) nothing of it stays up, open or not.
        .onChange(of: live == nil && (!hasSomethingOpen || !board.isOn), initial: true) { _, isOver in if isOver { close() } }
    }

    private func presented(_ entry: HouseholdFoodEntry) -> some View {
        page(entry)
            .fernletPushedPage(entry.kind == .scanned ? "Product" : HouseholdFoodCopy.madeByHandOne)
            .navigationBarTitleDisplayMode(.inline)
            .householdFoodUpdatePrompt($asksToUpdate)
            .householdFoodTakeOutPrompt($asksToTakeOut, food: HouseholdFoodWording.name(entry), household: board.household) {
                actions.setShared(entry.food.id, false)
            }
            .householdFoodDeletePrompt($asksToDelete, entry: entry, household: board.household) { _ = actions.delete(entry.food.id) }
            .peerReportFlow($reportSubject, onReport: { _, reason in
                if let key = entry.key { actions.report(key, reason) }
            }, onUp: { isReporting = $0 })
            .sheet(item: $editing) { what in
                HouseholdFoodEditor(store: store, editing: what) { saved in
                    editing = nil
                    // One that only the household had may come back under another id; a version opens nothing: this is still Rae's page.
                    if what.isOwn, .mine(saved.id) != food { open(.mine(saved.id)) }
                }
                .worldDesignLanguage()
            }
            .sheet(item: $otherAmount) { request in
                RecipeAmountSheet(store: store, request: request, onCancel: { otherAmount = nil }) { amount, mealType in
                    otherAmount = nil
                    log(entry, as: mealType, amount: amount)
                }
                .worldDesignLanguage()
            }
    }

    private func page(_ entry: HouseholdFoodEntry) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !entry.isMine, board.isPaused {
                    HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.pausedTitle(board.household)), detail: Text(HouseholdFoodCopy.pausedLine))
                }
                HouseholdFoodHeaderCard(entry: entry, look: look(entry))
                HouseholdFoodPageTop(entry: entry, board: board, actions: actions, open: open)
                RecipeServingCard(perServing: MacroTotals(entry.food.macros))
                buttons(entry)
                middle(entry)
                if !entry.versions.isEmpty {
                    HouseholdFoodVersionsCard(versions: board.versions(of: entry), looks: board.looks, open: open)
                }
                if let credit = entry.food.source.attributionLine {
                    HouseholdNote(text: Text(verbatim: credit)).accessibilityIdentifier("householdFood.credit")
                }
                lastLine(entry)
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .fernletPageBackground()
    }

    private func look(_ entry: HouseholdFoodEntry) -> CompanionAppearance? {
        (entry.addedBy ?? (entry.isMine ? board.listing.me : nil)).flatMap { board.looks[$0.member] }
    }

    // MARK: - The buttons

    /// Log it beside Edit on one's own and beside My version on a food made by hand; over The label looks different, whose words
    /// need the row, on somebody else's product.
    @ViewBuilder private func buttons(_ entry: HouseholdFoodEntry) -> some View {
        if entry.isMine {
            EqualColumnsOrStackLayout(spacing: 10, shrinkableWidth: RecipePageActions.iconWidth) {
                logButton(entry)
                secondButton(Text("Edit"), sprite: WorldSprites.pen, id: "householdFood.edit") { edit(entry) }
            }
        } else if entry.kind == .byHand {
            EqualColumnsOrStackLayout(spacing: 10, shrinkableWidth: RecipePageActions.iconWidth) {
                logButton(entry)
                secondButton(Text(HouseholdRecipeCopy.myVersion), sprite: nil, id: "householdFood.myVersion") { makeAVersion(entry) }
            }
        } else {
            logButton(entry)
            HouseholdLabelDifferentButton { makeAVersion(entry) }
        }
    }

    private func logButton(_ entry: HouseholdFoodEntry) -> some View {
        RecipeLogMenu(subject: entry.food.amountSubject, title: Text("Log it"), size: .regular, kind: .primary, showsPlus: true, fillsWidth: true,
                      identifier: "householdFood.log", onLog: { log(entry, as: $0, amount: LoggedAmount($1, of: entry.food.amountSubject)) },
                      onOther: { otherAmount = .product(entry.food, initial: $0) })
    }

    private func secondButton(_ title: Text, sprite: WorldSprite?, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let sprite { RecipeDroppableIcon { WorldPlaqueIcon(sprite: sprite, scale: 2) } }
                title.fixedSize()
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .accessibilityIdentifier(id)
    }

    /// Logs the food as a pick from a search is logged: anybody's, storing nothing among the person's foods.
    private func log(_ entry: HouseholdFoodEntry, as mealType: MealType, amount: LoggedAmount) {
        onMealsLogged([store.logCatalogFoodItem(entry.food, mealType: mealType, amount: amount)])
    }

    private func edit(_ entry: HouseholdFoodEntry) {
        guard let draft = actions.editDraft(entry.food.id) else {
            asksToUpdate = entry.needsUpdate
            return
        }
        editing = .own(entry, draft)
    }

    private func makeAVersion(_ entry: HouseholdFoodEntry) {
        guard let version = entry.key.flatMap(actions.versionDraft) else { return }
        editing = .version(version)
    }

    // MARK: - Under the buttons

    /// The switch on one's own, or who may change somebody else's. One that only the household has gets no switch: off would
    /// take it out while nothing of it stays here, and Delete says that.
    @ViewBuilder private func middle(_ entry: HouseholdFoodEntry) -> some View {
        if entry.isMine, entry.bookID != nil {
            HouseholdShareRow(household: board.household,
                              line: HouseholdFoodWording.switchLine(entry, isOn: entry.isShared, household: board.household, device: board.device),
                              isOn: Binding(get: { entry.isShared }, set: { isOn in
                                  if isOn { actions.setShared(entry.food.id, true) } else { asksToTakeOut = true }
                              }))
        } else if let person = entry.addedBy, !person.isMe {
            HouseholdNote(text: Text(Self.whoChangesIt(person))).accessibilityIdentifier("householdFood.whoChanges")
        }
    }

    /// "Only Rae can change this.", or that nobody can once Rae has gone.
    static func whoChangesIt(_ person: HouseholdAddedBy) -> LocalizedStringResource {
        if person.hasLeft { return HouseholdFoodCopy.nobodyCanChange }
        return person.name.map { HouseholdFoodCopy.onlyCanChange($0) } ?? HouseholdFoodCopy.onlyTheSharer
    }

    /// Delete on one's own, Report on somebody else's; nothing once they have gone.
    @ViewBuilder private func lastLine(_ entry: HouseholdFoodEntry) -> some View {
        if entry.isMine {
            HouseholdFoodTextLink(title: HouseholdFoodCopy.deleteFood, id: "householdFood.delete") { asksToDelete = true }
        } else if let key = entry.key, let person = entry.addedBy, !person.hasLeft {
            HouseholdFoodTextLink(title: HouseholdFoodCopy.report, id: "householdFood.report") {
                reportSubject = .householdFood(key.author, displayName: HouseholdRecipeBoard.name(person), household: board.household)
            }
        }
    }
}
