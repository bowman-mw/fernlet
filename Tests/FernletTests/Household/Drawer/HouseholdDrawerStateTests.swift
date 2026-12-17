// HouseholdDrawerStateTests.swift
// One device's drawer as a value: edits, merging, clocks, what is missing, 60 days, and what it does
// when the zone is absent, gone, full or written by a newer Fernlet.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdDrawerStateTests {
    private typealias Fixed = HouseholdDrawerFixed

    private func empty(_ zone: HouseholdDrawerZone = .drawer, isOn: Bool = true) -> HouseholdDrawer {
        HouseholdDrawer(sealer: Fixed.sealer(zone), isOn: isOn)
    }

    /// A drawer that has read an empty zone at the start.
    private func opened(at now: Date = Fixed.start) -> HouseholdDrawer {
        var drawer = empty()
        _ = drawer.ingest(whole([]), now: now)
        return drawer
    }

    private func whole(_ rows: [HouseholdDrawerRow]) -> HouseholdDrawerChanges {
        HouseholdDrawerChanges(state: .readable, isComplete: true, changed: rows.map { Fixed.sealed($0) })
    }

    private func news(_ rows: [HouseholdDrawerRow] = [], removed: [String] = []) -> HouseholdDrawerChanges {
        HouseholdDrawerChanges(state: .readable, changed: rows.map { Fixed.sealed($0) }, removedNames: removed)
    }

    private func name(_ kind: HouseholdKnownDrawerKind = .justYou, _ item: HouseholdItemID = Fixed.item) -> String {
        Fixed.sealer(kind.zone).name(kind: HouseholdDrawerKind(kind), item: item)
    }

    private func bodies(_ drawer: HouseholdDrawer, _ kind: HouseholdKnownDrawerKind = .justYou) -> [String] {
        drawer.visible(kind).map { String(decoding: $0.body, as: UTF8.self) }
    }

    /// Sends everything that waits, as a carrier that takes it all.
    @discardableResult
    private func sendAll(_ drawer: inout HouseholdDrawer, now: Date) -> HouseholdDrawerOutbox {
        let outbox = drawer.outbox(now: now)
        let saved = outbox.records.map { record in
            HouseholdSealedDrawerRecord(name: record.name, payload: record.payload, changeTag: "after-\(record.changeTag ?? "none")")
        }
        _ = drawer.apply(HouseholdDrawerSaveOutcome(saved: saved, removedNames: outbox.removals), sent: outbox, now: now)
        return outbox
    }

    // MARK: - Edits

    @Test func puttingInWritingAnewTakingOutAndPuttingInAgain() throws {
        var drawer = empty()
        try drawer.put(.justYou, item: Fixed.item, body: Data("leeks".utf8), now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item(1), body: Data("salt".utf8), now: Fixed.start)
        #expect(bodies(drawer) == ["salt", "leeks"])
        try drawer.put(.justYou, item: Fixed.item, body: Data("two leeks".utf8), now: Fixed.start)
        #expect(bodies(drawer) == ["salt", "two leeks"])
        try drawer.remove(.justYou, item: Fixed.item, now: Fixed.start)
        #expect(bodies(drawer) == ["salt"])
        #expect(drawer.rows[name()]?.state == .removed, "a removal is a value")
        #expect(drawer.rows[name()]?.body.isEmpty == true)
        #expect(throws: HouseholdDrawerError.notFound) { try drawer.remove(.justYou, item: Fixed.item, now: Fixed.start) }
        try drawer.put(.justYou, item: Fixed.item, body: Data("leeks".utf8), now: Fixed.start)
        #expect(bodies(drawer) == ["salt", "leeks"])
        #expect(bodies(drawer, .answer).isEmpty)
        #expect(drawer.visible(.justYou, item: Fixed.item)?.body == Data("leeks".utf8))
        #expect(drawer.visible(.justYou, item: Fixed.item(7)) == nil)
    }

    @Test func aKindOfTheOtherZoneABodyTooLargeAndAFullZoneAreRefused() throws {
        var drawer = empty()
        #expect(throws: HouseholdDrawerError.wrongZone) { try drawer.put(.block, item: Fixed.item, body: Data(), now: Fixed.start) }
        #expect(throws: HouseholdDrawerError.tooLarge) {
            try drawer.put(.justYou, item: Fixed.item, body: Data(count: HouseholdBounds.maxBodyBytes + 1), now: Fixed.start)
        }
        for number in 0 ..< HouseholdDrawer.maxRows {
            try drawer.put(.justYou, item: Fixed.item(number), body: Data(), now: Fixed.start)
        }
        #expect(throws: HouseholdDrawerError.full) { try drawer.put(.justYou, item: Fixed.item, body: Data(), now: Fixed.start) }
        // What is in may still be changed and taken out.
        try drawer.put(.justYou, item: Fixed.item(3), body: Data("x".utf8), now: Fixed.start)
        try drawer.remove(.justYou, item: Fixed.item(4), now: Fixed.start)
        #expect(drawer.rows.count == HouseholdDrawer.maxRows)
    }

    @Test func anOldRemovalNobodyWasEverToldOfMakesRoomWithSyncOff() throws {
        // A list kept for months with sync off must not fill up with what was taken off it.
        var drawer = empty(isOn: false)
        try drawer.put(.justYou, item: Fixed.item(1), body: Data(), now: Fixed.start)
        try drawer.remove(.justYou, item: Fixed.item(1), now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item(2), body: Data(), now: Fixed.day(59))
        #expect(drawer.rows.count == 2)
        try drawer.put(.justYou, item: Fixed.item(3), body: Data(), now: Fixed.day(61))
        #expect(drawer.rows.count == 2)
        #expect(drawer.rows[name(.justYou, Fixed.item(1))] == nil)
        #expect(drawer.visible(.justYou).count == 2)
    }

    // MARK: - Merging and clocks

    @Test func theSameRecordsInAnyOrderAndRepeatedGiveTheSameRows() {
        let rows = [
            Fixed.row(at: Fixed.day(1), body: "old"), Fixed.row(at: Fixed.day(2), body: "new"),
            Fixed.row(at: Fixed.day(2), state: .removed), Fixed.row(.answer, at: Fixed.day(1), body: "yes"),
            Fixed.row(.justYou, Fixed.item(1), at: Fixed.day(1), body: "a"), Fixed.row(.justYou, Fixed.item(1), at: Fixed.day(1), body: "b"),
        ]
        var forward = empty()
        var backward = empty()
        for row in rows + rows { _ = forward.ingest(news([row]), now: Fixed.day(3)) }
        for row in rows.reversed() { _ = backward.ingest(news([row]), now: Fixed.day(3)) }
        #expect(forward.rows == backward.rows)
        #expect(bodies(forward) == ["b"])
        #expect(forward.rows[name()]?.state == .removed, "at one stamp a removal wins")
        #expect(bodies(forward, .answer) == ["yes"])
    }

    @Test func anEditLandsAboveWhatWasReadThoughTheWallClockIsBehind() throws {
        var drawer = opened()
        _ = drawer.ingest(news([Fixed.row(at: Fixed.day(0, 3_600), body: "theirs")]), now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item, body: Data("mine".utf8), now: Fixed.start)
        #expect(try #require(drawer.rows[name()]).stamp > Fixed.row(at: Fixed.day(0, 3_600)).stamp)
        _ = drawer.ingest(news([Fixed.row(at: Fixed.day(0, 3_600), body: "theirs")]), now: Fixed.start)
        #expect(bodies(drawer) == ["mine"])
    }

    @Test func aRowStampedMoreThanADayAheadWaitsUnappliedAndMovesNoClock() throws {
        var drawer = opened()
        let before = drawer.clock
        let ahead = Fixed.row(at: Fixed.day(2), body: "ahead")
        let reading = drawer.ingest(news([ahead]), now: Fixed.start)
        #expect(reading.rowsHeld == 1 && reading.rowsTaken == 0 && reading.isAnswered)
        #expect(bodies(drawer).isEmpty && drawer.clock == before)
        _ = drawer.ingest(news(), now: Fixed.day(0.9))
        #expect(bodies(drawer).isEmpty)
        _ = drawer.ingest(news(), now: Fixed.day(1.1))
        #expect(bodies(drawer) == ["ahead"])
        #expect(drawer.clock.latest == ahead.stamp && drawer.waitingCount == 0)
        // What the zone holds now takes the place of what waited.
        var replaced = opened()
        _ = replaced.ingest(news([ahead]), now: Fixed.start)
        _ = replaced.ingest(news([Fixed.row(at: Fixed.day(0.5), body: "instead")]), now: Fixed.start)
        #expect(replaced.waitingCount == 0 && bodies(replaced) == ["instead"])
        // Exactly a day ahead is not more than a day ahead.
        var other = opened()
        _ = other.ingest(news([Fixed.row(at: Fixed.day(1), body: "a day")]), now: Fixed.start)
        #expect(bodies(other) == ["a day"])
    }

    @Test func anEditNeverGoesUpOverARowThatIsHeldForItsTime() throws {
        var drawer = opened()
        _ = drawer.ingest(news([Fixed.row(at: Fixed.day(10), body: "ahead")]), now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item, body: Data("mine".utf8), now: Fixed.start)
        #expect(bodies(drawer) == ["mine"])
        #expect(drawer.outbox(now: Fixed.start).isEmpty)
        // Also after a restart, when only what the zone holds is remembered of it.
        var again = try HouseholdDrawer(restoring: drawer.persisted, sealer: Fixed.sealer(), isOn: true)
        #expect(again.waitingCount == 0 && again.needsEverything)
        #expect(again.outbox(now: Fixed.start).isEmpty)
        _ = again.ingest(whole([Fixed.row(at: Fixed.day(10), body: "ahead")]), now: Fixed.day(9.5))
        #expect(bodies(again) == ["ahead"], "its time came, and it is the newer")
    }

    @Test func whatThisDeviceWroteWithAClockThatWasAheadStaysShownOnceTheClockIsRight() throws {
        var drawer = opened(at: Fixed.day(100))
        try drawer.put(.justYou, item: Fixed.item, body: Data("mine".utf8), now: Fixed.day(100))
        sendAll(&drawer, now: Fixed.day(100))
        let row = try #require(drawer.rows[name()])
        let reading = drawer.ingest(whole([row]), now: Fixed.start)
        #expect(reading.rowsHeld == 0 && bodies(drawer) == ["mine"] && drawer.waitingCount == 0)
        #expect(drawer.outbox(now: Fixed.start).isEmpty)
    }

    // MARK: - What does not belong

    @Test func recordsThatAreNotWhatTheySayAreRefusedAndChangeNothing() throws {
        var drawer = opened()
        let before = drawer.rows
        let mine = Fixed.row(at: Fixed.start, body: "x")
        var renamed = Fixed.sealed(mine)
        renamed.name = name(.justYou, Fixed.item(1))
        var junk = Fixed.sealed(mine)
        junk.payload = HouseholdUnitBytes.run(1, 1024)
        var oddName = Fixed.sealed(mine)
        oddName.name = "birth"
        var oddLater = oddName
        oddLater.payload = Data([2]) + oddName.payload.dropFirst()
        let otherZone = HouseholdSealedDrawerRecord(name: name(.block), payload: Fixed.sealed(Fixed.row(.block, at: Fixed.start)).payload)
        let changes = HouseholdDrawerChanges(state: .readable, changed: [renamed, junk, oddName, oddLater, otherZone])
        let reading = drawer.ingest(changes, now: Fixed.start)
        #expect(reading.recordsRefused == 5 && reading.rowsTaken == 0)
        #expect(drawer.rows == before && drawer.holdings.isEmpty && drawer.waitingCount == 0)
    }

    @Test func junkUnderAnOwnNameIsWrittenOverWithItsOwnVersionMark() throws {
        var drawer = opened()
        try drawer.put(.justYou, item: Fixed.item, body: Data("mine".utf8), now: Fixed.start)
        sendAll(&drawer, now: Fixed.start)
        #expect(drawer.outbox(now: Fixed.start).isEmpty)
        let junk = HouseholdSealedDrawerRecord(name: name(), payload: Data([1]) + Data(count: 1023), changeTag: "junk")
        _ = drawer.ingest(HouseholdDrawerChanges(state: .readable, changed: [junk]), now: Fixed.start)
        #expect(bodies(drawer) == ["mine"])
        #expect(drawer.outbox(now: Fixed.start).records.map(\.changeTag) == ["junk"])
    }

    @Test func aBodyInANewerFormatIsKeptPassedOnNotShownAndNotWrittenOver() throws {
        var drawer = opened()
        let later = Fixed.row(at: Fixed.start, body: "later", format: 2)
        _ = drawer.ingest(news([later]), now: Fixed.start)
        #expect(bodies(drawer).isEmpty && drawer.unreadableRowCount == 1)
        #expect(throws: HouseholdDrawerError.newerFormat) {
            try drawer.put(.justYou, item: Fixed.item, body: Data("older".utf8), now: Fixed.start)
        }
        #expect(drawer.rows[name()]?.bytes == later.bytes)
        // Passed on, byte for byte, when the zone lost it.
        _ = drawer.ingest(news(removed: [name()]), now: Fixed.start)
        #expect(drawer.outbox(now: Fixed.start).records.map { Fixed.sealer().open($0) } == [.row(later)])
        // Taking it out carries nothing over, so that is allowed, and then the item is free again.
        try drawer.remove(.justYou, item: Fixed.item, now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item, body: Data("again".utf8), now: Fixed.start)
        #expect(bodies(drawer) == ["again"])
        // Nor is there anything to lose where a newer Fernlet took the item out.
        var other = opened()
        _ = other.ingest(news([Fixed.row(at: Fixed.start, state: .removed, format: 2)]), now: Fixed.start)
        try other.put(.justYou, item: Fixed.item, body: Data("new".utf8), now: Fixed.start)
        #expect(bodies(other) == ["new"])
    }

    @Test func aRecordThisBuildCannotReadAtAllIsLeftAsItIs() throws {
        for payloadVersion in [UInt8(1), 2] {
            var drawer = opened()
            let row = Fixed.row(at: Fixed.start, body: "x")
            let record = payloadVersion == 1
                ? try Fixed.sealedByHand(Data([2]) + row.bytes.dropFirst(), name: name())
                : HouseholdSealedDrawerRecord(name: name(), payload: Data([2]) + HouseholdUnitBytes.run(0, 1023), changeTag: "later")
            let reading = drawer.ingest(HouseholdDrawerChanges(state: .readable, changed: [record]), now: Fixed.start)
            #expect(reading.recordsFromNewer == 1 && reading.recordsRefused == 0 && drawer.waitingCount == 1)
            #expect(throws: HouseholdDrawerError.newerFormat) {
                try drawer.put(.justYou, item: Fixed.item, body: Data(), now: Fixed.start)
            }
            #expect(throws: HouseholdDrawerError.newerFormat) { try drawer.remove(.justYou, item: Fixed.item, now: Fixed.start) }
            // An edit made before it was seen stays here and never goes over it, restarted or not.
            var early = opened()
            try early.put(.justYou, item: Fixed.item, body: Data("mine".utf8), now: Fixed.start)
            _ = early.ingest(HouseholdDrawerChanges(state: .readable, changed: [record]), now: Fixed.start)
            #expect(early.outbox(now: Fixed.start).isEmpty && bodies(early) == ["mine"])
            var restarted = try HouseholdDrawer(restoring: early.persisted, sealer: Fixed.sealer(), isOn: true)
            #expect(restarted.outbox(now: Fixed.start).isEmpty)
            #expect(restarted.needsEverything, "what waited is asked for again")
        }
    }

    // MARK: - Missing, and 60 days

    @Test func aLiveRowTheZoneLostGoesUpAgainAndARemovalItLostDoesNot() throws {
        var drawer = opened()
        let live = Fixed.row(.justYou, Fixed.item(1), at: Fixed.start, body: "live")
        let removal = Fixed.row(.justYou, Fixed.item(2), at: Fixed.start, state: .removed)
        _ = drawer.ingest(whole([live, removal]), now: Fixed.start)
        #expect(drawer.outbox(now: Fixed.start).isEmpty)
        for changes in [news(removed: [name(.justYou, Fixed.item(1)), name(.justYou, Fixed.item(2))]), whole([])] {
            var copy = drawer
            let reading = copy.ingest(changes, now: Fixed.day(1))
            #expect(reading.rowsForgotten == 0 && bodies(copy) == ["live"], "nothing missing is a removal")
            #expect(copy.outbox(now: Fixed.day(1)).records.map(\.name) == [name(.justYou, Fixed.item(1))])
            #expect(copy.outbox(now: Fixed.day(1)).records.map(\.changeTag) == [nil])
            // The removal is kept here for its own 60 days all the same, then forgotten.
            _ = copy.ingest(news(), now: Fixed.day(59))
            _ = copy.outbox(now: Fixed.day(59))
            #expect(copy.rows[name(.justYou, Fixed.item(2))] != nil)
            _ = copy.outbox(now: Fixed.day(60))
            #expect(copy.rows[name(.justYou, Fixed.item(2))] == nil && bodies(copy) == ["live"])
        }
    }

    @Test func afterSixtyDaysNothingIsWrittenBeforeAWholeReading() throws {
        var drawer = opened()
        try drawer.put(.justYou, item: Fixed.item, body: Data("new".utf8), now: Fixed.day(60))
        #expect(drawer.isBackFromAbsence(now: Fixed.day(60)) && !drawer.isBackFromAbsence(now: Fixed.day(59.9)))
        #expect(drawer.outbox(now: Fixed.day(60)).isEmpty)
        #expect(drawer.plan(ownZones: Fixed.zones, ownAccess: nil, now: Fixed.day(60)).needsEverything)
        let part = drawer.ingest(news(), now: Fixed.day(60))
        #expect(!part.isAnswered, "what is new is not everything")
        #expect(drawer.outbox(now: Fixed.day(60)).isEmpty)
        #expect(!drawer.ingest(HouseholdDrawerChanges(state: .unreachable), now: Fixed.day(60)).isAnswered)
        #expect(drawer.outbox(now: Fixed.day(60)).isEmpty)
        #expect(drawer.ingest(whole([]), now: Fixed.day(60)).isAnswered)
        #expect(drawer.outbox(now: Fixed.day(60)).records.count == 1)
    }

    @Test func afterSixtyDaysOnlyWhatTheZoneOnceShowedAndNoLongerDoesIsForgotten() throws {
        var drawer = opened()
        let seen = (1 ... 4).map { Fixed.row(.justYou, Fixed.item($0), at: Fixed.start, body: "seen \($0)") }
        _ = drawer.ingest(whole(seen), now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item(3), body: Data("edited early".utf8), now: Fixed.day(1))
        try drawer.put(.justYou, item: Fixed.item(5), body: Data("never sent".utf8), now: Fixed.day(1))
        try drawer.put(.justYou, item: Fixed.item(2), body: Data("edited late".utf8), now: Fixed.day(50))
        // What is written down is what a device that was shut for months comes back with.
        var back = try HouseholdDrawer(restoring: drawer.persisted, sealer: Fixed.sealer(), isOn: true)
        let reading = back.ingest(whole([seen[3]]), now: Fixed.day(61))
        #expect(bodies(back) == ["edited late", "seen 4", "never sent"])
        #expect(reading.rowsForgotten == 2)
        #expect(Set(back.outbox(now: Fixed.day(61)).records.map(\.name))
                == [name(.justYou, Fixed.item(2)), name(.justYou, Fixed.item(5))])
        // A day short of 60 nothing is forgotten.
        var short = try HouseholdDrawer(restoring: drawer.persisted, sealer: Fixed.sealer(), isOn: true)
        #expect(short.ingest(whole([seen[3]]), now: Fixed.day(59)).rowsForgotten == 0)
        #expect(short.visible(.justYou).count == 5)
    }

    @Test func aRemovalStaysSixtyDaysInTheZoneThenGoesFromItAndFromHere() throws {
        var drawer = opened()
        try drawer.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
        sendAll(&drawer, now: Fixed.start)
        try drawer.remove(.justYou, item: Fixed.item, now: Fixed.day(1))
        #expect(sendAll(&drawer, now: Fixed.day(1)).records.count == 1)
        for day in stride(from: 2.0, through: 60.5, by: 10) {
            _ = drawer.ingest(news(), now: Fixed.day(day))
            #expect(drawer.outbox(now: Fixed.day(day)).isEmpty, "day \(day)")
        }
        _ = drawer.ingest(news(), now: Fixed.day(61))
        let outbox = sendAll(&drawer, now: Fixed.day(61))
        #expect(outbox.removals == [name()] && outbox.records.isEmpty)
        #expect(drawer.rows.isEmpty && drawer.outbox(now: Fixed.day(61)).isEmpty)
    }

    @Test func aRemovalStampedAheadStaysUntilItIsSixtyDaysOldByItsOwnStampToo() throws {
        // Written with a clock that was 100 days ahead: the person's other device holds it for its time, and
        // would be left with the live row if it went from the zone before.
        var drawer = opened()
        _ = drawer.ingest(whole([Fixed.row(at: Fixed.start, body: "x")]), now: Fixed.start)
        try drawer.remove(.justYou, item: Fixed.item, now: Fixed.day(100))
        sendAll(&drawer, now: Fixed.day(1))
        for day in stride(from: 30.0, through: 150, by: 30) {
            _ = drawer.ingest(news(), now: Fixed.day(day))
            #expect(drawer.outbox(now: Fixed.day(day)).isEmpty, "day \(day)")
        }
        _ = drawer.ingest(news(), now: Fixed.day(161))
        #expect(drawer.outbox(now: Fixed.day(161)).removals == [name()])
    }

    @Test func anItemPutInAgainAfterItsRemovalWasForgottenWasNeverSeen() throws {
        var drawer = opened()
        _ = drawer.ingest(whole([Fixed.row(at: Fixed.start, state: .removed)]), now: Fixed.start)
        _ = drawer.ingest(news(), now: Fixed.day(59))
        _ = drawer.ingest(news(), now: Fixed.day(61))
        sendAll(&drawer, now: Fixed.day(61))
        #expect(drawer.rows.isEmpty)
        drawer.isOn = false
        try drawer.put(.justYou, item: Fixed.item, body: Data("again".utf8), now: Fixed.day(62))
        drawer.isOn = true
        #expect(drawer.ingest(whole([]), now: Fixed.day(200)).rowsForgotten == 0)
        #expect(bodies(drawer) == ["again"])
    }

    @Test func aRemovalThatReachedTheZoneLateHasItsSixtyDaysThere() throws {
        // Made while sync was off: another device has not had 60 days to read it.
        var drawer = opened()
        let row = Fixed.row(at: Fixed.start, body: "x")
        _ = drawer.ingest(whole([row]), now: Fixed.start)
        try drawer.remove(.justYou, item: Fixed.item, now: Fixed.day(1))
        _ = drawer.ingest(whole([row]), now: Fixed.day(70))
        #expect(drawer.rows[name()]?.state == .removed, "what the zone still shows does not bring it back")
        #expect(sendAll(&drawer, now: Fixed.day(70)).records.count == 1)
        for day in [71.0, 100, 129] {
            _ = drawer.ingest(news(), now: Fixed.day(day))
            #expect(drawer.outbox(now: Fixed.day(day)).isEmpty, "day \(day)")
        }
        #expect(drawer.outbox(now: Fixed.day(130)).removals == [name()])
    }

    @Test func aRemovalStillOlderInTheZoneAsALiveRowIsNeverForgotten() throws {
        var drawer = opened()
        let row = Fixed.row(at: Fixed.start, body: "x")
        _ = drawer.ingest(whole([row]), now: Fixed.start)
        try drawer.remove(.justYou, item: Fixed.item, now: Fixed.day(1))
        drawer.isOn = false
        for day in stride(from: 10.0, through: 300, by: 10) {
            try drawer.put(.justYou, item: Fixed.item(1), body: Data("\(day)".utf8), now: Fixed.day(day))
        }
        #expect(drawer.rows[name()]?.state == .removed)
        drawer.isOn = true
        _ = drawer.ingest(whole([row]), now: Fixed.day(301))
        #expect(bodies(drawer) == ["300.0"])
        #expect(drawer.outbox(now: Fixed.day(301)).records.map(\.name).contains(name()))
    }

    // MARK: - Off, absent, unreachable, gone

    @Test func withSyncOffNothingIsReadOrWrittenAndEditsAddUp() throws {
        var drawer = opened()
        drawer.isOn = false
        try drawer.put(.justYou, item: Fixed.item, body: Data("kept".utf8), now: Fixed.start)
        let reading = drawer.ingest(whole([Fixed.row(.answer, at: Fixed.start)]), now: Fixed.start)
        #expect(!reading.isAnswered && reading.rowsTaken == 0)
        #expect(drawer.outbox(now: Fixed.start).isEmpty && bodies(drawer) == ["kept"] && bodies(drawer, .answer).isEmpty)
        drawer.isOn = true
        #expect(drawer.outbox(now: Fixed.start).records.count == 1)
    }

    @Test func whoIsBlockedDoesNotFollowTheSyncSwitch() throws {
        var blocks = empty(.blocks, isOn: false)
        #expect(blocks.isActive)
        #expect(blocks.ingest(HouseholdDrawerChanges(state: .absent), now: Fixed.start).isAnswered)
        try blocks.put(.block, item: Fixed.item, body: Data(), now: Fixed.start)
        #expect(blocks.outbox(now: Fixed.start).records.count == 1)
        #expect(throws: HouseholdDrawerError.wrongZone) { try blocks.put(.justYou, item: Fixed.item, body: Data(), now: Fixed.start) }
    }

    @Test func aZoneNobodySawIsMadeByTheFirstPutAndNothingIsSentBeforeItWasAskedFor() throws {
        var drawer = empty()
        try drawer.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
        #expect(drawer.outbox(now: Fixed.start).isEmpty, "the zone was never asked about")
        _ = drawer.ingest(HouseholdDrawerChanges(state: .unreachable), now: Fixed.start)
        #expect(drawer.outbox(now: Fixed.start).isEmpty && drawer.lastReadAt == nil)
        #expect(drawer.ingest(HouseholdDrawerChanges(state: .absent), now: Fixed.start).isAnswered)
        #expect(!drawer.isGone)
        #expect(!drawer.plan(ownZones: Fixed.zones, ownAccess: nil, now: Fixed.start).mayMakeAgain)
        #expect(drawer.outbox(now: Fixed.start).records.map(\.changeTag) == [nil])
    }

    @Test func aZoneThisDeviceSawIsGoneWhateverTheCarrierRemembers() throws {
        var onlyRead = opened()
        _ = onlyRead.ingest(HouseholdDrawerChanges(state: .absent), now: Fixed.day(1))
        #expect(onlyRead.isGone, "seeing it is enough")
        var onlyMade = empty()
        _ = onlyMade.ingest(HouseholdDrawerChanges(state: .absent), now: Fixed.start)
        try onlyMade.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
        sendAll(&onlyMade, now: Fixed.start)
        _ = onlyMade.ingest(HouseholdDrawerChanges(state: .absent), now: Fixed.day(1))
        #expect(onlyMade.isGone, "and so is having made it")
        for state in [HouseholdDrawerState.gone, .absent] {
            var drawer = opened()
            try drawer.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
            sendAll(&drawer, now: Fixed.start)
            let reading = drawer.ingest(HouseholdDrawerChanges(state: state), now: Fixed.day(1))
            #expect(reading.isAnswered && drawer.isGone, "\(state)")
            #expect(bodies(drawer) == ["x"], "its rows stay")
            try drawer.put(.justYou, item: Fixed.item(1), body: Data("y".utf8), now: Fixed.day(1))
            #expect(drawer.outbox(now: Fixed.day(1)).isEmpty, "and nothing is sent")
            var restarted = try HouseholdDrawer(restoring: drawer.persisted, sealer: Fixed.sealer(), isOn: true)
            #expect(restarted.isGone && restarted.outbox(now: Fixed.day(1)).isEmpty)
        }
    }

    @Test func onceThePersonSaysSoEverythingGoesUpToAZoneThatWasGone() throws {
        var drawer = opened()
        for number in 1 ... 3 { try drawer.put(.justYou, item: Fixed.item(number), body: Data("\(number)".utf8), now: Fixed.start) }
        try drawer.remove(.justYou, item: Fixed.item(3), now: Fixed.start)
        sendAll(&drawer, now: Fixed.start)
        _ = drawer.ingest(HouseholdDrawerChanges(state: .gone), now: Fixed.day(1))
        drawer.mayMakeAgain()
        drawer = try HouseholdDrawer(restoring: drawer.persisted, sealer: Fixed.sealer(), isOn: true)
        // The zone is still not there when it is asked again; that is no second loss.
        #expect(drawer.ingest(HouseholdDrawerChanges(state: .gone), now: Fixed.day(1)).isAnswered)
        #expect(!drawer.isGone && drawer.plan(ownZones: Fixed.zones, ownAccess: nil, now: Fixed.day(1)).mayMakeAgain)
        let outbox = sendAll(&drawer, now: Fixed.day(1))
        #expect(outbox.records.count == 3 && outbox.records.allSatisfy { $0.changeTag == nil }, "the removal too")
        #expect(!drawer.makesAgain, "the word was for this once")
        _ = drawer.ingest(HouseholdDrawerChanges(state: .gone), now: Fixed.day(2))
        #expect(drawer.isGone && drawer.outbox(now: Fixed.day(2)).isEmpty)
    }

    @Test func sayingSoWhileTheZoneIsThereBringsNothingBack() throws {
        // Turning sync on is always said so; the device cannot know yet whether the zone is there.
        var drawer = opened()
        _ = drawer.ingest(whole([Fixed.row(at: Fixed.start, body: "removed since")]), now: Fixed.start)
        drawer.isOn = false
        drawer.isOn = true
        drawer.mayMakeAgain()
        _ = drawer.ingest(whole([]), now: Fixed.day(90))
        #expect(bodies(drawer).isEmpty && !drawer.makesAgain && drawer.outbox(now: Fixed.day(90)).isEmpty)
    }

    @Test func aZoneMadeAgainOnAnotherDeviceIsJoinedAndNothingIsForgottenForHavingBeenGone() throws {
        var drawer = opened()
        _ = drawer.ingest(whole([Fixed.row(at: Fixed.start, body: "mine")]), now: Fixed.start)
        _ = drawer.ingest(HouseholdDrawerChanges(state: .gone), now: Fixed.day(1))
        // Gone for longer than 60 days: what was seen was seen in another zone.
        let theirs = Fixed.row(.justYou, Fixed.item(1), at: Fixed.day(80), body: "theirs")
        #expect(drawer.plan(ownZones: Fixed.zones, ownAccess: nil, now: Fixed.day(2)).needsEverything)
        var early = drawer
        #expect(!early.ingest(news([theirs]), now: Fixed.day(2)).isAnswered, "another zone is read whole first")
        let reading = drawer.ingest(whole([theirs]), now: Fixed.day(90))
        #expect(reading.rowsForgotten == 0 && bodies(drawer) == ["theirs", "mine"] && !drawer.isGone)
        #expect(drawer.outbox(now: Fixed.day(90)).records.map(\.name) == [name()])
    }

    @Test func aRowThatWaitedWhileItsZoneWentAwayGoesUpWithTheRest() throws {
        var drawer = opened()
        let ahead = Fixed.row(at: Fixed.day(3), state: .removed)
        _ = drawer.ingest(news([ahead]), now: Fixed.start)
        _ = drawer.ingest(HouseholdDrawerChanges(state: .gone), now: Fixed.start)
        #expect(drawer.waitingCount == 1)
        _ = drawer.ingest(news(), now: Fixed.day(2.5))
        #expect(drawer.rows[name()]?.state == .removed)
        #expect(drawer.outbox(now: Fixed.day(2.5)).records.map(\.name) == [name()])
    }

    @Test func aSaveThatFindsTheZoneGoneStopsTheSending() throws {
        var drawer = opened()
        try drawer.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
        let outbox = drawer.outbox(now: Fixed.start)
        _ = drawer.apply(HouseholdDrawerSaveOutcome(failure: .shelfGone), sent: outbox, now: Fixed.start)
        #expect(drawer.isGone && drawer.outbox(now: Fixed.start).isEmpty && bodies(drawer) == ["x"])
        // Any other failure is only a failure.
        for failure in [HouseholdSaveFailure.unreachable, .storageFull, .retryAfter(seconds: 5)] {
            var other = opened()
            try other.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
            _ = other.apply(HouseholdDrawerSaveOutcome(failure: failure), sent: other.outbox(now: Fixed.start), now: Fixed.start)
            #expect(other.outbox(now: Fixed.start).records.count == 1, "\(failure)")
        }
    }

    // MARK: - Sending and bounds

    @Test func batchesAreBoundedLatestEditsFirstAndCarryTheVersionMarkTheyReplace() throws {
        var drawer = opened()
        for number in 0 ..< 250 {
            try drawer.put(.justYou, item: Fixed.item(number), body: Data(), now: Fixed.day(0, Double(number)))
        }
        let first = sendAll(&drawer, now: Fixed.day(1))
        #expect(first.records.count == 100)
        #expect(first.records.first?.name == name(.justYou, Fixed.item(249)))
        #expect(sendAll(&drawer, now: Fixed.day(1)).records.count == 100)
        #expect(sendAll(&drawer, now: Fixed.day(1)).records.count == 50)
        #expect(sendAll(&drawer, now: Fixed.day(1)).isEmpty)
        try drawer.put(.justYou, item: Fixed.item(7), body: Data("x".utf8), now: Fixed.day(1))
        #expect(drawer.outbox(now: Fixed.day(1)).records.map(\.changeTag) == ["after-none"])
    }

    @Test func anEditMadeWhileASaveIsOutStillGoesUp() throws {
        var drawer = opened()
        try drawer.put(.justYou, item: Fixed.item, body: Data("first".utf8), now: Fixed.start)
        let outbox = drawer.outbox(now: Fixed.start)
        try drawer.put(.justYou, item: Fixed.item, body: Data("second".utf8), now: Fixed.start)
        let saved = outbox.records.map { HouseholdSealedDrawerRecord(name: $0.name, payload: $0.payload, changeTag: "one") }
        _ = drawer.apply(HouseholdDrawerSaveOutcome(saved: saved), sent: outbox, now: Fixed.start)
        let next = drawer.outbox(now: Fixed.start)
        #expect(next.records.map(\.changeTag) == ["one"] && next.rows[name()]?.body == Data("second".utf8))
        #expect(drawer.pending == [name()], "the second edit is still to be sent")
        // The same with a removal that is taken out of the zone as the item is put in again.
        var other = opened()
        _ = other.ingest(whole([Fixed.row(at: Fixed.start, state: .removed)]), now: Fixed.start)
        _ = other.ingest(news(), now: Fixed.day(59))
        let takingOut = other.outbox(now: Fixed.day(60))
        #expect(takingOut.removals == [name()])
        try other.put(.justYou, item: Fixed.item, body: Data("again".utf8), now: Fixed.day(60))
        _ = other.apply(HouseholdDrawerSaveOutcome(removedNames: takingOut.removals), sent: takingOut, now: Fixed.day(60))
        #expect(bodies(other) == ["again"] && other.outbox(now: Fixed.day(60)).records.map(\.changeTag) == [nil])
    }

    @Test func aConflictIsMergedAndTriedAgainWithTheZonesOwnMark() throws {
        for (theirs, expected) in [(Fixed.day(1), "mine"), (Fixed.day(3), "theirs")] {
            var drawer = opened()
            try drawer.put(.justYou, item: Fixed.item, body: Data("mine".utf8), now: Fixed.day(2))
            let outbox = drawer.outbox(now: Fixed.day(2))
            let copy = Fixed.sealed(Fixed.row(at: theirs, body: "theirs"), tag: "theirs")
            _ = drawer.apply(HouseholdDrawerSaveOutcome(conflicts: [copy]), sent: outbox, now: Fixed.day(2.5))
            #expect(bodies(drawer) == [expected])
            #expect(drawer.outbox(now: Fixed.day(2.5)).records.map(\.changeTag) == (expected == "mine" ? ["theirs"] : []))
        }
    }

    @Test func aZoneThatHoldsMoreThanADeviceMayIsAskedForAgainADayLater() {
        var drawer = empty()
        let rows = (0 ..< HouseholdDrawer.maxRows + 20).map { Fixed.row(.justYou, Fixed.item($0), at: Fixed.start) }
        _ = drawer.ingest(whole(rows), now: Fixed.start)
        #expect(drawer.rows.count == HouseholdDrawer.maxRows)
        func asks(_ drawer: HouseholdDrawer, _ now: Date) -> Bool {
            drawer.plan(ownZones: Fixed.zones, ownAccess: nil, now: now).needsEverything
        }
        #expect(!asks(drawer, Fixed.day(0.5)) && asks(drawer, Fixed.day(1)))
        _ = drawer.ingest(whole(Array(rows.prefix(10))), now: Fixed.day(1))
        #expect(!asks(drawer, Fixed.day(3)), "it all fits now")
    }

    @Test func onlySoManyRecordsWait() {
        var drawer = empty()
        let rows = (0 ..< HouseholdDrawer.maxWaiting + 10).map { Fixed.row(.justYou, Fixed.item($0), at: Fixed.day(5)) }
        let reading = drawer.ingest(whole(rows), now: Fixed.start)
        #expect(drawer.waitingCount == HouseholdDrawer.maxWaiting && reading.rowsHeld == HouseholdDrawer.maxWaiting)
        #expect(drawer.holdings.count <= HouseholdDrawer.maxHoldings)
    }

    // MARK: - Written down

    @Test func aDrawerComesBackAsItWasWrittenDown() throws {
        var drawer = opened()
        _ = drawer.ingest(news([Fixed.row(at: Fixed.start, body: "a"), Fixed.row(.answer, at: Fixed.start, state: .removed)]), now: Fixed.day(1))
        try drawer.put(.mineTub, item: Fixed.item(1), body: Data("soup".utf8), now: Fixed.day(1))
        let back = try HouseholdDrawer(restoring: drawer.persisted, sealer: Fixed.sealer(), isOn: true)
        #expect(back.rows == drawer.rows && back.holdings == drawer.holdings && back.seen == drawer.seen)
        #expect(back.pending == drawer.pending && back.clock == drawer.clock && back.lastReadAt == drawer.lastReadAt)
        #expect(!back.needsEverything && back.persisted == drawer.persisted)
    }

    @Test func aBlockThatIsNotExactlyThisPersonsIsRefused() throws {
        var drawer = opened()
        try drawer.put(.justYou, item: Fixed.item, body: Data("x".utf8), now: Fixed.start)
        sendAll(&drawer, now: Fixed.start)
        let data = drawer.persisted
        for sealer in [Fixed.sealer(.blocks), Fixed.sealer(member: Fixed.otherMember)] {
            #expect(throws: HouseholdDecodingError.malformed) { try HouseholdDrawer(restoring: data, sealer: sealer, isOn: true) }
        }
        #expect(throws: HouseholdDecodingError.trailingBytes) {
            try HouseholdDrawer(restoring: data + Data([0]), sealer: Fixed.sealer(), isOn: true)
        }
        #expect(throws: HouseholdDecodingError.unknownLayout) {
            try HouseholdDrawer(restoring: Data([2]) + data.dropFirst(), sealer: Fixed.sealer(), isOn: true)
        }
        // A block an earlier build wrote ends before the carrier's date (8 bytes) and still loads (review 2026-12-17);
        // every other cut is refused.
        let earlier = data.count - 8
        #expect(throws: Never.self) { try HouseholdDrawer(restoring: Data(data.prefix(earlier)), sealer: Fixed.sealer(), isOn: true) }
        for count in 0 ..< data.count where count != earlier {
            #expect(throws: HouseholdDecodingError.self, "\(count) bytes") {
                try HouseholdDrawer(restoring: Data(data.prefix(count)), sealer: Fixed.sealer(), isOn: true)
            }
        }
        // Nor a row of somebody else's inside this person's block.
        var foreign = data
        let inHeader = try #require(foreign.range(of: Fixed.member.bytes))
        let inRow = try #require(foreign.range(of: Fixed.member.bytes, in: inHeader.upperBound ..< foreign.endIndex))
        foreign.replaceSubrange(inRow, with: Fixed.otherMember.bytes)
        #expect(throws: HouseholdDecodingError.malformed) { try HouseholdDrawer(restoring: foreign, sealer: Fixed.sealer(), isOn: true) }
        // Neither the name key nor the zone's key is in it.
        #expect(data.range(of: Fixed.nameKey) == nil)
    }
}
