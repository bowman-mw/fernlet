import CryptoKit
import FernletFoundation
import Foundation
import os
import Testing
@testable import Fernlet
@testable import FernletDomainModel

/// Which copy of the workout pack the app serves (build step 4 of the exercises-as-a-pack design,
/// WorkoutPack/README.md): a valid, newer download, else the bundled copy, whole.
///
/// A stand-in pack holds a changed copy of the repo's pack. A download from Apple is a device check.
/// Serialized because the audit lines are counted, and other suites never write these events.
@Suite(.serialized)
struct DownloadedWorkoutPackTests {
    /// The first `packVersion` above the bundled copy's, which goes up with every published pack.
    private static let newer = (WorkoutPack.bundled?.packVersion ?? 0) + 1

    /// A pack on "the device": a folder a test made, or none.
    private struct StandInPack: DownloadedWorkoutPack {
        var folder: URL?
        func localFolder() -> URL? { folder }
        func requestNewest() async throws {}
    }

    /// A pack whose first `failures` requests fail, as they do offline. Each request waits for `gate`.
    private actor CountingPack: DownloadedWorkoutPack {
        private(set) var requests = 0
        private var failures: Int
        private let gate: AsyncStream<Void>?

        init(failures: Int = 0, gate: AsyncStream<Void>? = nil) {
            self.failures = failures
            self.gate = gate
        }

        nonisolated func localFolder() -> URL? { nil }

        func requestNewest() async throws {
            requests += 1
            if let gate { for await _ in gate { break } }
            guard failures > 0 else { return }
            failures -= 1
            throw CocoaError(.fileNoSuchFile)
        }
    }

    /// One test's scratch folder: the downloaded pack, and where the app keeps its copy.
    private final class Scratch {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("workout-download-\(UUID().uuidString)")
        var downloaded: URL { root.appendingPathComponent("Workouts") }
        var copies: URL { root.appendingPathComponent("Copies") }
        var pack: StandInPack { StandInPack(folder: downloaded) }

        init(version: Int) throws {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try publish(version: version)
        }

        deinit { try? FileManager.default.removeItem(at: root) }

        /// Replaces the downloaded pack, as an update does, with the repo's pack at `version`.
        func publish(version: Int) throws {
            if FileManager.default.fileExists(atPath: downloaded.path) { try FileManager.default.removeItem(at: downloaded) }
            try FileManager.default.copyItem(at: WorkoutPackServingTests.repoPack, to: downloaded)
            try editManifest { $0["packVersion"] = version }
        }

        func editManifest(_ edit: (inout [String: Any]) throws -> Void) throws {
            let url = downloaded.appendingPathComponent("Manifest-v1.json")
            var manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            try edit(&manifest)
            try JSONSerialization.data(withJSONObject: manifest).write(to: url)
        }

        /// Writes `data` at `path` and puts its size and hash in the manifest, as `convert` does.
        func write(_ data: Data, at path: String) throws {
            try data.write(to: downloaded.appendingPathComponent(path))
            let sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            try editManifest { manifest in
                for list in ["files", "stills"] {
                    var files = try #require(manifest[list] as? [[String: Any]])
                    if let index = files.firstIndex(where: { $0["path"] as? String == path }) {
                        files[index]["bytes"] = data.count
                        files[index]["sha256"] = sha256
                    }
                    manifest[list] = files
                }
            }
        }

        /// Adds a file the repo's pack has none of, listed in the manifest.
        func add(_ data: Data, at path: String, list: String = "files") throws {
            try editManifest { manifest in
                let files = try #require(manifest[list] as? [[String: Any]])
                manifest[list] = files + [["path": path, "bytes": 0, "sha256": ""]]
            }
            try write(data, at: path)
        }

        /// Draws exercises by other English names, as an edited pack would: text key's stem → name.
        func draw(_ names: [String: String]) throws {
            let url = downloaded.appendingPathComponent("Text-v1/en.json")
            var text = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: String])
            for (stem, name) in names { text["exercise.\(stem).name"] = name }
            try write(JSONSerialization.data(withJSONObject: text), at: "Text-v1/en.json")
        }

        /// Gives exercises other animation ids: stored name → id.
        func giveIDs(_ ids: [String: String]) throws {
            let url = downloaded.appendingPathComponent("Animations-v1.json")
            var rows = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
            for index in rows.indices {
                if let name = rows[index]["name"] as? String, let id = ids[name] { rows[index]["id"] = id }
            }
            try write(JSONSerialization.data(withJSONObject: rows), at: "Animations-v1.json")
        }

        /// Renames an exercise in every file that names it, hashes and all: a pack only the frozen names refuse.
        func rename(_ name: String, to other: String) throws {
            for path in ["Exercises-v1.json", "Animations-v1.json", "Aliases-v1.json", "HowTo-v1.json"] {
                let text = try String(contentsOf: downloaded.appendingPathComponent(path), encoding: .utf8)
                try write(Data(text.replacingOccurrences(of: "\"\(name)\"", with: "\"\(other)\"").utf8), at: path)
            }
            try editManifest { manifest in
                let names = try #require(manifest["names"] as? [String])
                manifest["names"] = names.map { $0 == name ? other : $0 }
            }
        }
    }

    /// What `newest` serves for `pack`, and the audit lines it left.
    private static func choose(_ pack: some DownloadedWorkoutPack, copies: URL?) throws
        -> (served: WorkoutPackContents, events: [String], reasons: [String]) {
        let bundled = try #require(WorkoutPack.bundled)
        let lines = OSAllocatedUnfairLock<[(String, String?)]>(initialState: [])
        let token = FernletAuditLog.addCaptureHandler { event, context in
            guard event.hasPrefix("workout.pack.") else { return }
            lines.withLock { $0.append((event, context["reason"])) }
        }
        defer { FernletAuditLog.removeCaptureHandler(token) }
        let served = WorkoutPack.newest(downloaded: pack.localFolder(), bundled: bundled, copies: copies, localizations: ["en"])
        let heard = lines.withLock { $0 }
        return (served, heard.map(\.0), heard.compactMap(\.1))
    }

    private static let notUsed = ["workout.pack.download.notUsed"]

    private static func isBundled(_ pack: WorkoutPackContents) -> Bool {
        pack.reader.folder == WorkoutPack.bundledFolder
    }

    // MARK: - The newer pack

    @Test func aValidNewerPackIsServedWhole() throws {
        let scratch = try Scratch(version: Self.newer)
        try scratch.write(Data(#"{"Bench press": ["from the pack"]}"#.utf8), at: "Aliases-v1.json")
        let (served, events, _) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(served.packVersion == Self.newer)
        #expect(served.aliases == ["Bench press": ["from the pack"]])
        #expect(events == ["workout.pack.download.serving"])
        // Everything it reads later comes from the app's own copy, never the system's folder or the bundle.
        #expect(served.reader.folder.path.hasPrefix(scratch.copies.path))
        #expect(try #require(served.stillURL("exercise-001", figure: "female")).path.hasPrefix(scratch.copies.path))
        _ = try served.motionData("exercise-001")
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.copies.path) == ["current"])
    }

    /// The reason the pack exists: an exercise the app has never heard of.
    @Test func aPackMayAddAnExercise() throws {
        let scratch = try Scratch(version: Self.newer)
        for path in ["Exercises-v1.json", "Animations-v1.json"] {
            let data = try Data(contentsOf: scratch.downloaded.appendingPathComponent(path))
            var rows = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
            var added = try #require(rows.first)
            added["name"] = "Moon press"
            if added["id"] != nil { added["id"] = "exercise-900" }
            rows.append(added)
            try scratch.write(JSONSerialization.data(withJSONObject: rows), at: path)
        }
        // An id of its own: an id means one exercise, so a new one cannot borrow the first row's.
        for (path, list) in [("Motions-v1/%@.json", "files"), ("Stills-v1/female/%@.png", "stills"), ("Stills-v1/male/%@.png", "stills")] {
            let source = scratch.downloaded.appendingPathComponent(String(format: path, "exercise-001"))
            try scratch.add(Data(contentsOf: source), at: String(format: path, "exercise-900"), list: list)
        }
        try scratch.editManifest { manifest in
            let names = try #require(manifest["names"] as? [String])
            manifest["names"] = names + ["Moon press"]
            manifest["exerciseCount"] = names.count + 1
        }
        let (served, _, reasons) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(reasons.isEmpty)
        #expect(served.exercises.last?.name == "Moon press")
        #expect(served.exercises.count == WorkoutPackPins.exerciseCount + 1)
    }

    // MARK: - The bundled copy

    @Test func aMissingPackIsTheBundledCopyWithNoAuditLine() throws {
        let scratch = try Scratch(version: Self.newer)
        let (served, events, _) = try Self.choose(StandInPack(folder: nil), copies: scratch.copies)
        #expect(Self.isBundled(served))
        #expect(events.isEmpty)
    }

    @Test(arguments: [newer - 2, newer - 1]) func anOlderOrEqualPackIsNotUsed(version: Int) throws {
        let scratch = try Scratch(version: version)
        let (served, events, reasons) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(Self.isBundled(served))
        #expect(events == Self.notUsed)
        #expect(reasons == ["version \(version) is not newer"])
        #expect(!FileManager.default.fileExists(atPath: scratch.copies.path), "nothing is copied for a pack that cannot win")
    }

    @Test func aPackThatRenamesAnExerciseIsNotUsed() throws {
        let scratch = try Scratch(version: Self.newer)
        try scratch.rename("Bench press", to: "Flat bench press")
        let (served, events, reasons) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(Self.isBundled(served))
        #expect(events == Self.notUsed)
        #expect(reasons == ["nameGone Bench press"])
    }

    /// A stored name and its id mean one exercise for good: a pack that swaps two, or gives one to another, is refused.
    @Test func aPackThatChangesANameAndIDPairIsNotUsed() throws {
        let rows = try #require(WorkoutPack.bundled).animations
        let (first, second) = (rows[0], rows[1])
        let changes = [[first.name: second.id, second.name: first.id], [second.name: first.id]]
        for (ids, refused) in zip(changes, [first.name, second.name]) {
            let scratch = try Scratch(version: Self.newer)
            try scratch.giveIDs(ids)
            let (served, events, reasons) = try Self.choose(scratch.pack, copies: scratch.copies)
            #expect(Self.isBundled(served))
            #expect(events == Self.notUsed)
            #expect(reasons == ["idChanged \(refused)"])
        }
    }

    /// A drawn name can change: the stored names stay, and today's and the former name both find the exercise.
    @Test func aPackMayDrawAnExerciseByAnotherName() throws {
        let scratch = try Scratch(version: Self.newer)
        try scratch.draw(["benchPress": "Barbell bench press"])
        try scratch.add(Data(#"{"Bench press": ["Bench press", "Flat bench"]}"#.utf8), at: "FormerNames-v1.json")
        let (served, events, _) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(events == ["workout.pack.download.serving"])
        #expect(served.names == WorkoutPack.bundled?.names)
        #expect(ExerciseHowToCatalog.entries(from: served).first { $0.name == "Bench press" }?.displayName == "Barbell bench press")
        let index = ExerciseNameIndex(pack: served)
        #expect(index.storedName(forFolded: "barbell bench press") == "Bench press")
        #expect(index.storedName(forFolded: "flat bench") == "Bench press")
        #expect(index.leadingName(in: "Barbell bench press - 3 x 8")?.stored == "Bench press")
    }

    /// A drawn or former name that is another exercise's would find the wrong history.
    @Test func aPackWhoseNamesClashIsNotUsed() throws {
        let drawn = try Scratch(version: Self.newer)
        try drawn.draw(["benchPress": "push-UP"])
        #expect(try Self.choose(drawn.pack, copies: drawn.copies).reasons == ["drawnName push-UP: Push-up, Bench press"])
        let former = try Scratch(version: Self.newer)
        try former.add(Data(#"{"Bench press": ["Push-up"]}"#.utf8), at: "FormerNames-v1.json")
        #expect(try Self.choose(former.pack, copies: former.copies).reasons == ["drawnName Push-up: Push-up, Bench press"])
        let stray = try Scratch(version: Self.newer)
        try stray.add(Data(#"{"No such lift": ["Push-up"]}"#.utf8), at: "FormerNames-v1.json")
        #expect(try Self.choose(stray.pack, copies: stray.copies).reasons == ["drawnName No such lift"])
    }

    /// One bad file of any kind refuses the whole pack, stills and motions included, with one audit line.
    @Test(arguments: ["Aliases-v1.json", "Text-v1/fr.json", "Motions-v1/exercise-100.json", "Stills-v1/male/exercise-100.png"])
    func aChangedOrMissingFileIsNotUsed(path: String) throws {
        let scratch = try Scratch(version: Self.newer)
        let file = scratch.downloaded.appendingPathComponent(path)
        var data = try Data(contentsOf: file)
        data[data.count / 2] ^= 1
        try data.write(to: file)
        let changed = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(Self.isBundled(changed.served))
        #expect(changed.events == Self.notUsed)
        #expect(changed.reasons == ["changed \(path)"])

        try FileManager.default.removeItem(at: file)
        let missing = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(Self.isBundled(missing.served))
        #expect(missing.reasons == ["unreadable \(path)"])
        #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.copies.path).isEmpty, "a refused pack leaves no copy")
    }

    /// What iOS hands over when the app asks for the manifest and not its folder (a phone, 2026-12-22): a
    /// folder with the manifest alone. It is refused and leaves an empty copies folder.
    @Test func aManifestAloneIsNotUsed() throws {
        let scratch = try Scratch(version: Self.newer)
        let files = FileManager.default
        for item in try files.contentsOfDirectory(atPath: scratch.downloaded.path) where item != "Manifest-v1.json" {
            try files.removeItem(at: scratch.downloaded.appendingPathComponent(item))
        }
        let (served, events, reasons) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(Self.isBundled(served))
        #expect(events == Self.notUsed)
        #expect(reasons == ["unreadable Exercises-v1.json"])
        #expect(try files.contentsOfDirectory(atPath: scratch.copies.path).isEmpty)
    }

    @Test func aManifestThisBuildCannotTakeIsNotUsed() throws {
        let scratch = try Scratch(version: Self.newer)
        try scratch.editManifest { $0["schema"] = 2 }
        #expect(try Self.choose(scratch.pack, copies: scratch.copies).reasons == ["schema 2"])

        try scratch.publish(version: Self.newer)
        try scratch.editManifest { manifest in
            let stills = try #require(manifest["stills"] as? [[String: Any]])
            manifest["stills"] = stills.filter { $0["path"] as? String != "Stills-v1/female/exercise-001.png" }
        }
        #expect(try Self.choose(scratch.pack, copies: scratch.copies).reasons
                == ["unreadable Stills-v1/female/exercise-001.png"], "an unlisted still is a missing one")

        try Data("not json".utf8).write(to: scratch.downloaded.appendingPathComponent("Manifest-v1.json"))
        #expect(try Self.choose(scratch.pack, copies: scratch.copies).reasons == ["unreadable Manifest-v1.json"])
        #expect(try Self.choose(scratch.pack, copies: nil).served.packVersion == WorkoutPack.bundled?.packVersion)
    }

    // MARK: - Updates

    /// iOS replaces, then deletes, the pack while the app runs: the running app keeps its version, motions
    /// and stills included, and the next launch takes the new one.
    @Test func anUpdateWhileTheAppRunsWaitsForTheNextLaunch() throws {
        let scratch = try Scratch(version: Self.newer)
        let running = try Self.choose(scratch.pack, copies: scratch.copies).served
        let motion = try running.motionData("exercise-001")

        try scratch.publish(version: Self.newer + 1)
        let other = try Data(contentsOf: scratch.downloaded.appendingPathComponent("Motions-v1/exercise-002.json"))
        try scratch.write(other, at: "Motions-v1/exercise-001.json")
        #expect(try running.motionData("exercise-001") == motion)
        #expect(running.stillURL("exercise-001", figure: "male") != nil)

        let nextLaunch = try Self.choose(scratch.pack, copies: scratch.copies).served
        #expect(nextLaunch.packVersion == Self.newer + 1)
        #expect(try nextLaunch.motionData("exercise-001") == other)

        try FileManager.default.removeItem(at: scratch.downloaded)
        #expect(try nextLaunch.motionData("exercise-001") == other)
    }

    /// The app's own copy is hashed at every launch too, and made again when it went bad.
    @Test func aDamagedCopyIsMadeAgain() throws {
        let scratch = try Scratch(version: Self.newer)
        _ = try Self.choose(scratch.pack, copies: scratch.copies)
        let still = scratch.copies.appendingPathComponent("current/Stills-v1/female/exercise-001.png")
        let whole = try Data(contentsOf: still)
        #expect(try Self.choose(scratch.pack, copies: scratch.copies).events == ["workout.pack.download.serving"])
        try Data("damaged".utf8).write(to: still)
        let (served, events, _) = try Self.choose(scratch.pack, copies: scratch.copies)
        #expect(served.packVersion == Self.newer)
        #expect(events == ["workout.pack.copy.damaged", "workout.pack.download.serving"])
        #expect(try Data(contentsOf: still) == whole)
    }

    // MARK: - Asking while the app is open

    /// One request per launch once it has succeeded, however often the app comes to the front.
    @MainActor @Test func theAppAsksOnce() async {
        let pack = CountingPack()
        let request = WorkoutPackRequest(pack: pack)
        await request.askIfNeeded()
        await request.askIfNeeded()
        #expect(await pack.requests == 1)
    }

    /// A failed request is made again at the next return to the app, and no more after it succeeds.
    @MainActor @Test func aFailedRequestIsMadeAgain() async {
        let pack = CountingPack(failures: 1)
        let request = WorkoutPackRequest(pack: pack)
        for _ in 0..<3 { await request.askIfNeeded() }
        #expect(await pack.requests == 2)
    }

    /// Coming to the front while a request still runs starts no second one.
    @MainActor @Test func aRunningRequestIsNotDoubled() async {
        let (gate, opener) = AsyncStream<Void>.makeStream()
        let pack = CountingPack(gate: gate)
        let request = WorkoutPackRequest(pack: pack)
        let first = Task { await request.askIfNeeded() }
        while await pack.requests == 0 { await Task.yield() }
        await request.askIfNeeded()
        #expect(await pack.requests == 1)
        opener.finish()
        await first.value
    }

    // MARK: - The wiring

    /// The launch offers the pack as a lookup: it never runs on the offering thread (iOS warns that asking
    /// where a pack is can hang the main thread), and the first read of the catalog waits for its answer.
    @MainActor @Test func aLookupRunsOffTheMainThreadAndIsWaitedFor() {
        let offer = WorkoutPackOffer()
        let folder = URL(fileURLWithPath: "/a-downloaded-pack", isDirectory: true)
        let ranOnMain = OSAllocatedUnfairLock<Bool?>(initialState: nil)
        let isInTime = offer.offer(lookingUp: {
            ranOnMain.withLock { $0 = Thread.isMainThread }
            Thread.sleep(forTimeInterval: 0.05)
            return folder
        })
        #expect(isInTime)
        #expect(offer.take() == folder)
        #expect(ranOnMain.withLock { $0 } == false)
    }

    /// A lookup offered after the catalog was read is refused and never run, as is a second lookup.
    @Test func aLookupOfferedLateIsNeverRun() {
        let ran = OSAllocatedUnfairLock(initialState: 0)
        let count: @Sendable () -> URL? = {
            ran.withLock { $0 += 1 }
            return nil
        }
        let taken = WorkoutPackOffer()
        #expect(taken.take() == nil)
        #expect(!taken.offer(lookingUp: count))
        #expect(!taken.offer(nil))
        #expect(ran.withLock { $0 } == 0)

        let doubled = WorkoutPackOffer()
        #expect(doubled.offer(lookingUp: count))
        #expect(!doubled.offer(lookingUp: count))
        #expect(doubled.take() == nil)
        #expect(ran.withLock { $0 } == 1)
    }

    /// Once the catalog has been read, an offer changes nothing. Under the test harness none was made
    /// before it, so every other suite runs on the bundled copy.
    @Test func aLateOfferChangesNothing() throws {
        let scratch = try Scratch(version: Self.newer)
        let served = try #require(WorkoutPack.served)
        #expect(Self.isBundled(served))
        #expect(!scratch.pack.offerToCatalog())
        #expect(WorkoutPack.served?.packVersion == served.packVersion)
    }

    /// The manifest the pack is built from names the same pack, the folder the app asks for, and the
    /// owner's download policy (with the install, 2026-12-21).
    @Test func theManifestAndTheAppAgree() throws {
        let manifest = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: RepoRoot.url("WorkoutPack/Manifest.json"))) as? [String: Any])
        #expect(manifest["assetPackID"] as? String == AppleHostedWorkoutPack.packID)
        let selectors = try #require(manifest["fileSelectors"] as? [[String: String]])
        #expect(selectors == [["directory": WorkoutPack.folderName]])
        // The whole folder: iOS stages only what is asked for (`aManifestAloneIsNotUsed`).
        #expect(AppleHostedWorkoutPack.folderPath == WorkoutPack.folderName)
        #expect(AppleHostedWorkoutPack.manifestFile == WorkoutPack.manifestFile)
        let policy = try #require(manifest["downloadPolicy"] as? [String: [String: [String]]])
        #expect(policy == ["prefetch": ["installationEventTypes": ["firstInstallation", "subsequentUpdate"]]])
    }
}
