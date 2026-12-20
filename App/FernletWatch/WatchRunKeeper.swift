import Foundation
import Observation
import os

/// The watch app's one holder of the plan and the run: it keeps ``WatchRunCarrier`` in a file on the watch, hands it
/// what the iPhone sends, and sends back every change. The rules themselves are the carrier's.
@Observable
final class WatchRunKeeper {
    private(set) var carrier: WatchRunCarrier
    @ObservationIgnored private let file: AppGroupRunStateStore<WatchRunCarrier>
    @ObservationIgnored private let transport: any WatchTransport
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-run")

    init(transport: any WatchTransport = WatchConnectivityLink(), directory: URL = .applicationSupportDirectory) {
        self.transport = transport
        file = AppGroupRunStateStore(directory: directory)
        carrier = file.read() ?? WatchRunCarrier()
        transport.onMessage = { [weak self] in self?.receive($0) }
        transport.onChange = { [weak self] in self?.sendUnsent() }
        transport.start()
    }

    /// Starts the plan. False when there is none to start.
    func start() -> Bool {
        guard let run = carrier.start(now: Date()) else { return false }
        keepAndSend([.state(run)])
        return true
    }

    /// Makes one change to the run. False when nothing moved.
    func move(_ change: (inout GuidedWorkoutRunState) -> Void) -> Bool {
        guard let run = carrier.move(change) else { return false }
        keepAndSend([.state(run)])
        return true
    }

    /// Closes the last screen of a finished run.
    func close() {
        carrier.close()
        keepAndSend([])
    }

    private func receive(_ data: Data) {
        let before = carrier
        let replies = carrier.receive(data, now: Date())
        if carrier != before || !replies.isEmpty { keepAndSend(replies) }
    }

    /// Back in reach: the iPhone gets what it may have missed, and takes each run once.
    private func sendUnsent() {
        guard transport.isReachable else { return }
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
