import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
import HealthKitGateway
@testable import Fernlet

/// The Apple Watch's workout session and its heart rate (watch plan step 8): when the watch runs one, what it reads,
/// what the iPhone tells it, and what the iPhone keeps of the session mirrored to it. No watch and no Apple Health
/// here: the rules are plain values, and nothing in this file is proof on a watch. That the session writes nothing is
/// `HealthKitWriteGateTests.theWatchRunsOneSessionAndWritesNothing`.
@MainActor
@Suite struct WatchWorkoutSessionTests {
    private typealias F = WatchLinkFixture

    /// A watch with its plan, whose context says what `saves` and `reads` say.
    private static func watch(saves: Bool, reads: Bool?) throws -> (desk: WatchDesk, watch: WatchRunCarrier) {
        var (desk, watch) = try F.ready()
        var context = desk.context
        context.savesToHealth = saves
        context.readsHeartRate = reads
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        return (desk, watch)
    }

    @Test func aSessionRunsOnlyForAWorkoutUnderWayThatGoesToAppleHealth() throws {
        var (_, watch) = try Self.watch(saves: true, reads: false)
        #expect(WatchSessionRules.wanted(for: watch) == nil, "nothing started yet")
        let run = try F.begin(&watch)
        #expect(WatchSessionRules.wanted(for: watch)
            == WatchSessionRules.Wanted(sessionID: run.sessionID, activity: .strength, readsHeartRate: false))
        _ = try F.finish(&watch)
        #expect(WatchSessionRules.wanted(for: watch) == nil, "a finished workout ends it")

        var (_, offHealth) = try Self.watch(saves: false, reads: true)
        _ = try F.begin(&offHealth)
        #expect(WatchSessionRules.wanted(for: offHealth) == nil, "with Apple Health off a session would put data there")
    }

    @Test func heartRateIsReadOnlyWhenTheIPhoneSaysSo() throws {
        for reads in [true, false, nil] {
            var (_, watch) = try Self.watch(saves: true, reads: reads)
            _ = try F.begin(&watch)
            #expect(watch.readsHeartRate == (reads == true), "a context that doesn't say reads as no")
            #expect(WatchSessionRules.wanted(for: watch)?.readsHeartRate == (reads == true))
        }
    }

    @Test func turningHeartRateOffOnTheIPhoneReachesTheSessionUnderWay() throws {
        var (desk, watch) = try Self.watch(saves: true, reads: true)
        let run = try F.begin(&watch)
        var context = desk.context
        context.savesToHealth = true
        context.readsHeartRate = false
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        #expect(WatchSessionRules.wanted(for: watch)
            == WatchSessionRules.Wanted(sessionID: run.sessionID, activity: .strength, readsHeartRate: false))
    }

    @Test func aCardioOnlyWorkoutIsCardio() throws {
        var (desk, watch) = (WatchDesk(), WatchRunCarrier())
        var plan = F.plan(names: ["Easy run"], sets: 1)
        plan.exercises = [F.Run.Exercise(name: "Easy run", sets: 1, reps: "", roleRaw: "main", fromCatalog: true, restSeconds: 0,
                                         holdSeconds: 600, blockRaw: F.Run.BlockToken.cardio,
                                         segment: .init(paceRaw: F.Run.PaceToken.steady, round: nil, rounds: nil, descriptor: "Easy run"))]
        #expect(desk.offer(plan) == true)
        var context = desk.context
        context.savesToHealth = true
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        _ = watch.receive(try F.offer(desk), now: F.start)
        let offered = try #require(desk.offered)
        #expect(desk.noteReady(.about(offered, kind: WatchLink.Kind.ready, sender: F.Run.CarrierToken.watch,
                                      linkID: desk.linkID, now: F.start)) == true)
        _ = try F.begin(&watch)
        #expect(WatchSessionRules.wanted(for: watch)?.activity == .cardio)
    }

    @Test func theCountdownIsTheRestOrTheHoldAndStopsForAPause() throws {
        var (_, watch) = try Self.watch(saves: true, reads: false)
        _ = try F.begin(&watch)
        #expect(WatchSessionRules.nextDeadline(of: watch.run) == watch.run?.holdWindow?.upperBound)
        let resting = try F.move(&watch) { $0.markSetDone(now: F.at(30)) }
        #expect(resting.isResting)
        #expect(WatchSessionRules.nextDeadline(of: resting) == resting.restEndsAt)
        #expect(resting.restEndsAt != nil)
        let paused = try F.move(&watch) { $0.pause(now: F.at(40)) }
        #expect(WatchSessionRules.nextDeadline(of: paused) == nil, "a pause stops the countdown")
        #expect(WatchSessionRules.nextDeadline(of: nil) == nil)
    }

    @Test func aReadingCountsForTwentySeconds() {
        let reading = WatchHeartRateReading(bpm: 120, at: F.start)
        #expect(reading.isFresh(at: F.at(20)))
        #expect(!reading.isFresh(at: F.at(21)))
    }

    // MARK: The iPhone's side

    /// The watch reads by the same rule as this iPhone's lifts and kept results, never the switch alone.
    @Test func theIPhoneLetsTheWatchReadOnlyWithTheFullYes() throws {
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.watchHeartRate.\(UUID().uuidString)"))
        let health = HealthCopies()
        let store = makeTestStore(healthKitService: health)
        #expect(!store.watchReadsHeartRate(defaults: defaults), "the switch is off")
        defaults.set(true, forKey: WorkoutZonePreferences.liveHeartRateKey)
        #expect(!store.watchReadsHeartRate(defaults: defaults), "switched on before it read lifts: not until they say yes")
        WorkoutZonePreferences.answerFullUse(false, in: defaults)
        #expect(!store.watchReadsHeartRate(defaults: defaults), "they said to keep it as it was")
        WorkoutZonePreferences.answerFullUse(true, in: defaults)
        #expect(store.watchReadsHeartRate(defaults: defaults))
        health.sharing = false
        #expect(!store.watchReadsHeartRate(defaults: defaults), "nothing is read without sharing")
        health.sharing = true
        store.duressSessionActive = true
        #expect(!store.watchReadsHeartRate(defaults: defaults), "never in a decoy")
    }

    @Test func theContextCarriesTheRuleAndAnOlderOneReadsAsNo() throws {
        var context = WatchDesk().context
        context.readsHeartRate = true
        let data = try JSONEncoder().encode(context)
        #expect(try JSONDecoder().decode(WatchContext.self, from: data).readsHeartRate == true)
        let older = try JSONEncoder().encode(WatchDesk().context)
        #expect(try JSONDecoder().decode(WatchContext.self, from: older).readsHeartRate == nil)
    }

    @Test func aCarrierKeptBeforeHeartRateStillOpens() throws {
        let (_, watch) = try Self.watch(saves: true, reads: true)
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(watch)) as? [String: Any])
        json.removeValue(forKey: "heartRateAllowed")
        let opened = try JSONDecoder().decode(WatchRunCarrier.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(!opened.readsHeartRate && opened.plan == watch.plan)
    }

    /// The watch's two Apple Health sentences, as the owner approved them on 2026-12-20 ("Approve the two permission
    /// sentences"), in the watch's Info.plist and its catalog, with the approved Spanish for Spain, Mexico and Latin America.
    @Test func theWatchAsksAppleHealthInTheApprovedWords() throws {
        let approved: [String: (en: String, es: String)] = [
            "NSHealthShareUsageDescription": ("Fernlet shows your heart rate on your watch during a guided workout.",
                                              "Fernlet muestra tu frecuencia cardiaca en tu reloj durante un entrenamiento guiado."),
            "NSHealthUpdateUsageDescription": ("Apple Watch needs this so Fernlet can run a workout on your wrist. Your iPhone saves the finished workout.",
                                               "El Apple Watch lo necesita para que Fernlet pueda dirigir un entrenamiento en tu muñeca. Tu iPhone guarda el entrenamiento terminado."),
        ]
        let plistData = try Data(contentsOf: RepoRoot.url("App/FernletWatch/Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any])
        let catalogData = try Data(contentsOf: RepoRoot.url("App/FernletWatch/InfoPlist.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: catalogData) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        #expect(Set(strings.keys) == Set(approved.keys))
        for (key, words) in approved {
            #expect(plist[key] as? String == words.en, "\(key) in Info.plist")
            let localizations = try #require(strings[key]?["localizations"] as? [String: [String: [String: String]]])
            #expect(localizations["en"]?["stringUnit"]?["value"] == words.en)
            for language in ["es", "es-MX", "es-419"] {
                #expect(localizations[language]?["stringUnit"]?["value"] == words.es, "\(key) in \(language)")
            }
        }
        let modes = plist["WKBackgroundModes"] as? [String]
        #expect(modes == ["workout-processing"], "the session keeps the app running, and nothing else does")
    }

    @Test func theMirroredReadingIsKeptOnlyWhileAllowed() {
        var allowed = true
        let source = MirroredLiveHeartRateSource(allowed: { allowed })
        source.receive(bpm: 130, at: F.start)
        #expect(source.freshReading(at: F.at(5)) == MirroredHeartRateReading(bpm: 130, at: F.start))
        #expect(source.freshReading(at: F.at(21)) == nil, "a stale reading is not shown, and nothing says why")
        allowed = false
        #expect(source.freshReading(at: F.at(5)) == nil, "turned off: the reading is no longer given out")
        source.receive(bpm: 131, at: F.at(6))
        #expect(source.reading == nil, "and a new one is not kept")
        allowed = true
        source.receive(bpm: 400, at: F.at(7))
        #expect(source.reading == nil, "no heart beats like that")
        source.receive(bpm: 132, at: F.at(8))
        source.sessionEnded()
        #expect(source.reading == nil && !source.isFollowing, "the watch's session ended: nothing is left")
    }
}
