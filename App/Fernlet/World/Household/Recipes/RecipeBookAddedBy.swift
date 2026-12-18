// RecipeBookAddedBy.swift
// Fernlet
//
// Added by, the middle of the recipe book's filter panel in a household (step 2d, spec section 16): Anyone, several people
// at once, or Just me (only the recipes nobody else can see). Kept while the book is open and not written down: who a person
// looked up is nobody's business later. After leaving, the people whose names the copies carry stay in the list.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// Whose recipe an entry of the book is.
nonisolated enum RecipeBookAuthor: Hashable, Sendable {
    /// Somebody in the household, or the person holding this device.
    case member(HouseholdMemberID)
    /// The name a copy kept from a household carries.
    case copied(String)
}

/// Whose recipes the book shows.
nonisolated enum RecipeBookAddedBy: Equatable, Sendable {
    /// Everyone's.
    case anyone
    /// These people's.
    case people(Set<RecipeBookAuthor>)
    /// Only what nobody else can see.
    case justMe

    /// Whether `entry` is shown. A saved product has nobody's tag where the household's products don't show: only Anyone shows
    /// it then.
    func shows(_ entry: RecipeBookEntry) -> Bool {
        switch self {
        case .anyone: true
        case .justMe: entry.author == nil && (entry.kind != .products || entry.isAHouseholdsProduct)
        case .people(let people): entry.author.map(people.contains) ?? false
        }
    }

    /// Whether what `person` shared is shown: for a recipe this Fernlet can't read, which is no entry.
    func shows(_ person: HouseholdAddedBy) -> Bool {
        switch self {
        case .anyone: true
        case .justMe: false
        case .people(let people): people.contains(.member(person.member))
        }
    }

    /// The choice after `author`'s chip was tapped: added, taken off, and Anyone once nobody is left.
    func toggling(_ author: RecipeBookAuthor) -> RecipeBookAddedBy {
        guard case .people(var people) = self else { return .people([author]) }
        if people.remove(author) == nil { people.insert(author) }
        return people.isEmpty ? .anyone : .people(people)
    }

    /// Whether `author`'s chip is on.
    func includes(_ author: RecipeBookAuthor) -> Bool {
        if case .people(let people) = self { return people.contains(author) }
        return false
    }

    /// The same without anyone who is not in the list any more.
    func keeping(_ choices: [RecipeBookAuthorChoice]) -> RecipeBookAddedBy {
        guard !choices.isEmpty else { return .anyone }
        guard case .people(let people) = self else { return self }
        let left = people.intersection(choices.map(\.author))
        return left.isEmpty ? .anyone : .people(left)
    }
}

/// One person's chip.
nonisolated struct RecipeBookAuthorChoice: Identifiable, Equatable, Sendable {
    let author: RecipeBookAuthor
    let name: String
    var look: CompanionAppearance?
    /// Whether it is the person holding this device.
    var isMe = false

    var id: RecipeBookAuthor { author }
}

nonisolated extension HouseholdRecipeBoard {
    /// The people the filter offers: the person first, then everyone with recipes here, then the names on copies. Empty
    /// where nothing carries a tag: the panel has no Added by then.
    var authors: [RecipeBookAuthorChoice] {
        var out = listing.people.map { person in
            RecipeBookAuthorChoice(author: .member(person.id), name: tileTag(person.addedBy).name, look: looks[person.id],
                                   isMe: person.addedBy.isMe)
        }
        let known = Set(out.map(\.name))
        let copied = Set(listing.copyGroups.flatMap(\.copies).compactMap(\.addedBy)).subtracting(known).sorted()
        out += copied.map { RecipeBookAuthorChoice(author: .copied($0), name: $0) }
        return out
    }

    /// Who wrote the recipes "Update Fernlet to see this" stands for, under `filter`: among the recipes, and never in a search,
    /// which they have no words for.
    func unreadable(under filter: RecipeBookFilter, query: String) -> [HouseholdAddedBy] {
        guard query.isEmpty, filter.show == .all || filter.show == .yours else { return [] }
        return listing.unreadable.filter(filter.addedBy.shows)
    }

    /// Whose the recipe `id` is, for the filter; `nil` for one nobody else can see.
    func author(_ id: UUID) -> RecipeBookAuthor? {
        if let person = tag(id) { return .member(person.member) }
        guard let name = copy(id)?.addedBy else { return nil }
        // A copy of somebody who is in the household here too goes by their chip.
        let member = listing.people.first { !$0.addedBy.isMe && Self.name($0.addedBy) == name }
        return member.map { .member($0.id) } ?? .copied(name)
    }
}

/// The chips (`chips`): Anyone, each person with their companion, Just me. Several people may be on at once.
struct RecipeBookAddedByChips: View {
    let choices: [RecipeBookAuthorChoice]
    let chosen: RecipeBookAddedBy
    let onChange: (RecipeBookAddedBy) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            chip(Text(HouseholdRecipeCopy.anyone), isOn: chosen == .anyone) { onChange(.anyone) }
            ForEach(choices) { person in
                chip(Text(verbatim: person.name), face: (person.look, person.isMe), isOn: chosen.includes(person.author)) {
                    onChange(chosen.toggling(person.author))
                }
            }
            chip(Text(HouseholdRecipeCopy.justMe), isOn: chosen == .justMe) { onChange(chosen == .justMe ? .anyone : .justMe) }
        }
        .padding(.horizontal, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recipeBook.addedBy")
    }

    private func chip(_ name: Text, face: (look: CompanionAppearance?, isMe: Bool)? = nil, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button {
            FernletFeedback.system.play(.tick)
            action()
        } label: {
            HStack(spacing: 5) {
                if let face { HouseholdFace(look: face.look, isMe: face.isMe, scale: 1.4).accessibilityHidden(true) }
                name
            }
        }
        .buttonStyle(ChipButtonStyle(selected: isOn))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
