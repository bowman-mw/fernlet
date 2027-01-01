import Foundation
import WatchConnectivity
import os

/// The one file that speaks WatchConnectivity, compiled into the iPhone app and the watch app
/// (`WatchBoundaryTests`). It moves bytes; `WatchLink` says what they mean.
///
/// The Simulator has no file or queued transfer, so there everything goes live, or as the latest context.
final class WatchConnectivityLink: NSObject, WatchTransport {
    var onMessage: ((Data) -> Void)?
    var onChange: (() -> Void)?

    private static let key = "m"
    /// Beside a context, the list (watch plan step 11); beside a queued message, that it is the watch's log.
    private static let listKey = "l"
    private static let loggedKey = "g"
    private static let log = Logger(subsystem: "MBO.Fernlet", category: "watch-link")
    private let session: WCSession?

    override init() {
        session = WCSession.isSupported() ? WCSession.default : nil
        super.init()
    }

    var hasCounterpart: Bool {
        guard let session, session.activationState == .activated else { return false }
        #if os(iOS)
        return session.isPaired && session.isWatchAppInstalled
        #else
        return session.isCompanionAppInstalled
        #endif
    }

    var isReachable: Bool { hasCounterpart && session?.isReachable == true }

    var isExpectingMore: Bool { session?.activationState != .activated || session?.hasContentPending == true }

    func start() {
        session?.delegate = self
        session?.activate()
    }

    func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
        guard let session, hasCounterpart else { return false }
        if case .route(let sessionID) = delivery { return sendRoute(data, of: sessionID, over: session) }
        if case .logged = delivery { return sendLogged(data, over: session) }
        if case .latestWithList(let list) = delivery { return sendLatest(data, list: list, over: session) }
        // Ground on its way as a file is older than this, whichever way this goes.
        if delivery == .topo { dropTopo() }
        if delivery != .latest, sendLive(data, over: session) { return true }
        switch delivery {
        case .live, .route, .latestWithList, .logged: return false
        case .latest: return sendLatest(data, list: nil, over: session)
        case .plan, .topo: return sendFile(data, over: session, as: delivery)
        case .result:
            let isWaiting = session.outstandingUserInfoTransfers.contains { $0.userInfo[Self.key] as? Data == data }
            if !isWaiting { session.transferUserInfo([Self.key: data]) }
            return true
        }
    }

    /// Sends `data` now, when the other device is there and it fits.
    private func sendLive(_ data: Data, over session: WCSession) -> Bool {
        guard isReachable, data.count <= WatchLink.maxLiveBytes else { return false }
        session.sendMessageData(data, replyHandler: nil) { error in
            Self.log.error("live message failed: \(error.localizedDescription, privacy: .public)")
        }
        return true
    }

    /// Queues the watch's log in place of an older one still on its way, and sends it now as well when it can: a live
    /// message can be lost, and the iPhone counts each thing once.
    private func sendLogged(_ data: Data, over session: WCSession) -> Bool {
        _ = sendLive(data, over: session)
        let onTheirWay = session.outstandingUserInfoTransfers.filter { $0.userInfo[Self.loggedKey] != nil }
        guard !onTheirWay.contains(where: { $0.userInfo[Self.key] as? Data == data }) else { return true }
        session.transferUserInfo([Self.key: data, Self.loggedKey: true])
        // The older ones go only once the new one, which holds all they did, is in the queue.
        onTheirWay.forEach { $0.cancel() }
        return true
    }

    func dropLogged() {
        for waiting in session?.outstandingUserInfoTransfers ?? [] where waiting.userInfo[Self.loggedKey] != nil { waiting.cancel() }
    }

    /// Hands a finished run's line over as a file, unless one for that run is still on its way.
    private func sendRoute(_ data: Data, of sessionID: UUID, over session: WCSession) -> Bool {
        let outstanding = session.outstandingFileTransfers.map { $0.file.metadata }
        guard !WatchFileTag.isOnItsWay(sessionID, among: outstanding) else { return true }
        return sendFile(data, over: session, as: .route(sessionID))
    }

    private func sendLatest(_ data: Data, list: Data?, over session: WCSession) -> Bool {
        guard data.count + (list?.count ?? 0) <= WatchLink.maxContextBytes else { return false }
        do {
            try session.updateApplicationContext(list.map { [Self.key: data, Self.listKey: $0] } ?? [Self.key: data])
            return true
        } catch {
            Self.log.error("context failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func dropTopo() {
        for waiting in session?.outstandingFileTransfers ?? [] where WatchFileTag.isTopo(waiting.file.metadata) { waiting.cancel() }
    }

    /// Hands a plan, a line or the topographic ground over as a file, tagged with what it is. With a plan, an older plan
    /// still waiting is dropped (only the newest can be started), and so is older ground with new; a line on its way never is.
    private func sendFile(_ data: Data, over session: WCSession, as delivery: WatchDelivery) -> Bool {
        if delivery == .plan {
            for waiting in session.outstandingFileTransfers where WatchFileTag.isReplacedByNewPlan(waiting.file.metadata) {
                waiting.cancel()
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-file-\(UUID().uuidString)")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Self.log.error("file failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
        session.transferFile(url, metadata: WatchFileTag.metadata(for: delivery))
        return true
    }

    private nonisolated func arrived(_ data: Data?) {
        guard let data else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onMessage?(data) } }
    }

    /// A context, then the list beside it: the context says which pairing the list belongs to.
    private nonisolated func latestArrived(_ kept: [String: Any]) {
        arrived(kept["m"] as? Data)
        arrived(kept["l"] as? Data)
    }

    private nonisolated func changed() {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onChange?() } }
    }
}

extension WatchConnectivityLink: WCSessionDelegate {
    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?
    ) {
        // What came while the app was not running is handed over once here.
        latestArrived(session.receivedApplicationContext)
        changed()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { changed() }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) { arrived(messageData) }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        latestArrived(applicationContext)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        arrived(userInfo["m"] as? Data)
    }

    /// The system removes the file when this returns, so it is read here.
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        arrived(try? Data(contentsOf: file.fileURL))
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?) {
        do {
            try FileManager.default.removeItem(at: fileTransfer.file.fileURL)
        } catch {
            Logger(subsystem: "MBO.Fernlet", category: "watch-link").error("a sent file was left behind")
        }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// The person moved to another watch: speak to that one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { changed() }
    #else
    nonisolated func sessionCompanionAppInstalledDidChange(_ session: WCSession) { changed() }
    #endif
}

/// What a file on its way between the devices is, written in its metadata (watch plan step 10): a plan, the line of a
/// finished run, or the topographic ground (step 10c). Pure, so the rules are tested without a watch.
enum WatchFileTag {
    static let kindKey = "kind"
    static let sessionKey = "session"
    static let plan = "plan"
    static let route = "route"
    static let topo = "topo"

    /// The metadata a file sent as `delivery` carries; nil for a delivery that is never a file.
    static func metadata(for delivery: WatchDelivery) -> [String: Any]? {
        switch delivery {
        case .plan: return [kindKey: plan]
        case .route(let sessionID): return [kindKey: route, sessionKey: sessionID.uuidString]
        case .topo: return [kindKey: topo]
        case .live, .latest, .latestWithList, .result, .logged: return nil
        }
    }

    /// Whether a file on its way with `metadata` goes when a newer plan is sent: a plan, or a file sent by an earlier
    /// build, which sent only plans. Never a line, nor the topographic ground.
    static func isReplacedByNewPlan(_ metadata: [String: Any]?) -> Bool {
        let kind = metadata?[kindKey] as? String
        return kind != route && kind != topo
    }

    /// Whether a file on its way with `metadata` is topographic ground.
    static func isTopo(_ metadata: [String: Any]?) -> Bool { metadata?[kindKey] as? String == topo }

    /// Whether the line of `sessionID` is among the files on their way, by their metadata.
    static func isOnItsWay(_ sessionID: UUID, among outstanding: [[String: Any]?]) -> Bool {
        outstanding.contains { $0?[kindKey] as? String == route && $0?[sessionKey] as? String == sessionID.uuidString }
    }
}
