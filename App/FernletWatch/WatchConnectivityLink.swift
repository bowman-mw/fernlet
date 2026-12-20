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

    func start() {
        session?.delegate = self
        session?.activate()
    }

    func send(_ data: Data, as delivery: WatchDelivery) -> Bool {
        guard let session, hasCounterpart else { return false }
        if delivery != .latest, isReachable, data.count <= WatchLink.maxLiveBytes {
            session.sendMessageData(data, replyHandler: nil) { error in
                Self.log.error("live message failed: \(error.localizedDescription, privacy: .public)")
            }
            return true
        }
        switch delivery {
        case .live: return false
        case .latest: return sendLatest(data, over: session)
        case .plan: return sendFile(data, over: session)
        case .result:
            let isWaiting = session.outstandingUserInfoTransfers.contains { $0.userInfo[Self.key] as? Data == data }
            if !isWaiting { session.transferUserInfo([Self.key: data]) }
            return true
        }
    }

    private func sendLatest(_ data: Data, over session: WCSession) -> Bool {
        guard data.count <= WatchLink.maxContextBytes else { return false }
        do {
            try session.updateApplicationContext([Self.key: data])
            return true
        } catch {
            Self.log.error("context failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Hands the plan over as a file. An older one still waiting is dropped: only the newest can be started.
    private func sendFile(_ data: Data, over session: WCSession) -> Bool {
        for waiting in session.outstandingFileTransfers { waiting.cancel() }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("watch-plan-\(UUID().uuidString)")
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Self.log.error("plan file failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
        session.transferFile(url, metadata: nil)
        return true
    }

    private nonisolated func arrived(_ data: Data?) {
        guard let data else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.onMessage?(data) } }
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
        arrived(session.receivedApplicationContext["m"] as? Data)
        changed()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { changed() }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) { arrived(messageData) }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        arrived(applicationContext["m"] as? Data)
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
            Logger(subsystem: "MBO.Fernlet", category: "watch-link").error("a sent plan file was left behind")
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
