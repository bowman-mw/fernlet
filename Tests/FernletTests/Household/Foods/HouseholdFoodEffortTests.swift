import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What many foods cost (household step 2e, the review of 2026-12-13): with a thousand waiting to go in, a listing looks at
/// each once, not at each for each. Counted, not timed.
@MainActor
@Suite struct HouseholdFoodEffortTests {
    /// Rae's phone, offline, with `count` scanned products of hers, none of them shared.
    private func shelf(_ count: Int) async throws -> (pantry: SimPantry, ids: [UUID]) {
        let pantry = try await SimPantry.make(["mike", "rae"], pad: false)
        // R2: bounded by the count the test asks for.
        let foods = (0 ..< count).map { PantryFixtures.scanned("Food \($0)", barcode: String(format: "%013d", $0 * 7 + 100_000)) }
        pantry.book("rae").ownFoods = foods
        pantry.desk("rae").cameToFront()
        return (pantry, foods.map(\.id))
    }

    /// How much `work` looked at.
    private func cost(_ desk: HouseholdFoodDesk, _ work: () -> Void) -> (readers: Int, acts: Int) {
        let before = (desk.effort.readers, desk.effort.actsLookedAt)
        work()
        return (desk.effort.readers - before.0, desk.effort.actsLookedAt - before.1)
    }

    @Test func aListingLooksAtEachWaitingFoodOnce() async throws {
        let count = 1_000, (pantry, ids) = try await shelf(count), desk = pantry.desk("rae")
        #expect(cost(desk) { desk.share(ids) }.readers <= 2, "put in at once")
        #expect(desk.ledger.waiting.count == count)
        for (name, work) in [("listing", { _ = desk.listing(names: [:]) }), ("index", { _ = desk.index }), ("before a save", { _ = desk.foodsBeforeAnySave() }),
                             ("shared ids", { _ = desk.sharedFoodIDs })] as [(String, () -> Void)] {
            let spent = cost(desk, work)
            #expect(spent.readers == 1 && spent.acts <= count, "\(name): \(spent)")
        }
        #expect(desk.listing(names: [:]).entries.filter(\.isShared).count == count)
    }

    /// One put in twice in a list is put in once, and each food's own acts are noted.
    @Test func eachFoodOfAListIsPutInOnce() async throws {
        let (pantry, ids) = try await shelf(3), desk = pantry.desk("rae")
        desk.share(ids + ids)
        #expect(desk.ledger.waiting.count == 3 && desk.ledger.waiting.values.allSatisfy { $0.text?.between.isEmpty == true })
        await desk.settled()
        await pantry.refresh()
        #expect(pantry.names() == ["Food 0", "Food 1", "Food 2"])
    }
}
