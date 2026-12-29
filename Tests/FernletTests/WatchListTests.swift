import FernletDomainModel
import FernletFoundation
import FernletScoring
import Foundation
import Testing
@testable import Fernlet

/// The list the iPhone sends for the watch's faces, cards and Today page (watch plan step 11, picks A, B and D), and what
/// the watch reads from it by its own clock. Plain values: nothing here is proof on a watch.
@MainActor
@Suite struct WatchListTests {
    static let calendar = Calendar.current
    /// 10:00 on an ordinary day.
    static let morning = calendar.date(from: DateComponents(year: 2027, month: 3, day: 10, hour: 10))!
    static let day = FernletDate.dayKey(for: morning)

    static func at(_ hour: Int, _ minute: Int = 0, dayAfter days: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 3, day: 10 + days, hour: hour, minute: minute))!
    }

    static func list() -> WatchList {
        WatchList(dayKey: day, name: "Moss", look: WatchSproutLook(bodyStyleRaw: "classic", bodyColorHex: "88AA66", accessoryRaw: "none"),
                  state: CompanionState.tired.rawValue, bottles: 3, target: 6, isRestDay: true, nextMinutes: 40,
                  bedtimeMinute: 1_320, wakeMinute: 390, address: WatchList.feminine)
    }

    static func object<Value: Encodable>(_ value: Value) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    /// Pick A's fields, the day they belong to, and nothing else. A new one needs the owner's word first.
    @Test func theListHoldsExactlyWhatWasApproved() throws {
        let approved: Set<String> = ["day", "name", "look", "state", "bottles", "target", "rest", "minutes", "bedtime", "wake", "address"]
        #expect(Set(try Self.object(Self.list()).keys) == approved)
        #expect(Set(WatchList.CodingKeys.allCases.map(\.rawValue)) == approved)
        #expect(Set(try Self.object(WatchListBody(list: Self.list(), got: [UUID()])).keys) == ["list", "got"])
        // The look is the widget's, without a word on how the day goes.
        let look = Set(Mirror(reflecting: try #require(Self.list().look)).children.compactMap(\.label))
        for banned in ["state", "score", "feeling", "emotion", "hearts", "name"] {
            #expect(!look.contains { $0.lowercased().contains(banned) }, "the look says \(banned)")
        }
    }

    /// The tokens and numbers the two devices must agree on.
    @Test func theWatchReadsTheIPhonesOwnTokens() {
        #expect(WatchList.feminine == GuidedWorkoutRunState.AddressToken.feminine)
        #expect(WatchList.standardTarget == FernletSettings().hydrationTarget)
        #expect(WatchBreath.Pattern.allCases.map(\.rawValue) == BreathingPreset.all.map(\.id))
        #expect(WatchKeptLog().pattern == .box && WatchKeptLog().minutes == 1)
        #expect(WatchLoggedBody.mostTaps + WatchLoggedBody.mostFeelings + WatchLoggedBody.mostBreaths < WatchDesk.maxTaken / 2)
    }

    /// A field an earlier or later iPhone leaves out, and one this watch does not know, both still read.
    @Test func anotherBuildsListStillReads() throws {
        let short = try JSONDecoder().decode(WatchList.self, from: Data(#"{"day":"2027-03-10","later":{"a":1}}"#.utf8))
        var shared = WatchShared()
        shared.take(WatchListBody(list: short))
        let today = shared.today(at: Self.morning)
        #expect(today.name == nil && today.look == nil && today.state == nil && today.bottles == 0 && today.target == 4)
        #expect(today.bedtime == .standard && today.address == .masculine && today.workout == .nothing)
        var odd = Self.list()
        odd.state = "Radiant"
        shared.take(WatchListBody(list: odd))
        #expect(shared.today(at: Self.morning).state == nil)
        // And a watch no list has reached, beside an iPhone that sends none.
        #expect(WatchShared().today(at: Self.morning).target == 4)
    }

    /// Midnight by the watch's own clock: the state and the rest day go and water starts at 0; the rest stays.
    @Test func midnightClearsTheDayAndKeepsTheRest() {
        var shared = WatchShared()
        shared.take(WatchListBody(list: Self.list()))
        let before = shared.today(at: Self.at(21))
        #expect(before.state == .tired && before.bottles == 3 && before.workout == .restDay)
        let after = shared.today(at: Self.at(9, dayAfter: 1))
        #expect(after.state == nil && after.bottles == 0 && after.workout == .nothing)
        #expect(after.name == "Moss" && after.look == before.look && after.target == 6 && after.address == .feminine)
        #expect(after.bedtime == before.bedtime)
        // The file says so too once the watch looks at it.
        shared.startDay(FernletDate.dayKey(for: Self.at(9, dayAfter: 1)))
        #expect(shared.list?.state == nil && shared.list?.bottles == 0 && shared.list?.isRestDay == nil && shared.list?.name == "Moss")
        #expect(WatchToday.changes(shared, after: Self.at(21)) == [Self.at(22, 30), Self.at(0, dayAfter: 1), Self.at(6, 30, dayAfter: 1)])
    }

    /// Asleep is the iPhone's rule at every minute, for the standard night, one after midnight, a short one and none.
    @Test func theWatchFallsAsleepWithTheIPhone() {
        for (bedtime, wake) in [(1_350, 420), (60, 540), (1_430, 10), (1_400, 1_420), (600, 600), (0, 1)] {
            let phone = CompanionSleepWindow(bedtimeMinute: bedtime, wakeMinute: wake)
            let watch = WatchBedtime(bedtimeMinute: bedtime, wakeMinute: wake)
            for minute in 0..<1_440 where phone.isPastWindDown(atMinute: minute) != watch.isAsleep(at: Self.at(minute / 60, minute % 60)) {
                Issue.record("\(bedtime) to \(wake): they differ at \(minute)")
            }
        }
        let standard = CompanionSleepWindow.standard
        #expect(WatchBedtime.standard == WatchBedtime(bedtimeMinute: standard.bedtimeMinute, wakeMinute: standard.wakeMinute))
        #expect(WatchBedtime.windDownMinutes == CompanionSleepWindow.windDownMinutes)
        #expect(WatchBedtime(bedtimeMinute: 600, wakeMinute: 600).changes(after: Self.morning).isEmpty)
        #expect(WatchBedtime.standard.nextBedtime(after: Self.morning) == Self.at(22, 30))
    }

    /// Pick D's five, in their order.
    @Test func theNextWorkoutPieceSaysOneOfFive() throws {
        let running = WatchWorkoutNow.Running(title: "Legs", exercise: "Squat", set: 2, of: 3), list = Self.list()
        var now = WatchWorkoutNow(ready: "Push", running: running, done: .init(title: "Legs", dayKey: Self.day))
        func says(_ list: WatchList?) -> WatchNextWorkout { .now(now, list: list, dayKey: Self.day) }
        #expect(says(list) == .running(running))
        now.running = nil
        #expect(says(list) == .ready(title: "Push", minutes: 40))
        now.ready = nil
        #expect(says(list) == .done(title: "Legs"))
        now.done?.dayKey = "2027-03-09"
        #expect(says(list) == .restDay)
        #expect(says(nil) == .nothing)
    }

    /// The summary follows the watch's run from ready to done, and outlives the carrier letting the run go.
    @Test func theSummaryFollowsTheRun() throws {
        typealias F = WatchLinkFixture
        var (desk, watch) = try F.ready()
        #expect(WatchWorkoutNow(watch, before: nil) == WatchWorkoutNow(ready: "Legs"))
        _ = try F.begin(&watch)
        #expect(WatchWorkoutNow(watch, before: nil).running == .init(title: "Legs", exercise: "Squat", set: 1, of: 2))
        let done = try F.finish(&watch)
        let summary = WatchWorkoutNow(watch, before: nil)
        #expect(summary.running == nil && summary.done?.title == "Legs")
        #expect(desk.offer(nil) == true)
        let saved = try F.message(WatchLink.Kind.saved, WatchNothing(), about: done, link: desk.linkID)
        _ = watch.receive(saved, now: F.start)
        watch.close()
        #expect(watch.run == nil && WatchWorkoutNow(watch, before: summary).done == summary.done)
        // Nothing of the body in it.
        #expect(Set(try Self.object(summary).keys) == ["done"])
    }
}

/// The one file the watch app shares with its widgets (step 11).
@MainActor
@Suite struct WatchSharedFileTests {
    private let directory = uniqueAppGroupDirectory()
    private var file: WatchSharedFile { WatchSharedFile(directory: directory) }
    private let now = WatchListTests.morning

    @Test func theWidgetsAndTheAppKeepEachOthersChanges() throws {
        let app = file, widgets = WatchSharedFile(directory: directory)
        #expect(app.change { $0.take(WatchListBody(list: WatchListTests.list())); return true } != nil)
        #expect(widgets.tap(1, at: now) && app.tap(1, at: now) && widgets.tap(-1, at: now))
        let shared = try #require(app.read())
        #expect(shared.taps.map(\.change) == [1, 1, -1] && shared.bottles(on: WatchListTests.day) == 4 && shared.isWaitingForPhone)
        // The keys are what the widgets may read: no feeling and no breathing session among them.
        #expect(Set(try WatchListTests.object(shared).keys) == ["list", "taps"])
        #expect(try Self.isLeftOutOfBackup(directory.appendingPathComponent(WatchSharedFile.name)))
        #expect(app.clear() && widgets.read() == WatchShared())
        #expect(app.clear(), "clearing nothing is no failure")
    }

    /// Whether the file at `url` stays out of device backups. Reads it afresh: a `URL` keeps old answers.
    static func isLeftOutOfBackup(_ url: URL) throws -> Bool {
        try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    @Test func aTapThatChangesNothingIsRefused() throws {
        #expect(!file.tap(-1, at: now), "− at 0 was taken")
        #expect(try #require(file.read()).taps.isEmpty)
        var full = WatchListTests.list()
        full.bottles = 30
        #expect(file.change { $0.take(WatchListBody(list: full)); return true } != nil)
        #expect(!file.tap(1, at: now) && file.tap(-1, at: now))
    }

    /// A file that makes no sense starts again; one that cannot be opened is left as it is.
    @Test func aBrokenFileStartsAgainAndALockedOneIsKept() throws {
        let url = directory.appendingPathComponent(WatchSharedFile.name)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("nonsense".utf8).write(to: url)
        #expect(file.read() == WatchShared() && file.tap(1, at: now))
        // A folder in its place cannot be read as a file, as one before the first unlock cannot.
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        #expect(file.read() == nil && !file.tap(1, at: now))
    }

    /// A day's bottles, the same on both devices: one tap at a time, never below 0.
    @Test func tapsCountOneAtATime() {
        func taps(_ changes: Int...) -> [WatchWaterTap] { changes.map { WatchWaterTap($0, at: now) } }
        #expect(WatchWaterTap.bottles(0, after: taps(-1, 1)) == 1)
        #expect(WatchWaterTap.bottles(1, after: taps(-1, -1, 1)) == 1)
        #expect(WatchWaterTap.bottles(29, after: taps(1, 1, 1, -1)) == 29)
        #expect(WatchWaterTap.bottles(2, after: taps(500)) == 3)
    }
}
