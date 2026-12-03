import Foundation
import Testing
@testable import FernletHousehold

/// The eight phones of a full household.
let eightPhones = ["a", "b", "c", "d", "e", "f", "g", "h"]

/// A small seeded generator (SplitMix64), so a shuffled order is the same on every run.
struct HouseholdSimSeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// Expects the named phones to show the same rows and to believe the same people are in.
func expectSame(_ house: SimHouse, _ labels: [String], _ note: String = "",
                sourceLocation: SourceLocation = #_sourceLocation) async {
    guard let first = labels.first else { return }
    let want = await house.shown(first)
    let people = await house.members(first)
    for label in labels.dropFirst() {
        let got = await house.shown(label)
        // Compared outside the macro so that a failure prints one line, not two dictionaries.
        let sameRows = got == want
        let onlyThere = Set(got.keys).subtracting(want.keys).count
        let onlyHere = Set(want.keys).subtracting(got.keys).count
        #expect(sameRows, "\(label) shows \(got.count) rows (\(onlyThere) of its own), \(first) shows \(want.count) (\(onlyHere) of its own) \(note)",
                sourceLocation: sourceLocation)
        let samePeople = await house.members(label) == people
        #expect(samePeople, "\(label) and \(first) disagree on who is in \(note)", sourceLocation: sourceLocation)
    }
}

/// A fresh item id for each label a scenario uses.
struct ItemBook {
    private(set) var items: [String: HouseholdItemID] = [:]

    mutating func callAsFunction(_ label: String) -> HouseholdItemID {
        if let item = items[label] { return item }
        let item = HouseholdItemID.random()
        items[label] = item
        return item
    }
}

/// The edits the order and delivery scenarios share: a busy day in a household of eight, in two
/// waves with a refresh between, one second apart so that the hybrid clock gives one winner
/// whatever order the phones refresh in. Returns what phone "a" shows at the end, by a readable key.
///
/// `refresh` is called with the house whenever the scenario wants every phone to catch up.
func runBusyDay(_ house: SimHouse, refresh: (SimHouse) async -> Void) async throws -> [String: String] {
    var item = ItemBook()
    let day: UInt32 = 20_833
    try await house.foundHousehold(eightPhones)

    // Wave one: everyone writes without having seen anyone else's edit.
    try await house.put("b", .recipe, item("soup"), "recipe soup")
    await house.advance(1)
    try await house.put("c", .recipe, item("stew"), "recipe stew")
    await house.advance(1)
    try await house.put("d", .recipe, item("pie"), "recipe pie")
    await house.advance(1)
    try await house.put("e", .recipe, item("cake"), "recipe cake")
    await house.advance(1)
    try await house.put("e", .product, item("oats"), "product oats")
    await house.advance(1)
    try await house.putJoint("a", .grocery, item("leeks"), "grocery leeks")
    await house.advance(1)
    try await house.putJoint("f", .grocery, item("leeks"), "grocery leeks x2")
    await house.advance(1)
    try await house.putJoint("g", .grocery, item("milk"), "grocery milk")
    await house.advance(1)
    try await house.removeJoint("h", .grocery, item("milk"))
    await house.advance(1)
    try await house.putJoint("b", .grocery, item("eggs"), "grocery eggs")
    await house.advance(1)
    try await house.putJoint("c", .grocery, item("rice"), "grocery rice")
    await house.advance(1)
    try await house.putJoint("a", .householdName, item("name"), "The Burrow")
    await house.advance(1)
    try await house.putJoint("h", .householdName, item("name"), "Burrow Two")
    await house.advance(1)
    try await house.putJoint("d", .plantDrink, item("drink1"), "")
    try await house.putJoint("e", .plantDrink, item("drink2"), "")
    try await house.putJoint("f", .plantDrink, item("drink3"), "")
    try await house.setDayFlag("a", item("biscuit"), day: day, flag: false)
    try await house.setDayFlag("e", item("biscuit"), day: day, flag: true)
    try await house.setDayFlag("g", item("biscuit"), day: day, flag: false)
    await house.advance(1)
    await refresh(house)

    // Wave two: edits of what was seen.
    try await house.put("d", .recipe, item("pie"), "recipe pie, second go")
    await house.advance(1)
    try await house.remove("e", .recipe, item("cake"))
    await house.advance(1)
    try await house.clear("c", .grocery, [item("eggs")])
    try await house.clear("g", .grocery, [item("eggs")])
    await house.advance(1)
    try await house.putJoint("h", .grocery, item("rice"), "grocery rice, brown")
    await house.advance(1)
    await refresh(house)

    await expectSame(house, eightPhones)
    var out: [String: String] = [:]
    let members = ["b": await house.phone("b").member, "c": await house.phone("c").member,
                   "d": await house.phone("d").member, "e": await house.phone("e").member]
    out["soup"] = await house.text("a", .recipe, item("soup"), by: members["b"]) ?? "(none)"
    out["stew"] = await house.text("a", .recipe, item("stew"), by: members["c"]) ?? "(none)"
    out["pie"] = await house.text("a", .recipe, item("pie"), by: members["d"]) ?? "(none)"
    out["cake"] = await house.text("a", .recipe, item("cake"), by: members["e"]) ?? "(none)"
    out["oats"] = await house.text("a", .product, item("oats"), by: members["e"]) ?? "(none)"
    for label in ["leeks", "milk", "eggs", "rice"] {
        out[label] = await house.text("a", .grocery, item(label)) ?? "(none)"
    }
    out["name"] = await house.text("a", .householdName, item("name")) ?? "(none)"
    out["drinks"] = String(await house.texts("a", .plantDrink).count)
    out["walk"] = await house.phone("a").replica.dayFlag(.walkLine, item: item("biscuit"), day: day) ? "yes" : "no"
    return out
}

/// What ``runBusyDay(_:refresh:)`` must end with, whatever happened in between.
let busyDayOutcome: [String: String] = [
    "soup": "recipe soup", "stew": "recipe stew", "pie": "recipe pie, second go", "cake": "(none)",
    "oats": "product oats", "leeks": "grocery leeks x2", "milk": "(none)", "eggs": "(none)",
    "rice": "grocery rice, brown", "name": "Burrow Two", "drinks": "3", "walk": "yes",
]

/// The plain strings ``runBusyDay(_:refresh:)`` writes, for "the carrier sees nothing" checks.
let busyDayPlaintexts = ["recipe soup", "recipe stew", "recipe pie", "recipe cake", "product oats",
                         "grocery leeks", "grocery milk", "grocery eggs", "grocery rice", "The Burrow", "Burrow Two"]

extension HouseholdStatus {
    var isLeft: Bool { if case .left = self { true } else { false } }
    var isTakenOut: Bool { if case .takenOut = self { true } else { false } }
    var isSuspended: Bool { if case .suspended = self { true } else { false } }
    var isAskingToLeave: Bool { if case .askingToLeave = self { true } else { false } }
}

/// A stamp at a date, for rows built by hand.
func handStamp(_ date: Date, plus seconds: Double = 0, tieBreak: UInt64 = 7) -> HouseholdStamp {
    HouseholdStamp(milliseconds: UInt64(max(0, (date.timeIntervalSince1970 + seconds) * 1000)), counter: 0, tieBreak: tieBreak)
}

/// What every phone shows and who every phone believes is in, to compare before and after.
struct HouseSnapshot: Equatable {
    var shown: [String: [String: Data]] = [:]
    var rosters: [String: HouseholdRosterView] = [:]

    init(_ house: SimHouse, _ labels: [String]) async {
        for label in labels {
            shown[label] = await house.shown(label)
            rosters[label] = await house.phone(label).replica.roster.view
        }
    }

    /// The phones whose rows or roster differ from `other`.
    func differences(from other: HouseSnapshot) -> [String] {
        var out: [String] = []
        for label in shown.keys.sorted() {
            if shown[label] != other.shown[label] { out.append("\(label): rows") }
            if rosters[label] != other.rosters[label] { out.append("\(label): roster") }
        }
        return out
    }
}
