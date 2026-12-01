import FernletConnections
import FernletFoundation
import Foundation
import Observation
import ProximityKit
import SwiftUI

// State-map finding hangout-session#1 (owner 2026-12-01, "show it wherever you are"): a friend asking
// to join a hangout was asked about only from Home's map, the Album and the camera — the three
// surfaces that carry ``SessionPromptsModifier`` — so on Food, Move, Private, a Home panel or behind
// a sheet the request waited, unseen and with no timeout (ProximityKit queues it until it is
// answered or the mesh is left). Two pieces close that:
//
//   * ``SessionAdmissionPromptHost`` — the root's own join question, asked only while none of those
//     three surfaces is the one on screen (they report through ``SessionAdmissionHostRegistry``) and
//     nothing is presented, so exactly one presenter asks at a time and none asks over a sheet.
//   * ``SessionAdmissionExpiry`` — a request nobody answers is declined after five minutes, so a stale
//     one never pops up much later.

// MARK: - SessionAdmissionExpiry

/// When each pending join request was first seen, and which have waited past their lifetime.
///
/// A value, not a timer: the host feeds it the queue's keys and the time, and declines what it names.
///
/// Concurrency: an immutable-by-value `Sendable` struct.
nonisolated struct SessionAdmissionExpiry: Equatable, Sendable {

    /// How long a join request waits for an answer before it is declined (owner 2026-12-01).
    static let lifetime: TimeInterval = 300

    /// The first time each requester's key was seen in the queue.
    private(set) var firstSeen: [Data: Date] = [:]

    /// Records the queue as it stands: a new key starts its clock at `now`; a key that left the
    /// queue (answered, declined, or the mesh left) is forgotten, so asking again starts afresh.
    ///
    /// - Parameters:
    ///   - keys: The pending requests' signing keys, in queue order.
    ///   - now: The instant of this observation.
    mutating func observe(_ keys: [Data], now: Date) {
        let present = Set(keys)
        firstSeen = firstSeen.filter { present.contains($0.key) }
        // R2: bounded by the queue, which ProximityKit caps.
        for key in keys where firstSeen[key] == nil {
            firstSeen[key] = now
        }
    }

    /// The keys that have waited at least ``lifetime`` by `now`.
    ///
    /// - Parameter now: The instant judged.
    /// - Returns: The expired keys, in no particular order.
    func expired(now: Date) -> [Data] {
        firstSeen.filter { now.timeIntervalSince($0.value) >= Self.lifetime }.map(\.key)
    }

    /// The soonest instant a request expires, or nil with none pending.
    var nextDeadline: Date? {
        firstSeen.values.min().map { $0.addingTimeInterval(Self.lifetime) }
    }
}

// MARK: - SessionAdmissionRootPrompt

/// Whether the ROOT may ask the join question now — the pure half of ``SessionAdmissionPromptHost``.
nonisolated enum SessionAdmissionRootPrompt {

    /// The facts the root reads.
    nonisolated struct Input: Equatable, Sendable {
        /// Join requests are queued.
        let requestsPending: Bool
        /// A mesh is held (`currentMesh != nil`): a request is for it.
        let meshHeld: Bool
        /// One of the three surface hosts (Home's map, the Album, the camera) is on screen and asks itself.
        let surfaceHostActive: Bool
        /// The window presents a sheet or cover (any panel's, or the root's).
        let somethingPresented: Bool
        /// One of the root's own presentations is up (the root sheet, the keep-as-friends prompt, …).
        let rootPresentationUp: Bool
        /// The launch screen has finished.
        let launchComplete: Bool
        /// A duress session (the decoy) is open.
        let duressSessionActive: Bool
    }

    /// The decision.
    ///
    /// - Parameter input: The facts.
    /// - Returns: Whether the root asks now.
    static func mayAsk(_ input: Input) -> Bool {
        guard input.requestsPending, input.meshHeld, input.launchComplete, !input.duressSessionActive else { return false }
        return !input.surfaceHostActive && !input.somethingPresented && !input.rootPresentationUp
    }
}

// MARK: - SessionAdmissionHostRegistry

/// Which of the three surface hosts of ``SessionPromptsModifier`` is the one on screen now, so the root
/// asks only when none is. Each host reports its own `isActive` under its own id, and withdraws it when
/// it leaves the screen.
///
/// Concurrency: `@MainActor @Observable` — written by views, read by the root host.
@MainActor
@Observable
final class SessionAdmissionHostRegistry {

    /// The ids of the surface hosts that are active now.
    private(set) var activeHosts: Set<UUID> = []

    /// Whether any surface host is asking for itself.
    var anySurfaceHostActive: Bool { !activeHosts.isEmpty }

    /// Records whether the host `id` is the surface on screen.
    ///
    /// - Parameters:
    ///   - id: The host's id.
    ///   - active: Whether it is active.
    func setActive(_ id: UUID, _ active: Bool) {
        if active {
            activeHosts.insert(id)
        } else {
            activeHosts.remove(id)
        }
    }
}

// MARK: - SessionAdmissionSheet

/// The join question over `manager`'s pending requests — the one sheet every host presents.
struct SessionAdmissionSheet: View {
    let manager: MeshNetworkManager

    var body: some View {
        if let mesh = manager.currentMesh {
            JoinPromptSheet(
                requests: manager.pendingAdmissionRequests,
                targetName: mesh.name,
                displayName: { PeerNameDisplay.shown($0.requesterDisplayName, fingerprint: $0.requesterFingerprint, in: .fernlet) },
                accessibilityPrefix: "mesh.admission",
                allow: { manager.allowAdmission($0) },
                decline: { manager.declineAdmission($0) }
            )
        }
    }
}

// MARK: - SessionAdmissionPromptHost

/// The root's join question and the five-minute decline, hung once on ContentView's root beside
/// ``KeepFriendsPromptHost``. It also provides the ``SessionAdmissionHostRegistry`` the three surface
/// hosts report to.
struct SessionAdmissionPromptHost: ViewModifier {
    var store: FernletStore
    /// Whether one of the root's own presentations is up.
    var isRootSheetUp: Bool
    /// Whether the launch screen has finished.
    var launchComplete: Bool

    @State private var registry = SessionAdmissionHostRegistry()
    @State private var expiry = SessionAdmissionExpiry()
    /// The root asked and its sheet is (or is being) presented.
    @State private var asking = false
    @State private var windowAnchor = KeepFriendsWindowAnchor()

    /// How often the root looks again while something covers the screen.
    private static let coverPollInterval: Duration = .milliseconds(500)
    /// The most looks one wait takes (R2): an hour at ``coverPollInterval``; a longer cover is waited
    /// out by the next change of what the host watches.
    private static let maxCoverPolls = 7_200

    private var manager: MeshNetworkManager { store.meshNetworkManager }

    /// The pending requests' signing keys, in queue order.
    private var requestKeys: [Data] { manager.pendingAdmissionRequests.map(\.requesterSigningPublicKey) }

    /// What a wait for a clear screen restarts on.
    private var askCheckKey: [Bool] {
        [!requestKeys.isEmpty, registry.anySurfaceHostActive, isRootSheetUp, launchComplete, manager.currentMesh != nil]
    }

    func body(content: Content) -> some View {
        content
            .environment(registry)
            .background { KeepFriendsWindowReader(anchor: windowAnchor).frame(width: 0, height: 0) }
            .onChange(of: requestKeys, initial: true) { _, keys in
                expiry.observe(keys, now: Date())
                if keys.isEmpty { asking = false }
            }
            .task(id: expiry.nextDeadline) { await declineWhenDue() }
            .task(id: askCheckKey) { await askWhenClear() }
            .sheet(isPresented: Binding(
                get: { asking && !manager.pendingAdmissionRequests.isEmpty && manager.currentMesh != nil },
                set: { isPresented in
                    guard !isPresented else { return }
                    asking = false
                    manager.pendingAdmissionRequests.forEach { manager.declineAdmission($0) }
                }
            )) {
                SessionAdmissionSheet(manager: manager)
            }
    }

    /// The facts ``SessionAdmissionRootPrompt`` reads, sampled now.
    private var promptInput: SessionAdmissionRootPrompt.Input {
        SessionAdmissionRootPrompt.Input(
            requestsPending: !manager.pendingAdmissionRequests.isEmpty, meshHeld: manager.currentMesh != nil,
            surfaceHostActive: registry.anySurfaceHostActive, somethingPresented: windowAnchor.somethingIsPresented,
            rootPresentationUp: isRootSheetUp, launchComplete: launchComplete,
            duressSessionActive: store.duressSessionActive
        )
    }

    /// Asks as soon as nothing covers the screen and no surface host asks itself, looking again every
    /// ``coverPollInterval`` (bounded) while something does.
    private func askWhenClear() async {
        guard !asking else { return }
        // R2: bounded by maxCoverPolls.
        for _ in 0..<Self.maxCoverPolls {
            guard !manager.pendingAdmissionRequests.isEmpty, !registry.anySurfaceHostActive else { return }
            if SessionAdmissionRootPrompt.mayAsk(promptInput) {
                asking = true
                return
            }
            do {
                try await Task.sleep(for: Self.coverPollInterval)
            } catch {
                return   // what the wait watches changed; a new wait replaced this one (R7)
            }
        }
    }

    /// Sleeps until the soonest request's deadline, then declines every request past its lifetime.
    private func declineWhenDue() async {
        guard let deadline = expiry.nextDeadline else { return }
        let wait = max(0, deadline.timeIntervalSinceNow)
        do {
            try await Task.sleep(for: .seconds(wait))
        } catch {
            return   // the queue changed; a new deadline replaced this one (R7)
        }
        let expired = Set(expiry.expired(now: Date()))
        let stale = manager.pendingAdmissionRequests.filter { expired.contains($0.requesterSigningPublicKey) }
        // R2: bounded by the queue.
        for request in stale {
            manager.declineAdmission(request)
        }
        FernletAuditLog.log("mesh.admission.expired", context: ["count": String(stale.count)])
    }
}
