//
//  WatchRouteLine.swift
//  Fernlet
//
//  The line a guided run outdoors records on the Apple Watch (watch plan step 10, 2026-12-21): pick D, the watch always
//  records the run it carries; pick J, by the iPhone's rules unchanged. Each reading passes the iPhone director's gate
//  (`GuidedOutdoorGate`) and the map walk's rules (`RouteLineRules`), so the metres, the summary and the saved line's
//  bytes are the ones the iPhone would have made from the same readings.
//
//  Compiled into the watch app, which records, and the iPhone app, whose tests run it. Pure values: the time is the
//  readings', and the file's folder is the caller's.
//

import Foundation
#if os(iOS)
import WorldMapStore
#endif

/// The line of the outdoor run under way on the watch, kept in the watch app's own file so a relaunch goes on from it.
struct WatchRouteLine: Codable, Hashable {
    /// The run it belongs to.
    let sessionID: UUID
    /// The fastest a reading may be and still join, in metres a second (``GuidedOutdoorActivity/speedCap``).
    let speedCap: Double
    /// The points as recorded (never thinned, so each has its entry in ``kept`` and ``altitudes``).
    private(set) var points: [GeoPoint] = []
    /// Each point's height, nil for a point without a good one.
    private(set) var altitudes: [Double?] = []
    /// When each point joined, with the moving pace up to it.
    private(set) var kept: [RouteKept] = []
    /// The metres covered so far, the round line's: nil before the first good reading, then the director's sum.
    private(set) var metres: Double?
    /// The points reached faster than a car (``RouteLineRules/carSpeed``) by the reading's own speed, by their place in
    /// ``points``; nil for none, and in a file kept by an earlier build.
    private(set) var fastPoints: [Int]?
    /// How many of ``points`` "Back to start" follows (step 10b, pick G): those there were at the tap. Nil while not going
    /// back, and in a file kept by an earlier build. In the file so that going back outlives a relaunch: with the wrist
    /// down, no tap means "still on your line", so it must not stop without a word.
    private(set) var followedBack: Int?
    /// When the line was last written to its file.
    var savedAt: Date?

    /// How often the line so far is written, at most, in seconds: as often as the iPhone seals its own.
    static let saveInterval: TimeInterval = 60

    /// An empty line for `run`; nil for a run indoors.
    init?(for run: GuidedWorkoutRunState) {
        guard let activity = run.outdoor else { return nil }
        sessionID = run.sessionID
        speedCap = activity.speedCap
    }

    /// The points with their heights.
    var routePoints: [RoutePoint] {
        zip(points, altitudes).map { RoutePoint($0, altitude: $1) }
    }

    /// The points as the map draws them: a new stretch after ground nobody recorded, as "Back to start" sees it.
    var stretches: [ArraySlice<GeoPoint>] {
        var stretches: [ArraySlice<GeoPoint>] = [], start = 0
        for index in points.indices.dropFirst() where points[index - 1].distance(to: points[index]) > WatchLineBack.longestStep {
            stretches.append(points[start..<index])
            start = index
        }
        if start < points.count { stretches.append(points[start...]) }
        return stretches
    }

    /// Adds `reading` when it counts in `run` and joins the line. Whether it was added.
    mutating func record(_ reading: RouteReading, in run: GuidedWorkoutRunState) -> Bool {
        guard run.sessionID == sessionID, GuidedOutdoorGate.keepsReading(run, at: reading.at) else { return false }
        let last = kept.last.flatMap { entry in points.last.map { (point: $0, at: entry.at) } }
        let broken = kept.last.map { GuidedOutdoorGate.pausedBetween($0.at, and: reading.at, in: run) } ?? false
        guard let joined = RouteLineRules.joins(reading, after: last, count: points.count, cap: speedCap,
                                                afterBreak: broken) else { return false }
        var seconds = kept.last?.movingSeconds ?? 0, moved = kept.last?.movingMetres ?? 0
        if let step = joined.step, RouteLineRules.isMovingStep(metres: step.metres, seconds: step.seconds) {
            seconds += step.seconds
            moved += step.metres
        }
        if RouteLineRules.isTooFast(reading.speed, cap: RouteLineRules.carSpeed) {
            fastPoints = fastPoints ?? []
            fastPoints?.append(points.count)
        }
        points.append(reading.point)
        altitudes.append(RouteLineRules.height(of: reading))
        kept.append(RouteKept(at: reading.at, movingSeconds: seconds, movingMetres: moved))
        metres = (metres ?? 0) + lastStep(in: run)
        return true
    }

    /// The metres the newest point added, by ``GuidedOutdoorPath``'s rule (the director's own).
    private func lastStep(in run: GuidedWorkoutRunState) -> Double {
        guard points.count >= 2, kept.count >= 2 else { return 0 }
        let left = kept[kept.count - 2].at, came = kept[kept.count - 1].at
        guard GuidedOutdoorPath(run).joins(left, came) else { return 0 }
        return points[points.count - 2].distance(to: points[points.count - 1])
    }

    /// Whether the line so far is due to be written at `date`.
    func isSaveDue(at date: Date) -> Bool {
        guard points.count >= 2 else { return false }
        return savedAt.map { date.timeIntervalSince($0) >= Self.saveInterval } ?? true
    }

    // MARK: Back to start

    /// Whether there is a line to go back along: two points of it.
    var leadsBack: Bool { points.count >= 2 }

    /// Begins going back along the points there are now. Whether there is a line to follow.
    mutating func beginWayBack() -> Bool {
        guard leadsBack else { return false }
        followedBack = points.count
        return true
    }

    /// Going back is over: the person arrived, or stopped it.
    mutating func endWayBack() { followedBack = nil }

    /// The way back under way, from `here` at `date`; nil while not going back. The points recorded since are no part of it.
    func wayBack(here: GeoPoint?, at date: Date) -> WatchWayBack? {
        followedBack.flatMap { WatchWayBack(points: points, count: $0, here: here, at: date) }
    }

    /// What the finished run `run` keeps of the line: its summary, the line as the iPhone saves one, and which of the
    /// saved line's points were reached faster than a car; nil when the line holds nothing to keep.
    func finished(in run: GuidedWorkoutRunState) -> WatchRoute? {
        guard run.sessionID == sessionID, points.count >= 2 else { return nil }
        let line = routePoints, filled = GuidedOutdoorSummary.filledHeights(routePoints)
        let fast = Set(fastPoints ?? []), saved = WorldRouteCodec.keptIndices(of: filled)
        let fastSaved = saved.indices.filter { fast.contains(saved[$0]) }
        return WatchRoute(sessionID: sessionID, summary: GuidedOutdoorSummary.make(points: line, kept: kept, state: run),
                          line: WorldRouteCodec.encode(filled), fast: fastSaved.isEmpty ? nil : fastSaved)
    }
}

/// A finished outdoor run's distance, climb and line, waiting on the watch with the run until the iPhone has it (pick F:
/// it counts with its workout in ``WatchRunCarrier/maxWaiting`` and ``WatchRunCarrier/maxWaitingBytes``).
struct WatchRoute: Codable, Hashable {
    /// The run it belongs to.
    var sessionID: UUID
    /// What the line adds up to; nil when no two readings joined.
    var summary: GuidedOutdoorSummary?
    /// The line, as `WorldRouteCodec` writes it.
    var line: Data
    /// The points of ``line``, by their place in it as `WorldRouteCodec` reads it back, reached faster than a car; nil
    /// for none.
    var fast: [Int]?
}

/// The file the line so far is kept in: the watch app's own folder, never the app group and never a face, with
/// protection that still lets a write through with the wrist down.
struct WatchRouteFile {
    /// What reading the file found.
    enum Reading: Equatable {
        case found(WatchRouteLine)
        case none
        /// There is a file, but the watch can't open it yet; it must not be written over.
        case later
    }

    static let fileName = "WatchRouteSoFar.json"
    private let url: URL

    /// The file in `directory`.
    init(directory: URL) {
        url = directory.appendingPathComponent(Self.fileName)
    }

    func read() -> Reading {
        guard FileManager.default.fileExists(atPath: url.path) else { return .none }
        guard let data = try? Data(contentsOf: url) else { return .later }
        guard let line = try? JSONDecoder().decode(WatchRouteLine.self, from: data) else { return .none }
        return .found(line)
    }

    /// Writes `line`. Whether it reached the file.
    func write(_ line: WatchRouteLine) -> Bool {
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(line).write(to: url, options: [.atomic, .completeFileProtectionUnlessOpen])
            WatchBackup.leaveOut(url)
            return true
        } catch {
            return false
        }
    }

    /// Deletes the file. Whether none is left.
    @discardableResult
    func remove() -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return true }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }
}
