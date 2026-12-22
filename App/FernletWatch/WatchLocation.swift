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
/// - **Asked** the first time Fernlet opens on the watch (step 10b, pick L), or at the first tap on Run, Walk or Ride for
///   someone never asked (step 10, pick B): watchOS shows its own question, once, with the watch's
///   `NSLocationWhenInUseUsageDescription`. Only "while in use": nothing is read in the background but a run outdoors.
/// - **Read** while a guided run outdoors is on its measured parts, or goes back to its start (step 10b, pick G;
///   ``follow(recording:)``), with the fitness activity type and the best accuracy. Background updates are allowed only
///   then: the workout session keeps the app running with the wrist down (pick I), and the SDK requires `location` in
///   `WKBackgroundModes` before `allowsBackgroundLocationUpdates` may be set.
/// - **Read** also while the map is on screen (``showMap(_:)``, step 10b), without background updates, together with the
///   compass where the watch has one. Those readings only say where the person is: whether one joins a line is the
///   keeper's to decide (``isRecording``).
///
/// CoreLocation calls the delegate on the main thread, the one the manager was made on; the delegate methods are
/// `nonisolated` and hop to the main actor.
final class WatchLocation: NSObject {
    /// Told each reading, on the main actor.
    var onReading: ((RouteReading) -> Void)?
    /// Told which way the pointer looks, in degrees from north, or nil when nothing says (``WatchMapHolder/heading(compass:compassAccuracy:course:speed:)``).
    var onHeading: ((Double?) -> Void)?
    /// Told what Fernlet may read, whenever watchOS says it changed.
    var onAccess: ((WatchLocationAccess) -> Void)?
    /// Made on first use.
    private lazy var manager: CLLocationManager = {
        let made = CLLocationManager()
        made.delegate = self
        made.activityType = .fitness
        made.desiredAccuracy = kCLLocationAccuracyBest
        made.distanceFilter = kCLDistanceFilterNone
        return made
    }()
    /// Whether a run outdoors wants readings now, with the wrist down too. Only then may a reading join its line.
    private(set) var isRecording = false
    /// Whether the map is on screen and wants readings and the compass.
    private var showsMap = false
    /// The compass's latest word: degrees from north, and how sure it is (negative: not at all).
    private var compass: (degrees: Double, accuracy: Double)?
    /// The latest direction of movement and speed.
    private var movement: (course: Double, speed: Double)?
    /// The compass is heard again after a turn of this many degrees.
    private static let headingStep = 5.0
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
        guard recording || isRecording else { return }
        isRecording = recording
        apply()
    }

    /// Reads location and the compass while the map is on screen, and stops when it leaves.
    func showMap(_ shown: Bool) {
        guard shown != showsMap else { return }
        showsMap = shown
        apply()
    }

    /// Starts or stops updates as wanted and allowed. Background updates are for a run being recorded, never for the map.
    private func apply() {
        let isAllowed = access == .precise || access == .approximate
        let start = (isRecording || showsMap) && isAllowed
        if isRecording && isAllowed {
            manager.allowsBackgroundLocationUpdates = true
        } else {
            manager.allowsBackgroundLocationUpdates = false
        }
        if start != isUpdating {
            isUpdating = start
            if start { manager.startUpdatingLocation() } else { manager.stopUpdatingLocation() }
        }
        followCompass(showsMap && isAllowed)
    }

    /// Whether the compass is on.
    private var isCompassOn = false

    private func followCompass(_ on: Bool) {
        guard on != isCompassOn else { return }
        isCompassOn = on
        if on, CLLocationManager.headingAvailable() {
            manager.headingFilter = Self.headingStep
            manager.startUpdatingHeading()
        } else if !on {
            manager.stopUpdatingHeading()
            compass = nil
            movement = nil
            sayHeading()
        }
    }

    private func sayHeading() {
        onHeading?(WatchMapHolder.heading(compass: compass?.degrees, compassAccuracy: compass?.accuracy ?? -1,
                                          course: movement?.course, speed: movement?.speed))
    }

    private func heard(_ readings: [RouteReading], movement latest: (course: Double, speed: Double)?) {
        for reading in readings { onReading?(reading) }
        guard isCompassOn else { return }
        movement = latest
        sayHeading()
    }

    private func turned(to degrees: Double, accuracy: Double) {
        guard isCompassOn else { return }
        compass = (degrees, accuracy)
        sayHeading()
    }

    private func authorizationChanged() {
        onAccess?(access)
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
        let movement = locations.last.map { (course: $0.course, speed: $0.speed) }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.heard(readings, movement: movement) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        // True north needs a position; without one, magnetic north is near enough for a pointer.
        let degrees = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        let accuracy = newHeading.headingAccuracy
        DispatchQueue.main.async { MainActor.assumeIsolated { self.turned(to: degrees, accuracy: accuracy) } }
    }
}
