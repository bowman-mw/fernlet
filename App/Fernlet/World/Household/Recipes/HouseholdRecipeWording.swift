// HouseholdRecipeWording.swift
// Fernlet
//
// Sentences the recipe screens put together in a household (step 2d, spec section 16): which recipe a version came from,
// the line under the share switch, and what changed in an original, as one sentence on the card and as rows in the list.
// Each is whole sentences from the catalog, one after the other, never words glued together.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Puts the recipe screens' sentences together.
nonisolated enum HouseholdRecipeWording {
    private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - Whose

    /// "From Rae's Turkey chili".
    static func from(_ original: HouseholdOriginal) -> String {
        let recipe = original.name ?? plain(HouseholdRecipeCopy.theOriginal)
        guard !original.addedBy.isMe else { return plain(HouseholdRecipeCopy.fromYours(recipe)) }
        return plain(HouseholdRecipeCopy.fromTheirs(HouseholdRecipeBoard.name(original.addedBy), recipe: recipe))
    }

    /// "Rae's Turkey chili".
    static func theirs(_ original: HouseholdOriginal) -> String {
        let recipe = original.name ?? plain(HouseholdRecipeCopy.theOriginal)
        guard !original.addedBy.isMe else { return recipe }
        return plain(HouseholdRecipeCopy.theirs(HouseholdRecipeBoard.name(original.addedBy), recipe: recipe))
    }

    // MARK: - The switch

    /// The line under "Share with Maple Street": what waits first, then what on or off means.
    static func switchLine(_ standing: HouseholdOwnRecipeStanding, isOn: Bool, isAVersion: Bool, household: String,
                           device: String) -> LocalizedStringResource {
        if standing.isTooLarge { return HouseholdRecipeCopy.tooLarge }
        guard isOn else { return HouseholdRecipeCopy.shareOff }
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

    // MARK: - What changed

    /// The card's second line: the one thing that changed, how many did, or that something did; then that the person's
    /// own has not.
    static func changed(_ changes: [HouseholdOriginalChange]) -> String {
        let first = changes.count == 1 ? changes.first.map { sentence($0.kind) } ?? "" : changes.isEmpty
            ? plain(HouseholdRecipeCopy.somethingChanged) : plain(HouseholdRecipeCopy.thingsChanged(changes.count))
        return first + " " + plain(HouseholdRecipeCopy.yoursHasnt)
    }

    /// One change as a sentence: "Cumin went from 1 tsp to 2 tsp."
    static func sentence(_ kind: HouseholdOriginalChange.Kind) -> String {
        switch kind {
        case .added(let line): plain(HouseholdRecipeCopy.addedSentence(line.name))
        case .removed(let line): plain(HouseholdRecipeCopy.removedSentence(line.name))
        case .amount(let was, let now): plain(HouseholdRecipeCopy.amountSentence(was.name, was: amount(was), now: amount(now)))
        case .numbers(let line): plain(HouseholdRecipeCopy.numbersSentence(line.name))
        case .steps: plain(HouseholdRecipeCopy.stepsSentence)
        case .name(_, let now): plain(HouseholdRecipeCopy.nameSentence(now))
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
        case .added(let line): (line.name, plain(HouseholdRecipeCopy.addedRow(amount(line))))
        case .removed(let line): (line.name, plain(HouseholdRecipeCopy.removedRow))
        case .amount(let was, let now):
            (was.name, change.yours.map { plain(HouseholdRecipeCopy.wasNowStays(amount(was), now: amount(now), food: $0.lowercasedFirst)) }
                ?? plain(HouseholdRecipeCopy.wasNow(amount(was), now: amount(now))))
        case .numbers(let line): (line.name, plain(HouseholdRecipeCopy.numbersRow))
        case .steps: (String(localized: "Steps"), plain(HouseholdRecipeCopy.changedRow))
        case .name(let was, let now): (plain(HouseholdRecipeCopy.nameRow), plain(HouseholdRecipeCopy.wasNow(was, now: now)))
        case .servings(let was, let now): (String(localized: "Servings"), plain(HouseholdRecipeCopy.wasNow("\(was)", now: "\(now)")))
        case .makes: (plain(HouseholdRecipeCopy.makesRow), plain(HouseholdRecipeCopy.changedRow))
        }
    }

    /// What a line amounts to, as the recipe page writes it: "1 tsp", "2". Nothing for a line of words.
    static func amount(_ line: HouseholdKeptLine) -> String {
        guard let quantity = line.quantity else { return "" }
        let number = quantity.formatted(.number.precision(.fractionLength(0...2)))
        guard let unit = line.unit, unit != RecipeUnit.each.rawValue, !unit.isEmpty else { return number }
        return number + " " + unit
    }

    // MARK: - The editor

    /// What a row of a version says under its name: "Was kidney beans", "Was 1 tsp", "New in yours"; nothing for a line
    /// that is as it was.
    static func mark(_ mark: HouseholdVersionLineMark) -> String? {
        switch mark {
        case .same: nil
        case .amount(let was): amount(was).isEmpty ? nil : plain(HouseholdRecipeCopy.wasLine(amount(was)))
        case .insteadOf(let name): plain(HouseholdRecipeCopy.wasLine(name.lowercasedFirst))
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
