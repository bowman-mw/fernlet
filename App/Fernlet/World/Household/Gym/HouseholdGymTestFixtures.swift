// HouseholdGymTestFixtures.swift
// Fernlet
//
// The places, the lists and the household behind the home gym's DEBUG test scenes (`HouseholdGymTestScenes`): the approved drawings'
// samples. Maple Street's list has 9 things and 7 weights; the person's own Home setup 5 and 4. DEBUG only.

#if DEBUG
import FernletDomainModel
import FernletHousehold
import Foundation

/// The drawings' places and lists.
enum HouseholdGymFixtures {
    /// The person's unit, as the drawing's: pounds in English, kilograms in Spanish.
    static var unit: LoadUnit { WorkoutLoadContextBuilder.defaultUnit(for: .current) }

    /// Home setup with a list of its own: 5 things and 4 weights.
    static let home: WorkoutLocation = {
        var place = WorkoutLocation(name: "Home setup", ownedEquipment: [.dumbbells, .kettlebells, .resistanceBands, .yogaMat, .pullUpBar])
        place.weights = WorkoutWeightInventory(unit: unit)
        place.weights.setDumbbells(unit == .lb ? [10, 15, 25] : [5, 7.5, 12])
        place.weights.setKettlebells(unit == .lb ? [35] : [16])
        return place
    }()

    static let fullGym = WorkoutLocation(name: "Full gym", ownedEquipment: Set(GymEquipment.allCases))

    /// A place with nothing ticked.
    static let garage = WorkoutLocation(name: "Garage", ownedEquipment: [])

    static func weight(_ value: Double, _ unit: LoadUnit = unit) -> HouseholdGymWeight? { HouseholdGymWeight(value, unit: unit) }

    /// Maple Street's list.
    static let list: HouseholdGymList = {
        var list = HouseholdGymList()
        let gear: [GymEquipment] = [.exerciseBike, .dumbbells, .kettlebells, .weightBench, .resistanceBands, .medicineBall, .abWheel, .yogaMat, .foamRoller]
        list.gear = Set(gear.map(\.rawValue))
        list.dumbbells = Set((unit == .lb ? [5, 10, 15, 25] : [2, 5, 7.5, 12]).compactMap { weight($0) })
        list.kettlebells = Set((unit == .lb ? [20, 35, 53] : [8, 16, 24]).compactMap { weight($0) })
        return list
    }()

    /// The list with two kettlebells, a pair of dumbbells and plates in the other unit, and a bar.
    static let twoUnits: HouseholdGymList = {
        let other: LoadUnit = unit == .lb ? .kg : .lb
        var mixed = list
        mixed.gear.formUnion([GymEquipment.barbell.rawValue, GymEquipment.weightPlates.rawValue])
        mixed.bar = weight(unit == .lb ? 45 : 20)
        if let plate = weight(unit == .lb ? 25 : 10) { mixed.plates[plate] = 2 }
        if let plate = weight(10, other) { mixed.plates[plate] = 2 }
        mixed.dumbbells.formUnion([weight(8, other)].compactMap { $0 })
        mixed.kettlebells.formUnion([weight(16, other), weight(28, other)].compactMap { $0 })
        return mixed
    }()

    /// The heaviest kettlebell of the list: what is new in `h7`.
    static var kettlebell: [HouseholdGymThing] { list.kettlebells.max().map { [.kettlebell($0)] } ?? [] }

    /// The board in a household, with `list` and the place that uses it.
    static func board(_ list: HouseholdGymList = list, place: UUID? = nil, hasOwn: Bool = true) -> HouseholdGymBoard {
        var board = HouseholdGymBoard()
        board.isOn = true
        board.household = "Maple Street"
        board.list = list
        board.place = place
        board.placeHasOwnList = hasOwn
        return board
    }

    /// The note after leaving.
    static func left(isCopy: Bool = false) -> HouseholdGymBoard {
        var board = HouseholdGymBoard()
        board.left = HouseholdGymLeftNote(household: "Maple Street", place: home.id, things: isCopy ? 9 : 5, isCopy: isCopy, leftByChoice: !isCopy)
        return board
    }
}
#endif
