// SessionFriendOfferKeeper.swift
// FernletSocial/Mesh
//
// The "keep as friends" question of a hangout, kept through a force-quit (owner, 2026-12-01, question
// Q5 of Docs/Session-Photos-Review-First-Design-2026-09-30.md): what `MeshSessionPhotos` writes down
// while a hangout runs, at its end and as the question is answered, and what it reads back at launch.

import FernletFoundation
import Foundation
import PrivateMediaStore
import ProximityKit

/// Keeps the sealed record of who a hangout's "keep as friends" question may still ask about in step
/// with memory, and hands it back once after a relaunch.
///
/// The record is a projection, never a second source: every write is the whole of what memory holds now
/// (the unanswered review's people and the live roster's), so whoever leaves memory, answered, blocked,
/// removed or expired, leaves the file in the same write, and an empty answer removes the file. The one
/// thing it adds is when each person's hangout ended, which the record's lifetime is measured from.
///
/// Members: the pending corpus's store (the photos' own directory and device-bound key), the end time of
/// each person in the unanswered review, the record last written, the people read back and not yet handed
/// to the review, and whether the file could not be read yet. While it could not, nothing writes it.
///
/// Concurrency: main-actor state, owned by ``MeshSessionPhotos`` and used only from it.
@MainActor
final class SessionFriendOfferKeeper {
    /// How much older a live person's stamp may grow before it is worth a write of its own: long enough
    /// that a burst of commits writes once per change, short enough not to matter against 7 days.
    private static let stampDrift: TimeInterval = 15 * 60

    private let store: PendingSessionPhotoStore
    /// When each unanswered person's hangout ended, by fingerprint. Bounded by the record's own cap.
    private var endedAt: [String: Date] = [:]
    /// What the file says, as far as this process knows.
    private var committed = SessionFriendOffer.empty
    /// Read back from the file and not yet handed to the review (``takeRestored()``).
    private var restored: [SessionFriendOfferPerson] = []
    /// Whether a file exists that could not be read yet (a locked phone).
    private(set) var isUnread = false

    /// A keeper over the pending corpus.
    ///
    /// - Parameter store: The session photos' pending store.
    init(store: PendingSessionPhotoStore) {
        self.store = store
    }

    /// Reads the record a force-quit left, erasing whatever expired. A record that cannot be used is
    /// removed by the store; one that cannot be read yet is left for the next call.
    func load(now: Date) {
        switch store.loadFriendOffer(now: now) {
        case .loaded(let offer):
            isUnread = false
            committed = offer
            restored = offer.people
        case .deferred:
            isUnread = true
        case .unusable:
            isUnread = false
            committed = .empty
            restored = []
        }
    }

    /// The people read back, as the review's candidates, once: they are the review's from here on.
    func takeRestored() -> [MeshSessionRosterEntry] {
        let people = restored
        restored = []
        for person in people where endedAt[person.fingerprint] == nil {
            endedAt[person.fingerprint] = person.hangoutEndedAt
        }
        return people.map {
            MeshSessionRosterEntry(
                displayName: $0.displayName, fingerprint: $0.fingerprint,
                signingPublicKey: $0.signingPublicKey, keyAgreementPublicKey: $0.keyAgreementPublicKey
            )
        }
    }

    /// Stamps the people of a hangout that just ended: their seven days start now.
    func noteHangoutEnded(_ entries: [MeshSessionRosterEntry], now: Date) {
        for entry in entries { endedAt[entry.fingerprint] = now }
    }

    /// `entries` without the people whose time has passed. An entry with no stamp is current.
    func current(_ entries: [MeshSessionRosterEntry], now: Date) -> [MeshSessionRosterEntry] {
        entries.filter { entry in
            guard let ended = endedAt[entry.fingerprint] else { return true }
            return SessionFriendOffer.isCurrent(endedAt: ended, now: now)
        }
    }

    /// Drops people read back and not yet handed over, for a block or a removal that arrives first.
    func dropRestored(where leaves: (SessionFriendOfferPerson) -> Bool) {
        restored.removeAll(where: leaves)
    }

    /// Writes the record memory implies now, when it differs from the one on disk.
    ///
    /// - Parameters:
    ///   - unanswered: The review's people who may still be asked about.
    ///   - live: The live roster's people who may be, stamped `now`: a force-quit in the middle of a
    ///     hangout leaves the last write as the only end there is.
    ///   - now: This phone's clock.
    func write(unanswered: [MeshSessionRosterEntry], live: [MeshSessionRosterEntry], now: Date) {
        if isUnread { load(now: now) }
        guard !isUnread else {
            FernletAuditLog.log("mesh.friendOffer.writeSkippedWhileUnread")
            return
        }
        endedAt = endedAt.filter { stamp in unanswered.contains { $0.fingerprint == stamp.key } }
        let liveIDs = Set(live.map(\.fingerprint))
        let waiting = unanswered.filter { !liveIDs.contains($0.fingerprint) }
        let listed = liveIDs.union(waiting.map(\.fingerprint))
        let people = live.map { Self.person($0, endedAt: now) }
            + waiting.map { Self.person($0, endedAt: endedAt[$0.fingerprint] ?? now) }
            + restored.filter { !listed.contains($0.fingerprint) }
        let next = SessionFriendOffer(people: people)
        guard !isSettled(next) else { return }
        if store.saveFriendOffer(next) { committed = next }
    }

    /// Delete Everything and the silent wipe: forgets everyone and removes the file, read or not.
    ///
    /// - Returns: Whether no record is on disk.
    func erase() -> Bool {
        endedAt = [:]
        restored = []
        committed = .empty
        let removed = store.removeFriendOffer()
        if removed { isUnread = false }
        return removed
    }

    /// Whether the file already says `next`, a live person's stamp being allowed to lag a little.
    private func isSettled(_ next: SessionFriendOffer) -> Bool {
        guard next.people.count == committed.people.count else { return false }
        return zip(next.people, committed.people).allSatisfy { new, old in
            new.fingerprint == old.fingerprint && new.displayName == old.displayName
                && new.signingPublicKey == old.signingPublicKey
                && new.keyAgreementPublicKey == old.keyAgreementPublicKey
                && abs(new.hangoutEndedAt.timeIntervalSince(old.hangoutEndedAt)) < Self.stampDrift
        }
    }

    private static func person(_ entry: MeshSessionRosterEntry, endedAt: Date) -> SessionFriendOfferPerson {
        SessionFriendOfferPerson(
            fingerprint: entry.fingerprint, displayName: entry.displayName,
            signingPublicKey: entry.signingPublicKey, keyAgreementPublicKey: entry.keyAgreementPublicKey,
            hangoutEndedAt: endedAt
        )
    }
}
