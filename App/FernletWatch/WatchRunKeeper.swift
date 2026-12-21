import Foundation
import Observation
import SwiftUI
import WatchKit
import os

/// The watch app's one holder of the plan and the run: it keeps ``WatchRunCarrier`` in a file on the watch, hands it
/// what the iPhone sends, and sends back every change. The rules themselves are the carrier's.
///
/// After every change it has the workout session follow the run (``WatchSessionRules``), and counts down to the end of
/// a hold or a rest itself rather than on a screen, so a timed step moves on and the wrist is tapped with the screen
/// off too, while the session keeps the app running.
///
/// The heart-rate numbers the iPhone sends with the plan and while a workout runs are the carrier's, kept in its file
/// with the workout and deleted when it ends (owner, 2026-12-20, pick A). Each reading goes to the
/// ``WatchHeartRateFollower``, which marks a lift the heart rate stayed high in, so the run offers to ease off (pick B),
/// taps the wrist when it drifts out of a cardio part's range with the iPhone's "Zone nudges" on (pick C), and keeps the
/// summary that leaves with the finished workout (D).
///
/// A run outdoors (watch plan step 10) has its line recorded here, the watch always recording the run it carries (pick
/// D): ``WatchLocation`` reads only while the run is on its measured parts, each reading goes into a ``WatchRouteLine``
/// by the iPhone's rules (J), whose metres the round line shows (C), and the line so far is kept in its own file about
/// once a minute, so a relaunch goes on from it. A natural finish keeps the line's summary and bytes with the waiting
/// run in the carrier (F); any other end, and the iPhone taking the run back (G), deletes it. The summary goes with the
/// finished run's state, and the line as a file beside it, always (E), each time the run is sent; the iPhone says the
/// run is saved only once it has both, and the carrier then lets both go.
@Observable
final class WatchRunKeeper {
    private(set) var carrier: WatchRunCarrier
    /// The iPhone would get a live message now.
    private(set) var isPhoneInReach = false
    /// The finished run on screen was sent before and is being sent again.
    private(set) var isSendingAgain = false
    /// The lift "How did it feel?" is asking about.
    private(set) var liftAsked: UUID?
    /// The tap on the wrist to give, counted so the same one can follow itself.
    private(set) var cue = WatchCue()
    /// The metres the outdoor run under way has covered; nil before the first good reading, and for a run indoors.
    private(set) var metres: Double?
    @ObservationIgnored private let file: AppGroupRunStateStore<WatchRunCarrier>
    @ObservationIgnored private let transport: any WatchTransport
    /// The Apple Health workout session that keeps the app running with the wrist down.
    @ObservationIgnored private let workout = WatchWorkoutSession()
    /// What the heart rate shows in the run under way, in memory.
    @ObservationIgnored private var follower = WatchHeartRateFollower()
    /// Location, for a run outdoors.
    @ObservationIgnored private let location = WatchLocation()
    /// The line of the outdoor run under way, and its file.
    @ObservationIgnored private var route: WatchRouteLine?
    @ObservationIgnored private let routeFile: WatchRouteFile
    /// The countdown to the next hold or rest end, and that end.
    @ObservationIgnored private var countdown: Task<Void, Never>?
    @ObservationIgnored private var countdownEnd: Date?
    /// Whether the app is on screen. With the wrist down the keeper taps the wrist itself.
    @ObservationIgnored private var isInFront = true
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-run")

    init(transport: any WatchTransport = WatchConnectivityLink(), directory: URL = .applicationSupportDirectory) {
        self.transport = transport
        file = AppGroupRunStateStore(directory: directory)
        routeFile = WatchRouteFile(directory: directory)
        carrier = file.read() ?? WatchRunCarrier()
        transport.onMessage = { [weak self] in self?.receive($0) }
        transport.onChange = { [weak self] in self?.reachChanged() }
        workout.onReading = { [weak self] in self?.heard($0) }
        location.onReading = { [weak self] in self?.located($0) }
        transport.start()
        isPhoneInReach = transport.isReachable
        followRoute()
        follow()
    }

    /// The countdown ends with the keeper (the memory wall's ML1).
    isolated deinit {
        countdown?.cancel()
    }

    /// The app came on screen or left it (the wrist went down).
    func sceneChanged(isActive: Bool) {
        isInFront = isActive
    }

    /// Whether Start asks "Going outside?" first (``WatchRunCarrier/asksGoingOutside(canRun:)``).
    var asksGoingOutside: Bool { carrier.asksGoingOutside(canRun: WatchWorkoutSession.canRun) }

    /// Asks watchOS about location at the first outdoor tap, and says what Fernlet may read.
    func askLocation() async -> WatchLocationAccess { await location.ask() }

    /// Starts the plan, outdoors as `outdoor` (nil: inside). False when there is none to start.
    func start(outdoor: GuidedOutdoorActivity? = nil) -> Bool {
        guard let run = carrier.start(now: Date(), outdoor: outdoor) else { return false }
        liftAsked = nil
        isSendingAgain = false
        give(.start)
        keepAndSend([.state(run)])
        return true
    }

    /// Makes one change to the run, and asks about the lift it finished. False when nothing moved.
    func move(_ change: (inout GuidedWorkoutRunState) -> Void) -> Bool {
        guard let before = carrier.run else { return false }
        noteHeartRate()
        guard let run = carrier.move(change) else { return false }
        if let lift = run.liftToAskAbout(after: before) { liftAsked = lift }
        if run.isFinishedNaturally { give(.success) }
        keepAndSend([.state(run)])
        return true
    }

    /// A person's tap on one of the run's buttons: the change, then a light tap on the wrist.
    func tap(_ change: (inout GuidedWorkoutRunState) -> Void) {
        if move(change), carrier.run?.isDone == false { give(.selection) }
    }

    /// Moves on from a timed step whose countdown has run out, if it is still the one at `end`.
    private func holdEnded(at end: Date, now: Date) {
        guard let run = carrier.run, !run.isPaused, run.holdWindow?.upperBound == end, now >= end else { return }
        if move({ $0.markSetDone(now: now) }), carrier.run?.isDone == false { give(.start) }
    }

    /// The rest's countdown has run out. The rest goes on until the person ends it, as on the iPhone.
    private func restEnded(at end: Date) {
        guard let run = carrier.run, run.isResting, !run.isPaused, run.restEndsAt == end else { return }
        give(.success)
    }

    /// Keeps how the lift felt; nil leaves it unanswered, which counts as good.
    func answerLift(_ raw: String?) {
        defer { liftAsked = nil }
        guard let lift = liftAsked, let raw else { return }
        if carrier.run?.isDone == true {
            answerFinish { $0.setEffort(raw, forExercise: lift) }
        } else if move({ $0.setEffort(raw, forExercise: lift) }) {
            give(.selection)
        }
    }

    /// Adds an answer to the finished run and sends it once more.
    func answerFinish(_ answer: (inout GuidedWorkoutRunState) -> Void) {
        guard let run = carrier.answerFinish(answer) else { return }
        give(.selection)
        keepAndSend([.state(run)])
    }

    /// Leaves the finish screen's question, answered or not.
    func settleFinish() {
        carrier.settleFinish()
        keepAndSend([])
    }

    /// Closes the last screen of a finished run.
    func close() {
        carrier.close()
        isSendingAgain = false
        keepAndSend([])
    }

    /// The heart-rate line on a cardio part at `now`, or nil when there is none to show
    /// (``WatchSessionRules/heartRateLine(for:ranges:reading:now:)``).
    func heartRateLine(at now: Date) -> WorkoutRunZone? {
        WatchSessionRules.heartRateLine(for: carrier.run, ranges: carrier.zones?.ranges, reading: workout.freshReading(at: now), now: now)
    }

    /// When the latest heart-rate reading came, so the screen looks again once it is too old.
    var latestReadingAt: Date? { workout.reading?.at }

    private func receive(_ data: Data) {
        noteHeartRate()
        let before = carrier
        let replies = carrier.receive(data, now: Date())
        // The iPhone may have moved or ended the run under the question.
        if let lift = liftAsked, carrier.run?.exercises.contains(where: { $0.id == lift }) != true { liftAsked = nil }
        if carrier != before || !replies.isEmpty { keepAndSend(replies) }
    }

    /// Back in reach: the iPhone gets what it may have missed, and takes each run once.
    private func reachChanged() {
        isPhoneInReach = transport.isReachable
        // Out of reach again before the iPhone's word: the run is waiting here, not on its way.
        isSendingAgain = isPhoneInReach && carrier.isRunWaiting
        guard isPhoneInReach else { return }
        send(carrier.unsent.map(WatchRunCarrier.Reply.state))
    }

    /// The file first: a change the iPhone has heard of must outlive the app here.
    private func keepAndSend(_ replies: [WatchRunCarrier.Reply]) {
        followRoute()
        if !file.write(carrier) { Self.log.error("the watch's run was not kept") }
        send(replies)
        follow()
    }

    // MARK: Heart rate

    /// Hands the carrier what the heart rate showed so far, so a change that finishes the run carries it.
    private func noteHeartRate() {
        guard let sessionID = follower.sessionID else { return }
        carrier.noteHeartRate(follower.summary, for: sessionID)
    }

    /// A heart-rate reading from the session: a lift it stayed high in is marked on the run, so the rest after it
    /// offers to ease off, and a drift out of a cardio part's range taps the wrist when the iPhone's switch is on.
    private func heard(_ reading: WatchHeartRateReading) {
        guard carrier.readsHeartRate, let run = carrier.run, !run.isDone else { return }
        let heard = follower.heard(reading, in: run, zones: carrier.zones?.ranges)
        if let band = heard.nudge { nudge(band) }
        // Marked without a tap: the offer is there when the person looks.
        if let lifts = heard.hotLifts { _ = move { $0.noteHotLifts(lifts) } }
    }

    /// The zone tap: one light tap, and the iPhone's words for VoiceOver.
    private func nudge(_ band: WorkoutRunZone.Band) {
        give(.selection)
        let words = band == .high
            ? LocalizedStringResource("Heart rate a little high.", comment: "VoiceOver, guided cardio: spoken with the opt-in zone nudge when the heart rate has sat above the target range for a while. Gentle — never a warning.")
            : LocalizedStringResource("Heart rate a little low.", comment: "VoiceOver, guided cardio: spoken with the opt-in zone nudge when the heart rate has sat below the target range for a while. Gentle — never a push.")
        WatchAnnouncer.say(words)
    }

    // MARK: With the wrist down

    // MARK: Outdoors

    /// Has the outdoor line follow the run, before the carrier is written: a run under way outdoors goes on with its
    /// line (from its file after a relaunch, unless the file can't be opened yet); a natural finish keeps the line with
    /// the waiting run; any other end, or the iPhone taking the run back, deletes it.
    private func followRoute() {
        let run = carrier.run
        if let line = route, line.sessionID != run?.sessionID || run?.isDone == true {
            if let run, run.sessionID == line.sessionID, run.isFinishedNaturally, let kept = line.finished(in: run) {
                carrier.keepRoute(kept)
            }
            dropRoute()
        }
        guard route == nil, let run, !run.isDone, run.outdoor != nil else {
            if route == nil, run?.isDone != false || run?.outdoor == nil { routeFile.remove() }
            return
        }
        switch routeFile.read() {
        case .found(let line) where line.sessionID == run.sessionID: route = line
        case .later: return
        default: route = WatchRouteLine(for: run)
        }
        metres = route?.metres
    }

    private func dropRoute() {
        route = nil
        metres = nil
        routeFile.remove()
    }

    /// A reading: added to the line when it counts, and the line so far kept about once a minute.
    private func located(_ reading: RouteReading) {
        guard let run = carrier.run, route?.record(reading, in: run) == true, let line = route else { return }
        metres = line.metres
        guard line.isSaveDue(at: reading.at) else { return }
        if routeFile.write(line) { route?.savedAt = reading.at } else { Self.log.info("the line so far was not kept yet") }
    }

    /// Whether the round line shows the distance for `run`: it is the outdoor run being recorded, on a part that is
    /// measured.
    func showsDistance(of run: GuidedWorkoutRunState) -> Bool {
        route?.sessionID == run.sessionID && GuidedOutdoorGate.isOnMeasuredPart(run)
    }

    // MARK: Following the run

    /// Has the workout session, the heart-rate follower, location and the countdown follow the run as it is now.
    private func follow() {
        workout.follow(WatchSessionRules.wanted(for: carrier))
        location.follow(recording: route != nil && carrier.run.map { GuidedOutdoorGate.wantsClaim($0) } == true)
        follower.runChanged(to: carrier.run, zones: carrier.zones?.ranges, kept: carrier.heartRateShown, at: Date())
        armCountdown(now: Date())
    }

    /// Counts down to the next hold or rest end, unless it already does. A rest already over was tapped for when it
    /// ended; a hold already over still moves on, at once.
    private func armCountdown(now: Date) {
        let end = WatchSessionRules.nextDeadline(of: carrier.run)
        guard end != countdownEnd else { return }
        countdown?.cancel()
        countdownEnd = end
        guard let end, end > now || carrier.run?.isResting == false else {
            countdown = nil
            return
        }
        countdown = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            } catch {
                return
            }
            self?.countdownEnded(at: end)
        }
    }

    /// The countdown to `end` ran out: the hold moves on, or the rest's tap is given.
    private func countdownEnded(at end: Date) {
        countdown = nil
        if carrier.run?.isResting == true { restEnded(at: end) } else { holdEnded(at: end, now: Date()) }
    }

    /// A tap on the wrist: on screen it is the root view's to play, with the wrist down the keeper's.
    private func give(_ feedback: SensoryFeedback) {
        cue.give(feedback, playedHere: !isInFront)
        guard !isInFront else { return }
        WKInterfaceDevice.current().play(Self.haptic(for: feedback))
    }

    /// The watch's own tap for each of the app's three.
    private static func haptic(for feedback: SensoryFeedback) -> WKHapticType {
        if feedback == .start { return .start }
        if feedback == .success { return .success }
        return .click
    }

    private func send(_ replies: [WatchRunCarrier.Reply]) {
        for reply in replies {
            switch reply {
            case .ready(let plan): send(WatchLink.Kind.ready, WatchNothing(), about: plan, as: .result)
            case .needPlan: send(WatchLink.Kind.needPlan, WatchNothing(), about: nil, as: .result)
            case .answer(let answer): send(WatchLink.Kind.answer, answer, about: nil, as: .live)
            case .state(let run):
                send(WatchLink.Kind.state, carrier.stateBody(for: run), about: run, as: run.isDone ? .result : .latest)
                // The line goes with its finished run, again whenever the run does; one still on its way is not doubled.
                if let line = carrier.routeBody(for: run) {
                    send(WatchLink.Kind.route, line, about: run, as: .route(run.sessionID))
                }
            }
        }
    }

    private func send<Body: Encodable>(
        _ kind: String, _ body: Body, about run: GuidedWorkoutRunState?, as delivery: WatchDelivery
    ) {
        let watch = GuidedWorkoutRunState.CarrierToken.watch, link = carrier.linkID ?? UUID()
        let head = run.map { WatchMessageHead.about($0, kind: kind, sender: watch, linkID: link, now: Date()) }
            ?? WatchMessageHead(kind: kind, sender: watch, linkID: link, sentAt: Date())
        do {
            let data = try WatchLink.write(head, body)
            // The run under way goes at once, and stays as the latest for an iPhone out of reach.
            let wentLive = delivery == .latest && transport.send(data, as: .live)
            let kept = transport.send(data, as: delivery)
            if !wentLive, !kept { Self.log.info("\(kind, privacy: .public) was not handed over") }
        } catch {
            Self.log.error("\(kind, privacy: .public) could not be written")
        }
    }
}

/// The next tap on the wrist: which one, and how many there have been.
struct WatchCue: Equatable {
    private(set) var count = 0
    private(set) var feedback = SensoryFeedback.selection
    /// The keeper played it already, with the wrist down; the screen must not play it again.
    private(set) var playedHere = false

    mutating func give(_ feedback: SensoryFeedback, playedHere: Bool) {
        self.feedback = feedback
        self.playedHere = playedHere
        count += 1
    }
}
