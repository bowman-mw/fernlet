import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A household with each device's table (step 3b) over the room of simulated phones that 3a's rules are tested in. "rae/pad" is a
/// further device of "rae" and shares her drawer. Nothing passes from phone to phone but by ``meet(_:_:)``, and nothing from
/// device to device of one person but by ``sync(_:)``.
@MainActor
final class SimTable {
    let room: HouseholdTodayRoom
    private(set) var desks: [String: HouseholdTableDesk] = [:]
    private(set) var drawers: [String: HouseholdDrawerDevice] = [:]
    /// What each desk told the radio and the screen, counted.
    private(set) var wrote: [String: Int] = [:], changed: [String: Int] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)
    private var clouds: [String: HouseholdDrawerFakeCloud] = [:]
    private var offsets: [String: TimeInterval] = [:]

    static let hiddenName = "Hidden name"
    static let hour: TimeInterval = 3_600
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return calendar
    }()

    private init(seed: UInt64) { room = HouseholdTodayRoom(seed: seed) }

    static func make(_ labels: [String] = ["mike", "rae", "sam"], seed: UInt64 = 1) async throws -> SimTable {
        let house = SimTable(seed: seed)
        try await house.room.found(labels)
        for label in labels {
            let person = String(label.prefix { $0 != "/" }), cloud = house.clouds[person] ?? HouseholdDrawerFakeCloud()
            house.clouds[person] = cloud
            house.drawers[label] = try HouseholdDrawerDevice(cloud)
            await house.open(label)
        }
        for label in labels { await house.sync(label) }
        return house
    }

    /// Opens a device's desk, or opens it again from what it wrote down.
    func open(_ label: String, withDrawer: Bool = true) async {
        desks[label]?.stop()
        let desk = HouseholdTableDesk(today: await room.desk(label), session: await room.phone(label).session,
                                      drawer: withDrawer ? drawers[label]?.session : nil,
                                      now: { [weak self] in self?.time(label) ?? .distantPast }, calendar: { Self.calendar })
        desk.hiddenName = Self.hiddenName
        desk.onWrote = { [weak self] in self?.wrote[label, default: 0] += 1 }
        desk.onChanged = { [weak self] in self?.changed[label, default: 0] += 1 }
        desks[label] = desk
        await desk.settled()
    }

    /// Fernlet was shut and opened on a device.
    func restart(_ label: String) async throws {
        await room.restart(label)
        try drawers[label]?.restart()
        await open(label)
    }

    /// Gives a device another drawer; ``open(_:withDrawer:)`` then reads it.
    func setDrawer(_ label: String, _ device: HouseholdDrawerDevice) { drawers[label] = device }

    func desk(_ label: String) -> HouseholdTableDesk {
        guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
        return desk
    }

    func table(_ label: String) -> HouseholdTable { desk(label).table }
    func time(_ label: String) -> Date { now + (offsets[label] ?? 0) }

    func advance(_ seconds: TimeInterval) async {
        now += seconds
        await room.advance(seconds)
        await look()
    }

    func setClock(_ label: String, _ seconds: TimeInterval) async {
        offsets[label] = seconds
        await room.house.setClockOffset(label, seconds: seconds)
        await look()
    }

    /// Every desk reads again.
    func look() async {
        for label in desks.keys.sorted() {
            desk(label).householdChanged()
            await desk(label).settled()
        }
    }

    /// Two phones catch up.
    func meet(_ one: String, _ other: String) async {
        _ = await room.swap(one, other)
        await look()
    }

    /// Everybody catches up with everybody, until nothing new is to be had.
    func meetAll() async {
        let labels = desks.keys.sorted()
        for _ in 0 ..< 2 {
            for (index, one) in labels.enumerated() { for other in labels.dropFirst(index + 1) { _ = await room.swap(one, other) } }
        }
        await look()
    }

    /// A device's drawer is read and sent, and its desk hears of it.
    func sync(_ labels: String...) async {
        for label in labels {
            _ = await drawers[label]?.session.refresh(now: time(label))
            desk(label).refreshFinished()
            await desk(label).settled()
        }
    }

    /// `label` cooks something and puts it on the table.
    @discardableResult
    func cook(_ label: String, _ name: String = "Turkey chili", meal: UUID = UUID(), ago: TimeInterval = 0, yield: Int? = 4) async throws -> HouseholdDishKey {
        let put = await desk(label).putOn(mealID: meal, content: DishFixtures.content(name), cookedAt: time(label) - ago, yield: yield, now: time(label))
        guard case .on(let key) = put else { throw Refused(put: put) }
        return key
    }

    struct Refused: Error { let put: HouseholdTablePut }

    /// Adds a meal from a dish, as the app does, and answers its id.
    @discardableResult
    func have(_ label: String, _ dish: HouseholdDishKey, servings: Double = 1, wasAsked: Bool = true, meal: UUID = UUID()) async -> UUID {
        desk(label).had(dish, meal: HouseholdTableMeal(id: meal, dayKey: "2027-01-15", servings: servings), wasAsked: wasAsked)
        await desk(label).settled()
        return meal
    }

    func say(_ label: String, _ answer: HouseholdTableAnswer, _ dishes: HouseholdDishKey...) async {
        desk(label).answer(dishes, as: answer)
        await desk(label).settled()
    }

    func keys(_ dishes: [HouseholdTableDish]) -> [HouseholdDishKey] { dishes.map(\.key) }
    func onTable(_ label: String) -> [String] { table(label).dishes.map(\.name) }
    func asked(_ label: String) -> [String] { table(label).toAsk.map(\.name) }
    func cleared(_ label: String) -> [String] { table(label).cleared.map(\.name) }
    func said(_ label: String, _ dish: HouseholdDishKey) -> HouseholdTableSaid? { table(label).dish(dish)?.said }

    /// Puts a row on a phone's board as a changed app could have written it, through the door a catch-up uses.
    func plant(_ bytes: [Data], on label: String, from partner: String) async {
        let view = await room.phone(label).session.replica.roster.view
        await room.desk(label).plant(bytes, from: await room.key(partner), roster: view, now: time(label))
        desk(label).householdChanged()
        await desk(label).settled()
    }
}

extension HouseholdTodayDesk {
    func plant(_ rows: [Data], from partner: Data, roster: HouseholdRosterView, now: Date) {
        _ = board.take(rows, from: partner, roster: roster, now: now)
    }
}

/// What the tests cook. Everything has an id of its own that never changes, so that the bytes can be frozen.
enum DishFixtures {
    static let date = Date(timeIntervalSince1970: 1_799_000_000)
    static let cookedAt = Date(timeIntervalSince1970: 1_800_000_000.75)
    static let cook = HouseholdMemberID(unchecked: HouseholdUnitBytes.run(0xa0, 16))
    static let device = HouseholdUnitBytes.run(0x01, 32)

    static func id(_ number: UInt8) -> UUID {
        UUID(uuid: (0xd1, 0x5e, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, number))
    }

    static let turkey = FoodItem(id: id(2), name: "Ground turkey", servingSize: 100, servingUnit: "g", macros: Macros(protein: 20, carbs: 0, fat: 8),
                                 micronutrients: Micronutrients(), category: "meat", source: .manual, lastVerified: date, tags: ["web-query:cheap turkey"])

    static func content(_ name: String = "Turkey chili", notes: String = "Too salty for mum") -> HouseholdRecipeContent {
        let recipe = RecipeDefinition(id: id(1), name: name, servings: 4,
                                      ingredients: [RecipeIngredient(id: id(3), foodItemId: turkey.id, quantity: 450, unit: "g")], notes: notes,
                                      source: "manual", createdAt: date, updatedAt: date, steps: [RecipeStep(id: id(4), text: "Simmer.")])
        return HouseholdRecipeContent(recipe: recipe, foods: [turkey])
    }

    /// A recipe inside another, with notes in both.
    static func nested() -> HouseholdRecipeContent {
        var out = content()
        let sauce = RecipeDefinition(id: id(5), name: "Sauce", servings: 2, ingredients: [RecipeIngredient(id: id(6), foodItemId: turkey.id, quantity: 100, unit: "g")],
                                     notes: "Gran's secret", source: "manual", createdAt: date, updatedAt: date)
        out.blocks = [sauce]
        if let standIn = RecipeFood.make(for: sauce, foodItems: [turkey]) { out.foods.append(standIn) }
        out.recipe.ingredients.append(RecipeIngredient(id: id(7), foodItemId: sauce.id, quantity: 1, unit: "serving"))
        return out
    }

    static let item = HouseholdItemID(dishOf: cook, meal: id(9))

    static func body(_ content: HouseholdRecipeContent = content(), yield: Int? = 4) throws -> Data {
        try HouseholdDishBody(content, item: item, cookedAt: cookedAt, yield: yield).encoded()
    }

    /// A body's object with something changed, as a changed app or a later Fernlet writes it.
    static func changed(_ change: (inout [String: JSONValue]) -> Void) throws -> Data {
        var object = try JSONDecoder().decode([String: JSONValue].self, from: try body())
        change(&object)
        return try HouseholdRecipeCoding.encoder().encode(object)
    }
}
