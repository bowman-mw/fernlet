import Foundation
import Testing

/// The map and location confinement wall (World build, branch `world-ui`; World app plan step 1a).
///
/// The World Home is a live map, so two Apple frameworks that touch where someone is now ship in the
/// app. Each is held to an exact list of files:
/// - **MapKit** (and SwiftUI's `_MapKit_SwiftUI`) only in `AppleMutedBaseMap.swift`, the phase-1 base map
///   behind the map seam. Everything else draws from plain `GeoPoint`s and the `MapViewport` the base map
///   reports, which is what lets phase 2 swap in MapLibre, and what keeps Apple's map service to one
///   documented destination (`Docs/No-Tracking-Wall.md` §4a, "Apple Maps (MapKit)"). On the Apple Watch, only in
///   `WatchMapStreets.swift` (watch plan step 10b).
/// - **CoreLocation** (and `CoreLocationUI`, and `WeatherKit`, whose API carries `CLLocation`) only in
///   `WeatherKitService.swift`, where weather has always asked for a coarse fix, and
///   `WorldLocationSource.swift`, the World map's location (plan step 5a), whose readings leave the file as
///   plain `GeoPoint`s.
/// - **CoreMotion** only in `WorldMotionSource.swift` (round 7, car and bike detection), read only while "Log
///   my bike rides" or background mapping is on; its activity leaves the file as plain `WorldMotionSample`s and is never kept.
///   The same file holds the step cadence for Sprout's hops (2026-11-30): counted only while Home's map is in front
///   and the person is on foot, with Motion already allowed; only the latest cadence, in memory.
///
/// The watch build's planned MapKit route card (`WorkoutRouteMapView.swift`) and GPS recorder join these
/// lists when main is merged into `world-ui`. A stale entry (a listed file that no longer imports the
/// framework) fails too, so the lists can only describe the tree as it is.
struct MapAndLocationConfinementBoundaryTests {

    /// The five shipping Swift roots.
    static let shippingRoots = [
        "App/Fernlet", "App/FernletWidgets", "App/FernletShareExtension",
        "App/FernletMessagesExtension", "App/FernletFoodDownloader", "App/FernletWatch", "App/FernletWatchWidgets", "FernletKit/Sources",
    ]

    /// Modules that draw or query Apple's map.
    static let mapModules: Set<String> = ["MapKit", "_MapKit_SwiftUI"]
    /// Modules that read location (WeatherKit's API takes a `CLLocation`).
    static let locationModules: Set<String> = ["CoreLocation", "CoreLocationUI", "WeatherKit"]

    /// Modules that read the motion coprocessor.
    static let motionModules: Set<String> = ["CoreMotion"]

    /// The only files that may import a map module.
    static let mapFiles: Set<String> = [
        "App/Fernlet/World/Map/AppleMutedBaseMap.swift",
        // The Apple Watch's streets (watch plan step 10b), placed by a plain `WatchMapCamera`.
        "App/FernletWatch/WatchMapStreets.swift",
    ]
    /// The only files that may import a location module.
    static let locationFiles: Set<String> = [
        "FernletKit/Sources/AppServices/WeatherKitService.swift",
        "App/Fernlet/World/WorldLocationSource.swift",
        // The Apple Watch's location for a guided run outdoors (watch plan step 10) and the map on its screen (step
        // 10b): plain `RouteReading`s and degrees leave it.
        "App/FernletWatch/WatchLocation.swift",
    ]

    @Test func mapKitIsConfinedToTheAppleBaseMap() throws {
        let importers = try Self.files(importingAnyOf: Self.mapModules)
        #expect(importers == Self.mapFiles, "MapKit importers drifted: \(importers.sorted())")
    }

    @Test func locationIsConfinedToItsListedFiles() throws {
        let importers = try Self.files(importingAnyOf: Self.locationModules)
        #expect(importers == Self.locationFiles, "location importers drifted: \(importers.sorted())")
    }

    @Test func motionIsConfinedToTheRideMotionSource() throws {
        let importers = try Self.files(importingAnyOf: Self.motionModules)
        #expect(importers == ["App/Fernlet/World/Rides/WorldMotionSource.swift"], "CoreMotion importers drifted: \(importers.sorted())")
    }

    /// The matcher fires on a planted import of each kind, so the wall cannot pass by reading nothing.
    @Test func plantedImportsAreSeen() {
        let planted = "import SwiftUI\n@preconcurrency import MapKit\nimport CoreLocation\nimport CoreMotion\n"
        let modules = S3BoundaryTests.importedModules(in: planted)
        #expect(!modules.isDisjoint(with: Self.mapModules))
        #expect(!modules.isDisjoint(with: Self.locationModules))
        #expect(!modules.isDisjoint(with: Self.motionModules))
    }

    // MARK: - Helpers

    /// Repo-relative paths of every shipping Swift file that imports one of `modules`. Fails when the
    /// walk reads too few files to be the real tree.
    static func files(importingAnyOf modules: Set<String>) throws -> Set<String> {
        var found: Set<String> = []
        var scanned = 0
        for relative in shippingRoots {
            let rootURL = RepoRoot.url.appendingPathComponent(relative)
            let base = rootURL.standardizedFileURL.path
            guard let walker = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("cannot walk \(relative)")
                continue
            }
            for case let url as URL in walker where url.pathExtension == "swift" {
                scanned += 1
                let source = try String(contentsOf: url, encoding: .utf8)
                guard !S3BoundaryTests.importedModules(in: source).isDisjoint(with: modules) else { continue }
                found.insert(relative + String(url.standardizedFileURL.path.dropFirst(base.count)))
            }
        }
        #expect(scanned > 500, "scanned only \(scanned) shipping Swift files; a root moved")
        return found
    }
}
