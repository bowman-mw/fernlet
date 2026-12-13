// HouseholdDrawerSessionTests.swift
// A drawer at work: two devices of one person over a small iCloud, what a session asks before it does
// anything, and when a reading position may move.

import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

@Suite struct HouseholdDrawerSessionTests {
    private typealias Fixed = HouseholdDrawerFixed

    private func name(_ kind: HouseholdKnownDrawerKind = .justYou, _ item: HouseholdItemID = Fixed.item) -> String {
        Fixed.sealer(kind.zone).name(kind: HouseholdDrawerKind(kind), item: item)
    }

    /// Refreshes every device, twice round, so each has read what the others sent.
    private func refresh(_ devices: [HouseholdDrawerDevice], now: Date) async {
        for _ in 0 ..< 2 {
            for device in devices { _ = await device.session.refresh(now: now) }
        }
    }

    // MARK: - Two devices

    @Test func whatOneDevicePutsInTheOtherSeesChangesAndTakesOut() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item, "leeks", now: Fixed.start)
        await refresh([phone, pad], now: Fixed.start)
        #expect(await pad.bodies() == ["leeks"])
        try await pad.put(Fixed.item, "two leeks", now: Fixed.day(1))
        await refresh([pad, phone], now: Fixed.day(1))
        #expect(await phone.bodies() == ["two leeks"])
        try await phone.session.remove(.justYou, item: Fixed.item, now: Fixed.day(2))
        await refresh([phone, pad], now: Fixed.day(2))
        #expect(await pad.bodies().isEmpty)
        // Quiet once everything is known: nothing more is written by anybody.
        await phone.carrier.forgetCalls()
        await pad.carrier.forgetCalls()
        await refresh([phone, pad], now: Fixed.day(3))
        #expect(await phone.carrier.calls == ["fetch", "settle", "fetch", "settle"])
        #expect(await pad.carrier.calls == ["fetch", "settle", "fetch", "settle"])
    }

    @Test func twoDevicesThatEditedOneItemApartCollideMergeAndAgree() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item, "first", now: Fixed.start)
        await refresh([phone, pad], now: Fixed.start)
        try await phone.put(Fixed.item, "phone", now: Fixed.day(1))
        try await pad.put(Fixed.item, "pad", now: Fixed.day(1, 5))
        // Both write without reading first, so the second save meets the first one's copy.
        _ = await pad.session.send(now: Fixed.day(1, 10))
        let report = await phone.session.send(now: Fixed.day(1, 10))
        #expect(report.recordsSaved == 0 && report.reading.rowsTaken == 1, "the older edit gives way")
        #expect(await phone.bodies() == ["pad"])
        try await phone.put(Fixed.item, "phone again", now: Fixed.day(1, 20))
        try await pad.put(Fixed.item(1), "other", now: Fixed.day(1, 20))
        await refresh([pad, phone], now: Fixed.day(1, 30))
        #expect(await phone.bodies() == ["other", "phone again"])
        #expect(await pad.bodies() == ["other", "phone again"])
    }

    @Test func theNewerOfTwoCollidingEditsIsWrittenInTheSameCall() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        await refresh([phone, pad], now: Fixed.start)
        try await pad.put(Fixed.item, "pad", now: Fixed.day(1))
        try await phone.put(Fixed.item, "phone", now: Fixed.day(1, 5))
        _ = await pad.session.send(now: Fixed.day(1, 10))
        let report = await phone.session.send(now: Fixed.day(1, 10))
        #expect(report.recordsSaved == 1 && report.saveFailure == nil)
        _ = await pad.session.refresh(now: Fixed.day(1, 20))
        #expect(await pad.bodies() == ["phone"])
    }

    @Test func aListKeptForMonthsWithSyncOffMergesWhenItIsTurnedOn() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud, isOn: false)
        try await phone.put(Fixed.item(1), "phone's", now: Fixed.start)
        try await pad.put(Fixed.item(2), "pad's, never sent", now: Fixed.start)
        _ = await phone.session.refresh(now: Fixed.start)
        #expect(await pad.session.refresh(now: Fixed.start) == HouseholdDrawerReport())
        #expect(await pad.carrier.calls.isEmpty, "off: nothing is asked of iCloud")
        try await pad.put(Fixed.item(3), "edited off", now: Fixed.day(90))
        await pad.session.setOn(true)
        _ = await pad.session.refresh(now: Fixed.day(150))
        _ = await phone.session.refresh(now: Fixed.day(150))
        #expect(await pad.bodies() == ["phone's", "pad's, never sent", "edited off"])
        // The phone was shut as long, so its first reading is whole, and its own line is still there.
        #expect(await phone.bodies() == ["phone's", "pad's, never sent", "edited off"])
    }

    @Test func syncSwitchedOffForMonthsAfterItWasOnBringsNothingRemovedBack() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        for number in 1 ... 2 { try await phone.put(Fixed.item(number), "\(number)", now: Fixed.start) }
        await refresh([phone, pad], now: Fixed.start)
        await pad.session.setOn(false)
        try await pad.put(Fixed.item(3), "made while off", now: Fixed.day(5))
        try await pad.session.remove(.justYou, item: Fixed.item(2), now: Fixed.day(5))
        try await phone.session.remove(.justYou, item: Fixed.item(1), now: Fixed.day(10))
        for day in stride(from: 10.0, through: 100, by: 15) { _ = await phone.session.refresh(now: Fixed.day(day)) }
        #expect(await !cloud.names(.drawer).contains(name(.justYou, Fixed.item(1))), "its 60 days are over")
        await pad.session.setOn(true)
        try await pad.session.mayMakeAgain()
        await refresh([pad, phone], now: Fixed.day(101))
        #expect(await pad.bodies() == ["made while off"])
        #expect(await phone.bodies() == ["made while off"])
    }

    @Test func aDeviceShutForMonthsWritesNothingFirstAndBringsNothingBack() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item, "eaten long ago", now: Fixed.start)
        await refresh([phone, pad], now: Fixed.start)
        try await phone.session.remove(.justYou, item: Fixed.item, now: Fixed.day(1))
        for day in stride(from: 1.0, through: 70, by: 10) { _ = await phone.session.refresh(now: Fixed.day(day)) }
        #expect(await cloud.names(.drawer).isEmpty)
        try pad.restart()
        await pad.carrier.setUnreachable(true)
        #expect(await pad.session.send(now: Fixed.day(80)).recordsSaved == 0)
        _ = await pad.session.refresh(now: Fixed.day(80))
        #expect(await !pad.carrier.calls.suffix(3).contains("save"))
        await pad.carrier.setUnreachable(false)
        let report = await pad.session.refresh(now: Fixed.day(80))
        #expect(await pad.carrier.plans.last?.needsEverything == true)
        #expect(report.reading.rowsForgotten == 1)
        #expect(await pad.bodies().isEmpty)
        #expect(await cloud.names(.drawer).isEmpty)
    }

    @Test func aDeviceWhoseClockIsAYearAheadNeitherWinsNorIsLostNorMovesTheOthersClock() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        await refresh([phone], now: Fixed.start)
        await refresh([pad], now: Fixed.day(365))
        try await pad.put(Fixed.item, "from next year", now: Fixed.day(365))
        _ = await pad.session.refresh(now: Fixed.day(365))
        let report = await phone.session.refresh(now: Fixed.start)
        #expect(report.reading.rowsHeld == 1)
        try await phone.put(Fixed.item, "today", now: Fixed.start)
        _ = await phone.session.refresh(now: Fixed.day(0, 60))
        #expect(await phone.bodies() == ["today"])
        #expect(await phone.session.drawer.clock.latest.date < Fixed.day(1))
        // Its own record is still what the zone holds, and the phone's other rows go on as usual.
        try await phone.put(Fixed.item(1), "fine", now: Fixed.day(1))
        _ = await phone.session.refresh(now: Fixed.day(1))
        #expect(await cloud.names(.drawer).count == 2)
        for day in stride(from: 30.0, through: 364.5, by: 30) { _ = await phone.session.refresh(now: Fixed.day(day)) }
        _ = await phone.session.refresh(now: Fixed.day(364.5))
        #expect(await phone.bodies() == ["fine", "from next year"])
    }

    @Test func aDrawerDeletedOnOneDeviceStaysOnTheOtherUntilItIsMadeAgain() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item(1), "phone's", now: Fixed.start)
        try await pad.put(Fixed.item(2), "pad's", now: Fixed.start)
        await refresh([phone, pad], now: Fixed.start)
        await cloud.delete(.drawer)
        await phone.session.setOn(false)
        let report = await pad.session.refresh(now: Fixed.day(1))
        #expect(report.hasRead && report.recordsSaved == 0)
        #expect(await pad.bodies() == ["phone's", "pad's"])
        try await pad.put(Fixed.item(3), "waits", now: Fixed.day(1))
        #expect(await pad.session.refresh(now: Fixed.day(1)).recordsSaved == 0)
        #expect(await !cloud.holds(.drawer), "a drawer that is gone is not made again by itself")
        // The person turns sync on again on the phone.
        await phone.session.setOn(true)
        try await phone.session.mayMakeAgain()
        #expect(await phone.session.refresh(now: Fixed.day(2)).recordsSaved == 2)
        await refresh([pad, phone], now: Fixed.day(2))
        #expect(await pad.bodies() == ["phone's", "pad's", "waits"])
        #expect(await phone.bodies() == ["phone's", "pad's", "waits"])
    }

    @Test func whoIsBlockedIsMadeAgainByItselfWhileTheShelfIsThereAndTheDrawerIsNot() async throws {
        for (zone, kind) in [(HouseholdDrawerZone.blocks, HouseholdKnownDrawerKind.block), (.drawer, .justYou)] {
            let cloud = HouseholdDrawerFakeCloud()
            let device = try HouseholdDrawerDevice(cloud, zone: zone, isOn: true, makesGoneZoneAgain: zone == .blocks)
            try await device.put(Fixed.item, "", kind, now: Fixed.start)
            _ = await device.session.refresh(now: Fixed.start)
            await cloud.delete(zone)
            _ = await device.session.refresh(now: Fixed.day(1))
            #expect(await cloud.names(zone) == (zone == .blocks ? [name(kind)] : []))
        }
    }

    // MARK: - What is read

    @Test func hasReadSaysThatTheZoneAnsweredOrThatThereIsNoneAndNothingElse() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let device = try HouseholdDrawerDevice(cloud, zone: .blocks, isOn: false)
        #expect(await !device.session.hasRead)
        await device.carrier.setUnreachable(true)
        #expect(await !device.session.refresh(now: Fixed.start).hasRead)
        #expect(await !device.session.hasRead)
        await device.carrier.setUnreachable(false)
        #expect(await device.session.refresh(now: Fixed.start).hasRead, "none, so a first newcomer can be let in")
        #expect(await device.session.hasRead)
        try await device.put(Fixed.item, "", .block, now: Fixed.start)
        _ = await device.session.refresh(now: Fixed.start)
        #expect(await device.session.hasRead)
        device.gate.close()
        _ = await device.session.refresh(now: Fixed.start)
        #expect(await !device.session.hasRead, "told not to run is not read")
        device.gate.open()
        _ = await device.session.refresh(now: Fixed.start)
        // Each refresh answers for itself: an earlier reading does not count for this one.
        await device.carrier.setUnreachable(true)
        _ = await device.session.refresh(now: Fixed.day(1))
        #expect(await !device.session.hasRead)
        await device.carrier.setUnreachable(false)
        device.gate.close()
        _ = await device.session.refresh(now: Fixed.day(1))
        #expect(await !device.session.hasRead)
        device.gate.open()
        _ = await device.session.refresh(now: Fixed.day(1))
        #expect(await device.session.hasRead)
        await cloud.delete(.blocks)
        #expect(await device.session.refresh(now: Fixed.day(1)).hasRead, "Apple said it is not there")
    }

    @Test func aFirstReadingAndOneAfterARestartWithSomethingWaitingAreOfEverything() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let device = try HouseholdDrawerDevice(cloud)
        await cloud.make(.drawer)
        await cloud.force(Fixed.sealed(Fixed.row(at: Fixed.day(3), body: "ahead")), zone: .drawer)
        _ = await device.session.refresh(now: Fixed.start)
        _ = await device.session.refresh(now: Fixed.start)
        #expect(await device.carrier.plans.map(\.needsEverything) == [true, false])
        try device.restart()
        _ = await device.session.refresh(now: Fixed.day(1))
        #expect(await device.carrier.plans.last?.needsEverything == true)
        _ = await device.session.refresh(now: Fixed.day(2.5))
        #expect(await device.bodies() == ["ahead"])
        #expect(await device.carrier.plans.last?.ownAccess == Data("way-in".utf8))
        #expect(await device.carrier.plans.last?.ownZones == Fixed.zones)
    }

    // MARK: - Told not to run

    @Test func everyCallToTheCarrierAndEveryWriteIsAskedForFirst() async throws {
        // Closes the gate after 0, 1, 2 ... questions.
        var reached: Set<[String]> = []
        for allowed in 0 ..< 14 {
            let cloud = HouseholdDrawerFakeCloud()
            let device = try HouseholdDrawerDevice(cloud)
            try await device.put(Fixed.item, "x", now: Fixed.start)
            let log = HouseholdDrawerEventLog()
            let gate = HouseholdDrawerGate(allowing: allowed, log: log)
            device.store.setLog(log)
            await device.carrier.setLog(log)
            let drawer = try HouseholdDrawer.stored(in: device.store, sealer: Fixed.sealer(), isOn: true)
            let session = HouseholdDrawerSession(drawer: drawer, carrier: device.carrier, store: device.store, parts: {
                HouseholdDrawerParts(ownZones: Fixed.zones)
            }, mayRun: { gate.mayRun })
            _ = await session.refresh(now: Fixed.start)
            var done: [String] = []
            var isAllowed = false
            for event in log.events {
                if event == "yes" || event == "no" {
                    isAllowed = event == "yes"
                } else {
                    #expect(isAllowed, "\(event) after \(done), \(allowed) allowed: \(log.events)")
                    isAllowed = false
                    done.append(event)
                }
            }
            reached.insert(done)
        }
        let all = ["fetch", "write down", "settle", "save", "write down"]
        #expect(reached == Set((0 ... all.count).map { Array(all.prefix($0)) }), "and it was stopped between any two")
    }

    @Test func aZoneThatCouldNotBeReachedIsNotWrittenTo() async throws {
        let device = try HouseholdDrawerDevice(HouseholdDrawerFakeCloud())
        _ = await device.session.refresh(now: Fixed.start)
        try await device.put(Fixed.item, "x", now: Fixed.start)
        await device.carrier.setUnreachable(true)
        await device.carrier.forgetCalls()
        _ = await device.session.refresh(now: Fixed.start)
        #expect(await device.carrier.calls == ["fetch"])
    }

    @Test func toldToStopWhileItReadsItTakesNothingInAndTheCarrierHandsItOverAgain() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        await refresh([phone, pad], now: Fixed.start)
        try await phone.put(Fixed.item, "leeks", now: Fixed.start)
        await refresh([phone], now: Fixed.start)
        try await pad.put(Fixed.item(1), "salt", now: Fixed.start)
        let writes = pad.store.writeCount
        let gate = pad.gate
        await pad.carrier.setDuringFetch { gate.close() }
        await pad.carrier.forgetCalls()
        _ = await pad.session.refresh(now: Fixed.day(1))
        #expect(await pad.carrier.calls == ["fetch"])
        #expect(pad.store.writeCount == writes)
        #expect(await pad.bodies() == ["salt"])
        await #expect(throws: HouseholdDrawerError.notNow) { try await pad.put(Fixed.item, "no", now: Fixed.day(1)) }
        await pad.carrier.setDuringFetch(nil)
        gate.open()
        _ = await pad.session.refresh(now: Fixed.day(1))
        #expect(await pad.bodies() == ["salt", "leeks"])
    }

    @Test func syncSwitchedOffWhileItReadsTakesNothingInAndWritesNothing() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item, "leeks", now: Fixed.start)
        await refresh([phone], now: Fixed.start)
        try await pad.put(Fixed.item(1), "salt", now: Fixed.start)
        let session = pad.session
        await pad.carrier.setDuringFetch { await session.setOn(false) }
        _ = await pad.session.refresh(now: Fixed.start)
        #expect(await pad.carrier.calls == ["fetch"])
        #expect(await pad.bodies() == ["salt"])
    }

    @Test func withNoHouseholdToAskWithNothingRuns() async throws {
        let carrier = HouseholdDrawerFakeCarrier(cloud: HouseholdDrawerFakeCloud())
        let session = HouseholdDrawerSession(drawer: HouseholdDrawer(sealer: Fixed.sealer(), isOn: true), carrier: carrier,
                                             store: HouseholdDrawerMemoryStore(), parts: { nil })
        #expect(await session.refresh(now: Fixed.start) == HouseholdDrawerReport())
        #expect(await session.send(now: Fixed.start) == HouseholdDrawerReport())
        #expect(await carrier.calls.isEmpty)
    }

    @Test func aSecondCallWhileOneIsAtWorkReturnsAtOnceAndSettlesNothing() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let device = try HouseholdDrawerDevice(cloud)
        let session = device.session
        let box = HouseholdDrawerReportBox()
        await device.carrier.setDuringFetch {
            box.add(await session.refresh(now: Fixed.start))
            box.add(await session.send(now: Fixed.start))
        }
        let report = await session.refresh(now: Fixed.start)
        #expect(report.ran && !report.wasBusy)
        #expect(box.reports.map(\.wasBusy) == [true, true] && box.reports.allSatisfy { !$0.ran })
        #expect(await device.carrier.calls == ["fetch", "settle"])
    }

    // MARK: - Written down before it is settled

    @Test func nothingIsSettledThatIsNotWrittenDown() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        try await phone.put(Fixed.item, "leeks", now: Fixed.start)
        await refresh([phone], now: Fixed.start)
        _ = await pad.session.refresh(now: Fixed.start)
        try await phone.put(Fixed.item, "two leeks", now: Fixed.day(1))
        await refresh([phone], now: Fixed.day(1))
        // Locked in the middle of it: what was read is shown, and lost with the process.
        pad.store.setLocked(true)
        await pad.carrier.forgetCalls()
        let report = await pad.session.refresh(now: Fixed.day(1))
        #expect(!report.isWrittenDown)
        #expect(await pad.carrier.calls == ["fetch"])
        #expect(await pad.bodies() == ["two leeks"])
        pad.store.setLocked(false)
        try pad.restart()
        #expect(await pad.bodies() == ["leeks"])
        #expect(await pad.session.refresh(now: Fixed.day(1)).isWrittenDown)
        #expect(await pad.bodies() == ["two leeks"])
    }

    @Test func aSaveWhoseAnswerWasLostIsFoundInTheZoneAndNotWrittenTwice() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let device = try HouseholdDrawerDevice(cloud)
        try await device.put(Fixed.item, "leeks", now: Fixed.start)
        await device.carrier.setLosesOutcomes(true)
        let lost = await device.session.refresh(now: Fixed.start)
        #expect(lost.saveFailure == .unreachable && lost.recordsSaved == 0)
        #expect(await cloud.names(.drawer).count == 1)
        await device.carrier.setLosesOutcomes(false)
        try device.restart()
        // Sent again without reading first: the zone's copy is its own, so that is the end of it.
        let sent = await device.session.send(now: Fixed.start)
        #expect(sent.recordsSaved == 0)
        #expect(await device.session.drawer.pending.isEmpty)
        await device.carrier.forgetCalls()
        _ = await device.session.refresh(now: Fixed.start)
        #expect(await device.carrier.calls == ["fetch", "settle"])
    }

    @Test func editsAreWrittenDownAtOnceAndSentAfterARestart() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let device = try HouseholdDrawerDevice(cloud)
        try await device.put(Fixed.item, "leeks", now: Fixed.start)
        try await device.put(Fixed.item(1), "salt", now: Fixed.start)
        try await device.session.remove(.justYou, item: Fixed.item(1), now: Fixed.start)
        try device.restart()
        #expect(await device.bodies() == ["leeks"])
        #expect(await device.session.send(now: Fixed.start).recordsSaved == 0, "the zone was never asked about")
        #expect(await device.session.refresh(now: Fixed.start).recordsSaved == 2)
        #expect(await cloud.names(.drawer).count == 2)
    }

    @Test func aCallIsBoundedHoweverOftenTheZoneRefuses() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let device = try HouseholdDrawerDevice(cloud)
        for number in 0 ..< 3 { try await device.put(Fixed.item(number), "x", now: Fixed.start) }
        await device.carrier.setRefusesEverything(true)
        // Every save is refused with another copy that does not open, so every try is made again.
        let report = await device.session.refresh(now: Fixed.start)
        #expect(report.recordsSaved == 0 && report.reading.recordsRefused == 24)
        #expect(await device.carrier.calls.filter { $0 == "save" }.count == 8)
        #expect(await device.bodies() == ["x", "x", "x"])
    }

    @Test func aFullDrawerGoesUpInBatchesInOneCall() async throws {
        let cloud = HouseholdDrawerFakeCloud()
        let phone = try HouseholdDrawerDevice(cloud)
        let pad = try HouseholdDrawerDevice(cloud)
        for number in 0 ..< HouseholdDrawer.maxRows {
            try await phone.put(Fixed.item(number), "\(number)", now: Fixed.start)
        }
        #expect(await phone.session.refresh(now: Fixed.start).recordsSaved == HouseholdDrawer.maxRows)
        #expect(await phone.carrier.savedCounts == Array(repeating: 100, count: HouseholdDrawer.maxRows / 100))
        #expect(await pad.session.refresh(now: Fixed.start).reading.rowsTaken == HouseholdDrawer.maxRows)
        #expect(await pad.carrier.savedCounts.isEmpty)
    }
}

/// Reports gathered from inside a carrier's call.
final class HouseholdDrawerReportBox: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: [HouseholdDrawerReport] = []

    var reports: [HouseholdDrawerReport] {
        lock.lock()
        defer { lock.unlock() }
        return kept
    }

    func add(_ report: HouseholdDrawerReport) {
        lock.lock()
        kept.append(report)
        lock.unlock()
    }
}
