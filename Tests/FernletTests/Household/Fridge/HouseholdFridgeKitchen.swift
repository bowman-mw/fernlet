import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// The fridge (household step 4d) in the room of simulated phones the table is tested in (`SimTable`). The clock starts at
/// 08:00 on 15 January 2027, UTC, and so does every device's calendar: midnight is 16 hours away.
@MainActor
extension SimTable {
    static let day: TimeInterval = 24 * hour

    func fridge(_ label: String) -> HouseholdFridge { desk(label).fridge }
    func tubs(_ label: String) -> [String] { fridge(label).tubs.map(\.name) }
    func tub(_ label: String, _ key: HouseholdDishKey) -> HouseholdTub? { fridge(label).tub(key) }
    func member(_ label: String) async -> HouseholdMemberID { await room.phone(label).member }

    /// Seconds from now to the next midnight, by the devices' calendar.
    var toMidnight: TimeInterval {
        let start = Self.calendar.startOfDay(for: now)
        return start.addingTimeInterval(Self.day).timeIntervalSince(now)
    }

    func putAway(_ label: String, _ key: HouseholdDishKey) async -> HouseholdFridgePut {
        let put = await desk(label).putAway(key)
        await desk(label).settled()
        return put
    }

    /// Leftovers on a meal `label` logged `ago` seconds back, by default one with no recipe page.
    func leftovers(_ label: String, meal: UUID, _ name: String = "Lunch", ago: TimeInterval = 0, mine: Bool = false,
                   fromMeal: Bool = true) async -> HouseholdFridgePut {
        let put = await desk(label).leftovers(mealID: meal, content: DishFixtures.content(name, notes: ""), cookedAt: time(label) - ago,
                                              fromMeal: fromMeal, mine: mine, now: time(label))
        await desk(label).settled()
        return put
    }

    /// The rows on a phone's board, of one kind.
    func rows(_ label: String, _ kind: HouseholdTodayKind) async -> [HouseholdTodayRow] {
        await room.desk(label).board.shown(kind, blocked: [], now: time(label))
    }

    /// The Mine tubs in a device's drawer, whatever its reading shows.
    func mineRows(_ label: String) async -> [HouseholdDrawerRow] {
        await drawers[label]?.session.visible(.mineTub) ?? []
    }
}
