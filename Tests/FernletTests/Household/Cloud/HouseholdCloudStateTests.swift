// HouseholdCloudStateTests.swift
// What the carrier remembers between launches, as the file it is kept in.

@testable import CloudKitSync
import FernletDomainModel
import Foundation
import Testing

@Suite struct HouseholdCloudStateTests {
    /// A folder nobody else uses, gone afterwards.
    private final class Place {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("hh-state-" + UUID().uuidString, isDirectory: true)
        var folder: URL { root.appendingPathComponent("HouseholdCloud", isDirectory: true) }
        var keeper: HouseholdCloudStateFile { HouseholdCloudStateFile(folder: folder) }
        var file: URL { folder.appendingPathComponent("HouseholdCloud.json") }

        deinit {
            do {
                try FileManager.default.removeItem(at: root)
            } catch {
                // Nothing was written there.
            }
        }
    }

    /// A state with something in every field.
    private func full() -> HouseholdCloudState {
        var state = HouseholdCloudState(shelf: CarrierHome.zones(1).shelf)
        state.accountTag = "tag"
        state.account = "_acc-1"
        state.ownZone = CarrierHome.zones(1).shelf
        state.ownLink = "https://www.icloud.com/share/0a"
        state.birthTag = "b1"
        state.hasSeenShelf = true
        state.ownPosition = Data([1, 2, 3])
        state.formerShelves = [CarrierHome.zones(1, moved: 1).movedShelves[0]: Date(timeIntervalSince1970: 1_800_000_000.25)]
        state.saysGoneOnce = true
        state.movingTo = CarrierHome.zones(1, moved: 2).movedShelves[1]
        state.sharedPosition = Data([4])
        var peer = HouseholdCloudPeerState(zone: HouseholdCloudZone(name: CarrierHome.zones(2).shelf, owner: "_acc-2"), link: "https://icloud.com/x")
        peer.isJoined = true
        peer.hasBeenRead = true
        peer.needsReading = true
        peer.position = Data([5])
        peer.loss = .purged
        peer.graceUntil = Date(timeIntervalSince1970: 1_800_100_000.5)
        peer.partialReadings = 3
        state.peers = ["02": peer]
        state.drawers = ["drawer": HouseholdCloudDrawerState(hasBeenSeen: true, position: Data([6]))]
        return state
    }

    @Test func everythingRememberedIsReadBack() {
        let place = Place()
        #expect(place.keeper.load() == nil)
        #expect(place.keeper.save(full()))
        #expect(place.keeper.load() == full())
        // Another object for the same folder, as after a launch.
        #expect(HouseholdCloudStateFile(folder: place.folder).load() == full())
    }

    @Test func aLaterSaveReplacesAnEarlierOne() {
        let place = Place()
        #expect(place.keeper.save(full()))
        let bare = HouseholdCloudState(shelf: CarrierHome.zones(3).shelf)
        #expect(place.keeper.save(bare))
        #expect(place.keeper.load() == bare)
    }

    @Test func theFilesNameIsFrozen() throws {
        let place = Place()
        #expect(place.keeper.save(full()))
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.folder.path) == ["HouseholdCloud.json"])
    }

    @Test func whatCannotBeReadIsNothing() throws {
        let place = Place()
        #expect(place.keeper.save(full()))
        for bytes in [Data(), Data("not json".utf8), Data("{}".utf8), Data("[]".utf8), try Data(contentsOf: place.file).dropLast(5)] {
            try bytes.write(to: place.file)
            #expect(place.keeper.load() == nil)
        }
        // And it can be written over.
        #expect(place.keeper.save(full()))
        #expect(place.keeper.load() == full())
    }

    @Test func aStateOfALaterFormIsNotTakenForThisOne() {
        let place = Place()
        var later = full()
        later.version = HouseholdCloudState.currentVersion + 1
        #expect(place.keeper.save(later))
        #expect(place.keeper.load() == nil)
    }

    @Test func aFileLargerThanTheCarrierWritesIsNotReadAndNoneIsWritten() throws {
        let place = Place()
        var huge = full()
        huge.ownPosition = Data(repeating: 1, count: HouseholdCloudStateFile.maxBytes)
        #expect(!place.keeper.save(huge))
        #expect(place.keeper.load() == nil)
        #expect(place.keeper.save(full()))
        try Data(repeating: 32, count: HouseholdCloudStateFile.maxBytes + 1).write(to: place.file)
        #expect(place.keeper.load() == nil)
    }

    @Test func wipingLeavesNothingAndIsDoneAlreadyWhereThereIsNothing() {
        let place = Place()
        #expect(place.keeper.wipe())
        #expect(place.keeper.save(full()))
        let going = HouseholdGoingRecord(joining: Data([1]), account: "r-1", shelves: [], drawer: "", blocks: "", owners: [],
                                         learnedAt: Date(timeIntervalSince1970: 0))
        // What a going owes is kept apart: the carrier's own wipe (a device that is out dropping its
        // household store) must not drop it. Delete Everything removes both (`HouseholdCloud.wipeFiles`).
        #expect(place.keeper.saveGoing(going))
        #expect(place.keeper.wipe())
        #expect(place.keeper.load() == nil)
        #expect(place.keeper.loadGoing() != nil)
        #expect(!FileManager.default.fileExists(atPath: place.folder.path))
        #expect(place.keeper.wipe())
        #expect(place.keeper.goingFile.wipe())
        #expect(place.keeper.loadGoing() == nil)
    }

    @Test func itIsLeftOutOfDeviceBackups() throws {
        let place = Place()
        #expect(place.keeper.save(full()))
        let excluded = { try place.folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup }
        #expect(try excluded() == true)
        // Also after a wipe made the folder anew.
        #expect(place.keeper.wipe())
        #expect(place.keeper.save(full()))
        #expect(try excluded() == true)
    }

    @Test func aFolderThatCannotBeMadeIsASaveThatFailed() throws {
        let place = Place()
        try FileManager.default.createDirectory(at: place.root, withIntermediateDirectories: true)
        try Data("in the way".utf8).write(to: place.folder)
        #expect(!place.keeper.save(full()))
        #expect(place.keeper.load() == nil)
    }

    @Test func noRowNameOrSealedByteIsInIt() async throws {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        await home.put(0xabcdef, "a sealed row of Sam's", on: sam)
        _ = await rae.transport.save([CarrierHome.record(0xfedcba, "a sealed row of Rae's")], removing: [])
        await rae.read(shelves: [await sam.peer()]) { $0.needsEverything = true }
        let state = try #require(rae.files.load())
        let text = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(!text.contains("abcdef") && !text.contains("fedcba"))
        #expect(!text.contains(Data("a sealed row".utf8).base64EncodedString().prefix(12)))
    }

    @Test func theCarriersWipeForgetsEverythingAndAsksNothingOfICloud() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        await home.cloud.clearLog()
        #expect(await rae.transport.wipe())
        #expect(rae.files.load() == nil)
        #expect(await home.cloud.log(of: rae.label).isEmpty)
        #expect(await home.cloud.zones(of: rae.account) == [rae.zones.shelf])
        // The next reading begins from nothing and finds what is there.
        let result = await rae.read(shelves: [await sam.peer()]) { _ in }
        #expect(result.own.state == .readable && result.own.isComplete)
        #expect(result.of(sam)?.isComplete == true)
        #expect(await home.cloud.count(.makeOwnZone, from: rae.label) == 0)
    }

    @Test func anotherHouseholdsStateIsNotUsed() async {
        let home = await CarrierHome()
        let (rae, sam) = await home.pair()
        await home.put(1, "new", on: sam)
        var plan = rae.plan(shelves: [await sam.peer()])
        plan.ownZones = CarrierHome.zones(9)
        let result = await rae.read(plan)
        #expect(result.own.state == .readable && result.own.numbers.isEmpty)
        #expect(await home.cloud.zones(of: rae.account) == [rae.zones.shelf, CarrierHome.zones(9).shelf])
        #expect(rae.files.load()?.shelf == CarrierHome.zones(9).shelf)
        #expect(result.of(sam)?.isComplete == true)
    }
}
