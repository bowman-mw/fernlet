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
    private nonisolated static let root = "App/FernletWatch"
    /// The watch's faces, cards and controls (step 11).
    private static let widgetRoot = "App/FernletWatchWidgets"
    private static let projectPath = "App/Fernlet.xcodeproj/project.pbxproj"

    /// The manifest's one line for the watch's product.
    private static let watchReadyProduct =
        #".library(name: "WatchReady", targets: ["FernletFoundation", "FernletDomainCore", "FernletDomainWords"])"#

    /// The manifest's one line for the watch widgets' product: no domain model, which a binary would carry whole.
    private static let watchWidgetsReadyProduct =
        #".library(name: "WatchWidgetsReady", targets: ["FernletFoundation", "FernletDomainCore"])"#

    /// Every module the watch app may import, with the one file that may, or nil for any file. WatchKit has a second
    /// (``watchKitIsForATapAndForBreathing()``).
    private static let allowedImports: [String: String?] = [
        "SwiftUI": nil, "Foundation": nil, "Observation": nil, "os": nil,
        "FernletFoundation": nil, "FernletDomainCore": nil, "FernletDomainWords": nil,
        "WatchConnectivity": root + "/WatchConnectivityLink.swift",
        // The workout session that keeps the app running with the wrist down, always discarded (`HealthKitWriteGateTests`).
        "HealthKit": root + "/WatchWorkoutSession.swift",
        // The tap on the wrist while the screen is off.
        "WatchKit": root + "/WatchRunKeeper.swift",
        // Location for a guided run outdoors (watch plan step 10) and for the map on screen (step 10b): read in this one
        // file, handed on as plain readings and a heading in degrees.
        "CoreLocation": root + "/WatchLocation.swift",
        // Apple's streets under the map's forest (step 10b), and whether there is a connection to load them with.
        "MapKit": root + "/WatchMapStreets.swift", "Network": root + "/WatchConnection.swift",
        // Points and rectangles for the topographic map's rules (step 10c), which draw nothing themselves.
        "CoreGraphics": nil,
        // The letters of the topographic map's names (step 10c), drawn into a picture off the main thread.
        "CoreText": root + "/WatchTopoPainter.swift",
        // Redrawing the faces and cards, and what their buttons and controls run (step 11).
        "WidgetKit": root + "/WatchPieceReloads.swift", "AppIntents": root + "/WatchPieceIntents.swift",
    ]

    /// The files the iPhone app shares with the watch that measure a run outdoors (step 10), and the piece of the map the
    /// watch holds (step 10b). They import the map's package on the iPhone alone (`#if os(iOS)`); the watch compiles the
    /// package's route and hex grid files itself (``routeCodecFiles``) and links no store.
    private static let iPhoneOnlyImports: [String: Set<String>] = [
        "WorldMapStore": [root + "/GuidedOutdoorMeasure.swift", root + "/WatchRouteLine.swift", root + "/WatchMapPiece.swift",
                          root + "/WatchMapHolder.swift", root + "/WatchMapRules.swift", root + "/WatchWayBack.swift",
                          // The topographic ground (step 10c), for its places alone.
                          root + "/WatchTopoCut.swift", root + "/WatchTopoCut+Bytes.swift", root + "/WatchTopoKeeper.swift",
                          root + "/WatchTopoPlane.swift", root + "/WatchTopoContours.swift", root + "/WatchTopoRules.swift",
                          root + "/WatchTopoScene.swift"],
    ]

    /// The iPhone app's own drawing the watch compiles (step 10b): the pixel forest of the World map, and Sprout. What each
    /// may import, beside the map's package on the iPhone alone.
    private static let iPhoneArt: [String: Set<String>] = [
        // The two breathing patterns, their taps and their words (step 11).
        "BreathingPattern.swift": ["Foundation"],
        "World/Companion/WorldCompanionPainter.swift": ["Foundation", "FernletDomainCore"],
        "World/Map/NatureFog/NatureFogArt.swift": artModules, "World/Map/NatureFog/NatureFogAtlas.swift": artModules,
        "World/Map/NatureFog/NatureFogDrawing.swift": artModules, "World/Map/NatureFog/NatureFogField.swift": artModules,
        "World/Map/NatureFog/NatureFogGrower+Layout.swift": artModules, "World/Map/NatureFog/NatureFogGrower.swift": artModules,
        "World/Map/NatureFog/NatureFogNoise.swift": artModules, "World/Map/NatureFog/NatureFogPalette.swift": artModules,
        "World/Map/NatureFog/NatureFogTreeArt.swift": artModules, "World/Map/Terrain/NatureFogGrower+Terrain.swift": artModules,
        "World/Map/Terrain/TerrainArt.swift": artModules, "World/Map/Terrain/TerrainPalettes.swift": artModules,
        "World/Map/Terrain/TerrainRules.swift": artModules, "World/Map/Terrain/TerrainSet.swift": artModules,
    ]
    private static let artModules: Set<String> = ["CoreGraphics", "Foundation", "SwiftUI"]

    /// The package's files the watch compiles into itself: the route's, so a line it records is saved in the iPhone's own
    /// bytes, and the hex grid's (step 10b), so both devices mean the same hex. The season's
    /// name is there for the forest's colours.
    static let routeCodecFiles = ["GeoPoint.swift", "Polyline.swift", "RouteClimb.swift", "WorldRouteCodec.swift",
                                  "MercatorHexGrid.swift", "WebMercator.swift", "AtlasSeason.swift"]

    // MARK: What it links and compiles

    @Test func theWatchLinksOnlyWatchReady() throws {
        let target = try #require(try Self.nativeTarget("FernletWatch"), "no FernletWatch native target")
        #expect(Self.names(in: "packageProductDependencies", of: target) == ["WatchReady"])
        // Its widgets are the one target it depends on (step 11), and it carries them.
        let project = try RepoRoot.source(Self.projectPath)
        #expect(Self.names(in: "dependencies", of: target).count == 1, "the watch app depends on more than its widgets")
        let dependency = "\t\t\tisa = PBXTargetDependency;\n\t\t\ttarget = A7C400000000000000000043 /* FernletWatchWidgets */;"
        #expect(project.components(separatedBy: dependency).count == 2 && target.contains("A7C40000000000000000004A"))
        #expect(target.contains("A7C400000000000000000049 /* Embed Foundation Extensions */"))
        let phase = try #require(project.components(separatedBy: "A7C400000000000000000049 /* Embed Foundation Extensions */ = {")
            .dropFirst().first?.components(separatedBy: "\n\t\t};").first)
        #expect(phase.contains("dstSubfolderSpec = 13;") && phase.contains("/* FernletWatchWidgets.appex in Embed Foundation Extensions */"))
        let manifest = ProximityPlatformBoundaryTests.nonCommentLines(
            try RepoRoot.source("FernletKit/Package.swift"), commentPrefix: "//")
            .map(ProximityPlatformBoundaryTests.droppingTrailingComma)
        #expect(manifest.count(where: { $0 == Self.watchReadyProduct }) == 1, "the manifest no longer declares WatchReady as pinned")
        // The two modules reach nothing else in the package, so the product cannot bring in a store.
        // Nor the domain model, which a binary would carry whole.
        #expect(try MessagesExtensionBoundaryTests.linkedModuleClosure(of: ["FernletFoundation", "FernletDomainCore", "FernletDomainWords"]).sorted()
                == ["FernletDomainCore", "FernletDomainWords", "FernletFoundation"])
    }

    /// The watch compiles exactly the files `GuidedRunStatePortabilityTests` holds to what watchOS has, and the iPhone
    /// widgets' pixel pictures for its Today page (step 11), which import SwiftUI alone.
    @Test func theWatchCompilesExactlyThePortableRunFiles() throws {
        let project = try RepoRoot.source(Self.projectPath)
        let opener = "/* Exceptions for \"FernletWidgets\" folder in \"FernletWatch\" target */ = {"
        let block = try #require(project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: ");").first)
        let files = block.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t,\"")) }
            .filter { $0.hasSuffix(".swift") }
            .map { "App/FernletWidgets/" + $0 }
        #expect(Set(files) == Set(GuidedRunStatePortabilityTests.sharedFiles + [Self.widgetArt[0]]))
        #expect(files.count == GuidedRunStatePortabilityTests.sharedFiles.count + 1)
        // And from its own widgets their pictures, the same drops and leaf its pages show, and nothing else of them.
        #expect(try Self.shared(from: "FernletWatchWidgets", with: "FernletWatch") == ["WatchPieceArt.swift"])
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
        // So are the measuring of a run outdoors and the watch's line (step 10), and the piece of the map, what the watch
        // holds of it, the rules its page draws by and the way back along the line (step 10b).
        // And what the faces, cards and the Today page show and log, whose rules the iPhone's tests run (step 11).
        // So are the rules of the pages behind Today: which is open, and slow breathing's time and leading (step 11).
        // And counting a lift's tempo (roadmap N15).
        #expect(files == ["GuidedOutdoorMeasure.swift", "GuidedRunHeartRate.swift", "WatchBreather.swift", "WatchBreathingClock.swift",
                          "WatchConnectivityLink.swift",
                          "WatchDoor.swift", "WatchEveryday.swift", "WatchHomeRoute.swift", "WatchKeptLog.swift", "WatchLink.swift", "WatchList.swift", "WatchLogged.swift",
                          "WatchMapHolder.swift", "WatchMapPiece.swift", "WatchMapRules.swift", "WatchNextWorkout.swift",
                          "WatchPieces.swift", "WatchRouteLine.swift", "WatchRunCarrier.swift", "WatchRunMoves.swift", "WatchSessionRules.swift",
                          "WatchShared.swift", "WatchSproutLook.swift", "WatchTempoCounter.swift",
                          // The topographic ground: its form, its bytes, what the watch holds of it, and how a picture of it is
                          // made (step 10c).
                          "WatchTopoContours.swift", "WatchTopoCut+Bytes.swift", "WatchTopoCut.swift", "WatchTopoKeeper.swift",
                          "WatchTopoPainter.swift", "WatchTopoPlane.swift", "WatchTopoRules.swift", "WatchTopoScene.swift",
                          "WatchTopoWords.swift", "WatchWayBack.swift"])
        // The rules of who may move a run, of what a heart rate shows, of what a line adds up to and of when the map is
        // asked for take their time
        // from the caller.
        for path in ["App/FernletWatch/WatchRunCarrier.swift", "App/FernletWatch/WatchRunMoves.swift",
                     "App/FernletWatch/WatchSessionRules.swift", "App/FernletWatch/GuidedRunHeartRate.swift",
                     "App/FernletWatch/GuidedOutdoorMeasure.swift", "App/Fernlet/GuidedOutdoorChoice.swift",
                     "App/FernletWatch/WatchRouteLine.swift",
                     "App/FernletWatch/WatchMapHolder.swift", "App/FernletWatch/WatchMapPiece.swift",
                     "App/FernletWatch/WatchMapRules.swift", "App/FernletWatch/WatchWayBack.swift",
                     "App/FernletWatch/WatchTopoCut.swift", "App/FernletWatch/WatchTopoCut+Bytes.swift",
                     "App/FernletWatch/WatchTopoKeeper.swift", "App/FernletWatch/WatchTopoContours.swift",
                     "App/FernletWatch/WatchTopoPainter.swift", "App/FernletWatch/WatchTopoPlane.swift",
                     "App/FernletWatch/WatchTopoRules.swift", "App/FernletWatch/WatchTopoScene.swift",
                     "App/FernletWatch/WatchTopoWords.swift",
                     "App/FernletWatch/WatchList.swift", "App/FernletWatch/WatchLogged.swift", "App/Fernlet/WatchFeelingRule.swift",
                     "App/FernletWatch/WatchKeptLog.swift", "App/FernletWatch/WatchNextWorkout.swift",
                     "App/FernletWatch/WatchShared.swift", "App/FernletWatch/WatchSproutLook.swift",
                     "App/FernletWatch/WatchPieces.swift", "App/FernletWatch/WatchDoor.swift",
                     "App/FernletWatch/WatchHomeRoute.swift", "App/FernletWatch/WatchBreathingClock.swift",
                     "App/Fernlet/BreathingPattern.swift",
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
                if let sharers = Self.iPhoneOnlyImports[module] {
                    #expect(sharers.contains(path), "\(path) imports \(module), which only the shared measuring files may")
                    #expect(source.contains("#if os(iOS)\nimport \(module)\n#endif"), "\(path) imports \(module) on the watch too")
                    continue
                }
                let allowance = Self.allowedImports[module]
                #expect(allowance != nil, "\(path) imports \(module), which the watch app has no place for")
                if module == "WatchKit", path == Self.mindfulFile { continue }
                if case .some(.some(let file)) = allowance { #expect(path == file, "\(module) belongs in \(file), not \(path)") }
            }
        }
    }

    private static let mindfulFile = root + "/WatchMindfulSession.swift"

    /// WatchKit has two uses, each in its one file: the tap on the wrist, and slow breathing's session (step 11), which
    /// keeps Fernlet running with the wrist down and is told nothing about the person.
    @Test func watchKitIsForATapAndForBreathing() throws {
        let sources = try Self.sources()
        for (token, file) in [("WKInterfaceDevice", Self.root + "/WatchRunKeeper.swift"), ("WKExtendedRuntimeSession", Self.mindfulFile)] {
            #expect(sources.filter { $0.value.contains(token) }.keys.sorted() == [file], "\(token)")
        }
        #expect(Set(sources.filter { $0.value.contains("WatchMindfulSession(") }.keys) == [Self.root + "/WatchSlowBreathingPage.swift"])
        let session = try #require(sources[Self.mindfulFile])
        for token in ["WatchKeptLog", "WatchEveryday", "keeper", "Logger", "notifyUser", "start(at"] {
            #expect(!session.contains(token), "the session names \(token)")
        }
    }

    /// The watch's forest and Sprout are the iPhone's own drawing (step 10b), compiled from the iPhone app's folder: exactly
    /// these files, which import plain drawing and nothing that stores, syncs or reads a sensor.
    @Test func theWatchCompilesExactlyTheMapsArt() throws {
        let project = try RepoRoot.source(Self.projectPath)
        let opener = "/* Exceptions for \"Fernlet\" folder in \"FernletWatch\" target */ = {"
        let block = try #require(project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: ");").first)
        let files = block.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t,\"")) }.filter { $0.hasSuffix(".swift") }
        #expect(Set(files) == Set(Self.iPhoneArt.keys) && files.count == Self.iPhoneArt.count)
        for (file, allowed) in Self.iPhoneArt {
            let source = try RepoRoot.source("App/Fernlet/" + file)
            var imports = Set(source.components(separatedBy: "\n").compactMap(Self.importedModule))
            if imports.remove("WorldMapStore") != nil {
                #expect(source.contains("#if os(iOS)\nimport WorldMapStore\n#endif"), "\(file) imports the map's package on the watch too")
            }
            #expect(imports.isSubset(of: allowed), "\(file) imports \(imports.subtracting(allowed).sorted())")
        }
    }

    /// Location is read in one file of the watch app (step 10), and no CoreLocation type leaves it.
    @Test func locationIsReadInOneFile() throws {
        let readers = try Self.sources().filter { _, source in
            source.components(separatedBy: "\n").compactMap(Self.importedModule).contains("CoreLocation")
        }
        #expect(Set(readers.keys) == [Self.root + "/WatchLocation.swift"])
        for (path, source) in try Self.sources() where path != Self.root + "/WatchLocation.swift" {
            for token in ["CLLocation", "CLAuthorization", "CLAccuracy", "CLHeading"] {
                #expect(!source.contains(token), "\(path) names \(token)")
            }
        }
    }

    /// The watch compiles the map package's route files (step 10) and hex grid (step 10b) itself, and nothing else of the
    /// package: they are plain values that import Foundation alone (`WebMercator.swift` also CoreGraphics, for a size), so
    /// the line it records is saved in the iPhone's own bytes without a store.
    @Test func theWatchCompilesTheRouteCodecItself() throws {
        let project = try RepoRoot.source(Self.projectPath)
        let phase = try #require(project.components(separatedBy: "A7C400000000000000000005 /* Sources */ = {").dropFirst().first?
            .components(separatedBy: "};").first, "no Sources phase for the watch")
        let compiled = phase.components(separatedBy: "\n").compactMap { line -> String? in
            guard let open = line.range(of: "/* "), let close = line.range(of: " in Sources */") else { return nil }
            return String(line[open.upperBound..<close.lowerBound])
        }
        #expect(compiled == Self.routeCodecFiles)
        #expect(project.contains("path = ../FernletKit/Sources/WorldMapStore;"))
        for file in Self.routeCodecFiles {
            let source = try RepoRoot.source("FernletKit/Sources/WorldMapStore/" + file)
            let imports = source.components(separatedBy: "\n").compactMap(Self.importedModule)
            #expect(imports == (file == "WebMercator.swift" ? ["CoreGraphics", "Foundation"] : ["Foundation"]), "\(file) imports \(imports)")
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
        let asked = try RepoRoot.source(Self.root + "/WatchLook.swift").matches(of: /"((?:DMSans|PlusJakartaSans|Fraunces)-[^"]+)"/).map { String($0.1) }
        #expect(!asked.isEmpty && Set(asked) == Set(carried), "asked for \(Set(asked).sorted()), carried \(carried.sorted())")
    }

    /// Nobody looks for a button during a workout (owner, 2026-12-20): every page fits the screen, so no file of the
    /// watch app may use a view that scrolls. ``WatchPage`` gives its letters a smaller size instead. `List` and `Form`
    /// count as whole words: ``WatchList`` (step 11) is what the iPhone sends, not a view.
    @Test func noScreenOfTheWatchScrolls() throws {
        let views = /(?:^|\W)(?:List|Form)\s*[({<]/  // not \b, which sees no word's end at the dot of `SwiftUI.List`
        #expect("SwiftUI.List(days) {".contains(views) && "  Form {".contains(views) && !"-> WatchList {".contains(views))
        for (path, source) in try Self.sources() {
            for token in ["ScrollView", ".verticalPage", "TextEditor"] {
                #expect(!source.contains(token), "\(path) uses \(token), which scrolls")
            }
            #expect(!source.contains(views), "\(path) uses a List or a Form, which scrolls")
        }
        #expect(try RepoRoot.source(Self.root + "/WatchLook.swift").contains("ViewThatFits(in: .vertical)"))
    }

    /// The files of the watch app its widgets compile (step 11): what they read what is shared with, their rules, what their
    /// buttons run and what a tap opens. No other file of the watch app may go there.
    private static let widgetFiles = ["WatchDoor.swift", "WatchList.swift", "WatchLogged.swift", "WatchNextWorkout.swift",
                                      "WatchPieceIntents.swift", "WatchPieces.swift", "WatchShared.swift", "WatchSproutLook.swift",
                                      "WatchWater.swift"].map { root + "/" + $0 }
    /// The iPhone widgets' files they compile: Sprout's painter and the pixel pictures, which import SwiftUI alone.
    private static let widgetArt = ["App/FernletWidgets/Artwork/WidgetPixelArt.swift", "App/FernletWidgets/WidgetPixelCompanion.swift"]

    /// The map and the position stay out of the watch's shared data, its log and its workout file (step 10b): the piece has
    /// one file, written by the keeper for a workout outdoors, and the carrier's file knows nothing of either. The App Group
    /// the watch app shares with its widgets (step 11) is opened in one file, and none of the files that write there knows
    /// the map.
    @Test func theMapStaysInItsOwnFile() throws {
        let sources = try Self.sources()
        for (path, source) in sources {
            #expect(!source.contains("UserDefaults"), "\(path) names UserDefaults")
            guard path != Self.root + "/WatchWater.swift" else { continue }
            for token in ["containerURL(", "forSecurityApplicationGroupIdentifier"] {
                #expect(!source.contains(token), "\(path) names \(token)")
            }
        }
        for path in Self.widgetFiles + [Self.root + "/WatchEveryday.swift", Self.root + "/WatchKeptLog.swift"] {
            let source = try #require(sources[path], "no \(path)")
            for token in ["WatchMap", "WatchTopo", "GeoPoint", "RouteReading", "WatchRouteLine", "WatchArrival"] {
                #expect(!source.contains(token), "\(path) names \(token)")
            }
        }
        let carrier = try #require(sources[Self.root + "/WatchRunCarrier.swift"])
        #expect(!carrier.contains("WatchMap") && !carrier.contains("WatchTopo") && !carrier.contains("GeoPoint"))
        #expect(Set(sources.filter { $0.value.contains("WatchMapFile(") }.keys) == [Self.root + "/WatchRunKeeper.swift"])
        #expect(Set(sources.filter { $0.value.contains("WatchTopoFile(") }.keys) == [Self.root + "/WatchTopoKeeper.swift"])
        // What the logs say never carries a value of a place.
        for (path, source) in sources {
            for line in source.components(separatedBy: "\n") where line.contains("log.") {
                for token in ["latitude", "longitude", "point", "position", "heading"] {
                    #expect(!line.contains(token), "\(path) logs \(token)")
                }
            }
        }
    }

    /// What the widgets can read (step 11) holds no feeling and no breathing session waiting for the iPhone, and the files
    /// they compile reach no line to it: only the watch app speaks to the iPhone. What waits, and that it does, is never in
    /// a log line.
    @Test func theWidgetsReadOnlyWhatIsTheirs() throws {
        let sources = try Self.sources()
        for path in Self.widgetFiles {
            let source = try #require(sources[path], "no \(path)")
            for token in ["WatchKeptLog", "WatchTransport", "WCSession", "WatchRunCarrier", "WatchLink.", "WatchEveryday"] {
                #expect(!source.contains(token), "\(path) names \(token)")
            }
        }
        #expect(try Self.shared(from: "FernletWatch", with: "FernletWatchWidgets").map { "App/FernletWatch/" + $0 } == Self.widgetFiles)
        let art = try Self.shared(from: "FernletWidgets", with: "FernletWatchWidgets").map { "App/FernletWidgets/" + $0 }
        #expect(art == Self.widgetArt)
        for path in art {
            #expect(try RepoRoot.source(path).components(separatedBy: "\n").compactMap(Self.importedModule) == ["SwiftUI"], "\(path)")
        }
        let shared = try #require(sources[Self.root + "/WatchShared.swift"])
        #expect(!shared.contains("WatchFeeling") && !shared.contains("WatchBreath"))
        #expect(shared.contains(".completeFileProtectionUntilFirstUserAuthentication"))
        #expect(shared.contains("NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging"))
        for path in Self.widgetFiles + [Self.root + "/WatchEveryday.swift", Self.root + "/WatchKeptLog.swift"] {
            for line in (sources[path] ?? "").components(separatedBy: "\n") where line.contains("log.") {
                #expect(!line.contains("\\("), "\(path) logs a value")
            }
        }
    }

    /// The faces' pieces, cards and controls (step 11) link the portable value types alone, and reach nothing but the small
    /// shared file: no iPhone, no Apple Health, no place, no network and no store, and no file of their own.
    @Test func theWidgetsReachNothingButTheSharedFile() throws {
        let target = try #require(try Self.nativeTarget("FernletWatchWidgets"), "no FernletWatchWidgets native target")
        #expect(Self.names(in: "packageProductDependencies", of: target) == ["WatchWidgetsReady"])
        let manifest = ProximityPlatformBoundaryTests.nonCommentLines(
            try RepoRoot.source("FernletKit/Package.swift"), commentPrefix: "//")
            .map(ProximityPlatformBoundaryTests.droppingTrailingComma)
        #expect(manifest.count(where: { $0 == Self.watchWidgetsReadyProduct }) == 1, "the manifest no longer declares WatchWidgetsReady as pinned")
        // Neither module reaches another, so the widgets cannot link the domain model again through an edge.
        #expect(try MessagesExtensionBoundaryTests.linkedModuleClosure(of: ["FernletFoundation", "FernletDomainCore"]).sorted()
                == ["FernletDomainCore", "FernletFoundation"])
        #expect(Self.names(in: "dependencies", of: target).isEmpty)
        #expect(target.contains(#"productType = "com.apple.product-type.app-extension";"#))
        let allowed: [String: Set<String>] = [
            "SwiftUI": [], "WidgetKit": [], "Foundation": ["WatchPieceWords.swift"], "FernletDomainCore": ["SproutStates.swift"],
            "AppIntents": ["WaterPiece.swift", "WatchControls.swift"],
            // When the Smart Stack may bring Breathe up: a date alone, which needs no permission.
            "RelevanceKit": ["WatchPieceTimeline.swift"],
        ]
        let sources = try Self.sources(in: Self.widgetRoot)
        for (path, source) in sources {
            let file = String(path.dropFirst(Self.widgetRoot.count + 1))
            for module in source.components(separatedBy: "\n").compactMap(Self.importedModule) {
                let files = allowed[module]
                #expect(files != nil, "\(file) imports \(module), which the watch's widgets have no place for")
                #expect(files?.isEmpty != false || files?.contains(file) == true, "\(file) imports \(module)")
            }
            for token in ["URLSession", "URLRequest", "NWConnection", "FileManager", "UserDefaults", "containerURL(", "Logger",
                          "HKHealthStore", "CLLocation", "WCSession", "openURL", "NotificationCenter"] {
                #expect(!source.contains(token), "\(file) names \(token)")
            }
        }
        let data = try Data(contentsOf: RepoRoot.url(Self.widgetRoot + "/FernletWatchWidgets.entitlements"))
        let entitlements = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(entitlements.keys.filter { !$0.hasPrefix("com.apple.security.hardened-process") } == ["com.apple.security.application-groups"])
        #expect(entitlements["com.apple.security.application-groups"] as? [String] == ["group.MBO.Fernlet.watchkitapp"])
    }

    /// What never goes on a face (the owner, 2026-12-19 and pick A): nothing the widgets compile names one of these. The one
    /// feeling the painter's own notes speak of is in a comment, which ``sources(in:)`` drops.
    @Test func nothingPrivateIsNamedByTheWidgets() throws {
        var sources = try Self.sources(in: Self.widgetRoot)
        let app = try Self.sources()
        for file in ["WatchPieces.swift", "WatchPieceIntents.swift", "WatchDoor.swift", "WatchNextWorkout.swift", "WatchShared.swift"] {
            let source: String = try #require(app[Self.root + "/" + file], "\(file) moved")
            sources[file] = source
        }
        let banned = ["score", "heartrate", "calor", "protein", "carbs", "macro", "weight", "cycle", "period", "intimacy", "journal",
                      "friend", "emotion", "hungry", "thirsty", "feeling"]
        for (path, source) in sources {
            // The one approved sentence with "feeling" in it.
            let read = source.lowercased().replacingOccurrences(of: "isn’t feeling well", with: "")
                .replacingOccurrences(of: ".fontweight", with: "")
            for word in banned { #expect(!read.contains(word), "\(path) names \(word)") }
        }
        let words = try RepoRoot.source(Self.widgetRoot + "/Localizable.xcstrings").lowercased()
        for word in ["calor", "score", "heart", "cycle", "journal", "hungry", "thirsty"] { #expect(!words.contains(word), "the catalog says \(word)") }
    }

    /// Sprout and its words are marked private wherever they are drawn, and the pieces that say nothing about the person keep
    /// themselves on show ("Follow watch setting", the owner, 2026-12-22).
    @Test func onlySproutIsPrivate() throws {
        let sources = try Self.sources(in: Self.widgetRoot)
        let sprout = try #require(sources[Self.widgetRoot + "/SproutPiece.swift"])
        #expect(sprout.components(separatedBy: ".privacySensitive()").count == 4, "the picture, the line and the corner word")
        #expect(sprout.contains(".opacity(isHidden ? 0 : 1)") && !sprout.contains(".staysOnShow()"))
        for file in ["WaterPiece", "WorkoutPiece", "BreathePiece"] {
            let source = try #require(sources[Self.widgetRoot + "/\(file).swift"])
            #expect(source.components(separatedBy: ".staysOnShow()").count == 2 && !source.contains("privacySensitive"), "\(file)")
        }
        for (path, source) in sources {
            #expect(!source.contains("privacySensitive(false)"), "\(path) would show the stand-in's number")
            // Only the words of the one line on a face's edge stay readable in the stand-in, and never Sprout's.
            let isLook = path.hasSuffix("/WatchPieceLook.swift")
            #expect(source.components(separatedBy: "unredacted").count == (isLook ? 2 : 1), "\(path)")
            let isOpen = ["WaterPiece", "WorkoutPiece", "BreathePiece"].contains { path.hasSuffix("/\($0).swift") }
            #expect(source.components(separatedBy: ".readableStandIn()").count == (isOpen ? 2 : 1), "\(path)")
        }
        let water = try #require(sources[Self.widgetRoot + "/WaterPiece.swift"])
        #expect(water.contains("Text(verbatim: WatchPieceWords.water).readableStandIn()"), "the title alone, never a count")
        let timeline = try #require(sources[Self.widgetRoot + "/WatchPieceTimeline.swift"])
        #expect(timeline.contains("func placeholder(in context: Context) -> WatchPieceEntry { .unknown(at: Date()) }"))
    }

    /// Going back to the start needs no iPhone (step 10b, pick G): its rules know of no message, no piece of the map and no
    /// file, and what it follows is kept with the run's own line alone.
    @Test func theWayBackStaysOnTheWatch() throws {
        let sources = try Self.sources()
        let rules = try #require(sources[Self.root + "/WatchWayBack.swift"])
        for token in ["WatchLink.", "WatchMapPiece", "WatchMapArea", "FileManager", "Logger", "Codable"] {
            #expect(!rules.contains(token), "the way back names \(token)")
        }
        #expect(Set(sources.filter { $0.value.contains("WatchWayBack(points:") }.keys) == [Self.root + "/WatchRouteLine.swift"])
        let link = try #require(sources[Self.root + "/WatchLink.swift"])
        #expect(!link.contains("WayBack") && !link.contains("followedBack"))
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
        // Apple Health, for the workout session alone, and the watch's own App Group, which it shares with its widgets
        // (step 11); nothing else. Never the iPhone's group, which holds what does not belong on a wrist.
        #expect(Set(others) == ["com.apple.developer.healthkit", "com.apple.security.application-groups"], "the watch app asks for \(others.sorted())")
        let group = "group.MBO.Fernlet.watchkitapp"
        #expect(entitlements["com.apple.security.application-groups"] as? [String] == [group])
        #expect(try RepoRoot.source(Self.root + "/WatchWater.swift").contains("static let id = \"\(group)\""))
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

    /// The watch build check reads the build's output and fails on any warning, since the compiler keeps some main-actor
    /// slips at a warning whatever the flags say. It builds from scratch unless the last run passed: a second build
    /// prints no warning for a file it does not compile again.
    @Test func theWatchBuildFailsOnAWarningTheFlagsLeave() throws {
        typealias Reader = ProximityPlatformBoundaryTests
        let check = try RepoRoot.source("Scripts/watchos-build-check.sh")
        let command = try #require(Reader.xcodebuildBuildCommands(in: check).first)
        #expect(Reader.carries(#"2>&1 | tee "$LOG""#, in: command), "the build's output is not kept to be read")
        let lines = Reader.runLines(of: check)
        #expect(lines.contains("set -o pipefail"), "without pipefail, tee's exit hides a failed build")
        // In this order: forget the last pass, build, read the output, fail on what is left, and only then mark a pass.
        let steps = [
            #"[ -f "$PASSED" ] || rm -rf "$DERIVED/Build""#, #"rm -f "$PASSED""#, "CODE=$?",
            #"WARNINGS="$(grep -a 'warning:' "$LOG" | grep -aEv "$APP_INTENTS_NOTICE" | grep -aEv '^ *\|.*- warning:' | sort -u)""#,
            #"if [ -n "$WARNINGS" ]; then"#, #"printf '%s\n' "$WARNINGS""#, #"touch "$PASSED""#,
        ]
        let places = steps.map { lines.firstIndex(of: $0) }
        let missing = zip(steps, places).filter { $0.1 == nil }.map(\.0)
        #expect(missing.isEmpty, "Scripts/watchos-build-check.sh no longer runs \(missing)")
        #expect(places.compactMap(\.self) == places.compactMap(\.self).sorted(), "its steps run out of order")
        // The one line left out is the App Intents tool's, named in full.
        let notice = #"APP_INTENTS_NOTICE='appintentsmetadataprocessor\[[0-9:]+\] warning: Metadata extraction skipped, "#
            + #"no AppIntents\.framework dependency found$'"#
        #expect(lines.contains(notice), "the warning left out is no longer the App Intents notice alone")

        let selfTest = try RepoRoot.source("Scripts/watchos-build-selftest.sh")
        for leg in ["App/FernletWatch/__WatchOSBuildSelfTestSlip.swift",
                    "nonisolated func watchOSBuildSelfTestSlip() -> Int { WatchOSBuildSelfTestHome.number() }",
                    "__WatchOSBuildSelfTestSlip.swift:.* warning: call to main actor-isolated"] {
            #expect(selfTest.contains(leg), "the self-test lost \(leg)")
        }
        let captures = Reader.runLines(of: selfTest).count { $0 == #"OUT="$(Scripts/watchos-build-check.sh 2>&1)""# }
        #expect(captures == 2, "the self-test runs the check on \(captures) planted probes, not two")
    }

    // MARK: Readers

    /// The Swift files `folder` lends to `target`, in the project's order.
    private static func shared(from folder: String, with target: String) throws -> [String] {
        let opener = "/* Exceptions for \"\(folder)\" folder in \"\(target)\" target */ = {"
        let project = try RepoRoot.source(projectPath)
        let block = try #require(project.components(separatedBy: opener).dropFirst().first?.components(separatedBy: ");").first)
        return block.components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \t,\"")) }.filter { $0.hasSuffix(".swift") }
    }

    /// Every Swift file of the watch app, or of its widgets, comments dropped, by path.
    private static func sources(in root: String = WatchBoundaryTests.root) throws -> [String: String] {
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
