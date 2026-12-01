import Foundation
import QuartzCore
import SwiftUI
import Testing
import WorldMapStore
@testable import Fernlet

/// Sprout's hops on foot (owner's picks 2026-11-30): with Motion, a small hop on every other step that carries Sprout
/// the person's own distance, and a reading's drift corrected by one more hop of the same kind; without Motion, one
/// leap onto each reading. Each test walks north up a straight path frame by frame at 60 frames a second.
@MainActor
struct WorldFootHopsTests {
    private static let start = GeoPoint(45.5205, -122.6255)
    private static let frame = 1.0 / 60

    /// One frame of Sprout: how far north its feet are and its pose.
    private struct Frame {
        let north: Double
        let pose: WorldHopPose
    }

    /// Frames from `from` to `to` seconds.
    private static func run(_ hops: inout WorldFootHops, from: Double, to: Double) -> [Frame] {
        let count = Int(((to - from) / frame).rounded())
        return (0..<count).compactMap { index in
            hops.advance(to: from + Double(index) * frame).map { Frame(north: $0.point.metres(from: start).north, pose: $0.pose) }
        }
    }

    /// How many hops take off in `frames` (a lift from the ground).
    private static func takeOffs(_ frames: [Frame]) -> Int {
        zip(frames, frames.dropFirst()).filter { $0.pose.lift == 0 && $1.pose.lift > 0 }.count
    }

    /// A walk at 1.4 m/s, 1.8 steps a second, a reading every 7 s (ten metres): a hop about every 1.1 s, two pixels
    /// high, each carrying Sprout about the person's own distance, never back down the path, and Sprout within a
    /// couple of metres of the person at each reading.
    @Test func aWalkWithMotionHopsInStep() {
        var hops = WorldFootHops()
        var all: [Frame] = []
        for reading in 0..<6 {
            let now = Double(reading) * 7
            hops.track(Self.start.offset(east: 0, north: 1.4 * now), pace: 1.4, course: 0, interval: reading == 0 ? nil : 7,
                       cadence: 1.8, now: now)
            let frames = Self.run(&hops, from: now, to: now + 7)
            // The first reading after standing is one hop onto it; from the next on, Sprout has stepped along.
            if reading > 1 { #expect(abs((frames.first?.north ?? 0) - 1.4 * now) < 2.5, "near the person at reading \(reading)") }
            all += frames
        }
        let later = Array(all.dropFirst(7 * 60))
        let count = Self.takeOffs(later)
        #expect(count >= 30 && count <= 40, "about one hop each 1.1 s over 35 s, a correction or two more: \(count)")
        #expect(later.map(\.pose.lift).max() == 2)
        let backwards = zip(later, later.dropFirst()).map { $0.north - $1.north }.max() ?? 0
        #expect(backwards < 0.001, "never a hop back down the path")
        let still = zip(later, later.dropFirst()).filter { abs($1.north - $0.north) < 1e-9 }.count
        #expect(still > later.count / 2, "between hops Sprout stands")
    }

    /// A reading behind Sprout (the dead reckoning ran ahead) holds the next hops instead of hopping back; a reading
    /// ahead brings one extra hop onto it, a step hop like the rest.
    @Test func aReadingCorrectsTheDriftWithAStepHop() {
        var hops = WorldFootHops()
        hops.track(Self.start, pace: 1.4, course: 0, interval: nil, cadence: 1.8, now: 0)
        hops.track(Self.start.offset(east: 0, north: 1), pace: 1.4, course: 0, interval: 1, cadence: 1.8, now: 1)
        _ = Self.run(&hops, from: 1, to: 6)
        let ahead = hops.ground?.metres(from: Self.start).north ?? 0
        hops.track(Self.start.offset(east: 0, north: ahead - 2), pace: 1.4, course: 0, interval: 5, cadence: 1.8, now: 6)
        #expect(hops.queued == nil, "no hop back to a reading behind")
        #expect((hops.nextStep ?? 0) > 6 + 1, "the next step waits for the person to catch up")
        hops.track(Self.start.offset(east: 0, north: ahead + 5), pace: 1.4, course: 0, interval: 2, cadence: 1.8, now: 8)
        let frames = Self.run(&hops, from: 8, to: 8.5)
        #expect(hops.hop?.kind == .step)
        #expect(abs((hops.hop?.to.metres(from: Self.start).north ?? 0) - (ahead + 5)) < 0.01, "the extra hop lands on the reading")
        #expect(frames.map(\.pose.lift).max() == 2, "as high as any step hop")
    }

    /// Without Motion (no cadence): one leap onto each reading, eight pixels high with a deep squash on landing, and
    /// Sprout standing between readings.
    @Test func withoutMotionSproutLeapsOntoEachReading() {
        var hops = WorldFootHops()
        hops.track(Self.start, pace: 1.4, course: 0, interval: nil, cadence: nil, now: 0)
        hops.track(Self.start.offset(east: 0, north: 10), pace: 1.4, course: 0, interval: 7, cadence: nil, now: 7)
        let frames = Self.run(&hops, from: 7, to: 14)
        #expect(Self.takeOffs([Frame(north: 0, pose: .rest)] + frames) == 1)
        #expect(hops.hop?.kind == .leap)
        #expect(frames.map(\.pose.lift).max() == 8)
        #expect(frames.contains { $0.pose.squash == 2 }, "a deep squash on landing")
        #expect(abs((frames.last?.north ?? 0) - 10) < 0.001, "landed on the reading")
        #expect(!hops.isActive(at: 14))
    }

    /// Standing still: the step counter has no fresh count, so stepping stops; the reading's own hop still lands on it.
    @Test func standingStillStopsTheSteps() {
        var hops = WorldFootHops()
        hops.track(Self.start, pace: 1.4, course: 0, interval: nil, cadence: 1.8, now: 0)
        hops.track(Self.start.offset(east: 0, north: 1.4), pace: 1.4, course: 0, interval: 1, cadence: 1.8, now: 1)
        _ = Self.run(&hops, from: 1, to: 3)
        hops.refresh(cadence: 0, now: 3)
        #expect(hops.nextStep == nil)
        hops.track(Self.start.offset(east: 0, north: 4), pace: 0, course: nil, interval: 2, cadence: 0, now: 3)
        let frames = Self.run(&hops, from: 3, to: 5)
        #expect(abs((frames.last?.north ?? 0) - 4) < 0.001)
        #expect(frames.last?.pose == .rest)
        #expect(!hops.isActive(at: 5))
    }

    /// A hop's pose: a one-row stretch leaving the ground, whole pixels up to its height, a squash after landing.
    @Test func aHopStretchesRisesAndSquashes() {
        let hop = WorldFootHop(kind: .step, from: Self.start, to: Self.start.offset(east: 0, north: 1), begin: 0)
        #expect(hop.pose(at: 0.01) == WorldHopPose(lift: 0, squash: -1))
        #expect(hop.pose(at: hop.airtime / 2).lift == 2)
        #expect(hop.pose(at: hop.airtime + 0.01) == WorldHopPose(lift: 0, squash: 1))
        #expect(hop.pose(at: hop.airtime + 1) == .rest)
        #expect(WorldFootHops.period(cadence: 1.8) > 1.1 && WorldFootHops.period(cadence: 1.8) < 1.12)
        #expect(WorldFootHops.period(cadence: 10) == WorldFootHops.periodRange.lowerBound)
        #expect(WorldFootHops.period(cadence: 0) == WorldFootHops.periodRange.upperBound)
    }

    /// Only on foot: a gliding reading with no car or bike, below a runner's top speed.
    @Test func onlyOnFootHops() {
        let walk = WorldFix(point: Self.start, accuracy: 5, at: Date(), isPrecise: true, speed: 1.4, course: 0)
        let drive = WorldFix(point: Self.start, accuracy: 5, at: Date(), isPrecise: true, speed: 14, course: 0)
        #expect(WorldFootHopper.isOnFoot(glides: true, riding: false, fix: walk))
        #expect(!WorldFootHopper.isOnFoot(glides: true, riding: false, fix: drive))
        #expect(!WorldFootHopper.isOnFoot(glides: true, riding: true, fix: walk))
        #expect(!WorldFootHopper.isOnFoot(glides: false, riding: false, fix: walk), "Reduce Motion or a panel: no hops")
    }

    /// The hop clock runs a thirtieth of a second apart until its end, draws once AT its end (state map
    /// `map-foot-hops#1`), then stops.
    @Test func theHopClockStops() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let schedule = WorldHopSchedule(until: start.addingTimeInterval(1))
        let entries = Array(schedule.entries(from: start, mode: .normal).prefix(100))
        #expect((31...32).contains(entries.count))
        #expect(entries.last == start.addingTimeInterval(1))
        let past = WorldHopSchedule(until: start.addingTimeInterval(-1))
        #expect(Array(past.entries(from: start, mode: .normal).prefix(10)).count == 1)
    }
}
