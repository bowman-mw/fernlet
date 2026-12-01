// ReviewDemoStartOrderTests.swift
// FernletTests
//
// State-map risk `review-demo#1` (2026-12-01): the demo code compiles only into the `Demo` build
// configuration (`FERNLET_DEMO`), which the unit-test host never builds, so its start ORDER is pinned
// here by reading the source: the demo is marked running before the passcode and before a single
// sample row, so a process killed while seeding reopens with iCloud and Apple Health held off and
// Leave in Settings, never as a half demo that looks like a real install.

import Foundation
import Testing

/// Pins the demo start order in source, since the demo is not compiled into the test host.
struct ReviewDemoStartOrderTests {
    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The running mark comes first in the start, ahead of the passcode, the onboarding commit and
    /// the seeding; a failed passcode undoes it.
    @Test func theDemoIsMarkedRunningBeforeAnythingIsPlanted() throws {
        let coordinator = try Self.source("App/Fernlet/OnboardingCoordinator.swift")
        let start = try #require(coordinator.range(of: "func startReviewDemo(lockService: FernletLockService) async -> Bool {"))
        let body = String(coordinator[start.upperBound...])
        let mark = try #require(body.range(of: "ReviewDemo.markActiveBeforeSeeding()"), "the start no longer marks the demo first")
        for later in ["ReviewDemo.configureLock(lockService)", "store.completeOnboarding(", "ReviewDemo.seed("] {
            let step = try #require(body.range(of: later), "\(later) is gone from the demo start")
            #expect(mark.lowerBound < step.lowerBound, "the demo must be marked running before \(later)")
        }
        #expect(body.contains("ReviewDemo.abandonStart(lockService: lockService)"),
                "a demo whose passcode could not be set up must drop its running mark")
    }

    /// The mark is no longer written at the END of the seeding (that was the half-demo window), and
    /// Welcome undoes a start a killed process left behind.
    @Test func theSeedNoLongerMarksAndWelcomeClearsALeftoverStart() throws {
        let demo = try Self.source("App/Fernlet/ReviewDemo/ReviewDemo.swift")
        let seed = try #require(demo.range(of: "static func seed(store: FernletStore"))
        let seedBody = String(demo[seed.upperBound...].prefix(400))
        #expect(!seedBody.contains("forKey: isActiveKey"), "the seed must not be where the demo is marked running")
        let views = try Self.source("App/Fernlet/ReviewDemo/ReviewDemoViews.swift")
        #expect(views.contains("ReviewDemo.abandonStart(lockService: lockService)"),
                "Welcome must undo a demo start a killed process left behind")
    }
}
