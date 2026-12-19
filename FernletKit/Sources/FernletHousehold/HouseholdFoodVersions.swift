// HouseholdFoodVersions.swift
// FernletHousehold
//
// A version of somebody else's product ("The label looks different") or food ("My version") beside the one it came from
// (household step 2e): what changed in the original since, and the version with those changes brought in. Only what the
// original changed and the person did not comes along.
//
// THE NUMBERS BELONG TO THEIR SERVING. Where the serving is another in any of the three (the original as it was, as it is,
// and the person's), one number can't be taken without the others: then the serving and all its numbers come along together,
// and only if the person changed none of them.

import FernletDomainModel
import Foundation

/// Something a food says, as the card about a changed original lists it.
public nonisolated enum HouseholdFoodField: String, CaseIterable, Sendable {
    /// Its name, and its brand.
    case name, brand
    /// The serving: how much, in what, and the label's own words for it.
    case serving
    /// Grams in one serving.
    case protein, carbs, fat, alcohol
    /// Vitamins, minerals and the rest of the label.
    case nutrients
    /// What a cup or a piece of it weighs.
    case portions
    /// Its barcode.
    case barcode

    /// The ones that are so many in one serving.
    static let perServing: Set<HouseholdFoodField> = [.protein, .carbs, .fat, .alcohol, .nutrients]

    /// Whether two foods say the same of it.
    func isSame(_ lhs: FoodItem, _ rhs: FoodItem) -> Bool {
        let (here, there) = (lhs.exactMacros, rhs.exactMacros)
        switch self {
        case .name: return lhs.name == rhs.name
        case .brand: return (lhs.brandSource ?? "") == (rhs.brandSource ?? "")
        case .serving: return lhs.servingSize == rhs.servingSize && lhs.servingUnit == rhs.servingUnit
            && (lhs.servingDescription ?? "") == (rhs.servingDescription ?? "")
        case .protein: return here.protein == there.protein
        case .carbs: return here.carbs == there.carbs
        case .fat: return here.fat == there.fat
        case .alcohol: return here.alcohol == there.alcohol
        case .nutrients: return lhs.micronutrients == rhs.micronutrients
        case .portions: return lhs.portions == rhs.portions
        case .barcode: return FoodBarcode.normalized(lhs.barcode) == FoodBarcode.normalized(rhs.barcode)
        }
    }
}

/// One thing that changed in an original.
public nonisolated struct HouseholdFoodChange: Equatable, Sendable {
    /// What.
    public let field: HouseholdFoodField
    /// Whether Use it here too brings it into the version: not where the person changed the same, or where the serving its
    /// number belongs to is another than theirs.
    public let comesAlong: Bool

    /// Makes one from its parts.
    public init(field: HouseholdFoodField, comesAlong: Bool) {
        self.field = field
        self.comesAlong = comesAlong
    }
}

/// An original that changed since a version was made from it, or last looked at: Keep mine, or Use it here too.
public nonisolated struct HouseholdFoodOffer: Equatable, Sendable {
    /// The version, by its id among the person's own foods.
    public let bookID: UUID
    /// The original.
    public let original: HouseholdFoodKey
    /// The original as it was: for "went from 4 g to 6 g". `nil` when that is not known.
    public let was: FoodItem?
    /// The original as it is, its name as it may be shown.
    public let now: FoodItem
    /// What changed, in the fields' order. Empty when what changed is nothing listed, or nothing is known of how it was: the
    /// card then says only that it changed.
    public let changes: [HouseholdFoodChange]

    /// Makes one from its parts.
    public init(bookID: UUID, original: HouseholdFoodKey, was: FoodItem?, now: FoodItem, changes: [HouseholdFoodChange]) {
        self.bookID = bookID
        self.original = original
        self.was = was
        self.now = now
        self.changes = changes
    }
}

/// Puts a changed original and a version of it together.
nonisolated enum HouseholdFoodComparison {
    /// What changed between `kept`, the original as it was, and `now`, and which of it comes into `mine`.
    static func changes(kept: FoodItem, now: FoodItem, mine: FoodItem) -> [HouseholdFoodChange] {
        let fields = HouseholdFoodField.allCases
        let moved = Set(fields.filter { !$0.isSame(kept, now) }), typed = Set(fields.filter { !$0.isSame(kept, mine) })
        let numbers = HouseholdFoodField.perServing.union([.serving])
        // One serving in all three: each number is by itself. Otherwise all of them together, or none.
        let isOneServing = !moved.contains(.serving) && !typed.contains(.serving)
        let mayTakeNumbers = typed.isDisjoint(with: numbers)
        return fields.filter(moved.contains).map { field in
            let isFree = isOneServing || !numbers.contains(field) ? !typed.contains(field) : mayTakeNumbers
            return HouseholdFoodChange(field: field, comesAlong: isFree)
        }
    }

    /// `mine` with what comes along of `now`. What the person changed stays, and so do the id and what never travels.
    static func merged(_ now: FoodItem, into mine: FoodItem, kept: FoodItem) -> FoodItem {
        let taken = Set(changes(kept: kept, now: now, mine: mine).filter(\.comesAlong).map(\.field))
        func pick(_ field: HouseholdFoodField) -> FoodItem { taken.contains(field) ? now : mine }
        let macros = Macros(protein: pick(.protein).macros.protein, carbs: pick(.carbs).macros.carbs, fat: pick(.fat).macros.fat,
                            alcohol: pick(.alcohol).macros.alcohol, fiber: pick(.nutrients).macros.fiber)
        let precise = PreciseMacros(protein: pick(.protein).exactMacros.protein, carbs: pick(.carbs).exactMacros.carbs, fat: pick(.fat).exactMacros.fat)
        return FoodItem(
            id: mine.id, name: pick(.name).name, brandSource: pick(.brand).brandSource, servingSize: pick(.serving).servingSize,
            servingUnit: pick(.serving).servingUnit, macros: macros, micronutrients: pick(.nutrients).micronutrients, category: mine.category,
            source: mine.source, dataType: mine.dataType, sourceURL: mine.isFromSamePage(as: kept) ? mine.ownLink(whereSameAs: now) : mine.sourceURL,
            servingDescription: pick(.serving).servingDescription, verificationPolicyDays: mine.verificationPolicyDays,
            lastVerified: mine.lastVerified, tags: mine.tags, portions: pick(.portions).portions, barcode: pick(.barcode).barcode,
            preciseMacros: precise)
    }
}

extension HouseholdFoodDesk {
    /// What "The label looks different" and "My version" open with: somebody else's food with everything filled in, as a new one
    /// of the person's own, and the link to the first one. Nothing is made yet: once it is saved, hand the link to
    /// ``foodCreated(_:shares:link:)``. Versions of versions point at the same first one.
    public func version(of key: HouseholdFoodKey) -> (food: FoodItem, link: HouseholdFoodLink)? {
        guard let shared = shelf.foods[key] else { return nil }
        var food = shared.shown
        food.id = UUID()
        food.lastVerified = nil
        let original = shared.body.original ?? key
        return (food, HouseholdFoodLink(original: original, now: shelf.foods[original]?.food))
    }

    /// The link of a version: from what waits, or from its row. Out of the household, from this device first: what the person
    /// answered since is there, and the row's last live form still says what was before.
    public func link(ofBook id: UUID) -> HouseholdFoodLink? { link(ofBook: id, reader: reader) }

    func link(ofBook id: UUID, reader: HouseholdFoodReader) -> HouseholdFoodLink? {
        let item = reader.item(ofBook: id), kept = ledger.links[id.uuidString]
        if let kept, !reader.isIn(item) { return kept }
        return ledger.waiting(for: item)?.link ?? ledger.carried[item.hex]?.acts.link
            ?? shelf.own[item]?.food.flatMap { HouseholdFoodLink($0.body) } ?? kept
    }

    /// The offer on a version: there while the original says something else than it did when this was made from it or last
    /// looked at. Keep mine and Use it here too each end it.
    public func offer(ofBook id: UUID) -> HouseholdFoodOffer? { offer(ofBook: id, reader: reader) }

    func offer(ofBook id: UUID, reader: HouseholdFoodReader) -> HouseholdFoodOffer? {
        guard let link = link(ofBook: id, reader: reader), let key = link.original, let original = shelf.foods[key],
              let basedOn = link.basedOn, basedOn.hex != original.digest.full, let mine = reader.shown(ofBook: id)?.food else { return nil }
        let changes = link.kept.map { HouseholdFoodComparison.changes(kept: $0, now: original.food, mine: mine) } ?? []
        return HouseholdFoodOffer(bookID: id, original: key, was: link.kept, now: original.shown, changes: changes)
    }

    /// "Keep mine": the version stays as it is, and this state of the original is not offered again, on any device.
    public func keepMine(_ id: UUID) {
        moveBasedOn(id)
        noted()
    }

    /// "Use it here too": the version with what the original changed brought in, for the store to save under the same id. Call
    /// ``tookOriginal(_:)`` once it is saved.
    public func originalForVersion(_ id: UUID) -> FoodItem? {
        let reader = reader
        guard offer(ofBook: id, reader: reader) != nil, let link = link(ofBook: id, reader: reader), let key = link.original,
              let original = shelf.foods[key], let mine = reader.shown(ofBook: id)?.food else { return nil }
        // Without the original as it was, nothing says what is the person's own: the original, whole.
        return HouseholdFoodComparison.merged(original.shown, into: mine, kept: link.kept ?? mine)
    }

    /// The store saved the original's changes into the version: a new edit by its author.
    public func tookOriginal(_ id: UUID) {
        moveBasedOn(id)
        foodSaved(id)
        noted()
    }

    /// Both answers move the digest and the kept food, together.
    private func moveBasedOn(_ id: UUID) {
        guard shelf.isIn, let key = link(ofBook: id)?.original, let original = shelf.foods[key] else { return }
        setLink(HouseholdFoodLink(original: key, now: original.food), ofBook: id)
    }
}
