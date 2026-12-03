import Foundation
import Testing
@testable import FernletHousehold

/// Plan section 2: "A person away for months therefore revives nothing", and "a wrong clock neither
/// wins nor is lost".
@Suite struct HouseholdAbsenceAndClockTests {
    // MARK: - A year away

    @Test func aPhoneAwayForAYearConvergesAndRevivesNothing() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        var item = ItemBook()
        let h = await house.phone("h")
        try await house.put("h", .recipe, item("h-recipe"), "h's old recipe")
        try await house.putJoint("h", .grocery, item("h-removed"), "a line h wrote, removed later")
        try await house.putJoint("h", .basic, item("h-basic"), "a basic h wrote, kept")
        try await house.put("b", .recipe, item("b-recipe"), "b's bread")
        await house.refresh(eightPhones, rounds: 3)

        // h puts the phone in a drawer. The others carry on for a year.
        var active = ["a", "b", "c", "d", "e", "f", "g"]
        func month(_ rounds: Int = 2) async {
            await house.advance(days: 30)
            await house.refresh(active, rounds: rounds)
        }
        try await house.removeJoint("b", .grocery, item("h-removed"))
        try await house.putJoint("e", .grocery, item("came-and-went"), "added and removed while h was away")
        try await house.put("b", .recipe, item("b-new"), "b's buns")
        await month()

        try await house.removeJoint("f", .grocery, item("came-and-went"))
        let d = await house.phone("d")
        try await house.put("d", .recipe, item("d-recipe"), "d's dumplings")
        await house.refresh(["d"])
        try await house.leave("d")
        active.removeAll { $0 == "d" }
        await month()

        try await house.put("f", .recipe, item("f-recipe"), "f's flan")
        try await house.putJoint("g", .householdName, item("name"), "The Drawer House")
        await month()

        let e = await house.phone("e")
        try await house.phone("a").session.takeOut(e.member, now: await house.now)
        await house.refresh(["a", "b", "e"])
        active.removeAll { $0 == "e" }
        await month()

        try await house.join("i", host: "a")
        active.append("i")
        await month()

        try await house.put("i", .recipe, item("i-recipe"), "i's icing")
        try await house.remove("b", .recipe, item("b-recipe"))
        await month()

        try await house.join("d2", host: "b", as: d.member)
        active.append("d2")
        await month()

        for step in 0 ..< 5 {
            try await house.putJoint(active[step % active.count], .grocery, item("month-\(step)"), "month \(step)")
            if step > 0 { try await house.removeJoint(active[(step + 2) % active.count], .grocery, item("month-\(step - 1)")) }
            await month()
        }
        await house.advance(days: 5)
        await house.refresh(active, rounds: 2)

        // All that time the others kept what h had put in, and h stayed on the list.
        #expect(await house.text("a", .recipe, item("h-recipe"), by: h.member) == "h's old recipe")
        #expect(await house.text("i", .basic, item("h-basic")) == "a basic h wrote, kept")
        #expect(await house.phone("a").replica.roster.view.isCurrent(h.member))
        #expect(await house.text("a", .grocery, item("h-removed")) == nil)

        // A year on, h opens Fernlet.
        let everyone = active + ["h"]
        await house.refresh(["h"] + active, rounds: 2)
        await house.refresh(everyone, rounds: 3)
        await expectSame(house, everyone)
        #expect(await h.replica.status == .active)
        #expect(await h.replica.waitingCount == 0, "h still has records it cannot open")
        #expect(await house.members("h").count == 8)
        for label in everyone {
            #expect(await house.text(label, .grocery, item("h-removed")) == nil, "\(label) shows a removed line again")
            #expect(await house.text(label, .grocery, item("came-and-went")) == nil)
            #expect(await house.text(label, .recipe, item("b-recipe"), by: await house.phone("b").member) == nil)
            #expect(await house.texts(label, .grocery) == ["month 4"])
            #expect(await house.texts(label, .recipe) == ["b's buns", "d's dumplings", "f's flan", "h's old recipe", "i's icing"])
            #expect(await house.texts(label, .householdName) == ["The Drawer House"])
        }

        // And it stays that way once the old removals have had every chance to be dropped.
        for _ in 0 ..< 4 {
            await house.advance(days: 30)
            await house.refresh(everyone, rounds: 2)
        }
        await expectSame(house, everyone)
        for label in everyone {
            let lines = await house.texts(label, .grocery)
            #expect(lines == ["month 4"], "\(label) shows \(lines)")
        }
        try await house.put("h", .recipe, item("h-new"), "h is back")
        await house.refresh(everyone, rounds: 3)
        #expect(await house.texts("i", .recipe).contains("h is back"))
    }

    // A phone that merely HOLDS a line (it read it before it went away) and comes back after the
    // removal has been dropped everywhere must not show it or put it on a shelf again.
    @Test(arguments: [false, true])
    func aRemovedLineTheAbsentPhoneOnlyHeldIsNotRevived(cleared: Bool) async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        // Not a line h happens to keep a copy of on its own shelf: that copy would hold the removal.
        let line = await house.item(.grocery, notKeptBy: await house.phone("h").member, asSeenBy: "a")
        try await house.putJoint("a", .grocery, line, "a line a wrote and h only read")
        await house.refresh(eightPhones, rounds: 3)
        #expect(await house.text("h", .grocery, line) == "a line a wrote and h only read")

        let others = ["a", "b", "c", "d", "e", "f", "g"]
        await house.advance(days: 1)
        if cleared {
            try await house.clear("b", .grocery, [line])
        } else {
            try await house.removeJoint("b", .grocery, line)
        }
        for _ in 0 ..< 12 {
            await house.advance(days: 30)
            await house.refresh(others, rounds: 2)
        }
        #expect(await house.text("a", .grocery, line) == nil)

        await house.refresh(eightPhones, rounds: 3)
        var showing: [String] = []
        for label in eightPhones {
            if await house.text(label, .grocery, line) != nil { showing.append(label) }
        }
        // Three more weeks, long enough for a row "on no shelf" to be kept by anyone.
        for _ in 0 ..< 3 {
            await house.advance(days: 7)
            await house.refresh(eightPhones, rounds: 2)
        }
        var showingLater: [String] = []
        for label in eightPhones {
            if await house.text(label, .grocery, line) != nil { showingLater.append(label) }
        }
        #expect(showing.isEmpty, "shown again, on the day h came back, by \(showing)")
        #expect(showingLater.isEmpty, "shown again, three weeks later, by \(showingLater)")
    }

    @Test func aClearedLineOnTheAbsentPhonesOwnShelfIsNotRevived() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let line = HouseholdItemID.random()
        try await house.putJoint("h", .grocery, line, "a line h wrote, cleared while h was away")
        await house.refresh(eightPhones, rounds: 3)
        var active = ["a", "b", "c", "d", "e", "f", "g"]
        await house.advance(days: 1)
        try await house.clear("c", .grocery, [line])
        for _ in 0 ..< 4 {
            await house.advance(days: 30)
            await house.refresh(active, rounds: 2)
        }
        // Someone leaves and a new person joins, who reads every shelf from the start.
        try await house.leave("g")
        active.removeAll { $0 == "g" }
        await house.refresh(active, rounds: 2)
        try await house.join("i", host: "a", handingOver: .rosterOnly)
        active.append("i")
        await house.refresh(active, rounds: 3)
        let shownToNewcomer = await house.text("i", .grocery, line)
        await house.advance(days: 200)
        await house.refresh(active + ["h"], rounds: 4)
        var showing: [String] = []
        for label in active + ["h"] {
            if await house.text(label, .grocery, line) != nil { showing.append(label) }
        }
        do {
            #expect(shownToNewcomer == nil, "a newcomer sees a line that was cleared months ago")
            #expect(showing.isEmpty, "shown again by \(showing)")
        }
    }

    // MARK: - Wrong clocks

    /// b's clock is `behind` seconds slow. Someone with a right clock edits a line and a minute
    /// later, having seen that edit, b edits it too. Returns what each phone shows for the line.
    private func slowPhoneEditsLast(behind: TimeInterval) async throws -> (SimHouse, [String: String], line: HouseholdItemID) {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        await house.setClockOffset("b", seconds: -behind)
        let line = HouseholdItemID.random()
        await house.advance(600)
        try await house.putJoint("a", .grocery, line, "first, by a right clock")
        await house.refresh(eightPhones, rounds: 2)
        await house.advance(60)
        try await house.putJoint("b", .grocery, line, "second, by a slow clock")
        await house.refresh(eightPhones, rounds: 3)
        var shown: [String: String] = [:]
        for label in eightPhones { shown[label] = await house.text(label, .grocery, line) ?? "(none)" }
        return (house, shown, line)
    }

    @Test func aPhoneWhoseClockIsHoursBehindStillWinsWithALaterEdit() async throws {
        let (house, shown, line) = try await slowPhoneEditsLast(behind: 6 * 3_600)
        #expect(shown.values.allSatisfy { $0 == "second, by a slow clock" }, "\(shown)")
        await expectSame(house, eightPhones)
        // Its stamps follow the stamps it has applied, not its own wall clock, and never run ahead.
        let stamp = await house.phone("b").replica.clock.latest
        #expect(stamp.date > (await house.now).addingTimeInterval(-3_600))
        #expect(stamp.date <= (await house.now).addingTimeInterval(1))
        // And someone with a right clock can still follow it.
        await house.advance(60)
        try await house.putJoint("g", .grocery, line, "third")
        await house.refresh(eightPhones, rounds: 3)
        #expect(await house.text("b", .grocery, line) == "third")
        #expect(await house.text("a", .grocery, line) == "third")
    }

    // The plan (section 2): "a row stamped more than 24 hours ahead is held and not applied until its
    // time comes, so a wrong clock neither wins nor is lost." A phone cannot tell "everyone else is a
    // day ahead" from "my own clock is days behind", so a phone whose clock is days slow holds what
    // right clocks wrote, and its own edit, stamped days ago, does not win. Nothing is lost: once
    // its clock is right again it takes everything and shows what the others show. (Reported to the
    // plan as a gap: the plan's "a slow clock still wins with a later edit" holds up to a day.)
    @Test func aPhoneWhoseClockIsDaysBehindNeitherWinsNorLosesAnything() async throws {
        let (house, shown, line) = try await slowPhoneEditsLast(behind: 3 * 86_400)
        let others = eightPhones.filter { $0 != "b" }
        #expect(others.allSatisfy { shown[$0] == "first, by a right clock" }, "\(shown)")
        #expect(shown["b"] == "second, by a slow clock")
        #expect(await house.phone("b").replica.waitingCount > 0)
        await house.setClockOffset("b", seconds: 0)
        await house.refresh(eightPhones, rounds: 3)
        #expect(await house.phone("b").replica.waitingCount == 0)
        #expect(await house.text("b", .grocery, line) == "first, by a right clock")
        await expectSame(house, eightPhones)
    }

    /// A household where c's clock is three days fast and c has overwritten a line everyone holds.
    private func houseWhereCWroteFromTheFuture() async throws -> (SimHouse, line: HouseholdItemID, recipe: HouseholdItemID) {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let line = HouseholdItemID.random()
        let recipe = HouseholdItemID.random()
        try await house.putJoint("a", .grocery, line, "present")
        await house.refresh(eightPhones, rounds: 2)
        await house.setClockOffset("c", seconds: 3 * 86_400)
        await house.advance(60)
        try await house.putJoint("c", .grocery, line, "from three days ahead")
        try await house.put("c", .recipe, recipe, "a recipe from three days ahead")
        await house.refresh(eightPhones, rounds: 3)
        return (house, line, recipe)
    }

    @Test func aRowStampedMoreThanADayAheadIsHeldAndDoesNotWin() async throws {
        let (house, line, recipe) = try await houseWhereCWroteFromTheFuture()
        let c = await house.phone("c")
        let others = eightPhones.filter { $0 != "c" }
        let lineName = await house.name(.grocery, line, asSeenBy: "a")
        let recipeName = await house.name(.recipe, recipe, by: c.member, asSeenBy: "a")
        for label in others {
            let replica = await house.phone(label).replica
            #expect(await house.text(label, .grocery, line) == "present", "\(label) let a stamp from the future win")
            #expect(await house.text(label, .recipe, recipe, by: c.member) == nil)
            #expect(replica.rows[lineName]?.body == Data("present".utf8))
            #expect(replica.rows[recipeName] == nil, "\(label) applied a recipe from the future")
            #expect(replica.waitingCount >= 2, "\(label) is not holding the two rows for later")
            #expect(replica.clock.latest.date < (await house.now).addingTimeInterval(3_600), "\(label)'s clock was dragged ahead")
        }
        // An edit made now, by a right clock, shows on every phone with a right clock.
        await house.advance(3_600)
        try await house.putJoint("a", .grocery, line, "present, an hour later")
        await house.refresh(eightPhones, rounds: 3)
        for label in others {
            #expect(await house.text(label, .grocery, line) == "present, an hour later")
        }
        // The row from the future is still on c's shelf: held, not lost.
        #expect(await house.cloud.record(named: lineName, on: c.member.bytes) != nil)
    }

    @Test func aHeldRowAppliesOnceItsTimeComes() async throws {
        let (house, line, recipe) = try await houseWhereCWroteFromTheFuture()
        let c = await house.phone("c")
        await house.advance(days: 2.5)
        await house.refresh(eightPhones, rounds: 3)
        var lines: [String: String] = [:]
        var recipes: [String: String] = [:]
        for label in eightPhones {
            lines[label] = await house.text(label, .grocery, line) ?? "(none)"
            recipes[label] = await house.text(label, .recipe, recipe, by: c.member) ?? "(none)"
        }
        #expect(lines.values.allSatisfy { $0 == "from three days ahead" }, "\(lines)")
        #expect(recipes.values.allSatisfy { $0 == "a recipe from three days ahead" }, "\(recipes)")
        await expectSame(house, eightPhones)
    }

    // A walk line names a day. One for a day well ahead (a phone with a wrong date) must not stand
    // in the way of today's.
    @Test func aWalkLineForADayFarAheadDoesNotBlotOutToday() async throws {
        let house = SimHouse()
        try await house.foundHousehold(eightPhones)
        let pet = HouseholdItemID.random()
        let today = UInt32((await house.now).timeIntervalSince1970 / 86_400)
        try await house.setDayFlag("a", pet, day: today, flag: false)
        await house.refresh(eightPhones, rounds: 2)
        // c's date is a month ahead.
        try await house.setDayFlag("c", pet, day: today + 30, flag: false)
        await house.refresh(eightPhones, rounds: 2)
        try await house.setDayFlag("b", pet, day: today, flag: true)
        await house.refresh(eightPhones, rounds: 3)
        var walked: [String: Bool] = [:]
        for label in eightPhones where label != "c" {
            walked[label] = await house.phone(label).replica.dayFlag(.walkLine, item: pet, day: today)
        }
        #expect(walked.values.allSatisfy { $0 }, "today's walk shows as \(walked)")
    }
}
