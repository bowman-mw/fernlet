import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 2, "Merge rules": clearing a list clears exactly what the clearing phone saw, and a
/// pet's walk line is a day and true or false and nothing finer.
@Suite struct HouseholdListTests {
    /// Eight people and a grocery list of three lines everyone has seen.
    private func houseWithAList() async throws -> (SimHouse, [HouseholdItemID]) {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        var items: [HouseholdItemID] = []
        for (index, text) in ["eggs", "milk", "flour"].enumerated() {
            let item = HouseholdItemID.random()
            items.append(item)
            try await house.putJoint(eightPhones[index], .grocery, item, text)
        }
        await house.refresh(eightPhones, rounds: 3)
        await house.advance(60)
        return (house, items)
    }

    @Test func clearingClearsOnlyWhatTheClearingPhoneSaw() async throws {
        let (house, items) = try await houseWithAList()
        // At the same moment: b changes the milk, c adds butter, and a, having seen neither, clears
        // the three lines it shows.
        try await house.putJoint("b", .grocery, items[1], "milk, two bottles")
        let butter = HouseholdItemID.random()
        try await house.putJoint("c", .grocery, butter, "butter")
        let cleared = try await house.clear("a", .grocery, items + [butter, .random()])
        #expect(cleared == 3, "a cleared something it did not show")
        #expect(await house.texts("a", .grocery).isEmpty)

        await house.refresh(eightPhones.reversed(), rounds: 3)
        await expectSame(house, eightPhones)
        for label in eightPhones {
            #expect(await house.texts(label, .grocery) == ["butter", "milk, two bottles"], "\(label)")
        }
        // A cleared line written again later is there again.
        await house.advance(60)
        try await house.putJoint("g", .grocery, items[0], "eggs, again")
        await house.refresh(eightPhones, rounds: 3)
        #expect(await house.texts("a", .grocery) == ["butter", "eggs, again", "milk, two bottles"])
        await expectSame(house, eightPhones)
    }

    @Test func twoPhonesClearingAtOnceIsTheSameAsOne() async throws {
        let (house, items) = try await houseWithAList()
        try await house.clear("a", .grocery, items)
        try await house.clear("f", .grocery, items)
        // They wrote the very same rows: no author, no clock, the stamp of the row each saw.
        for item in items {
            let name = await house.name(.grocery, item, asSeenBy: "a")
            let fromA = try #require(await house.phone("a").replica.rows[name])
            let fromF = try #require(await house.phone("f").replica.rows[name])
            #expect(fromA.bytes == fromF.bytes)
            #expect(fromA.header.state == .cleared)
        }
        // A line h adds while they clear stays, whichever clearing arrives first or last.
        let rice = HouseholdItemID.random()
        try await house.putJoint("h", .grocery, rice, "rice")
        await house.refresh(["f", "h", "a", "b", "c", "d", "e", "g"], rounds: 3)
        await expectSame(house, eightPhones)
        for label in eightPhones {
            #expect(await house.texts(label, .grocery) == ["rice"], "\(label)")
        }
    }

    @Test func clearingALineSomeoneElseRemovedOrNeverHadDoesNothing() async throws {
        let (house, items) = try await houseWithAList()
        try await house.removeJoint("d", .grocery, items[2])
        await house.refresh(eightPhones, rounds: 2)
        #expect(try await house.clear("e", .grocery, [items[2], .random()]) == 0)
        #expect(await house.texts("e", .grocery) == ["eggs", "milk"])
        await #expect(throws: HouseholdEditError.notAllowed) { try await house.clear("e", .walkLine, [items[0]]) }
    }

    // MARK: - The walk line

    @Test func onOneDayTrueWinsOverFalseInEitherOrderAndALaterDayWins() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let pet = HouseholdItemID.random()
        let other = HouseholdItemID.random()
        let day = UInt32((await house.now).timeIntervalSince1970 / 86_400)

        // True first, then false from phones that have and have not seen it.
        try await house.setDayFlag("a", pet, day: day, flag: true)
        try await house.setDayFlag("b", pet, day: day, flag: false)
        // False first, then true.
        try await house.setDayFlag("c", other, day: day, flag: false)
        await house.refresh(eightPhones, rounds: 2)
        try await house.setDayFlag("d", other, day: day, flag: true)
        try await house.setDayFlag("e", pet, day: day, flag: false)
        await house.refresh(eightPhones.reversed(), rounds: 3)
        await expectSame(house, eightPhones)
        for label in eightPhones {
            let replica = await house.phone(label).replica
            #expect(replica.dayFlag(.walkLine, item: pet, day: day), "\(label): false beat true")
            #expect(replica.dayFlag(.walkLine, item: other, day: day), "\(label): true lost to an earlier false")
            #expect(!replica.dayFlag(.walkLine, item: pet, day: day + 1))
            #expect(!replica.dayFlag(.walkLine, item: pet, day: day - 1))
        }

        // Tomorrow: the first row of the day, false, wins over yesterday's true.
        await house.advance(days: 1)
        try await house.setDayFlag("g", pet, day: day + 1, flag: false)
        // Someone whose phone still thinks it is yesterday says true for yesterday: too late to matter.
        try await house.setDayFlag("h", pet, day: day, flag: true)
        await house.refresh(eightPhones, rounds: 3)
        await expectSame(house, eightPhones)
        for label in eightPhones {
            let replica = await house.phone(label).replica
            #expect(!replica.dayFlag(.walkLine, item: pet, day: day + 1), "\(label)")
            #expect(!replica.dayFlag(.walkLine, item: pet, day: day), "\(label): yesterday's line is still up")
        }
        try await house.setDayFlag("b", pet, day: day + 1, flag: true)
        await house.refresh(eightPhones, rounds: 3)
        #expect(await house.phone("h").replica.dayFlag(.walkLine, item: pet, day: day + 1))
    }

    @Test func aWalkLineCarriesNoClockReadingAndNoWriter() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let pet = HouseholdItemID.random()
        let day = UInt32((await house.now).timeIntervalSince1970 / 86_400)
        // Two people say the same thing at different times of day, without having seen each other.
        await house.advance(3_333)
        try await house.setDayFlag("b", pet, day: day, flag: true)
        await house.advance(7_777)
        try await house.setDayFlag("f", pet, day: day, flag: true)
        let name = await house.name(.walkLine, pet, asSeenBy: "a")
        let fromB = try #require(await house.phone("b").replica.rows[name])
        let fromF = try #require(await house.phone("f").replica.rows[name])
        #expect(fromB.bytes == fromF.bytes, "the row says who or when")
        #expect(fromB.author == nil)
        let stamp = fromB.header.stamp
        #expect(stamp == .dayFlag(day: day, flag: true))
        #expect(stamp.milliseconds % 86_400_000 == 0)
        #expect(stamp.milliseconds / 86_400_000 == UInt64(day))
        #expect(stamp.counter == 1 && stamp.tieBreak == 0)
        #expect(fromB.body.isEmpty)
        // Writing it does not move the writer's clock, and reading it does not move a reader's.
        let clockBefore = await house.phone("a").replica.clock.latest
        await house.refresh(eightPhones, rounds: 2)
        #expect(await house.phone("a").replica.clock.latest == clockBefore)
        #expect(await house.phone("a").replica.dayFlag(.walkLine, item: pet, day: day))
    }

    @Test func everyPhoneThatSeesTheWalkRepeatsItOnItsOwnShelf() async throws {
        // Plan section 10: every phone writes the day's pet row whether or not anyone walked, the
        // value changes inside it, and every phone that sees true repeats it on its own shelf.
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let pet = HouseholdItemID.random()
        let day = UInt32((await house.now).timeIntervalSince1970 / 86_400)
        for label in eightPhones {
            try await house.setDayFlag(label, pet, day: day, flag: false)
        }
        await house.refresh(eightPhones, rounds: 2)
        let name = await house.name(.walkLine, pet, asSeenBy: "a")
        for label in eightPhones {
            #expect(await house.cloud.recordNames(on: await house.phone(label).member.bytes).contains(name))
        }
        try await house.setDayFlag("e", pet, day: day, flag: true)
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            let owner = await house.phone(label).member
            let bytes = try #require(await house.openRecord(named: name, on: owner, reader: "a"), "\(label)'s shelf has no walk line")
            let row = try HouseholdLastingRow.decode(bytes)
            #expect(row.header.stamp == .dayFlag(day: day, flag: true), "\(label)'s shelf still says nobody walked")
        }
        // The next day's row, false, replaces it on every shelf the same way.
        await house.advance(days: 1)
        for label in eightPhones {
            try await house.setDayFlag(label, pet, day: day + 1, flag: false)
        }
        await house.refresh(eightPhones, rounds: 2)
        for label in eightPhones {
            let owner = await house.phone(label).member
            let bytes = try #require(await house.openRecord(named: name, on: owner, reader: "a"))
            #expect(try HouseholdLastingRow.decode(bytes).header.stamp == .dayFlag(day: day + 1, flag: false))
        }
    }

    @Test func plantDrinksAreASetWithOneEntryADrinkAndNoName() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        for label in ["a", "c", "e", "g", "a"] {
            try await house.putJoint(label, .plantDrink, .random(), "")
        }
        await house.refresh(eightPhones, rounds: 3)
        for label in eightPhones {
            let drinks = await house.phone(label).replica.visibleRows(of: .plantDrink)
            #expect(drinks.count == 5)
            #expect(drinks.allSatisfy { $0.row.author == nil })
        }
    }
}
