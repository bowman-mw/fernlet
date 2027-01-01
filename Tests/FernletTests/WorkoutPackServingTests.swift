import Foundation
import Testing
@testable import Fernlet
@testable import FernletDomainModel
@testable import FernletExerciseArt

/// The app serves its exercises from the workout pack's bundled copy (build step 2 of the
/// exercises-as-a-pack design, WorkoutPack/README.md), and serves exactly what it served before.
///
/// The old sources (WorkoutExercises.json, ExerciseAnimationCatalog.json, `searchAliases` and the
/// `ExerciseHowTo+*.swift` bodies) went once this suite proved, at commit "Workout pack step 2: the app
/// reads the bundled pack", that the pack served exactly what they did in every language. It now holds
/// the app to the pack, and the pack's text to the translators' catalog.
struct WorkoutPackServingTests {
    static let repoPack = RepoRoot.url("WorkoutPack/Workouts")

    static func domainBundle() throws -> URL {
        try #require(Bundle.main.url(forResource: "FernletKit_FernletDomainModel", withExtension: "bundle"))
    }

    // MARK: - The bundled copy

    /// The app bundles the pack in the repo, byte for byte (its stills too, since build step 3), and it
    /// loads whole.
    @Test func theBundledCopyIsTheRepoPack() throws {
        let bundled = try #require(WorkoutPack.bundledFolder, "the app bundles no Workouts folder")
        let manifest = try WorkoutPackManifest.read(Self.repoPack.appendingPathComponent("Manifest-v1.json"))
        #expect(manifest.stills.count == 2 * WorkoutPackPins.exerciseCount, "two stills per exercise")
        let paths = ["Manifest-v1.json"] + manifest.files.map(\.path) + manifest.stills.map(\.path)
        for path in paths {
            let repo = try Data(contentsOf: Self.repoPack.appendingPathComponent(path))
            #expect(try Data(contentsOf: bundled.appendingPathComponent(path)) == repo, "\(path) differs from the repo's")
        }
        let pack = try #require(WorkoutPack.bundled, "the bundled pack was refused")
        #expect(pack.names == manifest.names)
    }

    // MARK: - What the app serves is the pack

    @Test func theCatalogRowsAreThePacks() throws {
        let pack = try JSONDecoder().decode([ExerciseTarget].self,
                                            from: Data(contentsOf: Self.repoPack.appendingPathComponent("Exercises-v1.json")))
        #expect(WorkoutExerciseCatalog.baseExercises == pack)
        #expect(pack.count == WorkoutPackPins.exerciseCount)
    }

    @Test func theAnimationRowsAreThePacks() throws {
        let rows = try ExerciseAnimationCatalog.decodeRows(
            Data(contentsOf: Self.repoPack.appendingPathComponent("Animations-v1.json")))
        #expect(rows.count == WorkoutPackPins.exerciseCount)
        #expect(ExerciseAnimationCatalog.entries == ExerciseAnimationCatalog.keyed(rows))
    }

    @Test func theAliasesAreThePacks() throws {
        let pack = try JSONDecoder().decode([String: [String]].self,
                                            from: Data(contentsOf: Self.repoPack.appendingPathComponent("Aliases-v1.json")))
        #expect(!pack.isEmpty)
        #expect(WorkoutExerciseCatalog.searchAliases == pack)
    }

    @Test func theAreaLoadsAreThePacks() throws {
        let pack = try WorkoutExerciseCatalog.areaLoadTable(
            from: Data(contentsOf: Self.repoPack.appendingPathComponent("Exercises-v1.json")))
        #expect(pack.count == WorkoutPackPins.exerciseCount)
        #expect(WorkoutExerciseCatalog.bundledAreaLoads == pack)
    }

    /// In this process's language (English), the served entries are the pack's English entries.
    @Test func theHowToEntriesAreThePacks() throws {
        #expect(WorkoutPack.bundled?.language == "en")
        let english = try WorkoutPack.load(from: Self.repoPack, localizations: ["en"])
        #expect(ExerciseHowToCatalog.allEntries == ExerciseHowToCatalog.entries(from: english))
        #expect(ExerciseHowToCatalog.allEntries.count == WorkoutPackPins.exerciseCount)
    }

    /// In every language, each how-to string served is the translators' string catalog's text for that
    /// language, else its English (as the module's string catalog fell back before the pack).
    @Test func everyLanguageServesTheCatalogsText() throws {
        let catalog = try JSONSerialization.jsonObject(
            with: Data(contentsOf: RepoRoot.url("WorkoutPack/ExerciseText.xcstrings"))) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: [String: Any]])
        func value(_ key: String, _ language: String) -> String? {
            let unit = ((strings[key]?["localizations"] as? [String: Any])?[language] as? [String: Any])?["stringUnit"]
            return (unit as? [String: Any])?["value"] as? String
        }
        let languages = try WorkoutPackManifest.read(Self.repoPack.appendingPathComponent("Manifest-v1.json")).languages
        #expect(languages.count == 10)
        for language in languages {
            let pack = try WorkoutPack.load(from: Self.repoPack, localizations: [language])
            #expect(pack.language == language)
            let served = ExerciseHowToCatalog.entries(from: pack)
            #expect(served.count == WorkoutPackPins.exerciseCount)
            for entry in served {
                let stem = "exercise.\(entry.keyStem)"
                func expected(_ part: String) -> String? { value("\(stem).\(part)", language) ?? value("\(stem).\(part)", "en") }
                #expect(entry.displayName == expected("name"), "\(language) \(entry.name)")
                #expect(entry.cues == entry.cues.indices.compactMap { expected("cue\($0 + 1)") }, "\(language) \(entry.name)")
                #expect(entry.mistake == expected("mistake") && entry.easier == expected("easier"), "\(language) \(entry.name)")
            }
        }
    }

    /// Every language the module's strings resolve in has pack text, so no device language falls to
    /// English that did not before.
    @Test func everyModuleLanguageHasPackText() throws {
        let module = try #require(Bundle(url: try Self.domainBundle()))
        let languages = try WorkoutPackManifest.read(Self.repoPack.appendingPathComponent("Manifest-v1.json")).languages
        for localization in module.localizations where localization != "Base" {
            #expect(languages.contains(localization), "\(localization) has no Text-v1 file")
        }
        #expect(WorkoutPack.textLocalizations == module.preferredLocalizations)
    }

    // MARK: - All or nothing

    /// A pack with one fault is refused whole, with the reason.
    @Test(arguments: [
        ("Aliases-v1.json", "{\"Not an exercise\": [\"x\"]}", WorkoutPackError.changed("Aliases-v1.json")),
    ])
    func aChangedFileRefusesThePack(path: String, contents: String, expected: WorkoutPackError) throws {
        let copy = try Self.copyOfRepoPack()
        defer { try? FileManager.default.removeItem(at: copy) }
        try Data(contents.utf8).write(to: copy.appendingPathComponent(path))
        #expect(throws: expected) { try WorkoutPack.load(from: copy, localizations: ["en"]) }
    }

    @Test func aMissingFileRefusesThePack() throws {
        let copy = try Self.copyOfRepoPack()
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.removeItem(at: copy.appendingPathComponent("Text-v1/en.json"))
        #expect(throws: WorkoutPackError.unreadable("Text-v1/en.json")) {
            try WorkoutPack.load(from: copy, localizations: ["en"])
        }
    }

    /// The checks themselves, past the manifest's hashes (which a pack built by `convert` always passes).
    @Test func theChecksRefuseBadRows() throws {
        let names = ["Bench press", "Squat"]
        #expect(throws: WorkoutPackError.names("repeated")) { try WorkoutPackCheck.names(["Squat", " squat"], count: 2) }
        #expect(throws: WorkoutPackError.alias("Deadlift")) { try WorkoutPackCheck.aliases(["Deadlift": ["dl"]], names: names) }
        #expect(throws: WorkoutPackError.alias("Squat")) { try WorkoutPackCheck.aliases(["Squat": []], names: names) }
        let rows = #"[{"name":"Bench press","equipment":"barbell"},{"name":"Squat","equipment":"hoverboard"}]"#
        #expect(throws: WorkoutPackError.token("Squat: hoverboard")) {
            try WorkoutPackCheck.exercises(Data(rows.utf8), names: names)
        }
        let entry = WorkoutPackHowTo(name: "Squat", keyStem: "squat", cues: 3)
        let english = Dictionary(uniqueKeysWithValues: entry.textKeys.map { ($0, "text") })
        try WorkoutPackCheck.howTo([entry], names: names, english: english)
        #expect(throws: WorkoutPackError.howTo("no English for exercise.squat.cue2")) {
            try WorkoutPackCheck.howTo([entry], names: names, english: english.filter { $0.key != "exercise.squat.cue2" })
        }
        #expect(throws: WorkoutPackError.howTo("Squat")) {
            try WorkoutPackCheck.howTo([WorkoutPackHowTo(name: "Squat", keyStem: "squat", cues: 6)], names: names, english: english)
        }
    }

    static func copyOfRepoPack() throws -> URL {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("workout-pack-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: repoPack, to: copy)
        return copy
    }
}

/// The one place the catalog's size is pinned: the pack manifest's `exerciseCount` (WorkoutPack/README.md).
enum WorkoutPackPins {
    /// The exercises the repo's pack holds; -1 when its manifest cannot be read, which fails every pin.
    static let exerciseCount: Int = {
        let url = RepoRoot.url("WorkoutPack/Workouts/Manifest-v1.json")
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return -1 }
        return manifest["exerciseCount"] as? Int ?? -1
    }()
}
