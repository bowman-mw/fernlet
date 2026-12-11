import CoreLocation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The locked launch (owner 2026-11-09, "Fix it next"): when iOS relaunches a closed Fernlet with the phone locked, the
/// store can't load, so the map's location starts before it from background mapping's marker, buffers what it lifts,
/// and hands over to the store once the phone unlocks; the refused load retries at the unlock by itself.
@MainActor
struct WorldLockedLaunchTests {
    private static let here = GeoPoint(45.5205, -122.6255)
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)

    /// A fresh folder for a marker.
    private static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("WorldLockedLaunchTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The marker is an empty file, never backed up, that comes and goes with the switch; setting it twice is fine.
    @Test func theMarkerFollowsTheSwitch() throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(!WorldMapPreferences.backgroundMappingMarked(in: folder))
        WorldMapPreferences.setBackgroundMarker(true, in: folder)
        WorldMapPreferences.setBackgroundMarker(true, in: folder)
        #expect(WorldMapPreferences.backgroundMappingMarked(in: folder))
        let url = try #require(WorldMapPreferences.backgroundMarkerURL(in: folder))
        #expect(try Data(contentsOf: url).isEmpty)
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        WorldMapPreferences.setBackgroundMarker(false, in: folder)
        #expect(!WorldMapPreferences.backgroundMappingMarked(in: folder))
        #expect(WorldMapPreferences.backgroundMarkerName == "WorldMapBackground.on")
    }

    /// With the marker, the source starts once, its car book learns nothing, and the store takes it over once.
    @Test func theHolderStartsOnceAndHandsOverOnce() {
        let marker = MarkerFlag()
        let vault = WorldMapVault.ephemeral()
        let holder = WorldLockedMappingHolder(isMarked: { marker.isOn }, vault: { vault })
        #expect(holder.start() == nil, "no marker")
        marker.isOn = true
        let started = holder.start()
        #expect(started != nil && holder.start() === started)
        #expect(started?.cars.isDecoy == true, "the car book learns nothing before the store")
        #expect(holder.handOver() === started && holder.source == nil && holder.handOver() == nil)
    }

    @Test func anEarlyLocationUpdateStartsListeningBeforeTheStoreLoads() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let holder = WorldLockedMappingHolder(isMarked: { true }, vault: { vault })
        let source = try #require(holder.start())
        source.answer(status: .authorizedAlways, accuracy: .fullAccuracy)
        #expect(!source.isListening)
        source.deliver(WorldFix(point: Self.here, accuracy: 8, at: Date(), isPrecise: true, speed: 15))
        #expect(source.isListening == WorldLocationSource.declaresBackgroundLocation)
        #expect(holder.handOver() === source)
        source.answer(status: .denied, accuracy: .reducedAccuracy)
    }

    /// A reading the early source hears goes into the locked-phone buffer, and the store's fog keeper finds it at its
    /// load.
    @Test func whatTheEarlySourceLiftsWaitsInTheBuffer() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let holder = WorldLockedMappingHolder(isMarked: { true }, vault: { vault })
        let source = try #require(holder.start())
        source.deliver(WorldFix(point: Self.here, accuracy: 8, at: Self.now, isPrecise: true, speed: 1))
        let later = WorldFogKeeper(vault: vault, isProtectedDataAvailable: { true })
        later.load()
        #expect(later.visibleCells.contains(MercatorHexGrid.cell(containing: Self.here)))
    }

    /// A ride under way when the early source hands over is checkpointed, and the store's keeper resumes it (F13 4B).
    @Test func theHandOverCheckpointsTheRide() throws {
        let vault = WorldMapVault.ephemeral()
        defer { _ = vault.clearAll() }
        let holder = WorldLockedMappingHolder(isMarked: { true }, vault: { vault })
        let source = try #require(holder.start())
        let start = Date().addingTimeInterval(-120)
        for index in 0..<30 {
            source.deliver(WorldFix(point: Self.here.offset(east: Double(index) * 50, north: 0), accuracy: 8,
                                    at: start.addingTimeInterval(Double(index) * 2), isPrecise: true, speed: 25))
        }
        #expect(try vault.read(.wornTripRide) == nil, "under the checkpoint interval")
        _ = holder.handOver()
        #expect(try vault.read(.wornTripRide) != nil)
        let defaults = try #require(UserDefaults(suiteName: "WorldLockedLaunchTests.\(UUID().uuidString)"))
        defaults.set(true, forKey: WorldMapPreferences.Key.alwaysLowPower)
        let later = WorldFogKeeper(vault: vault, defaults: defaults, isProtectedDataAvailable: { true })
        later.load()
        #expect(later.rideSamples.count > 10, "the store's keeper resumes the ride")
    }

    /// The store takes the early source as its own instead of building a second location manager, and only once.
    @Test func theStoreAdoptsTheEarlySource() throws {
        let marker = try #require(WorldMapPreferences.backgroundMarkerURL())
        let wasMarked = FileManager.default.fileExists(atPath: marker.path)
        WorldMapPreferences.setBackgroundMarker(true)
        defer { if !wasMarked { WorldMapPreferences.setBackgroundMarker(false) } }
        let early = try #require(WorldLockedMapping.shared.start())
        let store = makeTestStore()
        #expect(store.worldLocation === early)
        #expect(WorldLockedMapping.shared.source == nil)
        #expect(makeTestStore().worldLocation !== early, "a second store builds its own")
    }

    /// Only a load the locked phone refused retries at the unlock by itself.
    @Test func onlyALockedRefusalRetriesAtTheUnlock() {
        #expect(FernletStoreLoader.wasRefusedWhileLocked(.failed(ExchangeIntentServiceError.deviceLocked)))
        #expect(!FernletStoreLoader.wasRefusedWhileLocked(.failed(ExchangeIntentServiceError.storeUnavailable)))
        #expect(!FernletStoreLoader.wasRefusedWhileLocked(.preparing))
    }
}

/// Whether a test's marker is there, which the test turns on part-way.
@MainActor
private final class MarkerFlag {
    var isOn = false
}

/// State-map risk `app-launch-loader#0`: a load the phone locked part-way through retries at the
/// unlock like a refused one, instead of waiting on the failure screen's Try again.
@MainActor
struct LaunchLockedMidLoadTests {
    private struct FileReadFailed: Error {}

    @Test func aFailureWhileLockedRetriesAtTheUnlock() {
        let phase = FernletStoreLoader.failurePhase(for: FileReadFailed(), protectedDataAvailable: false)
        #expect(FernletStoreLoader.wasRefusedWhileLocked(phase))
    }

    @Test func aFailureWithTheDataAvailableWaitsForTryAgain() {
        let phase = FernletStoreLoader.failurePhase(for: FileReadFailed(), protectedDataAvailable: true)
        #expect(!FernletStoreLoader.wasRefusedWhileLocked(phase))
        guard case .failed(let error) = phase else { Issue.record("expected .failed"); return }
        #expect(error is FileReadFailed, "the real error reaches the failure screen")
    }

    @Test func theUpFrontRefusalIsKeptAsIs() {
        let phase = FernletStoreLoader.failurePhase(for: ExchangeIntentServiceError.deviceLocked, protectedDataAvailable: false)
        #expect(FernletStoreLoader.wasRefusedWhileLocked(phase))
    }
}
