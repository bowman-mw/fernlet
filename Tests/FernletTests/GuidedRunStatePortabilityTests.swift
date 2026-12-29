import Foundation
import Testing
@testable import Fernlet

/// The guided run's state stays usable by the Apple Watch app (watch plan step 2, 2026-12-19): the files
/// the watch will compile import nothing watchOS lacks, and no transition reads the clock itself, so the
/// phone and the watch given the same tap at the same instant reach the same run.
///
/// A source scan, because the app target builds for iOS alone: an `import ActivityKit` added back to one of
/// these files compiles here and fails only in the watch target.
@MainActor
struct GuidedRunStatePortabilityTests {
    /// The files the watch target will share, by path.
    static let sharedFiles = [
        "App/FernletWidgets/GuidedWorkoutRunState.swift",
        "App/FernletWidgets/GuidedWorkoutRunState+Easing.swift",
        "App/FernletWidgets/GuidedWorkoutRunState+Supersets.swift",
        "App/FernletWidgets/GuidedRunAuthority.swift",
        "App/FernletWidgets/WorkoutRunReadouts.swift",
        "App/FernletWidgets/AppGroupRunStateStore.swift",
        "App/FernletWidgets/GuidedWorkoutRunStateStore.swift"
    ]

    /// What those files may import: both exist on watchOS.
    private static let portableImports: Set<String> = ["Foundation", "os"]

    @Test func theSharedRunFilesImportOnlyWhatTheWatchHas() throws {
        for path in Self.sharedFiles {
            let imports = try RepoRoot.source(path).split(separator: "\n")
                .filter { $0.hasPrefix("import ") }
                .map { String($0.dropFirst("import ".count)) }
            #expect(!imports.isEmpty, "\(path) imports nothing — the scan broke, not the file")
            #expect(Set(imports).isSubset(of: Self.portableImports), "\(path) imports \(imports)")
        }
    }

    @Test func noTransitionReadsTheClockItself() throws {
        let run = try RepoRoot.source("App/FernletWidgets/GuidedWorkoutRunState.swift")
        let authority = try RepoRoot.source("App/FernletWidgets/GuidedRunAuthority.swift")
        let supersets = try RepoRoot.source("App/FernletWidgets/GuidedWorkoutRunState+Supersets.swift")
        let code = (run + authority + supersets).split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.hasPrefix("//") }
        let reads = code.filter { $0.contains("Date()") || $0.contains("Date.now") || $0.contains(".now)") }
        // The memberwise `updatedAt` default is a stamp on a new value, not a transition.
        #expect(reads == ["updatedAt: Date = Date()"], "a transition takes its `now:` from the caller: \(reads)")
    }

    /// The same taps at the same instants give the same run, byte for byte.
    @Test func theSameTapsAtTheSameInstantsGiveTheSameRun() throws {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let session = UUID(), steps = [UUID(), UUID()]
        func walked() throws -> Data {
            var run = GuidedWorkoutRunState(
                sessionID: session, committedDayKey: "2027-01-15", intensityRaw: "moderate", title: "Legs",
                suggestionExercisesText: "", suggestionNotes: "", sessionKindRaw: "lower",
                exercises: zip(steps, ["Squat", "Row"]).map {
                    GuidedWorkoutRunState.Exercise(id: $0, name: $1, sets: 2, reps: "8", roleRaw: "main", fromCatalog: true, restSeconds: 90)
                }, updatedAt: start)
            run.markSetDone(now: start.addingTimeInterval(40))
            _ = run.adjustRest(by: 15, now: start.addingTimeInterval(50))
            run.skipRest(now: start.addingTimeInterval(120))
            run.markSetDone(now: start.addingTimeInterval(160))
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return try encoder.encode(run)
        }
        #expect(try walked() == walked())
    }

    /// The Live Activity payload keeps its keys now that its zone and load are types of their own: a card
    /// already on a Lock Screen when the app updates must still decode.
    @Test func theLiveActivityPayloadKeepsItsKeys() throws {
        let zone = WorkoutActivityAttributes.ContentState.Zone(target: 2, bpm: 118, low: 110, high: 125)
        let load = WorkoutActivityAttributes.ContentState.Load(
            weight: 20, suggested: 20, rangeLow: 15, rangeHigh: 25, unitRaw: "lb",
            lastSets: 3, lastReps: "8", lastWeight: 20, lastUnitRaw: "lb", perHand: true)
        let state = WorkoutActivityAttributes.ContentState(
            exerciseName: "Row", setNumber: 1, totalSets: 3, reps: "8", phase: .working,
            exerciseIndex: 0, totalExercises: 1, load: load, zone: zone)
        let object = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(state)) as? [String: Any])
        #expect(Set(try #require(object["zone"] as? [String: Any]).keys) == ["target", "bpm", "low", "high"])
        #expect(Set(try #require(object["load"] as? [String: Any]).keys)
            == ["weight", "suggested", "rangeLow", "rangeHigh", "unitRaw", "lastSets", "lastReps", "lastWeight", "lastUnitRaw", "perHand"])
    }
}
