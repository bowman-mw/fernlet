import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 2, "A shelf's records": whoever carries the records learns opaque names and one of
/// nine sizes, and nothing else.
@Suite struct HouseholdCarrierSeesNothingTests {
    @Test func overABusyHouseholdTheCarrierHoldsOnlyOpaqueNamesAndFixedSizes() async throws {
        let house = SimHouse()
        let outcome = try await runBusyDay(house) { await $0.refresh(eightPhones, rounds: 3) }
        #expect(outcome == busyDayOutcome)
        // More of everything: a photo, a large recipe, a second phone, a leave with its key change
        // and kept rows, a taking out, a removal of a departed member's recipe.
        var plaintexts = busyDayPlaintexts
        let photo = Data((0 ..< 150_000).map { UInt8(truncatingIfNeeded: ($0 &* 7) ^ ($0 >> 8)) })
        let long = String(repeating: "a very long recipe step. ", count: 2_000)
        try await house.put("f", .recipe, .random(), "recipe flan with a photo", photo: photo)
        try await house.put("g", .recipe, .random(), long)
        try await house.put("c", .member, .random(), "member name Rae")
        try await house.putJoint("a", .pet, .random(), "pet Biscuit")
        try await house.putJoint("a", .houseItem, .random(), "house item sofa")
        plaintexts += ["recipe flan with a photo", "a very long recipe step.", "member name Rae", "pet Biscuit", "house item sofa"]
        let b = await house.phone("b")
        try await house.join("b2", host: "b", as: b.member)
        await house.refresh(eightPhones + ["b2"], rounds: 3)
        try await house.leave("c")
        var active = ["a", "b", "b2", "d", "e", "f", "g", "h"]
        await house.refresh(active, rounds: 3)
        await house.cloud.deleteShelf(await house.phone("c").member.bytes)
        await house.refresh(active, rounds: 3)
        try await house.phone("a").session.takeOut(await house.phone("h").member, now: await house.now)
        active.removeAll { $0 == "h" }
        await house.refresh(active + ["h"], rounds: 3)
        if let departed = await house.phone("a").replica.visibleRows(of: .recipe).first(where: { $0.authorHasLeft }) {
            let at = await house.now
            try await house.phone("d").session.edit { try $0.removeDeparted(rowNamed: departed.name, now: at) }
        }
        try await house.put("b2", .recipe, .random(), "recipe from the second phone")
        plaintexts.append("recipe from the second phone")
        await house.refresh(active, rounds: 3)
        await expectSame(house, active)

        let everything = await house.cloud.everythingEverSaved()
        #expect(everything.count > 120, "the scenario was not busy: \(everything.count) saves")
        let allowedSizes = Set((0 ... 8).map { 1024 << $0 })
        #expect(allowedSizes.max() == 256 * 1024)
        let hex = Set("0123456789abcdef")
        var sizes = Set<Int>()
        var badNames = 0
        var badSizes: [Int] = []
        var leaks: [String] = []
        let needles = plaintexts.map { ($0, Data($0.utf8)) } + [("photo bytes", Data(photo.prefix(64)))]
        var photos = 0
        for record in everything {
            if record.name.count != 64 || !record.name.allSatisfy({ hex.contains($0) }) { badNames += 1 }
            for blob in [record.payload, record.photo].compactMap({ $0 }) {
                sizes.insert(blob.count)
                if !allowedSizes.contains(blob.count) { badSizes.append(blob.count) }
                for (label, needle) in needles where blob.range(of: needle) != nil { leaks.append(label) }
            }
            if record.photo != nil { photos += 1 }
        }
        #expect(badNames == 0, "\(badNames) record names are not 64 lower-case hex characters")
        #expect(badSizes.isEmpty, "payload sizes outside 1, 2, 4 … 256 KB: \(Set(badSizes).sorted())")
        #expect(leaks.isEmpty, "plain text on the carrier: \(Set(leaks).sorted())")
        #expect(photos > 0, "no photo ever went up")
        // The scenario did exercise more than one size, the largest included.
        #expect(sizes.contains(1024) && sizes.contains(256 * 1024) && sizes.count >= 3, "sizes seen: \(sizes.sorted())")
        // One name key for good: a row keeps its name when it is saved again under a new key.
        #expect(Set(everything.map(\.name)).count < everything.count)
    }

    @Test func aTickAndARecipeAreNotToldApartBySize() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["a", "b"])
        let tick = HouseholdItemID.random()
        let recipe = HouseholdItemID.random()
        let a = await house.phone("a")
        try await house.putJoint("a", .grocery, tick, "x")
        try await house.put("a", .recipe, recipe, String(repeating: "r", count: 400))
        await house.refresh(["a", "b"], rounds: 2)
        let tickRecord = try #require(await house.cloud.record(named: await house.name(.grocery, tick, asSeenBy: "a"), on: a.member.bytes))
        let recipeRecord = try #require(await house.cloud.record(named: await house.name(.recipe, recipe, by: a.member, asSeenBy: "a"), on: a.member.bytes))
        #expect(tickRecord.payload.count == 1024)
        #expect(recipeRecord.payload.count == 1024)
    }
}
