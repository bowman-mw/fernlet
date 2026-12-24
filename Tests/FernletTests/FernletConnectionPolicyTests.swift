// FernletConnectionPolicyTests.swift
// FernletTests
//
// How Fernlet's connections behave, pinned. Until ProximityKit 0.5.0 these numbers were ProximityKit's own;
// they are Fernlet's now, and a Fernlet from before must meet this one exactly as it did. So every value is
// written out here, not read from the code that states it.

import FernletConnections
import FernletDomainModel
import FernletSocial
import Foundation
import ProximityKit
import SwiftUI
import Testing
@testable import Fernlet

@MainActor
@Suite struct FernletConnectionPolicyTests {

    /// 16 MiB, the widest message a friend's phone may send.
    private static let friendBytes = 16 * 1024 * 1024

    @Test func theHoldIsTwentyFiveCentimetersForASecond() {
        #expect(ProximityTapHold.fernlet == ProximityTapHold(distanceMeters: 0.25, seconds: 1))
        #expect(ProximityApproachCue.commitMeters == 0.25, "the plate's tick is the hold's own distance")
    }

    @Test func everyPolicyIsItsValuesFrom04x() {
        let hold = ProximityTapHold(distanceMeters: 0.25, seconds: 1)
        #expect(ProximityConnectionPolicy.friendWhenClose == ProximityConnectionPolicy(
            label: "friend", confirmation: .whenClose(hold), reconnects: true, maximumInboundBytes: Self.friendBytes))
        #expect(ProximityConnectionPolicy.friendOnceVerified == ProximityConnectionPolicy(
            label: "friend", confirmation: .onceVerified, reconnects: true, maximumInboundBytes: Self.friendBytes))
        #expect(ProximityConnectionPolicy.householdCatchUp == ProximityConnectionPolicy(
            label: "friend", confirmation: .whenClose(hold), reconnects: true, maximumInboundBytes: Self.friendBytes))
        #expect(ProximityConnectionPolicy.trainer == ProximityConnectionPolicy(
            label: "trainer", confirmation: .byPerson(rememberedPeersSkip: true), reconnects: false,
            maximumInboundBytes: 4 * 1024 * 1024))
    }

    /// The hangout, as the app's own store states it.
    @Test func theHangoutKeepsItsWaits() {
        let mesh = makeTestStore().proximityMesh
        #expect(mesh.policy == .friendWhenClose)
        #expect(mesh.searchGiveUpSeconds == 300 && mesh.joinRequestSeconds == 300, "five minutes each")
        #expect(mesh.newMeshName().split(separator: "-").count == 2, "two words: \(mesh.newMeshName())")
    }

    /// Recipe sharing links once verified; tap to connect waits for the phones to be close.
    @Test func thePairProfilesStateTheirPolicies() {
        #expect(ProximityPairProfile.recipeShare(in: .fernlet).policy == .friendOnceVerified)
        let tap = ProximityTapRendezvousProfile.tapToConnect(in: .fernlet)
        #expect(tap.pair.policy == .friendWhenClose)
        #expect(tap.questionSeconds == 120 && tap.closeDistanceMeters == 3)
    }

    /// A label names a mode only by its exact spelling; anything else names none.
    @Test func anUnknownLabelNamesNoMode() {
        #expect(ProximityMode(policyLabel: "trainer") == .trainer && ProximityMode(policyLabel: "friend") == .friend)
        for label in ["", "coach", "Trainer", "FRIEND", "trainer ", "friend\u{200B}"] {
            #expect(ProximityMode(policyLabel: label) == nil, "\"\(label)\" was guessed")
        }
    }

    // MARK: The mesh's problems

    /// Every problem a hangout can report has a sentence, and the four a person can meet are the ones
    /// ProximityKit wrote until 0.5.0, each its own.
    @Test func everyMeshProblemHasItsSentence() {
        let sentences = MeshSessionProblem.allCases.map { "\(MeshProblemCopy.message($0))" }
        #expect(Set(sentences).count == MeshSessionProblem.allCases.count)
        let frozen: [(MeshSessionProblem, String)] = [
            (.joinerNotLetIn, "Couldn't let them in just now — ask them to try again."),
            (.newKeyNotStarted, "Couldn't start the new session key. Rejoining…"),
            (.leftOutOfNewKey, "You were excluded from the key rotation. Rejoining…"),
            (.newKeyNotOpened, "Couldn't join the new session key. Rejoining…")
        ]
        for (problem, sentence) in frozen {
            #expect(MeshProblemCopy.message(problem) == LocalizedStringKey(sentence), "\(problem) no longer says: \(sentence)")
        }
    }
}
