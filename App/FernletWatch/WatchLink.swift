import Foundation
import FernletDomainModel

/// The messages the iPhone and the Apple Watch send each other (the watch plan, step 8), read and written the
/// same way on both. Compiled into the iPhone app and the watch app.
///
/// A message is a head and a body. The head alone says what it is, so a build meeting a kind it does not know,
/// or a form newer than it reads, can say which without touching the body. Bytes are JSON squeezed as a whole:
/// a run holds its step list, which repeats itself a great deal, and WatchConnectivity refuses a live message
/// over 65,536 bytes.
enum WatchLink {
    /// The form of message this build writes, and the newest it reads. The first goes up with any change, the
    /// head's ``WatchMessageHead/minReaderVersion`` only when an older build could not make sense of it.
    static let schemaVersion = 1
    static let readsThrough = 1

    /// The frozen tokens of ``WatchMessageHead/kind``. Sent between devices: never renamed.
    enum Kind {
        /// iPhone to watch: an approved plan, as a run that has not begun, under the grant it may start on.
        static let plan = "plan"
        /// Watch to iPhone: that plan and that grant are on the watch.
        static let ready = "ready"
        /// Watch to iPhone: the context names a plan the watch does not hold.
        static let needPlan = "needPlan"
        /// iPhone to watch, kept as the latest: ``WatchContext``.
        static let context = "context"
        /// Watch to iPhone: the whole run after a change. The step list can change during a run, so a place
        /// in it is not enough.
        static let state = "state"
        /// iPhone to watch: the finished run the head names is in the Fernlet log, so the watch can let it go.
        static let saved = "saved"
        /// iPhone to watch: a ``GuidedWorkoutRunState/Request``.
        static let request = "request"
        /// Watch to iPhone: what became of a request, as a ``WatchAnswer``.
        static let answer = "answer"
        /// iPhone to watch, live only, while the watch carries a workout and may read heart rate: ``WatchZoneRanges``,
        /// the latest for the workout under way. The same numbers come with the plan (``WatchPlanBody``); the watch keeps
        /// them in its file with the workout and deletes them when it ends (owner, 2026-12-20, pick A).
        static let zones = "zones"
        /// Watch to iPhone, always as a file (watch plan step 10, pick E): a finished run's line, as a
        /// ``WatchRouteBody``. The iPhone keeps it only when "Save new routes" is on, and says `saved` for the run once it
        /// has the line too.
        static let route = "route"
        /// Watch to iPhone, live only, so a position is never kept on its way (watch plan step 10b, pick A): the watch wants
        /// the piece of the map near it, as a ``WatchMapAsk``.
        static let needMap = "needMap"
        /// iPhone to watch, live only, so the map is never kept on its way: the answer, a ``WatchMapPiece``.
        static let map = "map"
        /// iPhone to watch, beside `map` (watch plan step 10c): the ground of the topographic map round the place the watch
        /// asked about, as a ``WatchTopoBody``. Live when it fits, else as a file, so for a moment it is kept on its way; the
        /// newest takes the place of one still going, and a decoy or a deleted map history takes it back. An earlier build
        /// doesn't know the kind and lets it go. Only from a build with `WatchTopoFeature` on.
        static let topo = "topo"
        /// iPhone to watch, kept as the latest beside the context (watch plan step 11, pick A): what the watch's faces, cards
        /// and Today page show, as a ``WatchListBody``.
        static let list = "list"
        /// Watch to iPhone (step 11): the bottles, feelings and breathing sessions logged on the watch that the iPhone has not
        /// said it has, as a ``WatchLoggedBody``.
        static let logged = "logged"

        static let all: Set<String> = [plan, ready, needPlan, context, state, saved, request, answer, zones, route, needMap, map,
                                       topo, list, logged]
    }

    /// The largest live message WatchConnectivity takes, and the largest context.
    static let maxLiveBytes = 65_536
    static let maxContextBytes = 262_144
    /// A message opens to no more than this (R2). The largest run, every step with its history, is about a tenth.
    static let maxOpenedBytes = 2_097_152
    /// The largest file read: a route (step 10), a few hundred kilobytes for the codec's 50,000 points, or the topographic
    /// ground (step 10c, ``WatchTopoCut/maxBytes``). Every other kind stays within ``maxContextBytes``.
    static let maxFileBytes = 1_048_576

    /// What the bytes of a message turned out to be.
    enum Reading {
        case message(WatchMessageHead, Data)
        /// Written for a newer build than this one. Kept apart so the person can be told to update Fernlet.
        case tooNew(WatchMessageHead)
        /// A kind this build does not know. Ignored.
        case unknownKind(WatchMessageHead)
        case unreadable
    }

    static func write<Body: Encodable>(_ head: WatchMessageHead, _ body: Body) throws -> Data {
        let json = try encoder.encode(Whole(head: head, body: body))
        return try (json as NSData).compressed(using: .lzfse) as Data
    }

    static func read(_ data: Data) -> Reading {
        guard data.count <= maxFileBytes, let opened = try? (data as NSData).decompressed(using: .lzfse) as Data,
              opened.count <= maxOpenedBytes, let head = try? decoder.decode(HeadOnly.self, from: opened).head,
              data.count <= maxContextBytes || head.kind == Kind.route || head.kind == Kind.topo else {
            return .unreadable
        }
        if head.minReaderVersion > readsThrough { return .tooNew(head) }
        return Kind.all.contains(head.kind) ? .message(head, opened) : .unknownKind(head)
    }

    /// The body of a message ``read(_:)`` opened, or nil when it is not a `Body`.
    static func body<Body: Decodable>(_ type: Body.Type, of opened: Data) -> Body? {
        (try? decoder.decode(BodyOnly<Body>.self, from: opened))?.body
    }

    /// Dates keep JSON's own form, the exact number: a rest's end must be the same instant on both.
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder { JSONDecoder() }

    /// A message as written.
    private struct Whole<Body: Encodable>: Encodable { let head: WatchMessageHead, body: Body }
    /// A message read no further than its head.
    private struct HeadOnly: Decodable { let head: WatchMessageHead }
    /// A message read for its body alone.
    private struct BodyOnly<Body: Decodable>: Decodable { let body: Body }
}

/// What a message is about, readable without its body.
struct WatchMessageHead: Codable, Hashable {
    var schemaVersion = WatchLink.schemaVersion
    /// The oldest reader that can make sense of this message.
    var minReaderVersion = 1
    /// The rules that moved the run (``GuidedWorkoutRunState/currentEngineVersion``).
    var engineVersion = GuidedWorkoutRunState.currentEngineVersion
    /// ``WatchLink/Kind``.
    var kind: String
    /// ``GuidedWorkoutRunState/CarrierToken`` of the device that sent it.
    var sender: String
    /// The pairing it belongs to (``WatchContext/linkID``).
    var linkID: UUID
    var sessionID: UUID?
    var planRevision: Int?
    var authorityEpoch: Int?
    var seq: Int?
    var requestID: UUID?
    /// For a person reading a log, and to tell an old arrival (``WatchContext/Arrival/maxAge``). Nothing is ordered by it.
    var sentAt: Date

    /// Whether this names exactly the plan and grant `run` is under.
    func names(_ run: GuidedWorkoutRunState) -> Bool {
        sessionID == run.sessionID && planRevision == run.authority?.planRevision
            && authorityEpoch == run.authority?.epoch && authorityEpoch != nil
    }

    /// A head of `kind` about `run`.
    static func about(_ run: GuidedWorkoutRunState, kind: String, sender: String, linkID: UUID, now: Date) -> WatchMessageHead {
        WatchMessageHead(kind: kind, sender: sender, linkID: linkID, sessionID: run.sessionID,
                         planRevision: run.authority?.planRevision, authorityEpoch: run.authority?.epoch,
                         seq: run.authority?.seq, sentAt: now)
    }
}

/// What the watch must know whatever else it missed. The latest one replaces every one before.
struct WatchContext: Codable, Hashable {
    /// Made new when Fernlet is erased on the iPhone. A watch holding another one erases what it has.
    var linkID: UUID
    /// The sessions taken back, latest last.
    var fences: [Fence]
    /// The plan the watch should hold, or nil when there is none to start.
    var offer: Offer?
    /// Whether the iPhone copies workouts to Apple Health, so the watch can say where one goes. Nil reads as no.
    var savesToHealth: Bool?
    /// Whether the watch may read heart rate during a workout: "Heart rate during workouts" is on, the person agreed to
    /// what it does now (`WorkoutZonePreferences.usesHeartRateFully`), workouts go to Apple Health, and no decoy is open.
    /// Nil reads as no.
    var readsHeartRate: Bool?
    /// Whether the iPhone keeps new routes ("Save new routes", watch plan step 10). The watch sends a route either way
    /// (pick E); the iPhone decides. Nil reads as no, and comes from an earlier build.
    var savesNewRoutes: Bool?
    /// Whether the iPhone shows distances in miles (`WorkoutMeasurementEntry.usesImperial`), so the watch's round line
    /// says them the same way (pick C). Nil reads as kilometres.
    var usesImperial: Bool?
    /// The person arrived at a gym, or at a home with a workout space, and the plan on offer goes with it (watch plan step
    /// 10b, pick P). Nil for neither, in a decoy, on a resting day, and from an earlier build.
    var arrival: Arrival?
    /// Which map the iPhone has (step 10b): made new when the map history is deleted there, so a watch holding a piece of
    /// another one lets it go, however late it hears. It says nothing else. Nil until the first time, and from an earlier
    /// build.
    var mapID: UUID?

    /// An arrival, as the iPhone's own rules decided it: what kind of place, never which, its name or where it is.
    struct Arrival: Codable, Hashable {
        /// The frozen tokens of ``placeRaw``. Sent between devices: never renamed.
        enum Place: String, CaseIterable {
            case gym, home
        }

        /// ``Place``'s token. One this build does not know says nothing.
        var placeRaw: String
        /// Whether the plan on offer is the iPhone's suggestion, there only for the arrival, and not today's workout: the
        /// watch lets it go once the person leaves. Nil for no.
        var isSuggestion: Bool?

        var place: Place? { Place(rawValue: placeRaw) }

        /// The watch hands over the last context again each time Fernlet opens there, however old it is; an arrival sent
        /// longer ago than this no longer counts, in seconds.
        static let maxAge: TimeInterval = 7_200

        func isOld(sentAt: Date, now: Date) -> Bool { now.timeIntervalSince(sentAt) > Self.maxAge }
    }

    /// A session the iPhone took: no grant up to `through` counts for it any more. Kept by session, so taking
    /// today's workout never costs an earlier one that is still waiting on the watch to be saved.
    struct Fence: Codable, Hashable {
        var sessionID: UUID
        var through: Int

        /// Whether it ends the grant `run` is under.
        func covers(_ run: GuidedWorkoutRunState) -> Bool {
            run.sessionID == sessionID && (run.authority?.epoch ?? 0) <= through
        }
    }

    /// The name of a plan and its grant.
    struct Offer: Codable, Hashable {
        var sessionID: UUID
        var planRevision: Int
        var epoch: Int
    }
}

/// The watch's answer to a request from the iPhone.
struct WatchAnswer: Codable, Hashable {
    var requestID: UUID
    /// Whether the run was moved by it, now or the first time it came.
    var carriedOut: Bool
}

/// The heart-rate numbers a workout on the watch works from (owner, 2026-12-20, pick A: "keep them with the workout"):
/// the range each cardio part aims for, by zone; the two lifting lines, 90 % and 80 % of the maximum in whole beats per
/// minute; and whether the iPhone's "Zone nudges" is on. The iPhone works them out and sends these alone, with the plan
/// and live while the workout runs; the maximum they come from never leaves the iPhone. The watch keeps them in its file
/// with the workout under way (``WatchRunCarrier``) and deletes them when it ends; they are never in the finished workout
/// it sends back.
struct WatchZoneRanges: Codable, Hashable {
    /// One zone's range, in whole beats per minute.
    struct Aim: Codable, Hashable {
        /// The zone, 1 to 5.
        var zone: Int
        var low: Int
        var high: Int
    }

    /// One for each zone the workout's cardio parts aim for.
    var aims: [Aim]
    /// The heart rate that counts as high in a set (`LiftHeartRateEasing.highShare` of the maximum), rounded up. Nil
    /// for a workout without lifts, and from an earlier build.
    var liftHigh: Int?
    /// The heart rate still too high when a rest ends (`LiftHeartRateEasing.restShare`), rounded up. Nil as ``liftHigh``.
    var restHigh: Int?
    /// Whether the iPhone's "Zone nudges" is on. Nil reads as off.
    var nudges: Bool?
    /// The most a message carries: one for each of the five zones.
    static let maxAims = 5
    /// No range outside this is taken: no heart beats like that.
    static let plausible = 25...250

    /// The range `zone` aims for, or nil when none came or it makes no sense.
    func range(zone: Int) -> ClosedRange<Int>? {
        guard aims.count <= Self.maxAims, let aim = aims.first(where: { $0.zone == zone }), aim.low <= aim.high,
              Self.plausible.contains(aim.low), Self.plausible.contains(aim.high) else { return nil }
        return aim.low...aim.high
    }

    /// The two lifting lines, or nil when none came or they make no sense.
    var lines: LiftHeartRateEasing.Lines? {
        guard let liftHigh, let restHigh, Self.plausible.contains(liftHigh), Self.plausible.contains(restHigh),
              restHigh <= liftHigh else { return nil }
        return LiftHeartRateEasing.Lines(high: liftHigh, restHigh: restHigh)
    }

    /// Whether the watch taps the wrist when the heart rate drifts out of a cardio part's range.
    var nudgesOn: Bool { nudges == true }

    /// The ranges `run`'s cardio parts aim for, each zone once, from `range` (the iPhone's own zones), with the lifting
    /// lines from `maximum` when the run has a lift, and the "Zone nudges" switch. Nil when there is nothing to send.
    static func of(
        _ run: GuidedWorkoutRunState, range: (Int) -> ClosedRange<Int>?, maximum: Double? = nil, nudges: Bool = false
    ) -> WatchZoneRanges? {
        let zones = Set(run.exercises.compactMap { $0.segment.map { GuidedWorkoutRunState.targetZone(paceRaw: $0.paceRaw) } })
        let aims = zones.sorted().prefix(maxAims).compactMap { zone in
            range(zone).map { Aim(zone: zone, low: $0.lowerBound, high: $0.upperBound) }
        }
        let lifts = run.exercises.contains { $0.segment == nil && $0.sets >= 1 && $0.block == GuidedWorkoutRunState.BlockToken.lifting }
        let lines = lifts ? maximum.flatMap { $0 > 0 ? LiftHeartRateEasing.Lines(maximum: $0) : nil } : nil
        guard !aims.isEmpty || lines != nil else { return nil }
        return WatchZoneRanges(aims: aims, liftHigh: lines?.wholeHigh, restHigh: lines?.wholeRestHigh,
                               nudges: !aims.isEmpty && nudges ? true : nil)
    }
}

/// The body of a plan message: the run that has not begun, with the heart-rate numbers and the outdoor offer beside it in
/// the same object, so an earlier build, which reads the body as the run alone, still takes the plan (owner, 2026-12-20,
/// pick A; step 10, pick A).
struct WatchPlanBody: Codable, Hashable {
    var run: GuidedWorkoutRunState
    var zones: WatchZoneRanges?
    /// Whether the iPhone would ask "Going outside?" for this plan (`FernletStore.offersGuidedOutdoor`), so the watch
    /// asks after Start. Nil for no, and from an earlier build.
    var outdoor: Bool?

    /// The keys the body adds beside the run's own.
    private enum Key: String, CodingKey { case watchZones, watchOutdoor }

    init(run: GuidedWorkoutRunState, zones: WatchZoneRanges?, outdoor: Bool? = nil) {
        self.run = run
        self.zones = zones
        self.outdoor = outdoor
    }

    init(from decoder: any Decoder) throws {
        run = try GuidedWorkoutRunState(from: decoder)
        let container = try decoder.container(keyedBy: Key.self)
        zones = try container.decodeIfPresent(WatchZoneRanges.self, forKey: .watchZones)
        outdoor = try container.decodeIfPresent(Bool.self, forKey: .watchOutdoor)
    }

    func encode(to encoder: any Encoder) throws {
        try run.encode(to: encoder)
        var container = encoder.container(keyedBy: Key.self)
        try container.encodeIfPresent(zones, forKey: .watchZones)
        try container.encodeIfPresent(outdoor, forKey: .watchOutdoor)
    }
}

/// The body of a state message: the run, with what a finished run outdoors adds beside it in the same object, so an
/// earlier build, which reads the body as the run alone, still takes it (watch plan step 10, shape 5). The distance,
/// climb and parts travel here and never as a field of the run: the iPhone writes the run to its app-group file, which
/// never holds a place, a distance or a climb.
struct WatchStateBody: Codable, Hashable {
    var run: GuidedWorkoutRunState
    /// What the run's line adds up to; nil for a run indoors, one not finished, and from an earlier build.
    var outdoor: GuidedOutdoorSummary?
    /// Whether the run's line follows as a ``WatchLink/Kind/route`` file, so the iPhone waits for it before it says
    /// `saved`. Nil for no.
    var line: Bool?

    /// The keys the body adds beside the run's own.
    private enum Key: String, CodingKey { case watchOutdoor, watchLine }

    init(run: GuidedWorkoutRunState, outdoor: GuidedOutdoorSummary? = nil, line: Bool? = nil) {
        self.run = run
        self.outdoor = outdoor
        self.line = line
    }

    init(from decoder: any Decoder) throws {
        run = try GuidedWorkoutRunState(from: decoder)
        let container = try decoder.container(keyedBy: Key.self)
        outdoor = try container.decodeIfPresent(GuidedOutdoorSummary.self, forKey: .watchOutdoor)
        line = try container.decodeIfPresent(Bool.self, forKey: .watchLine)
    }

    func encode(to encoder: any Encoder) throws {
        try run.encode(to: encoder)
        var container = encoder.container(keyedBy: Key.self)
        try container.encodeIfPresent(outdoor, forKey: .watchOutdoor)
        try container.encodeIfPresent(line, forKey: .watchLine)
    }
}

/// The body of a route file (watch plan step 10): a finished run's line, the day its workout is filed on, and the
/// planned workout it ran, so the iPhone finds the logged row whichever comes first, the line or the run.
struct WatchRouteBody: Codable, Hashable {
    /// The day the workout is filed on (`GuidedWorkoutRunState.committedDayKey`).
    var dayKey: String
    /// The planned workout the run completes; nil for any other.
    var plannedWorkoutID: UUID?
    /// The line, as `WorldRouteCodec` writes it.
    var line: Data
    /// The points of the line, by their place in it as `WorldRouteCodec` reads it back, that were reached faster than a
    /// car (``RouteLineRules/carSpeed``): they uncover the map as a drive does (owner, 2026-12-21). Nil for none.
    var fast: [Int]?
    /// When the run began and finished, so the iPhone dates the passport's stamps along the line (owner, 2026-12-21).
    /// Nil from a watch that doesn't send them: the line then stamps nothing.
    var startedAt: Date? = nil
    var finishedAt: Date? = nil
}

/// The body of a message whose head says it all.
struct WatchNothing: Codable, Hashable {}

/// How a message travels.
enum WatchDelivery: Equatable {
    /// Now, or not at all when the other device cannot be reached.
    case live
    /// Kept as the only one of its sender's, and handed over when the other device next runs.
    case latest
    /// As ``latest``, with a list beside it (step 11): the two are kept together, and either may be the one that is new. Sent
    /// by the iPhone; an earlier watch build reads the first and never sees the list.
    case latestWithList(Data)
    /// Now, or else as a file that arrives later.
    case plan
    /// Now, or else in a queue that arrives later and keeps every message.
    case result
    /// Always as a file, never live (step 10, pick E): the line of the finished run `UUID`. One for a session still on
    /// its way is not handed over again, and a newer plan never cancels it.
    case route(UUID)
    /// In the queue that arrives later, whatever else, in place of one still on its way: it holds all that one did (step
    /// 11). Also now, when the other device can be reached; the iPhone counts each thing once.
    case logged
    /// Now when it fits, or else as a file, in place of an older one still on its way (step 10c): the topographic ground.
    case topo
}

/// The line between the two devices. WatchConnectivity on both (`WatchConnectivityLink.swift`); a test's own
/// in a test.
protocol WatchTransport: AnyObject {
    /// A message came in.
    var onMessage: ((Data) -> Void)? { get set }
    /// The other device came within reach or left it, or its app was installed or removed.
    var onChange: (() -> Void)? { get set }
    /// Whether the other device has Fernlet, so anything is worth sending.
    var hasCounterpart: Bool { get }
    /// Whether the other device would get a live message now.
    var isReachable: Bool { get }
    func start()
    /// Sends `data`. Returns whether it was handed over for delivery, not whether it arrived.
    func send(_ data: Data, as delivery: WatchDelivery) -> Bool
    /// Takes back what went ``WatchDelivery/logged`` and has not arrived: Fernlet was erased.
    func dropLogged()
    /// Takes back what went ``WatchDelivery/topo`` as a file and has not arrived.
    func dropTopo()
    /// Whether the system holds something from the other device that has not been handed over yet.
    var isExpectingMore: Bool { get }
}

/// What only one device's own line has.
extension WatchTransport {
    func dropLogged() {}
    func dropTopo() {}
    var isExpectingMore: Bool { false }
}
