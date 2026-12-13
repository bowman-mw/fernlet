import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Rae's phone and iPad in a household and Mike: the two of hers type, switch, sync and refresh in an order a seed decides, and
/// one thing is asked of every order: her devices and Mike end with one food, the last one she typed while it was in, and what
/// she typed last is never lost without a question.
@MainActor
@Suite struct HouseholdFoodOwnDevicesOrderTests {
    @Test(arguments: 1 ... 40) func whateverTheOrder(_ seed: UInt64) async throws {
        var random = SeededNumbers(seed: seed)
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("0"))
        await pantry.refresh()
        pantry.sync("rae", to: "pad")
        await pantry.refresh()
        var last = "0"
        for step in 1 ... 40 {
            let label = random.next(2) == 0 ? "rae" : "pad"
            await pantry.advance(Double(1 + random.next(900)))
            switch random.next(7) {
            case 0, 1:
                last = "\(step)"
                await pantry.save(label, id) { $0.name = last }
            case 2: pantry.sync(label, to: label == "rae" ? "pad" : "rae")
            case 3: await pantry.refresh([label], rounds: 1)
            case 4:
                // Carried out, and the app goes away before anything is sent.
                pantry.desk(label).refreshFinished()
                await pantry.desk(label).settled()
            case 5: await pantry.open(label)
            default: pantry.desk(label).cameToFront()
            }
        }
        for _ in 0 ..< 3 { await pantry.refresh() }
        #expect(pantry.names() == [last], "seed \(seed)")
        for label in ["rae", "pad"] {
            #expect(pantry.shownName(label, id) == last, "seed \(seed), \(label)")
            #expect(pantry.desk(label).ledger.waiting.isEmpty && pantry.desk(label).ledger.carried.isEmpty, "seed \(seed), \(label)")
        }
        // And they stay so: nobody writes again and again.
        let row = pantry.row(id)?.rowDigest
        await pantry.advance(2 * 86_400)
        await pantry.refresh()
        #expect(pantry.row(id)?.rowDigest == row && pantry.desk("rae").questions.isEmpty && pantry.desk("pad").questions.isEmpty, "seed \(seed)")
    }

    /// The same with the switch: the last thing she did with it stands, on every device.
    @Test(arguments: 1 ... 40) func whateverTheOrderWithTheSwitch(_ seed: UInt64) async throws {
        var random = SeededNumbers(seed: seed &+ 1_000)
        let pantry = try await SimPantry.make()
        let id = await pantry.make("rae", PantryFixtures.scanned("0"))
        await pantry.refresh()
        pantry.sync("rae", to: "pad")
        await pantry.refresh()
        var isIn = true
        for step in 1 ... 30 {
            let label = random.next(2) == 0 ? "rae" : "pad"
            await pantry.advance(Double(1 + random.next(900)))
            switch random.next(6) {
            case 0: await pantry.save(label, id) { $0.name = "\(step)" }
            case 1, 2:
                // The switch only moves to where it is not.
                let wanted = !pantry.desk(label).isShared(id)
                await pantry.put(label, id, isIn: wanted)
                isIn = wanted
            case 3: await pantry.refresh([label], rounds: 1)
            case 4: pantry.desk(label).cameToFront()
            default: await pantry.open(label)
            }
        }
        for _ in 0 ..< 3 { await pantry.refresh() }
        #expect(pantry.names().count == (isIn ? 1 : 0), "seed \(seed)")
        for label in ["rae", "pad"] { #expect(pantry.desk(label).isShared(id) == isIn, "seed \(seed), \(label)") }
    }
}

/// The same numbers for the same seed (SplitMix64).
struct SeededNumbers {
    private var state: UInt64

    init(seed: UInt64) { state = seed &* 7_919 }

    mutating func next(_ count: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((mixed ^ (mixed >> 31)) % UInt64(count))
    }
}
