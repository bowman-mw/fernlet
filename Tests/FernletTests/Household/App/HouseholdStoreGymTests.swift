import CloudKitSync
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

private extension FernletSettings {
    /// Every setting as it is saved, to compare two of them whole.
    var said: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "not encoded"
    }
}

/// The store, a place and the household's home gym (step 3d). Rae's phone is a real `FernletStore`; Mike is simulated. What her
/// place has of its own is never touched, what she does is followed by today's plan and what Mike does is not, and with no
/// household, in a decoy and with the part off everything is as it was.
@MainActor
@Suite(.serialized)
struct HouseholdStoreGymTests {
    private typealias Gym = HouseholdUnitGymTests

    /// Rae's garage, with five pound and twenty pound dumbbells and a mat of her own.
    private nonisolated static let garageID = UUID(uuid: (0xA1, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, 1))
    private static func garage(_ equipment: Set<GymEquipment> = [.dumbbells, .yogaMat]) -> WorkoutLocation {
        var place = WorkoutLocation(id: garageID, name: "Garage", ownedEquipment: equipment)
        if equipment.contains(.dumbbells) { place.weights.setDumbbells([5, 20]) }
        return place
    }

    /// What Maple Street has.
    private static var shared: HouseholdGymList {
        Gym.list([.dumbbells, .weightBench, .kettlebells, .barbell, .squatRack, .weightPlates, .pullUpBar],
                 dumbbells: [5, 10, 15, 20, 25, 30, 40].map { Gym.lb($0) }, bar: Gym.lb(45), plates: [Gym.lb(45): 1, Gym.lb(10): 2, Gym.lb(5): 2])
    }

    /// Where a household with files lives in one test, and today's plan.
    private final class Disk {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-gym-\(UUID().uuidString)", isDirectory: true)
        let plans = FileManager.default.temporaryDirectory.appendingPathComponent("hh-gym-plan-\(UUID().uuidString)", isDirectory: true)
        var place: HouseholdPlace { HouseholdPlace(folder: folder) }
        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.appendingPathComponent("HouseholdGym.json").path)
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: plans)
        }
    }

    private static func prepare(_ app: FernletStore, _ places: [WorkoutLocation], disk: Disk?) {
        app.setSelectedSplit("full-body-3")
        var profile = app.settings.workoutProfile
        profile.experience = .intermediate
        app.setWorkoutProfile(profile)
        app.setWorkoutLocations(places + [.fullGym], activeID: places.first?.id)
        if let disk { app.guidedPlanFile = GuidedPlanFile(directory: disk.plans) }
    }

    @MainActor
    private struct Garage {
        let house: SimHouse
        let app: FernletStore
        let runtime: HouseholdRuntime
        let disk: Disk?

        var own: WorkoutLocation? { app.settings.workoutLocations.first { $0.id == garageID } }
        var used: WorkoutLocation? { app.trainingSettings.workoutLocations.first { $0.id == garageID } }
        var board: HouseholdGymBoard { app.household.gym }
        var actions: HouseholdGymActions { app.household.gymActions }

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

        func mikes() async -> HouseholdGymList { HouseholdGymShelf(await house.phone("mike").replica, mayEdit: true).list }

        /// Mike's save.
        func mike(_ change: @escaping @Sendable (inout HouseholdGymList) -> Void) async throws {
            try await house.phone("mike").session.edit { replica in
                let from = HouseholdGymShelf(replica, mayEdit: true).list
                var to = from
                change(&to)
                _ = try replica.changeGym(from: from, to: to, now: Date())
            }
            await turn()
        }

        func plan() -> WorkoutProgram.DayPlan? { app.currentGuidedWorkoutPlan }

        /// The exercises of today's plan that need the bench.
        func benchLifts() -> [String] {
            (plan()?.sessions ?? []).flatMap(\.exercises).filter(\.fromCatalog).compactMap { WorkoutExerciseCatalog.exercise(named: $0.name) }
                .filter { $0.requiredGear.contains(.weightBench) }.map(\.name)
        }
    }

    /// Rae and Mike in Maple Street, whose gym holds `list`; Rae's phone is a store with a garage.
    private static func garage(_ given: WorkoutLocation? = nil, list others: HouseholdGymList? = nil, disk: Disk? = nil) async throws -> Garage {
        let place = given ?? garage([.dumbbells, .yogaMat]), list = others ?? shared
        let house = SimHouse()
        await house.advance(Date().timeIntervalSince(await house.now))
        try await house.foundHousehold(["mike", "rae"])
        let name = try #require(HouseholdRowReading.body(name: "Maple Street"))
        try await house.phone("mike").session.edit {
            try $0.putJoint(.householdName, item: HouseholdRowReading.householdNameItem, body: name, now: Date())
            _ = try $0.changeGym(from: HouseholdGymList(), to: list, now: Date())
        }
        await house.refreshAll(rounds: 2)
        let rae = await house.phone("rae")
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        if let disk {
            let kept = disk.place
            app.householdRuntimeMaker.place = { kept }
        }
        prepare(app, [place], disk: disk)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        let garage = Garage(house: house, app: app, runtime: runtime, disk: disk)
        await garage.turn()
        await HouseholdAppRig.wait { app.household.model.title == .named("Maple Street") && app.household.gym.household == "Maple Street" }
        return garage
    }

    // MARK: - Without one

    @Test func withoutAHouseholdSettingsAndPlansAreWhatTheyWere() throws {
        let app = makeTestStore()
        Self.prepare(app, [Self.garage()], disk: nil)
        #expect(app.trainingSettings.said == app.settings.said && !app.trainsInHouseholdGym)
        #expect(app.household.gym == HouseholdGymBoard())
        let plan = app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let basis = try #require(app.guidedPlanMemo.basis)
        #expect(basis == GuidedPlanBasis(location: app.settings.activeWorkoutLocation, limits: app.settings.workoutProfile.injuryLimits,
                                         hiddenKeys: app.settings.workoutExercisePreferences.hiddenKeys))
        let json = String(decoding: try JSONEncoder().encode(basis), as: UTF8.self)
        #expect(!json.contains("usesHouseholdGym"), "the plan's file is byte for byte what it was")
        // Every action does nothing.
        let before = app.settings.said, actions = app.household.gymActions
        actions.turnOn(Self.garageID, true, .asItIs)
        actions.save(HouseholdGymList(), Self.shared)
        actions.turnOff()
        actions.closeNews()
        actions.keepPlan()
        actions.closeLeft()
        app.refreshTodaysGuidedPlanForChanges()
        #expect(app.settings.said == before && app.currentGuidedWorkoutPlan?.sessions.map(\.id) == plan.sessions.map(\.id))
        #expect(app.household.gym == HouseholdGymBoard())
    }

    // MARK: - On and off

    @Test func turnedOnThePlaceIsReadWithTheHouseholdsListAndItsOwnStays() async throws {
        let garage = try await Self.garage(), app = garage.app, before = app.settings.said
        #expect(garage.board.isOn && garage.board.place == nil && garage.board.list == Self.shared && garage.board.hold == nil)
        #expect(garage.board.offersCard && garage.board.offersSwitch(for: Self.garageID))
        #expect(app.trainingSettings.said == before, "joining shares nothing and changes nothing")
        garage.actions.turnOn(UUID(), true, .asItIs)
        #expect(garage.board.place == nil, "not a place of hers")
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        #expect(garage.board.isHouseholds(Self.garageID) && garage.board.placeHasOwnList && garage.board.news.isEmpty)
        #expect(!garage.board.offersSwitch(for: WorkoutLocation.fullGym.id) && !garage.board.offersCard, "only one place here")
        #expect(app.settings.said == before)
        #expect(garage.used?.ownedEquipment == Self.shared.equipment && garage.used?.name == "Garage" && garage.used?.id == Self.garageID)
        #expect(garage.used?.weights.dumbbells == [5, 10, 15, 20, 25, 30, 40])
        // What reads it: the planner, the trainer's export and the blue button's card.
        #expect(app.trainsInHouseholdGym)
        #expect(app.buildTrainerExport(options: TrainerExportOptions(), window: .coachHandoff).trainingSetup?.ownedEquipment.contains("weightBench") == true)
        #expect(app.worldQuickStartContext(spaceID: Self.garageID, includingPlans: false).space?.itemCount == 7)
        // Nothing of the place goes up.
        await garage.turn()
        #expect(await garage.mikes() == Self.shared)
        garage.actions.turnOff()
        #expect(app.settings.said == before && app.trainingSettings.said == before && garage.board.place == nil)
    }

    @Test func whatTheListLacksIsPutInAndHerSaveGoesUp() async throws {
        let garage = try await Self.garage(list: HouseholdGymList())
        #expect(!garage.board.offersCard && garage.board.list.isEmpty)
        let own = HouseholdGymList(try #require(garage.own))
        garage.actions.turnOn(Self.garageID, true, .adding(own))
        #expect(garage.board.list == own && garage.board.news.isEmpty)
        await garage.turn()
        #expect(await garage.mikes() == own)
        var to = garage.board.list
        to.gear = ["dumbbells", "weightBench"]
        to.kettlebells = [Gym.kg(16)]
        garage.actions.save(garage.board.list, to)
        #expect(garage.board.list == to, "at once")
        await garage.turn()
        #expect(await garage.mikes() == to)
        #expect(garage.board.list == to && garage.board.news.isEmpty, "her own things are not new to her")
        #expect(garage.own == Self.garage(), "and not on her own list")
    }

    /// A place from the household's card has nothing of its own: it keeps a copy.
    @Test func aPlaceWithoutAListKeepsACopyWhenItIsTurnedOff() async throws {
        let garage = try await Self.garage(Self.garage([]))
        garage.actions.turnOn(Self.garageID, false, .asItIs)
        #expect(!garage.board.placeHasOwnList && garage.own?.ownedEquipment.isEmpty == true)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let sessions = garage.plan()?.sessions.map(\.id)
        garage.actions.turnOff()
        #expect(garage.own.map(HouseholdGymList.init) == Self.shared && garage.own?.name == "Garage")
        #expect(garage.plan()?.sessions.map(\.id) == sessions, "the plan is for the same things")
        // Hers now: a change in the household doesn't reach it.
        try await garage.mike { $0.gear = [] }
        #expect(garage.own.map(HouseholdGymList.init) == Self.shared)
        // Given a list meanwhile on another device, it keeps that and gets no copy.
        let other = try await Self.garage(Self.garage([]))
        other.actions.turnOn(Self.garageID, false, .asItIs)
        other.app.upsertWorkoutLocation(Self.garage([.sled]))
        #expect(other.board.placeHasOwnList || other.own?.ownedEquipment == [.sled])
        other.actions.turnOff()
        #expect(other.own?.ownedEquipment == [.sled])
    }

    // MARK: - Today's plan

    /// Her own save is followed by the plan, as a change of her equipment always was.
    @Test func herOwnSaveIsFollowedByThePlan() async throws {
        let garage = try await Self.garage()
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        try #require(!garage.benchLifts().isEmpty)
        var to = garage.board.list
        to.gear.remove("weightBench")
        garage.actions.save(garage.board.list, to)
        #expect(garage.benchLifts().isEmpty && garage.board.question == nil)
        #expect(garage.app.todaysGuidedPlanNotice?.reason == .space && garage.app.todaysGuidedPlanNotice?.spaceName == "Garage")
        let rebuilt = garage.plan()?.sessions.map(\.id)
        await garage.turn()
        #expect(garage.board.question == nil && garage.plan()?.sessions.map(\.id) == rebuilt)
    }

    @Test func somebodyElsesAdditionIsNewsAndChangesNothingToday() async throws {
        let garage = try await Self.garage()
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let sessions = garage.plan()?.sessions.map(\.id)
        let bell = Gym.lb(53)
        try await garage.mike { $0.kettlebells.insert(bell); $0.gear.insert("yogaMat") }
        #expect(garage.board.news == [.gear("yogaMat"), .kettlebell(bell)] && garage.board.question == nil)
        #expect(garage.used?.weights.kettlebells == [53], "training reads it")
        garage.app.refreshTodaysGuidedPlanForChanges()
        #expect(garage.plan()?.sessions.map(\.id) == sessions && garage.app.todaysGuidedPlanNotice == nil)
        garage.actions.closeNews()
        #expect(garage.board.news.isEmpty)
        // Taken off and put on again it is new again.
        try await garage.mike { $0.kettlebells = [] }
        #expect(garage.board.news.isEmpty)
        try await garage.mike { $0.kettlebells.insert(bell) }
        #expect(garage.board.news == [.kettlebell(bell)])
    }

    @Test func somebodyElseTakingOutWhatThePlanUsesAsks() async throws {
        let garage = try await Self.garage()
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        try #require(!garage.benchLifts().isEmpty)
        let sessions = garage.plan()?.sessions.map(\.id)
        try await garage.mike { $0.gear.remove("weightBench") }
        #expect(garage.board.question == HouseholdGymPlanQuestion(dayKey: garage.app.todayKey, gone: [.gear("weightBench")]))
        garage.app.refreshTodaysGuidedPlanForChanges()
        #expect(garage.plan()?.sessions.map(\.id) == sessions, "it shouldn't change under her")
        // Back again: nothing to ask.
        try await garage.mike { $0.gear.insert("weightBench") }
        #expect(garage.board.question == nil)
        // Gone again, and left as it is: not asked again, not even when something else goes.
        try await garage.mike { $0.gear.remove("weightBench") }
        garage.actions.keepPlan()
        #expect(garage.board.question == nil)
        try await garage.mike { $0.gear.insert("sled") }
        #expect(garage.board.question == nil && garage.plan()?.sessions.map(\.id) == sessions)
        // Back, gone, and this time Update today's plan.
        try await garage.mike { $0.gear.insert("weightBench") }
        try await garage.mike { $0.gear.remove("weightBench") }
        #expect(garage.board.question != nil)
        garage.actions.updatePlan()
        #expect(garage.board.question == nil && garage.benchLifts().isEmpty && garage.plan()?.sessions.map(\.id) != sessions)
        #expect(garage.app.todaysGuidedPlanNotice?.reason == .space)
    }

    /// Something that went and that the plan doesn't use asks nothing; a weight it prescribes does.
    @Test func onlyWhatThePlanUsesIsAskedAbout() async throws {
        var list = Self.shared
        list.gear.insert("foamRoller")
        list.kettlebells = [Gym.lb(200)]
        let garage = try await Self.garage(list: list)
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        try await garage.mike { $0.kettlebells = []; $0.gear.remove("foamRoller") }
        #expect(garage.board.question == nil && garage.board.list.kettlebells.isEmpty && !garage.board.list.gear.contains("foamRoller"))
    }

    /// Another bar is still a bar: the question says that the weights are different, not that the barbell is gone.
    @Test func anotherBarIsNotSaidToBeGone() throws {
        let before = Gym.list([.barbell], bar: Gym.lb(45), plates: [Gym.lb(45): 2]), place = Self.garage([])
        var now = before
        now.bar = Gym.lb(35)
        let exercise = try #require(WorkoutExerciseCatalog.allExercises.first { $0.equipment == .barbell })
        let guidance = LoadGuidance(targetReps: 8, prescription: WeightPrescription(low: 135, high: 135, suggested: 135, step: 5, unit: .lb, confidence: .high),
                                    equipment: .barbell, unit: .lb, askReasonOnOverride: false, calibration: nil, easierSession: false, compoundsBefore: 0,
                                    warmUp: false, harderVariation: nil, loads: nil)
        let step = PrescribedExercise(name: exercise.name, sets: 3, reps: "8", role: .main, fromCatalog: true, guidance: guidance)
        let session = WorkoutProgram.SessionSuggestion(title: "Full", timeLabel: "", kind: .fullBody, exercises: [step],
                                                       suggestion: WorkoutSuggestion(name: "Full", exercises: "", notes: ""))
        let gone = HouseholdGymPlanUse(before: before, now: now, at: place, unit: .lb).gone(from: [session])
        #expect(gone == [.bar] && Set(gone).isSubset(of: now.things))
        #expect(HouseholdGymWording.question(gone, isStillThere: true)
            == HouseholdGymLines(title: "The weights in the home gym are different now", detail: "Today's plan uses them."))
    }

    @Test func aPrescribedWeightThatWentIsUsed() throws {
        let place = Self.garage(), exercise = try #require(WorkoutExerciseCatalog.allExercises.first { $0.equipment == .dumbbell && $0.requiredGear.isEmpty })
        func session(_ load: Double, _ unit: LoadUnit = .lb) -> WorkoutProgram.SessionSuggestion {
            let guidance = LoadGuidance(targetReps: 8, prescription: WeightPrescription(low: load, high: load, suggested: load, step: 5, unit: unit, confidence: .high),
                                        equipment: .dumbbell, unit: unit, askReasonOnOverride: false, calibration: nil, easierSession: false, compoundsBefore: 0,
                                        warmUp: false, harderVariation: nil, loads: nil)
            let step = PrescribedExercise(name: exercise.name, sets: 3, reps: "8", role: .main, fromCatalog: true, guidance: guidance)
            return WorkoutProgram.SessionSuggestion(title: "Full", timeLabel: "", kind: .fullBody, exercises: [step],
                                                    suggestion: WorkoutSuggestion(name: "Full", exercises: "", notes: ""))
        }
        let before = Gym.list([.dumbbells], dumbbells: [Gym.lb(20), Gym.lb(25), Gym.kg(16)])
        var now = before
        now.dumbbells = [Gym.lb(20)]
        let use = HouseholdGymPlanUse(before: before, now: now, at: place, unit: .lb)
        #expect(use.gone(from: [session(25)]) == [.dumbbells(Gym.lb(25))])
        #expect(use.gone(from: [session(20)]).isEmpty, "still there")
        #expect(use.gone(from: [session(22.5)]).isEmpty, "never was")
        #expect(use.gone(from: [session(35.27)]) == [.dumbbells(Gym.kg(16))], "in its own unit")
        now.gear = []
        #expect(HouseholdGymPlanUse(before: before, now: now, at: place, unit: .lb).gone(from: [session(20)]) == [.gear("dumbbells")])
        #expect(HouseholdGymPlanUse(before: before, now: before, at: place, unit: .lb).gone(from: [session(20)]).isEmpty)
    }

    /// A finished or running session is never changed, and nothing is asked when all that used the thing was started.
    @Test func aStartedSessionIsLeftAlone() async throws {
        let garage = try await Self.garage()
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        let plan = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let session = try #require(plan.sessions.first)
        try #require(garage.app.startGuidedRun(session))
        defer { garage.app.abandonGuidedRun() }
        try await garage.mike { $0.gear.remove("weightBench") }
        let others = plan.sessions.dropFirst().flatMap(\.exercises).filter(\.fromCatalog).compactMap { WorkoutExerciseCatalog.exercise(named: $0.name) }
        #expect((garage.board.question == nil) == !others.contains { $0.requiredGear.contains(.weightBench) })
        garage.actions.updatePlan()
        #expect(garage.plan()?.sessions.first?.id == session.id)
        var to = garage.board.list
        to.gear = []
        garage.actions.save(garage.board.list, to)
        #expect(garage.plan()?.sessions.first?.exercises.map(\.id) == session.exercises.map(\.id))
    }

    // MARK: - The part, pausing, leaving

    @Test func switchedOffHereThePlaceUsesItsOwnAndOnAgainTheHouseholds() async throws {
        let garage = try await Self.garage(), before = garage.app.settings.said
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        #expect(await garage.app.household.actions.setPart(.homeGym, false))
        await garage.settle()
        #expect(!garage.board.isOn && garage.board.left == nil)
        #expect(garage.app.trainingSettings.said == before && garage.app.settings.said == before)
        try await garage.mike { $0.gear = ["sled"] }
        #expect(garage.app.trainingSettings.said == before)
        #expect(await garage.app.household.actions.setPart(.homeGym, true))
        await garage.runtime.gym?.settled()
        // Until it was read again the list as it was last used goes on, and nothing can be changed.
        #expect(garage.board.isHouseholds(Self.garageID) && garage.used?.ownedEquipment == Self.shared.equipment)
        await garage.turn()
        #expect(garage.board.hold == nil && garage.used?.ownedEquipment == [.sled] && garage.app.settings.said == before)
    }

    @Test func aPlaceWithoutAListKeepsACopyWhenThePartIsSwitchedOff() async throws {
        let garage = try await Self.garage(Self.garage([]))
        garage.actions.turnOn(Self.garageID, false, .asItIs)
        #expect(await garage.app.household.actions.setPart(.homeGym, false))
        await garage.settle()
        #expect(garage.own.map(HouseholdGymList.init) == Self.shared && garage.app.trainingSettings.said == garage.app.settings.said)
    }

    @Test func pausedTheListIsUsedAndCantBeChanged() async throws {
        let garage = try await Self.garage()
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        garage.app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        garage.app.applyHouseholdGate()
        await garage.settle()
        #expect(garage.board.hold == .paused && garage.used?.ownedEquipment == Self.shared.equipment)
        garage.actions.save(garage.board.list, HouseholdGymList())
        #expect(garage.board.list == Self.shared)
        garage.actions.turnOff()
        #expect(garage.board.place == nil)
        garage.actions.turnOn(Self.garageID, true, .adding(Gym.list([.sled])))
        #expect(garage.board.isHouseholds(Self.garageID) && garage.board.list == Self.shared, "on, and nothing is put in")
    }

    @Test func leavingGivesThePlaceItsOwnBackAtOnceAndSaysSo() async throws {
        let garage = try await Self.garage()
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        #expect(await garage.app.household.actions.leave())
        #expect(garage.own == Self.garage() && garage.app.trainingSettings.said == garage.app.settings.said && garage.benchLifts().isEmpty)
        #expect(garage.board.left == HouseholdGymLeftNote(household: "Maple Street", place: Self.garageID, things: 2, isCopy: false, leftByChoice: true))
        #expect(garage.board.place == nil)
        await garage.settle()
        #expect(!garage.board.isOn && garage.board.left != nil)
        garage.actions.closeLeft()
        #expect(garage.board.left == nil)
    }

    @Test func takenOutThePlaceWithoutAListKeepsACopy() async throws {
        let garage = try await Self.garage(Self.garage([]))
        garage.actions.turnOn(Self.garageID, false, .asItIs)
        let rae = await garage.house.phone("rae").member
        try await garage.house.phone("mike").session.takeOut(rae, now: Date())
        await garage.house.refresh(["mike"])
        await garage.runtime.refresher.pulledDown()
        await garage.settle()
        #expect(garage.own.map(HouseholdGymList.init) == Self.shared)
        #expect(garage.board.left?.isCopy == true && garage.board.left?.leftByChoice == false && garage.board.left?.things == 7)
    }

    @Test func forgottenHereOrGivingWayToAnotherThePlaceKeepsWhatItHad() async throws {
        let garage = try await Self.garage(Self.garage([]))
        garage.actions.turnOn(Self.garageID, false, .asItIs)
        #expect(await garage.app.household.actions.forgetHere())
        #expect(garage.own.map(HouseholdGymList.init) == Self.shared && garage.app.trainingSettings.said == garage.app.settings.said)
        #expect(garage.board.left?.isCopy == true)

        let other = try await Self.garage()
        other.actions.turnOn(Self.garageID, true, .asItIs)
        await other.app.retireHouseholdHere()
        #expect(other.app.trainingSettings.said == other.app.settings.said && other.own == Self.garage() && other.app.household.gymKeeping.record?.place == nil)
    }

    // MARK: - The place itself

    @Test func deletedThePlaceIsTheHouseholdsNoMoreAndMissingItOnlyWaits() async throws {
        let garage = try await Self.garage(), app = garage.app
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        app.deleteWorkoutLocation(Self.garageID)
        #expect(garage.board.place == nil && app.household.gymKeeping.record == nil && garage.board.offersSwitch(for: WorkoutLocation.fullGym.id))
        app.upsertWorkoutLocation(Self.garage())
        #expect(app.trainingSettings.said == app.settings.said, "the same id again is a place of her own")
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        app.setWorkoutLocations([.fullGym], activeID: nil)
        #expect(app.household.gymKeeping.record == nil)
        // Gone by a sync: offered to the others again, and the household's once more when it is back.
        app.upsertWorkoutLocation(Self.garage())
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        app.settings.workoutLocations = [.fullGym]
        app.refreshHouseholdGymBoard()
        #expect(garage.board.place == nil && app.trainingSettings.said == app.settings.said && garage.board.offersSwitch(for: WorkoutLocation.fullGym.id))
        app.settings.workoutLocations.append(Self.garage())
        app.refreshHouseholdGymBoard()
        #expect(garage.board.isHouseholds(Self.garageID))
    }

    // MARK: - The decoy

    @Test func aDecoyShowsHerOwnListAndLeavesThePlanAlone() async throws {
        let disk = try Disk(), garage = try await Self.garage(disk: disk), app = garage.app
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let sessions = garage.plan()?.sessions.map(\.id)
        let file = try Data(contentsOf: disk.place.gymFile), record = app.household.gymKeeping.record
        app.duressSessionActive = true
        #expect(app.trainingSettings.said == app.settings.said && app.household.gym == HouseholdGymBoard() && !app.trainsInHouseholdGym)
        app.refreshTodaysGuidedPlanForChanges()
        app.reconcileGuidedRunFromAppGroup()
        #expect(garage.plan()?.sessions.map(\.id) == sessions, "a rebuild would be saved over the real plan")
        garage.actions.turnOff()
        garage.actions.save(Self.shared, HouseholdGymList())
        garage.actions.closeNews()
        await garage.runtime.gym?.settled()
        #expect(app.household.gymKeeping.record == record && app.household.gym == HouseholdGymBoard())
        #expect(try Data(contentsOf: disk.place.gymFile) == file)
        app.duressSessionActive = false
        app.applyHouseholdGate(force: true)
        app.refreshTodaysGuidedPlanForChanges()
        #expect(garage.board.isHouseholds(Self.garageID) && garage.plan()?.sessions.map(\.id) == sessions)
    }

    /// A limit set in the decoy builds the plan again there, on the place's own list. After it, the plan is the household's again.
    @Test func aPlanBuiltAgainInADecoyIsBroughtBackAfterIt() async throws {
        let garage = try await Self.garage(), app = garage.app
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        _ = app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        try #require(!garage.benchLifts().isEmpty && app.guidedPlanMemo.basis?.usesHouseholdGym == true)
        app.duressSessionActive = true
        var profile = app.settings.workoutProfile
        profile.injuryAreas[.knee] = .severe
        app.setWorkoutProfile(profile)
        app.refreshTodaysGuidedPlanForChanges()
        #expect(garage.benchLifts().isEmpty && app.guidedPlanMemo.basis?.usesHouseholdGym == nil)
        app.duressSessionActive = false
        app.applyHouseholdGate(force: true)
        app.refreshTodaysGuidedPlanForChanges()
        #expect(app.guidedPlanMemo.basis?.usesHouseholdGym == true && !garage.benchLifts().isEmpty)
    }

    /// A plan made in the decoy is on the place's own list. Mike's change, read as the decoy ends, must not say it is the household's.
    @Test func aPlanMadeInADecoyIsNotTakenForTheHouseholds() async throws {
        let garage = try await Self.garage(), app = garage.app
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        app.duressSessionActive = true
        _ = app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        #expect(garage.benchLifts().isEmpty)
        app.duressSessionActive = false
        try await garage.mike { $0.gear.insert("sled") }
        #expect(app.guidedPlanMemo.basis?.usesHouseholdGym == true && !garage.benchLifts().isEmpty)
    }

    /// Only whose list it is changed: the same equipment builds nothing again.
    @Test func aCopyOfTheSameListLeavesThePlanAlone() async throws {
        let garage = try await Self.garage(Self.garage([]))
        garage.actions.turnOn(Self.garageID, false, .asItIs)
        _ = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        let sessions = garage.plan()?.sessions.map(\.id)
        garage.actions.turnOff()
        #expect(garage.own.map(HouseholdGymList.init) == Self.shared && garage.plan()?.sessions.map(\.id) == sessions)
        #expect(garage.app.todaysGuidedPlanNotice == nil && garage.app.guidedPlanMemo.basis?.usesHouseholdGym == nil)
    }

    /// In a decoy the file is not read, whatever asks.
    @Test func theFileIsNotReadInADecoy() async throws {
        let disk = try Disk()
        var record = HouseholdGymRecord(household: "00")
        record.place = Self.garageID
        record.list = Self.shared
        #expect(disk.place.saveGym(record))
        let app = makeTestStore()
        Self.prepare(app, [Self.garage()], disk: disk)
        app.duressSessionActive = true
        app.openHouseholdGym(at: disk.place)
        app.householdCameToFront()
        app.refreshTodaysGuidedPlanForChanges()
        #expect(!app.household.gymKeeping.isRead && app.household.gymKeeping.record == nil && app.trainingSettings.said == app.settings.said)
    }

    // MARK: - Launch

    /// A household that isn't open yet, and a plan built on its list: opened again, the plan is the same one.
    @Test func openedAgainThePlanIsTheSame() async throws {
        let disk = try Disk(), garage = try await Self.garage(disk: disk)
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        let plan = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate)
        try await garage.mike { $0.gear.remove("weightBench") }
        #expect(garage.board.question != nil)

        // The plan's file first, as `prepare` looks at the question. `FernletStore.load` opens the gym first, and nothing looks there.
        let again = makeTestStore()
        again.guidedPlanFile = GuidedPlanFile(directory: disk.plans)
        again.openHouseholdGym(at: disk.place)
        Self.prepare(again, [Self.garage()], disk: disk)
        again.restoreTodaysGuidedPlanIfNeeded()
        #expect(again.currentGuidedWorkoutPlan?.sessions.map(\.id) == plan.sessions.map(\.id) && again.trainsInHouseholdGym)
        again.refreshHouseholdGymBoard()
        #expect(again.household.gym.isHouseholds(Self.garageID) && again.household.gym.hold == .gettingReady && again.household.gym.household == "Maple Street")
        #expect(again.household.gym.question?.gone == [.gear("weightBench")], "still asked")
    }

    /// The file is there and the phone is locked: today's plan is left alone until it reads.
    @Test func launchedWithTheFileLockedThePlanWaits() async throws {
        let disk = try Disk(), garage = try await Self.garage(disk: disk)
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        let plan = garage.app.commitTodaysGuidedWorkoutPlan(intensity: .moderate), path = disk.place.gymFile.path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: path)
        try #require((try? Data(contentsOf: disk.place.gymFile)) == nil, "this machine reads a file nobody may read")

        // The plan's file first, as `prepare` looks at the question. `FernletStore.load` opens the gym first, and nothing looks there.
        let again = makeTestStore()
        again.guidedPlanFile = GuidedPlanFile(directory: disk.plans)
        again.openHouseholdGym(at: disk.place)
        Self.prepare(again, [Self.garage()], disk: disk)
        #expect(!again.readHouseholdGym() && again.trainingSettings.said == again.settings.said)
        again.restoreTodaysGuidedPlanIfNeeded()
        again.refreshTodaysGuidedPlanForChanges()
        #expect(again.currentGuidedWorkoutPlan?.sessions.map(\.id) == plan.sessions.map(\.id))
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)
        again.refreshTodaysGuidedPlanForChanges()
        #expect(again.currentGuidedWorkoutPlan?.sessions.map(\.id) == plan.sessions.map(\.id) && again.trainsInHouseholdGym)
    }

    @Test func aDamagedFileIsNoMarkAndGoes() throws {
        let disk = try Disk()
        try Data("{\"place\":7".utf8).write(to: disk.place.gymFile)
        let app = makeTestStore()
        Self.prepare(app, [Self.garage()], disk: disk)
        app.openHouseholdGym(at: disk.place)
        #expect(app.household.gymKeeping.isRead && app.household.gymKeeping.record == nil && app.trainingSettings.said == app.settings.said)
        #expect(!FileManager.default.fileExists(atPath: disk.place.gymFile.path))
    }

    @Test func theRecordReadsWithoutAnyOfItsKeysAndIsWrittenOnlyWhereThereIsSomething() throws {
        let empty = try JSONDecoder().decode(HouseholdGymRecord.self, from: Data("{\"laterKey\":1}".utf8))
        #expect(empty == HouseholdGymRecord(household: "") && empty.isEmpty)
        var record = HouseholdGymRecord(household: "ab")
        record.place = Self.garageID
        record.hasOwnList = false
        record.list = Self.shared
        record.seen = HouseholdGymList()
        record.asked = HouseholdGymAsked(dayKey: "2026-12-13", list: Self.shared)
        record.left = HouseholdGymLeftNote(household: nil, place: Self.garageID, things: 1, isCopy: true, leftByChoice: false)
        #expect(try JSONDecoder().decode(HouseholdGymRecord.self, from: JSONEncoder().encode(record)) == record)
        let disk = try Disk()
        #expect(disk.place.saveGym(HouseholdGymRecord(household: "ab")) && !FileManager.default.fileExists(atPath: disk.place.gymFile.path))
        #expect(disk.place.saveGym(record) && FileManager.default.fileExists(atPath: disk.place.gymFile.path))
        #expect(!HouseholdPlace(folder: disk.folder.appendingPathComponent("gone")).saveGym(record), "nothing is made where no household is")
        #expect(disk.place.removeGym() && disk.place.removeGym())
    }

    /// Its household is gone from this device (the store was deleted): nothing waits for it.
    @Test func withItsHouseholdGoneTheMarkGoes() throws {
        let disk = try Disk()
        var record = HouseholdGymRecord(household: "ab")
        record.place = Self.garageID
        record.hasOwnList = false
        record.list = Self.shared
        #expect(disk.place.saveGym(record))
        let app = makeTestStore()
        Self.prepare(app, [Self.garage([])], disk: disk)
        app.openHouseholdGym(at: disk.place)
        #expect(app.trainsInHouseholdGym)
        app.householdGymCameToFront()
        #expect(app.trainingSettings.said == app.settings.said && app.settings.activeWorkoutLocation.ownedEquipment == Self.shared.equipment)
    }

    // MARK: - Delete Everything

    @Test func deleteEverythingTakesTheMarkAndLeavesTheOthersList() async throws {
        let disk = try Disk(), garage = try await Self.garage(disk: disk), app = garage.app
        garage.actions.turnOn(Self.garageID, true, .asItIs)
        #expect(FileManager.default.fileExists(atPath: disk.place.gymFile.path))
        app.householdWipeHook = { true }
        _ = await app.deleteAllData(includingHealthKitSamples: false)
        #expect(!FileManager.default.fileExists(atPath: disk.place.gymFile.path))
        #expect(app.household.gymKeeping.record == nil && app.household.gym == HouseholdGymBoard() && app.trainingSettings.said == app.settings.said)
        await garage.house.refresh(["mike"], rounds: 2)
        #expect(await garage.mikes() == Self.shared)
    }
}
