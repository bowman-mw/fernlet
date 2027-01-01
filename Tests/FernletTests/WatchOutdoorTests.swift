import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// GPS on the Apple Watch (watch plan step 10, 2026-12-21): when the watch asks "Going outside?", how it records a line,
/// and how a route waits with its workout. Plain values on the iPhone's test bundle; nothing here is proof on a watch.
@MainActor
enum WatchOutdoorFixture {
    typealias F = WatchLinkFixture
    typealias Run = GuidedWorkoutRunState

    /// A watch that holds a plan, told whether the iPhone would ask about outdoors and whether it saves to Apple Health.
    static func watch(outdoor: Bool, saves: Bool = true, steps: [Run.Exercise]? = nil) throws -> (desk: WatchDesk, watch: WatchRunCarrier) {
        var desk = WatchDesk(), watch = WatchRunCarrier()
        var plan = F.plan()
        if let steps { plan.exercises = steps }
        #expect(desk.offer(plan) == true)
        var context = desk.context
        context.savesToHealth = saves
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        let offered = try #require(desk.offered)
        let body = WatchPlanBody(run: offered, zones: nil, outdoor: outdoor ? true : nil)
        _ = watch.receive(try F.message(WatchLink.Kind.plan, body, about: offered, link: desk.linkID), now: F.start)
        #expect(watch.plan?.sessionID == offered.sessionID)
        return (desk, watch)
    }
}

// MARK: - The question (picks A, B and I)

@MainActor
@Suite struct WatchOutdoorOfferTests {
    private typealias F = WatchLinkFixture
    private typealias O = WatchOutdoorFixture

    /// Only a plan the iPhone would ask about, only with workouts going to Apple Health, and only when the workout
    /// session can run.
    @Test func theWatchAsksOnlyWhenTheIPhoneWouldAndTheSessionCanRun() throws {
        let (_, asked) = try O.watch(outdoor: true)
        #expect(asked.asksGoingOutside(canRun: true))
        #expect(!asked.asksGoingOutside(canRun: false), "no session: the GPS would stop with the wrist down (I)")
        let (_, notOffered) = try O.watch(outdoor: false)
        #expect(!notOffered.asksGoingOutside(canRun: true), "a plan the iPhone wouldn't ask about starts at once")
        let (_, offHealth) = try O.watch(outdoor: true, saves: false)
        #expect(!offHealth.asksGoingOutside(canRun: true), "Apple Health sharing off: no question (I)")
        var started = asked
        _ = try F.begin(&started)
        #expect(!started.asksGoingOutside(canRun: true), "nothing to start")
    }

    /// The pick goes on the run it was asked for; Inside starts with nothing measured, and nothing is remembered.
    @Test func thePickGoesOnTheRunAndIsNeverRemembered() throws {
        var watch = try O.watch(outdoor: true).watch
        let ride = watch.start(now: F.start, outdoor: .ride)
        let run = try #require(ride)
        #expect(run.outdoor == .ride && watch.run?.outdoorRaw == "ride")
        _ = try F.finish(&watch)
        #expect(!watch.asksGoingOutside(canRun: true), "the answer went with its plan")

        var inside = try O.watch(outdoor: true).watch
        let indoors = inside.start(now: F.start, outdoor: nil)
        #expect(indoors != nil && indoors?.outdoor == nil, "Inside: nothing measured")

        var unasked = try O.watch(outdoor: false).watch
        let plain = unasked.start(now: F.start, outdoor: .run)
        #expect(plain != nil && plain?.outdoor == nil, "only a plan it asks about")
    }

    /// The fields step 10 added are optional, so the earlier build's messages and files still read.
    @Test func anEarlierBuildsMessagesAndFileStillRead() throws {
        let run = F.plan()
        let plain = try JSONEncoder().encode(run)
        let body = try JSONDecoder().decode(WatchPlanBody.self, from: plain)
        #expect(body.run == run && body.outdoor == nil && body.zones == nil)
        let offered = try JSONEncoder().encode(WatchPlanBody(run: run, zones: nil, outdoor: true))
        #expect(try JSONDecoder().decode(WatchPlanBody.self, from: offered).outdoor == true)
        #expect(try JSONDecoder().decode(GuidedWorkoutRunState.self, from: offered) == run, "an earlier build reads the run alone")

        let context = try JSONDecoder().decode(WatchContext.self, from: JSONEncoder().encode(WatchDesk().context))
        #expect(context.savesNewRoutes == nil && context.usesImperial == nil)

        let watch = try O.watch(outdoor: true).watch
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(watch)) as? [String: Any])
        for key in ["planOutdoor", "imperialUnits", "routesSaved", "routesKept"] { json.removeValue(forKey: key) }
        let opened = try JSONDecoder().decode(WatchRunCarrier.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!opened.asksGoingOutside(canRun: true) && opened.routes.isEmpty && !opened.usesImperial)
    }

    /// The context tells the watch the iPhone's distance unit and its "Save new routes".
    @Test func theContextCarriesTheUnitAndTheRoutesSetting() throws {
        let (desk, offered) = try O.watch(outdoor: true)
        var watch = offered
        #expect(!watch.usesImperial && !watch.savesNewRoutes)
        var context = desk.context
        context.usesImperial = true
        context.savesNewRoutes = true
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        #expect(watch.usesImperial && watch.savesNewRoutes)
    }

    /// The iPhone sends the offer with the plan, and the unit and the setting with the context.
    @Test func theIPhoneSendsTheOfferAndTheSettings() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "watch-outdoor-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let link = WatchPhoneLink(directory: directory), watch = WatchPhoneLinkTests.FakeWatch()
        link.start(over: watch)
        #expect(link.change { $0.offer(F.plan()) })
        link.savesToHealth = true
        link.usesImperial = true
        link.savesNewRoutes = true
        link.sendContext()
        link.sendPlan(outdoor: { _ in true })
        #expect(watch.carrier.usesImperial && watch.carrier.savesNewRoutes)
        #expect(watch.carrier.asksGoingOutside(canRun: true))
        link.sendPlan()
        #expect(watch.carrier.plan != nil && !watch.carrier.asksGoingOutside(canRun: true), "a plan sent without the offer")
    }

    /// The watch's location sentence and the "Location is off" page, in the approved words (pick B; the sentence is step 10b's pick L,
    /// which adds the map), with Mexico's "Configuración" (owner, 2026-12-21).
    @Test func theWatchAsksForLocationInTheApprovedWords() throws {
        let key = "NSLocationWhenInUseUsageDescription"
        let en = "Fernlet shows where you are on your map, and measures the distance and climb of a run, walk or ride outdoors that you start on this watch. Nothing stays on the watch once your iPhone has it."
        let plist = try #require(NSDictionary(contentsOf: RepoRoot.url("App/FernletWatch/Info.plist")))
        #expect(plist[key] as? String == en)
        let sentence = try Self.values(of: key, in: "App/FernletWatch/InfoPlist.xcstrings")
        #expect(sentence["en"] == en)
        #expect(sentence["es"] == "Fernlet muestra dónde estás en tu mapa y mide la distancia y la subida de una carrera, un paseo o una salida en bici al aire libre que empiezas en este reloj. Nada se queda en el reloj cuando tu iPhone ya lo tiene.")
        let mexico = "Fernlet muestra dónde estás en tu mapa y mide la distancia y la subida de una carrera, una caminata o un paseo en bici al aire libre que empiezas en este reloj. Nada se queda en el reloj cuando tu iPhone ya lo tiene."
        #expect(sentence["es-MX"] == mexico && sentence["es-419"] == mexico)

        let catalog = "App/FernletWatch/Localizable.xcstrings"
        let line = try Self.values(of: "Turn it on for Fernlet in Settings on this watch. This workout won’t have a distance.", in: catalog)
        #expect(line["es"] == "Actívala para Fernlet en Ajustes de este reloj. Este entrenamiento no tendrá distancia.")
        #expect(line["es-MX"] == "Actívala para Fernlet en Configuración de este reloj. Este entrenamiento no tendrá distancia.")
        #expect(try Self.values(of: "Location is off", in: catalog)["es"] == "La ubicación está desactivada")
        #expect(try Self.values(of: "Precise location is off", in: catalog)["es-MX"] == "La ubicación exacta está desactivada")
        let inside = try Self.values(of: "guidedOutdoor.pick.inside", in: catalog)
        let approved = ["en": "Inside", "es": "Dentro", "es-MX": "Adentro", "es-419": "Adentro"]
        #expect(inside.filter { approved.keys.contains($0.key) } == approved)
        // A language beside the approved ones has its own word, not the English one left over.
        for (language, word) in inside where !approved.keys.contains(language) { #expect(!word.isEmpty && word != "Inside", "\(language)") }
        #expect(try Self.values(of: "guidedOutdoor.question", in: catalog)["es-MX"] == "¿Vas a salir?")
    }

    /// `key`'s value in each language of the catalog at `path`.
    private static func values(of key: String, in path: String) throws -> [String: String] {
        let catalog = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url(path))) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let localizations = try #require(strings[key]?["localizations"] as? [String: [String: [String: String]]], "\(key)")
        return localizations.compactMapValues { $0["stringUnit"]?["value"] }
    }
}

// MARK: - The line (picks C, D and J)

@MainActor
@Suite struct WatchOutdoorLineTests {
    private typealias Fixture = GuidedOutdoorFixture

    /// The iPhone director with seams that keep nothing.
    private static func director(_ recorder: WorldWalkRecorder) -> GuidedOutdoorDirector {
        GuidedOutdoorDirector(recorder: recorder, seams: .init(
            claim: {}, release: {}, holdsClaim: { true }, isAppActive: { true }, now: { Fixture.start }, isDecoy: { false },
            readCheckpoint: { _ in nil }, writeCheckpoint: { _, _ in }, removeCheckpoint: {}))
    }

    /// The same readings, recorded on each device, add up to the same metres, summary and saved bytes: a pause, a drive
    /// during it, heights, a reading too fast and one too rough.
    @Test func theWatchAddsUpAsTheIPhoneDoes() throws {
        let director = Self.director(WorldWalkRecorder())
        var run = Fixture.run([Fixture.part(600), Fixture.part(300)])
        var line = try #require(WatchRouteLine(for: run))
        director.runChanged(to: run)
        func both(_ fix: WorldFix) {
            director.record(fix, in: run)
            _ = line.record(fix.reading, in: run)
        }
        for second in stride(from: 0, through: 60, by: 10) { both(Fixture.fix(Double(second) * 2, TimeInterval(second), altitude: 50 + Double(second) / 4)) }
        var fast = Fixture.fix(400, 65)
        fast.speed = 30
        both(fast)
        both(WorldFix(point: Fixture.park.offset(east: 140, north: 0), accuracy: 80, at: Fixture.at(66), isPrecise: true))
        run.pause(now: Fixture.at(70))
        director.runChanged(to: run)
        both(Fixture.fix(5_000, 120))
        run.resume(now: Fixture.at(180))
        director.runChanged(to: run)
        for second in stride(from: 190, through: 590, by: 20) { both(Fixture.fix(5_000 + Double(second) * 2, TimeInterval(second), altitude: 60)) }
        run.markSetDone(now: Fixture.at(600))
        for second in stride(from: 610, through: 800, by: 15) { both(Fixture.fix(5_000 + Double(second) * 2, TimeInterval(second))) }
        #expect(line.metres == director.metres && line.metres != nil)
        run.markSetDone(now: Fixture.at(900))
        director.runChanged(to: run)
        let trace = try #require(director.take(for: run))
        let phone = try #require(GuidedOutdoorSummary.make(points: trace.points, kept: trace.kept, state: run))
        let watch = try #require(line.finished(in: run))
        #expect(watch.summary == phone && phone.parts.count == 2 && phone.climb != nil)
        #expect(watch.line == WorldRouteCodec.encode(GuidedOutdoorSummary.filledHeights(trace.points)))
        #expect(line.routePoints == trace.points && line.kept == trace.kept)
    }

    /// The round line says nothing until the first good reading, then the director's metres from nought.
    @Test func theMetresStartAtTheFirstGoodReading() throws {
        let run = Fixture.run([Fixture.part(600)])
        var line = try #require(WatchRouteLine(for: run))
        #expect(line.metres == nil)
        let approximate = line.record(WorldFix(point: Fixture.park, accuracy: 5, at: Fixture.at(1), isPrecise: false).reading, in: run)
        #expect(!approximate, "approximate location never joins")
        let first = line.record(Fixture.fix(0, 2).reading, in: run)
        #expect(first && line.metres == 0)
        #expect(WatchRouteLine(for: Fixture.run([Fixture.part(600)], outdoor: nil)) == nil, "a run indoors records nothing")
        #expect(RouteLineRules.joins(Fixture.fix(0, 3).reading, after: nil, count: WorldRouteCodec.maxPoints,
                                     cap: RouteLineRules.footSpeedCap, afterBreak: false) == nil, "the codec's cap (F)")
    }

    /// A run measured whole says its distance where "Take it at your own pace." stood (owner, 2026-12-21): "– km" until
    /// the first good reading. Inside or without location, with cardio parts (the round line) or on a set, the line stays.
    @Test func aRunMeasuredWholeSaysItsDistanceInPlaceOfThePaceLine() {
        var step = Fixture.lift()
        step.sets = 0
        var run = Fixture.run([step])
        #expect(GuidedOutdoorGate.distanceTakesThePaceLine(run))
        #expect(OutdoorDistance.finding(imperial: false) == "– km" && OutdoorDistance.finding(imperial: true) == "– mi")
        #expect(!GuidedOutdoorGate.distanceTakesThePaceLine(Fixture.run([step], outdoor: nil)), "Inside, or no location")
        #expect(!GuidedOutdoorGate.distanceTakesThePaceLine(Fixture.run([Fixture.part(600)])), "cardio parts keep the round line")
        #expect(!GuidedOutdoorGate.distanceTakesThePaceLine(Fixture.run([Fixture.lift()])), "a set keeps its place")
        run.markSetDone(now: Fixture.at(900))
        #expect(!GuidedOutdoorGate.distanceTakesThePaceLine(run), "nothing new at the finish")
    }

    /// The shared rules are the map walk's: the same car speed, and the iPhone's distance words.
    @Test func theRulesAreTheIPhonesOwn() {
        #expect(RouteLineRules.footSpeedCap == WorldWalkRecorder.maxSpeed)
        #expect(GuidedOutdoorActivity.run.speedCap == WorldWalkRecorder.maxSpeed && GuidedOutdoorActivity.ride.speedCap == 22)
        #expect(OutdoorDistance.metresPerMile == OutdoorWords.metresPerMile)
        let us = Locale(identifier: "en_US"), spain = Locale(identifier: "es_ES")
        #expect(OutdoorWords.distance(metres: 2_400, imperial: false, locale: us) == OutdoorDistance.text(metres: 2_400, imperial: false, locale: us))
        #expect(OutdoorDistance.text(metres: 3_900, imperial: false, locale: spain) == "3,9 km")
        #expect(OutdoorDistance.finding(imperial: false) == "– km" && OutdoorDistance.finding(imperial: true) == "– mi")
    }

    /// The line so far outlives a relaunch in its own file, which goes when asked.
    @Test func theLineSoFarIsKeptInItsOwnFile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "watch-route-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = WatchRouteFile(directory: directory)
        #expect(file.read() == .none)
        let run = Fixture.run([Fixture.part(600)])
        var line = try #require(WatchRouteLine(for: run))
        for second in stride(from: 0, through: 60, by: 10) { _ = line.record(Fixture.fix(Double(second) * 2, TimeInterval(second)).reading, in: run) }
        #expect(line.isSaveDue(at: Fixture.at(60)))
        #expect(file.write(line))
        #expect(try WatchSharedFileTests.isLeftOutOfBackup(directory.appending(path: WatchRouteFile.fileName)))
        #expect(file.read() == .found(line))
        line.savedAt = Fixture.at(60)
        #expect(!line.isSaveDue(at: Fixture.at(100)) && line.isSaveDue(at: Fixture.at(120)), "about once a minute")
        #expect(file.remove() && file.read() == .none)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not a line".utf8).write(to: directory.appending(path: WatchRouteFile.fileName))
        #expect(file.read() == .none, "a file that can never be read counts as none")
    }
}

// MARK: - A route on the watch (picks F and G)

@MainActor
@Suite struct WatchOutdoorCarrierTests {
    private typealias F = WatchLinkFixture
    private typealias O = WatchOutdoorFixture

    /// A watch with a finished run outdoors waiting, and its route.
    private static func finished(line: Data = Data([1, 0])) throws -> (desk: WatchDesk, watch: WatchRunCarrier, run: F.Run) {
        let (desk, offered) = try O.watch(outdoor: true)
        var watch = offered
        let started = watch.start(now: F.start, outdoor: .run)
        #expect(started?.outdoor == .run)
        let run = try F.finish(&watch)
        watch.keepRoute(WatchRoute(sessionID: run.sessionID, summary: nil, line: line))
        return (desk, watch, run)
    }

    /// A route counts with its workout in the 1 MB, and never makes room by going (F).
    @Test func aRouteCountsWithItsWorkout() throws {
        let (_, small, _) = try Self.finished()
        #expect(small.routes.count == 1 && !small.isFull)
        let (_, big, _) = try Self.finished(line: Data(count: WatchRunCarrier.maxWaitingBytes))
        #expect(big.waitingBytes > WatchRunCarrier.maxWaitingBytes && big.isFull && !big.canStart, "the line's bytes count")
        #expect(big.routes.count == 1 && big.waiting.count == 1, "nothing is deleted to make room")
    }

    /// A route waits only with a waiting run, one for each.
    @Test func aRouteGoesOnlyWithAWaitingRun() throws {
        let (_, kept, run) = try Self.finished()
        var watch = kept
        watch.keepRoute(WatchRoute(sessionID: UUID(), summary: nil, line: Data([1])))
        watch.keepRoute(WatchRoute(sessionID: run.sessionID, summary: nil, line: Data([1, 0, 2])))
        #expect(watch.routes.map(\.line) == [Data([1, 0, 2])])
    }

    /// A run the iPhone took back deletes its line (G), as the iPhone's word that it saved the run does.
    @Test func aFencedRunDeletesItsLine() throws {
        let (desk, finished, run) = try Self.finished()
        var watch = finished
        var context = desk.context
        context.fences = [.init(sessionID: run.sessionID, through: try #require(run.authority?.epoch))]
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        #expect(watch.waiting.isEmpty && watch.routes.isEmpty)

        let (savedDesk, savedWatch, savedRun) = try Self.finished()
        var saved = savedWatch
        _ = saved.receive(try F.message(WatchLink.Kind.saved, WatchNothing(), about: savedRun, link: savedDesk.linkID), now: F.start)
        #expect(saved.waiting.isEmpty && saved.routes.isEmpty)
    }
}
