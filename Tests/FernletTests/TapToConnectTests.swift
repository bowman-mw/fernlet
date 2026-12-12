// TapToConnectTests.swift
// FernletTests
//
// World Friends (2026-10-31): meeting someone new by tapping phones, on Home and (2026-12-11) on Friends
// nearby. The run policy's new row (the tap rendezvous listens only with one of those pages in front of a foreground app, the switch on, no Low Power
// Mode, no decoy and no hangout), the hand-off's discovery exception on Home, the seams' new verb, and
// the controller's mesh doors (kept friends and tap matches, nobody else). The rendezvous's own privacy
// cells (nothing identifying before both say yes; rotation) live in ProximityKit's TapRendezvousTests.

import Foundation
import SwiftUI
import Testing
import FernletConnections
import FernletDomainModel
import LocalPersistence
import ProximityKit
@testable import Fernlet

/// Inputs over the tap row's facts, everything else at a neutral value.
private func tapInput(
    phase: ScenePhase = .active, tab: FernletTab = .home, session: ProximitySessionPresence = .absent,
    allow: Bool = true, lowPower: Bool = false, homeFront: Bool = true, pending: Bool = false, duress: Bool = false,
    photoBlock: Bool = false, nearbyFront: Bool = false, gaveUp: Bool = false
) -> ProximityRunPolicy.Input {
    ProximityRunPolicy.Input(
        scenePhase: phase, selectedTab: tab, duressSessionActive: duress, protectedDataAvailable: true,
        belowMinimumAge: false, deleteAllInProgress: false, continuation: .notRequested, session: session,
        allowNearbyPresence: false, allowNearbyRecipeShares: false, sessionPhotoReviewBlocksDiscovery: photoBlock,
        allowConnectByTapping: allow, lowPowerMode: lowPower, homeIsFrontmost: homeFront,
        friendsNearbyIsFrontmost: nearbyFront, tapHangoutPending: pending, nearbySearchGaveUp: gaveUp
    )
}

/// The tap rendezvous's run-policy row and the hand-off's discovery exception, over their whole product.
struct TapToConnectRunPolicyTests {

    @Test func theRendezvousRunsOnlyWithATapPageInFrontAndTheSwitchOn() {
        var rows = 0
        var wrong: [String] = []
        let phases: [ScenePhase] = [.active, .inactive, .background]
        let sessions: [ProximitySessionPresence] = [.absent, .meshHeld, .peerCommitted]
        // R2: bounded by 3 × 5 × 3 × 2⁶ rows.
        for phase in phases {
            for tab in FernletTab.allCases {
                for session in sessions {
                    for bits in 0..<64 {
                        let allow = bits & 1 != 0, lowPower = bits & 2 != 0, homeFront = bits & 4 != 0
                        let pending = bits & 8 != 0, duress = bits & 16 != 0
                        let nearbyFront = bits & 32 != 0
                        let input = tapInput(phase: phase, tab: tab, session: session, allow: allow,
                                             lowPower: lowPower, homeFront: homeFront, pending: pending, duress: duress,
                                             nearbyFront: nearbyFront)
                        let pageIsFront = (tab == .home && homeFront) || (tab == .social && nearbyFront)
                        let runs = phase != .background && pageIsFront && session == .absent && allow
                            && !lowPower && !pending && !duress
                        let state = ProximityRunPolicy.verdict(for: input).tapRendezvous
                        rows += 1
                        if state != (runs ? .foregroundOnly : .stop) { wrong.append("\(phase) \(tab) \(session) \(bits)") }
                    }
                }
            }
        }
        #expect(rows == 3 * FernletTab.allCases.count * 3 * 64)
        #expect(wrong.isEmpty, "the tap rendezvous ran, or failed to run, on these rows")
    }

    @Test func neverInTheBackgroundADecoyOrLowPowerMode() {
        let background = ProximityRunPolicy.verdict(for: tapInput(phase: .background)).tapRendezvous
        let decoy = ProximityRunPolicy.verdict(for: tapInput(duress: true)).tapRendezvous
        let lowPower = ProximityRunPolicy.verdict(for: tapInput(lowPower: true)).tapRendezvous
        let switchOff = ProximityRunPolicy.verdict(for: tapInput(allow: false)).tapRendezvous
        let covered = ProximityRunPolicy.verdict(for: tapInput(homeFront: false)).tapRendezvous
        #expect([background, decoy, lowPower, switchOff, covered] == [.stop, .stop, .stop, .stop, .stop])
        #expect(ProximityRunPolicy.verdict(for: tapInput()).tapRendezvous == .foregroundOnly)
    }

    @Test func aTapHandOffSearchesOnHomeOnlyUntilAPeerCommits() {
        let pending = ProximityRunPolicy.verdict(for: tapInput(pending: true))
        let committed = ProximityRunPolicy.verdict(for: tapInput(session: .peerCommitted, pending: true))
        let background = ProximityRunPolicy.verdict(for: tapInput(phase: .background, pending: true))
        let none = ProximityRunPolicy.verdict(for: tapInput())
        let food = ProximityRunPolicy.verdict(for: tapInput(tab: .food, pending: true))
        #expect(pending.discovery == .foregroundOnly && pending.tapRendezvous == .stop)
        #expect(committed.discovery == .hold)
        #expect(!background.discovery.isRunning && !food.discovery.isRunning && !none.discovery.isRunning)
    }

    /// State map `tap-to-connect#0` (owner 2026-12-01: "let the tap through"): photos from an ended hangout
    /// still waiting after "Not now" no longer lower the hand-off's search, so a tap both people said yes to —
    /// or a road trip's one-tap catch-up — starts its hangout. Everything else the block lowers stays lowered.
    @Test func aHandOffSearchesThroughThePhotoReviewBlock() {
        let handOff = ProximityRunPolicy.verdict(for: tapInput(pending: true, photoBlock: true))
        let friendsTab = ProximityRunPolicy.verdict(for: tapInput(tab: .social, photoBlock: true))
        let heldMesh = ProximityRunPolicy.verdict(for: tapInput(session: .meshHeld, pending: true, photoBlock: true))
        #expect(handOff.discovery == .foregroundOnly, "a hand-off searches even while old photos wait")
        #expect(friendsTab.discovery == .stop, "the block still keeps the Friends search from starting")
        #expect(heldMesh.discovery == .stop, "a held ended mesh is never resumed through the block")
    }

    /// Friends nearby (owner, 2026-12-11): the tap listens there beside the page's own search, whatever that
    /// search is doing, and the album around it never counts.
    @Test func friendsNearbyListensForATapBesideItsOwnSearch() {
        let nearby = ProximityRunPolicy.verdict(for: tapInput(tab: .social, homeFront: false, nearbyFront: true))
        let gaveUp = ProximityRunPolicy.verdict(for: tapInput(tab: .social, homeFront: false, nearbyFront: true, gaveUp: true))
        let album = ProximityRunPolicy.verdict(for: tapInput(tab: .social, homeFront: true))
        #expect(nearby.tapRendezvous == .foregroundOnly && nearby.discovery == .foregroundOnly)
        #expect(gaveUp.tapRendezvous == .foregroundOnly && gaveUp.discovery == .stop, "Stopped looking still meets by tapping")
        #expect(album.tapRendezvous == .stop, "the album grid listens for nobody")
    }

    /// A tap both people said yes to on Friends nearby searches through "Stopped looking" and through photos
    /// still waiting, and stops listening for another tap meanwhile.
    @Test func aHandOffOnFriendsSearchesThroughAGiveUpAndThePhotoBlock() {
        let gaveUp = ProximityRunPolicy.verdict(for: tapInput(tab: .social, pending: true, nearbyFront: true, gaveUp: true))
        let photos = ProximityRunPolicy.verdict(for: tapInput(tab: .social, pending: true, photoBlock: true, nearbyFront: true))
        let held = ProximityRunPolicy.verdict(for: tapInput(tab: .social, session: .meshHeld, pending: true, photoBlock: true))
        #expect(gaveUp.discovery == .foregroundOnly && gaveUp.tapRendezvous == .stop)
        #expect(photos.discovery == .foregroundOnly)
        #expect(held.discovery == .stop, "a held ended mesh is never resumed through the block")
    }

    /// The page's search had its doors shut to the matched person, so the hand-off starts it over; from a search
    /// that is down it starts one; and it never restarts a hangout, nor twice.
    @Test func aMatchOnFriendsNearbyStartsTheSearchOver() {
        func facts(searching: Bool, inSession: Bool = false, owes: Bool) -> ProximityRunTransition.MeshFacts {
            ProximityRunTransition.MeshFacts(
                isSearching: searching, isInSession: inSession, hasCommittedPeer: false,
                presenceListening: false, recipeShareListening: false, workoutShareListening: false, handOffOwesFreshSearch: owes)
        }
        let before = ProximityRunPolicy.verdict(for: tapInput(tab: .social, nearbyFront: true))
        let after = ProximityRunPolicy.verdict(for: tapInput(tab: .social, pending: true, nearbyFront: true))
        #expect(before.discovery == after.discovery, "no edge: only the owed search can act")
        let over = ProximityRunTransition.actions(from: before, to: after, mesh: facts(searching: true, owes: true))
        #expect(Array(over.prefix(3)) == [.stopJoin, .startJoin, .armDiscoveryTimeout])
        let down = ProximityRunTransition.actions(from: before, to: after, mesh: facts(searching: false, owes: true))
        #expect(Array(down.prefix(2)) == [.startJoin, .armDiscoveryTimeout])
        let held = ProximityRunTransition.actions(from: before, to: after, mesh: facts(searching: true, inSession: true, owes: true))
        let started = ProximityRunTransition.actions(from: before, to: after, mesh: facts(searching: true, owes: false))
        #expect(!held.contains(.stopJoin) && !held.contains(.startJoin))
        #expect(!started.contains(.stopJoin) && !started.contains(.startJoin))
    }

    @Test func theSeamsStartAndStopTheRendezvousOnEveryEdgeAndReconcileAStrayListener() {
        let off = ProximityRunPolicy.verdict(for: tapInput(homeFront: false))
        let on = ProximityRunPolicy.verdict(for: tapInput())
        let idle = ProximityRunTransition.MeshFacts(
            isSearching: false, isInSession: false, hasCommittedPeer: false,
            presenceListening: false, recipeShareListening: false, workoutShareListening: false, tapRendezvousListening: false)
        let up = ProximityRunTransition.MeshFacts(
            isSearching: false, isInSession: false, hasCommittedPeer: false,
            presenceListening: false, recipeShareListening: false, workoutShareListening: false, tapRendezvousListening: true)
        #expect(ProximityRunTransition.actions(from: off, to: on, mesh: idle).contains(.tapRendezvous(.foregroundOnly)))
        #expect(ProximityRunTransition.actions(from: on, to: off, mesh: up).contains(.tapRendezvous(.stop)))
        #expect(ProximityRunTransition.actions(from: off, to: off, mesh: up).contains(.tapRendezvous(.stop)))
        #expect(!ProximityRunTransition.actions(from: on, to: on, mesh: up).contains { if case .tapRendezvous = $0 { true } else { false } })
    }
}

/// The controller's mesh doors, hand-off window and what Home is shown.
@MainActor
struct TapToConnectControllerTests {

    private func makeStore(_ name: String) -> FernletStore {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)")
        return FernletStore(
            repository: LocalFernletRepository(fileURL: root.appendingPathComponent("db.json")),
            sensitiveVisibilityDefaults: UserDefaults(suiteName: "\(name)-\(UUID().uuidString)") ?? .standard,
            appGroupDirectory: root.appendingPathComponent("group", isDirectory: true),
            photoDocumentsDirectory: root.appendingPathComponent("photos", isDirectory: true),
            proximitySupportDirectory: root.appendingPathComponent("proximity", isDirectory: true),
            heartDropKeychainService: "com.fernlet.tests.heartdrop.\(UUID().uuidString)"
        )
    }

    private func friend(_ byte: UInt8, blocked: Bool = false, removed: Bool = false) -> ProximityTrustedPeerRecord {
        ProximityTrustedPeerRecord(
            displayName: "Sam", fingerprint: String(repeating: "a", count: 16),
            signingPublicKey: Data(repeating: byte, count: 32), keyAgreementPublicKey: Data(repeating: byte, count: 32),
            mode: .friend, revokedAt: removed ? Date() : nil, blockedAt: blocked ? Date() : nil)
    }

    @Test func theMeshDoorsAdmitKeptFriendsAndTapMatchesOnly() {
        let store = makeStore("tap-doors")
        let controller = store.tapToConnect
        controller.recordMatch(signingPublicKey: Data(repeating: 9, count: 32), fingerprint: "0123456789abcdef")
        let keys = controller.meshDoorKeys(friends: [friend(1), friend(2, blocked: true), friend(3, removed: true)])
        #expect(keys == [Data(repeating: 1, count: 32), Data(repeating: 9, count: 32)])
        #expect(controller.metByTappingFingerprints == ["0123456789abcdef"])
    }

    @Test func theFunnelNarrowsTheMeshDoorsOnEveryRun() {
        let store = makeStore("tap-funnel")
        #expect(store.meshNetworkManager.admissibleStrangerSigningKeys == nil, "a fresh manager's doors are D-4.3's")
        _ = store.reapplyProximityRunPolicy()
        #expect(store.meshNetworkManager.admissibleStrangerSigningKeys == [], "no friend and no tap: no stranger")
    }

    @Test func aMatchHoldsTheHandOffForItsWindowOnly() {
        let store = makeStore("tap-window")
        var clock = Date(timeIntervalSince1970: 10_000)
        let rendezvous = ProximityTapRendezvous(host: store, profile: .tapToConnect(in: store.proximityNamespace))
        let controller = TapToConnectController(rendezvous: rendezvous, now: { clock })
        #expect(!controller.isHangoutPending)
        controller.recordMatch(signingPublicKey: Data(repeating: 4, count: 32), fingerprint: "fedcba9876543210")
        #expect(controller.isHangoutPending)
        clock = clock.addingTimeInterval(TapToConnectController.handOffSeconds + 1)
        #expect(!controller.isHangoutPending)
        controller.endHandOff(linked: false)
        #expect(controller.pendingHangout == nil)
    }

    /// State map `tap-to-connect#0`: a hand-off that runs out of time is counted once, so Home says
    /// "Couldn't connect." — and one that linked, or an end with no hand-off, counts nothing.
    @Test func aHandOffThatRunsOutIsToldOnceAndALinkedOneIsNot() {
        let store = makeStore("tap-failed")
        let controller = store.tapToConnect
        controller.recordMatch(signingPublicKey: Data(repeating: 5, count: 32), fingerprint: "00112233445566aa")
        controller.endHandOff(linked: true)
        #expect(controller.presentation.handOffFailedCount == 0, "a linked hand-off is no failure")
        controller.recordMatch(signingPublicKey: Data(repeating: 6, count: 32), fingerprint: "00112233445566bb")
        controller.endHandOff(linked: false)
        controller.endHandOff(linked: false)
        #expect(controller.presentation.handOffFailedCount == 1, "one expiry, told once")
    }

    /// The hand-off asks for one fresh search per match, and for none once it has started or ended.
    @Test func aMatchOwesOneFreshSearch() {
        let store = makeStore("tap-owed")
        let controller = store.tapToConnect
        let manager = store.meshNetworkManager
        #expect(!controller.owesFreshSearch(in: manager))
        // No policy run between the match and the question.
        controller.onPolicyInputsChanged = nil
        controller.recordMatch(signingPublicKey: Data(repeating: 7, count: 32), fingerprint: "00112233445566cc")
        #expect(controller.owesFreshSearch(in: manager))
        controller.freshSearchStarted()
        #expect(!controller.owesFreshSearch(in: manager))
        controller.recordMatch(signingPublicKey: Data(repeating: 8, count: 32), fingerprint: "00112233445566dd")
        controller.endHandOff(linked: false)
        #expect(!controller.owesFreshSearch(in: manager), "an ended hand-off owes nothing")
    }

    /// A kept friend's phone on the same page is the hangout search's to link: the plate steps back for their
    /// card, and the question while their phone is being tapped.
    @Test func aFriendBeingTappedIsNotAskedAbout() {
        let alone = FriendsNearbyTap(distances: [], hasLinked: false)
        let across = FriendsNearbyTap(distances: [4], hasLinked: false)
        let near = FriendsNearbyTap(distances: [4, 1.2], hasLinked: false)
        let tapping = FriendsNearbyTap(distances: [0.1], hasLinked: false)
        let linked = FriendsNearbyTap(distances: [], hasLinked: true)
        #expect([alone, across, near, tapping, linked].map(\.isFriendClose) == [false, false, true, true, true])
        #expect([alone, across, near, tapping, linked].map(\.isFriendTapping) == [false, false, false, true, true])
    }

    @Test func theTapProfileIsItsOwnModeOnThePairRow() {
        let namespace = makeStore("tap-profile").proximityNamespace
        let profile = ProximityTapRendezvousProfile.tapToConnect(in: namespace)
        #expect(profile.pair.advertisementMode == "tap" && profile.pair.auditArea == "tapConnect")
        #expect(profile.pair.radio == namespace.family.radios.pair)
        #expect(profile.pair.advertisementMode != ProximityPairProfile.recipeShare(in: namespace).advertisementMode)
        #expect(profile.cardSignature.rawValue == "fernlet.tap.card.v1" && profile.sealSalt.rawValue == "fernlet.tap.seal.v1")
    }

    @Test func aDecoyRevealsTheStandardLook() throws {
        var dressed = CompanionAppearance.standard
        dressed.bodyCustomColorHex = "#FF8800"
        let decoy = try JSONDecoder().decode(CompanionAppearance.self, from: TapToConnectController.look(of: dressed, decoy: true))
        let real = try JSONDecoder().decode(CompanionAppearance.self, from: TapToConnectController.look(of: dressed, decoy: false))
        #expect(decoy == .standard && real == dressed)
    }
}
