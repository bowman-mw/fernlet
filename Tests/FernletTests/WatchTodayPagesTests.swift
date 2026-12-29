import FernletDomainModel
import Foundation
import SwiftUI
import Testing
@testable import Fernlet

/// The watch's Today page and the pages behind it (watch plan step 11, picks C, G, H, I and J): which page is open, how slow
/// breathing is timed and when it counts, grounding's walk, and the words. The rules' files are compiled into the iPhone app
/// for these; the pages themselves are source scans.
@MainActor
struct WatchTodayPagesTests {
    private static let folder = "App/FernletWatch/"
    private nonisolated static let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private static let pages = ["WatchTodayPage.swift", "WatchFeelingPage.swift", "WatchSlowBreathingPage.swift",
                                "WatchGroundingPage.swift", "WatchTodayWords.swift"]

    // MARK: Which page is open

    /// Each door opens its page whatever was open, over the side its button is on.
    @Test func eachDoorOpensItsPage() {
        var elsewhere: [WatchHomeRoute] = [WatchHomeRoute()]
        for step in WatchTodayStep.allCases {
            var route = WatchHomeRoute(side: .today)
            route.open(step)
            #expect(route.path == [.today(step)] && !route.isFirstInFront && route.isCovered)
            elsewhere.append(route)
        }
        elsewhere.append(WatchHomeRoute(path: [.outdoor(.question), .outdoor(.locationOff(isApproximate: false))]))
        elsewhere.append(WatchHomeRoute(note: .noWorkout))
        let expected: [WatchDoor: WatchHomeRoute] = [
            .workout: WatchHomeRoute(), .today: WatchHomeRoute(side: .today),
            .water: WatchHomeRoute(side: .today, path: [.today(.water)]), .breathe: WatchHomeRoute(side: .today, path: [.today(.breathe)]),
        ]
        #expect(Set(expected.keys) == Set(WatchDoor.allCases))
        for (door, wanted) in expected {
            for var route in elsewhere {
                route.open(door)
                #expect(route == wanted, "\(door)")
            }
        }
    }

    /// The map works only while it is what the person sees: not beside it, and not under a page or its own note.
    @Test func theMapIsInFrontOnlyWhenSeen() {
        #expect(WatchHomeRoute().isFirstInFront)
        #expect(!WatchHomeRoute(side: .today).isFirstInFront)
        #expect(!WatchHomeRoute(path: [.outdoor(.question)]).isFirstInFront)
        #expect(!WatchHomeRoute(note: .waiting).isFirstInFront)
    }

    /// A workout takes the screen and ends at the first page. Losing the plan closes only the pages before a workout.
    @Test func aWorkoutClosesThePages() {
        var route = WatchHomeRoute(side: .today, path: [.today(.breathe)])
        route.cannotStart()
        #expect(route.path == [.today(.breathe)], "breathing is not the plan's business")
        route.runChanged()
        #expect(route == WatchHomeRoute())
        route.path = [.outdoor(.question)]
        route.cannotStart()
        #expect(route.path.isEmpty)
    }

    /// The root takes the door in once and lets go of it, on a cold launch too, and a workout has no Today page beside it.
    @Test func theRootOpensTheDoorOnce() throws {
        let root = try Self.source("FernletWatchApp.swift")
        #expect(root.contains(/\.onChange\(of: page, initial: true\) \{\s+guard let door = page else \{ return \}\s+route\.open\(door\)\s+page = nil/))
        #expect(root.contains(".onChange(of: keeper.carrier.run?.sessionID) { route.runChanged() }"))
        let homes = try Self.sources().filter { $0.value.contains("WatchHomePages(route:") }
        #expect(homes.keys.sorted() == ["FernletWatchApp.swift"])
        #expect(try Self.source("WatchHomePages.swift").contains("isInFront: route.side == .first, isCovered: route.isCovered"))
    }

    // MARK: Breathing's time

    /// Whole breaths until the length is reached, as the iPhone's pacer: box breathing's 16 seconds, the relaxing breath's 19.
    @Test func aSessionIsWholeBreaths() throws {
        let lengths: [(WatchBreath.Pattern, [Double])] = [(.box, [64, 128, 192]), (.relax, [76, 133, 190])]
        for (pattern, seconds) in lengths {
            for (minutes, length) in zip(WatchBreath.lengths, seconds) {
                let clock = try #require(WatchBreathingClock(pattern, minutes: minutes, startedAt: Self.start))
                #expect(clock.end.timeIntervalSince(Self.start) == length, "\(pattern), \(minutes) min")
            }
        }
        for minutes in [0, 4, -1] { #expect(WatchBreathingClock(.box, minutes: minutes, startedAt: Self.start) == nil) }
    }

    /// Three taps over each breath in, none while it is held, one as the breath out begins: the iPhone's own offsets.
    @Test func theTapsAreTheIPhones() throws {
        for pattern in WatchBreath.Pattern.allCases {
            let clock = try #require(WatchBreathingClock(pattern, minutes: 2, startedAt: Self.start))
            var expected: [Double] = [], from = 0.0
            for _ in 0..<clock.breaths {
                for phase in pattern.preset.phases {
                    expected += BreathingPacerHaptics.tapOffsets(for: phase).map { from + $0 }
                    from += phase.seconds
                }
            }
            #expect(clock.taps.count == clock.breaths * 4)
            for (tap, seconds) in zip(clock.taps, expected) { #expect(abs(tap.timeIntervalSince(Self.start) - seconds) < 0.001) }
            #expect(clock.taps == clock.taps.sorted())
        }
        let relax = try #require(WatchBreathingClock(.relax, minutes: 1, startedAt: Self.start))
        #expect(relax.taps.prefix(5).map { ($0.timeIntervalSince(Self.start) * 10).rounded() / 10 } == [0, 1.3, 2.7, 11, 19])
    }

    /// Any date alone says where the breath is, so a screen drawn again after a minute with the wrist down is right.
    @Test func theMomentComesFromTheDateAlone() throws {
        let clock = try #require(WatchBreathingClock(.relax, minutes: 1, startedAt: Self.start))
        let looks: [(Double, Int, BreathPhase.Kind, Int)] = [
            (-1, 0, .inhale, 4), (0, 0, .inhale, 4), (0.5, 0, .inhale, 4), (1, 0, .inhale, 3), (3.9999, 1, .hold, 7), (4, 1, .hold, 7),
            (10.2, 1, .hold, 1), (11, 2, .exhale, 8), (18, 2, .exhale, 1), (19, 3, .inhale, 4), (58, 9, .inhale, 3), (500, 11, .exhale, 1),
        ]
        for (seconds, step, kind, left) in looks {
            let moment = clock.moment(at: Self.start.addingTimeInterval(seconds))
            #expect(moment.step == step && moment.phase.kind == kind && moment.secondsLeft == left, "at \(seconds) s: \(moment)")
        }
        #expect(!WatchBreathingClock.slept(over: Self.start, until: Self.start.addingTimeInterval(5)))
        #expect(WatchBreathingClock.slept(over: Self.start, until: Self.start.addingTimeInterval(5.1)))
    }

    // MARK: When breathing counts

    @Test func onlyAFinishedSessionIsToldOf() async throws {
        let led = Led()
        led.breather.begin(.relax, minutes: 1)
        #expect(led.awake.isOn)
        try await led.settle { if case .finished = led.breather.stage { true } else { false } }
        let clock = try #require(WatchBreathingClock(.relax, minutes: 1, startedAt: Self.start))
        #expect(led.breather.stage == .finished(minutes: 1) && led.finished == [clock] && led.endedAt == clock.end)
        #expect(led.taps == Array(repeating: .breath, count: clock.taps.count) + [.done])
        #expect(!led.awake.isOn && led.awake.starts == 1)
    }

    /// End, the page or app left, watchOS's session over, and a watch that slept: each ends it with nothing told and no last tap.
    @Test func aSessionCutShortTellsNobody() async throws {
        let endings: [(String, (Led) -> Void)] = [
            ("End", { $0.breather.end() }), ("left", { $0.awake.onLeft?() }), ("slept", { $0.now.addTimeInterval(60) }),
            ("off the screen with nothing keeping it", { $0.awake.isOn = false; $0.breather.wentOffScreen() }),
        ]
        for (name, ending) in endings {
            let led = Led()
            led.at(20) { ending(led) }
            led.breather.begin(.box, minutes: 1)
            try await led.settle { led.breather.stage == .setup }
            #expect(led.finished.isEmpty && !led.taps.contains(.done) && led.taps.count < 9, "\(name)")
            #expect(!led.awake.isOn, "\(name)")
        }
    }

    /// With watchOS keeping Fernlet running, a wrist put down doesn't end the breathing, whatever the app is then told.
    @Test func aWristPutDownBreathesOn() async throws {
        let led = Led()
        led.at(20) { led.breather.wentOffScreen() }
        led.breather.begin(.box, minutes: 1)
        led.breather.begin(.relax, minutes: 3)  // A second Begin does nothing while one runs.
        try await led.settle { led.breather.stage != .setup && led.finished.count == 1 }
        #expect(led.breather.stage == .finished(minutes: 1) && led.finished.first?.pattern == .box && led.awake.starts == 1)
    }

    /// The page tells the watch's log of a finished session alone, and nothing else in the watch app does.
    @Test func breathingIsLoggedInOnePlace() throws {
        let tellers = try Self.sources().filter { $0.key != "WatchEveryday.swift" && $0.value.contains(".breathed(") }
        #expect(tellers.keys.sorted() == ["WatchSlowBreathingPage.swift"])
        let page = try Self.source("WatchSlowBreathingPage.swift")
        #expect(page.components(separatedBy: ".breathed(").count == 2)
        let finish = try #require(page.components(separatedBy: "breather.onFinish = {").dropFirst().first?.components(separatedBy: "\n}").first)
        #expect(finish.contains("keeper.everyday.breathed(clock.pattern, minutes: clock.minutes, endedAt: end)"))
        #expect(page.contains(".onDisappear { breather.end() }"))
        #expect(page.contains("@Environment(\\.accessibilityReduceMotion)") && page.contains("guard !isStill else { return }"))
    }

    // MARK: Grounding

    @Test func groundingWalksAtItsOwnPace() {
        var walk = WatchGroundingWalk()
        let leaves = !walk.back()
        #expect(leaves && walk.place == 0, "back from the first step leaves the page")
        for place in 1...WatchGroundingWalk.steps {
            #expect(!walk.isAtEnd)
            walk.next()
            #expect(walk.place == place)
        }
        #expect(walk.isAtEnd)
        walk.next()
        #expect(walk.place == WatchGroundingWalk.steps)
        walk.beginAgain()
        walk.next()
        let isBack = walk.back()
        #expect(isBack && walk.place == 0)
    }

    /// Five steps in the iPhone's words, with no timer, and nothing kept, sent or tapped.
    @Test func groundingIsTheIPhonesAndRecordsNothing() throws {
        let page = try Self.source("WatchGroundingPage.swift"), phone = try RepoRoot.source("App/Fernlet/GroundingView.swift")
        let steps = page.matches(of: /Step\(count: (\d), prompt: ("[^"]+"), hint: ("[^"]+")\)/)
        #expect(steps.count == WatchGroundingWalk.steps && steps.compactMap { Int($0.1) } == [5, 4, 3, 2, 1])
        for step in steps { #expect(phone.contains("prompt: \(step.2), hint: \(step.3)"), "\(step.2)") }
        for line in ["You're here.", "That's enough. Take the calm with you — there's nothing else to do.", "Begin again", "Done", "Next"] {
            #expect(page.contains("\"\(line)\"") && phone.contains("\"\(line)\""), "\(line)")
        }
        for token in ["keeper", "everyday", "Timer", "TimelineView", "Task", "sleep", "Date", "log."] {
            #expect(!page.contains(token), "grounding names \(token)")
        }
    }

    // MARK: Water, Feeling and the words

    /// One drop a bottle up to eight, then a number; and at the largest text a number always.
    @Test func dropsGiveWayToANumber() {
        #expect(WatchDrops(bottles: 2, target: 4, largestText: false) == .row(full: 2, of: 4))
        #expect(WatchDrops(bottles: 9, target: 8, largestText: false) == .row(full: 8, of: 8))
        #expect(WatchDrops(bottles: 9, target: 12, largestText: false) == .count(9, of: 12))
        #expect(WatchDrops(bottles: 2, target: 4, largestText: true) == .count(2, of: 4))
    }

    /// Only water may say it waits, and only once a second has passed: a waiting feeling would show in a decoy that something
    /// real was left out (pick H).
    @Test func onlyWaterSaysItWaits() throws {
        for file in Self.pages where !["WatchTodayPage.swift", "WatchTodayWords.swift"].contains(file) {
            let source = try Self.source(file).lowercased()
            for token in ["waiting", "kept.feelings", "kept.breaths", "sendlogged", "reconnect"] { #expect(!source.contains(token), "\(file) names \(token)") }
        }
        let water = try Self.source("WatchTodayPage.swift")
        #expect(water.contains("if saysWaiting && today.isWaitingForPhone {") && water.contains("patience = Duration.seconds(1)"))
        #expect(!water.contains("kept") && water.contains(".disabled(today.bottles == 0)"))
        let feeling = try Self.source("WatchFeelingPage.swift")
        #expect(feeling.contains(".opacity(isWristDown ? 0 : 1)"), "with the wrist down the page is its name alone")
        #expect(!feeling.contains("isSelected"), "it never shows which was tapped")
        #expect(feeling.contains("@State private var isLogged = false"))
    }

    /// Nothing of the day is in a log line, and no page of today draws anything beyond pick A's list.
    @Test func thePagesSayNothingPrivate() throws {
        for file in Self.pages + ["WatchBreather.swift", "WatchBreathingClock.swift", "WatchMindfulSession.swift", "WatchHomeRoute.swift"] {
            let source = try Self.source(file)
            for token in ["Logger", "log.", "print(", "score", "calor", "heart", "journal", "HealthKit"] {
                #expect(!source.lowercased().contains(token.lowercased()), "\(file) names \(token)")
            }
        }
    }

    /// Every word is there in each Spanish. One the iPhone has too is said the iPhone's way.
    @Test func theWordsAreThereInEachLanguage() throws {
        let watch = try Self.catalog("App/FernletWatch/Localizable.xcstrings"), phone = try Self.catalog("App/Fernlet/Localizable.xcstrings")
        let source = try Self.pages.map { try Self.source($0) }.joined()
        let shared = try RepoRoot.source("App/Fernlet/BreathingPattern.swift")
        var keys = Set(source.matches(of: /(?:Text|Button|LocalizedStringResource)\("((?:[^"\\]|\\\((?:[^)]+)\))+)"/).map { String($0.1) })
        keys.formUnion(source.matches(of: /(?:prompt|hint): "([^"]+)"/).map { String($0.1) })
        keys.formUnion(shared.matches(of: /"(breathing\.[A-Za-z.]+)"/).map { String($0.1) })
        keys = Set(keys.map { $0.replacing(/\\\([^)]+\)/, with: "%lld") })
        #expect(keys.count > 35, "found only \(keys.count) keys")
        for key in keys {
            let entry = try #require(watch[key], "no \(key)")
            for language in ["es", "es-MX", "es-419"] {
                let words = try #require(entry[language], "\(key) has no \(language)")
                if let own = phone[key]?[language], !key.hasPrefix("widget.") { #expect(words == own, "\(key) in \(language)") }
            }
            #expect(entry["es-419"] == entry["es-MX"], "\(key)")
        }
        // The two the watch says that no other screen does, approved 2026-12-21.
        for (key, spanish) in [("On its way to your iPhone.", "En camino a tu iPhone."), ("Waiting for your iPhone", "Esperando a tu iPhone")] {
            for language in ["es", "es-MX"] { #expect(watch[key]?[language]?.contains("\"\(spanish)\"") == true, "\(key)") }
        }
        #expect(TermOfAddress.feminine != .masculine && FeelingTag.allCases.count == 6)
    }

    // MARK: Readers

    private static func source(_ file: String) throws -> String {
        try #require(try sources()[file], "no \(file)")
    }

    /// The watch app's files by name, comments dropped.
    private static func sources() throws -> [String: String] {
        let files = try FileManager.default.contentsOfDirectory(atPath: RepoRoot.url(folder).path).filter { $0.hasSuffix(".swift") }
        return try Dictionary(uniqueKeysWithValues: files.map { file in
            (file, ProximityPlatformBoundaryTests.nonCommentLines(try RepoRoot.source(folder + file), commentPrefix: "//").joined(separator: "\n"))
        })
    }

    /// Each key's words as written, by language.
    private static func catalog(_ path: String) throws -> [String: [String: String]] {
        let read = try JSONSerialization.jsonObject(with: Data(contentsOf: RepoRoot.url(path))) as? [String: Any]
        let strings = try #require(read?["strings"] as? [String: [String: Any]])
        return try strings.mapValues { entry in
            try (entry["localizations"] as? [String: Any] ?? [:]).mapValues {
                String(decoding: try JSONSerialization.data(withJSONObject: $0, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
            }
        }
    }

    /// A breather whose time jumps to whatever it waits for.
    @MainActor private final class Led {
        @MainActor final class Awake: WatchStayingAwake {
            var onLeft: (() -> Void)?
            var isOn = false
            var starts = 0
            func start() { isOn = true; starts += 1 }
            func stop() { isOn = false }
        }

        var now = WatchTodayPagesTests.start
        let awake = Awake()
        private(set) var breather: WatchBreather!
        private(set) var taps: [WatchBreather.Tap] = []
        private(set) var finished: [WatchBreathingClock] = []
        private(set) var endedAt: Date?
        private var due: (at: Date, action: () -> Void)?

        init() {
            breather = WatchBreather(awake: awake, now: { [unowned self] in now }, wait: { [unowned self] in try await reach($0) })
            breather.onTap = { [unowned self] in taps.append($0) }
            breather.onFinish = { [unowned self] in finished.append($0); endedAt = $1 }
        }

        /// Does `action` once the session has reached `seconds`.
        func at(_ seconds: Double, _ action: @escaping () -> Void) {
            due = (WatchTodayPagesTests.start.addingTimeInterval(seconds), action)
        }

        private func reach(_ date: Date) async throws {
            await Task.yield()
            now = max(now, date)
            if let due, now >= due.at {
                self.due = nil
                due.action()
            }
            try Task.checkCancellation()
        }

        /// Lets the session run until `isDone`, for a set number of turns.
        func settle(until isDone: () -> Bool) async throws {
            for _ in 0..<2_000 where !isDone() { await Task.yield() }
            #expect(isDone(), "the session did not get there")
        }
    }
}
