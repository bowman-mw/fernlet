import Foundation
import Observation
import FernletDomainModel
import FernletFoundation

/// The iPhone's end of the line to the Apple Watch: the grants it issued (``WatchDesk``), kept in a file on this
/// iPhone, and the request the watch has not answered yet.
///
/// Off until the app starts it at launch, so a store in a test or a preview speaks to no watch.
@Observable
final class WatchPhoneLink {
    /// The grants, or nil when their file is there and cannot be read yet (the phone was not unlocked since it
    /// started). Nothing is sent then: a new pairing would make the watch erase itself.
    private(set) var desk: WatchDesk?
    /// The request the watch has not answered yet.
    private(set) var asking: UUID?
    @ObservationIgnored private var askedAt = Date(timeIntervalSince1970: 0)
    /// How long an answer is waited for. One that got lost must not leave this iPhone's buttons dead; a tap after
    /// it is a new request, which the watch refuses if its run has moved since.
    static let answerWait: TimeInterval = 5
    /// Whether workouts are copied to Apple Health, as the next context tells the watch.
    @ObservationIgnored var savesToHealth = false
    /// Whether the watch may read heart rate during a workout, as the next context tells it.
    @ObservationIgnored var readsHeartRate = false
    /// Whether "Save new routes" is on and whether distances read in miles, as the next context tells the watch (watch
    /// plan step 10).
    @ObservationIgnored var savesNewRoutes = false
    @ObservationIgnored var usesImperial = false
    /// The arrival that goes with the plan on offer, as the next context tells the watch (step 10b, pick P); the workout
    /// suggested for it; and what the last look at arriving found. In memory only.
    @ObservationIgnored var arrival: WatchContext.Arrival?
    @ObservationIgnored var suggestion: WatchSuggestion?
    @ObservationIgnored var arrivalSeen: WatchArrivalSeen?
    /// About how many minutes the workout on offer takes, and whether the day is one for resting, as the next list tells the
    /// watch (step 11, pick A). In memory only: a decoy leaves both as they were.
    @ObservationIgnored var nextMinutes: Int?
    @ObservationIgnored var restDay: RestDay?
    /// What saves a breathing session done on the watch to Apple Health; nil in a test or a preview.
    @ObservationIgnored var mindful: (any WatchMindfulSaving)?
    /// The breathing sessions on their way to Apple Health: their ids are noted once that is settled.
    @ObservationIgnored var savingBreaths: Set<UUID> = []
    /// What the watch logged is being taken in just now; and the last save of it failed, so it is in memory alone.
    @ObservationIgnored var isTaking = false
    @ObservationIgnored var hasUnsaved = false
    /// Whether no list may go: it would count what the watch still adds on top, or have it delete what is not saved here.
    var holdsList: Bool { isTaking || hasUnsaved }
    /// The context and the list as last handed over, which the system keeps as one, and what that list said.
    @ObservationIgnored private var lastContext: Data?
    @ObservationIgnored private var lastList: Data?
    @ObservationIgnored private var listSent: WatchListBody?

    /// Whether `dayKey` is a day for resting.
    struct RestDay: Equatable {
        let dayKey: String
        let isRestDay: Bool
    }

    /// The watch's Fernlet writes a newer form than this one reads.
    private(set) var needsUpdate = false
    /// Where the watch stands, as Move's cards say it (watch plan step 9, F). Read from the line when it changes, when
    /// a message comes and when the app comes to the front: never counted on to wake this iPhone.
    private(set) var reach = WatchReach.none
    @ObservationIgnored private(set) var transport: (any WatchTransport)?
    @ObservationIgnored private let file: AppGroupRunStateStore<WatchDesk>

    init(directory: URL?) {
        file = AppGroupRunStateStore<WatchDesk>(directory: directory)
    }

    /// Whether there is a watch with Fernlet to speak to, and the grants are readable.
    var isOn: Bool { transport?.hasCounterpart == true && open() != nil }

    func start(over transport: any WatchTransport) {
        self.transport = transport
        transport.start()
        noteReach()
    }

    /// Reads ``reach`` from the line again; writes only a change, so a redraw is not set off for nothing.
    func noteReach() {
        let now = WatchReach(transport)
        if reach != now { reach = now }
    }

    /// The grants, read from their file the first time, or begun when there is none. A new pairing is used only
    /// once it is on disk: another one after a relaunch would make the watch erase itself.
    func open() -> WatchDesk? {
        if let desk { return desk }
        if let kept = file.read() {
            desk = kept
        } else if !file.hasFile {
            let begun = WatchDesk()
            if file.write(begun) { desk = begun }
        }
        return desk
    }

    /// Makes one change to the grants and keeps it. Returns false when nothing changed, or when it could not be
    /// kept: a grant lost at a relaunch would be issued twice, so one that is not on disk is not sent.
    func change(_ change: (inout WatchDesk) -> Bool) -> Bool {
        guard var next = open(), change(&next) else { return false }
        guard file.write(next) else {
            FernletAuditLog.log("watch.desk.write.failed")
            return false
        }
        desk = next
        return true
    }

    func send<Body: Encodable>(_ head: WatchMessageHead, _ body: Body, as delivery: WatchDelivery) -> Bool {
        guard let transport, transport.hasCounterpart else { return false }
        do {
            return transport.send(try WatchLink.write(head, body), as: delivery)
        } catch {
            FernletAuditLog.log("watch.message.encode.failed", context: ["kind": head.kind])
            return false
        }
    }

    /// Sends bytes already written, live or not at all.
    func sendLive(_ data: Data) -> Bool {
        guard let transport, transport.hasCounterpart else { return false }
        return transport.send(data, as: .live)
    }

    func noteAsked(_ id: UUID?, now: Date = Date()) {
        asking = id
        askedAt = now
    }

    /// Whether a request is still out, so another tap waits its turn.
    func isAwaitingAnswer(now: Date = Date()) -> Bool {
        asking != nil && abs(now.timeIntervalSince(askedAt)) < Self.answerWait
    }
    func noteNeedsUpdate(_ needed: Bool) { needsUpdate = needed }

    /// Fernlet is being erased: forgets every grant and starts a new pairing, which the next context tells the
    /// watch. Returns false when the old file is still there.
    func wipe() -> Bool {
        asking = nil
        arrival = nil
        suggestion = nil
        arrivalSeen = nil
        nextMinutes = nil
        restDay = nil
        savingBreaths = []
        hasUnsaved = false
        // The next context goes alone, so the system keeps no list from before.
        lastContext = nil
        lastList = nil
        listSent = nil
        desk = nil
        let cleared = file.clear()
        if cleared, isOn { sendContext() }
        return cleared
    }

    /// Tells the watch where things stand: which grants count and which plan it should hold.
    func sendContext() {
        guard let desk else { return }
        let head = WatchMessageHead(kind: WatchLink.Kind.context, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                    linkID: desk.linkID, sentAt: Date())
        var context = desk.context
        context.savesToHealth = savesToHealth
        context.readsHeartRate = readsHeartRate
        context.savesNewRoutes = savesNewRoutes
        context.usesImperial = usesImperial
        context.arrival = context.offer == nil ? nil : arrival
        let before = lastContext
        guard let transport, transport.hasCounterpart, let data = try? WatchLink.write(head, context) else { return }
        // Noted before it goes: the watch may answer before the sending returns.
        lastContext = data
        guard !transport.send(data, as: lastList.map { .latestWithList($0) } ?? .latest) else { return }
        lastContext = before
        FernletAuditLog.log("watch.context.notSent")
    }

    /// Sends the watch `list`, with the ids of what this iPhone took from it, unless it has just that. The context goes with
    /// it as it last went, byte for byte: the system keeps the two as one, and the watch answers only a new context.
    func sendList(_ list: WatchList) {
        guard let desk = open(), let transport, transport.hasCounterpart else { return }
        let got = desk.got
        let body = WatchListBody(list: list, got: got.isEmpty ? nil : got)
        guard body != listSent else { return }
        if lastContext == nil { sendContext() }
        let head = WatchMessageHead(kind: WatchLink.Kind.list, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                    linkID: desk.linkID, sentAt: Date())
        guard let lastContext, let data = try? WatchLink.write(head, body) else { return }
        // Noted before it goes, as the context is.
        lastList = data
        listSent = body
        guard !transport.send(lastContext, as: .latestWithList(data)) else { return }
        listSent = nil
        FernletAuditLog.log("watch.list.notSent")
    }

    /// Notes that the check-in `id` was changed in place at `date`, so one tapped before that on the watch, and only now
    /// here, does not change it back. Nothing without a watch.
    func noteCheckIn(_ id: UUID, at date: Date) {
        guard transport != nil else { return }
        if !change({ $0.noteCheckIn(id, at: date); return true }) { FernletAuditLog.log("watch.checkIn.notNoted") }
    }

    /// Sends the plan on offer, if any, with the heart-rate numbers `zones` works out for it (owner, 2026-12-20,
    /// pick A), so a watch that starts it with this iPhone out of reach has them, and whether `outdoor` says the iPhone
    /// would ask "Going outside?" about it (step 10, pick A).
    func sendPlan(zones: (GuidedWorkoutRunState) -> WatchZoneRanges? = { _ in nil },
                  outdoor: (GuidedWorkoutRunState) -> Bool = { _ in false }) {
        guard let desk, let offered = desk.offered else { return }
        let head = WatchMessageHead.about(offered, kind: WatchLink.Kind.plan, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                          linkID: desk.linkID, now: Date())
        let body = WatchPlanBody(run: offered, zones: zones(offered), outdoor: outdoor(offered) ? true : nil)
        if !send(head, body, as: .plan) { FernletAuditLog.log("watch.plan.notSent") }
    }
}

/// The guided workout on the Apple Watch, from the iPhone's side (the watch plan, step 8).
///
/// Today's approved workout goes to the watch with a grant. Once the watch has started it, this iPhone shows the
/// run the watch sends and asks the watch for every change; it moves nothing itself. A run that finished there is
/// logged here, once, under its own session id.
extension FernletStore {

    /// Opens the line, at launch. `mindful` saves a breathing session done on the watch.
    func startWatchLink(over transport: any WatchTransport, mindful: (any WatchMindfulSaving)? = nil) {
        watchLink.mindful = mindful
        transport.onMessage = { [weak self] in self?.receiveFromWatch($0) }
        transport.onChange = { [weak self] in self?.watchReachChanged() }
        // The first context carries them; only a later change sends the context and the plan again.
        _ = noteOutdoorSettingsForWatch()
        watchLink.start(over: transport)
    }

    private func watchReachChanged() {
        watchLink.noteReach()
        wantWorldMapsForWatch()
        guard watchLink.isOn else { return }
        // A request that went out to a watch that has left is not waited for.
        if watchLink.transport?.isReachable != true { watchLink.noteAsked(nil) }
        offerTodaysPlanToWatch()
        // In a decoy nothing is offered anew, and the watch hears of no arrival.
        if duressSessionActive { watchLink.arrival = nil }
        watchLink.sendContext()
        sendListToWatch()
    }

    // MARK: Offering today's workout

    /// Keeps the watch's copy of today's workout up to date: called whenever the plan, its approval or its
    /// completions change, and whenever today's planned workouts do. Sends nothing when the watch already has it.
    func offerTodaysPlanToWatch() {
        guard watchLink.isOn, !duressSessionActive else { return }
        let run = nextRunForWatch()
        watchLink.nextMinutes = minutesOfNextRunForWatch()
        // After the context below, which says what the minutes are of.
        defer { sendListToWatch() }
        let savesToHealth = healthSyncCoordinator.copiesWorkouts
        let readsHeartRate = watchReadsHeartRate()
        let healthChanged = watchLink.savesToHealth != savesToHealth || watchLink.readsHeartRate != readsHeartRate
        watchLink.savesToHealth = savesToHealth
        watchLink.readsHeartRate = readsHeartRate
        let outdoorsChanged = noteOutdoorSettingsForWatch()
        let planChanged = watchLink.change({ $0.offer(run) }), arrival = arrivalForWatch()
        let arrivalChanged = watchLink.arrival != arrival
        watchLink.arrival = arrival
        guard planChanged else {
            guard healthChanged || outdoorsChanged || arrivalChanged else { return }
            watchLink.sendContext()
            // The word alone needs no new plan.
            guard healthChanged || outdoorsChanged else { return }
            // The plan again, so it carries the heart-rate numbers as they now are, or none.
            sendPlanToWatch()
            return
        }
        watchLink.sendContext()
        sendPlanToWatch()
    }

    /// Notes "Save new routes" and the distance unit for the next context (watch plan step 10). Whether either changed.
    private func noteOutdoorSettingsForWatch(defaults: UserDefaults = .standard) -> Bool {
        let saves = WorldMapPreferences.saveNewRoutes(in: defaults), imperial = WorkoutMeasurementEntry.usesImperial
        let changed = watchLink.savesNewRoutes != saves || watchLink.usesImperial != imperial
        watchLink.savesNewRoutes = saves
        watchLink.usesImperial = imperial
        return changed
    }

    /// Sends the watch the plan on offer, with its heart-rate numbers and whether it asks "Going outside?".
    private func sendPlanToWatch() {
        let reads = watchReadsHeartRate()
        watchLink.sendPlan(zones: { [self] in zoneRangesForWatchPlan($0, reads: reads) },
                           outdoor: { [self] in watchOffersOutdoor($0) })
    }

    /// The workout the watch's first page offers, as a run that has not begun. The next session of today's approved
    /// plan comes first, as before; then today's first planned workout the runner can walk, in the order Move lists
    /// them: one the person planned, pasted from a coach or an AI, took from a friend or repeated. Never the one under
    /// way here or on the watch, nor one already done. With none due, the workout suggested for the gym or home the person
    /// arrived at (step 10b, pick P; `FernletStore+WatchArrival.swift`). Nil when there is none.
    func nextRunForWatch() -> GuidedWorkoutRunState? {
        guard let next = nextSessionForWatch() else { return suggestedRunForWatch() }
        watchLink.suggestion = nil
        return newGuidedRun(for: next.session, unfueled: false, link: next.link)
    }

    /// About how many minutes the workout ``nextRunForWatch()`` just made takes, as Move says it; nil when there is none.
    private func minutesOfNextRunForWatch() -> Int? {
        guard let session = nextSessionForWatch()?.session ?? watchLink.suggestion?.session else { return nil }
        return WorkoutSessionTime.minutes(of: session.exercises, goal: settings.selectedGoal)
    }

    /// Whether the watch asks "Going outside?" after Start for `run` (watch plan step 10, pick A): it is the workout on
    /// offer, and this iPhone's Ready screen would ask about it (``GuidedOutdoorChoice/isOffered(for:planActivity:)``).
    func watchOffersOutdoor(_ run: GuidedWorkoutRunState) -> Bool {
        if let suggested = watchLink.suggestion?.session, suggested.id == run.sessionID {
            return GuidedOutdoorChoice.isOffered(for: suggested, planActivity: nil)
        }
        guard let next = nextSessionForWatch(), next.session.id == run.sessionID else { return false }
        let activity = (next.link ?? plannedRunLink(for: next.session))?.activity
        return GuidedOutdoorChoice.isOffered(for: next.session, planActivity: activity)
    }

    /// The session ``nextRunForWatch()`` makes its run from, with a planned workout's link; nil when there is none.
    private func nextSessionForWatch() -> (session: WorkoutProgram.SessionSuggestion, link: PlannedRunLink?)? {
        let underWay = guidedRunState?.isDone == false ? guidedRunState : nil
        if isTodaysGuidedPlanApproved, let session = currentGuidedWorkoutPlan?.sessions.first(where: {
            !guidedCompletedSessionIDs.contains($0.id) && $0.id != guidedRunState?.sessionID
        }) {
            return (session, nil)
        }
        let planned = day.plannedWorkouts.first { PlannedWorkoutRun.canGuide($0) && $0.id != underWay?.plannedWorkoutID }
        guard let planned, let built = plannedSession(for: planned, date: todayKey) else { return nil }
        return (built.session, built.link)
    }

    /// Whether the watch may read heart rate during a workout: the same rule as this iPhone's lifts and kept results
    /// (`WorkoutZonePreferences.usesHeartRateFully`), not the switch alone, with workouts shared with Apple Health and
    /// no decoy open. Someone who turned the switch on before it did all it does now is not read on the watch until
    /// they say yes.
    func watchReadsHeartRate(defaults: UserDefaults = .standard) -> Bool {
        !duressSessionActive && WorkoutZonePreferences.current(in: defaults).usesHeartRateFully && isWorkoutHealthSharingEnabled
    }

    /// `sessionID` was started on this iPhone, so the watch must not start it too.
    func keepGuidedRunHere(_ sessionID: UUID) {
        guard watchLink.transport != nil else { return }
        if watchLink.change({ $0.startedHere(sessionID) }) { watchLink.sendContext() }
        // Any workout begun here ends the arrival's offer.
        watchArrivalMayHaveChanged()
    }

    // MARK: A run the watch carries

    /// Whether the run shown is the watch's to move.
    var isGuidedRunOnWatch: Bool { guidedRunState?.isCarriedByWatch == true }

    /// Sends the person's tap to the watch when the run is the watch's to move, one at a time. False when the
    /// run is this iPhone's, which then makes the change itself.
    func askWatch(_ action: String, seconds: Int? = nil, stepID: UUID? = nil) -> Bool {
        requestOfWatch(action, seconds: seconds, stepID: stepID) != .notTheWatchs
    }

    /// What became of a tap on a run the watch may carry.
    enum WatchRequestOutcome: Equatable {
        /// The run is this iPhone's: it makes the change itself.
        case notTheWatchs
        /// Sent: the watch moves the run, and this iPhone shows what it sends back.
        case sent
        /// The watch's run, and nothing went: a request is still out, the run is over, or the watch is out of reach.
        case notSent
    }

    /// Sends the person's tap to the watch when the run is the watch's to move, one at a time, and says what
    /// became of it. `stepID` names a "Do this now"'s exercise.
    func requestOfWatch(_ action: String, seconds: Int? = nil, stepID: UUID? = nil) -> WatchRequestOutcome {
        guard let run = guidedRunState, run.isCarriedByWatch else { return .notTheWatchs }
        guard !watchLink.isAwaitingAnswer(), !run.isDone, let desk = watchLink.open() else { return .notSent }
        let request = GuidedWorkoutRunState.Request(id: UUID(), actionRaw: action, seconds: seconds,
                                                    seenSeq: run.authority?.seq ?? 0, stepID: stepID)
        var head = WatchMessageHead.about(run, kind: WatchLink.Kind.request, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                          linkID: desk.linkID, now: Date())
        head.requestID = request.id
        // Noted before it goes: the answer may be back before the sending returns.
        watchLink.noteAsked(request.id)
        guard watchLink.send(head, request, as: .live) else {
            watchLink.noteAsked(nil)
            return .notSent
        }
        return .sent
    }

    /// Takes in one message from the watch.
    func receiveFromWatch(_ data: Data) {
        guard let desk = watchLink.open() else { return }
        switch WatchLink.read(data) {
        case .tooNew: watchLink.noteNeedsUpdate(true)
        case .unknownKind, .unreadable: FernletAuditLog.log("watch.message.ignored")
        case .message(let head, let opened):
            guard head.sender == GuidedWorkoutRunState.CarrierToken.watch else { return }
            watchLink.noteNeedsUpdate(false)
            watchLink.noteReach()
            if head.linkID == desk.linkID {
                take(head, opened)
            } else if head.kind == WatchLink.Kind.needPlan {
                // It does not know this pairing yet. The context tells it, and it asks again if it needs the plan.
                watchLink.sendContext()
            }
        }
    }

    private func take(_ head: WatchMessageHead, _ opened: Data) {
        switch head.kind {
        // The plan alone: the watch asks on hearing a context, so another one here would have it ask for ever.
        case WatchLink.Kind.needPlan: sendPlanToWatch()
        case WatchLink.Kind.ready:
            if !watchLink.change({ $0.noteReady(head) }) { FernletAuditLog.log("watch.ready.forAnotherPlan") }
        case WatchLink.Kind.answer:
            guard let answer = WatchLink.body(WatchAnswer.self, of: opened), answer.requestID == watchLink.asking else { return }
            watchLink.noteAsked(nil)
        case WatchLink.Kind.state:
            guard let body = WatchLink.body(WatchStateBody.self, of: opened), head.names(body.run) else { return }
            takeFromWatch(body)
            sendZoneRanges(for: body.run)
        case WatchLink.Kind.route:
            guard let body = WatchLink.body(WatchRouteBody.self, of: opened) else { return }
            takeLineFromWatch(head, body)
        case WatchLink.Kind.needMap:
            guard let ask = WatchLink.body(WatchMapAsk.self, of: opened) else { return }
            answerWatchMap(ask)
        case WatchLink.Kind.logged:
            guard let body = WatchLink.body(WatchLoggedBody.self, of: opened) else { return }
            takeLoggedFromWatch(body)
        default: return
        }
    }

    /// A run as the watch sent it, with what a finished run outdoors adds (step 10): logged with the watch's distance,
    /// climb and parts, and said to be saved once it is in the log and, when its line follows, the line is handled too.
    private func takeFromWatch(_ body: WatchStateBody) {
        let run = body.run
        guard let verdict = watchLink.open()?.verdict(on: run, over: guidedRunState) else { return }
        switch verdict {
        case .ignore: return
        case .show:
            watchLink.noteAsked(nil)
            showWatchRun(run)
            return
        case .save: showWatchRun(run)
        case .saveQuietly, .alreadySaved: break
        }
        if verdict != .alreadySaved {
            let wasLogged = isWatchRunLogged(run)
            logWatchRun(run, outdoors: body.outdoor)
            if !wasLogged, isWatchRunLogged(run) { learnFromWatchRun(run) }
        }
        // The watch lets its copy go on this word, so it is given only for a workout that is in the log.
        guard isWatchRunLogged(run) else { return }
        applyWatchAnswers(of: run)
        if !watchLink.change({ $0.noteSaved(run.sessionID); return true }) { return }
        // The watch deletes the line with its run on this word, so a run whose line follows waits for the line.
        if body.line == true {
            fileWaitingWatchLine(of: run)
            guard watchLink.desk?.hasLine(run.sessionID) == true else { return }
        }
        guard let desk = watchLink.desk else { return }
        sayWatchRunSaved(WatchMessageHead.about(run, kind: WatchLink.Kind.saved, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                                linkID: desk.linkID, now: Date()))
    }

    /// Tells the watch the finished run `about` names is in the log (and its line, if it had one, handled), so it can
    /// let both go. Only up to the change `about` names.
    func sayWatchRunSaved(_ about: WatchMessageHead) {
        guard let desk = watchLink.desk else { return }
        let head = WatchMessageHead(kind: WatchLink.Kind.saved, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                    linkID: desk.linkID, sessionID: about.sessionID, planRevision: about.planRevision,
                                    authorityEpoch: about.authorityEpoch, seq: about.seq, sentAt: Date())
        if !watchLink.send(head, WatchNothing(), as: .result) { FernletAuditLog.log("watch.saved.notSent") }
    }

    /// Sends the watch the heart-rate numbers of its workout, live, while it carries the workout and may read heart rate
    /// (owner, 2026-12-20, pick A): the ranges its cardio parts aim for, the two lifting lines and the "Zone nudges"
    /// switch. The numbers alone: the maximum they come from stays here. Again after every change the watch reports, so
    /// a change of zones or of the switch reaches it; the watch keeps them with the workout until it ends.
    private func sendZoneRanges(for run: GuidedWorkoutRunState) {
        guard let ranges = zoneRangesForWatch(run, reads: watchReadsHeartRate()), let desk = watchLink.desk else { return }
        let head = WatchMessageHead.about(run, kind: WatchLink.Kind.zones, sender: GuidedWorkoutRunState.CarrierToken.phone,
                                          linkID: desk.linkID, now: Date())
        // Live only: nothing on the way keeps it, and a watch out of reach gets it with its next change.
        if !watchLink.send(head, ranges, as: .live) { FernletAuditLog.log("watch.zones.notSent") }
    }

    /// The ranges for the watch, or nil: heart rate is not to be read there (`reads`), the run is not the watch's
    /// workout under way here, or it has no cardio part.
    func zoneRangesForWatch(_ run: GuidedWorkoutRunState, reads: Bool) -> WatchZoneRanges? {
        guard reads, !run.isDone, run.isCarriedByWatch, guidedRunState?.sessionID == run.sessionID else { return nil }
        return zoneRangesForWatchPlan(run, reads: reads)
    }

    /// The heart-rate numbers for `plan` on the watch: the ranges of its cardio parts, the two lifting lines from the
    /// maximum in use (`LiftHeartRateEasing.Lines`), and the "Zone nudges" switch. Nil when heart rate is not to be read
    /// there (`reads`), in a decoy, or when the plan has neither cardio nor a lift.
    func zoneRangesForWatchPlan(
        _ plan: GuidedWorkoutRunState, reads: Bool, defaults: UserDefaults = .standard
    ) -> WatchZoneRanges? {
        guard reads, !duressSessionActive else { return nil }
        let zones = heartRateZones()
        return WatchZoneRanges.of(plan, range: { zones.range(zone: $0) }, maximum: zones.maximumHeartRate,
                                  nudges: WorkoutZonePreferences.current(in: defaults).zoneNudges)
    }

    /// Puts what the person answered on the watch after the finish onto the logged row. An answer the row has
    /// already stays: it may have been changed here since, and the watch may send the run again.
    private func applyWatchAnswers(of run: GuidedWorkoutRunState) {
        // Its own row or its plan's, never another of the same name after the person deleted this one.
        guard let logged = loggedWorkout(forGuidedRun: run),
              logged.id == run.sessionID || (run.plannedWorkoutID != nil && logged.plannedWorkoutID == run.plannedWorkoutID) else { return }
        var answered = logged
        if let effort = run.finishEffort, GuidedEffortCard.scale.contains(effort) { answered.effort = logged.effort ?? effort }
        if let feel = run.finishFeelRaw.flatMap(ExerciseEffort.init(rawValue:)) { answered.cardioFeel = logged.cardioFeel ?? feel }
        let lifts = GuidedRunLoadLog.log(for: run)?.results ?? []
        for (index, lift) in (logged.exerciseResults ?? []).enumerated() where lift.effortToken == nil || lift.lastRep == .missed {
            guard let same = lifts.first(where: {
                $0.name == lift.name && $0.calibrationToken == lift.calibrationToken && $0.effortToken != nil
            }) else { continue }
            // "Missed" is sent as it is tapped, and how far the rep got after it.
            guard lift.effortToken == nil || same.lastRep?.reach != nil else { continue }
            answered.exerciseResults?[index].effortToken = same.effortToken
            answered.exerciseResults?[index].lastRepToken = same.lastRepToken
        }
        guard answered != logged else { return }
        if !updateWorkout(answered, date: run.committedDayKey) { FernletAuditLog.log("watch.answers.notSaved") }
    }

    /// Whether the watch's finished run is in the log: its own row, its planned workout's, or the session marked
    /// done here meanwhile.
    func isWatchRunLogged(_ run: GuidedWorkoutRunState) -> Bool {
        if guidedCompletedSessionIDs.contains(run.sessionID) { return true }
        return loadDay(for: run.committedDayKey).workouts.contains {
            $0.id == run.sessionID || (run.plannedWorkoutID != nil && $0.plannedWorkoutID == run.plannedWorkoutID)
        }
    }
}
