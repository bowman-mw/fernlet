import CoreText
import Foundation
import Testing
@testable import Fernlet

/// Holds the Apple Watch app (`App/FernletWatch`, watch plan step 8) to what it may reach.
///
/// The watch carries out a workout and the iPhone saves it. So the watch links the portable value types and
/// nothing that stores, syncs, seals or reads Health; each Apple framework that reads the person or talks to the
/// iPhone has one named file; it opens no network connection; and the iPhone app carries it (step 9). The test
/// bundle is an iOS one, so these are source scans, and the build itself is `Scripts/watchos-build-check.sh`.
@MainActor
struct WatchBoundaryTests {
    private static let root = "App/FernletWatch"
    private static let projectPath = "App/Fernlet.xcodeproj/project.pbxproj"

    /// The manifest's one line for the watch's product.
    private static let watchReadyProduct =
        #".library(name: "WatchReady", targets: ["FernletFoundation", "FernletDomainModel"])"#

    /// Every module the watch app may import, with the one file that may, or nil for any file.
    private static let allowedImports: [String: String?] = [
        "SwiftUI": nil, "Foundation": nil, "Observation": nil, "os": nil,
        "FernletFoundation": nil, "FernletDomainModel": nil,
        "WatchConnectivity": root + "/WatchConnectivityLink.swift",
        // The workout session that keeps the app running with the wrist down, always discarded (`HealthKitWriteGateTests`).
        "HealthKit": root + "/WatchWorkoutSession.swift",
        // The tap on the wrist while the screen is off.
        "WatchKit": root + "/WatchRunKeeper.swift",
    ]

    // MARK: What it links and compiles

    @Test func theWatchLinksOnlyWatchReady() throws {
        let target = try #require(try Self.nativeTarget("FernletWatch"), "no FernletWatch native target")
        #expect(Self.names(in: "packageProductDependencies", of: target) == ["WatchReady"])
        #expect(Self.names(in: "dependencies", of: target).isEmpty, "the watch app depends on another target")
        let manifest = ProximityPlatformBoundaryTests.nonCommentLines(
            try RepoRoot.source("FernletKit/Package.swift"), commentPrefix: "//")
            .map(ProximityPlatformBoundaryTests.droppingTrailingComma)
        #expect(manifest.count(where: { $0 == Self.watchReadyProduct }) == 1, "the manifest no longer declares WatchReady as pinned")
        // The two modules reach nothing else in the package, so the product cannot bring in a store.
        #expect(try MessagesExtensionBoundaryTests.linkedModuleClosure(of: ["FernletFoundation", "FernletDomainModel"]).sorted()
                == ["FernletDomainModel", "FernletFoundation"])
    }

    /// The watch compiles exactly the files `GuidedRunStatePortabilityTests` holds to what watchOS has.
    @Test func theWatchCompilesExactlyThePortableRunFiles() throws {
        let project = try RepoRoot.source(Self.projectPath)
        let opener = "/* Exceptions for \"FernletWidgets\" folder in \"FernletWatch\" target */ = {"
        let block = try #require(project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: ");").first)
        let files = block.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t,\"")) }
            .filter { $0.hasSuffix(".swift") }
            .map { "App/FernletWidgets/" + $0 }
        #expect(Set(files) == Set(GuidedRunStatePortabilityTests.sharedFiles))
        #expect(files.count == GuidedRunStatePortabilityTests.sharedFiles.count)
    }

    /// The iPhone app compiles the line's own files and nothing else of the watch app, and speaks
    /// WatchConnectivity through them alone.
    @Test func theIPhoneAppSharesOnlyTheLine() throws {
        let project = try RepoRoot.source(Self.projectPath)
        let opener = "/* Exceptions for \"FernletWatch\" folder in \"Fernlet\" target */ = {"
        let block = try #require(project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: ");").first)
        let files = block.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t,\"")) }.filter { $0.hasSuffix(".swift") }
        // The heart-rate rules both devices judge by (watch plan step 9) are the one other file.
        #expect(files == ["GuidedRunHeartRate.swift", "WatchConnectivityLink.swift", "WatchLink.swift", "WatchRunCarrier.swift",
                          "WatchRunMoves.swift", "WatchSessionRules.swift"])
        // The rules of who may move a run, and of what a heart rate shows, take their time from the caller.
        for path in ["App/FernletWatch/WatchRunCarrier.swift", "App/FernletWatch/WatchRunMoves.swift",
                     "App/FernletWatch/WatchSessionRules.swift", "App/FernletWatch/GuidedRunHeartRate.swift",
                     "App/Fernlet/WatchDesk.swift"] {
            let source = try RepoRoot.source(path)
            #expect(!source.contains("Date()") && !source.contains("Date.now"), "\(path) reads the clock")
        }
        var speakers: [String] = []
        let walker = FileManager.default.enumerator(atPath: RepoRoot.url("App").path)
        for case let path as String in try #require(walker) where path.hasSuffix(".swift") {
            if try RepoRoot.source("App/" + path).contains("import WatchConnectivity") { speakers.append(path) }
        }
        #expect(speakers == ["FernletWatch/WatchConnectivityLink.swift"])
    }

    @Test func eachFrameworkHasItsOneFile() throws {
        for (path, source) in try Self.sources() {
            let imports = source.components(separatedBy: "\n").compactMap(Self.importedModule)
            for module in imports {
                let allowance = Self.allowedImports[module]
                #expect(allowance != nil, "\(path) imports \(module), which the watch app has no place for")
                if case .some(.some(let file)) = allowance { #expect(path == file, "\(module) belongs in \(file), not \(path)") }
            }
        }
    }

    /// A font asked for by a name its file doesn't have falls back to the system's without a word.
    @Test func theWatchsLettersAreInTheFontsItCarries() throws {
        let plist = try #require(NSDictionary(contentsOf: RepoRoot.url.appending(path: Self.root + "/Info.plist")))
        let files = try #require(plist["UIAppFonts"] as? [String])
        let carried = files.flatMap { file -> [String] in
            let url = RepoRoot.url.appending(path: "App/FernletWidgets/Fonts/" + file) as CFURL
            let faces = CTFontManagerCreateFontDescriptorsFromURL(url) as? [CTFontDescriptor] ?? []
            return faces.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }
        }
        let asked = try RepoRoot.source(Self.root + "/WatchLook.swift").matches(of: /Font\.custom\("([^"]+)"/).map { String($0.1) }
        #expect(!asked.isEmpty && Set(asked) == Set(carried), "asked for \(Set(asked).sorted()), carried \(carried.sorted())")
    }

    /// Nobody looks for a button during a workout (owner, 2026-12-20): every page fits the screen, so no file of the
    /// watch app may use a view that scrolls. ``WatchPage`` gives its letters a smaller size instead.
    @Test func noScreenOfTheWatchScrolls() throws {
        for (path, source) in try Self.sources() {
            for token in ["ScrollView", "List(", "List {", "Form {", "Form(", ".verticalPage", "TextEditor"] {
                #expect(!source.contains(token), "\(path) uses \(token), which scrolls")
            }
        }
        #expect(try RepoRoot.source(Self.root + "/WatchLook.swift").contains("ViewThatFits(in: .vertical)"))
    }

    @Test func theWatchOpensNoConnectionAndReachesNoSharedData() throws {
        for (path, source) in try Self.sources() {
            for token in ["URLSession", "URLRequest", "NWConnection", "NWListener", "WKWebView", "CKContainer"] {
                #expect(!source.contains(token), "\(path) names \(token)")
            }
        }
        let data = try Data(contentsOf: RepoRoot.url(Self.root + "/FernletWatch.entitlements"))
        let entitlements = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        let others = entitlements.keys.filter { !$0.hasPrefix("com.apple.security.hardened-process") }
        // Apple Health, for the workout session alone; nothing else.
        #expect(others == ["com.apple.developer.healthkit"], "the watch app asks for \(others.sorted())")
    }

    /// The watch app goes into the iPhone app in step 9: the Fernlet target depends on it and copies it to
    /// `Fernlet.app/Watch`, so the Fernlet scheme (which builds implicit dependencies) builds it, and an archive
    /// of that scheme holds it. The watch app names the iPhone app as its companion.
    @Test func theIPhoneAppHoldsTheWatchApp() throws {
        let app = try #require(try Self.nativeTarget("Fernlet"))
        let project = try RepoRoot.source(Self.projectPath)
        let dependencies = Self.names(in: "dependencies", of: app).count
        #expect(dependencies == 5, "the Fernlet target has \(dependencies) dependencies, not its four extensions and the watch app")
        let dependency = "\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = A7C400000000000000000003 /* FernletWatch */;"
        #expect(project.components(separatedBy: dependency).count == 2, "the Fernlet target does not depend on FernletWatch")
        #expect(Self.names(in: "buildPhases", of: app).contains("Embed Watch Content"))
        let phase = try #require(project.components(separatedBy: "/* Embed Watch Content */ = {").dropFirst().first?
            .components(separatedBy: "\n\t\t};").first, "no Embed Watch Content phase")
        #expect(phase.contains(#"dstPath = "$(CONTENTS_FOLDER_PATH)/Watch";"#) && phase.contains("dstSubfolderSpec = 16;"))
        #expect(phase.contains("/* FernletWatch.app in Embed Watch Content */"))
        let scheme = try RepoRoot.source("App/Fernlet.xcodeproj/xcshareddata/xcschemes/Fernlet.xcscheme")
        #expect(scheme.contains(#"buildImplicitDependencies = "YES""#) && scheme.contains(#"BlueprintName = "Fernlet""#))
        let plist = try RepoRoot.source(Self.root + "/Info.plist")
        #expect(plist.contains("<key>WKCompanionAppBundleIdentifier</key>") && plist.contains("<string>MBO.Fernlet</string>"))
        #expect(project.contains("PRODUCT_BUNDLE_IDENTIFIER = MBO.Fernlet.watchkitapp;"))
    }

    // MARK: The build

    /// The watch build runs on every push to main and before a push that touches it, and builds strict.
    @Test func theWatchBuildRunsOnEveryPush() throws {
        typealias Reader = ProximityPlatformBoundaryTests
        let commands = Reader.xcodebuildBuildCommands(in: try RepoRoot.source("Scripts/watchos-build-check.sh"))
        #expect(commands.count == 1)
        let flags = ["-scheme FernletWatch", "-destination 'generic/platform=watchOS'", "-derivedDataPath",
                     "DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR", "SUPPRESS_WARNINGS=NO",
                     "SWIFT_TREAT_WARNINGS_AS_ERRORS=YES", "GCC_TREAT_WARNINGS_AS_ERRORS=YES"]
        let missing = flags.filter { flag in !(commands.first.map { Reader.carries(flag, in: $0) } ?? false) }
        #expect(missing.isEmpty, "Scripts/watchos-build-check.sh no longer passes \(missing)")

        let selfTest = try RepoRoot.source("Scripts/watchos-build-selftest.sh")
        for leg in ["FernletKit/Sources/FernletFoundation/__WatchOSBuildSelfTestProbe.swift", "import ActivityKit",
                    "unable to resolve module dependency: 'ActivityKit'"] {
            #expect(selfTest.contains(leg), "the self-test lost \(leg)")
        }
        #expect(Reader.runLines(of: selfTest).contains("Scripts/watchos-build-check.sh"), "the self-test no longer builds the clean tree")

        let workflow = try RepoRoot.source(".github/workflows/s3-wall.yml")
        #expect(Reader.stepRuns("Scripts/watchos-build-selftest.sh",
                                step: "The Apple Watch app on watchOS (Scripts/watchos-build-selftest.sh)", in: workflow))
        let hook = try RepoRoot.source("Scripts/git-hooks/pre-push")
        #expect(Reader.runLines(of: hook).contains(#""$REPO_ROOT/Scripts/watchos-build-check.sh""#))
        #expect(hook.contains(#"if [ "${SKIP_WATCHOS_BUILD_CHECK:-0}" = "1" ]; then"#), "the hook's watch leg is off by default")
    }

    // MARK: Readers

    /// Every Swift file of the watch app, comments dropped, by path.
    private static func sources() throws -> [String: String] {
        let folder = RepoRoot.url(root)
        let files = (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
            .filter { $0.pathExtension == "swift" }
        var found: [String: String] = [:]
        for file in files {
            let path = root + file.path.dropFirst(folder.path.count)
            found[path] = ProximityPlatformBoundaryTests
                .nonCommentLines(try RepoRoot.source(path), commentPrefix: "//").joined(separator: "\n")
        }
        #expect(!found.isEmpty, "found no watch source: the enumerator broke, not the tree")
        return found
    }

    /// The module an `import` line names, or nil for any other line.
    private static func importedModule(_ line: String) -> String? {
        let words = line.split(separator: " ")
        guard let keyword = words.firstIndex(of: "import"), words.prefix(keyword).allSatisfy({ $0.hasPrefix("@") }) else { return nil }
        return words.last.map { String($0.split(separator: ".").first ?? $0) }
    }

    /// The body of the native target named `name` in the project file.
    private static func nativeTarget(_ name: String) throws -> String? {
        let project = try RepoRoot.source(projectPath)
        let opener = "/* \(name) */ = {\n\t\t\tisa = PBXNativeTarget;"
        return project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: "\n\t\t};").first
    }

    /// The commented names in `list` of a target's body.
    private static func names(in list: String, of target: String) -> [String] {
        let body = target.components(separatedBy: "\t\(list) = (").dropFirst().first?.components(separatedBy: ");").first ?? ""
        return body.components(separatedBy: "\n").compactMap { line in
            guard let open = line.range(of: "/* "), let close = line.range(of: " */") else { return nil }
            return String(line[open.upperBound..<close.lowerBound])
        }
    }
}
