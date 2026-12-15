import DiaryStore
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet
@testable import FernletHousehold

/// The store and the house's plants and pets (step 4b). Rae's phone is a real `FernletStore`, Mike is simulated. There are plants
/// and pets exactly where there is a house; this device's walk-line switch and reported names live in its own file, never read in a
/// decoy; the walk line goes up only once the walk's note can no longer be undone, with the switch on, or on Move's Save of today.
@MainActor
@Suite(.serialized)
struct HouseholdStorePetsTests {
    /// Where a household with files lives in one test.
    private final class Disk {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-pets-\(UUID().uuidString)", isDirectory: true)
        var place: HouseholdPlace { HouseholdPlace(folder: folder) }
        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    @MainActor
    private struct Rae {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime

        var pets: HouseholdPetsBoard? { app.household.pets }
        var shelf: HouseholdPetsShelf? { runtime.pets?.shelf }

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

        /// Adds a pet through the page's action and waits for it.
        func addPet(_ name: String, _ kind: HouseholdPetKind = .dog) async -> HouseholdItemID? {
            #expect(await HouseholdAppRig.wait { pets?.mayWrite == true })
            app.household.petsActions.add(HouseholdPetLook.fresh(kind, name: name))
            await turn()
            _ = await HouseholdAppRig.wait { pets?.pets.contains { $0.look.name == name } == true }
            return pets?.pets.first { $0.look.name == name }?.id
        }

        /// A walk logged today with `names` along, as the map logs one, and its note.
        func walk(_ names: [String]) -> WorldLoggedWalk {
            let now = Date()
            let walk = WorldWalkRecorder.Walk(points: [], started: now.addingTimeInterval(-600), ended: now, cameAlong: names)
            let workout = FernletStore.walkWorkout(walk)
            app.addWorkout(workout, date: app.todayKey)
            return WorldLoggedWalk(id: workout.id, dayKey: app.todayKey, metres: 0, minutes: 10, isKept: true,
                                   cameAlong: workout.cameAlong ?? [])
        }

        func walked(_ pet: HouseholdItemID) -> Bool { shelf?.pets.first { $0.id == pet }?.walkedToday == true }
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
        await HouseholdAppRig.wait { app.household.pets != nil && app.household.house?.household == "Maple Street" }
        return rae
    }

    // MARK: - Where there are plants and pets

    @Test func withoutAHouseholdThereAreNone() {
        let app = makeTestStore()
        app.applyHouseholdGate(force: true)
        app.refreshHouseholdHouseBoard()
        #expect(app.householdPets == nil && app.household.plants == nil && app.household.pets == nil)
        #expect(app.householdWalkPets.isEmpty, "no chips without a household")
    }

    @Test func inAHouseholdTheyLiveInTheHouse() async throws {
        let rae = try await Self.rae()
        let house = try #require(rae.app.household.house)
        #expect(rae.app.householdPets != nil && rae.app.household.plants != nil)
        #expect(house.plants != nil && house.pets != nil, "the house has both tiles")
        let pets = try #require(rae.pets)
        #expect(pets.household == "Maple Street" && pets.people == house.people && pets.room == house.room)
    }

    @Test func switchedOffHereThereAreNone() async throws {
        let rae = try await Self.rae()
        #expect(await rae.app.household.actions.setPart(.house, false))
        await rae.settle()
        #expect(await HouseholdAppRig.wait { rae.pets == nil })
        #expect(rae.app.householdPets == nil && rae.app.household.plants == nil && rae.app.householdWalkPets.isEmpty)
    }

    @Test func pausedByAgeThereAreNone() async throws {
        let rae = try await Self.rae()
        rae.app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        rae.app.applyHouseholdGate()
        await rae.settle()
        #expect(rae.app.householdPets == nil && rae.pets == nil && rae.app.household.plants == nil)
    }

    @Test func inADecoyThereAreNoneAndNothingIsWritten() async throws {
        let rae = try await Self.rae()
        _ = await rae.addPet("Biscuit")
        #expect(!rae.app.householdWalkPets.isEmpty)
        rae.app.duressSessionActive = true
        rae.app.applyHouseholdGate()
        #expect(rae.app.householdPets == nil && rae.pets == nil && rae.app.household.plants == nil)
        #expect(rae.app.householdWalkPets.isEmpty, "no chips in a decoy")
        rae.app.addHouseholdPet(HouseholdPetLook.fresh(.cat, name: "Mochi"))
        await rae.settle()
        #expect(rae.shelf?.pets.count == 1, "nothing is written in a decoy")
        rae.app.duressSessionActive = false
        rae.app.applyHouseholdGate(force: true)
        #expect(rae.pets != nil)
    }

    // MARK: - The switch

    @Test func theSwitchFollowsWhoLivesThereAndICloud() {
        #expect(FernletStore.walkSwitch(people: 1, notices: [], isOn: true) == .hidden, "alone: nobody to tell")
        #expect(FernletStore.walkSwitch(people: 2, notices: [.noICloud], isOn: true) == .needsICloud)
        #expect(FernletStore.walkSwitch(people: 2, notices: [.iCloudFull], isOn: false) == .off)
        #expect(FernletStore.walkSwitch(people: 3, notices: [], isOn: true) == .on)
    }

    @Test func theSwitchIsOffAtFirstAndKeptInTheFile() async throws {
        let disk = try Disk(), rae = try await Self.rae(disk: disk)
        #expect(rae.pets?.walkSwitch == .off)
        rae.app.household.petsActions.setWalkLine(true)
        #expect(rae.pets?.walkSwitch == .on)
        guard case .record(let record) = disk.place.readPets() else {
            Issue.record("the switch was not written")
            return
        }
        #expect(record.walkLine && record.household == rae.runtime.household.hex)
        // Read again as at the next launch.
        rae.app.household.petsKeeping = HouseholdPetsKeeping()
        rae.app.openHouseholdPets(at: disk.place)
        rae.app.refreshHouseholdHouseBoard()
        #expect(rae.pets?.walkSwitch == .on)
    }

    @Test func aloneTheSwitchIsHiddenAndCantBeTurnedOn() async throws {
        let rae = try await Self.rae()
        var model = rae.app.household.model
        model.people = Array(model.people.prefix(1))
        rae.app.household.show(model)
        rae.app.refreshHouseholdHouseBoard()
        #expect(rae.pets?.walkSwitch == .hidden)
        rae.app.setHouseholdWalkLine(true)
        #expect(rae.app.householdPetsRecord?.walkLine == false)
    }

    @Test func withoutICloudTheSwitchWaitsAndNoLineGoesUp() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        var model = rae.app.household.model
        model.notices = [.noICloud]
        rae.app.household.show(model)
        rae.app.refreshHouseholdHouseBoard()
        #expect(rae.pets?.walkSwitch == .needsICloud)
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(!rae.walked(biscuit))
    }

    @Test func theFileIsNeverReadInADecoy() throws {
        let disk = try Disk()
        #expect(disk.place.savePets(HouseholdPetsRecord(household: "00", walkLine: true, reported: ["ab"])))
        let app = makeTestStore()
        app.duressSessionActive = true
        app.openHouseholdPets(at: disk.place)
        app.householdCameToFront()
        #expect(!app.household.petsKeeping.isRead && app.household.petsKeeping.record == nil)
    }

    // MARK: - Report this name

    @Test func aReportedNameShowsAsItsKindOnThisDeviceOnly() async throws {
        let disk = try Disk(), rae = try await Self.rae(disk: disk)
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.household.petsActions.report(biscuit, .offensive)
        let dog = String(localized: HouseholdPetsCopy.kind(.dog))
        #expect(rae.pets?.pets.first?.isReported == true)
        #expect(rae.app.householdWalkPets.map(\.name) == [dog], "the chips say the kind")
        #expect(rae.app.household.house?.pets?.detail == dog, "the house's tile too")
        #expect(rae.app.household.house?.petLooks.map(\.kind) == [.dog], "the room draws the pet")
        guard case .record(let record) = disk.place.readPets() else {
            Issue.record("the report was not written")
            return
        }
        #expect(record.reported == [biscuit.hex])
        await rae.turn()
        let mikes = HouseholdPetsShelf(await rae.house.phone("mike").replica, mayEdit: true, today: rae.shelf?.today ?? 0)
        #expect(mikes.pets.first?.look.name == "Biscuit", "nothing is sent")
    }

    // MARK: - The walk line

    @Test func theLineGoesUpOnceTheNoteCanNoLongerBeUndone() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(rae.walked(biscuit))
    }

    @Test func undoBeforeThatWritesNoLine() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        let note = rae.walk(["Biscuit"])
        #expect(rae.app.undoWorldWalk(note))
        rae.app.householdWalkNoteEnded(note)
        await rae.settle()
        #expect(!rae.walked(biscuit))
    }

    @Test func withTheSwitchOffNoLineGoesUp() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(!rae.walked(biscuit))
    }

    @Test func tickedOnTheNoteTheNamesAreOnTheWorkoutAtOnce() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        let note = rae.walk([])
        let names = rae.app.householdWalkNames(ticked: [biscuit.hex])
        rae.app.setCameAlong(workoutID: note.id, dayKey: note.dayKey, names: names)
        let logged = rae.app.diary.loadDay(for: note.dayKey).workouts.first { $0.id == note.id }
        #expect(logged?.cameAlong == ["Biscuit"])
        rae.app.householdWalkNoteEnded(note)
        await rae.settle()
        #expect(rae.walked(biscuit))
    }

    @Test func aloneOrPausedNoLineGoesUp() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        let both = rae.app.household.model
        var alone = both
        alone.people = Array(alone.people.prefix(1))
        rae.app.household.show(alone)
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(!rae.walked(biscuit), "alone: the switch is hidden, so no line")
        var paused = both
        paused.recipeWait = .paused
        rae.app.household.show(paused)
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(!rae.walked(biscuit), "paused: nothing is written")
        rae.app.household.show(both)
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(rae.walked(biscuit))
    }

    @Test func pastMidnightTheWalkIsGoneWithTheAppOpen() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        rae.app.householdWalkNoteEnded(rae.walk(["Biscuit"]))
        await rae.settle()
        #expect(rae.walked(biscuit) && rae.pets?.pets.first?.walkedToday == true)
        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: Date()))
        rae.runtime.petsNow = { tomorrow }
        #expect(rae.app.refreshCurrentDayIfNeeded(now: tomorrow))
        await rae.settle()
        #expect(!rae.walked(biscuit), "the desk read the new day")
        #expect(rae.pets?.pets.first?.walkedToday == false, "and the board with it")
    }

    @Test func movesChipsAreOnePerShownName() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        let rex = try #require(await rae.addPet("Rex"))
        rae.app.household.petsActions.report(biscuit, .offensive)
        rae.app.household.petsActions.report(rex, .offensive)
        let walk = FernletStore.walkWorkout(WorldWalkRecorder.Walk(points: [], started: Date(), ended: Date()))
        let chips = rae.app.householdCameAlongChips(for: walk)
        let dog = String(localized: HouseholdPetsCopy.kind(.dog))
        #expect(chips.map(\.name) == [dog], "two dogs shown as the same word are one chip")
        #expect(Set(chips.map(\.id)).count == chips.count, "ids are unique")
    }

    @Test func movesTickOnTheDayWritesTheLineAndOnAnotherDayDoesnt() async throws {
        let rae = try await Self.rae()
        let biscuit = try #require(await rae.addPet("Biscuit"))
        rae.app.setHouseholdWalkLine(true)
        var workout = FernletStore.walkWorkout(WorldWalkRecorder.Walk(points: [], started: Date(), ended: Date()))
        workout.cameAlong = ["Biscuit"]
        rae.app.householdWorkoutSaved(workout, date: "2026-01-01")
        await rae.settle()
        #expect(!rae.walked(biscuit), "another day: no line")
        workout.activityType = .cycling
        rae.app.householdWorkoutSaved(workout, date: rae.app.todayKey)
        await rae.settle()
        #expect(!rae.walked(biscuit), "a ride: no line")
        workout.activityType = .walking
        rae.app.householdWorkoutSaved(workout, date: rae.app.todayKey)
        await rae.settle()
        #expect(rae.walked(biscuit))
    }

    @Test func movesChipsAreForWalksAndRunsWithPetsOrNames() async throws {
        let rae = try await Self.rae()
        var ride = FernletStore.walkWorkout(WorldWalkRecorder.Walk(points: [], started: Date(), ended: Date()))
        #expect(rae.app.householdCameAlongChips(for: ride).isEmpty, "no pets, no names")
        ride.cameAlong = ["Rex"]
        #expect(rae.app.householdCameAlongChips(for: ride).map(\.name) == ["Rex"], "a name of a pet since gone")
        _ = await rae.addPet("Biscuit")
        #expect(rae.app.householdCameAlongChips(for: ride).map(\.name) == ["Biscuit", "Rex"])
        ride.activityType = .cycling
        #expect(rae.app.householdCameAlongChips(for: ride).isEmpty)
        rae.app.duressSessionActive = true
        ride.activityType = .walking
        #expect(rae.app.householdCameAlongChips(for: ride).isEmpty, "no pets in a decoy")
        rae.app.duressSessionActive = false
    }

    // MARK: - Delete Everything

    @Test func deleteEverythingTakesTheFileAndTheBoards() async throws {
        let disk = try Disk(), rae = try await Self.rae(disk: disk)
        rae.app.setHouseholdWalkLine(true)
        #expect(FileManager.default.fileExists(atPath: disk.place.petsFile.path))
        rae.app.householdWipeHook = { true }
        _ = await rae.app.deleteAllData(includingHealthKitSamples: false)
        #expect(!FileManager.default.fileExists(atPath: disk.place.petsFile.path))
        #expect(rae.app.household.petsKeeping.record == nil && rae.pets == nil && rae.app.household.plants == nil)
    }
}
