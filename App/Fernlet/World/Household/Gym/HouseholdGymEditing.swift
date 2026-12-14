// HouseholdGymEditing.swift
// Fernlet
//
// The rules of the equipment page in a household that need no screen (step 3d): what the switch asks, which of the notices shows,
// what "This list just changed" is about, and what a place made from the household's card is called.

import FernletDomainModel
import FernletHousehold
import Foundation

/// What the switch asks before it does anything.
enum HouseholdGymAsk: Equatable {
    /// `h2`: the household's list is empty and the place's own is not. `own` is the place's.
    case putIn(own: HouseholdGymList)
    /// `h3`: the household has a list. `missing` is what the place's own has and it doesn't, empty where that can't be put in.
    case use(list: HouseholdGymList, hasOwn: Bool, missing: HouseholdGymList)
    /// `h11`: back to the place's own list.
    case useOwn(own: HouseholdGymList)
    /// `h12`: the place never had a list, so it keeps a copy.
    case keepCopy

    /// What turning the switch on asks at a place whose own list is `own`; `nil` with nothing to ask: both lists are empty.
    static func turningOn(own: HouseholdGymList, board: HouseholdGymBoard) -> HouseholdGymAsk? {
        guard board.list.isEmpty else {
            // Nothing can be put in while the household is paused or still being read.
            let missing = board.hold == nil ? own.missing(from: board.list) : HouseholdGymList()
            return .use(list: board.list, hasOwn: !own.isEmpty, missing: missing)
        }
        return own.isEmpty ? nil : .putIn(own: own)
    }

    /// What turning it off asks.
    static func turningOff(own: HouseholdGymList, hasOwn: Bool) -> HouseholdGymAsk { hasOwn ? .useOwn(own: own) : .keepCopy }
}

/// An answer to ``HouseholdGymAsk``. Cancel and Keep Maple Street's do nothing.
enum HouseholdGymAnswer: Equatable {
    /// The place becomes the household's.
    case on(HouseholdGymStart)
    /// It stops being the household's.
    case off
}

extension HouseholdGymBoard {
    /// Whether the switch may go on now: with the household paused, or its list not read yet, only where there is a list to use.
    var mayTurnOn: Bool { hold == nil || !list.isEmpty }

    /// `location` as it counts for training: with the household's equipment where it is the household's place.
    func shown(_ location: WorkoutLocation, unit: LoadUnit) -> WorkoutLocation {
        isHouseholds(location.id) ? list.applied(to: location, unit: unit) : location
    }

    /// The household's name for a row about `id`, where that place is the household's.
    func householdName(of id: UUID) -> String? { isHouseholds(id) ? household : nil }
}

/// What somebody else changed on the list while it is open here, since the notice was last closed.
struct HouseholdGymListChange: Equatable {
    /// What was put on.
    private(set) var added: [HouseholdGymThing] = []
    /// What was taken off.
    private(set) var removed: [HouseholdGymThing] = []
    /// Another bar, or another number of plates.
    private(set) var other: [HouseholdGymThing] = []
    /// The bar's weight, to name a bar that was put on.
    private(set) var bar: HouseholdGymWeight?

    /// Nothing this build can name.
    var isEmpty: Bool { added.isEmpty && removed.isEmpty && other.isEmpty }

    /// The one thing it is about, and whether it is on the list now; `nil` for several, and for a number that changed.
    var only: (thing: HouseholdGymThing, isThereNow: Bool)? {
        guard other.isEmpty, added.count + removed.count == 1 else { return nil }
        return added.first.map { ($0, true) } ?? removed.first.map { ($0, false) }
    }

    /// Takes in what changed now. Something taken off and put back is no change.
    mutating func take(_ changes: HouseholdGymChanges, bar: HouseholdGymWeight?) {
        var on = Set(added), off = Set(removed)
        // R2: bounded by the things of one list, here and below.
        for thing in changes.added where Self.isShown(thing) && off.remove(thing) == nil { on.insert(thing) }
        for thing in changes.removed where Self.isShown(thing) && on.remove(thing) == nil { off.insert(thing) }
        added = on.sorted()
        removed = off.sorted()
        other = Set(other).union(changes.changed).subtracting(on).subtracting(off).sorted()
        self.bar = bar
    }

    /// Whether this build can name it.
    private static func isShown(_ thing: HouseholdGymThing) -> Bool {
        if case .gear = thing { return thing.equipment != nil }
        return true
    }
}

/// The one notice under the switch while the place is the household's.
enum HouseholdGymNotice: Equatable {
    /// `h17`
    case paused
    /// The list isn't read yet.
    case gettingReady
    /// `h16`
    case household(HouseholdNotice)
    /// `h15`
    case changed(HouseholdGymListChange)
    /// `h7`
    case news([HouseholdGymThing])
    /// `h8`
    case empty
    /// `h6`: none of them, so the line that anyone can change the list.
    case everyone

    /// Which of them shows: one at a time, in this order.
    static func shown(_ board: HouseholdGymBoard, changed: HouseholdGymListChange) -> HouseholdGymNotice {
        switch board.hold {
        case .paused: return .paused
        case .gettingReady: return .gettingReady
        case nil: break
        }
        if let notice = board.notice { return .household(notice) }
        if !changed.isEmpty { return .changed(changed) }
        if HouseholdGymWording.news(board.news, bar: board.list.bar) != nil { return .news(board.news) }
        return board.list.isEmpty ? .empty : .everyone
    }
}

/// A place made from the household's card.
enum HouseholdGymNewPlace {
    /// What it is called: the first of "Home setup", "Home", "Home setup 2"… that no place has. Never the household's name: a
    /// place's name is in iCloud and shows after the duress code. The two first are the frozen names a screen draws translated.
    static func name(notIn taken: [String]) -> String {
        let taken = Set(taken)
        if let free = ["Home setup", "Home"].first(where: { !taken.contains($0) }) { return free }
        let shown = WorkoutLocationNames.displayed("Home setup") ?? "Home setup"
        // R2: one more than there are names, so one of them is free.
        for number in 2 ... taken.count + 2 where !taken.contains("\(shown) \(number)") { return "\(shown) \(number)" }
        return shown
    }

    /// The place, with nothing of its own.
    static func make(notIn places: [WorkoutLocation]) -> WorkoutLocation {
        WorkoutLocation(name: name(notIn: places.map(\.name)), ownedEquipment: [])
    }
}
