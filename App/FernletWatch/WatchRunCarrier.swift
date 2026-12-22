import Foundation

/// What the watch holds and what it may do with it: the plan it was given, the run it carries, and the grant
/// both stand on (the watch plan, step 8).
///
/// The watch starts only a plan whose grant the iPhone issued and has not fenced. It never issues a grant, and
/// losing the iPhone changes nothing. Pure values and transitions, so the rules are tested without a watch;
/// compiled into the watch app, which keeps it in a file, and the iPhone app, whose tests run it.
struct WatchRunCarrier: Codable, Hashable, AppGroupRunStatePersistable {
    static let runStateFileName = "WatchRunCarrier.json"

    /// The pairing everything here belongs to; nil until the iPhone has spoken.
    var linkID: UUID?
    /// The sessions the iPhone took back.
    private(set) var fences: [WatchContext.Fence] = []
    /// The plan ready to start.
    private(set) var plan: GuidedWorkoutRunState?
    /// The run being carried, kept once finished until the person closes it.
    private(set) var run: GuidedWorkoutRunState?
    /// Finished runs the iPhone has not said it saved, oldest first. Never dropped to make room: at
    /// ``maxWaiting``, or at ``maxWaitingBytes`` together, no new run starts.
    private(set) var waiting: [GuidedWorkoutRunState] = []
    static let maxWaiting = 5
    /// The most the waiting runs may take together, as JSON before it is squeezed (owner, 2026-12-20, pick G), so an
    /// unusually long one cannot fill the watch. A run is a few kilobytes, so in practice the count is the limit.
    static let maxWaitingBytes = 1_000_000
    /// The heart-rate numbers that came with ``plan``, for its session (owner, 2026-12-20, pick A). Nil without them.
    private(set) var planZones: WatchSessionRules.HeldRanges?
    /// The heart-rate numbers of the run under way: those that came with its plan, then the latest the iPhone sent.
    /// Deleted when the run ends, and whenever the iPhone says heart rate is no longer read. Never in a run it sends.
    private(set) var zones: WatchSessionRules.HeldRanges?
    /// What the heart rate showed so far in the run under way (``WatchHeartRateFollower``), stamped on it as it finishes.
    private(set) var heartRateShown: GuidedWorkoutRunState.WatchHeartRate?
    /// The run was picked up on the iPhone; what this watch had of it is gone. Until the person closes the note.
    private(set) var continuedOnPhone = false
    /// The title of that run, for the note.
    private(set) var continuedTitle = ""
    /// The finish screen's question was answered or passed over.
    private(set) var isFinishSettled = false
    /// Whether the iPhone copies workouts to Apple Health, as it last said.
    private(set) var savesToHealth = false
    /// Whether the iPhone lets this watch read heart rate during a workout, as it last said. Optional in the file, so
    /// a carrier kept by an earlier build still opens.
    private var heartRateAllowed: Bool?
    /// Whether the iPhone lets this watch read heart rate during a workout, as it last said.
    var readsHeartRate: Bool { heartRateAllowed == true }
    /// Whether the iPhone would ask "Going outside?" for ``plan`` (watch plan step 10, pick A); nil for no, and from an
    /// earlier build.
    private var planOutdoor: Bool?
    /// Whether the iPhone shows distances in miles, as it last said; nil for kilometres, and from an earlier build.
    private var imperialUnits: Bool?
    /// Whether the iPhone keeps new routes, as it last said. The watch sends a route either way (pick E): the iPhone
    /// decides. Nil from an earlier build.
    private var routesSaved: Bool?
    /// The finished outdoor runs' distance, climb and line, one for each waiting run that has them, deleted with it.
    /// Optional in the file, so a carrier kept by an earlier build still opens.
    private var routesKept: [WatchRoute]?
    /// The suggested workout the person left behind with the place it was for (watch plan step 10b, pick P): its plan is not
    /// taken again. Nil once the iPhone offers anything else, and in a file kept by an earlier build.
    private var passedUp: WatchContext.Offer?
    /// The iPhone's Fernlet writes a newer form than this build reads.
    private(set) var needsUpdate = false
    var updatedAt = Date(timeIntervalSince1970: 0)

    // MARK: From the iPhone

    /// What the watch sends back after a message.
    enum Reply: Equatable {
        case ready(GuidedWorkoutRunState)
        case needPlan
        case answer(WatchAnswer)
        case state(GuidedWorkoutRunState)
    }

    /// Takes in one message and says what to send back, in order.
    mutating func receive(_ data: Data, now: Date) -> [Reply] {
        receive(WatchLink.read(data), now: now)
    }

    /// Takes in one message already read, and says what to send back, in order.
    mutating func receive(_ reading: WatchLink.Reading, now: Date) -> [Reply] {
        defer { tidy() }
        switch reading {
        case .tooNew:
            needsUpdate = true
            return []
        case .unknownKind, .unreadable: return []
        case .message(let head, let opened):
            needsUpdate = false
            guard head.sender == GuidedWorkoutRunState.CarrierToken.phone else { return [] }
            return take(head, opened, now: now)
        }
    }

    private mutating func take(_ head: WatchMessageHead, _ opened: Data, now: Date) -> [Reply] {
        if head.kind == WatchLink.Kind.context {
            guard let context = WatchLink.body(WatchContext.self, of: opened) else { return [] }
            let isOld = context.arrival?.isSuggestion == true && context.arrival?.isOld(sentAt: head.sentAt, now: now) == true
            return adopt(context, isOld: isOld)
        }
        // Only the context says which pairing holds, so a plan sent before an erase and delivered after it is
        // left alone.
        guard let linkID, head.linkID == linkID else { return linkID == nil ? [.needPlan] : [] }
        switch head.kind {
        case WatchLink.Kind.plan:
            guard let body = WatchLink.body(WatchPlanBody.self, of: opened), head.names(body.run) else { return [] }
            return stage(body.run, zones: body.zones, outdoor: body.outdoor == true)
        case WatchLink.Kind.zones:
            guard WatchSessionRules.takesRanges(head, for: self), let run,
                  let sent = WatchLink.body(WatchZoneRanges.self, of: opened), sent.aims.count <= WatchZoneRanges.maxAims else { return [] }
            zones = WatchSessionRules.HeldRanges(sessionID: run.sessionID, ranges: sent)
            return []
        case WatchLink.Kind.request:
            guard let request = WatchLink.body(GuidedWorkoutRunState.Request.self, of: opened) else { return [] }
            return carryOut(request, for: head, now: now)
        case WatchLink.Kind.saved:
            // Only up to the change the iPhone has seen: an answer given since still has to reach it.
            waiting.removeAll {
                $0.sessionID == head.sessionID && $0.authority?.epoch == head.authorityEpoch
                    && ($0.authority?.seq ?? 0) <= head.seq ?? Int.max
            }
            return []
        default: return []
        }
    }

    /// `isOld`: it offers a suggestion for an arrival too long ago, so that offer is left alone until it is made again.
    private mutating func adopt(_ context: WatchContext, isOld: Bool) -> [Reply] {
        if linkID != context.linkID {
            self = WatchRunCarrier()
            linkID = context.linkID
        }
        fences = context.fences
        savesToHealth = context.savesToHealth == true
        heartRateAllowed = context.readsHeartRate
        imperialUnits = context.usesImperial
        routesSaved = context.savesNewRoutes
        if let run, isFenced(run) {
            continuedTitle = run.title
            continuedOnPhone = !run.isDone || waiting.contains { $0.sessionID == run.sessionID }
            self.run = nil
        }
        waiting.removeAll(where: isFenced)
        // Anything the iPhone may have missed goes again with every context; it takes each once.
        if passedUp != context.offer { passedUp = nil }
        return unsent.map(Reply.state) + answer(to: isOld || passedUp != nil ? nil : context.offer)
    }

    private func isFenced(_ run: GuidedWorkoutRunState) -> Bool { fences.contains { $0.covers(run) } }

    /// What the watch says to the plan the context names.
    private mutating func answer(to offer: WatchContext.Offer?) -> [Reply] {
        guard let offer else {
            plan = nil
            return []
        }
        if let plan, offer == WatchContext.Offer(plan) { return [.ready(plan)] }
        plan = nil
        let begun = ([run].compactMap(\.self) + waiting).contains { WatchContext.Offer($0) == offer }
        return begun ? [] : [.needPlan]
    }

    /// The runs the iPhone should have: those waiting to be saved, and the one under way.
    var unsent: [GuidedWorkoutRunState] {
        waiting + (run?.isDone == false ? [run].compactMap(\.self) : [])
    }

    /// Keeps `offered` ready to start, and says so. A plan the watch is already carrying, or whose grant does
    /// not count any more, or older than the one held, is not taken.
    private mutating func stage(_ offered: GuidedWorkoutRunState, zones sent: WatchZoneRanges?, outdoor: Bool) -> [Reply] {
        guard let grant = offered.authority, grant.carrierRaw == GuidedWorkoutRunState.CarrierToken.watch,
              !isFenced(offered), grant.epoch > run?.authority?.epoch ?? 0,
              grant.epoch >= plan?.authority?.epoch ?? 0, !offered.exercises.isEmpty,
              passedUp == nil || passedUp != WatchContext.Offer(offered) else { return [] }
        plan = offered
        planOutdoor = outdoor ? true : nil
        planZones = sent.flatMap { $0.aims.count <= WatchZoneRanges.maxAims ? .init(sessionID: offered.sessionID, ranges: $0) : nil }
        return [.ready(offered)]
    }

    private mutating func carryOut(
        _ request: GuidedWorkoutRunState.Request, for head: WatchMessageHead, now: Date
    ) -> [Reply] {
        guard var moving = run, moving.sessionID == head.sessionID, moving.authority?.epoch == head.authorityEpoch else {
            return [.answer(WatchAnswer(requestID: request.id, carriedOut: false))]
        }
        let answer = moving.carryOut(request, now: now)
        let kept = keep(moving)
        return [.answer(WatchAnswer(requestID: request.id, carriedOut: answer != .refused)), .state(kept)]
    }

    // MARK: On the watch

    /// Whether "Start" can start the plan: it is here, its grant counts, no run is under way, and
    /// there is room to keep it until the iPhone has saved it.
    var canStart: Bool {
        guard let plan, plan.authority != nil else { return false }
        return !isFenced(plan) && (run == nil || run?.isDone == true) && !isFull
    }

    /// The person left the place `offer`'s workout was suggested for: it is let go, and not taken again. Whether it was the
    /// plan here.
    mutating func passUp(_ offer: WatchContext.Offer) -> Bool {
        passedUp = offer
        guard let plan, WatchContext.Offer(plan) == offer else { return false }
        self.plan = nil
        tidy()
        return true
    }

    /// Whether the finished runs waiting for the iPhone leave no room for another: ``maxWaiting`` of them, or
    /// ``maxWaitingBytes`` together.
    var isFull: Bool { waiting.count >= Self.maxWaiting || waitingBytes >= Self.maxWaitingBytes }

    /// What the waiting runs and their routes take together, as JSON (pick F: a route counts with its workout). One
    /// that cannot be written counts as full.
    var waitingBytes: Int {
        let encoder = JSONEncoder()
        let runs = waiting.reduce(0) { total, run in total + ((try? encoder.encode(run))?.count ?? Self.maxWaitingBytes) }
        return routes.reduce(runs) { total, route in total + ((try? encoder.encode(route))?.count ?? Self.maxWaitingBytes) }
    }

    // MARK: Outdoors

    /// Whether Start asks "Going outside?" (watch plan step 10, picks A and I): the plan can start, the iPhone would ask
    /// about it, workouts go to Apple Health, and the workout session can run (`canRun`), without which watchOS puts the
    /// app to sleep with the wrist down and the GPS with it.
    func asksGoingOutside(canRun: Bool) -> Bool {
        canStart && planOutdoor == true && savesToHealth && canRun
    }

    /// Whether the iPhone shows distances in miles.
    var usesImperial: Bool { imperialUnits == true }

    /// Whether the iPhone keeps new routes, as it last said.
    var savesNewRoutes: Bool { routesSaved == true }

    /// The finished outdoor runs' distance, climb and line, waiting with their runs.
    var routes: [WatchRoute] { routesKept ?? [] }

    /// What a state message about `run` carries: the run, and for a finished run outdoors with a line, what the line
    /// adds up to and that the line follows (step 10, shape 5). Never a field of the run itself.
    func stateBody(for run: GuidedWorkoutRunState) -> WatchStateBody {
        guard let route = route(of: run) else { return WatchStateBody(run: run) }
        return WatchStateBody(run: run, outdoor: route.summary, line: true)
    }

    /// The route file that goes with `run`'s state, every time it goes (pick E: whatever "Save new routes" says); nil
    /// when no line waits with it.
    func routeBody(for run: GuidedWorkoutRunState) -> WatchRouteBody? {
        route(of: run).map {
            WatchRouteBody(dayKey: run.committedDayKey, plannedWorkoutID: run.plannedWorkoutID, line: $0.line, fast: $0.fast,
                           startedAt: run.startedAt, finishedAt: run.finishedAt)
        }
    }

    /// The line waiting with the finished run `run`.
    private func route(of run: GuidedWorkoutRunState) -> WatchRoute? {
        guard run.isFinishedNaturally else { return nil }
        return routes.first { $0.sessionID == run.sessionID }
    }

    /// Keeps `route` with its waiting run, in place of one it had. Nothing for a run that isn't waiting.
    mutating func keepRoute(_ route: WatchRoute) {
        guard waiting.contains(where: { $0.sessionID == route.sessionID }) else { return }
        routesKept = routes.filter { $0.sessionID != route.sessionID } + [route]
    }

    // MARK: Starting and moving

    /// Starts the plan as a run this watch carries, outdoors as `outdoor` when the plan asks about it (nil: inside, as
    /// before). Returns the run to send, or nil when nothing started.
    mutating func start(now: Date, outdoor: GuidedOutdoorActivity? = nil) -> GuidedWorkoutRunState? {
        guard canStart, var starting = plan else { return nil }
        let outside = planOutdoor == true ? outdoor?.rawValue : nil
        guard starting.commit({
            $0.outdoorRaw = outside
            $0.begin(now: now)
        }) else { return nil }
        run = starting
        zones = planZones?.sessionID == starting.sessionID ? planZones : nil
        heartRateShown = nil
        plan = nil
        planZones = nil
        planOutdoor = nil
        continuedOnPhone = false
        isFinishSettled = false
        return starting
    }

    /// Makes one change to the run being carried. Returns the run to send, or nil when nothing moved.
    mutating func move(_ change: (inout GuidedWorkoutRunState) -> Void) -> GuidedWorkoutRunState? {
        guard var moving = run, !moving.isDone, moving.commit(change) else { return nil }
        defer { tidy() }
        return keep(moving)
    }

    /// Keeps what the heart rate showed so far in the run under way, to go with it when it finishes. Nothing for
    /// another run, without heart rate, or once it is over.
    mutating func noteHeartRate(_ shown: GuidedWorkoutRunState.WatchHeartRate?, for sessionID: UUID) {
        guard readsHeartRate, let run, !run.isDone, run.sessionID == sessionID else { return }
        heartRateShown = shown?.isEmpty == false ? shown : nil
    }

    /// Adds what the person answered to the finished run, which goes to the iPhone once more. Returns the run to
    /// send, or nil when nothing changed.
    mutating func answerFinish(_ answer: (inout GuidedWorkoutRunState) -> Void) -> GuidedWorkoutRunState? {
        guard var finished = run, finished.isFinishedNaturally, finished.commit(answer) else { return nil }
        run = finished
        waiting.removeAll { $0.sessionID == finished.sessionID }
        waiting.append(finished)
        return finished
    }

    /// Leaves the finish screen's question.
    mutating func settleFinish() { isFinishSettled = true }

    /// Whether the finished run on screen has still to reach the iPhone's log.
    var isRunWaiting: Bool { run.map { run in waiting.contains { $0.sessionID == run.sessionID } } ?? false }

    /// Closes the finished run's last screen, or the note that it went on on the iPhone.
    mutating func close() {
        if run?.isDone == true { run = nil }
        continuedOnPhone = false
        tidy()
    }

    /// Holds on to the run after a change: one that finished waits to be saved, with what its heart rate showed, and
    /// one ended without logging is gone. Returns the run as kept.
    private mutating func keep(_ moved: GuidedWorkoutRunState) -> GuidedWorkoutRunState {
        var kept = moved
        if kept.isFinishedNaturally, run?.isDone == false, kept.watchHeartRate == nil, readsHeartRate {
            kept.watchHeartRate = heartRateShown
        }
        run = kept.isDone && !kept.completedNaturally ? nil : kept
        if kept.isFinishedNaturally { waiting.append(kept) }
        return kept
    }

    /// Deletes the heart-rate numbers and what the heart rate showed once they no longer belong to anything: the plan's
    /// with another plan or none, the run's once it ended or another began, and all of them once the iPhone says heart
    /// rate is not read. A route goes with its run: once saved, or taken back by the iPhone (step 10, G).
    private mutating func tidy() {
        let underWay = run?.isDone == false ? run?.sessionID : nil
        if planZones?.sessionID != plan?.sessionID || !readsHeartRate { planZones = nil }
        if plan == nil { planOutdoor = nil }
        if let kept = routesKept {
            let left = kept.filter { route in waiting.contains { $0.sessionID == route.sessionID } }
            routesKept = left.isEmpty ? nil : left
        }
        zones = WatchSessionRules.keeps(zones, for: self)
        if underWay == nil || !readsHeartRate { heartRateShown = nil }
    }
}

extension WatchContext.Offer {
    /// The offer `run` is under, or nil when it has no grant.
    init?(_ run: GuidedWorkoutRunState) {
        guard let grant = run.authority else { return nil }
        self.init(sessionID: run.sessionID, planRevision: grant.planRevision, epoch: grant.epoch)
    }
}
