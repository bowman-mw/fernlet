import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// A household with each device's grocery desk, over the core's simulated house: Mike, and Rae with a phone and an iPad that
/// share her drawer.
@MainActor
final class SimLarder {
    let house = SimHouse()
    let drawerCloud = HouseholdDrawerFakeCloud()
    private(set) var desks: [String: HouseholdGroceryDesk] = [:]
    private(set) var drawers: [String: HouseholdDrawerDevice] = [:]
    private(set) var filings: [String: HouseholdGroceryMemoryFiling] = [:]
    private(set) var now = Date(timeIntervalSince1970: 1_800_000_000)

    static func make(pad: Bool = false, padSync: Bool = true) async throws -> SimLarder {
        let larder = SimLarder()
        try await larder.house.foundHousehold(["mike", "rae"])
        if pad { try await larder.house.join("pad", host: "rae", as: await larder.house.phone("rae").member) }
        await larder.house.refreshAll(rounds: 3)
        larder.drawers["mike"] = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud())
        larder.drawers["rae"] = try HouseholdDrawerDevice(larder.drawerCloud)
        if pad { larder.drawers["pad"] = try HouseholdDrawerDevice(larder.drawerCloud, isOn: padSync) }
        for label in larder.drawers.keys.sorted() { await larder.open(label) }
        return larder
    }

    /// Opens (or opens again, as after a restart) one device's desk.
    func open(_ label: String) async {
        let session = await house.phone(label).session, filing = filings[label] ?? HouseholdGroceryMemoryFiling()
        filings[label] = filing
        desks[label]?.stop()
        let desk = HouseholdGroceryDesk(session: session, household: await session.replica.household, filing: filing, drawer: drawers[label]?.session,
                                        now: { [weak self] in self?.now ?? .distantPast })
        desk.hiddenName = Self.hiddenName
        desks[label] = desk
        await desk.settled()
    }

    func desk(_ label: String) -> HouseholdGroceryDesk {
        guard let desk = desks[label] else { preconditionFailure("no desk \(label)") }
        return desk
    }

    func advance(_ seconds: TimeInterval) async {
        now += seconds
        await house.advance(seconds)
    }

    /// Each device reads, works and sends, in this order, `rounds` times.
    func refresh(_ labels: [String]? = nil, rounds: Int = 2) async {
        for _ in 0 ..< rounds {
            for label in labels ?? desks.keys.sorted() {
                await house.refresh([label])
                _ = await drawers[label]?.session.refresh(now: now)
                desk(label).refreshFinished()
                await desk(label).settled()
                _ = await house.phone(label).session.send(now: now)
            }
        }
    }

    /// What the app says for a name it doesn't show.
    static let hiddenName = "Hidden name"

    /// Puts a recipe in the household, or writes it anew, as its author's device does: a real row with its name in it.
    func share(_ label: String, _ item: HouseholdItemID, _ name: String? = nil) async throws {
        let name = name ?? (item == LarderFixtures.soup ? "Lentil soup" : "Turkey chili")
        let onions = KitchenFixtures.food("Onions")
        var body = HouseholdRecipeBody()
        try body.take(HouseholdRecipeContent(recipe: KitchenFixtures.recipe(name, [onions]), foods: [onions]), at: now)
        try await house.put(label, .recipe, item, String(decoding: try body.encoded(), as: UTF8.self))
    }

    /// What a device shows: "Onions 3 (Turkey chili, Lentil soup)", a tick for what is in the basket.
    func list(_ label: String, _ list: HouseholdGroceryList = .everyones) -> [String] {
        (desk(label).shelf.open(list) + desk(label).shelf.basket(list)).map { line in
            var text = (line.isTicked ? "x " : "") + line.name
            switch line.amount {
            case .none: break
            case .measure(let quantity, let unit, _): text += " \(quantity.formatted(.number.locale(Locale(identifier: "en_US")))) \(unit)"
            case .text(let words): text += " \(words)"
            }
            return line.dinnerNames.isEmpty ? text : text + " (\(line.dinnerNames.joined(separator: ", ")))"
        }
    }

    func line(_ label: String, _ name: String, _ list: HouseholdGroceryList = .everyones) throws -> HouseholdGroceryLine {
        let shelf = desk(label).shelf
        return try #require((shelf.open(list) + shelf.basket(list)).first { $0.name == name })
    }

    /// Does something on a device and waits for it.
    func on(_ label: String, _ act: (HouseholdGroceryDesk) -> Void) async {
        act(desk(label))
        await desk(label).settled()
    }

    /// Every joint grocery row a device holds, its bytes as text.
    func jointText(_ label: String) async -> String {
        await house.phone(label).session.replica.rows.values.filter { $0.header.kind.known == .grocery }
            .map { String(decoding: $0.bytes, as: UTF8.self) }.joined(separator: "\n")
    }

    /// Writes a joint row no honest build of this one would.
    func plant(_ label: String, item: HouseholdItemID = .random(), body: Data, format: UInt16 = HouseholdFormat.body,
               minReader: UInt16 = HouseholdFormat.reader) async throws {
        let at = now
        try await house.phone(label).session.edit { replica in
            let header = HouseholdRowHeader(format: format, minReader: minReader, household: replica.household, kind: HouseholdRowKind(.grocery),
                                            item: item, stamp: replica.clock.tick(now: at))
            let row = HouseholdLastingRow.joint(try HouseholdJointRow(header: header, body: body))
            replica.store(row, name: replica.namer.name(for: row))
            replica.pendingOwn.insert(replica.namer.name(for: row))
        }
    }
}

/// Dinners the tests add.
enum LarderFixtures {
    static let chili = HouseholdItemID(uuid: UUID(uuidString: "11111111-1111-4111-8111-111111111111")!)
    static let soup = HouseholdItemID(uuid: UUID(uuidString: "22222222-2222-4222-8222-222222222222")!)

    static func dinner(_ recipe: HouseholdItemID, _ name: String, isShared: Bool = true, cookFor: Int? = 4, _ things: [(String, Double, String)])
        -> [HouseholdGroceryNew] {
        let dinner = HouseholdGroceryNew.Dinner(recipeBookID: recipe.uuid, recipeItem: recipe, name: name, cookFor: cookFor, isShared: isShared)
        return things.map { HouseholdGroceryNew(name: $0.0, amount: .measure($0.1, unit: $0.2), dinner: dinner) }
    }

    static func chili(isShared: Bool = true) -> [HouseholdGroceryNew] {
        dinner(chili, "Turkey chili", isShared: isShared, [("Onions, raw", 2, "each"), ("Ground turkey", 1, "lb"), ("Olive oil, extra virgin", 2, "tbsp")])
    }

    static func soup(isShared: Bool = true) -> [HouseholdGroceryNew] {
        dinner(soup, "Lentil soup", isShared: isShared, [("Onions, raw", 1, "each"), ("Carrots", 3, "each")])
    }
}
