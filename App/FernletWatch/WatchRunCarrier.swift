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
    /// ``maxWaiting`` no new run starts.
    private(set) var waiting: [GuidedWorkoutRunState] = []
    static let maxWaiting = 5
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

    /// Takes in one message already read, and says what to send back, in order. The heart-rate ranges are not the
    /// carrier's: they stay in memory, never in this file (`WatchRunKeeper`).
    mutating func receive(_ reading: WatchLink.Reading, now: Date) -> [Reply] {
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
            return adopt(context)
        }
        // Only the context says which pairing holds, so a plan sent before an erase and delivered after it is
        // left alone.
        guard let linkID, head.linkID == linkID else { return linkID == nil ? [.needPlan] : [] }
        switch head.kind {
        case WatchLink.Kind.plan:
            guard let offered = WatchLink.body(GuidedWorkoutRunState.self, of: opened), head.names(offered) else { return [] }
            return stage(offered)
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

    private mutating func adopt(_ context: WatchContext) -> [Reply] {
        if linkID != context.linkID {
            self = WatchRunCarrier()
            linkID = context.linkID
        }
        fences = context.fences
        savesToHealth = context.savesToHealth == true
        heartRateAllowed = context.readsHeartRate
        if let run, isFenced(run) {
            continuedTitle = run.title
            continuedOnPhone = !run.isDone || waiting.contains { $0.sessionID == run.sessionID }
            self.run = nil
        }
        waiting.removeAll(where: isFenced)
        // Anything the iPhone may have missed goes again with every context; it takes each once.
        return unsent.map(Reply.state) + answer(to: context.offer)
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
    private mutating func stage(_ offered: GuidedWorkoutRunState) -> [Reply] {
        guard let grant = offered.authority, grant.carrierRaw == GuidedWorkoutRunState.CarrierToken.watch,
              !isFenced(offered), grant.epoch > run?.authority?.epoch ?? 0,
              grant.epoch >= plan?.authority?.epoch ?? 0, !offered.exercises.isEmpty else { return [] }
        plan = offered
        return [.ready(offered)]
    }

    private mutating func carryOut(
        _ request: GuidedWorkoutRunState.Request, for head: WatchMessageHead, now: Date
    ) -> [Reply] {
        guard var moving = run, moving.sessionID == head.sessionID, moving.authority?.epoch == head.authorityEpoch else {
            return [.answer(WatchAnswer(requestID: request.id, carriedOut: false))]
        }
        let answer = moving.carryOut(request, now: now)
        keep(moving)
        return [.answer(WatchAnswer(requestID: request.id, carriedOut: answer != .refused)), .state(moving)]
    }

    // MARK: On the watch

    /// Whether "Start" can start the plan: it is here, its grant counts, no run is under way, and
    /// there is room to keep it until the iPhone has saved it.
    var canStart: Bool {
        guard let plan, plan.authority != nil else { return false }
        return !isFenced(plan) && (run == nil || run?.isDone == true) && waiting.count < Self.maxWaiting
    }

    /// Starts the plan as a run this watch carries. Returns the run to send, or nil when nothing started.
    mutating func start(now: Date) -> GuidedWorkoutRunState? {
        guard canStart, var starting = plan else { return nil }
        guard starting.commit({ $0.begin(now: now) }) else { return nil }
        run = starting
        plan = nil
        continuedOnPhone = false
        isFinishSettled = false
        return starting
    }

    /// Makes one change to the run being carried. Returns the run to send, or nil when nothing moved.
    mutating func move(_ change: (inout GuidedWorkoutRunState) -> Void) -> GuidedWorkoutRunState? {
        guard var moving = run, !moving.isDone, moving.commit(change) else { return nil }
        keep(moving)
        return moving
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
    }

    /// Holds on to the run after a change: one that finished waits to be saved, one ended without logging is gone.
    private mutating func keep(_ moved: GuidedWorkoutRunState) {
        run = moved.isDone && !moved.completedNaturally ? nil : moved
        if moved.isFinishedNaturally { waiting.append(moved) }
    }
}

extension WatchContext.Offer {
    /// The offer `run` is under, or nil when it has no grant.
    init?(_ run: GuidedWorkoutRunState) {
        guard let grant = run.authority else { return nil }
        self.init(sessionID: run.sessionID, planRevision: grant.planRevision, epoch: grant.epoch)
    }
}
