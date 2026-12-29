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
//   * the five-minute decline — a request nobody answers is declined after five minutes, so a stale one
//     never pops up much later. ProximityKit does this itself since 0.2.1,
//     after the time Fernlet's mesh settings state (`joinRequestSeconds`, 300 s, the owner's number), so the app keeps no
//     clock of its own; the request simply leaves `pendingAdmissionRequests` and the question with it.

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

/// The root's join question, hung once on ContentView's root beside
/// ``KeepFriendsPromptHost``. It also provides the ``SessionAdmissionHostRegistry`` the three surface
/// hosts report to.
struct SessionAdmissionPromptHost: ViewModifier {
    var store: FernletStore
    /// Whether one of the root's own presentations is up.
    var isRootSheetUp: Bool
    /// Whether the launch screen has finished.
    var launchComplete: Bool

    @State private var registry = SessionAdmissionHostRegistry()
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
                if keys.isEmpty { asking = false }
            }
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
}
