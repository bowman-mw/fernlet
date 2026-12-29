import Foundation
import Testing

/// The exercise animations have no way to the network (Docs/No-Tracking-Wall.md).
///
/// Since build step 3 of the exercises-as-a-pack design the app runs no script at all: it plays the
/// workout pack's baked frames, numbers only. The approved engine runs on the Mac when the pack is built,
/// and in the tests, in a bare JavaScriptCore `JSContext`: no DOM, no `fetch`, no `XMLHttpRequest`, no
/// `WebSocket`, no web view. Pinned here: the approved JavaScript files (the engine in WorkoutPack/Engine
/// and the reference renderer the Swift port is proven against) name none of the browser's network or
/// module-loading APIs, and no shipping Swift imports JavaScriptCore or makes a `JSContext`, so a script
/// runtime cannot come back unnoticed.
struct ExerciseAnimationNoNetworkTests {

    /// The approved JavaScript the app or its tests evaluate.
    static let approvedScripts = [
        "WorkoutPack/Engine/motion-engine.js",
        "WorkoutPack/Engine/movements.js",
        "Tests/ExerciseAnimationReference/renderer.js",
    ]

    /// Every spelling of a way out (or a way to load more code) a script could use. Matched as raw,
    /// case-sensitive substrings, so even a comment naming one fails the wall.
    static let networkTokens = [
        "fetch", "XMLHttpRequest", "WebSocket", "URL", "http:", "https:", "importScripts",
        "sendBeacon", "EventSource", "import(",
    ]

    /// The shipping source roots scanned for a script runtime.
    static let shippingRoots = ["App", "FernletKit/Sources"]

    /// The script-runtime spellings, matched as raw substrings (the framework's name alone may appear in
    /// prose: the vector helpers document the JavaScriptCore arithmetic they match).
    static let runtimeTokens = ["import JavaScriptCore", "JSContext", "JSVirtualMachine", "JSValue", "evaluateScript"]

    /// Far fewer Swift files than this means the scan is broken, not the tree clean.
    static let swiftFileFloor = 300

    /// A generous bound on the files one root walk visits.
    static let maxFilesPerRoot = 50_000

    @Test func theApprovedScriptsNameNoNetworkAPI() throws {
        for path in Self.approvedScripts {
            let source = try RepoRoot.source(path)
            #expect(source.count > 1_000, "\(path) is too short to be the approved file")
            let hits = Self.networkTokens.filter { source.contains($0) }
            #expect(hits.isEmpty, "\(path) names \(hits)")
        }
    }

    @Test func noShippingSwiftRunsAScript() throws {
        let files = try Self.shippingSwiftFiles()
        #expect(files.count >= Self.swiftFileFloor, "only \(files.count) shipping Swift files were scanned")
        #expect(files.contains("FernletKit/Sources/FernletExerciseArt/ExerciseAnimationRenderer.swift"), "the renderer was not scanned: the scan is broken")
        for path in files {
            let source = try RepoRoot.source(path)
            let hits = Self.runtimeTokens.filter { source.contains($0) }
            #expect(hits.isEmpty, "\(path) names a script runtime: \(hits)")
        }
    }

    @Test func theMatchersFlagPlantedUsesOnly() {
        let planted = "const r = await fetch('x'); new WebSocket(u)"
        #expect(Self.networkTokens.filter { planted.contains($0) } == ["fetch", "WebSocket"])
        #expect(Self.runtimeTokens.contains { "import JavaScriptCore".contains($0) })
        #expect(Self.runtimeTokens.contains { "let c = JSContext()".contains($0) })
        #expect(!Self.runtimeTokens.contains { "as JavaScriptCore computes it".contains($0) })
        #expect(!Self.runtimeTokens.contains { "import Foundation".contains($0) })
    }

    /// Repository-relative paths of every `.swift` file under the shipping roots.
    static func shippingSwiftFiles() throws -> [String] {
        let rootPath = RepoRoot.url.standardizedFileURL.path + "/"
        var paths: [String] = []
        for root in shippingRoots {
            let walker = try #require(FileManager.default.enumerator(at: RepoRoot.url(root), includingPropertiesForKeys: nil))
            for _ in 0..<maxFilesPerRoot {
                guard let url = walker.nextObject() as? URL else { break }
                guard url.pathExtension == "swift" else { continue }
                paths.append(String(url.standardizedFileURL.path.dropFirst(rootPath.count)))
            }
        }
        return paths
    }
}
