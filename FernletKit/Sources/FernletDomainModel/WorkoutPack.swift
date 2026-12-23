// WorkoutPack.swift
// FernletDomainModel — the workout pack's bundled copy, read and checked whole (build step 2 of the
// exercises-as-a-pack design; the format is WorkoutPack/README.md).
//
// The app bundles `WorkoutPack/Workouts` as the folder `Workouts`. Its catalog rows, animation rows,
// search aliases, how-to entries and how-to text are what `WorkoutExerciseCatalog`,
// `ExerciseHowToCatalog` and the app's animation catalog serve. Since step 3 the app plays the baked
// motions (`motionData`) and shows the stills (`stillURL`) from the same folder; each motion file is
// checked against the manifest when it is first played, not at load, so the 219 motions (3.4 MB) are not
// hashed before the catalog is needed. Since step 4 a downloaded copy of the same files can be served
// instead (WorkoutPack+Download.swift); that one has every file hashed before any of it is used.

import CryptoKit
import Foundation
import FernletFoundation

/// One how-to entry of the pack (`HowTo-v1.json`): the frozen name, the stem of its text keys and how
/// many cues it has.
public nonisolated struct WorkoutPackHowTo: Codable, Equatable, Sendable {
    /// The frozen catalog name.
    public let name: String
    /// The stem of every text key (`exercise.<keyStem>.cue1`).
    public let keyStem: String
    /// The number of cues, ``ExerciseHowToCatalog/minCues`` to ``ExerciseHowToCatalog/maxCues``.
    public let cues: Int

    /// Every text key the entry reads, in the order the sheet draws them: name, cues, mistake, easier.
    public var textKeys: [String] {
        let cueKeys = (0..<max(0, min(cues, ExerciseHowToCatalog.maxCues))).map { "exercise.\(keyStem).cue\($0 + 1)" }
        return ["exercise.\(keyStem).name"] + cueKeys + ["exercise.\(keyStem).mistake", "exercise.\(keyStem).easier"]
    }
}

/// One animation row of the pack (`Animations-v1.json`): which approved motion and still belong to a
/// catalog exercise.
public nonisolated struct WorkoutPackAnimation: Codable, Equatable, Sendable {
    /// The exercise's frozen name.
    public let name: String
    /// The exercise's `Equipment` token.
    public let equipment: String
    /// The motion's stable ID, `exercise-NNN`.
    public let id: String
    /// The demonstration loop's length in seconds.
    public let duration: Double
    /// A held pose.
    public let hold: Bool
    /// The loop progress the still shows.
    public let stillProgress: Double
}

/// A whole, checked workout pack: everything the catalogs serve from it. Built only by
/// ``WorkoutPack/load(from:localizations:)``, which refuses a pack with any fault, so a value of this
/// type is never part of one.
public nonisolated struct WorkoutPackContents: Sendable {
    /// The pack's `packVersion`.
    public let packVersion: Int
    /// The catalog's frozen names, in catalog order (the manifest's `names`).
    public let names: [String]
    /// One catalog row per name, in the same order.
    public let exercises: [ExerciseTarget]
    /// The catalog rows' file, kept for readers of fields `ExerciseTarget` does not hold (area loads).
    public let exercisesData: Data
    /// One animation row per name, in the same order.
    public let animations: [WorkoutPackAnimation]
    /// Other names people type, keyed by frozen name. Matching inputs, never display text.
    public let aliases: [String: [String]]
    /// The English names a screen drew before today's, keyed by stored name: exact names of the exercise, not
    /// search words. Empty when the pack has no `FormerNames-v1.json`.
    public let formerNames: [String: [String]]
    /// The how-to entries, in the pack's order.
    public let howTo: [WorkoutPackHowTo]
    /// The language the text was read in (one of the manifest's `languages`).
    public let language: String
    /// That language's text, key → text.
    public let text: [String: String]
    /// The English text, which holds every key.
    public let english: [String: String]
    /// Reads the pack's files against its manifest (motions and stills, on demand).
    let reader: WorkoutPackReader

    /// The text for `key` in ``language``, else English (as a string catalog falls back), else "".
    public func text(_ key: String) -> String {
        text[key] ?? english[key] ?? ""
    }

    /// The baked motion of `motionID` (`Motions-v1/<id>.json`, WorkoutPack/README.md "Motions"),
    /// checked against the manifest's size and SHA-256. Throws for an ID no animation row names, so a
    /// caller's string never becomes a path of its own.
    public func motionData(_ motionID: String) throws -> Data {
        guard animations.contains(where: { $0.id == motionID }) else {
            throw WorkoutPackError.names("motion \(motionID)")
        }
        return try reader.data("\(WorkoutPack.motionsFolder)/\(motionID).json")
    }

    /// The still of `motionID` drawn by `figure` (`female` or `male`): its file URL in the pack, or nil
    /// when the manifest does not list it or the file is missing. Not hashed here: list rows hand the URL
    /// straight to an image loader. A downloaded pack's stills were hashed before the pack was taken.
    public func stillURL(_ motionID: String, figure: String) -> URL? {
        let path = "\(WorkoutPack.stillsFolder)/\(figure)/\(motionID).png"
        guard reader.manifest.stills.contains(where: { $0.path == path }) else { return nil }
        let url = reader.folder.appendingPathComponent(path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

/// Why a pack was refused. One fault refuses the whole pack.
public nonisolated enum WorkoutPackError: Error, Equatable, Sendable {
    /// A file the manifest lists, or the manifest itself, is missing or unreadable.
    case unreadable(String)
    /// A file's size or SHA-256 is not what the manifest says.
    case changed(String)
    /// The manifest's schema is not one this build reads.
    case schema(Int)
    /// A file holds rows that disagree with the manifest's names, a repeated name, or too many rows.
    case names(String)
    /// A row carries a token this build does not know.
    case token(String)
    /// A how-to entry is malformed, or English lacks one of its keys.
    case howTo(String)
    /// An alias is keyed by a name the pack does not hold.
    case alias(String)
    /// A downloaded pack's version is not above the bundled copy's.
    case notNewer(Int)
    /// A downloaded pack lacks a name the bundled copy holds (names are frozen).
    case nameGone(String)
    /// A drawn or former name is another exercise's name, or a former name is malformed.
    case drawnName(String)
    /// An animation id repeats, or a downloaded pack pairs a name or an id differently from the bundled copy.
    case idChanged(String)

    /// A short line for the audit log.
    public var reason: String {
        switch self {
        case .unreadable(let detail): "unreadable \(detail)"
        case .changed(let detail): "changed \(detail)"
        case .schema(let schema): "schema \(schema)"
        case .names(let detail): "names \(detail)"
        case .token(let detail): "token \(detail)"
        case .howTo(let detail): "howTo \(detail)"
        case .alias(let detail): "alias \(detail)"
        case .notNewer(let version): "version \(version) is not newer"
        case .nameGone(let name): "nameGone \(name)"
        case .drawnName(let detail): "drawnName \(detail)"
        case .idChanged(let detail): "idChanged \(detail)"
        }
    }
}

/// The workout pack: where the bundled copy lives, and the one loader that reads a pack whole or not
/// at all.
///
/// ``served`` is the copy the catalogs read: a valid, newer downloaded pack, else ``bundled``.
/// ``bundled`` is read once per process. A build without the `Workouts` folder (the extensions, a
/// bare test bundle) has no pack, silently, as it had no `WorkoutExercises.json` before. A folder that
/// is present but faulty leaves ONE audit line, `workout.pack.load.failed`, and no pack: never a mix
/// of good and bad files.
public nonisolated enum WorkoutPack {
    /// The schema this build reads; every file name carries it.
    public static let schema = 1
    /// The bundled copy's folder in the app bundle.
    public static let folderName = "Workouts"
    /// The most exercises a pack may hold (bounded growth; the catalog holds 219).
    public static let maxExercises = 2_000
    /// The most files a manifest may list.
    static let maxFiles = 4_000
    /// The most aliases, or former names, one exercise may carry.
    static let maxAliasesPerExercise = 32

    static let manifestFile = "Manifest-v1.json"
    static let exercisesFile = "Exercises-v1.json"
    static let animationsFile = "Animations-v1.json"
    static let aliasesFile = "Aliases-v1.json"
    /// Optional: a pack in which no drawn name ever changed has none.
    static let formerNamesFile = "FormerNames-v1.json"
    static let howToFile = "HowTo-v1.json"
    static let textFolder = "Text-v1"
    /// The baked motions' folder.
    static let motionsFolder = "Motions-v1"
    /// The stills' folder, one subfolder per figure.
    static let stillsFolder = "Stills-v1"
    /// The figures each still is drawn by, and their folders' names.
    static let figures = ["female", "male"]

    /// The app's bundled copy, checked whole; nil when the build carries none or it is faulty.
    public static let bundled: WorkoutPackContents? = loadBundled()

    /// The bundled copy's folder, or nil when the build carries none.
    public static var bundledFolder: URL? {
        Bundle.main.url(forResource: folderName, withExtension: nil)
    }

    /// The localizations the how-to text resolves in, best first: the ones this module's own string
    /// catalog resolves in, so the pack's text is chosen exactly as `String(localized:bundle: .module)`
    /// chose the text before it.
    public static var textLocalizations: [String] {
        Bundle.module.preferredLocalizations
    }

    private static func loadBundled() -> WorkoutPackContents? {
        guard let folder = bundledFolder else { return nil }
        do {
            return try load(from: folder, localizations: textLocalizations)
        } catch let error as WorkoutPackError {
            FernletAuditLog.log("workout.pack.load.failed", context: ["reason": error.reason])
            return nil
        } catch {
            FernletAuditLog.log("workout.pack.load.failed", context: ["reason": error.localizedDescription])
            return nil
        }
    }

    /// Reads and checks the pack in `folder`, its text in the first of `localizations` the pack carries
    /// (else English). Throws on the first fault.
    public static func load(from folder: URL, localizations: [String]) throws -> WorkoutPackContents {
        let manifest = try WorkoutPackManifest.read(folder.appendingPathComponent(manifestFile))
        guard manifest.schema == schema else { throw WorkoutPackError.schema(manifest.schema) }
        try WorkoutPackCheck.names(manifest.names, count: manifest.exerciseCount)
        let language = localizations.first { manifest.languages.contains($0) } ?? "en"
        let read = WorkoutPackReader(folder: folder, manifest: manifest)
        let exercisesData = try read.data(exercisesFile)
        let exercises = try WorkoutPackCheck.exercises(exercisesData, names: manifest.names)
        let animations = try read.decode([WorkoutPackAnimation].self, animationsFile)
        guard animations.map(\.name) == manifest.names else { throw WorkoutPackError.names(animationsFile) }
        let aliases = try read.decode([String: [String]].self, aliasesFile)
        try WorkoutPackCheck.aliases(aliases, names: manifest.names)
        let howTo = try read.decode([WorkoutPackHowTo].self, howToFile)
        let english = try read.decode([String: String].self, "\(textFolder)/en.json")
        try WorkoutPackCheck.howTo(howTo, names: manifest.names, english: english)
        let hasFormerNames = manifest.files.contains { $0.path == formerNamesFile }
        let formerNames = hasFormerNames ? try read.decode([String: [String]].self, formerNamesFile) : [:]
        try WorkoutPackCheck.drawnNames(howTo, english: english, formerNames: formerNames, names: manifest.names)
        let text = language == "en" ? english : try read.decode([String: String].self, "\(textFolder)/\(language).json")
        return WorkoutPackContents(
            packVersion: manifest.packVersion, names: manifest.names, exercises: exercises,
            exercisesData: exercisesData, animations: animations, aliases: aliases, formerNames: formerNames, howTo: howTo,
            language: language, text: text, english: english, reader: read)
    }
}

/// The fields of `Manifest-v1.json` the app reads.
nonisolated struct WorkoutPackManifest: Decodable, Sendable {
    /// One file the manifest vouches for.
    struct File: Decodable, Sendable {
        let path: String
        let bytes: Int
        let sha256: String
    }

    let schema: Int
    let packVersion: Int
    let exerciseCount: Int
    let languages: [String]
    let names: [String]
    let files: [File]
    /// The stills, listed apart from `files` (they are PNGs, not pack text).
    let stills: [File]

    /// Reads and decodes the manifest at `url`.
    static func read(_ url: URL) throws -> WorkoutPackManifest {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw WorkoutPackError.unreadable(WorkoutPack.manifestFile)
        }
        do {
            let manifest = try JSONDecoder().decode(WorkoutPackManifest.self, from: data)
            guard manifest.files.count <= WorkoutPack.maxFiles, manifest.stills.count <= WorkoutPack.maxFiles else {
                throw WorkoutPackError.names("files")
            }
            return manifest
        } catch let error as WorkoutPackError {
            throw error
        } catch {
            throw WorkoutPackError.unreadable(WorkoutPack.manifestFile)
        }
    }
}

/// Reads one pack file, refusing it unless the manifest lists it with this size and SHA-256.
nonisolated struct WorkoutPackReader: Sendable {
    let folder: URL
    let manifest: WorkoutPackManifest

    /// The file at `path` (relative to the pack folder), checked against the manifest.
    func data(_ path: String) throws -> Data {
        guard let listed = manifest.files.first(where: { $0.path == path }) else {
            throw WorkoutPackError.unreadable(path)
        }
        return try data(listed)
    }

    /// The bytes of `listed`, which must have its size and SHA-256.
    private func data(_ listed: WorkoutPackManifest.File) throws -> Data {
        let path = listed.path
        let data: Data
        do {
            data = try Data(contentsOf: folder.appendingPathComponent(path))
        } catch {
            throw WorkoutPackError.unreadable(path)
        }
        guard data.count == listed.bytes, Self.hex(SHA256.hash(data: data)) == listed.sha256 else { throw WorkoutPackError.changed(path) }
        return data
    }

    /// Hashes every file and still the manifest lists, one at a time, and throws on the first that is
    /// missing or changed.
    func checkEveryFile() throws {
        for file in manifest.files + manifest.stills { _ = try data(file) }
    }

    /// `digest` in lowercase hex. By table, not `String(format:)`, which took longer than the hashing when a
    /// downloaded pack's 660 files are checked at launch.
    private static func hex(_ digest: SHA256.Digest) -> String {
        let digits = Array("0123456789abcdef".utf8)
        return String(decoding: digest.flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, as: UTF8.self)
    }

    /// The file at `path`, checked, decoded as `type`.
    func decode<Value: Decodable>(_ type: Value.Type, _ path: String) throws -> Value {
        let data = try data(path)
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw WorkoutPackError.unreadable(path)
        }
    }
}
