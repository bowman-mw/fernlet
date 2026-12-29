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

    // MARK: The heart-rate line on a cardio part (pick C)

    /// A watch carrying a cardio workout of hard and easy parts, whose context says what `reads` says.
    private static func cardioWatch(reads: Bool) throws -> (desk: WatchDesk, watch: WatchRunCarrier, run: F.Run) {
        var (desk, watch) = (WatchDesk(), WatchRunCarrier())
        var plan = F.plan(names: ["Intervals"], sets: 1)
        plan.exercises = [(F.Run.PaceToken.hard, 1), (F.Run.PaceToken.easy, 1), (F.Run.PaceToken.hard, 2)].map { pace, round in
            F.Run.Exercise(name: "Intervals", sets: 1, reps: "", roleRaw: "main", fromCatalog: true, restSeconds: 0,
                           holdSeconds: 60, blockRaw: F.Run.BlockToken.cardio,
                           segment: .init(paceRaw: pace, round: round, rounds: 2, descriptor: "Intervals"))
        }
        #expect(desk.offer(plan) == true)
        var context = desk.context
        context.savesToHealth = true
        context.readsHeartRate = reads
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        _ = watch.receive(try F.offer(desk), now: F.start)
        let run = try F.begin(&watch)
        return (desk, watch, run)
    }

    /// Ranges for zone 2 at 120–135 and zone 4 at 147–163.
    private static let sample = WatchZoneRanges(aims: [.init(zone: 2, low: 120, high: 135), .init(zone: 4, low: 147, high: 163)])

    private static func rangesHead(_ run: F.Run, link: UUID, sender: String = F.Run.CarrierToken.phone) -> WatchMessageHead {
        .about(run, kind: WatchLink.Kind.zones, sender: sender, linkID: link, now: F.start)
    }

    /// The iPhone sends each zone the cardio parts aim for once, and nothing for a workout without cardio.
    @Test func theRangesAreTheZonesTheCardioPartsAimFor() throws {
        let (_, _, run) = try Self.cardioWatch(reads: true)
        let zones = HeartRateZones(age: 40)
        let ranges = try #require(WatchZoneRanges.of(run) { zones.range(zone: $0) })
        #expect(ranges.aims.map(\.zone) == [2, 4])
        #expect(ranges.range(zone: 4) == zones.range(zone: 4) && ranges.range(zone: 2) == zones.range(zone: 2))
        #expect(WatchZoneRanges.of(F.plan()) { zones.range(zone: $0) } == nil, "lifting only: nothing to send")
        let odd = WatchZoneRanges(aims: [.init(zone: 2, low: 140, high: 120), .init(zone: 4, low: 150, high: 400)])
        #expect(odd.range(zone: 2) == nil && odd.range(zone: 4) == nil, "a range that makes no sense is not taken")
    }

    /// Only the iPhone's ranges for the workout under way, on a watch that may read heart rate, and gone with it.
    @Test func theWatchHoldsRangesOnlyForTheWorkoutUnderWay() throws {
        var (desk, watch, run) = try Self.cardioWatch(reads: true)
        #expect(WatchSessionRules.takesRanges(Self.rangesHead(run, link: desk.linkID), for: watch))
        #expect(!WatchSessionRules.takesRanges(Self.rangesHead(run, link: UUID()), for: watch), "another pairing")
        #expect(!WatchSessionRules.takesRanges(Self.rangesHead(run, link: desk.linkID, sender: F.Run.CarrierToken.watch), for: watch))
        #expect(!WatchSessionRules.takesRanges(Self.rangesHead(F.plan(), link: desk.linkID), for: watch), "another workout")
        let held = WatchSessionRules.HeldRanges(sessionID: run.sessionID, ranges: Self.sample)
        #expect(WatchSessionRules.keeps(held, for: watch) == held)

        let (_, offWatch, offRun) = try Self.cardioWatch(reads: false)
        #expect(!WatchSessionRules.takesRanges(Self.rangesHead(offRun, link: offWatch.linkID ?? UUID()), for: offWatch),
                "heart rate is not read: the ranges are not wanted")
        #expect(WatchSessionRules.keeps(WatchSessionRules.HeldRanges(sessionID: offRun.sessionID, ranges: Self.sample), for: offWatch) == nil)

        _ = try F.finish(&watch)
        #expect(WatchSessionRules.keeps(held, for: watch) == nil, "the workout ended: the ranges go")
        #expect(!WatchSessionRules.takesRanges(Self.rangesHead(run, link: desk.linkID), for: watch))
    }

    /// What the carrier's file holds, as text, and the carrier read back from it.
    private static func file(_ watch: WatchRunCarrier) throws -> (text: String, reopened: WatchRunCarrier?) {
        let directory = uniqueAppGroupDirectory()
        let store = AppGroupRunStateStore<WatchRunCarrier>(directory: directory)
        #expect(store.write(watch))
        let kept = try Data(contentsOf: directory.appendingPathComponent(WatchRunCarrier.runStateFileName))
        return (String(decoding: kept, as: UTF8.self), store.read())
    }

    /// The owner's pick A (2026-12-20, "keep them with the workout", in place of "memory only"): the numbers the iPhone
    /// sends are kept in the watch's file with the workout under way, so a watch app that starts over still has them.
    @Test func theCarrierFileKeepsTheNumbersWithTheWorkout() throws {
        var (desk, watch, run) = try Self.cardioWatch(reads: true)
        let message = try WatchLink.write(Self.rangesHead(run, link: desk.linkID), Self.sample)
        #expect(watch.receive(message, now: F.start).isEmpty, "nothing to say back")
        #expect(watch.zones == WatchSessionRules.HeldRanges(sessionID: run.sessionID, ranges: Self.sample))
        let (text, reopened) = try Self.file(watch)
        #expect(text.contains("\"linkID\""), "the file is the carrier's, written as text")
        for token in ["\"aims\"", "\"low\"", "\"high\"", "\"zone\""] {
            #expect(text.contains(token), "the carrier's file lost \(token)")
        }
        #expect(reopened?.zones == watch.zones && reopened?.zones != nil, "a watch app that starts over has them back")
    }

    /// And deleted when the workout ends: never in the file after it, never in the finished workout it sends back.
    @Test func theNumbersAreGoneOnceTheWorkoutEnds() throws {
        var (desk, watch, run) = try Self.cardioWatch(reads: true)
        var sent = Self.sample
        sent.liftHigh = 166
        sent.restHigh = 148
        sent.nudges = true
        _ = watch.receive(try WatchLink.write(Self.rangesHead(run, link: desk.linkID), sent), now: F.start)
        #expect(watch.zones != nil)
        let finished = try F.finish(&watch)
        #expect(watch.zones == nil, "the workout ended: the numbers go")
        let text = try Self.file(watch).text
        for token in ["\"aims\"", "\"liftHigh\"", "\"restHigh\"", "\"nudges\"", "\"watchZones\""] {
            #expect(!text.contains(token), "the carrier's file still holds \(token)")
        }
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(finished)) as? [String: Any])
        #expect(Set(object.keys).isDisjoint(with: ["aims", "liftHigh", "restHigh", "nudges", "watchZones", "zones"]))
        // An end without logging lets them go too, and so does the iPhone saying heart rate is no longer read.
        var (endDesk, ending, endRun) = try Self.cardioWatch(reads: true)
        _ = ending.receive(try WatchLink.write(Self.rangesHead(endRun, link: endDesk.linkID), sent), now: F.start)
        _ = try F.move(&ending) { $0.end(now: F.at(5)) }
        #expect(ending.zones == nil)
        var (offDesk, turnedOff, offRun) = try Self.cardioWatch(reads: true)
        _ = turnedOff.receive(try WatchLink.write(Self.rangesHead(offRun, link: offDesk.linkID), sent), now: F.start)
        var context = offDesk.context
        context.savesToHealth = true
        context.readsHeartRate = false
        _ = turnedOff.receive(try F.message(WatchLink.Kind.context, context, link: offDesk.linkID), now: F.start)
        #expect(turnedOff.zones == nil, "heart rate is no longer read: the numbers go")
    }

    /// The numbers come with the plan, so a workout started with the iPhone out of reach has them; an earlier build,
    /// which reads the plan's body as the run alone, still takes the plan.
    @Test func theNumbersComeWithThePlan() throws {
        var desk = WatchDesk(), watch = WatchRunCarrier()
        #expect(desk.offer(F.plan()) == true)
        var context = desk.context
        context.savesToHealth = true
        context.readsHeartRate = true
        _ = watch.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        let offered = try #require(desk.offered)
        let numbers = WatchZoneRanges(aims: [], liftHigh: 166, restHigh: 148)
        let body = WatchPlanBody(run: offered, zones: numbers)
        #expect(watch.receive(try F.message(WatchLink.Kind.plan, body, about: offered, link: desk.linkID), now: F.start) == [.ready(offered)])
        #expect(watch.planZones == WatchSessionRules.HeldRanges(sessionID: offered.sessionID, ranges: numbers))
        let run = try F.begin(&watch)
        #expect(watch.zones?.ranges == numbers && watch.zones?.sessionID == run.sessionID && watch.planZones == nil)
        #expect(run.watchHeartRate == nil, "the run itself carries no number")

        // Read as an earlier build reads it: the run alone, the numbers passed over.
        let bytes = try F.message(WatchLink.Kind.plan, body, about: offered, link: desk.linkID)
        guard case .message(_, let opened) = WatchLink.read(bytes) else { Issue.record("unreadable"); return }
        #expect(WatchLink.body(GuidedWorkoutRunState.self, of: opened) == offered)
        // And a plan from an earlier iPhone, the run alone, is still taken, with no numbers.
        var older = WatchRunCarrier()
        _ = older.receive(try F.message(WatchLink.Kind.context, context, link: desk.linkID), now: F.start)
        #expect(older.receive(try F.offer(desk), now: F.start) == [.ready(offered)])
        #expect(older.plan == offered && older.planZones == nil)
    }

    /// The iPhone's numbers for a plan: the ranges, the two lifting lines from the maximum, and the switch.
    @Test func theIPhoneSendsTheLinesAndTheSwitchWithThePlan() throws {
        let defaults = try #require(UserDefaults(suiteName: "fernlet.tests.watchNumbers.\(UUID().uuidString)"))
        let store = makeTestStore()
        let (_, _, cardio) = try Self.cardioWatch(reads: true)
        #expect(store.zoneRangesForWatchPlan(cardio, reads: false, defaults: defaults) == nil, "no full yes: nothing goes")
        let maximum = store.heartRateZones().maximumHeartRate
        let lifting = try #require(store.zoneRangesForWatchPlan(F.plan(), reads: true, defaults: defaults))
        #expect(lifting.aims.isEmpty && lifting.nudges == nil)
        #expect(lifting.liftHigh == Int((0.9 * maximum).rounded(.up)) && lifting.restHigh == Int((0.8 * maximum).rounded(.up)))
        let quiet = try #require(store.zoneRangesForWatchPlan(cardio, reads: true, defaults: defaults))
        #expect(quiet.aims.map(\.zone) == [2, 4] && quiet.liftHigh == nil && !quiet.nudgesOn, "Zone nudges is off until turned on")
        defaults.set(true, forKey: WorkoutZonePreferences.zoneNudgesKey)
        #expect(try #require(store.zoneRangesForWatchPlan(cardio, reads: true, defaults: defaults)).nudgesOn)
        store.duressSessionActive = true
        #expect(store.zoneRangesForWatchPlan(cardio, reads: true, defaults: defaults) == nil, "never in a decoy")
    }

    /// The whole numbers the watch is given judge every whole reading as the maximum does on the iPhone.
    @Test func theWholeLinesJudgeAsTheMaximumDoes() {
        var differ: [String] = []
        for maximum in stride(from: 140.0, through: 215.0, by: 0.5) {
            let lines = LiftHeartRateEasing.Lines(maximum: maximum)
            let whole = LiftHeartRateEasing.Lines(high: lines.wholeHigh, restHigh: lines.wholeRestHigh)
            for bpm in 90...230 where (Double(bpm) >= lines.high) != (Double(bpm) >= whole.high)
                || (Double(bpm) >= lines.restHigh) != (Double(bpm) >= whole.restHigh) {
                differ.append("\(bpm) against \(maximum)")
            }
        }
        #expect(differ.isEmpty, "judged differently: \(differ.prefix(5))")
        #expect(WatchZoneRanges(aims: [], liftHigh: 150, restHigh: 160).lines == nil, "a rest line above the set's makes no sense")
        #expect(WatchZoneRanges(aims: [], liftHigh: 400, restHigh: 160).lines == nil)
        #expect(WatchZoneRanges(aims: []).lines == nil)
    }

    /// On a cardio part with a fresh reading and its range; otherwise nothing, with nothing said why.
    @Test func theLineShowsOnlyOnACardioPartWithAFreshReading() throws {
        var (_, watch, run) = try Self.cardioWatch(reads: true)
        let reading = WatchHeartRateReading(bpm: 166, at: F.at(10))
        let line = try #require(WatchSessionRules.heartRateLine(for: run, ranges: Self.sample, reading: reading, now: F.at(12)))
        #expect(line.target == 4 && line.bpm == 166 && line.range == 147...163 && line.band == .high, "a hard part aims for zone 4")
        #expect(WatchSessionRules.heartRateLine(for: run, ranges: Self.sample, reading: reading, now: F.at(30)) != nil)
        #expect(WatchSessionRules.heartRateLine(for: run, ranges: Self.sample, reading: reading, now: F.at(31)) == nil,
                "20 seconds without a reading: gone")
        #expect(WatchSessionRules.heartRateLine(for: run, ranges: nil, reading: reading, now: F.at(12)) == nil, "no ranges came")
        let easyOnly = WatchZoneRanges(aims: [.init(zone: 2, low: 120, high: 135)])
        #expect(WatchSessionRules.heartRateLine(for: run, ranges: easyOnly, reading: reading, now: F.at(12)) == nil)
        #expect(WatchSessionRules.heartRateLine(for: run, ranges: Self.sample, reading: nil, now: F.at(12)) == nil)

        let easy = try F.move(&watch) { $0.markSetDone(now: F.at(60)) }
        let calm = WatchHeartRateReading(bpm: 128, at: F.at(61))
        #expect(WatchSessionRules.heartRateLine(for: easy, ranges: Self.sample, reading: calm, now: F.at(62))?.band == .inRange)
        let paused = try F.move(&watch) { $0.pause(now: F.at(63)) }
        #expect(WatchSessionRules.heartRateLine(for: paused, ranges: Self.sample, reading: calm, now: F.at(64)) == nil)

        var (_, lifting) = try Self.watch(saves: true, reads: true)
        let lift = try F.begin(&lifting)
        #expect(WatchSessionRules.heartRateLine(for: lift, ranges: Self.sample, reading: calm, now: F.at(62)) == nil,
                "nothing while lifting")
    }

    /// "Next" keeps to one line only while the heart rate shows and some of it still has room (pick A, 42 mm in Spanish).
    @Test func nextKeepsToOneLineOnlyToMakeRoomForTheHeartRate() {
        #expect(WatchSessionRules.heartRateRows == 2, "the reading and the word")
        #expect(WatchSessionRules.nextKeepsToOneLine(showsHeartRate: true, rowsGivenWay: 0), "all of it on the page")
        #expect(WatchSessionRules.nextKeepsToOneLine(showsHeartRate: true, rowsGivenWay: 1), "the word gave way, the reading stays")
        #expect(!WatchSessionRules.nextKeepsToOneLine(showsHeartRate: true, rowsGivenWay: 2), "no room even so: wraps as before")
        #expect(!WatchSessionRules.nextKeepsToOneLine(showsHeartRate: false, rowsGivenWay: 0), "no reading: nothing shrinks")
    }

    /// The iPhone sends nothing without the full yes, and nothing for a workout that is not the watch's one under way.
    @Test func theIPhoneSendsRangesOnlyForTheWatchsWorkoutWithTheFullYes() throws {
        let (_, _, run) = try Self.cardioWatch(reads: true)
        let store = makeTestStore()
        #expect(store.zoneRangesForWatch(run, reads: false) == nil, "no full yes: nothing goes")
        #expect(store.zoneRangesForWatch(run, reads: true) == nil, "not the workout shown here")
    }

    /// The watch's line in the words the iPhone already has, with the Lock Screen's Spanish (owner, 2026-12-20: alta /
    /// baja), the same for Spain, Mexico and Latin America.
    @Test func theLineIsInTheApprovedWords() throws {
        let approved: [String: (en: String, es: String)] = [
            "%lld bpm · aim %lld–%lld": ("%1$lld bpm · aim %2$lld–%3$lld", "%1$lld lpm · ideal %2$lld–%3$lld"),
            "in range": ("in range", "en rango"),
            "a little high": ("a little high", "un poco alta"),
            "a little low": ("a little low", "un poco baja"),
            "Heart rate %lld, aiming for %lld to %lld, %@": ("Heart rate %1$lld, aiming for %2$lld to %3$lld, %4$@",
                                                            "Frecuencia cardiaca %1$lld, ideal entre %2$lld y %3$lld, %4$@"),
        ]
        let data = try Data(contentsOf: RepoRoot.url("App/FernletWatch/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        for (key, words) in approved {
            let localizations = try #require(strings[key]?["localizations"] as? [String: [String: [String: String]]], "\(key)")
            #expect(localizations["en"]?["stringUnit"]?["value"] == words.en)
            for language in ["es", "es-MX", "es-419"] {
                #expect(localizations[language]?["stringUnit"]?["value"] == words.es, "\(key) in \(language)")
            }
        }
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
        // The location sentence joined them in step 10 (`WatchOutdoorOfferTests`).
        #expect(Set(strings.keys) == Set(approved.keys).union(["NSLocationWhenInUseUsageDescription"]))
        for (key, words) in approved {
            #expect(plist[key] as? String == words.en, "\(key) in Info.plist")
            let localizations = try #require(strings[key]?["localizations"] as? [String: [String: [String: String]]])
            #expect(localizations["en"]?["stringUnit"]?["value"] == words.en)
            for language in ["es", "es-MX", "es-419"] {
                #expect(localizations[language]?["stringUnit"]?["value"] == words.es, "\(key) in \(language)")
            }
        }
        // Location joined in step 10: CoreLocation stops the app when background location is allowed without it, which the
        // watch does only while a run outdoors records, with the session running (`WatchLocation.swift`). It counts only
        // under `UIBackgroundModes`: `WKBackgroundModes` has no such value (found in step 10b, at the first run started).
        // Slow breathing's own session joined in step 11 (`WatchMindfulSession.swift`), and that value counts only here.
        #expect(plist["WKBackgroundModes"] as? [String] == ["workout-processing", "mindfulness"], "the sessions keep the app running")
        #expect(plist["UIBackgroundModes"] as? [String] == ["location"], "and location reads only with it")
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
