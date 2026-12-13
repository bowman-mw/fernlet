// SessionFriendOfferTests.swift
// FernletTests
//
// The "keep as friends" question of a hangout survives a force-quit (owner, 2026-12-01, question Q5 of
// Docs/Session-Photos-Review-First-Design-2026-09-30.md): the sealed record's own rules (format,
// expiry, corruption, an unreadable key) and the session photos' use of it (rebuilt after a kill, gone
// the moment it is answered, blocked, removed, erased or old, never written in a decoy, asked once with
// the photos). Delete Everything's two halves, the photos that stay and the offer that goes, are in
// `DeleteAllDataTests`.

import CryptoKit
import Foundation
import Testing
import UIKit
@testable import FernletCrypto
import FernletConnections
import FernletDomainModel
@testable import PrivateMediaStore
@testable import FernletSocial
@testable import ProximityKit
@testable import Fernlet

// MARK: - The sealed record

/// `PendingSessionPhotoStore`'s friend offer over a real directory and an in-memory key.
@MainActor
@Suite(.serialized)
struct SessionFriendOfferStoreTests {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("SessionFriendOfferStoreTests-\(UUID().uuidString)", isDirectory: true)
    }

    private func offerURL(_ directory: URL) -> URL {
        directory.appendingPathComponent("PendingFriendOffer.sealed")
    }

    private func person(_ name: String, endedAt: Date) -> SessionFriendOfferPerson {
        SessionFriendOfferPerson(
            fingerprint: "fp-\(name)", displayName: name,
            signingPublicKey: Data(repeating: 7, count: 32), keyAgreementPublicKey: Data(repeating: 8, count: 32),
            hangoutEndedAt: endedAt
        )
    }

    /// The offer comes back from a fresh store over the same directory, as an `FMA2` box that says
    /// neither the name nor the fingerprint, in a directory kept out of device backups.
    @Test func theOfferRoundTripsSealedAndOutOfBackups() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = SymmetricKey(size: .bits256)
        let offer = SessionFriendOffer(people: [person("Secret-Sam", endedAt: t0)])

        #expect(PendingSessionPhotoStore(directory: directory, keyProvider: InMemoryPrivateMediaKeyProvider(key: key))
            .saveFriendOffer(offer))

        let reopened = PendingSessionPhotoStore(directory: directory, keyProvider: InMemoryPrivateMediaKeyProvider(key: key))
        #expect(reopened.loadFriendOffer(now: t0) == .loaded(offer))
        let bytes = try Data(contentsOf: offerURL(directory))
        #expect(bytes.starts(with: Data("FMA2".utf8)))
        #expect(bytes.range(of: Data("Secret-Sam".utf8)) == nil)
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        #expect(reopened.load(now: t0) == .loaded(.empty), "the photo index's load neither reads nor sweeps it")
        #expect(FileManager.default.fileExists(atPath: offerURL(directory).path))
    }

    /// 7 days from the hangout's end: still there a second before, erased from the disk at the instant
    /// itself, each person by their own hangout; a stamp far ahead of the clock does not stretch it.
    @Test func anOfferGoesSevenDaysAfterItsHangout() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = PendingSessionPhotoStore(directory: directory, keyProvider: InMemoryPrivateMediaKeyProvider())
        #expect(SessionFriendOffer.lifetime == 7 * 24 * 60 * 60)
        let older = person("Ann", endedAt: t0)
        let newer = person("Bea", endedAt: t0.addingTimeInterval(60))
        try #require(store.saveFriendOffer(SessionFriendOffer(people: [older, newer])))
        let due = t0.addingTimeInterval(SessionFriendOffer.lifetime)

        #expect(store.loadFriendOffer(now: due.addingTimeInterval(-1)) == .loaded(SessionFriendOffer(people: [older, newer])))
        #expect(store.loadFriendOffer(now: due) == .loaded(SessionFriendOffer(people: [newer])), "only the older one is due")
        #expect(store.loadFriendOffer(now: t0.addingTimeInterval(1)) == .loaded(SessionFriendOffer(people: [newer])),
                "and it left the file, not just the answer")
        #expect(store.loadFriendOffer(now: due.addingTimeInterval(60)) == .loaded(.empty))
        #expect(!FileManager.default.fileExists(atPath: offerURL(directory).path), "nobody left: no file")

        try #require(store.saveFriendOffer(SessionFriendOffer(people: [person("Cy", endedAt: t0.addingTimeInterval(30 * 86_400))])))
        #expect(store.loadFriendOffer(now: t0) == .loaded(.empty), "a stamp a month ahead is a wrong clock")
    }

    /// A record that does not open, or opens as something this build does not read, is removed, and the
    /// photos beside it are untouched.
    @Test func aCorruptRecordIsRemovedAndThePhotosStay() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let key = SymmetricKey(size: .bits256)
        let store = PendingSessionPhotoStore(directory: directory, keyProvider: InMemoryPrivateMediaKeyProvider(key: key))
        let photo = FriendPhotoPayload(imageData: Data(), senderName: "Sam", senderFingerprint: "fp-sam")
        let held = HeldSessionPhoto(key: HeldPhotoKey(origin: "fp-sam", itemID: photo.id), heldAt: t0, payload: photo)
        let (outcome, index) = store.hold(held, imageData: MeshRoutedPhotoFixtures.tinyJPEG(), into: .empty)
        try #require(outcome == .held)

        try #require(store.saveFriendOffer(SessionFriendOffer(people: [person("Ann", endedAt: t0)])))
        try Data("FMA2 not a box".utf8).write(to: offerURL(directory))
        #expect(store.loadFriendOffer(now: t0) == .unusable(removed: true))
        #expect(!FileManager.default.fileExists(atPath: offerURL(directory).path))

        let purpose = FernletCryptoPurpose.AEAD.privatePendingSessionFriendOfferV1
        let box = try AES.GCM.seal(Data(#"{"schemaVersion":2,"people":[]}"#.utf8), using: key,
                                   authenticating: Data(purpose.rawValue.utf8))
        try (Data("FMA2".utf8) + (try #require(box.combined))).write(to: offerURL(directory))
        #expect(store.loadFriendOffer(now: t0) == .unusable(removed: true), "another build's format goes too")

        #expect(store.load(now: t0) == .loaded(index))
        #expect(store.imageData(for: try #require(index.photos.first)) != nil)
    }

    /// No key right now is not corruption: nothing is read, written or removed until there is one.
    @Test func anUnreadableKeyDefersAndKeepsTheRecord() throws {
        let directory = makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let keys = SwitchableMediaKeyProvider()
        let store = PendingSessionPhotoStore(directory: directory, keyProvider: keys)
        let offer = SessionFriendOffer(people: [person("Ann", endedAt: t0)])
        try #require(store.saveFriendOffer(offer))

        keys.available = false
        #expect(store.loadFriendOffer(now: t0) == .deferred(.noKey))
        #expect(!store.saveFriendOffer(SessionFriendOffer(people: [person("Bea", endedAt: t0)])))
        keys.available = true
        #expect(store.loadFriendOffer(now: t0) == .loaded(offer))
    }

    /// The record holds two full rosters and no more, refuses oversized fields, and cuts a long name.
    @Test func theRecordIsBounded() {
        #expect(SessionFriendOffer.maxPeople == 2 * MeshNetworkManager.maxSessionRosterEntries)
        let many = (0..<100).map { person("p\($0)", endedAt: t0) }
        #expect(SessionFriendOffer(people: many).people.count == SessionFriendOffer.maxPeople)
        let hugeKey = SessionFriendOfferPerson(
            fingerprint: "fp", displayName: "x", signingPublicKey: Data(count: 65),
            keyAgreementPublicKey: Data(count: 32), hangoutEndedAt: t0)
        #expect(SessionFriendOffer(people: [hugeKey]).people.isEmpty)
        #expect(person(String(repeating: "a", count: 5_000), endedAt: t0).displayName.count == 64)
    }
}

// MARK: - The question

/// The friend offer through the session photos: one hangout, a kill, and a second composition over the
/// same store standing for the relaunch.
@MainActor
@Suite(.serialized)
struct SessionFriendOfferTests {
    let store = makeTestStore()

    private let beaKey = Data(repeating: 7, count: 32)
    private var beaFingerprint: String { IdentityService.fingerprint(of: beaKey) }

    /// A hangout in progress with Bea committed, her commit written down as the observer writes it.
    private func hangoutWithBea() -> FernletMeshFeatures {
        let features = LastMemberReviewFixtures.foundedFeatures(store: store)
        HeldPhotos.openGate(on: features.mesh)
        join("Bea", key: beaKey, features)
        return features
    }

    private func join(_ name: String, key: Data, _ features: FernletMeshFeatures) {
        features.mesh.recordSessionParticipant(
            displayName: name, fingerprint: IdentityService.fingerprint(of: key),
            signingPublicKey: key, keyAgreementPublicKey: Data(repeating: 8, count: 32)
        )
        features.photos.refreshFriendOfferRecord()
    }

    /// The app opened again after a kill: a fresh composition over the same files, the gate open.
    private func relaunch() -> FernletMeshFeatures {
        let features = FernletMeshRig.features(store: store, transport: FakeMeshTransportSession())
        HeldPhotos.openGate(on: features.mesh)
        return features
    }

    private func offered(_ features: FernletMeshFeatures) -> [String] {
        features.photos.pendingFriendReview?.entries.map(\.displayName) ?? []
    }

    private var offerURL: URL {
        HeldPhotoFixtures.pendingDirectory(store).appendingPathComponent(PendingSessionPhotoStore.friendOfferFileName)
    }

    private var offerIsOnDisk: Bool { FileManager.default.fileExists(atPath: offerURL.path) }

    /// Killed in the middle, and killed after the end: both relaunches ask about Bea, with the keys a
    /// keep needs, and the keep works.
    @Test func aKillRebuildsTheQuestionAndItCanBeAnswered() throws {
        let running = hangoutWithBea()
        defer { running.mesh.leaveMesh() }
        try #require(running.mesh.isSessionLive, "a kill in the middle")
        #expect(offered(relaunch()) == ["Bea"])

        running.mesh.leaveSession()
        let after = relaunch()
        let batch = try #require(after.photos.pendingFriendReview)
        #expect(batch.photos.isEmpty && !after.photos.hasOutstandingPhotoReview, "no photo was taken: the prompt asks")
        let bea = try #require(batch.entries.first)
        #expect(bea.signingPublicKey == beaKey && bea.keyAgreementPublicKey == Data(repeating: 8, count: 32))
        #expect(FriendMintingReview.eligibleCandidates(roster: batch.entries, trustedPeers: store.trustedProximityPeers).count == 1)

        store.keepProximityFriends(from: batch.entries, keptFingerprints: [beaFingerprint])
        after.photos.completeFriendReview(batch.id)
        #expect(store.isTrustedProximityPeer(signingPublicKey: beaKey))
        #expect(!offerIsOnDisk, "answered: the record is gone")
        #expect(offered(relaunch()).isEmpty)
    }

    /// Skipping everybody is an answer too, and is not asked again after a relaunch.
    @Test func aSkippedQuestionIsNotAskedAgain() throws {
        let features = hangoutWithBea()
        features.mesh.leaveSession()
        try #require(offerIsOnDisk)
        let batch = try #require(features.photos.pendingFriendReview)

        features.photos.completeFriendReview(batch.id)

        #expect(!offerIsOnDisk)
        #expect(relaunch().photos.pendingFriendReview == nil)
        #expect(!store.isTrustedProximityPeer(signingPublicKey: beaKey))
    }

    /// The camera's Develop review answers the people it showed; somebody who joined while it was up
    /// stays asked about.
    @Test func theDevelopReviewsAnswerLeavesOnlyWhoItNeverShowed() {
        let features = hangoutWithBea()
        defer { features.mesh.leaveMesh() }
        join("Cy", key: Data(repeating: 9, count: 32), features)

        features.photos.consumeLiveCandidates(fingerprints: [beaFingerprint])

        #expect(features.mesh.sessionRoster.map(\.displayName) == ["Cy"])
        #expect(offered(relaunch()) == ["Cy"])
    }

    /// A name shared after the commit reaches the record, so a relaunch never asks about a fingerprint.
    @Test func aNameSharedLaterIsTheNameAskedAbout() {
        let features = LastMemberReviewFixtures.foundedFeatures(store: store)
        defer { features.mesh.leaveMesh() }
        HeldPhotos.openGate(on: features.mesh)
        join(beaFingerprint, key: beaKey, features)
        features.mesh.renameSessionParticipant(fingerprint: beaFingerprint, to: "Bea")
        features.photos.refreshFriendOfferRecord()
        #expect(offered(relaunch()) == ["Bea"])
    }

    /// Blocking or reporting somebody takes them out at once, on this run and the next, and unblocking
    /// them later does not bring the old question back. The store's own features are used, as the app's
    /// block reaches those.
    @Test func blockingOrReportingTakesThePersonOut() throws {
        let features = store.meshFeatures
        HeldPhotos.openGate(on: features.mesh)
        let cyKey = Data(repeating: 9, count: 32)
        join("Bea", key: beaKey, features)
        join("Cy", key: cyKey, features)
        join("Di", key: Data(repeating: 10, count: 32), features)
        features.mesh.leaveSession()
        try #require(offered(features).count == 3)

        store.blockProximityPeer(signingPublicKey: beaKey)
        store.reportProximityPeer(signingPublicKey: cyKey, reason: .offensive)
        #expect(offered(features) == ["Di"])
        store.unblockProximityPeer(signingPublicKey: beaKey)
        #expect(offered(relaunch()) == ["Di"])
    }

    /// A member the hangout removed leaves the question and the record.
    @Test func aRemovedMemberLeavesTheRecord() {
        let features = hangoutWithBea()
        features.mesh.leaveSession()
        features.photos.dropRemovedMemberFromReview(fingerprint: beaFingerprint)
        #expect(!offerIsOnDisk)
        #expect(offered(relaunch()).isEmpty)
    }

    /// Somebody already a friend is never written: the question would not ask about them.
    @Test func aFriendIsNeverWrittenDown() {
        store.trustProximityPeer(
            ProximityCoordinator.PeerIdentity(
                id: UUID(), displayName: "Bea", signingPublicKey: beaKey,
                keyAgreementPublicKey: Data(repeating: 8, count: 32), fingerprint: beaFingerprint,
                rangingMode: .none, firstSeenAt: Date()),
            mode: .friend)
        let features = hangoutWithBea()
        defer { features.mesh.leaveMesh() }
        #expect(!offerIsOnDisk)
    }

    /// A decoy writes nothing, whatever happens in it; the moment it ends, what is waiting is written.
    @Test func aDecoyWritesNothing() {
        let features = LastMemberReviewFixtures.foundedFeatures(store: store)
        defer { features.mesh.leaveMesh() }
        HeldPhotos.openGate(on: features.mesh)
        DeviceBindingID.$testOverride.withValue(.identifier(MeshP3Acceptance.install)) {
            _ = features.mesh.applyRoutedAccessGate(HeldPhotoFixtures.duressGate, now: Date())
        }
        join("Bea", key: beaKey, features)
        features.mesh.leaveSession()
        #expect(!offerIsOnDisk, "nothing under the decoy")

        HeldPhotos.openGate(on: features.mesh)
        #expect(offerIsOnDisk, "and the question is kept once it ends")
        #expect(offered(relaunch()) == ["Bea"])
    }

    /// Seven days: a question still in memory goes when the app next comes back, and its photos stay.
    @Test func aWeekOldQuestionGoesAndItsPhotosStay() throws {
        let features = hangoutWithBea()
        defer { features.mesh.leaveMesh() }
        LastMemberReviewFixtures.capture(1, on: features.photos)
        features.mesh.leaveSession()
        try #require(offered(features) == ["Bea"])

        features.photos.applyAccessGate(isRising: true, now: Date().addingTimeInterval(SessionFriendOffer.lifetime + 60))

        #expect(offered(features).isEmpty && features.photos.pendingReviewPhotos.count == 1)
        #expect(!offerIsOnDisk)
    }

    /// With photos, one review asks both, and neither is asked again: not by the prompt on this run, and
    /// not after another relaunch.
    @Test func aHangoutWithPhotosIsAskedAboutOnce() async throws {
        let running = hangoutWithBea()
        LastMemberReviewFixtures.capture(2, on: running.photos)
        let features = relaunch()
        let presenter = RecordingReviewPresenter()
        let coordinator = ReviewCoordinatorFixtures.coordinator(features, host: store, presenter: presenter)
        coordinator.evaluateNow()
        try #require(coordinator.isShowing, "photos first")
        #expect(coordinator.photos.count == 2 && coordinator.candidates.map(\.displayName) == ["Bea"])

        await coordinator.keepSelected()

        #expect(!coordinator.isShowing)
        #expect(features.photos.meshPhotos.count == 2)
        #expect(features.photos.pendingFriendReview == nil, "nothing left for the prompt to ask")
        #expect(!store.isTrustedProximityPeer(signingPublicKey: beaKey), "she was left unticked")
        #expect(!offerIsOnDisk)
        #expect(relaunch().photos.pendingFriendReview == nil)
    }

    /// Opened while the key cannot be read: nothing is asked, nothing is overwritten, and the unlock
    /// asks both halves together, so the prompt never gets the people before the photos.
    @Test func aLockedLaunchAsksBothHalvesAtTheUnlock() throws {
        let keys = SwitchableMediaKeyProvider()
        let first = FernletMeshRig.features(store: store, transport: FakeMeshTransportSession(), heldPhotoKeys: keys)
        first.mesh.currentMesh = MeshP3Acceptance.mesh(for: first.mesh)
        HeldPhotos.openGate(on: first.mesh)
        join("Bea", key: beaKey, first)
        LastMemberReviewFixtures.capture(1, on: first.photos)
        try #require(HeldPhotos.all(first.photos).count == 1 && offerIsOnDisk)
        let sealed = try Data(contentsOf: offerURL)

        keys.available = false
        let locked = FernletMeshRig.features(store: store, transport: FakeMeshTransportSession(), heldPhotoKeys: keys)
        #expect(locked.photos.pendingFriendReview == nil)
        join("Cy", key: Data(repeating: 9, count: 32), locked)
        #expect(try Data(contentsOf: offerURL) == sealed, "an unread record is never written over")

        keys.available = true
        HeldPhotos.openGate(on: locked.mesh)
        let batch = try #require(locked.photos.pendingFriendReview)
        #expect(batch.photos.count == 1 && batch.entries.map(\.displayName) == ["Bea"])
        #expect(Set(offered(relaunchWith(keys))) == ["Bea", "Cy"], "and the next write holds both hangouts")
    }

    private func relaunchWith(_ keys: SwitchableMediaKeyProvider) -> FernletMeshFeatures {
        let features = FernletMeshRig.features(store: store, transport: FakeMeshTransportSession(), heldPhotoKeys: keys)
        HeldPhotos.openGate(on: features.mesh)
        return features
    }
}
