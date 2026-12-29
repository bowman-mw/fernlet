import WatchKit

/// watchOS's own session for a few minutes of mindfulness (watch plan step 11, pick I): it keeps Fernlet running and in
/// front with the wrist down, for up to an hour. It records nothing. The Info.plist's `mindfulness`, under
/// `WKBackgroundModes`, is what allows it.
final class WatchMindfulSession: NSObject, WatchStayingAwake {
    var onLeft: (() -> Void)?
    private var session: WKExtendedRuntimeSession?
    var isOn: Bool { session != nil }
    /// The ones told to end, held until watchOS says they have: one must not be let go while it runs.
    private var ending: [WKExtendedRuntimeSession] = []
    /// Itself, while any of ``ending`` is left: the page it belonged to may be gone.
    private var untilEnded: WatchMindfulSession?

    /// Starts one. watchOS allows it only with Fernlet on screen, which the tap on Begin is proof of.
    func start() {
        stop()
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        self.session = session
        session.start()
    }

    func stop() {
        guard let session else { return }
        self.session = nil
        ending.append(session)
        untilEnded = self
        session.invalidate()
    }

    /// `ended` is over by watchOS's choice. The person left Fernlet, or the hour was up: the breathing ends too. Any other
    /// reason (another app's session runs) leaves the breathing to go on while Fernlet is on screen.
    private func invalidated(_ ended: ObjectIdentifier, reason: WKExtendedRuntimeSessionInvalidationReason) {
        ending.removeAll { ObjectIdentifier($0) == ended }
        if ending.isEmpty { untilEnded = nil }
        guard let session, ObjectIdentifier(session) == ended else { return }
        self.session = nil
        if reason == .resignedFrontmost || reason == .expired { onLeft?() }
    }
}

extension WatchMindfulSession: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    nonisolated func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    nonisolated func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                            didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason, error: (any Error)?) {
        let ended = ObjectIdentifier(extendedRuntimeSession)
        Task { @MainActor in self.invalidated(ended, reason: reason) }
    }
}
