// HouseholdFoodTags.swift
// Fernlet
//
// Whose a product or food is, wherever it shows in a household (step 2e): the recipe book's tiles and its filter, the rows a
// search offers (Log meal, Adjust meal, the recipe editor), and the share switch under the name of one that is being saved.
// With no household, in a decoy and with products switched off here none of it is there.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

extension HouseholdFoodBoard {
    /// The tag of the saved product a tile holds by `id`; `nil` for one that is just the person's.
    func tileTag(_ id: UUID) -> RecipeTileTag? {
        guard let person = tag(id) else { return nil }
        return RecipeTileTag(look: looks[person.member], isMe: person.isMe, name: person.isMe ? AddressedCopy.plain(HouseholdRecipeCopy.you) : HouseholdRecipeBoard.name(person),
                             versions: entry(id)?.versions.count ?? 0, spoken: AddressedCopy.plain(HouseholdFoodWording.spoken(person)))
    }

    /// The people whose web products are in the recipe book, for its filter: the person first, then by name.
    var bookAuthors: [RecipeBookAuthorChoice] {
        var seen: Set<HouseholdMemberID> = []
        // R2: bounded by the foods one phone holds.
        let people = (listing.entries.filter { $0.isMine && $0.food.tags.contains("web-import") } + othersImportedProducts).compactMap(\.addedBy).filter { seen.insert($0.member).inserted }
        return people.sorted { ($0.isMe ? 0 : 1, HouseholdRecipeBoard.name($0)) < ($1.isMe ? 0 : 1, HouseholdRecipeBoard.name($1)) }.map { person in
            RecipeBookAuthorChoice(author: .member(person.member), name: person.isMe ? AddressedCopy.plain(HouseholdRecipeCopy.you) : HouseholdRecipeBoard.name(person),
                                   look: looks[person.member], isMe: person.isMe)
        }
    }
}

extension [RecipeBookAuthorChoice] {
    /// The people with recipes, and after them those with products alone.
    static func merged(_ recipes: Self, _ products: Self) -> Self {
        let known = Set(recipes.map(\.author))
        return recipes + products.filter { !known.contains($0.author) }
    }
}

// MARK: - Search rows

extension EnvironmentValues {
    /// The household a search row asks whose a food is. Nil outside the sheets that search, and in previews.
    @Entry var householdOfSearch: HouseholdState?
}

extension View {
    /// The search rows in this view say who added somebody else's product ("Added by Rae"), where the household has any.
    func saysWhoAddedFoods(_ household: HouseholdState) -> some View { environment(\.householdOfSearch, household) }
}

extension Optional where Wrapped == HouseholdState {
    /// What a search row's small tag says: who added somebody else's product, else the food's own source, as ever.
    func sourceLabel(_ food: FoodItem) -> String {
        guard let person = self?.foods.tag(food.id), !person.isMe else { return food.dataSourceLabel }
        return AddressedCopy.plain(HouseholdFoodWording.tag(person))
    }
}

// MARK: - One being saved

/// "Share with Maple Street" under the name of a product or food that is being saved for the first time; nothing where the
/// household's products don't show. It asks nothing: the food is not there yet.
struct HouseholdNewFoodShareRow: View {
    /// The household's products and foods as the screens read them.
    let board: HouseholdFoodBoard
    @Binding var isOn: Bool

    var body: some View {
        if board.isOn {
            HouseholdShareRow(household: board.household, line: HouseholdFoodWording.startLine(isOn: isOn), isOn: $isOn)
        }
    }

    /// How a food saved under the switch starts: as the switch says, and by itself where none was shown.
    static func start(_ isOn: Bool, on board: HouseholdFoodBoard) -> HouseholdFoodStart { .shared(board.isOn ? isOn : nil) }
}
