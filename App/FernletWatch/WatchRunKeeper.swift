import Foundation
import Observation
import SwiftUI
import os

/// The watch app's one holder of the plan and the run: it keeps ``WatchRunCarrier`` in a file on the watch, hands it
/// what the iPhone sends, and sends back every change. The rules themselves are the carrier's.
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
    @ObservationIgnored private let file: AppGroupRunStateStore<WatchRunCarrier>
    @ObservationIgnored private let transport: any WatchTransport
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-run")

    init(transport: any WatchTransport = WatchConnectivityLink(), directory: URL = .applicationSupportDirectory) {
        self.transport = transport
        file = AppGroupRunStateStore(directory: directory)
        carrier = file.read() ?? WatchRunCarrier()
        transport.onMessage = { [weak self] in self?.receive($0) }
        transport.onChange = { [weak self] in self?.reachChanged() }
        transport.start()
        isPhoneInReach = transport.isReachable
    }

    /// Starts the plan. False when there is none to start.
    func start() -> Bool {
        guard let run = carrier.start(now: Date()) else { return false }
        liftAsked = nil
        isSendingAgain = false
        cue.give(.start)
        keepAndSend([.state(run)])
        return true
    }

    /// Makes one change to the run, and asks about the lift it finished. False when nothing moved.
    func move(_ change: (inout GuidedWorkoutRunState) -> Void) -> Bool {
        guard let before = carrier.run, let run = carrier.move(change) else { return false }
        if let lift = run.liftToAskAbout(after: before) { liftAsked = lift }
        if run.isFinishedNaturally { cue.give(.success) }
        keepAndSend([.state(run)])
        return true
    }

    /// A person's tap on one of the run's buttons: the change, then a light tap on the wrist.
    func tap(_ change: (inout GuidedWorkoutRunState) -> Void) {
        if move(change), carrier.run?.isDone == false { cue.give(.selection) }
    }

    /// Moves on from a timed step whose countdown has run out, if it is still the one at `end`.
    func holdEnded(at end: Date, now: Date) {
        guard let run = carrier.run, !run.isPaused, run.holdWindow?.upperBound == end, now >= end else { return }
        if move({ $0.markSetDone(now: now) }), carrier.run?.isDone == false { cue.give(.start) }
    }

    /// The rest's countdown has run out. The rest goes on until the person ends it, as on the iPhone.
    func restEnded(at end: Date) {
        guard let run = carrier.run, run.isResting, !run.isPaused, run.restEndsAt == end else { return }
        cue.give(.success)
    }

    /// Keeps how the lift felt; nil leaves it unanswered, which counts as good.
    func answerLift(_ raw: String?) {
        defer { liftAsked = nil }
        guard let lift = liftAsked, let raw else { return }
        if carrier.run?.isDone == true {
            answerFinish { $0.setEffort(raw, forExercise: lift) }
        } else if move({ $0.setEffort(raw, forExercise: lift) }) {
            cue.give(.selection)
        }
    }

    /// Adds an answer to the finished run and sends it once more.
    func answerFinish(_ answer: (inout GuidedWorkoutRunState) -> Void) {
        guard let run = carrier.answerFinish(answer) else { return }
        cue.give(.selection)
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

    private func receive(_ data: Data) {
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
        if !file.write(carrier) { Self.log.error("the watch's run was not kept") }
        send(replies)
    }

    private func send(_ replies: [WatchRunCarrier.Reply]) {
        for reply in replies {
            switch reply {
            case .ready(let plan): send(WatchLink.Kind.ready, WatchNothing(), about: plan, as: .result)
            case .needPlan: send(WatchLink.Kind.needPlan, WatchNothing(), about: nil, as: .result)
            case .answer(let answer): send(WatchLink.Kind.answer, answer, about: nil, as: .live)
            case .state(let run): send(WatchLink.Kind.state, run, about: run, as: run.isDone ? .result : .latest)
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

    mutating func give(_ feedback: SensoryFeedback) {
        self.feedback = feedback
        count += 1
    }
}
