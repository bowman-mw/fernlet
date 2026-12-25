import Foundation
import Testing

/// Source walls for the home gym (household step 3d). What the household lends a place is read and never saved: no type says so,
/// so the source is read.
///
/// **When this fails:** a screen, a plan or an export that says what a place HAS reads `trainingSettings`; everything that writes a
/// place, or needs only its name, id or pin, uses `settings`. If a new reader needs only the name, add it to ``readsNameOnly``.
@Suite struct HouseholdGymWallTests {
    /// The app's code by file name, its comments left out.
    private static func appCode() -> [String: [String]] {
        HouseholdUnitRepoRoot.swiftSources(under: "App/Fernlet").reduce(into: [:]) { out, source in
            let lines = source.value.split(separator: "\n").map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            out[URL(fileURLWithPath: source.key).lastPathComponent] = lines
        }
    }

    /// Writing looks like this: settings, or a writer of places, given what training reads.
    private static let writes = [
        #"(^|[^A-Za-z])settings(\.\w+)* = .*trainingSettings"#,
        #"(set|upsert|apply|save|encode)\w*\(.*trainingSettings"#,
        #"trainingSettings(\.\w+)* = "#, #"\$\w*\.?trainingSettings"#
    ]

    private static func offenders(_ code: [String: [String]]) -> [String] {
        code.flatMap { file, lines in
            lines.filter { line in writes.contains { line.range(of: $0, options: .regularExpression) != nil } }.map { "\(file): \($0)" }
        }.sorted()
    }

    @Test func whatTrainingReadsIsNeverSaved() {
        let code = Self.appCode()
        #expect(code.count > 300 && code.values.filter { $0.contains { $0.contains("trainingSettings") } }.count >= 10)
        #expect(Self.offenders(code).isEmpty)
    }

    /// Where a place's own list is read on purpose: its name, id or pin alone, its editor, and what writes it.
    private static let readsNameOnly: [String: String] = [
        "FernletStore+WorldPins.swift": "ids and pins", "FernletStore+WorldHomeCard.swift": "adds the hotel room",
        "FernletStore+WorldTravelDay.swift": "the name on the plan", "FernletStore+DemoSeed.swift": "seeds",
        "FernletStore+GuidedPlanLifetime.swift": "the name in the line", "FernletStore+WorldPlaces.swift": "ids",
        "FernletStore+WorldQuickStart.swift": "ids", "FernletStore.swift": "the rest day's place, and the writers",
        "FernletStore+HouseholdGym.swift": "lays the list over it", "WorkoutLocationSetupView.swift": "the editor of the own list",
        "WorldMapMarkers.swift": "pins", "WorldMapHome.swift": "pins", "WorldCustomizePlaceSheet.swift": "renames", "WorldGymLink.swift": "names and pins",
        "HouseholdGymTestScenes.swift": "DEBUG scenes", "CoachLinkTestScenes.swift": "DEBUG scenes"
    ]

    @Test func whoeverSaysWhatAPlaceHasReadsWhatTrainingReads() {
        let pattern = #"(^|[^A-Za-z])settings\.(activeWorkoutLocation\b|workoutLocations\b)"#
        for (file, lines) in Self.appCode() where Self.readsNameOnly[file] == nil {
            let own = lines.filter { $0.range(of: pattern, options: .regularExpression) != nil }
            #expect(own.isEmpty, "\(file) reads a place's own equipment: \(own)")
        }
        // And nobody of those reads the equipment of the own list in passing.
        for (file, lines) in Self.appCode() {
            let own = lines.filter { $0.range(of: #"(^|[^A-Za-z])settings\.activeWorkoutLocation\.(ownedEquipment|weights|capabilities)"#, options: .regularExpression) != nil }
            #expect(own.isEmpty, "\(file): \(own)")
        }
    }

    /// Rows are written in one file of the core, the desk is reached from the runtime and the store, and the mark from the store.
    @Test func theListAndTheMarkEachHaveOneDoor() {
        let core = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
            .filter { $0.value.contains("putJoint(.gymItem") || $0.value.contains("removeJoint(.gymItem") }
        #expect(core.keys.map { URL(fileURLWithPath: $0).lastPathComponent } == ["HouseholdGymRows.swift"])
        let code = Self.appCode()
        func files(_ word: String) -> Set<String> { Set(code.filter { $0.value.contains { $0.contains(word) } }.keys) }
        #expect(files("HouseholdGymDesk") == ["HouseholdRuntime.swift", "FernletStore+HouseholdGym.swift"])
        #expect(files("gymKeeping").isSubset(of: ["HouseholdState.swift", "FernletStore+HouseholdGym.swift", "FernletStore+HouseholdActions.swift"]))
        // The one time a place's own equipment is written.
        let store = code["FernletStore+HouseholdGym.swift"] ?? []
        #expect(store.filter { $0.contains("diary.") }.map { $0.trimmingCharacters(in: .whitespaces) }
            == ["diary.upsertWorkoutLocation(record.list.applied(to: place, unit: householdGymUnit))"])
        #expect(store.filter { $0.range(of: #"(upsert|set|delete)\w*WorkoutLocation\w*\("#, options: .regularExpression) != nil }.count == 1)
    }

    /// The mark is in no log: what is written down says what went wrong and nothing else.
    @Test func noLogNamesThePlaceOrTheList() {
        let code = Self.appCode()
        for file in ["FernletStore+HouseholdGym.swift", "HouseholdGymFiles.swift", "HouseholdGymPlanUse.swift"] {
            for line in code[file] ?? [] where line.contains("FernletAuditLog") {
                #expect(!line.contains("place.id") && !line.contains("record") && !line.contains("list"), "\(line)")
            }
        }
    }

    @Test func theScannerFindsAPlantedWrite() {
        let planted = ["A.swift": ["        settings = trainingSettings", "        settings.workoutLocations = store.trainingSettings.workoutLocations",
                                   "        setWorkoutLocations(trainingSettings.workoutLocations, activeID: nil)"],
                       "B.swift": ["        let places = trainingSettings, location = places.activeWorkoutLocation"]]
        #expect(Self.offenders(planted).count == 3)
    }
}
