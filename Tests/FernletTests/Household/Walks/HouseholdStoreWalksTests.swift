import DiaryStore
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet
@testable import FernletHousehold
@testable import FernletSocial

/// Walks together on the store (household step 4c). Two rigs: Rae's phone alone as a store with Mike simulated (the switch, its file,
/// the decoy, the age pause, Delete Everything), and Maple Street with Fernlet on every phone (`HouseholdTableHome`), whose catch-ups
/// in person carry the walk and the join. The hangout's half is `WalkRig`'s exchange, handed to the store.
@MainActor
@Suite(.serialized)
struct HouseholdStoreWalksTests {
    /// Where a household with files lives in one test.
    private final class Disk {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-walks-\(UUID().uuidString)", isDirectory: true)
        var place: HouseholdPlace { HouseholdPlace(folder: folder) }
        init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        deinit { try? FileManager.default.removeItem(at: folder) }
    }

    /// Rae and Mike in Maple Street; Rae's phone is a store, walks together on, the hangout `hangout`.
    private static func rae(disk: Disk? = nil, hangout given: WalkRig? = nil) async throws -> (app: FernletStore, runtime: HouseholdRuntime) {
        let hangout = given ?? WalkRig()
        hangout.clock = Date()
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
        app.household.walksForTesting = true
        app.household.walkHangoutForTesting = hangout.exchange
        app.household.walkHangoutIsGoingForTesting = false
        if let disk {
            let kept = disk.place
            app.householdRuntimeMaker.place = { kept }
        }
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app)
        await runtime.refresher.pulledDown()
        await HouseholdAppRig.wait { app.household.model.people.count == 2 && app.household.model.householdWord == "Maple Street" }
        app.publishHouseholdWalks()
        return (app, runtime)
    }

    /// Maple Street with Fernlet on each phone, walks together on, each phone's hangout its own rig.
    private static func home(_ labels: [String] = ["mike", "rae"],
                             names: [String: String] = [:]) async throws -> (HouseholdTableHome, [String: WalkRig]) {
        let home = try await HouseholdTableHome.make(labels, names: names)
        var rigs: [String: WalkRig] = [:]
        for label in labels {
            let app = home.app(label), rig = WalkRig()
            rig.clock = Date()
            app.household.walksForTesting = true
            app.household.walkHangoutForTesting = rig.exchange
            // A hangout is going, so the switch shows on every phone; who hears what is the test's own.
            app.household.walkHangoutIsGoingForTesting = true
            app.openHouseholdWalks(at: nil)
            app.refreshHouseholdWalks()
            await app.householdWalksSettled()
            rigs[label] = rig
        }
        return (home, rigs)
    }

    /// Starts a walk on `label`'s phone as the map does, joining `with` when given.
    private static func walk(_ home: HouseholdTableHome, _ label: String, with names: [String] = []) async {
        home.app(label).startWorldWalk(decidesByPace: true, walkedWith: names)
        await home.app(label).householdWalksSettled()
    }

    /// Mike and Rae catch up in person, and walks together on both reads what came.
    private static func meet(_ home: HouseholdTableHome, _ one: String = "mike", _ other: String = "rae") async throws {
        try await home.meet(one, other)
        for label in [one, other] {
            home.app(label).refreshHouseholdWalks()
            await home.app(label).householdWalksSettled()
        }
    }

    // MARK: - The switch

    @Test func withoutAHouseholdThereIsNoSwitchAndNothingOffered() {
        let app = makeTestStore()
        app.household.walksForTesting = true
        app.household.walkHangoutIsGoingForTesting = true
        app.applyHouseholdGate(force: true)
        app.publishHouseholdWalks()
        #expect(app.householdWalksSwitch == nil && app.household.walks == HouseholdWalksBoard(), "4c is part of the household")
    }

    @Test func theSwitchShowsWhereSomebodyCouldJoinOffAtFirstAndIsKeptInTheFile() async throws {
        let disk = try Disk(), rae = try await Self.rae(disk: disk)
        #expect(rae.app.household.walks.letJoin == nil, "somebody else lives here, but nobody is near: not asked (owner, 2026-12-17)")
        rae.app.household.walkHangoutIsGoingForTesting = true
        rae.app.publishHouseholdWalks()
        #expect(rae.app.household.walks.letJoin == HouseholdWalksSwitch(isOn: false, reach: .householdAndHangout("Maple Street")),
                "off at first; with catching up in person switched on, the household can see it too (m2)")
        rae.app.setHouseholdWalksLetJoin(true)
        #expect(rae.app.household.walks.letJoin?.isOn == true)
        guard case .record(let record) = disk.place.readWalks() else {
            Issue.record("the switch was not written")
            return
        }
        #expect(record.letJoin && record.household == rae.runtime.household.hex)
        rae.app.household.walksKeeping = HouseholdWalksKeeping()
        rae.app.openHouseholdWalks(at: disk.place)
        rae.app.publishHouseholdWalks()
        #expect(rae.app.household.walks.letJoin?.isOn == true, "it stays on next time")
    }

    @Test func aloneTheSwitchShowsOnlyWithAHangout() async throws {
        let rae = try await Self.rae()
        var model = rae.app.household.model
        model.people = model.people.filter(\.isMe)
        rae.app.household.show(model)
        rae.app.publishHouseholdWalks()
        #expect(rae.app.household.walks.letJoin == nil, "living alone, no hangout: today's card (m1)")
        rae.app.setHouseholdWalksLetJoin(true)
        #expect(rae.app.householdWalksRecord?.letJoin == false, "a hidden switch can't be turned on")
        rae.app.household.walkHangoutIsGoingForTesting = true
        rae.app.publishHouseholdWalks()
        #expect(rae.app.household.walks.letJoin != nil, "a hangout is going: friends there could join")
    }

    @Test func inADecoyThereIsNothingAndNothingIsSent() async throws {
        let hangout = WalkRig()
        let rae = try await Self.rae(hangout: hangout)
        let mia = hangout.link("Mia")
        rae.app.household.walkHangoutIsGoingForTesting = true
        rae.app.setHouseholdWalksLetJoin(true)
        hangout.receive(HouseholdWalkExchangeTests.message(.offer, at: hangout.clock), from: mia)
        #expect(rae.app.household.walks.offers.count == 1)
        rae.app.duressSessionActive = true
        rae.app.applyHouseholdGate()
        #expect(rae.app.household.walks == HouseholdWalksBoard() && rae.app.householdWalksSwitch == nil)
        #expect(hangout.exchange.offers.isEmpty, "the hangout's offers are forgotten")
        hangout.receive(HouseholdWalkExchangeTests.message(.offer, at: hangout.clock), from: mia)
        #expect(hangout.exchange.offers.isEmpty, "and none is heard")
        rae.app.startWorldWalk(decidesByPace: true)
        await rae.app.householdWalksSettled()
        #expect(hangout.sentSlots(.offer).isEmpty && rae.app.household.walksLive.own == nil, "a decoy's walk is offered to nobody")
        #expect(await rae.app.joinHouseholdWalk(mia.signingKey.hexForTest) == nil)
        rae.app.worldWalk.cancel()
        rae.app.duressSessionActive = false
    }

    @Test func pausedByAgeThereIsNoSwitch() async throws {
        let rae = try await Self.rae()
        rae.app.ageAssurance.applyDetermination(lowerBound: nil, upperBound: nil, provenance: nil, hasCommunicationLimits: true)
        rae.app.applyHouseholdGate()
        #expect(rae.app.householdWalksSwitch == nil && rae.app.household.walks == HouseholdWalksBoard())
    }

    @Test func theFileIsNeverReadInADecoy() throws {
        let disk = try Disk()
        #expect(disk.place.saveWalks(HouseholdWalksRecord(household: "00", letJoin: true)))
        let app = makeTestStore()
        app.household.walksForTesting = true
        app.duressSessionActive = true
        app.openHouseholdWalks(at: disk.place)
        app.householdCameToFront()
        #expect(!app.household.walksKeeping.isRead && app.household.walksKeeping.record == nil)
    }

    @Test func deleteEverythingTakesTheFileAndTheOffers() async throws {
        let disk = try Disk(), hangout = WalkRig()
        let rae = try await Self.rae(disk: disk, hangout: hangout)
        rae.app.household.walkHangoutIsGoingForTesting = true
        rae.app.setHouseholdWalksLetJoin(true)
        hangout.receive(HouseholdWalkExchangeTests.message(.offer, at: hangout.clock), from: hangout.link("Mia"))
        #expect(FileManager.default.fileExists(atPath: disk.place.walksFile.path) && !hangout.exchange.offers.isEmpty)
        rae.app.householdWipeHook = { true }
        _ = await rae.app.deleteAllData(includingHealthKitSamples: false)
        #expect(!FileManager.default.fileExists(atPath: disk.place.walksFile.path))
        #expect(rae.app.household.walksKeeping.record == nil && rae.app.household.walks == HouseholdWalksBoard())
        #expect(hangout.exchange.offers.isEmpty)
    }

    // MARK: - The household's radio

    @Test func aWalkIsOfferedCloseByOnlyWithTheSwitchOn() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae")
        mike.publishHouseholdWalks()
        #expect(mike.household.walks.letJoin?.reach == .householdAndHangout("Household"), "no name yet: the word")
        await Self.walk(home, "mike")
        try await Self.meet(home)
        #expect(rae.household.walks.offers.isEmpty, "Mike's switch is off: nothing goes on the radio")
        _ = mike.endWorldWalk()
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike")
        #expect(mike.household.walksLive.own?.onRadio == true)
        try await Self.meet(home)
        #expect(await HouseholdAppRig.wait { rae.household.walks.offers.map(\.name) == ["Mike"] })
        #expect(mike.household.walks.offers.isEmpty, "never one's own walk")
        // Mike's iPhone is no longer here: no offer, though the row is still on the board.
        home.radios["rae"]?.iPhonesHere = []
        rae.publishHouseholdWalks()
        #expect(rae.household.walks.offers.isEmpty, "close by only")
        _ = mike.endWorldWalk()
    }

    /// With no hangout, a household phone close by is what makes the switch show (owner, 2026-12-17).
    @Test func aHouseholdPhoneCloseByShowsTheSwitch() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike")
        mike.household.walkHangoutIsGoingForTesting = false
        try await Self.meet(home)
        mike.publishHouseholdWalks()
        #expect(mike.householdWalksHousemateIsNear && mike.household.walks.letJoin != nil)
        home.radios["mike"]?.iPhonesHere = []
        mike.publishHouseholdWalks()
        #expect(mike.household.walks.letJoin == nil, "nobody near: not asked")
    }

    @Test func joiningStartsOnesOwnWalkWithMikeAndMikeHearsRaeCameToo() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike")
        try await Self.meet(home)
        let offer = try #require(rae.household.walks.offers.first)
        #expect(!rae.worldWalk.isRecording)
        let name = await rae.joinHouseholdWalk(offer.id)
        #expect(name == "Mike")
        await Self.walk(home, "rae", with: [name ?? ""])
        #expect(rae.household.walks.walkedWith == ["Mike"] && rae.household.walks.joined == "Mike", "With Mike, and the note")
        #expect(rae.household.walks.offers.isEmpty, "Mike is not offered again: he is on this walk")
        try await Self.meet(home)
        #expect(await HouseholdAppRig.wait { mike.household.walks.walkedWith == ["Rae"] })
        #expect(mike.household.walks.cameToo?.name == "Rae" && mike.household.walksLive.told == ["Rae"])
        try await Self.meet(home)
        #expect(mike.household.walksLive.told == ["Rae"] && mike.worldWalk.walkedWith == ["Rae"], "once per person")
        // Ending Rae's walk leaves Mike's.
        let raes = try #require(rae.endWorldWalk())
        #expect(mike.worldWalk.isRecording && !rae.worldWalk.isRecording)
        #expect(rae.diary.loadDay(for: raes.dayKey).workouts.first { $0.id == raes.id }?.walkedWith == ["Mike"])
        #expect(raes.walkedWith == ["Mike"] && rae.household.walks.walkedWith.isEmpty)
        let mikes = try #require(mike.endWorldWalk())
        #expect(mike.diary.loadDay(for: mikes.dayKey).workouts.first { $0.id == mikes.id }?.walkedWith == ["Rae"])
    }

    @Test func walkingAlreadyWalkWithMikeAddsHimWithoutARestart() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "rae")
        let started = rae.worldWalk.started, item = rae.worldWalk.walkItem
        await Self.walk(home, "mike")
        try await Self.meet(home)
        let card = WorldQuickStart.card(for: Self.context(rae, walking: true))
        guard case .walkWith(let row)? = card?.options.first else {
            Issue.record("no Walk with Mike first")
            return
        }
        #expect(row.name == "Mike" && card?.heading == .walking)
        #expect(card?.walkNote == .keepsGoing("Mike"))
        let offer = try #require(rae.household.walks.offers.first)
        #expect(await rae.joinHouseholdWalk(offer.id) == "Mike")
        #expect(rae.worldWalk.started == started && rae.worldWalk.walkItem == item, "nothing restarts")
        #expect(rae.worldWalk.walkedWith == ["Mike"] && rae.household.walks.walkedWith == ["Mike"])
        _ = rae.endWorldWalk()
        _ = mike.endWorldWalk()
    }

    @Test func aWalkThatWentIsNotJoined() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike")
        try await Self.meet(home)
        let offer = try #require(rae.household.walks.offers.first)
        _ = mike.endWorldWalk()
        await mike.householdWalksSettled()
        try await Self.meet(home)
        #expect(rae.household.walks.offers.isEmpty, "over: the offer goes")
        #expect(await rae.joinHouseholdWalk(offer.id) == nil, "the card then says it isn't close by anymore")
        #expect(!rae.worldWalk.isRecording)
        let card = WorldQuickStart.card(for: Self.context(rae, gone: offer.name))
        #expect(card?.walkNote == .gone("Mike"))
    }

    @Test func aBlockedPersonsWalkIsNeverOffered() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike")
        #expect(await rae.household.actions.block(home.member("mike")))
        await home.settle("rae")
        try await Self.meet(home)
        rae.publishHouseholdWalks()
        #expect(rae.household.walks.offers.isEmpty, "blocked: never offered")
        #expect(!rae.householdWalkMayTalk(home.key("mike")), "nor heard in the hangout")
        _ = mike.endWorldWalk()
    }

    @Test func atSevenTheWalkIsOverForEveryoneElse() async throws {
        let (home, rigs) = try await Self.home()
        let mike = home.app("mike"), rig = try #require(rigs["mike"])
        let sam = rig.link("Sam")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike")
        #expect(rig.sentSlots(.offer) == [sam.slotID])
        // R2: nine people try.
        for index in 0 ..< 9 { mike.householdWalkCameToo(name: "Person \(index)", counted: "p\(index)") }
        #expect(mike.worldWalk.walkedWith.count == 7 && mike.household.walksLive.told.count == 7)
        #expect(mike.household.walksLive.own?.isClosed == true)
        #expect(rig.sentSlots(.over) == [sam.slotID], "full: the hangout is told it is over")
        await mike.householdWalksSettled()
        _ = mike.endWorldWalk()
        #expect(rig.sentSlots(.over) == [sam.slotID], "and not told twice")
    }

    // MARK: - A walk walks together forgot

    @Test func aDecoyMidWalkSendsNothingAndTheWalkIsClosedAfter() async throws {
        let (home, rigs) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae"), rig = try #require(rigs["mike"])
        rig.link("Sam")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike")
        let item = try #require(mike.household.walksLive.own?.item)
        try await Self.meet(home)
        #expect(rae.household.walks.offers.count == 1)
        let changes = home.radios["mike"]?.changes ?? 0, sent = rig.sent.count
        mike.duressSessionActive = true
        mike.applyHouseholdGate()
        await mike.householdWalksSettled()
        #expect(home.radios["mike"]?.changes == changes && rig.sent.count == sent, "nothing is sent during the decoy")
        #expect(mike.household.walksToClose == [item], "kept to close")
        mike.duressSessionActive = false
        mike.applyHouseholdGate()
        #expect(await HouseholdAppRig.wait { mike.household.walksToClose.isEmpty })
        await mike.householdWalksSettled()
        #expect((home.radios["mike"]?.changes ?? 0) > changes, "written over as over once the household runs")
        try await Self.meet(home)
        #expect(rae.household.walks.offers.isEmpty, "the walk's row is over")
    }

    @Test func aWalkLoggedFromItsCheckpointIsClosed() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike"), rae = home.app("rae")
        mike.setHouseholdWalksLetJoin(true)
        let start = Date()
        await Self.walk(home, "mike")
        // R2: three readings.
        for step in 0 ..< 3 {
            mike.recordWorldWalk(WorldFix(point: GeoPoint(47.6, -122.3).offset(east: 0, north: Double(step) * 40), accuracy: 5,
                                          at: start.addingTimeInterval(Double(step) * 30), isPrecise: true))
        }
        try await Self.meet(home)
        #expect(rae.household.walks.offers.count == 1)
        // Fernlet is closed mid-walk: nothing in memory survives.
        mike.worldWalk.cancel()
        mike.household.walksLive = HouseholdWalksLive()
        mike.restoreWorldWalkCheckpoint()
        #expect(mike.worldWalkEndedBySelf != nil, "the walk was logged from its checkpoint")
        #expect(await HouseholdAppRig.wait { mike.household.walksToClose.isEmpty })
        await mike.householdWalksSettled()
        try await Self.meet(home)
        #expect(rae.household.walks.offers.isEmpty, "and its row is over")
    }

    /// Pick B (owner, 2026-12-17): a switch left on says nothing where it wasn't shown.
    @Test func aSwitchLeftOnOffersNothingWhereItWasNotShown() async throws {
        let hangout = WalkRig()
        let rae = try await Self.rae(hangout: hangout)
        var model = rae.app.household.model
        model.people = model.people.filter(\.isMe)
        rae.app.household.show(model)
        rae.app.household.walkHangoutIsGoingForTesting = true
        rae.app.setHouseholdWalksLetJoin(true)
        rae.app.household.walkHangoutIsGoingForTesting = false
        rae.app.publishHouseholdWalks()
        #expect(rae.app.household.walks.letJoin == nil, "no hangout now: no switch shows")
        rae.app.startWorldWalk(decidesByPace: true)
        let mia = hangout.link("Mia")
        hangout.exchange.linked(mia)
        #expect(rae.app.householdWalksRecord?.letJoin == true && rae.app.household.walksLive.own == nil)
        #expect(hangout.sentSlots(.offer).isEmpty, "the walk stays private")
        rae.app.worldWalk.cancel()
    }

    @Test func aJoinerIsToldOnlyWhenTheirNameIsPutOnTheWalk() async throws {
        let (home, _) = try await Self.home()
        let mike = home.app("mike")
        mike.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "mike", with: ["Sam"])
        mike.householdWalkCameToo(name: "Sam", counted: "another-sam")
        #expect(mike.household.walksLive.told.isEmpty, "the name is on the walk already: no sound, no line")
        // R2: seven more try.
        for index in 0 ..< 7 { mike.householdWalkCameToo(name: "Person \(index)", counted: "p\(index)") }
        #expect(mike.worldWalk.walkedWith.count == Workout.maxWalkedWith)
        #expect(mike.household.walksLive.told.count == 6, "never told of a name the walk couldn't take")
        #expect(mike.household.walksLive.own?.isClosed == true, "full: over for everyone else")
        _ = mike.endWorldWalk()
    }

    @Test func twoPeopleOfTheSameNameAreToldApart() async throws {
        let (home, _) = try await Self.home(["mike", "rae", "sam"], names: ["sam": "Mike"])
        let mike = home.app("mike"), sam = home.app("sam"), rae = home.app("rae")
        for (label, app) in [("mike", mike), ("sam", sam)] {
            app.setHouseholdWalksLetJoin(true)
            await Self.walk(home, label)
        }
        try await Self.meet(home, "mike", "rae")
        try await Self.meet(home, "sam", "rae")
        #expect(rae.household.walks.offers.map(\.name) == ["Mike", "Mike"])
        let first = try #require(rae.household.walks.offers.first { $0.id == HouseholdHexText.string(home.key("mike")) })
        #expect(await rae.joinHouseholdWalk(first.id) == "Mike")
        await Self.walk(home, "rae", with: ["Mike"])
        #expect(rae.household.walks.offers.map(\.id) == [HouseholdHexText.string(home.key("sam"))], "the other Mike is still offered")
        _ = rae.endWorldWalk()
        _ = mike.endWorldWalk()
        _ = sam.endWorldWalk()
    }

    // MARK: - Opening a walk on the way

    /// A private walk is opened to the hangout on the way, offered again while it stays open, and closed by hand.
    @Test func aPrivateWalkOpensOnTheWayStaysOpenAndCloses() async throws {
        let hangout = WalkRig()
        let rae = try await Self.rae(hangout: hangout)
        rae.app.startWorldWalk(decidesByPace: true)
        defer { rae.app.worldWalk.cancel() }
        rae.app.publishHouseholdWalks()
        #expect(rae.app.household.walksLive.own == nil && rae.app.household.walks.ownWalk?.isOn == false, "private, and it can be opened")
        let start = Date(), mia = hangout.link("Mia")
        rae.app.openHouseholdWalk(now: start)
        #expect(hangout.sentSlots(.offer) == [mia.slotID] && rae.app.household.walks.ownWalk?.isOn == true)
        #expect(rae.app.householdWalksRecord?.letJoin != true, "the switch kept for the next walk is not touched")
        rae.app.keepHouseholdWalkOpen(now: start + 5 * 60)
        #expect(hangout.sentSlots(.offer).count == 1, "not yet")
        hangout.clock = start + 11 * 60
        rae.app.keepHouseholdWalkOpen(now: hangout.clock)
        #expect(hangout.sentSlots(.offer).count == 2 && rae.app.household.walksLive.own?.offeredAt == hangout.clock)
        #expect(rae.app.householdOwnWalkSwitch(at: start + 20 * 60)?.isOn == true, "past the first 15 minutes")
        rae.app.stopLettingPeopleJoinWalk()
        #expect(rae.app.household.walks.ownWalk?.isOn == false && hangout.sentSlots(.over) == [mia.slotID])
        rae.app.keepHouseholdWalkOpen(now: hangout.clock + 60 * 60)
        #expect(hangout.sentSlots(.offer).count == 2, "closed stays closed")
        hangout.clock = Date()
        rae.app.openHouseholdWalk(now: hangout.clock)
        #expect(rae.app.household.walks.ownWalk?.isOn == true, "and it can be opened again")
    }

    @Test func nothingOpensWithoutAWalkOrInADecoy() async throws {
        let hangout = WalkRig()
        let rae = try await Self.rae(hangout: hangout)
        _ = hangout.link("Mia")
        rae.app.openHouseholdWalk()
        #expect(rae.app.household.walksLive.own == nil && hangout.sentSlots(.offer).isEmpty, "no walk")
        rae.app.duressSessionActive = true
        rae.app.applyHouseholdGate()
        rae.app.startWorldWalk(decidesByPace: true)
        rae.app.openHouseholdWalk()
        #expect(rae.app.household.walksLive.own == nil && hangout.sentSlots(.offer).isEmpty, "a decoy")
        rae.app.worldWalk.cancel()
        rae.app.duressSessionActive = false
    }

    // MARK: - The hangout

    @Test func aFriendInTheHangoutIsOfferedAndJoinedButNeverOnesOwnDevice() async throws {
        let (home, rigs) = try await Self.home(["mike", "rae", "rae/pad"])
        let rae = home.app("rae"), rig = try #require(rigs["rae"])
        let mia = rig.link("Mia")
        let pad = HouseholdWalkLink(slotID: UUID(), signingKey: home.key("rae/pad"), fingerprint: "fp-pad", name: "Rae")
        rig.links.append(pad)
        rig.receive(HouseholdWalkExchangeTests.message(.offer, at: rig.clock), from: mia)
        rig.receive(HouseholdWalkExchangeTests.message(.offer, HouseholdWalkExchangeTests.walkB, at: rig.clock), from: pad)
        rae.publishHouseholdWalks()
        #expect(rae.household.walks.offers.map(\.name) == ["Mia"], "never one's own iPad")
        let card = WorldQuickStart.card(for: Self.context(rae))
        #expect(card?.heading == .walkers(["Mia"]) && !(card?.options.contains { WorldWalkTogether.isSwitch($0) } ?? true))
        let id = try #require(rae.household.walks.offers.first?.id)
        #expect(await rae.joinHouseholdWalk(id) == "Mia")
        #expect(rig.sentSlots(.join) == [mia.slotID], "the join goes to Mia's slot only")
        // Rae's own walk, offered in the hangout; Mia joins it.
        rae.setHouseholdWalksLetJoin(true)
        await Self.walk(home, "rae", with: ["Mia"])
        #expect(rig.sentSlots(.offer).contains(mia.slotID) && !rig.sentSlots(.offer).contains(pad.slotID))
        let walk = try #require(rae.worldWalk.walkItem)
        let sam = rig.link("Sam")
        rig.receive(HouseholdWalkExchangeTests.message(.join, walk, at: rig.clock), from: sam)
        #expect(rae.household.walks.cameToo?.name == "Sam" && rae.worldWalk.walkedWith == ["Mia", "Sam"])
        _ = rae.endWorldWalk()
        #expect(rig.sentSlots(.over).contains(sam.slotID), "the end is told")
    }

    // MARK: - Helpers

    /// The blue button's context on `app` now, walks together's as the map gives it.
    private static func context(_ app: FernletStore, walking: Bool = false, gone: String? = nil) -> WorldQuickStartContext {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.activity = walking ? .walking : .none
        context.walks = WorldWalksTogether(app.household.walks, gone: gone)
        return context
    }
}

private extension Data {
    /// As hex, the way a walk's row is keyed.
    var hexForTest: String { HouseholdHexText.string(self) }
}
