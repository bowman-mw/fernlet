// HouseholdCloudSavingTests.swift
// How the carrier writes to a person's own shelf, and the person's private zones.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

// MARK: - The shelf

@Suite struct HouseholdCloudSavingTests {
    private func shelf(_ settings: HouseholdCloudSettings = HouseholdCloudSettings(),
                       icloud: @escaping @Sendable (inout HouseholdFakeSettings) -> Void = { _ in }) async -> (home: CarrierHome, rae: CarrierDevice) {
        let home = await CarrierHome(settings, icloud: icloud)
        let rae = await home.device("rae-phone", 1)
        await rae.read()
        await home.cloud.clearLog()
        return (home, rae)
    }

    private func records(_ numbers: ClosedRange<Int>, bytes: Int = 10) -> [HouseholdSealedRecord] {
        numbers.map { HouseholdSealedRecord(name: CarrierHome.name($0), payload: Data(repeating: UInt8($0 % 251), count: bytes)) }
    }

    private func saves(_ home: CarrierHome, _ device: CarrierDevice) async -> [[String]] {
        await home.cloud.log(of: device.label).filter { $0.call == .save && !$0.names.isEmpty }.map(\.names)
    }

    @Test func whatWasSavedComesBackWithItsMarkAndAsItWasSent() async throws {
        let (home, rae) = await shelf()
        let sent = CarrierHome.record(1, "soup", photo: "photo", way: true)
        let outcome = await rae.transport.save([sent], removing: [])
        let saved = try #require(outcome.saved.first)
        let stored = try #require(await home.cloud.record(sent.name, in: rae.shelf))
        #expect(outcome.saved.count == 1 && outcome.conflicts.isEmpty && outcome.removedNames.isEmpty && outcome.failure == nil)
        #expect(saved.name == sent.name && saved.payload == sent.payload && saved.photo == sent.photo)
        #expect(saved.changeTag == stored.changeTag)
        #expect(stored.payload == sent.payload && stored.photo == sent.photo)
    }

    @Test func aRecordIsReplacedOnlyOverTheCopyItsMarkNames() async throws {
        let (home, rae) = await shelf()
        let first = try #require(await rae.transport.save([CarrierHome.record(1, "one")], removing: []).saved.first)
        let second = try #require(await rae.transport.save([CarrierHome.record(1, "two", tag: first.changeTag)], removing: []).saved.first)
        #expect(second.changeTag != first.changeTag)
        // A stale mark, and none.
        for tag in [first.changeTag, nil] {
            let outcome = await rae.transport.save([CarrierHome.record(1, "three", tag: tag)], removing: [])
            #expect(outcome.saved.isEmpty && outcome.failure == nil)
            #expect(outcome.conflicts.map(\.payload) == [Data("two".utf8)])
            #expect(outcome.conflicts.first?.changeTag == second.changeTag)
        }
        #expect(await home.cloud.record(CarrierHome.name(1), in: rae.shelf)?.payload == Data("two".utf8))
    }

    @Test func aConflictHandsBackTheShelfsCopyWithItsPhotoAndTheRestGoesUp() async throws {
        let (home, rae) = await shelf()
        let pad = await home.device("rae-pad", 1)
        await pad.read()
        _ = await pad.transport.save([CarrierHome.record(1, "pad's", photo: "pad's photo")], removing: [])
        let outcome = await rae.transport.save([CarrierHome.record(1, "phone's"), CarrierHome.record(2, "other")], removing: [])
        let copy = try #require(outcome.conflicts.first)
        #expect(copy.payload == Data("pad's".utf8) && copy.photo == Data("pad's photo".utf8))
        #expect(outcome.saved.map(\.name) == [CarrierHome.name(2)])
        // Merged and saved over it.
        let again = await rae.transport.save([CarrierHome.record(1, "merged", tag: copy.changeTag)], removing: [])
        #expect(again.saved.count == 1)
        #expect(await home.cloud.record(CarrierHome.name(1), in: rae.shelf)?.payload == Data("merged".utf8))
    }

    @Test func aCopyThatIsNoLongerThereIsInNoListAndTheNextReadingSaysSo() async throws {
        let (home, rae) = await shelf()
        let first = try #require(await rae.transport.save([CarrierHome.record(1, "one")], removing: []).saved.first)
        await rae.read()
        await home.cloud.forceDeleteRecord(CarrierHome.name(1), in: rae.shelf)
        let outcome = await rae.transport.save([CarrierHome.record(1, "two", tag: first.changeTag), CarrierHome.record(2, "b")], removing: [])
        #expect(outcome.saved.map(\.name) == [CarrierHome.name(2)])
        #expect(outcome.conflicts.isEmpty && outcome.failure == nil)
        #expect(await rae.read().own.removedNumbers == [1])
        #expect(await rae.transport.save([CarrierHome.record(1, "two")], removing: []).saved.count == 1)
    }

    @Test func savesGoUpByTheHundred() async {
        let (home, rae) = await shelf()
        let outcome = await rae.transport.save(records(1 ... 250), removing: [])
        #expect(outcome.saved.count == 250 && outcome.failure == nil)
        #expect(await saves(home, rae).map(\.count) == [100, 100, 50])
    }

    @Test func savesGoUpByTheMegabyte() async {
        let (home, rae) = await shelf()
        let outcome = await rae.transport.save(records(1 ... 10, bytes: HouseholdCloudLimits.maxPayloadBytes), removing: [])
        #expect(outcome.saved.count == 10 && outcome.failure == nil)
        #expect(await saves(home, rae).map(\.count) == [4, 4, 2])
    }

    @Test func removalsGoUpByTheHundredAfterTheSaves() async {
        let (home, rae) = await shelf()
        _ = await rae.transport.save(records(1 ... 150), removing: [])
        await home.cloud.clearLog()
        let outcome = await rae.transport.save(records(200 ... 201), removing: (1 ... 150).map(CarrierHome.name))
        #expect(outcome.saved.count == 2 && outcome.removedNames.count == 150)
        let log = await home.cloud.log(of: rae.label).filter { $0.call == .save }
        #expect(log.map(\.names.count) == [2, 0, 0] && log.map(\.removed.count) == [0, 100, 50])
        #expect(await home.cloud.records(in: rae.shelf).count == 3)
    }

    @Test func nothingToSaveAsksForNothingButTheAccount() async {
        let (home, rae) = await shelf()
        #expect(await rae.transport.save([], removing: []) == HouseholdSaveOutcome())
        #expect(await home.cloud.log(of: rae.label).filter { $0.call != .account }.isEmpty)
    }

    @Test func aRequestThatIsTooLargeIsHalvedUntilItIsNot() async {
        let (home, rae) = await shelf { $0.countLimit = 30 }
        let outcome = await rae.transport.save(records(1 ... 120), removing: [])
        #expect(outcome.saved.count == 120 && outcome.failure == nil)
        #expect(Set(outcome.saved.map(\.name)).count == 120)
        #expect(await home.cloud.records(in: rae.shelf).count == 121)
    }

    @Test func aRequestThatTakesOnlyOneRecordAtATimeStillGetsEveryRecordUp() async {
        let (_, rae) = await shelf { $0.countLimit = 1 }
        let outcome = await rae.transport.save(records(1 ... 37), removing: [CarrierHome.name(99)])
        #expect(outcome.saved.count == 37 && outcome.failure == nil && outcome.removedNames.count == 1)
    }

    @Test func aRecordThatIsTooLargeByItselfEndsAndDoesNotGoOnForEver() async {
        let (home, rae) = await shelf { $0.byteLimit = 5 }
        let outcome = await rae.transport.save(records(1 ... 4), removing: [])
        #expect(outcome.saved.isEmpty && outcome.failure == .unreachable)
        #expect(await saves(home, rae).count <= 8)
    }

    @Test func aSaveThatLandedWithoutAnAnswerIsNeitherDoubledNorLost() async throws {
        let (home, rae) = await shelf()
        await home.cloud.loseAnswers(next: 1, from: rae.label)
        let sent = [CarrierHome.record(1, "soup", photo: "photo"), CarrierHome.record(2, "bread")]
        let lost = await rae.transport.save(sent, removing: [])
        #expect(lost.saved.isEmpty && lost.failure == .unreachable)
        let again = await rae.transport.save(sent, removing: [])
        // They are there, and the copies handed back are the ones that were sent.
        #expect(again.failure == nil)
        #expect(again.conflicts.map(\.payload) == sent.map(\.payload) && again.conflicts.first?.photo == sent[0].photo)
        let edited = await rae.transport.save([CarrierHome.record(1, "edited", tag: again.conflicts.first?.changeTag)], removing: [])
        #expect(edited.saved.count == 1)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == [CarrierHome.name(1), CarrierHome.name(2), "birth"])
        let texts = await rae.read().own.texts
        #expect(Set(texts) == ["edited", "bread"] && texts.count == 2)
    }

    @Test func aRemovalThatLandedWithoutAnAnswerIsDoneByTheNext() async {
        let (home, rae) = await shelf()
        _ = await rae.transport.save(records(1 ... 2), removing: [])
        await home.cloud.loseAnswers(next: 1, from: rae.label)
        #expect(await rae.transport.save([], removing: [CarrierHome.name(1)]).failure == .unreachable)
        let again = await rae.transport.save([], removing: [CarrierHome.name(1)])
        #expect(again.removedNames == [CarrierHome.name(1)] && again.failure == nil)
    }

    @Test func aSaveStoppedPartOfTheWayKeepsWhatWentUp() async {
        let (home, rae) = await shelf()
        await home.cloud.before(.save, on: rae.label) {}
        let cloud = home.cloud
        await cloud.before(.save, on: rae.label) { await cloud.stopNextSave(after: 30, with: .unreachable) }
        let outcome = await rae.transport.save(records(1 ... 250), removing: [CarrierHome.name(300)])
        #expect(outcome.saved.count == 130 && outcome.failure == .unreachable && outcome.removedNames.isEmpty)
        // Nothing after the failure is tried.
        #expect(await saves(home, rae).count == 2)
    }

    @Test func removalsGoThroughAlsoWhenTheStorageIsFull() async {
        let (home, rae) = await shelf()
        _ = await rae.transport.save(records(1 ... 3), removing: [])
        await home.cloud.setFull(rae.account, true)
        let outcome = await rae.transport.save(records(10 ... 11), removing: [CarrierHome.name(1), CarrierHome.name(2)])
        #expect(outcome.saved.isEmpty && outcome.failure == .storageFull)
        #expect(outcome.removedNames == [CarrierHome.name(1), CarrierHome.name(2)])
        #expect(await rae.transport.health.waiting == .storageFull)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == [CarrierHome.name(3), "birth"])
        await home.cloud.setFull(rae.account, false)
        #expect(await rae.transport.save(records(10 ... 11), removing: []).failure == nil)
    }

    @Test func aPauseIsWaitedOutAndNothingIsAskedMeanwhile() async {
        let (home, rae) = await shelf()
        await home.cloud.pauseNext(1, seconds: 120, from: rae.label)
        // The account is asked first and is not a request that can be paused.
        #expect(await rae.transport.save(records(1 ... 2), removing: []).failure == .retryAfter(seconds: 120))
        await home.cloud.clearLog()
        await home.advance(20)
        #expect(await rae.transport.save(records(1 ... 2), removing: []) == HouseholdSaveOutcome(failure: .retryAfter(seconds: 100)))
        #expect(await rae.read().own.state == .unreachable)
        await rae.transport.arrange(rae.plan(readers: [HouseholdShelfPeer(member: CarrierHome.member(2), access: Data([1]))]))
        #expect(await rae.transport.prepareShelf(rae.zones) == nil)
        let drawerPlan = HouseholdDrawerPlan(ownZones: rae.zones)
        #expect(await rae.transport.fetchDrawer(.drawer, plan: drawerPlan).state == .unreachable)
        let drawer = await rae.transport.saveDrawer([HouseholdSealedDrawerRecord(name: CarrierHome.name(1), payload: Data([1]))], removing: [],
                                                    zone: .drawer, plan: drawerPlan)
        #expect(drawer.failure == .retryAfter(seconds: 100))
        await home.advance(99.5)
        #expect(await rae.transport.save(records(1 ... 2), removing: []).saved.isEmpty)
        #expect(await home.cloud.log(of: rae.label).isEmpty)
        #expect(await rae.transport.health.waiting == .paused)
        await home.advance(0.5)
        #expect(await rae.transport.save(records(1 ... 2), removing: []).saved.count == 2)
    }

    @Test func aPauseAskedForWhileReadingStopsTheRestOfTheReading() async {
        for call in [HouseholdFakeCall.sharedZoneChanges, .page, .ownZoneNames, .join] {
            let home = await CarrierHome()
            let rae = await home.device("rae-phone", 1)
            var others: [HouseholdShelfPeer] = []
            for number in 2 ... 4 {
                let other = await home.device("phone-\(number)", number)
                await other.read()
                others.append(await other.peer())
            }
            if call == .page || call == .join { await rae.read() }
            await home.cloud.clearLog()
            await home.cloud.answer(.pause(seconds: 60), next: 1, to: call, from: rae.label)
            await rae.read(rae.plan(shelves: others))
            let calls = await home.cloud.log(of: rae.label).map(\.call)
            #expect(calls.last == call && calls.filter { $0 == call }.count == 1, "\(call): \(calls.map(\.rawValue))")
        }
    }

    @Test func aPauseLongerThanIsHonouredIsCutAndNoneIsLessThanNothing() async {
        let (home, rae) = await shelf()
        await home.cloud.pauseNext(1, seconds: 1_000_000, from: rae.label)
        #expect(await rae.transport.save(records(1 ... 1), removing: []).failure == .retryAfter(seconds: HouseholdCloudLimits.maxPause))
        await home.advance(HouseholdCloudLimits.maxPause)
        await home.cloud.pauseNext(1, seconds: -5, from: rae.label)
        #expect(await rae.transport.save(records(1 ... 1), removing: []).failure == .retryAfter(seconds: 0))
        #expect(await rae.transport.save(records(1 ... 1), removing: []).saved.count == 1)
    }

    @Test func aShelfThatWentIsSaidAndNothingMoreIsSentToIt() async {
        let (home, rae) = await shelf()
        await home.cloud.forceDeleteZone(rae.shelf, reason: .purged)
        let outcome = await rae.transport.save(records(1 ... 250), removing: [CarrierHome.name(300)])
        #expect(outcome == HouseholdSaveOutcome(failure: .shelfGone))
        #expect(await saves(home, rae).count == 1)
        await home.cloud.clearLog()
        #expect(await rae.transport.save(records(1 ... 2), removing: []).failure == .shelfGone)
        #expect(await rae.restarted().transport.save(records(1 ... 2), removing: []).failure == .shelfGone)
        #expect(await saves(home, rae).isEmpty)
    }

    @Test func nothingIsSavedBeforeThereIsAShelf() async {
        let home = await CarrierHome()
        let rae = await home.device("rae-phone", 1)
        #expect(await rae.transport.save(records(1 ... 1), removing: []).failure == .unreachable)
        #expect(await home.cloud.zones(of: rae.account).isEmpty)
        #expect(await home.cloud.log(of: rae.label).filter { carrierWrites.contains($0.call) }.isEmpty)
    }

    @Test func namesThatAreNotTheCoresAreNeitherSavedNorRemoved() async {
        let (home, rae) = await shelf()
        let good = CarrierHome.name(1)
        let bad = ["", "birth", "clock-1", "cloudkit.zoneshare", String(good.dropLast()), good + "0", String(good.dropLast()) + "A", String(good.dropLast()) + "g",
                   String(good.dropLast()) + "\u{e9}", String(repeating: "_", count: 64)]
        let outcome = await rae.transport.save((bad + [good]).map { HouseholdSealedRecord(name: $0, payload: Data([1])) }, removing: bad)
        #expect(outcome.saved.map(\.name) == [good] && outcome.removedNames.isEmpty && outcome.failure == nil)
        #expect(await home.cloud.records(in: rae.shelf).map(\.name) == [good, "birth"])
        #expect(await home.cloud.log(of: rae.label).flatMap { $0.names + $0.removed } == [good])
    }

    @Test func everyFailureIsOneTheCoreKnowsAndWhatWentUpIsKept() async {
        let expected: [(HouseholdCloudError, HouseholdSaveFailure)] = [
            (.unreachable, .unreachable), (.pause(seconds: 7), .retryAfter(seconds: 7)), (.noAccount, .unreachable), (.restricted, .unreachable),
            (.storageFull, .storageFull), (.zoneLost(.missing), .shelfGone), (.zoneLost(.purged), .shelfGone), (.notFound, .unreachable),
            (.positionExpired, .unreachable), (.changedOnServer, .unreachable), (.refused(code: 15), .unreachable),
        ]
        for (error, failure) in expected {
            let (home, rae) = await shelf()
            await home.cloud.before(.save, on: rae.label) {}
            let cloud = home.cloud
            await cloud.before(.save, on: rae.label) { await cloud.answer(error, next: 1, to: .save, from: rae.label) }
            let outcome = await rae.transport.save(records(1 ... 150), removing: [])
            #expect(outcome.saved.count == 100 && outcome.failure == failure, "\(error)")
        }
    }

    @Test func piecesOfWorkDoNotRunIntoEachOther() async {
        let (home, rae) = await shelf()
        await withTaskGroup(of: Void.self) { group in
            for round in 0 ..< 6 {
                group.addTask { _ = await rae.transport.save([CarrierHome.record(round, "row")], removing: []) }
                group.addTask { await rae.read() }
                group.addTask { await rae.transport.arrange(rae.plan()) }
            }
        }
        let result = await rae.read { $0.needsOwnShelfWhole = true }
        #expect(Set(result.own.numbers + result.own.earlierNumbers) == Set(0 ..< 6))
        // Between one piece's account and its last request there is nobody else's.
        let calls = await home.cloud.log(of: rae.label).map(\.call)
        #expect(calls.filter { $0 == .account }.count >= 13)
        for (index, call) in calls.enumerated() where call == .save { #expect(calls[index - 1] == .account) }
    }
}

// MARK: - The private zones

@Suite struct HouseholdCloudDrawerTests {
    private func start() async -> (home: CarrierHome, phone: CarrierDevice, pad: CarrierDevice) {
        let home = await CarrierHome()
        return (home, await home.device("rae-phone", 1), await home.device("rae-pad", 1))
    }

    private func plan(_ device: CarrierDevice, everything: Bool = false, again: Bool = false) -> HouseholdDrawerPlan {
        HouseholdDrawerPlan(ownZones: device.zones, needsEverything: everything, mayMakeAgain: again)
    }

    private func row(_ number: Int, _ text: String, tag: String? = nil) -> HouseholdSealedDrawerRecord {
        HouseholdSealedDrawerRecord(name: CarrierHome.name(number), payload: Data(text.utf8), changeTag: tag)
    }

    /// Reads, and says it was written down.
    private func read(_ device: CarrierDevice, _ zone: HouseholdDrawerZone = .drawer, everything: Bool = false) async -> HouseholdDrawerChanges {
        let changes = await device.transport.fetchDrawer(zone, plan: plan(device, everything: everything))
        await device.transport.settleDrawer(zone)
        return changes
    }

    private func names(_ changes: HouseholdDrawerChanges) -> Set<Int> { Set(changes.changed.compactMap { Int($0.name, radix: 16) }) }

    private func save(_ device: CarrierDevice, _ rows: [HouseholdSealedDrawerRecord], removing: [Int] = [], _ zone: HouseholdDrawerZone = .drawer,
                      again: Bool = false) async -> HouseholdDrawerSaveOutcome {
        await device.transport.saveDrawer(rows, removing: removing.map(CarrierHome.name), zone: zone, plan: plan(device, again: again))
    }

    @Test(arguments: HouseholdDrawerZone.allCases) func aZoneNobodyHasSeenIsAbsentAndIsMadeWithItsFirstRecordOnly(zone: HouseholdDrawerZone) async {
        let (home, phone, _) = await start()
        #expect(await read(phone, zone).state == .absent)
        #expect(await save(phone, [], zone).failure == nil)
        #expect(await home.cloud.zones(of: phone.account).isEmpty)
        let outcome = await save(phone, [row(1, "oats")], zone)
        #expect(outcome.saved.map(\.name) == [CarrierHome.name(1)] && outcome.failure == nil)
        let name = zone == .drawer ? phone.zones.drawer : phone.zones.blocks
        #expect(await home.cloud.zones(of: phone.account) == [name])
        #expect(await home.cloud.records(in: HouseholdCloudZone(name: name, owner: phone.account)).map(\.name) == [CarrierHome.name(1), "birth"])
        let changes = await read(phone, zone)
        #expect(changes.state == .readable && changes.isComplete && names(changes) == [1])
    }

    @Test func aZoneThatWasMadeWithoutItsBirthRecordGetsOne() async {
        let (home, phone, _) = await start()
        // The device was stopped between the two.
        let cloud = home.cloud
        await cloud.before(.save, on: phone.label) { await cloud.answer(.unreachable, next: 1, to: .save) }
        #expect(await save(phone, [row(1, "oats")]).failure == .unreachable)
        #expect(await read(phone).state == .readable)
        #expect(await save(phone, [row(1, "oats")]).saved.count == 1)
        #expect(await home.cloud.records(in: phone.drawer).map(\.name) == [CarrierHome.name(1), "birth"])
    }

    @Test func theOtherDeviceFindsItReadsItAndWritesToIt() async {
        let (home, phone, pad) = await start()
        _ = await save(phone, [row(1, "oats")])
        let changes = await read(pad)
        #expect(changes.state == .readable && changes.isComplete && names(changes) == [1])
        #expect(await save(pad, [row(2, "milk")]).saved.count == 1)
        #expect(names(await read(phone)) == [1, 2])
        #expect(await home.cloud.incarnation(of: phone.drawer) == 1)
        // And one that has seen nothing writes into the one that is there.
        let mac = await home.device("rae-mac", 1)
        #expect(await save(mac, [row(3, "jam")]).saved.count == 1)
        #expect(await home.cloud.records(in: phone.drawer).count == 4)
    }

    @Test func onlyWhatIsNewComesNextAndEverythingWhenAskedFor() async {
        let (_, phone, pad) = await start()
        _ = await save(phone, [row(1, "oats"), row(2, "milk")])
        _ = await read(pad)
        _ = await save(phone, [row(3, "jam")], removing: [1])
        let news = await read(pad)
        #expect(names(news) == [3] && news.removedNames == [CarrierHome.name(1)] && !news.isComplete)
        for _ in 0 ..< 2 {
            let all = await read(pad, everything: true)
            #expect(all.isComplete && names(all) == [2, 3])
        }
    }

    @Test func whatWasNotWrittenDownComesAgainAlsoAfterARestart() async {
        let (_, phone, pad) = await start()
        _ = await read(pad)
        _ = await save(phone, [row(1, "oats")])
        for device in [pad, pad, pad.restarted()] {
            #expect(names(await device.transport.fetchDrawer(.drawer, plan: plan(device))) == [1])
        }
        _ = await read(pad)
        #expect(await pad.restarted().transport.fetchDrawer(.drawer, plan: plan(pad)).changed.isEmpty)
    }

    @Test func writingDownTheShelfDoesNotWriteDownTheDrawer() async {
        let (_, phone, pad) = await start()
        await pad.read()
        _ = await save(phone, [row(1, "oats")])
        // The shelf was read, then the drawer; only the shelf's part was written down before the process ended.
        _ = await pad.transport.fetch(pad.plan())
        #expect(names(await pad.transport.fetchDrawer(.drawer, plan: plan(pad))) == [1])
        await pad.transport.settle()
        #expect(names(await pad.restarted().transport.fetchDrawer(.drawer, plan: plan(pad))) == [1])
    }

    @Test func writingDownTheDrawerDoesNotWriteDownTheShelf() async {
        let (home, phone, pad) = await start()
        await pad.read()
        await home.put(1, "a shelf's row", on: pad)
        _ = await save(phone, [row(2, "oats")])
        #expect(await pad.transport.fetch(pad.plan()).own.numbers == [1])
        _ = await read(pad)
        #expect(await pad.restarted().transport.fetch(pad.plan()).own.numbers == [1])
    }

    @Test func aGoneZoneIsToldAndNotMadeAgainUnlessItMayBe() async {
        for reason in [HouseholdCloudLoss.deleted, .purged, .encryptedReset] {
            let (home, start, _) = await start()
            var phone = start
            _ = await save(phone, [row(1, "oats")])
            _ = await read(phone)
            await home.cloud.forceDeleteZone(phone.drawer, reason: reason)
            for round in 0 ..< 3 {
                let changes = await read(phone)
                #expect(changes.state == .gone && changes.changed.isEmpty && changes.removedNames.isEmpty && !changes.isComplete)
                #expect(await save(phone, [row(2, "milk")], removing: [1]).failure == .shelfGone)
                if round == 1 { phone = phone.restarted() }
            }
            #expect(await home.cloud.zones(of: phone.account).isEmpty)
            #expect(await save(phone, [], again: true).failure == nil)
            #expect(await home.cloud.zones(of: phone.account).isEmpty)
            #expect(await save(phone, [row(2, "milk")], again: true).saved.count == 1)
            let after = await read(phone)
            #expect(after.state == .readable && after.isComplete && names(after) == [2])
        }
    }

    @Test(arguments: [true, false]) func oneMadeAgainByTheOtherDeviceIsReadFromItsStart(expires: Bool) async {
        let home = await CarrierHome { $0.remadeZoneExpiresPositions = expires }
        let phone = await home.device("rae-phone", 1), pad = await home.device("rae-pad", 1)
        _ = await save(phone, [row(1, "oats")])
        _ = await read(phone)
        _ = await read(pad)
        await home.cloud.forceDeleteZone(phone.drawer)
        _ = await read(pad)
        _ = await save(pad, [row(2, "milk")], again: true)
        let changes = await read(phone)
        #expect(changes.state == .readable && names(changes) == [2])
    }

    @Test func whatMayPassIsUnreachableAndMakesNothing() async {
        let (home, phone, _) = await start()
        await home.cloud.setOffline(phone.label, true)
        #expect(await read(phone).state == .unreachable)
        #expect(await save(phone, [row(1, "oats")]).failure == .unreachable)
        await home.cloud.setOffline(phone.label, false)
        await home.cloud.setFull(phone.account, true)
        #expect(await save(phone, [row(1, "oats")]).failure == .storageFull)
        await home.cloud.setFull(phone.account, false)
        #expect(await save(phone, [row(1, "oats")]).saved.count == 1)
        await home.cloud.setUnreachable(phone.drawer, true)
        #expect(await read(phone).state == .unreachable)
        await home.cloud.setUnreachable(phone.drawer, false)
        #expect(names(await read(phone)) == [1])
    }

    @Test func aConflictHandsBackTheZonesCopy() async {
        let (_, phone, pad) = await start()
        _ = await save(phone, [row(1, "phone's")])
        let outcome = await save(pad, [row(1, "pad's"), row(2, "milk")])
        #expect(outcome.conflicts.map(\.payload) == [Data("phone's".utf8)])
        #expect(outcome.saved.map(\.name) == [CarrierHome.name(2)])
        #expect(await save(pad, [row(1, "merged", tag: outcome.conflicts.first?.changeTag)]).saved.count == 1)
    }

    @Test func namesThatAreNotTheCoresAreNotWritten() async {
        let (home, phone, _) = await start()
        let bad = [HouseholdSealedDrawerRecord(name: "birth", payload: Data([1])), HouseholdSealedDrawerRecord(name: "x", payload: Data([1]))]
        _ = await phone.transport.saveDrawer(bad + [row(1, "oats")], removing: ["birth"], zone: .drawer, plan: plan(phone))
        #expect(await home.cloud.records(in: phone.drawer).map(\.name) == [CarrierHome.name(1), "birth"])
        #expect(await home.cloud.record("birth", in: phone.drawer)?.payload.isEmpty == true)
    }

    @Test func itIsNeverSharedAndNeverInAnyonesShelf() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        _ = await save(rae, [row(77, "private")])
        _ = await save(rae, [row(78, "blocked")], .blocks)
        await home.advance(601)
        await rae.transport.arrange(rae.plan(readers: [await sam.peer()]))
        await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = true }
        let result = await sam.read(shelves: [await rae.peer()]) { $0.needsEverything = true }
        #expect(result.of(rae)?.numbers.isEmpty == true)
        let shelf = await home.cloud.records(in: rae.shelf).map(\.name)
        #expect(shelf == ["birth"])
        for name in [rae.zones.drawer, rae.zones.blocks] {
            let zone = HouseholdCloudZone(name: name, owner: rae.account)
            #expect(await home.cloud.share(of: zone) == nil)
            let asked = await home.cloud.log().filter { $0.zone == zone && [.share, .makeShare, .changeShare, .join].contains($0.call) }
            #expect(asked.isEmpty)
        }
        #expect(await home.cloud.sharedZones(of: sam.account) == [rae.shelf])
    }

    @Test func theTwoZonesAreReadAndWrittenEachByItself() async {
        let (home, phone, pad) = await start()
        _ = await save(phone, [row(1, "oats")], .drawer)
        _ = await save(phone, [row(2, "blocked")], .blocks)
        #expect(names(await read(pad, .drawer)) == [1])
        #expect(names(await read(pad, .blocks)) == [2])
        await home.cloud.forceDeleteZone(phone.drawer)
        #expect(await read(pad, .drawer).state == .gone)
        #expect(await read(pad, .blocks).state == .readable)
        // The shelf is another matter altogether.
        #expect(await pad.read().own.state == .readable)
    }
}
