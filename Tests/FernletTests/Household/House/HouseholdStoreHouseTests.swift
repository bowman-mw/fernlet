import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet
@testable import FernletHousehold

/// The store and the household's house (step 4a). Rae's phone is a real `FernletStore`, Mike is simulated. There is a house only
/// where a household is open with its part on here, never in a decoy or paused by age; which home it stands at is asked once with
/// two homes, remembered on this device only, and goes with Delete Everything.
@MainActor
@Suite(.serialized)
struct HouseholdStoreHouseTests {
    /// Where a household with files lives in one test.
    private final class Disk {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-house-\(UUID().uuidString)", isDirectory: true)
        var place: HouseholdPlace { HouseholdPlace(folder: folder) }
        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    @MainActor
    private struct Rae {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime

        var board: HouseholdHouseBoard? { app.household.house }

        func settle() async {
            await runtime.desksSettled()
            await Task.yield()
        }

        func turn(_ rounds: Int = 2) async {
            for _ in 0 ..< rounds {
                await runtime.refresher.pulledDown()
                await settle()
                _ = await runtime.session.send(now: Date())
                await house.refresh(["mike"])
            }
            await runtime.refresher.pulledDown()
            await settle()
        }

        /// Saves a home on Rae's map.
        func home(_ label: String, east: Double = 0) -> HomePlace {
            let home = HomePlace(kind: .home, label: label, point: GeoPoint(47.6, -122.3).offset(east: east, north: 0))
            #expect(app.saveWorldHome(home))
            return home
        }
    }

    /// Rae and Mike in Maple Street; Rae's phone is a store.
    private static func rae(disk: Disk? = nil) async throws -> Rae {
        let house = SimHouse()
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"])
        let name = try #require(HouseholdRowReading.body(name: "Maple Street"))
        try await house.phone("mike").session.edit {
            try $0.putJoint(.householdName, item: HouseholdRowReading.householdNameItem, body: name, now: Date())
        }
        await house.refreshAll(rounds: 2)
        let phone = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: phone.identity, cloud: house.cloud, client: "rae-app", member: phone.member)
        if let disk {
            let kept = disk.place
            app.householdRuntimeMaker.place = { kept }
        }
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        let rae = Rae(house: house, app: app, runtime: runtime)
        await rae.turn()
        await HouseholdAppRig.wait { app.household.house?.household == "Maple Street" }
        return rae
    }

    // MARK: - Whether there is a house

    @Test func withoutAHouseholdThereIsNoHouse() {
        let app = makeTestStore()
        _ = app.saveWorldHome(HomePlace(kind: .home, label: "Home", point: GeoPoint(47.6, -122.3)))
        app.applyHouseholdGate(force: true)
        app.refreshHouseholdHouseBoard()
        #expect(app.householdHouse == nil && app.household.house == nil && app.householdHouseHome == .none)
    }

    @Test func inAHouseholdThereIsAHouseWithEveryoneInIt() async throws {
        let rae = try await Self.rae()
        let board = try #require(rae.board)
        #expect(board.household == "Maple Street" && board.people.count == 2)
        #expect(board.people.map(\.member) == rae.app.household.model.joinedOrder)
        #expect(board.plants != nil && board.pets != nil, "step 4b: the Plants and Pets tiles")
    }

    @Test func switchedOffHereThereIsNoHouse() async throws {
        let rae = try await Self.rae()
        _ = rae.home("Home")
        #expect(await rae.app.household.actions.setPart(.house, false))
        await rae.settle()
        #expect(await HouseholdAppRig.wait { rae.board == nil })
        #expect(rae.app.householdHouse == nil && rae.app.householdHouseHome == .none)
        #expect(await rae.app.household.actions.setPart(.house, true))
        await rae.turn()
        #expect(await HouseholdAppRig.wait { rae.board != nil })
    }

    @Test func pausedByAgeThereIsNoHouse() async throws {
        let rae = try await Self.rae()
        rae.app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        rae.app.applyHouseholdGate()
        await rae.settle()
        #expect(rae.board == nil && rae.app.householdHouse == nil)
    }

    @Test func inADecoyThereIsNoHouseAndNoHome() async throws {
        let rae = try await Self.rae()
        let home = rae.home("Home")
        #expect(rae.app.householdHouseHome == .home(home.id))
        rae.app.duressSessionActive = true
        rae.app.applyHouseholdGate()
        #expect(rae.board == nil && rae.app.householdHouse == nil && rae.app.householdHouseHome == .none)
        rae.app.household.houseActions.apply(HouseholdHouseRoom(), HouseholdHouseSample.adding(.sofa, 1, 1, to: HouseholdHouseRoom()))
        await rae.settle()
        #expect(rae.runtime.house?.shelf.room.pieces.isEmpty == true, "nothing is written in a decoy")
        rae.app.duressSessionActive = false
        rae.app.applyHouseholdGate(force: true)
        #expect(rae.board != nil)
    }

    // MARK: - Which home

    @Test func oneHomeIsTheHouseholds() async throws {
        let rae = try await Self.rae()
        #expect(rae.app.householdHouseHome == .none)
        let home = rae.home("Home")
        #expect(rae.app.householdHouseHome == .home(home.id))
    }

    @Test func twoHomesAskAndCancelAsksAgain() async throws {
        let rae = try await Self.rae()
        let home = rae.home("Home"), cabin = rae.home("Lake cabin", east: 5_000)
        #expect(rae.app.householdHouseHome == .asks([home.id, cabin.id]))
        // Cancel picks nothing: the next tap asks again.
        #expect(rae.app.householdHouseHome == .asks([home.id, cabin.id]))
    }

    @Test func thePickIsKeptOnThisDeviceAndADeletedOneAsksAgain() async throws {
        let disk = try Disk(), rae = try await Self.rae(disk: disk)
        let home = rae.home("Home"), cabin = rae.home("Lake cabin", east: 5_000)
        rae.app.pickHouseholdHome(cabin.id)
        #expect(rae.app.householdHouseHome == .home(cabin.id))
        guard case .record(let record) = disk.place.readHouse() else {
            Issue.record("the pick was not written")
            return
        }
        #expect(record.home == cabin.id && record.household == rae.runtime.household.hex)
        // Read again as at the next launch.
        rae.app.household.houseKeeping = HouseholdHouseKeeping()
        rae.app.openHouseholdHouse(at: disk.place)
        #expect(rae.app.householdHouseHome == .home(cabin.id))
        #expect(rae.app.removeWorldHome(cabin.id))
        #expect(rae.app.householdHouseHome == .home(home.id), "one home left is that one")
        let other = rae.home("Studio", east: 9_000)
        #expect(rae.app.householdHouseHome == .asks([home.id, other.id]), "the picked home went: asked again")
    }

    @Test func aHomeThatIsNotSavedIsNotPicked() async throws {
        let rae = try await Self.rae()
        let home = rae.home("Home"), cabin = rae.home("Lake cabin", east: 5_000)
        rae.app.pickHouseholdHome(UUID())
        #expect(rae.app.householdHouseHome == .asks([home.id, cabin.id]))
    }

    @Test func theFileIsNeverReadInADecoy() throws {
        let disk = try Disk()
        #expect(disk.place.saveHouse(HouseholdHouseRecord(household: "00", home: UUID())))
        let app = makeTestStore()
        app.duressSessionActive = true
        app.openHouseholdHouse(at: disk.place)
        app.householdCameToFront()
        #expect(!app.household.houseKeeping.isRead && app.household.houseKeeping.record == nil)
    }

    // MARK: - The tiles

    @Test func theTilesFollowTheParts() async throws {
        let rae = try await Self.rae()
        #expect(await HouseholdAppRig.wait { rae.board?.groceriesToGet != nil && rae.board?.gymThings != nil })
        #expect(await rae.app.household.actions.setPart(.groceries, false))
        await rae.turn()
        rae.app.refreshHouseholdHouseBoard()
        #expect(rae.board?.groceriesToGet == nil && rae.board?.gymThings != nil)
        #expect(await rae.app.household.actions.setPart(.homeGym, false))
        await rae.turn()
        rae.app.refreshHouseholdHouseBoard()
        #expect(rae.board?.groceriesToGet == nil && rae.board?.gymThings == nil && rae.board != nil)
    }

    // MARK: - Decorate

    @Test func decoratesChangeGoesUpAndIsDrawn() async throws {
        let rae = try await Self.rae()
        #expect(await HouseholdAppRig.wait { rae.board?.mayWrite == true })
        let from = try #require(rae.board).room, to = HouseholdHouseSample.adding(.sofa, 2, 3, to: from)
        rae.app.household.houseActions.apply(from, to)
        await rae.turn()
        #expect(await HouseholdAppRig.wait { rae.board?.room.pieces.map(\.thing) == [.sofa] })
        let mikes = HouseholdHouseShelf(await rae.house.phone("mike").replica, mayEdit: true)
        #expect(mikes.room.pieces.map(\.thing) == [.sofa])
    }

    // MARK: - Delete Everything

    @Test func deleteEverythingTakesTheFileAndTheHouse() async throws {
        let disk = try Disk(), rae = try await Self.rae(disk: disk)
        _ = rae.home("Home")
        let cabin = rae.home("Lake cabin", east: 5_000)
        rae.app.pickHouseholdHome(cabin.id)
        #expect(FileManager.default.fileExists(atPath: disk.place.houseFile.path))
        rae.app.householdWipeHook = { true }
        _ = await rae.app.deleteAllData(includingHealthKitSamples: false)
        #expect(!FileManager.default.fileExists(atPath: disk.place.houseFile.path))
        #expect(rae.app.household.houseKeeping.record == nil && rae.board == nil)
    }
}
