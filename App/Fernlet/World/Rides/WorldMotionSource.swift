import CoreMotion
import FernletFoundation
import Foundation
import os
import QuartzCore

/// The person's Motion & Fitness answer, as the World map reads it.
nonisolated enum WorldMotionPermission: Equatable, Sendable {
    /// Not asked yet.
    case notAsked
    /// Declined, or restricted on this phone.
    case denied
    case allowed
    /// This iPhone has no motion coprocessor activity.
    case unavailable
}

/// Where motion activity comes from: CoreMotion on the phone, a scripted stream in tests.
@MainActor
protocol WorldMotionReading: AnyObject {
    /// The person's answer now.
    var permission: WorldMotionPermission { get }
    /// Asks for Motion & Fitness (iOS asks on the first query); whether it is allowed afterwards.
    func requestAccess() async -> Bool
    /// The activity samples from `start` to `end`, oldest first; empty without permission.
    func samples(from start: Date, to end: Date) async -> [WorldMotionSample]
}

/// The motion coprocessor's activity for car and bike detection (round 7). **The only file in the app
/// that imports CoreMotion** (`MapAndLocationConfinementBoundaryTests`), which also holds the step cadence for
/// Sprout's hops (``WorldStepCadence``). Asked only when "Log my bike rides" or background mapping is turned on;
/// the samples are handed on as plain values and never kept.
@MainActor
final class WorldMotionSource: WorldMotionReading {
    private let manager = CMMotionActivityManager()

    /// The person's answer now; unavailable on a phone without the coprocessor's activity, or in a build
    /// whose Info.plist lacks `NSMotionUsageDescription` (querying without it would trap).
    var permission: WorldMotionPermission {
        guard WorldLocationSource.declares(Self.usageKey), CMMotionActivityManager.isActivityAvailable() else {
            return .unavailable
        }
        return Self.permission(for: CMMotionActivityManager.authorizationStatus())
    }

    func requestAccess() async -> Bool {
        guard permission == .notAsked || permission == .allowed else { return false }
        // iOS shows its Motion & Fitness prompt on the first query; a one-second look-back is enough to ask.
        let now = Date()
        _ = await query(from: now.addingTimeInterval(-1), to: now)
        return permission == .allowed
    }

    func samples(from start: Date, to end: Date) async -> [WorldMotionSample] {
        guard permission == .allowed, start < end else { return [] }
        return await query(from: start, to: end)
    }

    /// The activity between `start` and `end` as plain samples (empty on any error).
    private func query(from start: Date, to end: Date) async -> [WorldMotionSample] {
        await withCheckedContinuation { continuation in
            manager.queryActivityStarting(from: start, to: end, to: .main) { activities, error in
                if error != nil { FernletAuditLog.log("worldMap.motion.queryFailed") }
                continuation.resume(returning: Self.samples(from: activities ?? []))
            }
        }
    }

    /// CoreMotion activities as plain samples, oldest first (at most ``maxSamples``, the newest).
    nonisolated static func samples(from activities: [CMMotionActivity]) -> [WorldMotionSample] {
        activities.suffix(maxSamples).map { activity in
            WorldMotionSample(kind: kind(of: activity), isConfident: activity.confidence != .low, at: activity.startDate)
        }
    }

    /// The Info.plist key iOS's Motion & Fitness prompt reads (a frozen token).
    nonisolated static let usageKey = "NSMotionUsageDescription"

    /// The most samples one query hands on (a bound; a day of activity is far fewer).
    nonisolated static let maxSamples = 2_000

    /// One activity's kind, the most specific first.
    nonisolated static func kind(of activity: CMMotionActivity) -> WorldMotionKind {
        if activity.automotive { return .automotive }
        if activity.cycling { return .cycling }
        if activity.running { return .running }
        if activity.walking { return .walking }
        if activity.stationary { return .stationary }
        return .unknown
    }

    /// The World map's reading of a CoreMotion status.
    nonisolated static func permission(for status: CMAuthorizationStatus) -> WorldMotionPermission {
        switch status {
        case .notDetermined: .notAsked
        case .authorized: .allowed
        default: .denied
        }
    }
}

/// Where the step cadence for Sprout's hops comes from: the phone's step counter, a scripted one in tests.
@MainActor
protocol WorldStepCadenceReading: AnyObject {
    /// Starts counting, if Motion & Fitness is already allowed (it never asks).
    func start()
    /// Stops counting and forgets the last count.
    func stop()
    /// Steps a second as of `now`: nil with Motion off or unavailable (Sprout leaps), zero without a fresh count.
    func stepsPerSecond(at now: CFTimeInterval) -> Double?
}

/// The step counter's cadence while Sprout hops along a walk or a run on Home's map (owner 2026-11-30, picks B + C:
/// "Use the step hops when motion is on"). Counted only while Home's map is in front and the person is on foot, and
/// only with Motion & Fitness already allowed: it never asks. Only the latest cadence is held, in memory, for
/// ``WorldFootHopper``; nothing is kept or sent.
@MainActor
final class WorldStepCadence: WorldStepCadenceReading {
    /// How long a count stays fresh, in seconds (the counter reports every few seconds while the person moves).
    static let freshSeconds = 6.0
    private let pedometer = CMPedometer()
    private var isCounting = false
    /// The latest count: steps a second, and when it came (media time). Behind a lock, as the counter reports on
    /// its own queue.
    private let latest = OSAllocatedUnfairLock<CadenceCount?>(initialState: nil)

    /// One count from the step counter.
    struct CadenceCount: Sendable {
        let stepsPerSecond: Double
        let at: CFTimeInterval
    }

    /// Whether the step counter may be read: declared, available on this phone, and already allowed.
    var isAllowed: Bool {
        WorldLocationSource.declares(WorldMotionSource.usageKey) && CMPedometer.isCadenceAvailable()
            && CMPedometer.authorizationStatus() == .authorized
    }

    func start() {
        guard !isCounting, isAllowed else { return }
        isCounting = true
        let latest = latest
        pedometer.startUpdates(from: Date()) { @Sendable data, error in
            if error != nil { FernletAuditLog.log("worldMap.stepCadence.failed") }
            guard let cadence = data?.currentCadence?.doubleValue, cadence.isFinite, cadence >= 0 else { return }
            let count = CadenceCount(stepsPerSecond: cadence, at: CACurrentMediaTime())
            latest.withLock { $0 = count }
        }
    }

    func stop() {
        guard isCounting else { return }
        pedometer.stopUpdates()
        isCounting = false
        latest.withLock { $0 = nil }
    }

    func stepsPerSecond(at now: CFTimeInterval) -> Double? {
        guard isAllowed else { return nil }
        guard isCounting, let count = latest.withLock({ $0 }), now - count.at <= Self.freshSeconds else { return 0 }
        return count.stepsPerSecond
    }
}
