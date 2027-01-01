import Foundation
import SwiftUI
import WorldMapStore

/// Whether the person stands on high ground, so Home's map may zoom out farther, as at an airport but only while the fog still
/// draws (the owner, 2026-12-31; `HighGround` holds the rule and its numbers, ``WorldAirportZoom`` the distance).
///
/// It asks the reading's own altitude and the land files on the phone (`WorldHeightField`), so with none it is never high
/// ground, nor with ``WorldHeightsFeature`` off or in a decoy. It widens the zoom and does nothing else: no fog clears, and
/// nothing is stored, logged or sent.
@MainActor
@Observable
final class WorldHillZoom {
    /// One reading to weigh: where, how high, and how sure.
    struct Reading: Equatable, Sendable {
        let point: GeoPoint
        let altitude: Double?
        let verticalAccuracy: Double?
    }

    /// Whether the person stands on high ground.
    private(set) var isHigh = false
    /// The latitude the distance is worked out at, here and at an airport: the last reading's, to the next whole degree from
    /// the equator, so walking about changes nothing. Nil before the first.
    private(set) var latitude: Double?
    /// The map's height on screen, in points; 0 until it is measured.
    var mapHeight = 0.0
    @ObservationIgnored private var ground = HighGround()

    /// How far out the fog still draws where the person is, in metres, on high ground or not.
    var fogFarthest: Double {
        WorldAirportZoom.fogFarthest(latitude: latitude, mapHeight: mapHeight)
    }

    /// Weighs `reading` over `field`'s ground, averaged off the main actor; with no field (the feature off, a decoy) nothing
    /// is high ground. A reading a newer one has overtaken is dropped. Its ``latitude`` is kept either way: an airport needs
    /// no land file.
    func weigh(_ reading: Reading, over field: WorldHeightField?) async {
        let degree = reading.point.latitude.rounded(.awayFromZero)
        if latitude != degree, degree.isFinite { latitude = degree }
        guard let field else { return forget() }
        var mean: Double?
        if HighGround.trusted(altitude: reading.altitude, verticalAccuracy: reading.verticalAccuracy) != nil {
            mean = await Task.detached(priority: .utility) { field.meanHeight(around: reading.point, radius: HighGround.groundRadius) }.value
        }
        guard !Task.isCancelled else { return }
        ground.read(at: reading.point, altitude: reading.altitude, verticalAccuracy: reading.verticalAccuracy, meanGround: mean)
        show()
    }

    /// Forgets the ground read so far: not high ground.
    func forget() {
        ground = HighGround()
        show()
    }

    /// Tells the map, only when the answer changed.
    private func show() {
        if isHigh != ground.isHigh { isHigh = ground.isHigh }
    }

    /// The heights `store`'s ground is averaged from: nil with ``WorldHeightsFeature`` off and in a decoy.
    static func field(_ store: FernletStore) -> WorldHeightField? {
        guard WorldHeightsFeature.isOn, !store.duressSessionActive, !store.worldFog.atlas.mapLand.isEmpty else { return nil }
        return store.worldFog.atlas.heightField
    }
}

/// Hands each new reading to ``WorldHillZoom`` while Home is in front. A modifier of its own, so a reading redraws no map.
struct WorldHillZoomReader: ViewModifier {
    let store: FernletStore
    let hill: WorldHillZoom
    /// Whether Home is in front and the app active; while it is not, the last answer stays.
    let isFrontmost: Bool

    /// What a new weighing waits for: a new reading, land files that came or went, a decoy that began or ended.
    private struct Ask: Equatable {
        let reading: WorldHillZoom.Reading?
        let landChange: Int
        let isDecoy: Bool
        let isFrontmost: Bool
    }

    /// The latest reading, or a DEBUG screenshot's own.
    private var reading: WorldHillZoom.Reading? {
        if let place = UITestSupport.homeMapPlace, let altitude = UITestSupport.homeAltitude {
            return .init(point: place, altitude: altitude, verticalAccuracy: 5)
        }
        return store.worldLocation.latest.map { .init(point: $0.point, altitude: $0.altitude, verticalAccuracy: $0.verticalAccuracy) }
    }

    func body(content: Content) -> some View {
        let ask = Ask(reading: reading, landChange: store.worldFog.atlas.mapLandChange, isDecoy: store.duressSessionActive, isFrontmost: isFrontmost)
        content.task(id: ask) {
            guard !ask.isDecoy else { return hill.forget() }
            guard ask.isFrontmost, let reading = ask.reading else { return }
            await hill.weigh(reading, over: WorldHillZoom.field(store))
        }
    }
}
