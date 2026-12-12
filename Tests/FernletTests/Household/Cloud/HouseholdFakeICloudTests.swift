// HouseholdFakeICloudTests.swift
// The fake iCloud itself, because everything else of step 2b's tests rests on it: each rule it keeps,
// and each way it can be made to misbehave.

import CloudKitSync
import Foundation
import Testing

/// A person's phone and tablet, a second person's phone and tablet, and a third person, all in one iCloud.
private struct FakeHome {
    static let shelfName = "hh-" + String(repeating: "a", count: 32)
    static let otherName = "ho-" + String(repeating: "b", count: 32)
    static let shelf = HouseholdCloudZone(name: shelfName, owner: "_acc-rae")
    static let start = Date(timeIntervalSince1970: 1_000_000)

    let cloud: HouseholdFakeICloud
    let rae: HouseholdFakeDatabase
    let raePad: HouseholdFakeDatabase
    let sam: HouseholdFakeDatabase
    let samPad: HouseholdFakeDatabase
    let kit: HouseholdFakeDatabase

    init() async {
        cloud = HouseholdFakeICloud(serverNow: Self.start)
        rae = await cloud.database("rae-phone", account: "_acc-rae")
        raePad = await cloud.database("rae-pad", account: "_acc-rae")
        sam = await cloud.database("sam-phone", account: "_acc-sam")
        samPad = await cloud.database("sam-pad", account: "_acc-sam")
        kit = await cloud.database("kit-phone", account: "_acc-kit")
    }

    /// A home where Rae's shelf is there, shared, and read by the accounts named.
    static func shared(_ shape: HouseholdShelfShape = .wholeZone, with readers: [String] = ["_acc-sam"]) async throws -> FakeHome {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(shelfName)
        _ = try await home.rae.save([HouseholdCloudSave(name: "birth", payload: Data())], removing: [], in: shelfName, parent: nil)
        let share = try await home.rae.makeShare(on: shelfName, shape: shape, openToLink: false)
        _ = try await home.rae.changeShare(on: shelfName, shape: shape, HouseholdCloudShareChange(adding: Set(readers)))
        for database in [home.sam, home.kit] where await readers.contains(home.cloud.account(of: database.device) ?? "") {
            try await database.join(link: share.link, expecting: shelf)
        }
        return home
    }

    /// Saves one record of Rae's.
    @discardableResult
    func put(_ name: String, _ text: String, tag: String? = nil, parent: String? = nil) async throws -> HouseholdCloudSaveResult {
        try await rae.save([HouseholdCloudSave(name: name, payload: Data(text.utf8), expectedTag: tag)], removing: [],
                           in: Self.shelfName, parent: parent)
    }

    /// The link to Rae's shelf.
    func link() async -> String { await cloud.share(of: Self.shelf)?.link ?? "" }
}

/// Everything a reading brought, followed to its end.
private struct FakeReading {
    var records: [HouseholdCloudRecord] = []
    var removed: [String] = []
    var pages = 0
    var position: Data?

    static func all(_ database: HouseholdFakeDatabase, _ zone: HouseholdCloudZone, since position: Data? = nil) async throws -> FakeReading {
        var reading = FakeReading(position: position)
        var more = true
        while more, reading.pages < 100 {
            let page = try await database.page(of: zone, since: reading.position, namesOnly: false)
            reading.records += page.records
            reading.removed += page.removed
            reading.position = page.position
            reading.pages += 1
            more = page.moreComing
        }
        return reading
    }

    var names: [String] { records.map(\.name) }
    var texts: [String] { records.map { String(decoding: $0.payload, as: UTF8.self) } }
}

/// What a call was refused with, or `nil` when it was answered.
private func refusal(_ call: () async throws -> Void) async -> HouseholdCloudError? {
    do {
        try await call()
        return nil
    } catch {
        let known = error as? HouseholdCloudError
        if known == nil { Issue.record("the seam threw something else: \(error)") }
        return known
    }
}

private func record(_ name: String, _ text: String, tag: String? = nil, photo: String? = nil) -> HouseholdCloudSave {
    HouseholdCloudSave(name: name, payload: Data(text.utf8), photo: photo.map { Data($0.utf8) }, expectedTag: tag)
}

// MARK: - Accounts, zones and records

@Suite struct HouseholdFakeICloudRecordTests {
    private let mine = HouseholdCloudZone(name: FakeHome.shelfName)

    @Test func theAccountIsToldAsItIs() async {
        let home = await FakeHome()
        #expect(await home.rae.account() == .available(recordName: "_acc-rae"))
        await home.cloud.setAccountUnknown("rae-phone", true)
        #expect(await home.rae.account() == .unknown)
        #expect(await refusal { _ = try await home.rae.ownZoneNames() } == nil)
        await home.cloud.setAccountUnknown("rae-phone", false)
        await home.cloud.setOffline("rae-phone", true)
        #expect(await home.rae.account() == .unknown)
        #expect(await refusal { _ = try await home.rae.ownZoneNames() } == .unreachable)
        await home.cloud.setOffline("rae-phone", false)
        await home.cloud.setRestricted("_acc-rae", true)
        #expect(await home.rae.account() == .restricted)
        #expect(await refusal { _ = try await home.rae.ownZoneNames() } == .restricted)
        await home.cloud.setRestricted("_acc-rae", false)
        await home.cloud.signIn("rae-phone", as: nil)
        #expect(await home.rae.account() == HouseholdCloudAccount.none)
        #expect(await refusal { _ = try await home.rae.ownZoneNames() } == .noAccount)
        #expect(await home.raePad.account() == .available(recordName: "_acc-rae"))
    }

    @Test func anotherAccountOnTheSameDeviceHasItsOwnZones() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        await home.cloud.signIn("rae-phone", as: "_acc-new")
        #expect(try await home.rae.ownZoneNames().isEmpty)
        #expect(await refusal { _ = try await home.rae.page(of: self.mine, since: nil, namesOnly: false) } == .zoneLost(.missing))
        #expect(try await home.raePad.ownZoneNames() == [FakeHome.shelfName])
    }

    @Test func aZoneMadeOnBothDevicesIsOneZoneAndDeletingTwiceIsNoError() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        try await home.put("a", "1")
        try await home.raePad.makeOwnZone(FakeHome.shelfName)
        #expect(await home.cloud.records(in: FakeHome.shelf).map(\.name) == ["a"])
        try await home.rae.deleteOwnZone(FakeHome.shelfName)
        try await home.raePad.deleteOwnZone(FakeHome.shelfName)
        try await home.raePad.deleteOwnZone(FakeHome.otherName)
        #expect(try await home.rae.ownZoneNames().isEmpty)
        #expect(await refusal { try await home.put("a", "1") } == .zoneLost(.deleted))
    }

    @Test func aRecordIsSavedOnlyOverTheCopyItReplacesAndTheOthersGoThrough() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        let first = try await home.rae.save([record("a", "1", photo: "p")], removing: [], in: FakeHome.shelfName, parent: nil)
        let tag = try #require(first.saved.first?.changeTag)
        let second = try await home.raePad.save([record("a", "2", tag: tag)], removing: [], in: FakeHome.shelfName, parent: nil)
        #expect(second.saved.first?.changeTag != tag)

        let result = try await home.rae.save([record("a", "3", tag: tag), record("b", "1"), record("c", "1", tag: "gone")],
                                             removing: ["never"], in: FakeHome.shelfName, parent: nil)
        #expect(result.conflicts == second.saved)
        #expect(result.saved.map(\.name) == ["b"])
        #expect(result.missing == ["c"])
        #expect(result.removed == ["never"])
        #expect(result.failure == nil)

        let blind = try await home.rae.save([record("a", "4")], removing: [], in: FakeHome.shelfName, parent: nil)
        #expect(blind.saved.isEmpty)
        #expect(blind.conflicts.map(\.payload) == [Data("2".utf8)])
        #expect(await home.cloud.record("a", in: FakeHome.shelf)?.payload == Data("2".utf8))
        #expect(await home.cloud.record("c", in: FakeHome.shelf) == nil)
    }

    @Test func aConflictBringsTheServersPhotoUnlessItIsSetNotTo() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        _ = try await home.rae.save([record("a", "1", photo: "p")], removing: [], in: FakeHome.shelfName, parent: nil)
        #expect(try await home.put("a", "2").conflicts.first?.photo == Data("p".utf8))
        await home.cloud.set { $0.conflictsLackPhotos = true }
        let bare = try await home.put("a", "2").conflicts.first
        #expect(bare?.photo == nil)
        #expect(bare?.payload == Data("1".utf8))
        #expect(await home.cloud.record("a", in: FakeHome.shelf)?.photo == Data("p".utf8))
    }

    @Test func datesComeFromTheServersClockAndANewRecordOfAnOldNameHasNewOnes() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        let tag = try await home.put("a", "1").saved[0].changeTag
        await home.cloud.advance(60)
        let again = try await home.put("a", "2", tag: tag).saved[0]
        #expect(again.createdAt == FakeHome.start)
        #expect(again.modifiedAt == FakeHome.start.addingTimeInterval(60))
        _ = try await home.rae.save([], removing: ["a"], in: FakeHome.shelfName, parent: nil)
        await home.cloud.advance(60)
        #expect(try await home.put("a", "3").saved[0].createdAt == FakeHome.start.addingTimeInterval(120))
    }

    @Test func aZoneMadeAgainUnderItsNameIsNewAndOldPositionsAreTooOld() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        try await home.put("birth", "")
        let position = try await FakeReading.all(home.raePad, mine).position
        let before = await home.cloud.incarnation(of: FakeHome.shelf)
        try await home.rae.deleteOwnZone(FakeHome.shelfName)
        await home.cloud.advance(600)
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        #expect(await home.cloud.incarnation(of: FakeHome.shelf) != before)
        #expect(await home.cloud.records(in: FakeHome.shelf).isEmpty)
        #expect(try await home.put("birth", "").saved[0].createdAt == FakeHome.start.addingTimeInterval(600))
        #expect(await refusal { _ = try await home.raePad.page(of: self.mine, since: position, namesOnly: false) } == .positionExpired)
        #expect(try await FakeReading.all(home.raePad, mine).names == ["birth"])
    }

    @Test func aZoneMadeAgainMayReadOnSilentlyWithTheNamesThatAreGone() async throws {
        let home = await FakeHome()
        await home.cloud.set { $0.remadeZoneExpiresPositions = false }
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        for name in ["a", "b", "c"] { try await home.put(name, "old") }
        let position = try await FakeReading.all(home.raePad, mine).position
        try await home.rae.deleteOwnZone(FakeHome.shelfName)
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        try await home.put("b", "new")
        let reading = try await FakeReading.all(home.raePad, mine, since: position)
        #expect(reading.texts == ["new"])
        #expect(reading.removed == ["a", "c"])
        #expect(try await FakeReading.all(home.raePad, mine, since: reading.position).removed.isEmpty)
    }

    @Test func appleRefusesARequestThatIsTooLargeOrNamesARecordTwice() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        let shelf = FakeHome.shelfName
        let many = (0 ... 400).map { record("r\($0)", "x") }
        #expect(await refusal { _ = try await home.rae.save(many, removing: [], in: shelf, parent: nil) } == .tooLarge)
        #expect(await refusal { _ = try await home.rae.marks(of: many.map(\.name), in: self.mine) } == .tooLarge)
        let heavy = (0 ..< 3).map { HouseholdCloudSave(name: "h\($0)", payload: Data(count: 900 * 1024)) }
        #expect(await refusal { _ = try await home.rae.save(heavy, removing: [], in: shelf, parent: nil) } == .tooLarge)
        let twice = [record("a", "1"), record("a", "2")]
        #expect(await refusal { _ = try await home.rae.save(twice, removing: [], in: shelf, parent: nil) } == .refused(code: 12))
        #expect(await refusal { _ = try await home.rae.save([twice[0]], removing: ["a"], in: shelf, parent: nil) } == .refused(code: 12))
        #expect(await refusal { _ = try await home.rae.save([record("", "1")], removing: [], in: shelf, parent: nil) } == .refused(code: 12))
        #expect(await home.cloud.records(in: FakeHome.shelf).isEmpty)
        let one = HouseholdCloudSave(name: "big", payload: Data(count: 1024 * 1024 + 1))
        let result = try await home.rae.save([one, record("small", "1")], removing: [], in: shelf, parent: nil)
        #expect(result.failure == .tooLarge)
        #expect(result.saved.map(\.name) == ["small"])
        await home.cloud.set { $0.countLimit = 1 }
        #expect(await refusal { _ = try await home.rae.save([record("p", "1"), record("q", "1")], removing: [], in: shelf, parent: nil) }
            == .tooLarge)
    }

    @Test func aFullAccountCanOnlyDeleteAndAFamilyReportOnlyStopsSharing() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        try await home.put("a", "1")
        await home.cloud.setFull("_acc-rae", true)
        let result = try await home.rae.save([record("b", "1")], removing: ["a"], in: FakeHome.shelfName, parent: nil)
        #expect(result.failure == .storageFull)
        #expect(result.saved.isEmpty)
        #expect(result.removed == ["a"])
        #expect(await home.cloud.records(in: FakeHome.shelf).isEmpty)
        #expect(await refusal { _ = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .wholeZone, openToLink: false) }
            == .storageFull)
        await home.cloud.setFull("_acc-rae", false)
        await home.cloud.setCannotMakeShares("_acc-rae", true)
        #expect(try await home.put("b", "1").saved.count == 1)
        #expect(await refusal { _ = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .wholeZone, openToLink: false) }
            == .storageFull)
        #expect(try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone) == nil)
    }

    @Test func marksHaveNoPayloadAndLeaveOutWhatIsNotThere() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        let saved = try await home.rae.save([record("a", "1", photo: "p"), record("b", "1")], removing: [], in: FakeHome.shelfName,
                                            parent: nil).saved
        let marks = try await home.raePad.marks(of: ["b", "nothing", "a"], in: mine)
        #expect(marks.map(\.name) == ["a", "b"])
        #expect(marks.map(\.changeTag) == saved.map(\.changeTag))
        #expect(marks.map(\.createdAt) == saved.map(\.createdAt))
        #expect(marks.allSatisfy { $0.payload.isEmpty && $0.photo == nil })
    }
}

// MARK: - Reading

@Suite struct HouseholdFakeICloudReadingTests {
    private let mine = HouseholdCloudZone(name: FakeHome.shelfName)

    @Test func aReadingBringsWhatIsNewSinceItsPositionAndNothingElse() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        for name in ["a", "b", "c"] { try await home.put(name, "1") }
        _ = try await home.rae.save([], removing: ["c"], in: FakeHome.shelfName, parent: nil)
        let first = try await FakeReading.all(home.raePad, mine)
        #expect(first.names == ["a", "b"])
        #expect(first.removed.isEmpty)
        let tag = await home.cloud.record("a", in: FakeHome.shelf)?.changeTag
        try await home.put("a", "2", tag: tag)
        try await home.put("a", "3", tag: await home.cloud.record("a", in: FakeHome.shelf)?.changeTag)
        _ = try await home.rae.save([], removing: ["b"], in: FakeHome.shelfName, parent: nil)
        let second = try await FakeReading.all(home.raePad, mine, since: first.position)
        #expect(second.texts == ["3"])
        #expect(second.removed == ["b"])
        let third = try await FakeReading.all(home.raePad, mine, since: second.position)
        #expect(third.records.isEmpty && third.removed.isEmpty)
        #expect(try await FakeReading.all(home.raePad, mine, since: first.position).texts == ["3"])
    }

    @Test func aPageHoldsNoMoreThanTheLimitAndASmallerSizeCanBeAsked() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        for start in [0, 300] {
            let batch = (start ..< start + (start == 0 ? 300 : 150)).map { record("r\($0)", "x") }
            _ = try await home.rae.save(batch, removing: [], in: FakeHome.shelfName, parent: nil)
        }
        let one = try await home.rae.page(of: mine, since: nil, namesOnly: true)
        #expect(one.records.count == HouseholdCloudLimits.pageSize)
        #expect(one.moreComing)
        #expect(one.records.allSatisfy { $0.payload.isEmpty })
        let whole = try await FakeReading.all(home.rae, mine)
        #expect(whole.pages == 3)
        #expect(Set(whole.names).count == 450)
        await home.cloud.set { $0.pageSize = 1000 }
        #expect(try await home.rae.page(of: mine, since: nil, namesOnly: false).records.count == HouseholdCloudLimits.pageSize)
        await home.cloud.set { $0.pageSize = 100 }
        let small = try await FakeReading.all(home.rae, mine)
        #expect(small.pages == 5)
        #expect(small.names == whole.names)
    }

    @Test func aChangeBetweenTwoPagesComesWithALaterOne() async throws {
        let home = await FakeHome()
        await home.cloud.set { $0.pageSize = 2 }
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        for name in ["a", "b", "c", "d"] { try await home.put(name, "1") }
        let one = try await home.raePad.page(of: mine, since: nil, namesOnly: false)
        #expect(one.records.map(\.name) == ["a", "b"])
        try await home.put("a", "2", tag: one.records[0].changeTag)
        _ = try await home.rae.save([], removing: ["c"], in: FakeHome.shelfName, parent: nil)
        let rest = try await FakeReading.all(home.raePad, mine, since: one.position)
        #expect(rest.texts == ["1", "2"])
        #expect(rest.names == ["d", "a"])
        #expect(rest.removed == ["c"])
    }

    @Test func theShareTakesAPlaceInTheListAndIsNeverHandedOver() async throws {
        let home = await FakeHome()
        await home.cloud.set { $0.pageSize = 1 }
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        try await home.put("a", "1")
        _ = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .wholeZone, openToLink: false)
        try await home.put("b", "1")
        let reading = try await FakeReading.all(home.raePad, mine)
        #expect(reading.names == ["a", "b"])
        #expect(reading.removed.isEmpty)
        #expect(reading.pages == 3)
    }

    @Test func aPositionThatIsNotThisZonesOrWasMadeTooOldIsRefused() async throws {
        let home = await FakeHome()
        for name in [FakeHome.shelfName, FakeHome.otherName] { try await home.rae.makeOwnZone(name) }
        try await home.put("a", "1")
        let other = HouseholdCloudZone(name: FakeHome.otherName)
        let position = try await FakeReading.all(home.rae, mine).position
        let changes = try await home.rae.sharedZoneChanges(since: nil).position
        for expires in [true, false] {
            await home.cloud.set { $0.remadeZoneExpiresPositions = expires }
            #expect(await refusal { _ = try await home.rae.page(of: other, since: position, namesOnly: false) } == .positionExpired)
        }
        for bad in [Data(), Data("x".utf8), changes] {
            #expect(await refusal { _ = try await home.rae.page(of: self.mine, since: bad, namesOnly: false) } == .positionExpired)
        }
        #expect(await refusal { _ = try await home.rae.sharedZoneChanges(since: position) } == .positionExpired)
        await home.cloud.expirePositions(of: FakeHome.shelf)
        #expect(await refusal { _ = try await home.rae.page(of: self.mine, since: position, namesOnly: false) } == .positionExpired)
        let again = try await FakeReading.all(home.rae, mine)
        #expect(again.names == ["a"])
        #expect(try await FakeReading.all(home.rae, mine, since: again.position).records.isEmpty)
    }

    @Test func recordsCanBeDeliveredTwice() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.set { $0.deliversTwice = true }
        try await home.put("a", "1")
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf).names == ["birth", "birth", "a", "a"])
    }

    @Test func anOlderVersionCanComeOnALaterPageThanTheNewerOne() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.set { $0.deliversOldVersionsLate = true }
        let tag = try await home.put("a", "old").saved[0].changeTag
        let start = try await FakeReading.all(home.sam, FakeHome.shelf)
        #expect(start.texts == ["", "old"])
        try await home.put("a", "new", tag: tag)
        try await home.put("b", "only")

        let one = try await home.sam.page(of: FakeHome.shelf, since: start.position, namesOnly: false)
        #expect(one.records.map(\.payload) == [Data("new".utf8), Data("only".utf8)])
        #expect(one.moreComing)
        let two = try await home.sam.page(of: FakeHome.shelf, since: one.position, namesOnly: false)
        #expect(two.records.map(\.payload) == [Data("old".utf8)])
        #expect(two.records.first?.changeTag == tag)
        #expect(!two.moreComing)
        let three = try await FakeReading.all(home.sam, FakeHome.shelf, since: two.position)
        #expect(three.records.isEmpty)
        #expect(three.pages == 1)
        #expect(try await FakeReading.all(home.kitAfterJoining(), FakeHome.shelf).texts == ["", "new", "only", "old"])
    }

    @Test func onlyVersionsOfWhatAReadingBroughtComeLate() async throws {
        let home = try await FakeHome.shared()
        try await home.put("c", "c2", tag: try await home.put("c", "c1").saved[0].changeTag)
        let tag = try await home.put("a", "a1").saved[0].changeTag
        let start = try await FakeReading.all(home.sam, FakeHome.shelf)
        await home.cloud.set { $0.deliversOldVersionsLate = true }
        try await home.put("a", "a2", tag: tag)
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf, since: start.position).texts == ["a2", "a1"])
    }

    @Test func aChangeDuringTheLatePageIsNotLost() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.set { $0.deliversOldVersionsLate = true }
        let tag = try await home.put("a", "old").saved[0].changeTag
        try await home.put("a", "new", tag: tag)
        let one = try await home.sam.page(of: FakeHome.shelf, since: nil, namesOnly: false)
        try await home.put("b", "after")
        let two = try await home.sam.page(of: FakeHome.shelf, since: one.position, namesOnly: false)
        #expect(two.moreComing)
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf, since: two.position).texts == ["after"])
    }

    @Test func whatChangedAmongTheSharedZonesIsToldOnceWithWhyAZoneWent() async throws {
        let home = try await FakeHome.shared()
        let first = try await home.sam.sharedZoneChanges(since: nil)
        #expect(first.changed == [FakeHome.shelf])
        #expect(first.lost.isEmpty)
        #expect(try await home.sam.sharedZoneChanges(since: first.position).changed.isEmpty)
        try await home.put("a", "1")
        let second = try await home.sam.sharedZoneChanges(since: first.position)
        #expect(second.changed == [FakeHome.shelf])
        try await home.rae.deleteOwnZone(FakeHome.shelfName)
        let third = try await home.sam.sharedZoneChanges(since: second.position)
        #expect(third.changed.isEmpty)
        #expect(third.lost == [FakeHome.shelf: .deleted])
        #expect(try await home.sam.sharedZoneChanges(since: third.position).lost.isEmpty)
        #expect(try await home.samPad.sharedZoneChanges(since: second.position).lost == [FakeHome.shelf: .deleted])
        #expect(try await home.sam.sharedZoneChanges(since: nil).lost.isEmpty)
        await home.cloud.set { $0.firstChangesTellOldLosses = true }
        #expect(try await home.sam.sharedZoneChanges(since: nil).lost == [FakeHome.shelf: .deleted])
        #expect(await refusal { _ = try await home.kit.sharedZoneChanges(since: third.position) } == .positionExpired)
        await home.cloud.expireSharedPositions(of: "_acc-sam")
        #expect(await refusal { _ = try await home.sam.sharedZoneChanges(since: third.position) } == .positionExpired)
    }

    @Test(arguments: HouseholdFakeRemadeNews.allCases)
    func aZoneLostAndComeBackIsToldAsSet(_ news: HouseholdFakeRemadeNews) async throws {
        let home = try await FakeHome.shared()
        await home.cloud.set { $0.remadeZoneNews = news }
        let position = try await home.sam.sharedZoneChanges(since: nil).position
        try await home.rae.deleteOwnZone(FakeHome.shelfName)
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        let share = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .wholeZone, openToLink: true)
        try await home.samPad.join(link: share.link, expecting: FakeHome.shelf)
        let told = try await home.sam.sharedZoneChanges(since: position)
        #expect(told.changed == ([.changedOnly, .lostAndChanged].contains(news) ? [FakeHome.shelf] : []))
        #expect(told.lost == ([.lostOnly, .lostAndChanged].contains(news) ? [FakeHome.shelf: .deleted] : [:]))
        let fresh = try await home.sam.sharedZoneChanges(since: nil)
        #expect(fresh.changed == [FakeHome.shelf])
        #expect(fresh.lost.isEmpty)
        try await home.put("a", "1")
        let next = try await home.sam.sharedZoneChanges(since: told.position)
        #expect(next.changed == [FakeHome.shelf])
        #expect(next.lost.isEmpty)
    }
}

extension FakeHome {
    /// Adds Kit to Rae's shelf.
    fileprivate func kitAfterJoining() async throws -> HouseholdFakeDatabase {
        _ = try await rae.changeShare(on: Self.shelfName, shape: .wholeZone, HouseholdCloudShareChange(adding: ["_acc-kit"]))
        try await kit.join(link: await link(), expecting: Self.shelf)
        return kit
    }
}

// MARK: - Sharing

@Suite struct HouseholdFakeICloudSharingTests {
    @Test func onlySomeoneWhoAcceptedReadsAndJoiningTwiceIsNoError() async throws {
        let home = try await FakeHome.shared(with: ["_acc-sam", "_acc-kit"])
        let fresh = try await FakeHome.shared(with: [])
        _ = try await fresh.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, HouseholdCloudShareChange(adding: ["_acc-sam"]))
        #expect(await refusal { _ = try await fresh.sam.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == .zoneLost(.missing))
        #expect(try await fresh.sam.sharedZones().isEmpty)
        #expect(try await fresh.sam.sharedZoneChanges(since: nil).changed.isEmpty)
        try await fresh.sam.join(link: await fresh.link(), expecting: FakeHome.shelf)
        try await fresh.samPad.join(link: await fresh.link(), expecting: FakeHome.shelf)
        #expect(try await fresh.samPad.sharedZones() == [FakeHome.shelf])
        #expect(try await FakeReading.all(fresh.samPad, FakeHome.shelf).names == ["birth"])
        #expect(try await home.rae.sharedZones().isEmpty)
        #expect(try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone)?.readers == ["_acc-sam", "_acc-kit"])
        #expect(try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone)?.writers == [])
        #expect(await refusal { _ = try await home.rae.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == .zoneLost(.missing))
    }

    @Test func aLinkThatLeadsElsewhereOrNowhereOrToOnesOwnJoinsNothing() async throws {
        let home = try await FakeHome.shared(with: [])
        _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, HouseholdCloudShareChange(adding: ["_acc-sam"]))
        let link = await home.link()
        let wrong = [HouseholdCloudZone(name: FakeHome.otherName, owner: "_acc-rae"),
                     HouseholdCloudZone(name: FakeHome.shelfName, owner: "_acc-kit"), HouseholdCloudZone(name: FakeHome.shelfName)]
        for zone in wrong { #expect(await refusal { try await home.sam.join(link: link, expecting: zone) } == .notFound) }
        #expect(await home.cloud.participants(of: FakeHome.shelf)?["_acc-sam"]?.isAccepted == false)
        #expect(await refusal { try await home.sam.join(link: link + "x", expecting: FakeHome.shelf) } == .notFound)
        #expect(await refusal { try await home.raePad.join(link: link, expecting: FakeHome.shelf) } == .notFound)
        #expect(await refusal { try await home.sam.join(link: link, expecting: FakeHome.shelf) } == nil)
        await home.cloud.forceDeleteShare(of: FakeHome.shelf)
        #expect(await refusal { try await home.sam.join(link: link, expecting: FakeHome.shelf) } == .notFound)
    }

    @Test func someoneNotInvitedIsRefusedTheWayItIsSet() async throws {
        let home = try await FakeHome.shared()
        let link = await home.link()
        #expect(await refusal { try await home.kit.join(link: link, expecting: FakeHome.shelf) } == .refused(code: 10))
        await home.cloud.set { $0.uninvitedJoin = .notFound }
        #expect(await refusal { try await home.kit.join(link: link, expecting: FakeHome.shelf) } == .notFound)
        #expect(await home.cloud.participants(of: FakeHome.shelf)?["_acc-kit"] == nil)
    }

    @Test func lookupFindsOnlyAccountsThatExistAndCanBeRefusedAltogether() async throws {
        let home = try await FakeHome.shared(with: [])
        let change = HouseholdCloudShareChange(adding: ["_acc-sam", "_acc-nobody", "_acc-rae"])
        let result = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, change)
        #expect(result.notFound == ["_acc-nobody"])
        #expect(result.share.readers == ["_acc-sam"])
        await home.cloud.set { $0.lookupsAreRefused = true }
        let refused = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone,
                                                     HouseholdCloudShareChange(adding: ["_acc-kit"], removing: ["_acc-sam"]))
        #expect(refused.notFound == ["_acc-kit"])
        #expect(refused.share.readers.isEmpty)
    }

    @Test func addingSomeoneWhoIsInChangesNothingForThem() async throws {
        let home = try await FakeHome.shared()
        let change = HouseholdCloudShareChange(adding: ["_acc-sam"])
        let result = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, change)
        #expect(result.share.readers == ["_acc-sam"])
        #expect(try await home.sam.sharedZones() == [FakeHome.shelf])
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf).names == ["birth"])
    }

    @Test func anOpenLinkLetsAnyoneInAndClosingItTakesThemOffWithTheLinkUnchanged() async throws {
        let home = try await FakeHome.shared()
        let link = await home.link()
        let opened = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, HouseholdCloudShareChange(openToLink: true))
        #expect(opened.share.link == link)
        #expect(opened.share.isOpenToLink)
        try await home.kit.join(link: link, expecting: FakeHome.shelf)
        #expect(await home.cloud.participants(of: FakeHome.shelf)?["_acc-kit"]?.cameByLink == true)
        #expect(await refusal { _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone,
                                                                   HouseholdCloudShareChange(removing: ["_acc-kit"])) } == .refused(code: 12))
        let position = try await home.kit.sharedZoneChanges(since: nil).position
        let closed = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, HouseholdCloudShareChange(openToLink: false))
        #expect(closed.share.link == link)
        #expect(closed.share.readers == ["_acc-sam"])
        #expect(try await home.kit.sharedZoneChanges(since: position).lost == [FakeHome.shelf: .shareEnded])
        #expect(try await home.sam.sharedZones() == [FakeHome.shelf])
        #expect(await refusal { try await home.kit.join(link: link, expecting: FakeHome.shelf) } == .refused(code: 10))
    }

    @Test func aNewShareOnTheSameZoneHasANewLinkAndTheOldOneLeadsNowhere() async throws {
        let home = try await FakeHome.shared()
        let old = await home.link()
        let position = try await home.sam.sharedZoneChanges(since: nil).position
        await home.cloud.forceDeleteShare(of: FakeHome.shelf)
        #expect(try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone) == nil)
        #expect(try await home.sam.sharedZoneChanges(since: position).lost == [FakeHome.shelf: .shareEnded])
        #expect(await home.cloud.records(in: FakeHome.shelf).map(\.name) == ["birth"])
        await home.cloud.advance(30)
        let new = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .wholeZone, openToLink: true)
        #expect(new.link != old)
        #expect(new.readers.isEmpty)
        #expect(new.createdAt == FakeHome.start.addingTimeInterval(30))
        #expect(await refusal { try await home.sam.join(link: old, expecting: FakeHome.shelf) } == .notFound)
        #expect(await refusal { try await home.sam.join(link: new.link, expecting: FakeHome.shelf) } == nil)
    }

    @Test func linksLookLikeApples() async throws {
        let home = try await FakeHome.shared()
        let url = try #require(URL(string: await home.link()))
        #expect(url.scheme == "https")
        #expect(url.host() == "www.icloud.com")
        #expect(url.path().hasPrefix("/share/"))
        #expect(await home.link().utf8.count <= HouseholdCloudLimits.maxWayInBytes)
    }

    @Test func sharingTwiceIsSaidToHaveChangedOnTheServer() async throws {
        let home = try await FakeHome.shared()
        #expect(await refusal { _ = try await home.raePad.makeShare(on: FakeHome.shelfName, shape: .wholeZone, openToLink: false) }
            == .changedOnServer)
        #expect(await refusal { _ = try await home.raePad.makeShare(on: FakeHome.shelfName, shape: .rootRecord, openToLink: false) }
            == .refused(code: 30))
        #expect(try await home.raePad.share(on: FakeHome.shelfName, shape: .rootRecord) == nil)
        await home.cloud.forceDeleteShare(of: FakeHome.shelf)
        #expect(await refusal { _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone,
                                                                   HouseholdCloudShareChange(adding: ["_acc-kit"])) } == .notFound)
    }

    @Test func someoneTakenOffLosesTheZoneAndTheOldLinkLetsThemInNoMore() async throws {
        let home = try await FakeHome.shared()
        let link = await home.link()
        let position = try await FakeReading.all(home.sam, FakeHome.shelf).position
        let list = try await home.sam.sharedZoneChanges(since: nil).position
        let result = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone,
                                                    HouseholdCloudShareChange(removing: ["_acc-sam"]))
        #expect(result.share.readers.isEmpty)
        #expect(result.notFound.isEmpty)
        #expect(await refusal { _ = try await home.sam.page(of: FakeHome.shelf, since: position, namesOnly: false) }
            == .zoneLost(.shareEnded))
        #expect(await refusal { _ = try await home.samPad.marks(of: ["birth"], in: FakeHome.shelf) } == .zoneLost(.shareEnded))
        #expect(try await home.sam.sharedZoneChanges(since: list).lost == [FakeHome.shelf: .shareEnded])
        #expect(await refusal { try await home.sam.join(link: link, expecting: FakeHome.shelf) } == .refused(code: 10))
        _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, HouseholdCloudShareChange(adding: ["_acc-sam"]))
        try await home.sam.join(link: link, expecting: FakeHome.shelf)
        try await home.put("a", "1")
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf, since: position).names == ["a"])
    }

    @Test func leavingLeavesForBothDevicesAndTheOwnerSeesItUnlessItIsUnseen() async throws {
        for unseen in [false, true] {
            let home = try await FakeHome.shared()
            let link = await home.link()
            await home.cloud.set { $0.leavingIsUnseen = unseen }
            let list = try await home.samPad.sharedZoneChanges(since: nil).position
            try await home.sam.leave(FakeHome.shelf, shape: .rootRecord)
            #expect(try await home.sam.sharedZones() == [FakeHome.shelf])
            try await home.sam.leave(FakeHome.shelf, shape: .wholeZone)
            try await home.samPad.leave(FakeHome.shelf, shape: .wholeZone)
            #expect(try await home.samPad.sharedZones().isEmpty)
            #expect(try await home.samPad.sharedZoneChanges(since: list).lost == [FakeHome.shelf: .shareEnded])
            let readers = try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone)?.readers
            #expect(readers == (unseen ? ["_acc-sam"] : []))
            let again = await refusal { try await home.sam.join(link: link, expecting: FakeHome.shelf) }
            #expect(again == (unseen ? nil : .refused(code: 10)))
            #expect(try await home.rae.ownZoneNames() == [FakeHome.shelfName])
        }
    }

    @Test func leavingAZoneThatIsNotThereIsNoErrorAndOnesOwnCannotBeLeft() async throws {
        let home = try await FakeHome.shared()
        try await home.kit.leave(FakeHome.shelf, shape: .wholeZone)
        try await home.kit.leave(HouseholdCloudZone(name: FakeHome.otherName, owner: "_acc-nobody"), shape: .wholeZone)
        #expect(await refusal { try await home.rae.leave(HouseholdCloudZone(name: FakeHome.shelfName), shape: .wholeZone) }
            == .refused(code: 12))
        #expect(await home.cloud.share(of: FakeHome.shelf) != nil)
    }

    @Test(arguments: [HouseholdCloudLoss.deleted, .purged, .encryptedReset])
    func aZoneThatWentIsToldWithItsReasonToItsOwnerAndItsReaders(_ reason: HouseholdCloudLoss) async throws {
        let home = try await FakeHome.shared()
        let list = try await home.sam.sharedZoneChanges(since: nil).position
        switch reason {
        case .purged: await home.cloud.purge("_acc-rae")
        case .encryptedReset: await home.cloud.resetEncryptedData(of: "_acc-rae")
        default: try await home.raePad.deleteOwnZone(FakeHome.shelfName)
        }
        let mine = HouseholdCloudZone(name: FakeHome.shelfName)
        #expect(try await home.rae.ownZoneNames().isEmpty)
        #expect(await refusal { _ = try await home.rae.page(of: mine, since: nil, namesOnly: false) } == .zoneLost(reason))
        #expect(await refusal { _ = try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone) } == .zoneLost(reason))
        #expect(await refusal { _ = try await home.sam.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == .zoneLost(reason))
        await home.cloud.set { $0.readingSaysOnlyMissing = true }
        #expect(await refusal { _ = try await home.rae.page(of: mine, since: nil, namesOnly: false) } == .zoneLost(.missing))
        #expect(await refusal { _ = try await home.sam.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == .zoneLost(.missing))
        #expect(try await home.sam.sharedZoneChanges(since: list).lost == [FakeHome.shelf: reason])
        #expect(try await home.sam.sharedZones().isEmpty)
    }

    @Test func aReaderCannotWriteUnlessTheShareLetsThem() async throws {
        let home = try await FakeHome.shared()
        #expect(await refusal { try await home.cloud.tryToWrite(record("a", "1"), to: FakeHome.shelf, from: "sam-phone") }
            == .refused(code: 10))
        #expect(await refusal { try await home.cloud.tryToWrite(record("a", "1"), to: FakeHome.shelf, from: "kit-phone") }
            == .zoneLost(.missing))
        await home.cloud.setMayWrite("_acc-sam", true, in: FakeHome.shelf)
        #expect(try await home.rae.share(on: FakeHome.shelfName, shape: .wholeZone)?.writers == ["_acc-sam"])
        try await home.cloud.tryToWrite(record("a", "1"), to: FakeHome.shelf, from: "sam-phone")
        #expect(await home.cloud.record("a", in: FakeHome.shelf) != nil)
        #expect(await refusal { try await home.cloud.tryToWrite(record("a", "2"), to: FakeHome.shelf, from: "sam-phone") }
            == .changedOnServer)
        #expect(await refusal { _ = try await home.sam.save([record("z", "1")], removing: [], in: FakeHome.shelfName, parent: nil) }
            == .zoneLost(.missing))
    }

    @Test func sharedByItsRootOnlyTheRootAndItsChildrenAreSeen() async throws {
        let home = try await FakeHome.shared(.rootRecord)
        try await home.put("child", "1", parent: "birth")
        try await home.put("loose", "1")
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf).names == ["birth", "child"])
        #expect(try await home.sam.marks(of: ["loose", "child"], in: FakeHome.shelf).map(\.name) == ["child"])
        #expect(try await FakeReading.all(home.rae, HouseholdCloudZone(name: FakeHome.shelfName)).names == ["birth", "child", "loose"])
        #expect(await home.cloud.parents(in: FakeHome.shelf) == ["child": "birth"])
        #expect(try await home.rae.share(on: FakeHome.shelfName, shape: .rootRecord)?.readers == ["_acc-sam"])
        #expect(try await home.put("lost", "1", parent: "nothing").failure == .refused(code: 31))
        _ = try await home.rae.save([], removing: ["birth"], in: FakeHome.shelfName, parent: nil)
        #expect(try await home.sam.sharedZones().isEmpty)
    }

    @Test func sharingByTheRootNeedsTheRoot() async throws {
        let home = await FakeHome()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        #expect(await refusal { _ = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .rootRecord, openToLink: false) }
            == .notFound)
        try await home.put("birth", "")
        #expect(await refusal { _ = try await home.rae.makeShare(on: FakeHome.shelfName, shape: .rootRecord, openToLink: false) } == nil)
    }

    @Test func aZoneSharedWholeCanVanishWhenASecondPersonIsInAndOneSharedByItsRootNever() async throws {
        for shape in HouseholdShelfShape.allCases {
            let home = try await FakeHome.shared(shape, with: [])
            await home.cloud.set { $0.zoneVanishesOnSecondAccept = true }
            let both = HouseholdCloudShareChange(adding: ["_acc-sam", "_acc-kit"])
            _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: shape, both)
            #expect(try await home.rae.ownZoneNames() == [FakeHome.shelfName])
            try await home.sam.join(link: await home.link(), expecting: FakeHome.shelf)
            try await home.samPad.join(link: await home.link(), expecting: FakeHome.shelf)
            #expect(try await home.rae.ownZoneNames() == [FakeHome.shelfName])
            try await home.kit.join(link: await home.link(), expecting: FakeHome.shelf)
            #expect(try await home.rae.ownZoneNames().isEmpty == (shape == .wholeZone))
            #expect(try await home.sam.sharedZones().isEmpty == (shape == .wholeZone))
            let said = await refusal { _ = try await home.rae.page(of: HouseholdCloudZone(name: FakeHome.shelfName), since: nil, namesOnly: true) }
            #expect(said == (shape == .wholeZone ? .zoneLost(.missing) : nil))
        }
    }
}

// MARK: - Misbehaving

@Suite struct HouseholdFakeICloudFaultTests {
    private let mine = HouseholdCloudZone(name: FakeHome.shelfName)

    @Test func oneDeviceOfflineLeavesTheOthersAlone() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.setOffline("sam-phone", true)
        #expect(await refusal { _ = try await home.sam.sharedZones() } == .unreachable)
        #expect(await refusal { _ = try await home.samPad.sharedZones() } == nil)
        await home.cloud.setOffline("sam-phone", false)
        #expect(await refusal { _ = try await home.sam.sharedZones() } == nil)
    }

    @Test func oneZoneCanBeUnreachableForEverybodyOrForOneDevice() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.setUnreachable(FakeHome.shelf, true, for: "sam-phone")
        #expect(await refusal { _ = try await home.sam.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == .unreachable)
        #expect(await refusal { _ = try await home.samPad.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == nil)
        #expect(try await home.sam.sharedZones() == [FakeHome.shelf])
        await home.cloud.setUnreachable(FakeHome.shelf, false, for: "sam-phone")
        #expect(await refusal { _ = try await home.sam.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == nil)
        await home.cloud.setUnreachable(FakeHome.shelf, true)
        #expect(await refusal { _ = try await home.samPad.page(of: FakeHome.shelf, since: nil, namesOnly: false) } == .unreachable)
        #expect(await refusal { try await home.put("a", "1") } == .unreachable)
        #expect(await refusal { try await home.rae.deleteOwnZone(FakeHome.shelfName) } == .unreachable)
        #expect(await refusal { try await home.rae.makeOwnZone(FakeHome.otherName) } == nil)
    }

    @Test func theNextCallsCanBeAnsweredWithAPauseOrAnyError() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.pauseNext(2, seconds: 30, from: "rae-phone")
        #expect(await refusal { _ = try await home.raePad.ownZoneNames() } == nil)
        #expect(await refusal { _ = try await home.rae.ownZoneNames() } == .pause(seconds: 30))
        #expect(await refusal { try await home.put("a", "1") } == .pause(seconds: 30))
        #expect(await home.cloud.record("a", in: FakeHome.shelf) == nil)
        #expect(await refusal { try await home.put("a", "1") } == nil)
        await home.cloud.answer(.changedOnServer, next: 1, to: .changeShare)
        #expect(await refusal { _ = try await home.rae.ownZoneNames() } == nil)
        let change = HouseholdCloudShareChange(adding: ["_acc-kit"])
        #expect(await refusal { _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, change) } == .changedOnServer)
        #expect(await home.cloud.participants(of: FakeHome.shelf)?["_acc-kit"] == nil)
        #expect(await refusal { _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, change) } == nil)
    }

    @Test func aSaveCanLandWithItsAnswerLost() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.loseAnswers(next: 1, from: "rae-phone")
        #expect(await refusal { try await home.put("a", "1") } == .unreachable)
        #expect(await home.cloud.record("a", in: FakeHome.shelf)?.payload == Data("1".utf8))
        let again = try await home.put("a", "1")
        #expect(again.saved.isEmpty)
        #expect(again.conflicts.map(\.payload) == [Data("1".utf8)])
        await home.cloud.loseAnswers(next: 1, to: .deleteOwnZone)
        #expect(await refusal { try await home.rae.deleteOwnZone(FakeHome.shelfName) } == .unreachable)
        #expect(await home.cloud.zones(of: "_acc-rae").isEmpty)
    }

    @Test func aSaveCanStopPartOfTheWay() async throws {
        let home = try await FakeHome.shared()
        try await home.put("old", "1")
        await home.cloud.stopNextSave(after: 2, with: .pause(seconds: 5))
        let names = ["a", "b", "c"]
        let result = try await home.rae.save(names.map { record($0, "1") }, removing: ["old"], in: FakeHome.shelfName, parent: nil)
        #expect(result.saved.map(\.name) == ["a", "b"])
        #expect(result.removed.isEmpty)
        #expect(result.failure == .pause(seconds: 5))
        #expect(await home.cloud.records(in: FakeHome.shelf).map(\.name) == ["a", "b", "birth", "old"])
        #expect(try await home.put("c", "1").failure == nil)
    }

    @Test func somethingElseCanHappenJustBeforeACall() async throws {
        let home = try await FakeHome.shared()
        let tag = try await home.put("a", "1").saved[0].changeTag
        let pad = home.raePad
        await home.cloud.before(.save, on: "rae-phone") {
            let call = { _ = try await pad.save([record("a", "pad", tag: tag)], removing: [], in: FakeHome.shelfName, parent: nil) }
            #expect(await refusal(call) == nil)
        }
        let result = try await home.put("a", "phone", tag: tag)
        #expect(result.conflicts.map(\.payload) == [Data("pad".utf8)])
        let next = try await home.put("a", "phone", tag: result.conflicts.first?.changeTag)
        #expect(next.saved.count == 1)
    }

    @Test func aTaskThatWasCancelledAsksNothing() async throws {
        let home = try await FakeHome.shared()
        await home.cloud.clearLog()
        let rae = home.rae
        let (never, _) = AsyncStream.makeStream(of: Void.self)
        let task = Task { () -> (HouseholdCloudError?, HouseholdCloudAccount) in
            for await _ in never {}
            let said = await refusal { _ = try await rae.ownZoneNames() }
            return (said, await rae.account())
        }
        task.cancel()
        let (said, account) = await task.value
        #expect(said == .unreachable)
        #expect(account == .unknown)
        #expect(await home.cloud.log().isEmpty)
    }

    @Test func everyCallIsWrittenDownWithWhoseItWas() async throws {
        let home = await FakeHome()
        #expect(await home.cloud.count(from: "rae-phone") == 0)
        _ = await home.rae.account()
        try await home.rae.makeOwnZone(FakeHome.shelfName)
        _ = try await home.rae.save([record("a", "1"), record("b", "1")], removing: ["c"], in: FakeHome.shelfName, parent: nil)
        await home.cloud.setOffline("rae-phone", true)
        #expect(await refusal { try await home.put("d", "1") } == .unreachable)
        #expect(await home.cloud.count(.save, from: "rae-phone") == 2)
        #expect(await home.cloud.count(from: "rae-phone") == 4)
        #expect(await home.cloud.count(from: "sam-phone") == 0)
        let log = await home.cloud.log(of: "rae-phone")
        #expect(log.map(\.call) == [.account, .makeOwnZone, .save, .save])
        #expect(log[2] == HouseholdFakeLogEntry(device: "rae-phone", account: "_acc-rae", call: .save, zone: FakeHome.shelf,
                                                names: ["a", "b"], removed: ["c"]))
        await home.cloud.clearLog()
        #expect(await home.cloud.log().isEmpty)
        #expect(await home.cloud.count(from: "rae-phone") == 0)
    }

    @Test func aTestCanPlantAndTakeAwayWithNoDeviceDoingIt() async throws {
        let home = try await FakeHome.shared()
        let reading = try await FakeReading.all(home.sam, FakeHome.shelf)
        await home.cloud.plant("x", payload: Data("planted".utf8), in: FakeHome.shelf)
        let next = try await FakeReading.all(home.sam, FakeHome.shelf, since: reading.position)
        #expect(next.texts == ["planted"])
        await home.cloud.forceDeleteRecord("x", in: FakeHome.shelf)
        #expect(try await FakeReading.all(home.sam, FakeHome.shelf, since: next.position).removed == ["x"])
        #expect(await home.cloud.everythingEverStored().map(\.record.name) == ["birth", "x"])
        await home.cloud.forceRemoveParticipant("_acc-sam", from: FakeHome.shelf)
        #expect(try await home.sam.sharedZones().isEmpty)
        await home.cloud.forceDeleteZone(FakeHome.shelf, reason: .purged)
        #expect(await refusal { _ = try await home.rae.page(of: self.mine, since: nil, namesOnly: true) } == .zoneLost(.purged))
        await home.cloud.plantZone(HouseholdCloudZone(name: "com.apple.mirror", owner: "_acc-rae"))
        #expect(try await home.rae.ownZoneNames() == ["com.apple.mirror"])
    }

    @Test func theSameStepsAlwaysGiveTheSameAnswers() async throws {
        var seen: [FakeReading] = []
        for _ in 0 ..< 2 {
            let home = try await FakeHome.shared(with: ["_acc-sam", "_acc-kit"])
            await home.cloud.set { $0.pageSize = 2 }
            for name in ["c", "a", "b"] { try await home.put(name, name) }
            _ = try await home.rae.save([], removing: ["c"], in: FakeHome.shelfName, parent: nil)
            seen.append(try await FakeReading.all(home.kit, FakeHome.shelf))
        }
        #expect(seen[0].records == seen[1].records)
        #expect(seen[0].position == seen[1].position)
    }
}

// MARK: - Live updates

@Suite struct HouseholdFakeICloudPushTests {
    private static let shared = HouseholdCloudSubscription(id: "household-v1", scope: .sharedDatabase)
    private static let own = HouseholdCloudSubscription(id: "household-own-a", scope: .ownZone(FakeHome.shelfName))

    /// A home where Rae listens to her own shelf and Sam to what is shared with him.
    private func listening() async throws -> FakeHome {
        let home = try await FakeHome.shared()
        try await home.rae.saveSubscriptions([Self.own, Self.shared])
        try await home.sam.saveSubscriptions([Self.shared])
        return home
    }

    @Test func subscriptionsBelongToTheAccountAndAreKeptOncePerDatabase() async throws {
        let home = try await listening()
        try await home.raePad.saveSubscriptions([Self.own, Self.shared])
        #expect(await home.cloud.subscriptions(of: "_acc-rae") == [Self.own, Self.shared])
        try await home.raePad.removeSubscriptions(shared: [Self.own.id], own: [Self.shared.id])
        #expect(await home.cloud.subscriptions(of: "_acc-rae") == [Self.own, Self.shared])
        try await home.raePad.removeSubscriptions(shared: [Self.shared.id], own: [Self.own.id])
        try await home.raePad.removeSubscriptions(shared: [Self.shared.id], own: [Self.own.id])
        #expect(await home.cloud.subscriptions(of: "_acc-rae").isEmpty)
        #expect(await home.cloud.subscriptions(of: "_acc-sam") == [Self.shared])
    }

    @Test func aSubscriptionOnAZoneThatIsNotThereIsRefusedAndTheOthersAreSaved() async throws {
        let home = try await FakeHome.shared()
        let lost = HouseholdCloudSubscription(id: "x", scope: .ownZone(FakeHome.otherName))
        #expect(await refusal { try await home.rae.saveSubscriptions([lost, Self.shared]) } == .zoneLost(.missing))
        #expect(await home.cloud.subscriptions(of: "_acc-rae") == [Self.shared])
    }

    @Test func aSubscriptionOnAZoneEndsWithItUnlessItIsSetNotTo() async throws {
        for ends in [true, false] {
            let home = try await listening()
            await home.cloud.set { $0.subscriptionsEndWithTheirZone = ends }
            try await home.rae.deleteOwnZone(FakeHome.shelfName)
            #expect(await home.cloud.subscriptions(of: "_acc-rae") == (ends ? [Self.shared] : [Self.own, Self.shared]))
            try await home.rae.makeOwnZone(FakeHome.shelfName)
            try await home.put("a", "1")
            #expect(await home.cloud.pushes(for: "rae-pad").count == (ends ? 0 : 1))
        }
    }

    @Test func aChangeIsPushedToEveryOtherDeviceThatListensAndNeverToTheOneThatMadeIt() async throws {
        let home = try await listening()
        try await home.put("a", "1")
        #expect(await home.cloud.pushes(for: "rae-phone").isEmpty)
        #expect(await home.cloud.pushes(for: "kit-phone").isEmpty)
        let pad = await home.cloud.pushes(for: "rae-pad")
        #expect(pad.map(\.subscription) == [Self.own.id])
        #expect(pad.map(\.scope) == [Self.own.scope])
        #expect(pad.map(\.account) == ["_acc-rae"])
        for device in ["sam-phone", "sam-pad"] {
            let heard = await home.cloud.pushes(for: device)
            #expect(heard.map(\.subscription) == [Self.shared.id])
            #expect(heard.map(\.scope) == [.sharedDatabase])
            #expect(heard.map(\.cause) == [FakeHome.shelf])
        }
        #expect(await home.cloud.takePushes(for: "sam-pad").count == 1)
        #expect(await home.cloud.pushes(for: "sam-pad").isEmpty)
    }

    @Test func oneSaveIsOnePushAndASaveThatStoredNothingIsNone() async throws {
        let home = try await listening()
        _ = try await home.rae.save([record("a", "1"), record("b", "1")], removing: ["birth"], in: FakeHome.shelfName, parent: nil)
        #expect(await home.cloud.takePushes(for: "sam-phone").count == 1)
        _ = try await home.rae.save([record("a", "2")], removing: [], in: FakeHome.shelfName, parent: nil)
        #expect(await home.cloud.pushes(for: "sam-phone").isEmpty)
        await home.cloud.plant("p", payload: Data(), in: FakeHome.shelf)
        #expect(await home.cloud.pushes(for: "sam-phone").count == 1)
        #expect(await home.cloud.pushes(for: "rae-phone").count == 1)
    }

    @Test func someoneWhoLeftOrSignedOutHearsNothing() async throws {
        let home = try await listening()
        await home.cloud.signIn("sam-pad", as: "_acc-kit")
        try await home.put("a", "1")
        #expect(await home.cloud.pushes(for: "sam-phone").count == 1)
        #expect(await home.cloud.pushes(for: "sam-pad").isEmpty)
        try await home.sam.leave(FakeHome.shelf, shape: .wholeZone)
        try await home.put("b", "1")
        #expect(await home.cloud.pushes(for: "sam-phone").count == 1)
    }

    @Test(arguments: HouseholdFakePushDelivery.allCases)
    func pushesArriveTheWayTheyAreSetTo(_ delivery: HouseholdFakePushDelivery) async throws {
        let home = try await listening()
        await home.cloud.set { $0.pushes = delivery }
        for name in ["a", "b", "c"] { try await home.put(name, "1") }
        let numbers = await home.cloud.pushes(for: "sam-phone").map(\.number)
        switch delivery {
        case .prompt: #expect(numbers.count == 3 && numbers == numbers.sorted())
        case .never, .late: #expect(numbers.isEmpty)
        case .doubled: #expect(numbers.count == 6 && Set(numbers).count == 3)
        case .outOfOrder: #expect(numbers.count == 3 && numbers == numbers.sorted(by: >))
        }
        #expect(await (home.cloud.heldPushCount() > 0) == (delivery == .late))
        await home.cloud.releasePushes()
        #expect(await home.cloud.pushes(for: "sam-phone").isEmpty == (delivery == .never))
        #expect(await home.cloud.heldPushCount() == 0)
    }

    @Test func heldPushesCanBeReleasedReversedOrOnlyTheNewest() async throws {
        let home = try await listening()
        await home.cloud.set { $0.pushes = .late }
        for name in ["a", "b", "c"] { try await home.put(name, "1") }
        await home.cloud.releasePushes(reversed: true)
        let reversed = await home.cloud.takePushes(for: "sam-phone").map(\.number)
        #expect(reversed.count == 3)
        #expect(reversed == reversed.sorted(by: >))
        for name in ["d", "e"] { try await home.put(name, "1") }
        await home.cloud.releasePushes(newestOnly: true)
        let newest = await home.cloud.pushes(for: "sam-phone")
        #expect(newest.count == 1)
        #expect((newest.first?.number ?? 0) > (reversed.first ?? 0))
    }

    @Test func aDeviceThatWasOfflineHearsOnlyTheNewestWhenItIsBack() async throws {
        let home = try await listening()
        await home.cloud.setOffline("sam-phone", true)
        for name in ["a", "b", "c"] { try await home.put(name, "1") }
        #expect(await home.cloud.pushes(for: "sam-phone").isEmpty)
        let pad = await home.cloud.pushes(for: "sam-pad")
        #expect(pad.count == 3)
        await home.cloud.setOffline("sam-phone", false)
        let heard = await home.cloud.pushes(for: "sam-phone")
        #expect(heard.count == 1)
        #expect((heard.first?.number ?? 0) > pad[1].number)
    }

    @Test func aShareThatChangesOrEndsIsPushedOnlyWhenItIsSetTo() async throws {
        for tells in [false, true] {
            let home = try await listening()
            await home.cloud.set { $0.sharesAndEndingsSendPushes = tells }
            _ = try await home.rae.changeShare(on: FakeHome.shelfName, shape: .wholeZone, HouseholdCloudShareChange(adding: ["_acc-kit"]))
            #expect(await home.cloud.takePushes(for: "sam-phone").count == (tells ? 1 : 0))
            try await home.raePad.deleteOwnZone(FakeHome.shelfName)
            #expect(await home.cloud.takePushes(for: "sam-phone").count == (tells ? 1 : 0))
            #expect(await home.cloud.pushes(for: "rae-phone").count == (tells ? 1 : 0))
        }
    }
}
