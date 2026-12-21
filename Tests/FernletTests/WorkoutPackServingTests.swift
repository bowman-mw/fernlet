import Foundation
import Testing
@testable import Fernlet
@testable import FernletDomainModel

/// The app serves its exercises from the workout pack's bundled copy (build step 2 of the
/// exercises-as-a-pack design, WorkoutPack/README.md), and serves exactly what it served before.
///
/// Before the old sources go, these tests prove the pack serves what they served: the catalog rows, the
/// animation rows, the aliases, and every how-to string in every language the module's string catalog
/// compiled.
struct WorkoutPackServingTests {
    static let repoPack = RepoRoot.url("WorkoutPack/Workouts")

    static func domainBundle() throws -> URL {
        try #require(Bundle.main.url(forResource: "FernletKit_FernletDomainModel", withExtension: "bundle"))
    }

    // MARK: - The bundled copy

    /// The app bundles the pack in the repo, byte for byte, and it loads whole.
    @Test func theBundledCopyIsTheRepoPack() throws {
        let bundled = try #require(WorkoutPack.bundledFolder, "the app bundles no Workouts folder")
        let manifest = try WorkoutPackManifest.read(Self.repoPack.appendingPathComponent("Manifest-v1.json"))
        let paths = ["Manifest-v1.json"] + manifest.files.map(\.path)
        for path in paths {
            let repo = try Data(contentsOf: Self.repoPack.appendingPathComponent(path))
            #expect(try Data(contentsOf: bundled.appendingPathComponent(path)) == repo, "\(path) differs from the repo's")
        }
        let pack = try #require(WorkoutPack.bundled, "the bundled pack was refused")
        #expect(pack.names == manifest.names)
    }

    // MARK: - Identical data

    @Test func theCatalogRowsAreTheOldOnes() throws {
        let old = try JSONDecoder().decode([ExerciseTarget].self,
                                           from: Data(contentsOf: RepoRoot.url("App/Fernlet/WorkoutExercises.json")))
        #expect(WorkoutExerciseCatalog.baseExercises == old)
        #expect(WorkoutExerciseCatalog.baseExercises.count == WorkoutPack.bundled?.names.count)
    }

    @Test func theAnimationRowsAreTheOldOnes() throws {
        let old = try ExerciseAnimationCatalog.decodeRows(
            Data(contentsOf: RepoRoot.url("App/Fernlet/ExerciseAnimationCatalog.json")))
        #expect(ExerciseAnimationCatalog.entries == ExerciseAnimationCatalog.keyed(old))
        #expect(WorkoutPack.bundled?.animations.map(ExerciseAnimationCatalogRow.init) == old)
    }

    @Test func theAliasesAreTheOldOnes() {
        #expect(!WorkoutExerciseCatalog.searchAliases.isEmpty)
        #expect(WorkoutExerciseCatalog.searchAliases == WorkoutExerciseCatalog.compiledSearchAliases)
    }

    @Test func theAreaLoadsAreTheOldOnes() throws {
        let old = try WorkoutExerciseCatalog.areaLoadTable(
            from: Data(contentsOf: RepoRoot.url("App/Fernlet/WorkoutExercises.json")))
        #expect(!old.isEmpty)
        #expect(WorkoutExerciseCatalog.bundledAreaLoads == old)
    }

    /// In this process's language (English), the served entries are the compiled ones, string for string.
    /// Only their order differs (the pack lists them in catalog order, the compiled aggregate family by
    /// family), and nothing reads it: the catalog serves entries by name.
    @Test func theHowToEntriesAreTheOldOnes() {
        #expect(WorkoutPack.bundled?.language == "en")
        let served = Dictionary(uniqueKeysWithValues: ExerciseHowToCatalog.allEntries.map { ($0.name, $0) })
        let compiled = Dictionary(uniqueKeysWithValues: ExerciseHowToCatalog.compiledEntries.map { ($0.name, $0) })
        #expect(served == compiled)
        for name in compiled.keys where served[name] != compiled[name] { Issue.record("\(name) differs") }
    }

    /// In every language, the pack serves each how-to string the module's compiled table held, and
    /// English where the table held none (as the string catalog fell back to the code's English).
    @Test func everyLanguageServesTheCompiledText() throws {
        let domain = try Self.domainBundle()
        let compiledEnglish = Dictionary(uniqueKeysWithValues: ExerciseHowToCatalog.compiledEntries.map { ($0.name, $0) })
        let languages = try WorkoutPackManifest.read(Self.repoPack.appendingPathComponent("Manifest-v1.json")).languages
        #expect(languages.count == 6)
        for language in languages {
            let pack = try WorkoutPack.load(from: Self.repoPack, localizations: [language])
            #expect(pack.language == language)
            let served = ExerciseHowToCatalog.entries(from: pack)
            #expect(served.count == compiledEnglish.count)
            let table = try #require(Bundle(url: domain.appendingPathComponent("\(language).lproj")))
            for entry in served {
                let english = try #require(compiledEnglish[entry.name])
                func compiled(_ key: String, _ fallback: String) -> String {
                    let text = table.localizedString(forKey: "exercise.\(entry.keyStem).\(key)", value: "\u{1}", table: nil)
                    return text == "\u{1}" ? fallback : text
                }
                #expect(entry.displayName == compiled("name", english.displayName), "\(language) \(entry.name)")
                #expect(entry.cues == english.cues.indices.map { compiled("cue\($0 + 1)", english.cues[$0]) },
                        "\(language) \(entry.name)")
                #expect(entry.mistake == compiled("mistake", english.mistake), "\(language) \(entry.name)")
                #expect(entry.easier == compiled("easier", english.easier), "\(language) \(entry.name)")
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
