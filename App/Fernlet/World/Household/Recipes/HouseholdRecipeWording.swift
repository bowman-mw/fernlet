// HouseholdRecipeWording.swift
// Fernlet
//
// Sentences the recipe screens put together in a household (step 2d, spec section 16): which recipe a version came from,
// the line under the share switch, and what changed in an original, as one sentence on the card and as rows in the list.
// Each is whole sentences from the catalog, one after the other, never words glued together.

import FernletDomainModel
import FernletHousehold
import FoodCatalog
import Foundation

/// Puts the recipe screens' sentences together.
nonisolated enum HouseholdRecipeWording {
    private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Whose

    /// The original's name, where it is known and may be shown.
    private static func shownName(_ original: HouseholdOriginal) -> String? { original.nameIsScreened ? nil : original.name }

    /// "From Rae's Turkey chili"; "From Rae's recipe" without its name.
    static func from(_ original: HouseholdOriginal) -> String {
        let person = HouseholdRecipeBoard.name(original.addedBy)
        guard let recipe = shownName(original) else {
            return plain(original.addedBy.isMe ? HouseholdRecipeCopy.fromYourRecipe : HouseholdRecipeCopy.fromTheirRecipe(person))
        }
        return plain(original.addedBy.isMe ? HouseholdRecipeCopy.fromYours(recipe) : HouseholdRecipeCopy.fromTheirs(person, recipe: recipe))
    }

    /// "Rae's Turkey chili"; "Rae's recipe" without its name.
    static func theirs(_ original: HouseholdOriginal) -> String {
        let person = HouseholdRecipeBoard.name(original.addedBy)
        guard !original.addedBy.isMe else { return original.name ?? plain(HouseholdRecipeCopy.theOriginal) }
        return plain(shownName(original).map { HouseholdRecipeCopy.theirs(person, recipe: $0) } ?? HouseholdRecipeCopy.theirRecipe(person))
    }

    /// A name somebody gave a recipe, or that it is hidden where it holds a word Fernlet doesn't show.
    private static func screened(_ name: String) -> String {
        ItemNameModeration.containsBlockedTerm(name) ? plain(HouseholdRecipeCopy.hiddenName) : name
    }

    // MARK: - The switch

    /// The line under "Share with Maple Street": what waits first, then what on or off means. Switched off, while the others
    /// still have the recipe, it says so: only then is it really just the person's.
    static func switchLine(_ standing: HouseholdOwnRecipeStanding, isOn: Bool, isAVersion: Bool, household: String,
                           device: String) -> LocalizedStringResource {
        if standing.isTooLarge { return standing.isShared ? HouseholdRecipeCopy.tooLargeNow : HouseholdRecipeCopy.tooLarge }
        guard isOn else {
            return standing.isStillOutThere ? outLine(standing.waits, household: household, device: device) : HouseholdRecipeCopy.shareOff
        }
        switch standing.waits {
        case .offline: return HouseholdRecipeCopy.waitsOnline(device)
        case .noICloud: return HouseholdRecipeCopy.waitsSignIn
        case .iCloudFull: return HouseholdRecipeCopy.waitsFull
        case .noRoomToShare: return HouseholdRecipeCopy.waitsNoRoom
        case .paused: return HouseholdRecipeCopy.waitsPaused(household)
        case .ownThingsGone: return HouseholdRecipeCopy.waitsShareAgain
        case nil: return isAVersion ? HouseholdRecipeCopy.shareVersion : HouseholdRecipeCopy.shareOn
        }
    }

    /// The line of a recipe switched off here that the others still see; just "Only you can see it." while nothing holds it up.
    private static func outLine(_ wait: HouseholdRecipeWait?, household: String, device: String) -> LocalizedStringResource {
        switch wait {
        case .offline: HouseholdRecipeCopy.outUntilOnline(device)
        case .noICloud: HouseholdRecipeCopy.outUntilSignIn
        case .paused: HouseholdRecipeCopy.outWhilePaused(household)
        case .iCloudFull, .noRoomToShare, .ownThingsGone: HouseholdRecipeCopy.outLater
        case nil: HouseholdRecipeCopy.shareOff
        }
    }

    // MARK: - What changed

    /// Whether "Use it here too" would bring anything: not where the person changed each of those things themself.
    static func bringsAnything(_ changes: [HouseholdOriginalChange]) -> Bool { changes.isEmpty || changes.contains(where: \.comesAlong) }

    /// The card's second line: the one thing that changed, how many did, or that something did; then that the person's
    /// own has not, or that theirs is different and stays.
    static func changed(_ changes: [HouseholdOriginalChange]) -> String {
        let first = changes.count == 1 ? changes.first.map { sentence($0.kind) } ?? "" : changes.isEmpty
            ? plain(HouseholdRecipeCopy.somethingChanged) : plain(HouseholdRecipeCopy.thingsChanged(changes.count))
        return first + " " + plain(bringsAnything(changes) ? HouseholdRecipeCopy.yoursHasnt : HouseholdRecipeCopy.yoursStays)
    }

    /// One change as a sentence: "Cumin went from 1 tsp to 2 tsp."
    static func sentence(_ kind: HouseholdOriginalChange.Kind) -> String {
        switch kind {
        case .added(let line): plain(HouseholdRecipeCopy.addedSentence(food(line)))
        case .removed(let line): plain(HouseholdRecipeCopy.removedSentence(food(line)))
        case .amount(let was, let now): plain(HouseholdRecipeCopy.amountSentence(food(was), was: amount(was), now: amount(now)))
        case .numbers(let line): plain(HouseholdRecipeCopy.numbersSentence(food(line)))
        case .steps: plain(HouseholdRecipeCopy.stepsSentence)
        case .name(_, let now): plain(HouseholdRecipeCopy.nameSentence(screened(now)))
        case .servings(let was, let now): plain(HouseholdRecipeCopy.servingsSentence("\(was)", now: "\(now)"))
        case .makes: plain(HouseholdRecipeCopy.makesSentence)
        }
    }

    /// One change as a row: what it is about, and what was and is. The person's own words about what stays follow it.
    static func row(_ change: HouseholdOriginalChange) -> (title: String, detail: String) {
        let row = words(change)
        guard !change.comesAlong, change.yours == nil else { return row }
        return (row.title, row.detail + (row.detail.hasSuffix(".") ? " " : ". ") + plain(HouseholdRecipeCopy.yoursStays))
    }

    private static func words(_ change: HouseholdOriginalChange) -> (title: String, detail: String) {
        switch change.kind {
        case .added(let line): (food(line), plain(HouseholdRecipeCopy.addedRow(amount(line))))
        case .removed(let line): (food(line), plain(HouseholdRecipeCopy.removedRow))
        case .amount(let was, let now):
            (food(was), change.yours.map { plain(HouseholdRecipeCopy.wasNowStays(amount(was), now: amount(now), food: FoodNames.shown($0).lowercasedFirst)) }
                ?? plain(HouseholdRecipeCopy.wasNow(amount(was), now: amount(now))))
        case .numbers(let line): (food(line), plain(HouseholdRecipeCopy.numbersRow))
        case .steps: (String(localized: "Steps"), plain(HouseholdRecipeCopy.changedRow))
        case .name(let was, let now): (plain(HouseholdRecipeCopy.nameRow), plain(HouseholdRecipeCopy.wasNow(screened(was), now: screened(now))))
        case .servings(let was, let now): (String(localized: "Servings"), plain(HouseholdRecipeCopy.wasNow("\(was)", now: "\(now)")))
        case .makes: (plain(HouseholdRecipeCopy.makesRow), plain(HouseholdRecipeCopy.changedRow))
        }
    }

    /// A line's food as the recipe page draws it, in the app's language.
    private static func food(_ line: HouseholdKeptLine) -> String { FoodNames.shown(line.name) }

    /// What a line amounts to, as the recipe page writes it: "1 tsp", "2". Nothing for a line of words.
    static func amount(_ line: HouseholdKeptLine) -> String {
        guard let quantity = line.quantity else { return "" }
        let number = quantity.formatted(.number.precision(.fractionLength(0...2)))
        guard let unit = line.unit, unit != RecipeUnit.each.rawValue, !unit.isEmpty else { return number }
        return number + " " + RecipePortionWords.shown(unit, count: quantity)
    }

    // MARK: - The editor

    /// What a row of a version says under its name: "Was kidney beans", "Was 1 tsp", "New in yours"; nothing for a line
    /// that is as it was.
    static func mark(_ mark: HouseholdVersionLineMark) -> String? {
        switch mark {
        case .same: nil
        case .amount(let was): amount(was).isEmpty ? nil : plain(HouseholdRecipeCopy.wasLine(amount(was)))
        case .insteadOf(let name): plain(HouseholdRecipeCopy.wasLine(FoodNames.shown(name).lowercasedFirst))
        case .new: plain(HouseholdRecipeCopy.newInYours)
        }
    }

    /// The marks of a version's editor rows beside the original as it was, by row id.
    static func marks(_ rows: [ManualRecipeIngredientInput], beside kept: HouseholdKeptOriginal?) -> [UUID: String] {
        guard let kept, !kept.lines.isEmpty else { return [:] }
        let shown = rows.filter { !$0.trimmedName.isEmpty }
        let lines = shown.map { row in
            HouseholdKeptLine(name: row.trimmedName, quantity: row.quantity, unit: row.portion?.label ?? RecipeUnit.normalized(row.unit)?.rawValue ?? row.unit)
        }
        return Dictionary(zip(shown.map(\.id), kept.marks(lines)).compactMap { id, mark in Self.mark(mark).map { (id, $0) } },
                          uniquingKeysWith: { first, _ in first })
    }
}

nonisolated extension String {
    /// The same with its first letter small, for a food's name inside a sentence ("Was kidney beans"); a name that
    /// holds more capitals ("BBQ sauce") or is somebody's ("Mike's oil") is left as it is.
    var lowercasedFirst: String {
        guard let first, !dropFirst().contains(where: { $0.isUppercase || $0 == "'" || $0 == "\u{2019}" }) else { return self }
        return first.lowercased() + dropFirst()
    }
}
