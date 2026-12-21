import CoreLocation
import Foundation

/// What Fernlet on the watch may know of where the person is.
enum WatchLocationAccess: Equatable {
    /// watchOS hasn't asked yet.
    case notAsked
    /// Location is off, for Fernlet or for the watch.
    case off
    /// Only approximate location is allowed: no reading would join a line.
    case approximate
    /// Precise location, while Fernlet is in use.
    case precise
}

/// The Apple Watch app's one file that reads location (watch plan step 10, 2026-12-21; `WatchBoundaryTests`,
/// `MapAndLocationConfinementBoundaryTests`). Its readings leave it as plain ``RouteReading``s; no CoreLocation type does.
///
/// - **Asked** at the first tap on Run, Walk or Ride (pick B): watchOS shows its own question, once, with the watch's
///   `NSLocationWhenInUseUsageDescription`. Only "while in use": nothing is read in the background but a run outdoors.
/// - **Read** only while a guided run outdoors is on its measured parts (``follow(recording:)``), with the fitness
///   activity type and the best accuracy. Background updates are allowed only then: the workout session keeps the app
///   running with the wrist down (pick I), and the SDK requires `location` in `WKBackgroundModes` before
///   `allowsBackgroundLocationUpdates` may be set.
///
/// CoreLocation calls the delegate on the main thread, the one the manager was made on; the delegate methods are
/// `nonisolated` and hop to the main actor.
final class WatchLocation: NSObject {
    /// Told each reading, on the main actor.
    var onReading: ((RouteReading) -> Void)?
    /// Made on first use, so a watch that never runs outdoors never touches location.
    private lazy var manager: CLLocationManager = {
        let made = CLLocationManager()
        made.delegate = self
        made.activityType = .fitness
        made.desiredAccuracy = kCLLocationAccuracyBest
        made.distanceFilter = kCLDistanceFilterNone
        return made
    }()
    /// Whether a run wants readings now.
    private var wantsReadings = false
    /// Whether updates are on.
    private var isUpdating = false
    /// Those waiting for watchOS's question to be answered.
    private var waiting: [CheckedContinuation<WatchLocationAccess, Never>] = []

    /// What Fernlet may read now.
    var access: WatchLocationAccess {
        Self.access(status: manager.authorizationStatus, precise: manager.accuracyAuthorization == .fullAccuracy)
    }

    /// Asks watchOS once, when it never has, and says what Fernlet may read after the answer.
    func ask() async -> WatchLocationAccess {
        guard manager.authorizationStatus == .notDetermined else { return access }
        return await withCheckedContinuation { continuation in
            waiting.append(continuation)
            manager.requestWhenInUseAuthorization()
        }
    }

    /// Reads location while `recording`, and stops when not. Called after every change of the run.
    func follow(recording: Bool) {
        wantsReadings = recording
        apply()
    }

    /// Starts or stops updates as wanted and allowed.
    private func apply() {
        let start = wantsReadings && access != .notAsked && access != .off
        guard start != isUpdating else { return }
        isUpdating = start
        if start {
            manager.allowsBackgroundLocationUpdates = true
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
            manager.allowsBackgroundLocationUpdates = false
        }
    }

    private func authorizationChanged() {
        guard manager.authorizationStatus != .notDetermined else { return }
        let answered = waiting
        waiting = []
        for continuation in answered { continuation.resume(returning: access) }
        apply()
    }

    /// What `status` and `precise` let Fernlet read.
    private nonisolated static func access(status: CLAuthorizationStatus, precise: Bool) -> WatchLocationAccess {
        switch status {
        case .notDetermined: .notAsked
        case .authorizedWhenInUse, .authorizedAlways: precise ? .precise : .approximate
        default: .off
        }
    }

    /// A reading in plain values: an accuracy CoreLocation marks invalid is no accuracy at all, and a negative speed
    /// is none.
    private nonisolated static func reading(_ location: CLLocation, precise: Bool) -> RouteReading {
        RouteReading(point: GeoPoint(location.coordinate.latitude, location.coordinate.longitude),
                     accuracy: location.horizontalAccuracy >= 0 ? location.horizontalAccuracy : .infinity,
                     at: location.timestamp, isPrecise: precise, speed: location.speed >= 0 ? location.speed : nil,
                     altitude: location.altitude, verticalAccuracy: location.verticalAccuracy)
    }
}

extension WatchLocation: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.authorizationChanged() } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let precise = manager.accuracyAuthorization == .fullAccuracy
        let readings = locations.map { Self.reading($0, precise: precise) }
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                for reading in readings { self.onReading?(reading) }
            }
        }
    }
}
