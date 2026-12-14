import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The home gym's things, rows and lists without a household (step 3d): what is frozen, what is let in, and how a list sits on a
/// place and in the editor.
@Suite struct HouseholdUnitGymTests {
    static func lb(_ value: Double) -> HouseholdGymWeight { weight(value, .lb) }
    static func kg(_ value: Double) -> HouseholdGymWeight { weight(value, .kg) }
    private static func weight(_ value: Double, _ unit: LoadUnit) -> HouseholdGymWeight {
        guard let weight = HouseholdGymWeight(value, unit: unit) else { preconditionFailure("no weight \(value)") }
        return weight
    }

    static func list(_ gear: [GymEquipment] = [], dumbbells: [HouseholdGymWeight] = [], kettlebells: [HouseholdGymWeight] = [],
                     bar: HouseholdGymWeight? = nil, plates: [HouseholdGymWeight: Int] = [:]) -> HouseholdGymList {
        var list = HouseholdGymList()
        list.gear = Set(gear.map(\.rawValue))
        list.dumbbells = Set(dumbbells)
        list.kettlebells = Set(kettlebells)
        list.bar = bar
        list.plates = plates
        return list
    }

    private static func body(_ json: String, for thing: HouseholdGymThing) -> HouseholdGymBody? {
        HouseholdGymBody(decoding: Data(json.utf8), item: thing.item)
    }

    // MARK: - Frozen

    /// Worked out outside the code (python: SHA-256 over the label behind a 64-bit length, then `0x05` and the token each behind
    /// a 32-bit one). A changed id would split every household's list in two.
    @Test func theIdOfAThingIsFrozen() {
        let golden: [(HouseholdGymThing, String, String)] = [
            (.gear("weightBench"), "gear:weightBench", "2c91a67d00efc6ad6d6eec4c16ee9658"),
            (.gear("dumbbells"), "gear:dumbbells", "032c3c2298e05a6c3d66715656da1bb4"),
            (.dumbbells(Self.lb(25)), "dumbbells:lb:2500", "4426a122ca9ecb90afae72dfd165e4f8"),
            (.dumbbells(Self.kg(12.5)), "dumbbells:kg:1250", "1c778d4c5a42e0d3354a67292ed0aabc"),
            (.kettlebell(Self.kg(16)), "kettlebell:kg:1600", "e2afbb90244925a1889f2afe4aa2872c"),
            (.kettlebell(Self.lb(53)), "kettlebell:lb:5300", "28310e6ba502144cc4216343fb53c76d"),
            (.bar, "bar", "4bfe476c429c2f2ada532a76c7750dff"),
            (.plates(Self.lb(45)), "plates:lb:4500", "bb8e481cdb22a4f3ff360c41ede779b2"),
            (.plates(Self.kg(1.25)), "plates:kg:125", "a276c20ab254ae116f4333ae0facb640")
        ]
        for (thing, token, item) in golden {
            #expect(thing.token == token)
            #expect(thing.item.hex == item, "\(token)")
            #expect(HouseholdGymThing(token: token) == thing)
        }
    }

    @Test func theBytesOfABodyAreFrozen() throws {
        let golden: [(HouseholdGymBody, String)] = [
            (HouseholdGymBody(.gear("weightBench"), .there), #"{"thing":"gear:weightBench"}"#),
            (HouseholdGymBody(.kettlebell(Self.kg(16)), .there), #"{"thing":"kettlebell:kg:1600"}"#),
            (HouseholdGymBody(.bar, .bar(Self.lb(45))), #"{"hundredths":4500,"thing":"bar","unit":"lb"}"#),
            (HouseholdGymBody(.plates(Self.lb(2.5)), .pairs(2)), #"{"pairs":2,"thing":"plates:lb:250"}"#)
        ]
        for (body, json) in golden {
            #expect(String(decoding: try #require(body.encoded()), as: UTF8.self) == json)
            #expect(Self.body(json, for: body.thing) == body)
        }
    }

    /// Every piece of equipment there is makes a token that is read back as itself, each its own.
    @Test func everyPieceOfEquipmentHasItsOwnToken() {
        let things = GymEquipment.allCases.map { HouseholdGymThing.gear($0.rawValue) }
        #expect(things.allSatisfy { HouseholdGymThing(token: $0.token) == $0 })
        #expect(Set(things.map(\.item)).count == GymEquipment.allCases.count)
        #expect(things.sorted() == things, "listed as the equipment page has them")
    }

    // MARK: - What is let in

    /// A row is anybody's choice: what isn't written as this build writes it, is about another thing, or no gym has, is none.
    @Test func whatIsOutOfBoundsOrNotItsOwnRowIsNoThing() {
        for token in ["", "bar:", "bar:lb:4500", "gear:", "gear:weight bench", "gear:a:b", "gear:" + String(repeating: "x", count: 80), "dumbbells:lb",
                      "dumbbells:lb:0", "dumbbells:lb:-5", "dumbbells:lb:025", "dumbbells:lb:100001", "dumbbells:st:100", "dumbbells:lb:9999999999999999999999",
                      "plates:lb:2.5", "sofa:1"] {
            #expect(HouseholdGymThing(token: token) == nil, "\(token)")
        }
        #expect(Self.body(#"{"thing":"gear:weightBench"}"#, for: .gear("yogaMat")) == nil, "another thing's row")
        for json in [#"{"thing":"bar"}"#, #"{"thing":"bar","unit":"lb","hundredths":0}"#, #"{"thing":"bar","unit":"lb","hundredths":100001}"#,
                     #"{"thing":"bar","unit":"stone","hundredths":4500}"#, #"{"thing":"bar","unit":"lb","hundredths":45.5}"#, "[]", "{}", "bar"] {
            #expect(Self.body(json, for: .bar) == nil, "\(json)")
        }
        for pairs in ["0", "-1", "25", "1.5", "\"2\""] {
            #expect(Self.body(#"{"thing":"plates:lb:250","pairs":\#(pairs)}"#, for: .plates(Self.lb(2.5))) == nil, "\(pairs) pairs")
        }
        let long = #"{"thing":"bar","unit":"lb","hundredths":4500,"note":""# + String(repeating: "x", count: 5_000) + #""}"#
        #expect(Self.body(long, for: .bar) == nil)
        #expect(HouseholdGymWeight(1_000.1, unit: .lb) == nil && HouseholdGymWeight(.nan, unit: .lb) == nil && HouseholdGymWeight(0.001, unit: .kg) == nil)
    }

    @Test func aKeyOfALaterFernletStaysInABodyThatIsEdited() throws {
        var body = try #require(Self.body(#"{"colour":"red","hundredths":4500,"thing":"bar","unit":"lb"}"#, for: .bar))
        body.entry = .bar(Self.kg(20))
        #expect(String(decoding: try #require(body.encoded()), as: UTF8.self) == #"{"colour":"red","hundredths":2000,"thing":"bar","unit":"kg"}"#)
    }

    /// The bounds of a place's own list, taken in one order on every device: what this build knows first, the lightest first.
    @Test func aListIsReadWithinWhatAPlaceHolds() {
        var list = Self.list([.weightBench], dumbbells: (1 ... 60).map { Self.lb(Double($0)) }, kettlebells: (1 ... 30).map { Self.kg(Double($0)) },
                             bar: Self.lb(45), plates: [Self.lb(5): 20, Self.lb(10): 20, Self.lb(25): 2])
        list.gear.formUnion((0 ..< 400).map { "aaa\($0)" })
        let read = list.bounded()
        #expect(read.dumbbells == Set((1 ... 40).map { Self.lb(Double($0)) }))
        #expect(read.kettlebells == Set((1 ... 24).map { Self.kg(Double($0)) }))
        #expect(read.plates == [Self.lb(5): 20, Self.lb(10): 4])
        #expect(read.gear.count == HouseholdGymList.maxGear && read.equipment == [.weightBench])
        #expect(read.thingCount == 1 && read.bounded() == read)
        // Plates somebody put on while somebody else took the bar off: the ordinary bar, as a place's own list has it.
        #expect(Self.list(plates: [Self.kg(5): 1]).bounded().bar == Self.kg(20))
        #expect(Self.list(plates: [Self.lb(5): 1]).bounded().bar == Self.lb(45))
        #expect(Self.list([.yogaMat]).bounded().bar == nil)
    }

    // MARK: - Two lists

    @Test func changesNameWhatDiffersAndNothingElse() {
        let before = Self.list([.weightBench, .yogaMat], dumbbells: [Self.lb(10)], bar: Self.lb(45), plates: [Self.lb(5): 1, Self.lb(10): 2])
        let after = Self.list([.yogaMat, .pullUpBar], dumbbells: [Self.lb(10), Self.lb(15)], bar: Self.lb(35), plates: [Self.lb(5): 2, Self.lb(10): 2])
        let changes = HouseholdGymList.changes(from: before, to: after)
        #expect(changes.added == [.gear("pullUpBar"), .dumbbells(Self.lb(15))])
        #expect(changes.removed == [.gear("weightBench")])
        #expect(changes.changed == [.bar, .plates(Self.lb(5))])
        #expect(HouseholdGymList.changes(from: after, to: after).isEmpty)
        #expect(after.putIn(since: before) == [.gear("pullUpBar"), .dumbbells(Self.lb(15)), .bar, .plates(Self.lb(5))])
        #expect(before.putIn(since: after) == [.gear("weightBench"), .bar], "fewer plates are nothing new")
    }

    @Test func whatAPlaceHasThatTheListLacksCanBePutIn() {
        let own = Self.list([.pullUpBar, .yogaMat], dumbbells: [Self.lb(5)], bar: Self.lb(35), plates: [Self.lb(5): 3])
        let shared = Self.list([.yogaMat], bar: Self.lb(45), plates: [Self.lb(5): 1])
        let missing = own.missing(from: shared)
        #expect(missing == Self.list([.pullUpBar], dumbbells: [Self.lb(5)]))
        #expect(shared.adding(own) == Self.list([.pullUpBar, .yogaMat], dumbbells: [Self.lb(5)], bar: Self.lb(45), plates: [Self.lb(5): 1]))
        #expect(shared.adding(missing) == shared.adding(own))
    }

    @Test func whatWasSeenFollowsWhatWent() {
        let seen = Self.list([.weightBench, .yogaMat], plates: [Self.lb(5): 3])
        let left = seen.keeping(Self.list([.yogaMat, .sled], plates: [Self.lb(5): 1]))
        #expect(left == Self.list([.yogaMat], plates: [Self.lb(5): 1]))
        // Back on: new again.
        #expect(Self.list([.weightBench, .yogaMat], plates: [Self.lb(5): 2]).putIn(since: left) == [.gear("weightBench"), .plates(Self.lb(5))])
    }

    // MARK: - On a place

    private static func place() -> WorkoutLocation {
        var place = WorkoutLocation(name: "Garage", ownedEquipment: [.dumbbells, .pullUpBar])
        place.unknownEquipmentTokens = ["hoverBoard"]
        place.weights = WorkoutWeightInventory(unit: .lb)
        place.weights.setDumbbells([5, 12.5])
        place.weights.setPairs(2, of: 10)
        return place
    }

    @Test func aPlaceGivesItsEquipmentAndWeightsAndNothingThisBuildDoesNotKnow() {
        let list = HouseholdGymList(Self.place())
        #expect(list == Self.list([.dumbbells, .pullUpBar], dumbbells: [Self.lb(5), Self.lb(12.5)], bar: Self.lb(45), plates: [Self.lb(10): 2]))
        #expect(list.thingCount == 2 && list.weightCount == 4)
    }

    @Test func aListOnAPlaceKeepsThePlacesIdAndName() {
        var list = Self.list([.weightBench, .barbell], dumbbells: [Self.lb(20)], bar: Self.lb(45), plates: [Self.lb(25): 2])
        list.gear.insert("gravityRing")
        let place = Self.place(), used = list.applied(to: place, unit: .kg)
        #expect(used.id == place.id && used.name == "Garage")
        #expect(used.ownedEquipment == [.weightBench, .barbell] && used.unknownEquipmentTokens == ["gravityRing"])
        #expect(used.weights.unit == .lb && used.weights.dumbbells == [20] && used.weights.barWeight == 45 && used.weights.platePairs == [25, 25])
        // And back: nothing is lost on the way, but what this build doesn't know.
        list.gear.remove("gravityRing")
        #expect(HouseholdGymList(used) == list)
        #expect(HouseholdGymList().applied(to: place, unit: .kg).weights.isEmpty)
    }

    /// One inventory is in one unit: the one all weights share, else the bar's, else the person's.
    @Test func aListInBothUnitsBecomesOneInventory() {
        let mixed = Self.list([.kettlebells], dumbbells: [Self.lb(20)], kettlebells: [Self.kg(16)])
        #expect(mixed.applied(to: Self.place(), unit: .lb).weights.kettlebells == [35.27])
        #expect(mixed.applied(to: Self.place(), unit: .lb).weights.unit == .lb)
        #expect(mixed.applied(to: Self.place(), unit: .kg).weights.dumbbells == [9.07])
        var barred = mixed
        barred.bar = Self.kg(20)
        #expect(barred.applied(to: Self.place(), unit: .lb).weights.unit == .kg)
        // Two plates that come to one weight are added up.
        let plates = Self.list(bar: Self.lb(45), plates: [Self.kg(10): 1, Self.lb(22.05): 2])
        #expect(plates.applied(to: Self.place(), unit: .lb).weights.platePairs == [22.05, 22.05, 22.05])
    }

    // MARK: - The draft

    @Test func aDraftKeepsTheOtherUnitBesideTheEditorsAndWritesNothingByItself() {
        let list = Self.list([.kettlebells], dumbbells: [Self.lb(20)], kettlebells: [Self.kg(16), Self.lb(53)], bar: Self.lb(45), plates: [Self.kg(5): 2])
        var draft = HouseholdGymDraft(list, unit: .kg)
        #expect(draft.weights.unit == .lb && draft.weights.kettlebells == [53])
        #expect(draft.otherWeights == [.kettlebell(Self.kg(16)), .plates(Self.kg(5))])
        #expect(draft.list == list && !draft.hasChanges)
        draft.removeOther(.kettlebell(Self.kg(16)))
        draft.toggle(.weightBench)
        draft.weights.addKettlebell(35)
        #expect(draft.changes.added == [.gear("weightBench"), .kettlebell(Self.lb(35))] && draft.changes.removed == [.kettlebell(Self.kg(16))])
        draft.toggle(.weightBench)
        #expect(draft.equipment == [.kettlebells])
    }

    @Test func anEmptyListsDraftIsInThePersonsUnit() {
        #expect(HouseholdGymDraft(HouseholdGymList(), unit: .kg).weights.unit == .kg)
    }

    /// Somebody takes the bench off and puts a mat on while this person, who ticked a bar and took off the 10s, has the list open.
    @Test func somebodyElsesChangeComesIntoAnOpenDraftAndTheOwnStay() {
        let opened = Self.list([.weightBench, .dumbbells], dumbbells: [Self.lb(10), Self.lb(20)])
        var draft = HouseholdGymDraft(opened, unit: .lb)
        draft.toggle(.pullUpBar)
        draft.weights.removeDumbbell(10)
        let now = Self.list([.dumbbells, .yogaMat], dumbbells: [Self.lb(10), Self.lb(20), Self.lb(30)])
        let shown = draft.rebase(onto: now)
        #expect(shown.removed == [.gear("weightBench")] && shown.added == [.gear("yogaMat"), .dumbbells(Self.lb(30))])
        #expect(draft.equipment == [.dumbbells, .yogaMat, .pullUpBar] && draft.weights.dumbbells == [20, 30])
        // What is saved is this person's alone.
        #expect(draft.changes.added == [.gear("pullUpBar")] && draft.changes.removed == [.dumbbells(Self.lb(10))])
        // Their save comes back: nothing just changed.
        let saved = draft.list
        #expect(draft.rebase(onto: saved).isEmpty && !draft.hasChanges)
    }

    @Test func aThingBothChangedStaysAsThisPersonHasIt() {
        let opened = Self.list(bar: Self.lb(45), plates: [Self.lb(5): 1])
        var draft = HouseholdGymDraft(opened, unit: .lb)
        draft.weights.setPairs(3, of: 5)
        draft.rebase(onto: Self.list(bar: Self.lb(35), plates: [Self.lb(5): 2]))
        #expect(draft.weights.pairs(of: 5) == 3 && draft.weights.barWeight == 35)
        // Both took the same thing off: nothing is left to save of it.
        var both = HouseholdGymDraft(Self.list([.sled]), unit: .lb)
        both.toggle(.sled)
        #expect(both.rebase(onto: HouseholdGymList()).isEmpty && !both.hasChanges)
    }

    /// More plates or dumbbells than the editor holds: what it had no room for is nobody's change, and saving leaves it alone.
    @Test func whatTheEditorHasNoRoomForIsNotAChange() {
        let full = Self.list(bar: Self.lb(45), plates: [Self.lb(45): 6, Self.lb(25): 6, Self.lb(10): 6, Self.lb(5): 6, Self.lb(2.5): 4])
        var draft = HouseholdGymDraft(full, unit: .lb)
        #expect(draft.weights.platePairs.count == WorkoutWeightInventory.maxPlatePairs && !draft.hasChanges)
        draft.toggle(.sled)
        #expect(draft.changes.added == [.gear("sled")] && draft.changes.removed.isEmpty && draft.changes.changed.isEmpty)
        // The small ones come in while the list is open, and push the heaviest out of the editor.
        let opened = Self.list(dumbbells: (1 ... 40).map { Self.lb(Double($0) * 5) }, bar: Self.lb(45), plates: [Self.lb(45): 6, Self.lb(25): 6, Self.lb(10): 6])
        var mine = HouseholdGymDraft(opened, unit: .lb)
        mine.weights.setPairs(4, of: 5)
        var now = opened
        now.plates[Self.lb(2.5)] = 4
        now.dumbbells.insert(Self.lb(2))
        mine.rebase(onto: now)
        #expect(mine.changes.added == [.plates(Self.lb(5))] && mine.changes.removed.isEmpty && mine.changes.changed.isEmpty)
        mine.rebase(onto: now)
        #expect(mine.changes.added == [.plates(Self.lb(5))] && mine.changes.removed.isEmpty && mine.changes.changed.isEmpty, "the same once more")
    }

    @Test func aNewerFernletsEquipmentSurvivesAnEdit() {
        var list = Self.list([.sled])
        list.gear.insert("gravityRing")
        var draft = HouseholdGymDraft(list, unit: .lb)
        draft.toggle(.sled)
        #expect(draft.changes.removed == [.gear("sled")] && draft.list.gear == ["gravityRing"])
        #expect(list.thingCount == 1 && HouseholdGymList().putIn(since: list).isEmpty && list.putIn(since: Self.list([.sled])).isEmpty)
    }
}
