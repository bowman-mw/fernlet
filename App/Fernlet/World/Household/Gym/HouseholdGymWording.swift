// HouseholdGymWording.swift
// Fernlet
//
// Puts the home gym's sentences together (step 3d): how much a list has, what a thing is called inside a sentence, and the two
// lines of each notice. Whole sentences from the catalog, one after the other.

import FernletDomainModel
import FernletHousehold
import Foundation

/// Number and gender of what a sentence is about: English needs the number, Spanish both.
nonisolated enum HouseholdGymGrammar: Equatable {
    case one, oneFeminine, several, severalFeminine
    /// The yoga mat: "la esterilla" in Spain, "el mat" in Mexico, so its sentences are its own.
    case oneMat

    /// Whether English says "are" and "them".
    var isSeveral: Bool { self == .several || self == .severalFeminine }

    /// A piece of equipment's, by its name in the catalog.
    init(_ item: GymEquipment) {
        switch item {
        case .weightPlates: self = .several
        case .dumbbells, .kettlebells, .resistanceBands, .battleRopes, .dipBars: self = .severalFeminine
        case .weightBench, .squatRack, .medicineBall, .sled, .foamRoller: self = .one
        case .yogaMat: self = .oneMat
        default: self = .oneFeminine
        }
    }

    /// A thing's.
    init(_ thing: HouseholdGymThing) {
        switch thing {
        case .gear: self = thing.equipment.map { HouseholdGymGrammar($0) } ?? .one
        case .dumbbells: self = .severalFeminine
        case .kettlebell, .bar: self = .oneFeminine
        case .plates: self = .several
        }
    }
}

/// A notice's two lines.
struct HouseholdGymLines: Equatable {
    let title: String
    var detail: String?
}

/// Puts the home gym's sentences together.
enum HouseholdGymWording {
    private static func plain(_ line: LocalizedStringResource) -> String { AddressedCopy.plain(line) }

    // MARK: - How much

    /// "5 things and 4 weights", "5 things", "4 weights": what isn't there isn't mentioned.
    static func amount(_ list: HouseholdGymList) -> String {
        let things = list.thingCount, weights = list.weightCount
        if weights == 0 { return plain(HouseholdGymCopy.amount(things: things)) }
        return plain(things == 0 ? HouseholdGymCopy.amount(weights: weights) : HouseholdGymCopy.amount(things: things, weights: weights))
    }

    /// "Home setup goes back to the 5 things and 4 weights you had. …"
    static func ownLine(_ own: HouseholdGymList, place: String, household: String) -> String {
        let things = own.thingCount, weights = own.weightCount
        let place = AddressedCopy.argument(place), household = AddressedCopy.argument(household)
        if weights == 0 { return plain(HouseholdGymCopy.ownLine(place, things: things, household: household)) }
        return plain(things == 0 ? HouseholdGymCopy.ownLine(place, weights: weights, household: household)
                                 : HouseholdGymCopy.ownLine(place, things: things, weights: weights, household: household))
    }

    /// "It has 9 things and 7 weights. Your own list for this place stays saved on your devices, and nothing on it changes."; only
    /// the first sentence for a place with nothing of its own.
    static func useLine(_ list: HouseholdGymList, hasOwn: Bool) -> String {
        let has = plain(HouseholdGymCopy.useHas(amount(list)))
        return hasOwn ? has + " " + plain(HouseholdGymCopy.useYoursStays) : has
    }

    // MARK: - Things by name

    /// "Weight bench", "a 53 lb kettlebell", "15 lb dumbbells". `bar` is the bar's weight. `nil` for equipment only a newer Fernlet knows.
    static func name(_ thing: HouseholdGymThing, bar: HouseholdGymWeight?) -> String? {
        switch thing {
        case .gear: return thing.equipment?.displayName
        case .dumbbells(let weight): return plain(HouseholdGymCopy.dumbbells(text(weight)))
        case .kettlebell(let weight): return plain(HouseholdGymCopy.kettlebell(text(weight), an: startsWithAVowel(weight)))
        case .plates(let weight): return plain(HouseholdGymCopy.plates(text(weight)))
        case .bar:
            guard let bar else { return GymEquipment.barbell.displayName }
            return plain(HouseholdGymCopy.bar(text(bar), an: startsWithAVowel(bar)))
        }
    }

    /// "53 lb", in the unit it was put in with.
    static func text(_ weight: HouseholdGymWeight) -> String { WeightInventoryText.weight(weight.value, weight.unit) }

    /// Whether English says "an" before the number: 8, 11, 18, 80 to 89 and 800 to 899.
    static func startsWithAVowel(_ weight: HouseholdGymWeight) -> Bool {
        let whole = weight.hundredths / 100
        return whole == 11 || whole == 18 || String(whole).hasPrefix("8")
    }

    /// The most names one line gives; what is over is counted.
    static let mostNames = 3

    /// "Pull-up bar", "Weight bench and Sled", "Weight bench, Sled, Yoga mat and 4 more".
    static func names(_ things: [HouseholdGymThing], bar: HouseholdGymWeight?) -> String {
        let all = things.compactMap { name($0, bar: bar) }
        guard all.count > mostNames else { return all.formatted(.list(type: .and)) }
        let first = all.prefix(mostNames).joined(separator: ", "), rest = all.count - mostNames
        return String(localized: "\(first) and \(rest) more")
    }

    // MARK: - Notices

    /// "New here: a 53 lb kettlebell" and "Your next plan can use it."; `nil` with nothing this build can name.
    static func news(_ things: [HouseholdGymThing], bar: HouseholdGymWeight?) -> HouseholdGymLines? {
        let shown = things.filter { name($0, bar: bar) != nil }
        guard let first = shown.first else { return nil }
        let grammar = shown.count == 1 ? HouseholdGymGrammar(first) : .several
        return HouseholdGymLines(title: plain(HouseholdGymCopy.new(names(shown, bar: bar))), detail: plain(HouseholdGymCopy.newLine(grammar)))
    }

    /// "Weight bench was taken off. What you've changed is still here."
    static func changed(_ change: HouseholdGymListChange, keepsMine: Bool) -> String {
        let first: String
        if let only = change.only, let name = name(only.thing, bar: change.bar) {
            let grammar = HouseholdGymGrammar(only.thing)
            first = capitalized(plain(only.isThereNow ? HouseholdGymCopy.putOn(name, grammar) : HouseholdGymCopy.takenOff(name, grammar)))
        } else {
            first = plain(HouseholdGymCopy.changedSeveral)
        }
        return keepsMine ? first + " " + plain(HouseholdGymCopy.changedYoursStays) : first
    }

    /// "The weight bench isn't in the home gym now" and "Today's plan uses it."
    /// With everything still there, only lighter or fewer, "The weights in the home gym are different now".
    static func question(_ gone: [HouseholdGymThing], isStillThere: Bool = false) -> HouseholdGymLines {
        if isStillThere { return HouseholdGymLines(title: plain(HouseholdGymCopy.goneChanged), detail: plain(HouseholdGymCopy.goneLine(.severalFeminine))) }
        guard gone.count == 1, let only = gone.first else {
            return HouseholdGymLines(title: plain(HouseholdGymCopy.goneSeveral), detail: plain(HouseholdGymCopy.goneLine(.several)))
        }
        let title: LocalizedStringResource
        switch only {
        case .gear: title = only.equipment.map { HouseholdGymCopy.gone($0) } ?? HouseholdGymCopy.goneSeveral
        // Which bar it was isn't known any more.
        case .bar: title = HouseholdGymCopy.gone(.barbell)
        case .dumbbells, .kettlebell, .plates: title = name(only, bar: nil).map { HouseholdGymCopy.goneWeight($0) } ?? HouseholdGymCopy.goneSeveral
        }
        let isKnown = only.equipment != nil || name(only, bar: nil) != nil
        return HouseholdGymLines(title: plain(title), detail: plain(HouseholdGymCopy.goneLine(isKnown ? HouseholdGymGrammar(only) : .several)))
    }

    /// "Home setup uses your own list again" and "You left Maple Street. It has the 5 things you had before."
    static func left(_ note: HouseholdGymLeftNote, place: String) -> HouseholdGymLines {
        let who = note.household.map { AddressedCopy.argument($0) }.map { plain(note.leftByChoice ? HouseholdGymCopy.youLeft($0) : HouseholdGymCopy.youAreOut($0)) }
        // A place with weights alone, or with nothing: there is no number to give.
        let place = AddressedCopy.argument(place)
        let what = note.isCopy ? plain(HouseholdGymCopy.leftCopyLine) : note.things > 0 ? plain(HouseholdGymCopy.leftThings(note.things)) : nil
        let detail = [who, what].compactMap { $0 }.joined(separator: " ")
        return HouseholdGymLines(title: plain(note.isCopy ? HouseholdGymCopy.leftCopyTitle(place) : HouseholdGymCopy.leftTitle(place)),
                                 detail: detail.isEmpty ? nil : detail)
    }

    /// The line under the switch.
    static func switchLine(isOn: Bool, hasOwn: Bool, household: String) -> LocalizedStringResource {
        guard isOn else { return HouseholdGymCopy.switchOff(household) }
        return hasOwn ? HouseholdGymCopy.switchOn(household) : HouseholdGymCopy.switchOnAlone(household)
    }

    /// The sentence with its first letter a capital: "A 53 lb kettlebell was taken off."
    private static func capitalized(_ sentence: String) -> String { sentence.prefix(1).localizedUppercase + sentence.dropFirst() }
}
