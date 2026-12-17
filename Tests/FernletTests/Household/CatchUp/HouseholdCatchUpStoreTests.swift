// HouseholdCatchUpStoreTests.swift
// Catching up in person as the app holds it (household step 3a): nothing made while it is off; made, stopped and let
// go of with the household; the gate closed before the radio stops; Delete Everything's order; cooking on any tab; and
// what is told to the desk, the radio and "Last caught up". The household, its session, its store and the desk are real,
// in memory; the radio only writes down what it was told. No test here starts Bonjour or reads the keychain.

import CloudKitSync
import FernletDomainModel
import Foundation
import ProximityKit
import SwiftUI
import Testing
@testable import Fernlet
@testable import FernletHousehold
@testable import FernletSocial

/// A radio that writes down what it was told, and whether the household's gate was open then.
@MainActor
final class WrittenDownRadio: HouseholdCatchUpRadioing {
    enum Told: Equatable { case start, refresh, changedHere, stop(gateOpen: Bool), wipe }

    private(set) var told: [Told] = []
    private(set) var isListening = false
    var onCaughtUp: ((HouseholdMemberID, Data) -> Void)?
    var onLearned: (() -> Void)?
    var gateIsOpen: () -> Bool = { true }
    /// Called at the wipe of its keys.
    var atWipe: () -> Void = {}

    func start() { isListening = true; told.append(.start) }
    func stop() { isListening = false; told.append(.stop(gateOpen: gateIsOpen())) }
    /// The radio stood itself down, as it does when the local network is refused.
    func fails() { isListening = false }
    func refresh() { told.append(.refresh) }
    func changedHere() { told.append(.changedHere) }
    func wipeIdentityForDeleteAll() throws { told.append(.wipe); atWipe() }

    func count(_ what: Told) -> Int { told.filter { $0 == what }.count }
    var stops: [Told] { told.filter { if case .stop = $0 { true } else { false } } }
}

@MainActor
@Suite(.serialized)
struct HouseholdCatchUpStoreTests {
    /// Every radio a store made, weakly, in order.
    @MainActor private final class Made {
        struct Weak { weak var radio: WrittenDownRadio? }
        var radios: [Weak] = []
        var newest: WrittenDownRadio? { radios.last?.radio }
    }

    /// Maple Street (Mike, Rae and Sam, and Rae's iPad) with Rae's phone open in `app`, in front on Home.
    private struct Scene {
        let house: SimHouse
        let app: FernletStore
        let made: Made
        let runtime: HouseholdRuntime
        @MainActor var radio: WrittenDownRadio? { made.newest }
    }

    private func store(for phone: SimPhone, of house: SimHouse, isOn: Bool = true) -> (FernletStore, Made) {
        let app = HouseholdAppRig.store(identity: phone.identity, cloud: house.cloud, client: "rae-app", member: phone.member)
        let made = Made()
        app.householdCatchUpForTesting = isOn
        app.householdCatchUpRadioMaker = { _, _ in
            let radio = WrittenDownRadio()
            made.radios.append(.init(radio: radio))
            return radio
        }
        return (app, made)
    }

    private func maple(isOn: Bool = true) async throws -> Scene {
        let house = SimHouse()
        // The app reads this device's clock: the house lives now too.
        await house.advance(Date().timeIntervalSince(await house.now) - 3_600)
        try await house.foundHousehold(["mike", "rae", "sam"])
        let rae = await house.phone("rae")
        try await house.join("rae-ipad", host: "rae", as: rae.member)
        await house.refreshAll(rounds: 3)
        let (app, made) = store(for: rae, of: house, isOn: isOn)
        app.selectedTab = .home
        edge(app)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        made.newest?.gateIsOpen = { [gate = runtime.gate] in gate.isOpen }
        if isOn { #expect(await HouseholdAppRig.wait { made.newest?.isListening == true }, "precondition: the radio runs on Home") }
        return Scene(house: house, app: app, made: made, runtime: runtime)
    }

    /// One scene edge, as `FernletApp` hands it.
    private func edge(_ app: FernletStore, _ phase: ScenePhase = .active, duress: Bool = false) {
        app.applyProximityRunPolicy(scenePhase: phase, protectedDataAvailable: true, duressSessionActive: duress)
    }

    // MARK: - Off

    /// Turned off (the build's flag, here the Debug hook in its place): with a household open, at work and in front, nothing
    /// of it exists and no edge makes it.
    @Test func withTheBuildsFlagOffNothingIsMade() async throws {
        #expect(HouseholdBuild.catchesUpInPerson, "switched on with households")
        let scene = try await maple(isOn: false)
        #expect(!scene.app.householdCatchesUpInPerson)
        await scene.runtime.refresher.pulledDown()
        scene.app.householdCameToFront()
        scene.app.householdDidEdit()
        scene.app.selectedTab = .food
        edge(scene.app)
        scene.app.cookingScreenAppeared(UUID())
        await letThingsHappen()
        #expect(scene.made.radios.isEmpty && scene.app.householdCatchUp == nil && scene.app.householdRadioToForget == nil)
        #expect(scene.app.proximityRunVerdict?.householdCatchUp == .stop)
        #expect(try scene.runtime.store?.loadToday() == nil, "and no board was written")
        #expect(await scene.app.setHouseholdCatchUp(isOn: false) == false, "there is nothing to turn off")
        #expect(scene.app.household.model.catchUpIsOn == nil, "nor a switch to show")
    }

    /// A shipped build reads the constant and nothing else: the ways a Debug build has are compiled out of it, and nothing
    /// in the app can write the constant.
    @Test func onlyADebugBuildCanTurnItOnBeforeItsTime() throws {
        let source = try RepoRoot.source("App/Fernlet/FernletStore+HouseholdCatchUp.swift")
        #expect(source.contains(/var householdCatchesUpInPerson: Bool \{\s+#if DEBUG\s+if let forced = householdCatchUpForTesting \{ return forced \}\s+if HouseholdTestScenes\.catchUpIsOn \{ return true \}\s+#endif\s+return HouseholdBuild\.catchesUpInPerson\s+\}/))
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        let hook = try #require(store.range(of: "var householdCatchUpForTesting"))
        let opened = store[..<hook.lowerBound].range(of: "#if DEBUG", options: .backwards)?.lowerBound
        let closed = store[..<hook.lowerBound].range(of: "#endif", options: .backwards)?.lowerBound ?? store.startIndex
        #expect(opened.map { $0 > closed } == true, "the test's switch is only in a Debug build")
        let scenes = try RepoRoot.source("App/Fernlet/World/Household/HouseholdTestScenes.swift")
        let guarded = try #require(scenes.range(of: "#if DEBUG")?.lowerBound)
        #expect(guarded < (try #require(scenes.range(of: "catchUpIsOn")?.lowerBound)) && scenes.hasSuffix("#endif\n"))
        let build = try RepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdAccount.swift")
        #expect(build.contains("public static let catchesUpInPerson = true"))
    }

    // MARK: - On and off with the household

    @Test func itIsMadeOnceAndRunsOnlyWhereThePolicySays() async throws {
        let scene = try await maple()
        let app = scene.app
        let radio = try #require(scene.radio)
        app.householdCameToFront()
        await scene.runtime.refresher.pulledDown()
        #expect(scene.made.radios.count == 1 && app.householdCatchUp?.radio === radio)
        #expect(radio.count(.start) == 1)
        app.selectedTab = .social
        edge(app)
        #expect(!radio.isListening, "off on Friends")
        app.selectedTab = .move
        edge(app)
        #expect(radio.isListening)
        edge(app, .inactive)
        #expect(radio.isListening, "a sheet, Control Center or a call banner leaves it on")
        radio.fails()
        edge(app)
        #expect(radio.isListening, "one that stood itself down is started again at the next edge")
        edge(app, .background)
        #expect(!radio.isListening)
        edge(app)
        #expect(radio.isListening)
    }

    @Test func aDecoyStopsItAtOnceBehindAClosedGateAndMakesNone() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        scene.app.duressSessionActive = true
        #expect(!radio.isListening, "with no edge of the scene in between")
        #expect(radio.stops == [.stop(gateOpen: false)], "the gate was closed first")
        edge(scene.app, duress: true)
        let refreshes = radio.count(.refresh)
        scene.app.householdCameToFront()
        scene.app.cookingScreenAppeared(UUID())
        #expect(!radio.isListening && radio.count(.refresh) == refreshes, "nothing is asked of it in a decoy")
        scene.app.duressSessionActive = false
        edge(scene.app)
        #expect(await HouseholdAppRig.wait { radio.isListening }, "and it goes on after it")

        // The radios' edge may hear of a decoy before the store's own flag does: the gate is closed first then too.
        edge(scene.app, duress: true)
        #expect(radio.stops == [.stop(gateOpen: false), .stop(gateOpen: false)])

        // A household opened in a decoy makes none.
        let rae = await scene.house.phone("rae")
        let (other, made) = store(for: rae, of: scene.house)
        other.duressSessionActive = true
        other.installHouseholdRuntime(scene.runtime)
        edge(other, duress: true)
        #expect(made.radios.isEmpty && other.householdCatchUp == nil)
    }

    @Test func theAgePauseStopsItBehindAClosedGateAndTheEndOfThePauseBringsItBack() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        scene.app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        scene.app.applyProximityRunPolicy(duressSessionActive: false)
        #expect(radio.stops == [.stop(gateOpen: false)] && !radio.isListening)
        scene.app.ageAssurance.applyDetermination(lowerBound: 18, upperBound: nil, provenance: nil, hasCommunicationLimits: false)
        scene.app.applyProximityRunPolicy(duressSessionActive: false)
        #expect(await HouseholdAppRig.wait { radio.isListening })
    }

    @Test func anotherAppleAccountStopsIt() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        let catchUp = try #require(scene.app.householdCatchUp)
        catchUp.heard(anotherAccount: true)
        #expect(!radio.isListening && !catchUp.hasSomebodyToFind)
        catchUp.heard(anotherAccount: false)
        #expect(radio.isListening)
    }

    /// Nothing is looked for before the carrier said once whose account this is.
    @Test func itWaitsForTheFirstWordOfTheAccount() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["rae", "sam"])
        let rae = await house.phone("rae")
        let gate = HouseholdRunGate()
        gate.open()
        let store = try HouseholdLocalStore(inMemory: true)
        let catchUp = try HouseholdCatchUp(session: rae.session, store: store, seat: HouseholdSeat(await rae.replica), gate: gate,
                                           radio: { _, _ in WrittenDownRadio() })
        catchUp.tend()
        await letThingsHappen()
        #expect(!catchUp.hasSomebodyToFind)
        catchUp.heard(anotherAccount: false)
        #expect(catchUp.hasSomebodyToFind)
    }

    // MARK: - The end

    /// Radio off, then the household's store emptied, and the radio's copy of the keys last, with the other radios'. Then
    /// nothing of it is left.
    @Test func deleteEverythingStopsItFirstAndWipesItsKeysLast() async throws {
        let scene = try await maple()
        let app = scene.app
        let store = try #require(scene.runtime.store)
        #expect(await app.setHouseholdCatchUp(isOn: false))
        #expect(await app.setHouseholdCatchUp(isOn: true))
        #expect(try store.loadToday() != nil, "precondition: there is a board to wipe")
        #expect(await HouseholdAppRig.wait { scene.radio?.isListening == true })
        scene.radio?.gateIsOpen = { [gate = scene.runtime.gate] in gate.isOpen }
        let stopsBefore = scene.radio?.stops.count ?? 0
        weak let catchUp = app.householdCatchUp
        weak let desk = app.householdCatchUp?.desk
        var atTheHousehold: (listening: Bool, board: Bool, wiped: Bool, kept: Bool)?
        app.householdWipeHook = { [weak app, weak radio = scene.radio] in
            atTheHousehold = (radio?.isListening ?? true, (try? store.loadToday()) != nil, radio?.count(.wipe) != 0,
                              app?.householdRadioToForget === radio)
            return true
        }
        var keysGone = false
        scene.radio?.atWipe = { keysGone = true }
        let newStops: [WrittenDownRadio.Told] = await { [weak radio = scene.radio] in
            // Held here until the wipe is over, to read what it was told.
            let held = radio
            _ = await app.deleteAllData(includingHealthKitSamples: false)
            return Array((held?.stops ?? []).dropFirst(stopsBefore))
        }()
        #expect(atTheHousehold?.listening == false, "the radio was off before the household's places went")
        #expect(atTheHousehold?.board == false, "and its board emptied")
        #expect(atTheHousehold?.wiped == false && atTheHousehold?.kept == true, "its keys go later, with the other radios'")
        #expect(keysGone)
        #expect(newStops.allSatisfy { $0 == .stop(gateOpen: false) } && !newStops.isEmpty)
        #expect(app.householdCatchUp == nil && app.householdRadioToForget == nil)
        #expect(await HouseholdAppRig.wait { catchUp == nil && desk == nil && scene.radio == nil }, "nothing of it is left")
        #expect(try store.loadToday() == nil, "and nothing wrote behind the wipe")
        #expect(!scene.runtime.gate.isOpen)
    }

    @Test func forgettingHereAndBeginningAnotherLetGoOfIt() async throws {
        let scene = try await maple()
        let app = scene.app
        weak let first = app.householdCatchUp
        // Another household begins here: the one that was open gives way, its radio and board with it.
        let other = SimHouse()
        try await other.foundHousehold(["rae-again", "sam"])
        _ = try await HouseholdAppRig.open("rae-again", of: other, in: app)
        #expect(await HouseholdAppRig.wait { first == nil })
        #expect(scene.made.radios.count == 2 && scene.made.radios[0].radio == nil)
        #expect(app.householdCatchUp?.seat.household == app.householdRuntime?.seat.household)
        weak let second = app.householdCatchUp
        #expect(await app.forgetHouseholdHere())
        #expect(app.householdCatchUp == nil && app.householdRadioToForget == nil)
        #expect(await HouseholdAppRig.wait { second == nil && scene.made.newest == nil })
    }

    @Test func beingTakenOutStopsItAndALeaverStillSaysGoodbye() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        let rae = await scene.house.phone("rae")
        // Rae leaves: those near may still hear of it, and nothing else of hers goes (the core's rule).
        #expect(await scene.app.leaveHousehold())
        #expect(await HouseholdAppRig.wait { await scene.runtime.session.replica.status != .active })
        await letThingsHappen()
        #expect(radio.isListening, "the goodbye")

        let taken = try await maple()
        let mike = await taken.house.phone("mike")
        try await mike.session.takeOut(await taken.house.phone("rae").member, now: Date())
        await taken.house.refresh(["mike"])
        await taken.runtime.refresher.pulledDown()
        #expect(await HouseholdAppRig.wait { taken.radio?.isListening == false }, "taken out: nobody to look for")
        #expect(taken.app.householdCatchUp?.hasSomebodyToFind == false)
        _ = rae
    }

    // MARK: - What is told to whom

    /// A block is applied to the board and the others near hear of the rewritten rows; its end reaches the radio too.
    @Test func aBlockWritesOnesOwnThingsAgainAndTheRadioReadsAgain() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        let desk = try #require(scene.app.householdCatchUp?.desk)
        let sam = await scene.house.phone("sam")
        #expect(try await desk.put(.dish, item: .random(), body: Data("stew".utf8), keepUntil: Date() + 86_400, now: Date()))
        #expect(await desk.board.shown(.dish, blocked: [], now: Date()).map(\.header.passing) == [.anyone], "precondition")
        let before = radio.count(.refresh)
        scene.app.blockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await desk.board.shown(.dish, blocked: [], now: Date()).map(\.header.passing) == [.ownersDevices] })
        #expect(await HouseholdAppRig.wait { radio.count(.changedHere) == 1 })
        #expect(radio.count(.refresh) > before, "and a connection with Sam ends")
        #expect(await desk.partners(now: Date()).contains { $0.member == sam.member } == false)
        let blocked = radio.count(.refresh)
        scene.app.unblockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await scene.runtime.session.replica.blocked.isEmpty && radio.count(.refresh) > blocked })
        #expect(await desk.partners(now: Date()).contains { $0.member == sam.member })
    }

    /// Who is in changed at a refresh: the desk is held to the new roster and the radio reads again whom to look for.
    @Test func aRosterThatChangedReachesTheDeskAndTheRadio() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        let desk = try #require(scene.app.householdCatchUp?.desk)
        let before = (radio.count(.refresh), await desk.partners(now: Date()).count)
        try await scene.house.join("mia", host: "mike")
        await scene.house.refresh(["mia", "mike"])
        await scene.runtime.refresher.pulledDown()
        #expect(await HouseholdAppRig.wait { await desk.partners(now: Date()).count == before.1 + 1 })
        #expect(radio.count(.refresh) > before.0)
    }

    @Test func aFinishedCatchUpMovesLastCaughtUpButNeverForOnesOwnDevice() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        let sam = await scene.house.phone("sam"), ipad = await scene.house.phone("rae-ipad")
        #expect(await HouseholdAppRig.wait { scene.app.household.deviceOwners.count >= 4 })
        radio.onCaughtUp?(ipad.member, ipad.identity.keys.signing)
        #expect(scene.app.household.caughtUp.byMember.isEmpty, "one's own iPad is nobody met")
        radio.onCaughtUp?(sam.member, sam.identity.keys.signing)
        #expect(Set(scene.app.household.caughtUp.byMember.keys) == [sam.member])
        radio.onCaughtUp?(scene.runtime.seat.person, sam.identity.keys.signing)
        #expect(scene.app.household.caughtUp.byMember.count == 1)
    }

    @Test func whatACatchUpTaughtIsTendedAndNewsOfWhoIsInRefreshesTheHousehold() async throws {
        let house = SimHouse()
        try await house.foundHousehold(["rae", "sam"])
        let rae = await house.phone("rae")
        let gate = HouseholdRunGate()
        gate.open()
        let catchUp = try HouseholdCatchUp(session: rae.session, store: try HouseholdLocalStore(inMemory: true),
                                           seat: HouseholdSeat(await rae.replica), gate: gate, radio: { _, _ in WrittenDownRadio() })
        var refreshes = 0
        catchUp.onRosterLearned = { refreshes += 1 }
        catchUp.heard(anotherAccount: false)
        #expect(await HouseholdAppRig.wait { catchUp.hasSomebodyToFind })
        catchUp.radio.onLearned?()
        await letThingsHappen()
        #expect(refreshes == 0, "a dish is no news of who is in")
        try await house.join("mia", host: "sam")
        await house.refresh(["mia", "sam", "rae"])
        catchUp.radio.onLearned?()
        #expect(await HouseholdAppRig.wait { refreshes == 1 })
        gate.close(because: .decoy)
        catchUp.radio.onLearned?()
        await letThingsHappen()
        #expect(refreshes == 1)
    }

    // MARK: - The switch

    @Test func theSwitchIsThisDevicesAndLasts() async throws {
        let scene = try await maple()
        let radio = try #require(scene.radio)
        #expect(await scene.app.setHouseholdCatchUp(isOn: false))
        #expect(!radio.isListening && scene.app.householdCatchUp?.switchIsOn == false)
        edge(scene.app, .background)
        edge(scene.app)
        #expect(!radio.isListening, "off stays off")
        // As after a new launch: read from the store again.
        let store = try #require(scene.runtime.store)
        let again = try HouseholdCatchUp(session: scene.runtime.session, store: store, seat: scene.runtime.seat,
                                         gate: scene.runtime.gate, radio: { _, _ in WrittenDownRadio() })
        #expect(!again.switchIsOn)
        #expect(await scene.app.setHouseholdCatchUp(isOn: true))
        #expect(await HouseholdAppRig.wait { radio.isListening })
        // The page: its switch says so, and turns it.
        #expect(await HouseholdAppRig.wait { scene.app.household.model.catchUpIsOn == true })
        #expect(await scene.app.household.actions.setCatchUp(false))
        #expect(await HouseholdAppRig.wait { scene.app.household.model.catchUpIsOn == false })
        #expect(!radio.isListening)
        #expect(await scene.app.household.actions.setCatchUp(true))
        #expect(await HouseholdAppRig.wait { radio.isListening })
        scene.app.duressSessionActive = true
        #expect(await scene.app.setHouseholdCatchUp(isOn: false) == false, "not in a decoy")
        #expect(await scene.app.householdCatchUp?.desk.board.isOn == true)
    }

    /// Settings search names the switch only where the household's page has it.
    @Test func theSearchFindsTheSwitchOnlyWhereThereIsOne() async throws {
        func found(_ query: String, _ app: FernletStore, _ languages: InputLanguages = InputLanguages([])) -> [String] {
            SettingsSearchIndex.results(for: query, languages: languages, met: app.settingsSearchRequirementsMet).map(\.title)
        }
        let off = try await maple(isOn: false)
        #expect(!found("catch up in person", off.app).contains("Catch up in person"))
        #expect(!found("leftovers", off.app).contains("Catch up in person"))
        let scene = try await maple()
        #expect(found("catch up in person", scene.app).contains("Catch up in person"))
        #expect(found("ponerse al día", scene.app, InputLanguages([.spanish])).contains("Catch up in person"))
        scene.app.duressSessionActive = true
        #expect(!found("catch up in person", scene.app).contains("Catch up in person"), "nothing of a household in a decoy")
    }

    // MARK: - Cooking

    @Test func cookingKeepsItOnOnEveryTabUntilTheLastScreenIsGone() async throws {
        let scene = try await maple()
        let app = scene.app
        let radio = try #require(scene.radio)
        app.selectedTab = .personal
        edge(app)
        #expect(!radio.isListening)
        let lower = CookingScreenClaim()
        lower.take(in: app)
        lower.take(in: app)
        #expect(radio.isListening, "a cooking screen on Private")
        var upper: CookingScreenClaim? = CookingScreenClaim()
        upper?.take(in: app)
        lower.giveBack()
        #expect(radio.isListening, "another one is still open")
        upper = nil
        #expect(!radio.isListening && app.cookingScreens.isEmpty, "torn down without a word")
        lower.giveBack()
        #expect(app.cookingScreens.isEmpty)
        edge(app, .background)
        lower.take(in: app)
        #expect(!radio.isListening, "never in the background")
    }

    /// The one screen that cooks says so itself, at its own appearing and disappearing.
    @Test func theCookingScreenTakesAndGivesBackItsOwnClaim() throws {
        let view = try RepoRoot.source("App/Fernlet/CookingMode.swift")
        let appears = try #require(MeshRoutedSourceScan.bracedBody(after: ".onAppear {\n            cookingClaim", in: view) ?? view.range(of: ".onAppear {\n            cookingClaim.take(in: store)").map { String(view[$0]) })
        #expect(appears.contains("cookingClaim.take(in: store)"))
        #expect(view.components(separatedBy: "cookingClaim.take(").count == 2 && view.components(separatedBy: "cookingClaim.giveBack()").count == 2)
        #expect(view.contains("isCookingScreenOpen = false\n            cookingClaim.giveBack()"))
    }

    // MARK: - The wall

    /// The app's files that name what passes only in person, one by one. None of them names a shelf or a carrier.
    @Test func onlyTheseFilesOfTheAppNameATodayRow() throws {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "App").mapValues { MeshRoutedSourceScan.codeOnly($0) }
        #expect(sources.count >= 100)
        let naming = sources.filter { $0.value.contains("HouseholdToday") }
        #expect(Set(naming.keys.map { URL(fileURLWithPath: $0).lastPathComponent })
            == ["HouseholdCatchUp.swift", "FernletStore+HouseholdCatchUp.swift"])
        for word in ["HouseholdTransporting", "HouseholdSealedRecord", "HouseholdSealer", "HouseholdOutbox", "HouseholdCloud", "CKRecord", "import CloudKit"] {
            #expect(naming.values.allSatisfy { !$0.contains(word) }, "\(word) beside a today row")
        }
    }
}
