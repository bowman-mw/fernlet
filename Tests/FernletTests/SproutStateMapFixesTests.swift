import Foundation
import QuartzCore
import Testing
import FernletDomainModel
import FernletScoring
import FernletSocial
import DiaryStore
import WorldMapStore
@testable import Fernlet

/// The Sprout findings of the state-machine map (2026-11-30, page CXFJn4RDMy8vcfc2CKRbwZ), fixed 2026-12-01 with
/// the owner's picks: the feeling reads the drawn band, a past day is scored again after Edit day, and the Today
/// card says "Asleep" while Sprout sleeps. One test (or more) per finding key (`machine-id#index`).
///
/// The widget extension has no test target, so its half is read off disk (`RepoRoot.source`), as
/// `WidgetWorldTests` does.
@MainActor
struct SproutStateMapFixesTests {
    private static let widgetRoot = "App/FernletWidgets/"

    /// A calendar on UTC, so the day's instants are the same on every test host.
    private static func utc() throws -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(secondsFromGMT: 0))
        return calendar
    }

    /// `hour`:`minute` on 2026-11-20 (UTC).
    private static func at(_ hour: Int, _ minute: Int = 0) throws -> Date {
        let calendar = try utc()
        return try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: hour, minute: minute)))
    }

    private static func tempDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("fernlet.tests.sprout-state.\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    // MARK: - companion-state-band#0: the widget's gold-heart lift fades with the hearts

    /// With no gold heart the snapshot carries the day's own band only; with one, the lifted band too, and the
    /// lifted pair stays in the old fields for an older widget.
    @Test func theSnapshotCarriesTheBandForEachHeartCount() throws {
        let plain = makeTestStore()
        let bands = try #require(plain.currentWidgetSnapshot().bandsByGoldHearts)
        #expect(bands == [WidgetSnapshot.Band(stateRaw: plain.liveCompanionState(goldHearts: 0).rawValue, score: plain.score)])

        let lifted = makeTestStore()
        #expect(lifted.heartLedger.recordReceivedHeart(id: UUID(), senderDisplayName: "Sam", senderFingerprint: "a"))
        let snapshot = lifted.currentWidgetSnapshot()
        #expect(snapshot.goldHeartEnds?.count == 1)
        let two = try #require(snapshot.bandsByGoldHearts)
        #expect(two.count == 2)
        #expect(two.first?.score == lifted.score, "index 0 is the day's own score")
        #expect(two.last?.score == GoldHeartRules.boosted(score: lifted.score, goldHearts: 1))
        #expect(two.last?.stateRaw == snapshot.companionStateRaw && two.last?.score == snapshot.score,
                "the old fields keep the lifted pair of the publish moment")
    }

    /// A decoy publishes no ends, so its widget draws the day's own band only.
    @Test func aDecoyPublishesOnlyTheDaysOwnBand() {
        let store = makeTestStore()
        #expect(store.heartLedger.recordReceivedHeart(id: UUID(), senderDisplayName: "Sam", senderFingerprint: "a"))
        store.duressSessionActive = true
        defer { store.duressSessionActive = false }
        #expect(store.widgetBandsByGoldHearts().count == 1)
        #expect(store.goldHeartBandChanges().isEmpty)
    }

    /// The widget draws the band for the hearts still ahead of each entry's date, and both copies of the
    /// snapshot carry the same `Band` shape under the same key.
    @Test func theWidgetDrawsTheBandForTheHeartsStillShowing() throws {
        let bundle = try RepoRoot.source(Self.widgetRoot + "FernletWidgetsBundle.swift")
        #expect(bundle.contains("return WidgetCompanionState(rawValue: snapshot.band(at: date).stateRaw)"))
        #expect(bundle.contains("return snapshot.band(at: date).score"))
        #expect(!bundle.contains("return snapshot.score"), "the care score must not read the publish moment's lifted score")
        let models = try RepoRoot.source(Self.widgetRoot + "WidgetSharedModels.swift")
        #expect(models.contains("struct Band: Codable, Equatable {\n        var stateRaw: String\n        var score: Double\n    }"))
        #expect(models.contains("var bandsByGoldHearts: [Band]? = nil"))
        #expect(models.contains("let showing = WidgetHearts.gold(ends: goldHeartEnds ?? [], at: date)"))
        #expect(models.contains("return bands[min(max(showing, 0), bands.count - 1)]"))
        #expect(models.contains("snapshot.bandsByGoldHearts = nil"), "the widget's own day-roll bump drops yesterday's bands")

        var snapshot = WidgetSnapshot(companionStateRaw: "Okay", score: 0.6, bottleCount: 2, hydrationTarget: 4,
                                      macroSummary: .init(protein: 1, carbs: 1, fat: 1), dateKey: "2026-12-01",
                                      computedAt: Date(timeIntervalSince1970: 1_790_000_000))
        snapshot.bandsByGoldHearts = [.init(stateRaw: "Tired", score: 0.5), .init(stateRaw: "Okay", score: 0.6)]
        let json = try #require(String(data: try WidgetBridgeFiles.makeEncoder().encode(snapshot), encoding: .utf8))
        for key in ["\"bandsByGoldHearts\"", "\"stateRaw\"", "\"score\""] { #expect(json.contains(key), "missing \(key)") }
        let back = try WidgetBridgeFiles.makeDecoder().decode(WidgetSnapshot.self, from: Data(json.utf8))
        #expect(back.bandsByGoldHearts == snapshot.bandsByGoldHearts)
    }

    /// The app's optimistic water bump on a new day drops yesterday's bands with yesterday's band, or the
    /// re-stamped day would draw them.
    @Test func aDayRollWaterBumpDropsYesterdaysBands() throws {
        let directory = try Self.tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = WidgetSnapshotFileStore(directory: directory)
        var snapshot = WidgetSnapshot(companionStateRaw: "Thriving", score: 0.8, bottleCount: 3, hydrationTarget: 4,
                                      macroSummary: .init(protein: 1, carbs: 1, fat: 1), dateKey: "2026-12-01",
                                      computedAt: Date(timeIntervalSince1970: 1_790_000_000))
        snapshot.bandsByGoldHearts = [.init(stateRaw: "Okay", score: 0.72), .init(stateRaw: "Thriving", score: 0.8)]
        #expect(file.write(snapshot))
        #expect(file.applyOptimisticWaterPlusOne(dayKey: "2026-12-02"))
        let rolled = try #require(file.read())
        #expect(rolled.companionStateRaw == "" && rolled.bandsByGoldHearts == nil)
    }

    // MARK: - companion-emotion#2: the feeling reads the drawn band

    /// The band changes at each heart's end that changes it, earliest first; no change when every count
    /// draws the same band, and never more than the two gold hearts there can be.
    @Test func theBandChangesAtTheHeartsThatMoveIt() {
        let first = Date(timeIntervalSince1970: 1_790_000_000), second = first.addingTimeInterval(3_600)
        let bands: [CompanionState] = [.tired, .okay, .okay]
        let changes = FernletStore.bandChanges(ends: [first, second]) { bands[$0] }
        #expect(changes == [CompanionBandChange(at: second, state: .tired)], "only the last heart's fade drops Okay to Tired")
        #expect(FernletStore.bandChanges(ends: [first, second]) { _ in .okay }.isEmpty)
        let three = FernletStore.bandChanges(ends: [first, second, second.addingTimeInterval(60)]) { $0 >= 2 ? .thriving : .okay }
        #expect(three == [CompanionBandChange(at: first, state: .okay)])
    }

    /// A gold heart lifting Tired to Okay: until it fades the widget's feeling is Okay's (none), after it the
    /// tired feeling Tired's band brings — never Okay's word over a tired feeling.
    @Test func theWidgetFeelingDropsWhenTheHeartFades() throws {
        let calendar = try Self.utc()
        let inputs = CompanionEmotionInputs(state: .okay, appetiteCuesEnabled: false)
        let fade = try Self.at(15)
        let timeline = CompanionEmotionEngine.timeline(for: inputs, dayContaining: try Self.at(12),
                                                       bandChanges: [CompanionBandChange(at: fade, state: .tired)],
                                                       calendar: calendar)
        func feeling(_ hour: Int, _ minute: Int = 0) throws -> CompanionEmotion? {
            CompanionEmotionEngine.emotion(in: timeline, at: try Self.at(hour, minute), calendar: calendar)
        }
        #expect(try feeling(14) == nil, "lifted to Okay: the plain face")
        #expect(try feeling(16) == .tired, "the heart has faded: Tired's band, tired feeling")
        #expect(try feeling(22, 40) == .sleepy, "bedtime still comes")
        let plain = CompanionEmotionEngine.timeline(for: inputs, dayContaining: try Self.at(12), calendar: calendar)
        #expect(CompanionEmotionEngine.timeline(for: inputs, dayContaining: try Self.at(12), bandChanges: [], calendar: calendar) == plain)
    }

    /// A change before the day sets the whole day's band; one after midnight is dropped.
    @Test func bandChangesOutsideTheDay() throws {
        let calendar = try Self.utc()
        let inputs = CompanionEmotionInputs(state: .okay, appetiteCuesEnabled: false)
        let noon = try Self.at(12)
        let early = CompanionEmotionEngine.timeline(for: inputs, dayContaining: noon,
                                                    bandChanges: [CompanionBandChange(at: try Self.at(0), state: .tired)],
                                                    calendar: calendar)
        #expect(CompanionEmotionEngine.emotion(in: early, at: try Self.at(10), calendar: calendar) == .tired)
        let late = CompanionEmotionEngine.timeline(for: inputs, dayContaining: noon,
                                                   bandChanges: [CompanionBandChange(at: noon.addingTimeInterval(86_400), state: .tired)],
                                                   calendar: calendar)
        #expect(late == CompanionEmotionEngine.timeline(for: inputs, dayContaining: noon, calendar: calendar))
    }

    /// The Home companion reads the drawn band; the widget path is handed it, so its inputs still read nothing
    /// of the heart ledger (`CompanionEmotionPrivacyTests`).
    @Test func theAppAndTheWidgetFeelTheDrawnBand() throws {
        let emotion = try RepoRoot.source("App/Fernlet/FernletStore+CompanionEmotion.swift")
        #expect(emotion.contains("inputs.heartGlowUntil = heartGlowUntil\n        inputs.state = liveCompanionState"))
        #expect(emotion.contains("if let band { inputs.state = band }"))
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        #expect(store.contains("band: liveCompanionState(goldHearts: widgetGoldHeartEnds(at: heartsAt).count),"))
        #expect(store.contains("bandChanges: goldHeartBandChanges(at: heartsAt)),"))
    }

    // MARK: - companion-state-band#1: a friend's vibe in the person's language

    /// Each vibe has its own catalog key in the module's bundle (so Spanish reaches it), and the friend list
    /// shows that display form, never the wire value.
    @Test func aFriendsVibeIsLocalized() throws {
        #expect(FriendFuzzyState.allCases.map(\.displayName) == ["Thriving", "Okay", "Struggling"])
        let source = try RepoRoot.source("FernletKit/Sources/FernletDomainModel/FriendState.swift")
        for key in ["friendVibe.thriving", "friendVibe.okay", "friendVibe.struggling"] {
            #expect(source.contains("String(localized: \"\(key)\""), "\(key) is not a catalog key")
        }
        #expect(source.components(separatedBy: "bundle: .module").count - 1 >= 3)
        let list = try RepoRoot.source("App/Fernlet/FriendListView.swift")
        #expect(list.contains("Text(verbatim: cached.fuzzyState.displayName)"))
        let catalog = try RepoRoot.source("FernletKit/Sources/FernletDomainModel/Localizable.xcstrings")
        for key in ["friendVibe.thriving", "friendVibe.okay", "friendVibe.struggling"] {
            #expect(catalog.contains("\"\(key)\""), "\(key) is not in the catalog")
        }
    }

    // MARK: - companion-state-band#2: a past day is scored again after Edit day

    /// A meal added to a past day whose row the backfill minted re-scores that row: the new score and band, the
    /// same id, and the summary cleared to regenerate.
    @Test func aPastDayIsScoredAgainAfterItsMealsChange() throws {
        let store = makeTestStore(date: try Self.at(12))
        let past = "2026-11-18"
        store.storeDaySummary("A quiet day.", for: past)
        let minted = try #require(store.dailyScores.first { $0.dateKey == past })
        let macros = Macros(protein: 40, carbs: 60, fat: 20)
        let meal = Meal(name: "Lentil soup", mealType: .lunch, macros: macros, macroSnapshot: macros, calorieSnapshot: 580,
                        micronutrientSnapshot: Micronutrients(), quality: .good, confidence: "high", note: "", source: "manual")
        store.diary.appendMeal(meal, date: past)
        let rescored = try #require(store.dailyScores.first { $0.dateKey == past })
        let day = store.loadDay(for: past)
        #expect(day.meals.count == 1)
        #expect(rescored.score == store.score(for: day))
        #expect(rescored.score != minted.score, "the meal moved the day's score")
        #expect(rescored.companionState == FernletScoring.state(for: rescored.score, isSick: store.isSick(on: past)))
        #expect(rescored.id == minted.id, "the row keeps its identity")
        #expect(rescored.daySummaryText == nil)
        #expect(store.dailyHealthScore(for: past, day: day).score == rescored.score, "Journal and the exports read the new score")
    }

    // MARK: - companion-emotion#0 and #1: asleep shows nothing of the day

    private static func now(_ state: CompanionState, _ emotion: CompanionEmotion?) -> WorldCompanionNow {
        WorldCompanionNow(state: state, look: WorldCompanionLook(body: 0x5E844D),
                          pose: WorldCompanionPose(asleep: emotion?.hidesTheDay == true), emotion: emotion)
    }

    /// The Today card writes "Asleep" while Sprout sleeps, as the widget and the passport's Feeling field do.
    @Test func theTodayCardSaysAsleepWhileSproutSleeps() {
        #expect(TodayCompanionCard.dayWord(for: Self.now(.thriving, .asleep)) == CompanionEmotion.asleep.displayName)
        #expect(TodayCompanionCard.dayWord(for: Self.now(.thriving, .sleepy)) == CompanionState.thriving.displayName)
        #expect(TodayCompanionCard.dayWord(for: Self.now(.okay, nil)) == CompanionState.okay.displayName)
    }

    /// The passport photo's VoiceOver label says "Asleep", never the band, while Sprout sleeps.
    @Test func thePassportPhotoSaysAsleepWhileSproutSleeps() throws {
        #expect(PassportSproutFeeling.spokenState(of: Self.now(.tired, .asleep)) == CompanionEmotion.asleep.displayName)
        #expect(PassportSproutFeeling.spokenState(of: Self.now(.tired, .happy)) == CompanionState.tired.displayName)
        let page = try RepoRoot.source("App/Fernlet/World/Passport/Sprout/PassportSproutPage.swift")
        #expect(page.contains("PassportSproutCopy.photoLabel(name: model.name, state: PassportSproutFeeling.spokenState(of: now))"))
        #expect(!page.contains("state: model.state.displayName"))
    }

    // MARK: - companion-state-band#3: midnight with the app in front

    /// The day rolls at the day change itself while the app stays in front, not only on the next foreground.
    @Test func theDayRollsAtMidnightWithTheAppOpen() throws {
        let view = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(view.contains(".onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in rollDayIfNeeded() }"))
        #expect(view.components(separatedBy: "rollDayIfNeeded()").count - 1 == 3, "the midnight hook, the foreground and the function")
    }

    // MARK: - body-signal-state#0: yesterday's body reading

    /// A reading taken before midnight is refreshed after it, however recent; within a day the debounce holds.
    @Test func theBodyReadingIsRefreshedOnANewDay() async throws {
        let directory = try Self.tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeTestStore()
        store.setStressAwarenessEnabled(true)
        let service = StressService(stateDirectory: directory)
        var fetches = 0
        service.attach(store: store, fetchMetricDays: { _ in
            fetches += 1
            return []
        })
        let calendar = try Self.utc()
        let lateEvening = try Self.at(23, 50)
        await service.refreshIfNeeded(now: lateEvening, calendar: calendar)
        await service.refreshIfNeeded(now: lateEvening.addingTimeInterval(5 * 60), calendar: calendar)
        #expect(fetches == 1, "debounced within the day")
        await service.refreshIfNeeded(now: lateEvening.addingTimeInterval(15 * 60), calendar: calendar)
        #expect(fetches == 2, "past midnight: refreshed though only 15 minutes passed")
        let view = try RepoRoot.source("App/Fernlet/ContentView.swift")
        #expect(view.contains("guard launcher.isDone else { return }\n        Task { await stressService.refreshIfNeeded() }"))
    }

    // MARK: - widget-companion#0: the widget file vs. a duress wipe

    /// "Delete everything" deletes the widget's snapshot file even when this launch never wired the bridge
    /// (a duress wipe at the lock screen), and wires no mirror doing it.
    @Test func aWipeBeforeTheBridgeIsWiredDeletesTheWidgetFile() async throws {
        let directory = try Self.tempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = makeTestStore(appGroupDirectory: directory)
        #expect(store.widgetSnapshotMirror == nil)
        let file = WidgetSnapshotFileStore(directory: directory)
        #expect(file.write(store.currentWidgetSnapshot()))
        #expect(file.read() != nil)
        _ = await store.deleteAllData(includingHealthKitSamples: false)
        #expect(file.read() == nil, "the widget file survived the wipe")
        #expect(store.widgetSnapshotMirror == nil, "the wipe must not install the mirror")
    }

    // MARK: - map-foot-hops#1: the hop clock never stops mid-hop

    /// A stroll with readings further apart than the clock runs: every frame up to the clock's end, and the last
    /// one AT it, finds Sprout landed, never lifted off its shadow.
    @Test func theHopClockStopsWithSproutOnTheGround() {
        let start = GeoPoint(45.5205, -122.6255)
        var hops = WorldFootHops()
        hops.track(start, pace: 0.7, course: 0, interval: nil, cadence: 1.1, now: 0)
        hops.track(start.offset(east: 0, north: 10), pace: 0.7, course: 0, interval: 14, cadence: 1.1, now: 0.01)
        let deadline = WorldFootHopper.horizon + 0.01
        var lifted = 0, airborne = 0
        for index in 0...Int(deadline * 60) {
            let now = Double(index) / 60
            let pose = hops.advance(to: now, deadline: deadline)?.pose ?? .rest
            if pose.lift > 0 { airborne += 1 }
            if now > deadline - 0.05, pose != .rest { lifted += 1 }
        }
        #expect(airborne > 0, "the stroll does hop")
        #expect(hops.advance(to: deadline, deadline: deadline)?.pose == .rest, "the last frame stands Sprout on the ground")
        #expect(lifted == 0)
        #expect(!WorldFootHops.lands(.step, startingAt: deadline - 0.2, by: deadline))
        #expect(WorldFootHops.lands(.step, startingAt: deadline - 0.5, by: deadline))
    }

    /// The clock draws one last frame AT its end, so the landed pose is what stays on screen.
    @Test func theHopClocksLastFrameIsAtItsEnd() {
        let start = Date(timeIntervalSince1970: 1_790_000_000)
        let until = start.addingTimeInterval(1.01)
        let frames = Array(WorldHopSchedule.Entries(upcoming: start, until: until, step: 1.0 / 30).prefix(100))
        #expect(frames.last == until)
        #expect(frames.count == 32)
        let past = Array(WorldHopSchedule.Entries(upcoming: start, until: .distantPast, step: 1.0 / 30).prefix(5))
        #expect(past == [start], "a stopped clock draws once")
    }
}
