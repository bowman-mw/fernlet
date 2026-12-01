import Foundation
import QuartzCore
import SwiftUI
import WorldMapStore

/// How Sprout's body stands on one frame of a hop on foot (owner's pick 2026-11-30): whole sprite pixels, so the
/// pixels stay crisp.
nonisolated struct WorldHopPose: Equatable, Sendable {
    /// Sprite pixels the body is off the ground (its shadow stays on the ground).
    var lift = 0
    /// Rows the body is squashed by on landing (positive, wider and lower) or stretched by on take-off (negative).
    var squash = 0

    /// Standing on the ground.
    static let rest = WorldHopPose()
}

/// One hop of Sprout's on foot: from where it stood to where it lands, in the air for ``airtime`` seconds.
nonisolated struct WorldFootHop: Equatable, Sendable {
    /// A step hop (Motion on: in step with the person's feet) or a leap to a reading (Motion off).
    enum Kind: Equatable, Sendable {
        case step
        case leap
    }

    let kind: Kind
    let from: GeoPoint
    let to: GeoPoint
    /// When it takes off (media time).
    let begin: CFTimeInterval

    /// Seconds in the air.
    var airtime: Double { kind == .leap ? WorldFootHops.leapAirtime : WorldFootHops.stepAirtime }
    /// The top of the arc, in sprite pixels.
    var height: Double { kind == .leap ? WorldFootHops.leapHeight : WorldFootHops.stepHeight }
    /// Seconds squashed after landing, and by how many rows.
    var landing: (seconds: Double, rows: Int) { kind == .leap ? (0.16, 2) : (0.08, 1) }

    /// Whether it is still in the air at `now`.
    func isFlying(at now: CFTimeInterval) -> Bool {
        now < begin + airtime
    }

    /// The body's pose at `now`: a sine arc in whole pixels, a one-row stretch as it leaves the ground and a squash
    /// as it lands.
    func pose(at now: CFTimeInterval) -> WorldHopPose {
        let age = now - begin
        guard age >= 0 else { return .rest }
        guard age < airtime else {
            return age < airtime + landing.seconds ? WorldHopPose(lift: 0, squash: landing.rows) : .rest
        }
        let f = age / airtime
        let lift = Int((sin(f * .pi) * height).rounded())
        return WorldHopPose(lift: lift, squash: f < 0.15 ? -1 : 0)
    }

    /// Where its feet are at `now`: along the straight line from ``from`` to ``to`` while in the air.
    func point(at now: CFTimeInterval) -> GeoPoint {
        let f = min(max((now - begin) / airtime, 0), 1)
        return from.lerp(to: to, f)
    }
}

/// Sprout's hops along a walk or a run on the live map (owner 2026-11-30: "for walks/runs, I want sprout to jump
/// along the path"; picks: B + C, any time on foot).
///
/// - **Motion on: step hops.** A small hop on every other step, at the cadence the step counter reports. Each hop
///   carries Sprout the distance the person covers in that time (their pace from the last reading, times the hop's
///   period), along their course: dead reckoning between readings, never more than ``reach(pace:interval:)`` past
///   the last one. A new reading corrects the drift with one extra hop onto it, the same size and shape as a
///   step hop; a reading behind Sprout instead holds the next hops until the person catches up, never a hop back.
/// - **Motion off: leaps.** One bigger leap onto each new reading, with a deep squash on landing.
/// - **Standing still**, the hop in the air lands (onto the reading, if Sprout isn't on it) and Sprout stands.
///
/// Pure values on Core Animation's clock, so tests run it frame by frame. The camera keeps following the smooth
/// glide (``WorldFollowGlide``); only Sprout's own drawing stands on ``WorldFootHops``.
nonisolated struct WorldFootHops: Sendable {
    /// Metres east and north.
    typealias Step = (east: Double, north: Double)

    /// The top of a step hop's arc and of a leap's, in sprite pixels.
    static let stepHeight = 2.0
    static let leapHeight = 8.0
    /// Seconds in the air.
    static let stepAirtime = 0.3
    static let leapAirtime = 0.6
    /// Steps per hop: a hop on every other step.
    static let stepsPerHop = 2.0
    /// The shortest and longest time between step hops, in seconds (a sprint, a stroll).
    static let periodRange: ClosedRange<Double> = 0.45...1.6
    /// The on-foot speeds that hop, in metres a second (below: standing; above: not on foot).
    static let paceRange: ClosedRange<Double> = 0.5...6.5
    /// A gap to a reading smaller than this, in metres, needs no correcting hop.
    static let minCorrection = 0.4
    /// The furthest dead reckoning carries Sprout past the last reading, in metres.
    static let maxReach = 20.0

    /// Where Sprout stands, or took off from; nil before the first reading.
    private(set) var ground: GeoPoint?
    /// The hop in the air, or the last one (its landing squash).
    private(set) var hop: WorldFootHop?
    /// Where the next hop goes once the one in the air lands: a correction or a leap onto a reading.
    private(set) var queued: GeoPoint?
    /// When the next step hop is due; nil while stepping is off (standing, no cadence).
    private(set) var nextStep: CFTimeInterval?
    /// The way the person is heading (a unit vector), their pace and step cadence.
    private var heading: Step?
    private var pace = 0.0
    private var cadence: Double?
    /// The last reading, and how far past it dead reckoning may carry Sprout.
    private var lastFix: GeoPoint?
    private var reachMetres = 0.0

    /// How long between step hops at `cadence` steps a second.
    static func period(cadence: Double) -> Double {
        guard cadence > 0 else { return periodRange.upperBound }
        return min(max(stepsPerHop / cadence, periodRange.lowerBound), periodRange.upperBound)
    }

    /// How far past a reading dead reckoning may carry Sprout: the way to the next reading, at `pace` over the last
    /// `interval` (ten seconds without one), and two metres more, at most ``maxReach``.
    static func reach(pace: Double, interval: Double?) -> Double {
        min(pace * min(interval ?? 10, 10) + 2, maxReach)
    }

    /// Stands Sprout on `point` with nothing under way (the first reading on foot, a car or a bike, a jump).
    mutating func stand(on point: GeoPoint?) {
        ground = point
        hop = nil
        queued = nil
        nextStep = nil
        lastFix = point
    }

    /// A reading on foot at `fix`, `pace` metres a second along `course` (degrees, nil when unknown), `interval`
    /// seconds after the last, with the step counter's `cadence` (steps a second; zero when it has no fresh count,
    /// nil with Motion off, which leaps).
    mutating func track(_ fix: GeoPoint, pace: Double, course: Double?, interval: Double?, cadence: Double?,
                        now: CFTimeInterval) {
        guard fix.isValid else { return }
        guard let stood = ground, let previous = lastFix else {
            stand(on: fix)
            return
        }
        heading = Self.heading(course: course, from: previous, to: fix) ?? heading
        self.pace = pace
        self.cadence = cadence
        lastFix = fix
        reachMetres = Self.reach(pace: pace, interval: interval)
        let base = queued ?? hop?.to ?? stood
        let gap = fix.metres(from: base), distance = base.distance(to: fix)
        guard let cadence, cadence > 0, Self.paceRange.contains(pace) else {
            nextStep = nil
            if distance >= Self.minCorrection { queued = fix }
            return
        }
        let along = heading.map { gap.east * $0.east + gap.north * $0.north } ?? distance
        if along >= 0, distance >= Self.minCorrection {
            queued = fix
        } else if along < 0 {
            nextStep = max(nextStep ?? now, now) + min(-along / max(pace, Self.paceRange.lowerBound), 3)
        }
        if nextStep == nil { nextStep = now + Self.period(cadence: cadence) }
    }

    /// The unit vector of `course`, or of the way from `previous` to `fix` when that is over a metre; nil otherwise.
    static func heading(course: Double?, from previous: GeoPoint, to fix: GeoPoint) -> Step? {
        if let course, course.isFinite, course >= 0 {
            let radians = course * .pi / 180
            return (sin(radians), cos(radians))
        }
        let step = fix.metres(from: previous)
        let length = (step.east * step.east + step.north * step.north).squareRoot()
        guard length > 1 else { return nil }
        return (step.east / length, step.north / length)
    }

    /// Moves on to `now`: lands the hop in the air and starts the next one due. Where Sprout's feet are and how its
    /// body stands; nil before the first reading.
    ///
    /// No hop starts that would still be in the air or landing at `deadline`, when the hop clock stops drawing
    /// (state map `map-foot-hops#1`): the clock's last frame then always finds Sprout standing on its shadow, never
    /// lifted off it. A hop held back this way waits for the next reading, which moves the deadline on.
    mutating func advance(to now: CFTimeInterval,
                          deadline: CFTimeInterval = .infinity) -> (point: GeoPoint, pose: WorldHopPose)? {
        guard var stood = ground else { return nil }
        if let hop, !hop.isFlying(at: now) { stood = hop.to }
        ground = stood
        if hop.map({ !$0.isFlying(at: now) }) ?? true { startDueHop(from: stood, now: now, deadline: deadline) }
        guard let hop else { return (stood, .rest) }
        return (hop.isFlying(at: now) ? hop.point(at: now) : stood, hop.pose(at: now))
    }

    /// From the ground at `stood`: a queued hop onto a reading (a step hop with Motion, else a leap), else the next
    /// step hop when it is due and dead reckoning still has room ahead.
    private mutating func startDueHop(from stood: GeoPoint, now: CFTimeInterval, deadline: CFTimeInterval) {
        if let target = queued {
            let kind: WorldFootHop.Kind = cadence == nil ? .leap : .step
            guard Self.lands(kind, startingAt: now, by: deadline) else { return }
            queued = nil
            hop = WorldFootHop(kind: kind, from: stood, to: target, begin: now)
            // The step after it keeps at least half a period's pause, so the extra hop reads as one more step.
            let settle = Self.stepAirtime + Self.period(cadence: cadence ?? 0) / 2
            if let due = nextStep, due < now + settle { nextStep = now + settle }
            return
        }
        guard let due = nextStep, now >= due, let cadence, let heading, let lastFix,
              Self.lands(.step, startingAt: now, by: deadline) else { return }
        let period = Self.period(cadence: cadence)
        nextStep = now - due > period ? now + period : due + period
        let ahead = stood.metres(from: lastFix)
        let room = reachMetres - (ahead.east * heading.east + ahead.north * heading.north)
        let length = min(pace * period, room)
        guard length > 0.05 else { return }
        hop = WorldFootHop(kind: .step, from: stood, to: stood.offset(east: heading.east * length, north: heading.north * length),
                           begin: now)
    }

    /// Whether a hop of `kind` taking off at `now` is down and done landing by `deadline`.
    static func lands(_ kind: WorldFootHop.Kind, startingAt now: CFTimeInterval, by deadline: CFTimeInterval) -> Bool {
        let probe = WorldFootHop(kind: kind, from: GeoPoint(0, 0), to: GeoPoint(0, 0), begin: now)
        return now + probe.airtime + probe.landing.seconds <= deadline
    }

    /// The step counter's latest `cadence` between readings: stepping stops once it has no fresh count (the person
    /// stopped); a correction or the hop in the air still lands.
    /// A fresh count while walking starts stepping at `now` if it wasn't (the counter's first count after a start).
    mutating func refresh(cadence: Double?, now: CFTimeInterval) {
        guard let cadence, cadence > 0 else {
            if self.cadence != nil { nextStep = nil }
            return
        }
        self.cadence = cadence
        if nextStep == nil, heading != nil, Self.paceRange.contains(pace) { nextStep = now + Self.period(cadence: cadence) }
    }

    /// Whether Sprout may still move after `now`: stepping, a hop waiting, or one in the air or landing.
    func isActive(at now: CFTimeInterval) -> Bool {
        if nextStep != nil || queued != nil { return true }
        guard let hop else { return false }
        return now < hop.begin + hop.airtime + hop.landing.seconds
    }
}

/// Sprout's hops on Home's map (``WorldFootHops``), fed Home's readings and the step counter's cadence, and asked
/// for Sprout's feet and pose on each frame of its own clock (``WorldHopSchedule``). Observed only for
/// ``activeUntil``, which a reading moves on, so the clock runs while Sprout may hop and stops when it can't.
@MainActor
@Observable
final class WorldFootHopper {
    /// How long after a reading the clock runs while Sprout steps along, in seconds: past the next reading of a walk.
    static let horizon = 12.0
    /// Until when the hop clock runs; observed.
    private(set) var activeUntil = Date.distantPast
    /// The same moment on Core Animation's clock, which the hops read: no hop starts that would not land by it.
    @ObservationIgnored private var deadline: CFTimeInterval = 0
    /// Whether the last reading was on foot (nil frames otherwise: Sprout stands on its glide).
    @ObservationIgnored private(set) var isOnFoot = false
    @ObservationIgnored private var hops = WorldFootHops()
    @ObservationIgnored private var lastFix: WorldFix?
    /// Whether the step counter may be read (the motion rule the car and bike detection keep): off, Sprout leaps.
    @ObservationIgnored private var readsMotion = false
    @ObservationIgnored private let cadence: any WorldStepCadenceReading

    /// Hops using `cadence` for the step counter (the phone's own by default).
    init(cadence: (any WorldStepCadenceReading)? = nil) {
        self.cadence = cadence ?? WorldStepCadence()
    }

    /// A reading Home took; `onFoot` when Sprout should hop on it (the glide's own rule, no car or bike, a walking or
    /// running pace). Off foot the hops stop and the step counter is let go. `readsMotion` is the store's own motion
    /// rule (``FernletStore/worldRidesReadMotion(defaults:)``: Motion allowed, "Log my bike rides" or background
    /// mapping on, no decoy), as the privacy policy promises; without it Sprout leaps and nothing is counted.
    func track(_ fix: WorldFix, onFoot: Bool, readsMotion: Bool, now: CFTimeInterval = CACurrentMediaTime()) {
        let previous = lastFix
        lastFix = fix
        guard onFoot else {
            stop()
            return
        }
        if !isOnFoot { hops.stand(on: nil) }
        isOnFoot = true
        self.readsMotion = readsMotion
        if readsMotion { cadence.start() } else { cadence.stop() }
        let interval = previous.map { fix.at.timeIntervalSince($0.at) }.flatMap { $0 > 0 ? $0 : nil }
        hops.track(fix.point, pace: Self.pace(of: fix, after: previous, interval: interval), course: fix.course,
                   interval: interval, cadence: counted(at: now), now: now)
        let runs = hops.isActive(at: now) ? Self.horizon : 1
        activeUntil = Date().addingTimeInterval(runs)
        deadline = now + runs
    }

    /// Sprout's feet and pose at `now`, or nil off foot.
    func frame(at now: CFTimeInterval) -> (point: GeoPoint, pose: WorldHopPose)? {
        guard isOnFoot else { return nil }
        hops.refresh(cadence: counted(at: now), now: now)
        return hops.advance(to: now, deadline: deadline)
    }

    /// The step counter's cadence at `now`, nil when it may not be read.
    private func counted(at now: CFTimeInterval) -> Double? {
        readsMotion ? cadence.stepsPerSecond(at: now) : nil
    }

    /// Stops hopping (off foot, the map covered): Sprout stands on its glide again.
    func stop() {
        guard isOnFoot else { return }
        isOnFoot = false
        hops.stand(on: nil)
        cadence.stop()
        activeUntil = .distantPast
    }

    /// Whether a reading is on foot for hops: it glides, with no car or bike, below a runner's top speed.
    static func isOnFoot(glides: Bool, riding: Bool, fix: WorldFix) -> Bool {
        guard glides, !riding else { return false }
        return (fix.speed ?? 0) <= WorldFootHops.paceRange.upperBound
    }

    /// The person's pace: CoreLocation's speed, or the distance from the last reading over the time between.
    static func pace(of fix: WorldFix, after previous: WorldFix?, interval: Double?) -> Double {
        if let speed = fix.speed, speed.isFinite, speed >= 0 { return speed }
        guard let previous, let interval else { return 0 }
        return previous.point.distance(to: fix.point) / interval
    }
}

/// The hop clock (``WorldFootHopper/activeUntil``): a frame every thirtieth of a second until `until`, one last frame
/// AT `until`, then none, so Sprout's drawing redraws only while a hop may be under way — and its last frame, when
/// every hop has landed (``WorldFootHops/advance(to:deadline:)``), stands Sprout on the ground.
struct WorldHopSchedule: TimelineSchedule {
    /// Frames a second.
    static let rate = 30.0
    let until: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> Entries {
        Entries(upcoming: startDate, until: until, step: mode == .lowFrequency ? 1 : 1 / Self.rate)
    }

    /// From `upcoming` every `step` while before `until`, then `until` itself (one entry, `upcoming`, when it is
    /// already past).
    struct Entries: Sequence, IteratorProtocol {
        var upcoming: Date?
        let until: Date
        let step: TimeInterval

        mutating func next() -> Date? {
            guard let at = upcoming else { return nil }
            let following = at.addingTimeInterval(step)
            if following < until {
                upcoming = following
            } else {
                upcoming = at < until ? until : nil
            }
            return at
        }
    }
}
