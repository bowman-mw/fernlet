// ShareSenderBlockTests.swift
// FernletTests
//
// Blocking the sender of a recipe or workout from its review (owner's picks, 2026-12-19): who the review
// offers to block, what a block takes with it, and the name it leaves in Friends & Blocks.

import FernletConnections
import FernletDomainModel
import FernletExchange
@testable import FernletSocial
import Foundation
import ProximityKit
import Testing
@testable import Fernlet

@MainActor
struct ShareSenderBlockTests {

    private func peer(_ name: String, key: UInt8) -> ProximityCoordinator.PeerIdentity {
        let signing = Data(repeating: key, count: 32)
        return ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: name, signingPublicKey: signing, keyAgreementPublicKey: Data(repeating: key &+ 1, count: 32),
            fingerprint: IdentityService.fingerprint(of: signing), rangingMode: .none, firstSeenAt: Date())
    }

    private func recipe() throws -> Data {
        let date = Date(timeIntervalSince1970: 1_779_664_800)
        let recipe = RecipeDefinition(
            name: "Oats", servings: 1, ingredients: [], notes: "", source: "manual", createdAt: date, updatedAt: date)
        return try JSONEncoder().encode(RecipeShareCodec.proximityPayload(for: recipe, foodItems: []))
    }

    private func workout() throws -> Data {
        let plan = ExchangeWorkoutPlanBuilder.finishedPlan(
            id: UUID(), name: "Push day", isActivity: false, lines: ["Bench press - 3 x 8"])
        return try ProximityWorkoutSharePayload(packetData: try WorkoutPlanExchangePacket(plan: plan).encodedData()).wireData()
    }

    /// The one recipe waiting in `store`, sent by `peer`.
    private func waitingRecipe(
        in store: FernletStore, from peer: ProximityCoordinator.PeerIdentity, keyLasts: Bool = true
    ) throws -> PendingProximityRecipeShare {
        store.recipeShareManager.receive(
            .recipeShare, senderName: peer.displayName, plaintext: try recipe(), from: peer, keyLasts: keyLasts)
        return try #require(store.recipeShareManager.pendingRecipeShares.first)
    }

    /// A share carries its sender's key only when that key is one they will show again.
    @Test func onlyALastingKeyReachesTheReview() throws {
        let store = makeTestStore()
        let robin = peer("Robin", key: 7)
        let passing = try waitingRecipe(in: store, from: robin, keyLasts: false)
        #expect(passing.senderSigningPublicKey == nil && passing.senderFingerprint == robin.fingerprint)
        #expect(store.receivedShareSender(of: passing) == ReceivedShareSender(name: "Robin", blockKey: nil))

        let sam = peer("Sam", key: 9)
        store.recipeShareManager.receiveHangoutShare(.workoutShare, senderName: "Sam", plaintext: try workout(), from: sam)
        let linked = try #require(store.recipeShareManager.pendingWorkoutShares.first)
        #expect(store.receivedShareSender(of: linked) == ReceivedShareSender(name: "Sam", blockKey: sam.signingPublicKey))
    }

    /// Blocking takes their waiting recipe or workout, leaves everybody else's, and keeps the name they showed.
    @Test(arguments: [PayloadType.recipeShare, .workoutShare])
    func blockingTakesTheirWaitingSharesAndKeepsTheirName(_ type: PayloadType) throws {
        let store = makeTestStore()
        let manager = store.recipeShareManager
        let robin = peer("Robin", key: 7), sam = peer("Sam", key: 9)
        let body = type == .recipeShare ? recipe : workout
        manager.receiveHangoutShare(type, senderName: "Sam", plaintext: try body(), from: sam)
        manager.receiveHangoutShare(type, senderName: "Robin", plaintext: try body(), from: robin)
        #expect(manager.pendingRecipeShares.count + manager.pendingWorkoutShares.count == 2)
        let sender = type == .recipeShare
            ? store.receivedShareSender(of: try #require(manager.pendingRecipeShares.first { $0.senderDisplayName == "Robin" }))
            : store.receivedShareSender(of: try #require(manager.pendingWorkoutShares.first { $0.senderDisplayName == "Robin" }))
        let key = try #require(sender.blockKey)

        store.blockProximityPeer(signingPublicKey: key, shownName: sender.name)
        #expect(manager.pendingRecipeShares.map(\.senderDisplayName) + manager.pendingWorkoutShares.map(\.senderDisplayName) == ["Sam"])
        #expect(store.isBlockedProximitySigningKey(key))
        #expect(store.proximityTrustVault.peer(signingPublicKey: key)?.displayName == "Robin")
    }

    /// Nobody is offered for blocking who is a kept friend, and nobody at all in a decoy; a friend who was
    /// removed is offered like anyone else.
    @Test func keptFriendsAndADecoyHaveNoBlock() throws {
        let store = makeTestStore()
        let robin = peer("Robin", key: 7)
        let share = try waitingRecipe(in: store, from: robin)
        #expect(store.receivedShareSender(of: share).blockKey == robin.signingPublicKey)
        store.duressSessionActive = true
        #expect(store.receivedShareSender(of: share).blockKey == nil, "a decoy offers to block")
        store.duressSessionActive = false
        store.proximityTrustVault.trust(robin, mode: .friend)
        #expect(store.receivedShareSender(of: share).blockKey == nil, "a kept friend is offered for blocking")
        store.proximityTrustVault.revoke(signingPublicKey: robin.signingPublicKey)
        #expect(store.receivedShareSender(of: share).blockKey == robin.signingPublicKey)
    }

    /// Someone who showed no name is nobody's friend: no name in the review, and none filed. A kept friend
    /// with none keeps the floor.
    @Test func aSenderWithNoNameIsSomeoneNearby() throws {
        let store = makeTestStore()
        let nameless = peer("", key: 7)
        let share = try waitingRecipe(in: store, from: nameless)
        #expect(store.receivedShareSender(of: share).name == nil)
        store.recipeShareManager.dismissRecipeShare(share)

        let floor = peer("A friend", key: 9)
        #expect(store.receivedShareSender(of: try waitingRecipe(in: store, from: floor)).name == nil,
                "the floor a hangout stands in for a missing name is read as a name")

        store.proximityTrustVault.trust(nameless, mode: .friend)
        #expect(store.receivedShareSender(of: share).name == "A friend")
        store.proximityTrustVault.revoke(signingPublicKey: nameless.signingPublicKey)
        store.blockProximityPeer(signingPublicKey: nameless.signingPublicKey, shownName: nil)
        #expect(store.proximityTrustVault.peer(signingPublicKey: nameless.signingPublicKey)?.displayName == nameless.fingerprint)
    }

    /// The vault takes a shown name for a record with none, and never over one this phone already has.
    @Test func theVaultKeepsTheNameItAlreadyHas() {
        let vault = ProximityTrustVault()
        let robin = peer("Robin", key: 7), unnamed = peer("", key: 9)
        vault.trust(robin, mode: .friend)
        vault.block(signingPublicKey: robin.signingPublicKey, shownName: "Someone else")
        #expect(vault.peer(signingPublicKey: robin.signingPublicKey)?.displayName == "Robin")
        vault.block(signingPublicKey: unnamed.signingPublicKey)
        #expect(vault.peer(signingPublicKey: unnamed.signingPublicKey)?.displayName == unnamed.fingerprint)
        vault.block(signingPublicKey: unnamed.signingPublicKey, shownName: "Sam")
        #expect(vault.peer(signingPublicKey: unnamed.signingPublicKey)?.displayName == "Sam")
    }
}
