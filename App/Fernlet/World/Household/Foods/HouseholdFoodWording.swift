// HouseholdFoodWording.swift
// Fernlet
//
// Sentences and small readings the products and foods screens put together in a household (step 2e): whose a food is, its
// serving and its brand, the line under the share switch, and what changed in an original, as one sentence on the card and as
// rows in the list. Each is whole sentences from the catalog, one after the other, as `HouseholdRecipeWording` does.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FoodCatalog
import Foundation

/// Puts the products and foods screens' sentences together.
enum HouseholdFoodWording {
    nonisolated private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - The food

    /// The name as this device shows it: somebody else's that holds a word Fernlet doesn't show is hidden.
    nonisolated static func name(_ entry: HouseholdFoodEntry) -> String {
        entry.nameIsScreened ? plain(HouseholdRecipeCopy.hiddenName) : FoodNames.shown(entry.food)
    }

    /// What Fernlet itself writes where a label would name a brand.
    private static let appWrittenBrands: Set<String> = ["Custom ingredient", "Imported recipe"]

    /// The brand, or the website it was read from; `nil` for a food made by hand, whose stored brand is a word the app wrote.
    static func brand(_ food: FoodItem) -> String? {
        let brand = food.brandSource?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return brand.isEmpty || appWrittenBrands.contains(brand) ? nil : brand
    }

    /// "40 g", "2 tbsp": one serving in words; `nil` where nothing says how much it is.
    static func serving(_ food: FoodItem) -> String? {
        if let words = food.servingDescription?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty { return words }
        guard food.servingSize > 0 else { return nil }
        guard let unit = RecipeUnit.normalized(food.servingUnit) else { return "\(AmountNumber.display(food.servingSize)) \(food.servingUnit)" }
        return unit == .serving ? nil : AmountText.measure(food.servingSize, unit: unit)
    }

    /// The sprite of a food, worked out from its name alone, as a saved product's tile does.
    static func icon(_ entry: HouseholdFoodEntry) -> DishArt.Icon { DishArt.icon(forDishNamed: entry.food.name, mainIngredient: nil) }

    // MARK: - Whose

    /// Whose food it is, as the tag says it: "Added by Rae", "You".
    static func tag(_ person: HouseholdAddedBy) -> LocalizedStringResource {
        person.isMe ? HouseholdRecipeCopy.you : HouseholdFoodCopy.addedBy(HouseholdRecipeBoard.name(person))
    }

    /// The same for VoiceOver, after the food's name: "added by Rae", "added by you".
    static func spoken(_ person: HouseholdAddedBy) -> LocalizedStringResource {
        person.isMe ? HouseholdFoodCopy.spokenByYou : HouseholdFoodCopy.spokenBy(HouseholdRecipeBoard.name(person))
    }

    /// The original's name, where it is known and may be shown.
    private static func shownName(_ original: HouseholdFoodOriginal) -> String? { original.nameIsScreened ? nil : original.name }

    /// "From Rae's Oat crunch cereal"; "From Rae's food" without its name.
    static func from(_ original: HouseholdFoodOriginal) -> String {
        let person = HouseholdRecipeBoard.name(original.addedBy)
        guard !original.addedBy.isMe else { return original.name.map { plain(HouseholdRecipeCopy.fromYours($0)) } ?? plain(HouseholdFoodCopy.theOriginal) }
        return plain(shownName(original).map { HouseholdFoodCopy.fromTheirs(person, food: $0) } ?? HouseholdFoodCopy.fromTheirFood(person))
    }

    /// The same for the food an editor of a version opened with.
    static func from(_ entry: HouseholdFoodEntry) -> String? {
        guard let person = entry.addedBy else { return nil }
        let name = HouseholdRecipeBoard.name(person)
        return plain(entry.nameIsScreened ? HouseholdFoodCopy.fromTheirFood(name) : HouseholdFoodCopy.fromTheirs(name, food: FoodNames.shown(entry.food)))
    }

    /// "Rae's Oat crunch cereal"; "Rae's food" without its name.
    static func theirs(_ original: HouseholdFoodOriginal) -> String {
        guard !original.addedBy.isMe else { return original.name ?? plain(HouseholdFoodCopy.theOriginal) }
        let person = HouseholdRecipeBoard.name(original.addedBy)
        return plain(shownName(original).map { HouseholdRecipeCopy.theirs(person, recipe: $0) } ?? HouseholdFoodCopy.theirFood(person))
    }

    // MARK: - The switch

    /// The line under "Share with Maple Street" of `entry`, with the switch on or off: what waits first, then what on or off
    /// means. Switched off, while the others still have it, it says so.
    static func switchLine(_ entry: HouseholdFoodEntry, isOn: Bool, household: String, device: String) -> LocalizedStringResource {
        if entry.outcome == .tooLarge { return entry.isShared ? HouseholdFoodCopy.tooLargeNow : HouseholdFoodCopy.tooLarge }
        guard isOn else {
            return entry.isStillOutThere ? outLine(entry.waits, household: household, device: device) : HouseholdFoodCopy.shareOff
        }
        guard let wait = entry.waits else { return startLine(isOn: true, isAVersion: entry.versionOf != nil) }
        switch wait {
        case .offline: return HouseholdRecipeCopy.waitsOnline(device)
        case .noICloud: return HouseholdRecipeCopy.waitsSignIn
        case .iCloudFull: return HouseholdRecipeCopy.waitsFull
        case .noRoomToShare: return HouseholdFoodCopy.waitsNoRoom
        case .paused: return HouseholdRecipeCopy.waitsPaused(household)
        case .ownThingsGone: return HouseholdRecipeCopy.waitsShareAgain
        }
    }

    /// What on or off means, for a food that is not saved yet, or that waits for nothing.
    static func startLine(isOn: Bool, isAVersion: Bool = false) -> LocalizedStringResource {
        guard isOn else { return HouseholdFoodCopy.shareOff }
        return isAVersion ? HouseholdRecipeCopy.shareVersion : HouseholdFoodCopy.shareOn
    }

    /// The line of a food switched off here that the others still see.
    private static func outLine(_ wait: HouseholdRecipeWait?, household: String, device: String) -> LocalizedStringResource {
        switch wait {
        case .offline: HouseholdFoodCopy.outUntilOnline(device)
        case .noICloud: HouseholdFoodCopy.outUntilSignIn
        case .paused: HouseholdFoodCopy.outWhilePaused(household)
        case .iCloudFull, .noRoomToShare, .ownThingsGone: HouseholdFoodCopy.outLater
        case nil: HouseholdFoodCopy.shareOff
        }
    }

    // MARK: - What changed

    /// One thing that changed, as the card and its list tell it. Alcohol is never shown: it goes with the rest of the label.
    nonisolated struct Change: Equatable, Sendable {
        /// The whole sentence: "Protein went from 4 g to 6 g."
        let sentence: String
        /// What it is about: "Protein".
        let title: String
        /// What was and is: "Was 4 g, now 6 g".
        let detail: String
        /// Whether "Use it here too" brings it.
        let comesAlong: Bool
    }

    /// What changed, in the fields' order, the parts of the label nobody sees as one.
    static func changes(_ offer: HouseholdFoodOffer) -> [Change] {
        let unseen: Set<HouseholdFoodField> = [.alcohol, .nutrients, .portions]
        let seen = offer.changes.filter { !unseen.contains($0.field) }.map { change($0, offer: offer) }
        let rest = offer.changes.filter { unseen.contains($0.field) }
        guard !rest.isEmpty else { return seen }
        return seen + [Change(sentence: plain(HouseholdRecipeCopy.numbersSentence(FoodNames.shown(offer.now))), title: plain(HouseholdFoodCopy.nutritionRow),
                              detail: plain(HouseholdRecipeCopy.changedRow), comesAlong: rest.contains(where: \.comesAlong))]
    }

    private static func change(_ change: HouseholdFoodChange, offer: HouseholdFoodOffer) -> Change {
        let said = words(change.field, was: offer.was, now: offer.now)
        return Change(sentence: said.sentence, title: said.title, detail: said.detail, comesAlong: change.comesAlong)
    }

    private static func words(_ field: HouseholdFoodField, was: FoodItem?, now: FoodItem) -> (sentence: String, title: String, detail: String) {
        func grams(_ path: KeyPath<PreciseMacros, Double>) -> (was: String, now: String) {
            (AmountText.measure(was?.exactMacros[keyPath: path] ?? 0, unit: .gram), AmountText.measure(now.exactMacros[keyPath: path], unit: .gram))
        }
        func row(_ said: (was: String, now: String)) -> String { plain(HouseholdRecipeCopy.wasNow(said.was, now: said.now)) }
        let unknown = plain(HouseholdRecipeCopy.somethingChanged), changed = plain(HouseholdRecipeCopy.changedRow)
        switch field {
        case .name:
            let said = (was: was.map { FoodNames.shown($0) } ?? "", now: FoodNames.shown(now))
            return (plain(HouseholdRecipeCopy.nameSentence(said.now)), String(localized: "Name"), said.was.isEmpty ? said.now : row(said))
        case .serving:
            guard let before = was.flatMap({ serving($0) }), let after = serving(now), before != after else {
                return (unknown, String(localized: "Serving size"), changed)
            }
            return (plain(HouseholdFoodCopy.servingSentence(before, now: after)), String(localized: "Serving size"), row((before, after)))
        case .protein:
            let said = grams(\.protein)
            return (plain(HouseholdFoodCopy.proteinSentence(said.was, now: said.now)), String(localized: "Protein"), row(said))
        case .carbs:
            let said = grams(\.carbs)
            return (plain(HouseholdFoodCopy.carbsSentence(said.was, now: said.now)), String(localized: "Carbs"), row(said))
        case .fat:
            let said = grams(\.fat)
            return (plain(HouseholdFoodCopy.fatSentence(said.was, now: said.now)), String(localized: "Fat"), row(said))
        case .brand:
            guard let before = was.flatMap({ brand($0) }), let after = brand(now) else { return (unknown, plain(HouseholdFoodCopy.brandRow), changed) }
            return (unknown, plain(HouseholdFoodCopy.brandRow), row((before, after)))
        case .barcode: return (unknown, plain(HouseholdFoodCopy.barcodeRow), changed)
        case .alcohol, .nutrients, .portions: return (unknown, plain(HouseholdFoodCopy.nutritionRow), changed)
        }
    }

    /// Whether "Use it here too" would bring anything: not where the person changed each of those things themself.
    static func bringsAnything(_ changes: [Change]) -> Bool { changes.isEmpty || changes.contains(where: \.comesAlong) }

    /// The card's second line: the one thing that changed, how many did, or that something did; then that the person's own has
    /// not, or that theirs is different and stays.
    static func changed(_ changes: [Change]) -> String {
        let first = changes.count > 1 ? plain(HouseholdRecipeCopy.thingsChanged(changes.count)) : changes.first?.sentence ?? plain(HouseholdRecipeCopy.somethingChanged)
        return first + " " + plain(bringsAnything(changes) ? HouseholdFoodCopy.yoursHasnt : HouseholdFoodCopy.yoursStays)
    }

    /// A change's second line in the list; what the person changed themself says that it stays.
    static func detail(_ change: Change) -> String {
        change.comesAlong ? change.detail : change.detail + (change.detail.hasSuffix(".") ? " " : ". ") + plain(HouseholdFoodCopy.yoursStays)
    }
}
