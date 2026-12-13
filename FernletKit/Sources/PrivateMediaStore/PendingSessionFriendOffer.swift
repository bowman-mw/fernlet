import Foundation
import FernletCrypto
import FernletFoundation

// MARK: - Record model

/// One person a hangout's "keep as friends" question may still ask about, with the least a relaunch
/// needs to ask it and to keep them: their fingerprint, their two public keys, the name they shared,
/// and when the hangout last had them.
///
/// The store-side twin of ProximityKit's `MeshSessionRosterEntry`, which this module cannot import.
/// Nothing else about the person or the hangout is recorded: no photo, no place, no mesh id.
///
/// Frozen at rest: every property name is a field name of the sealed record.
///
/// Concurrency: an immutable `Sendable` value.
public nonisolated struct SessionFriendOfferPerson: Codable, Equatable, Sendable {
    /// The longest text field the record holds, in UTF-8 bytes; a longer fingerprint is refused and a
    /// longer name cut.
    static let maxTextBytes = 256
    /// The longest public key the record holds, in bytes (Ed25519 and X25519 keys are 32).
    static let maxKeyBytes = 64

    /// The person's fingerprint, which the record and the review both key on.
    public let fingerprint: String
    /// The name they shared, already moderated by the mesh; peer-supplied, so re-sanitized when kept.
    public let displayName: String
    /// Their Ed25519 signing key, the identity a keep records in the trust vault.
    public let signingPublicKey: Data
    /// Their X25519 key-agreement key, which a keep records beside it.
    public let keyAgreementPublicKey: Data
    /// The end of the hangout they were in, or the last time the record was written while it ran (what
    /// a force-quit in the middle of one leaves). The offer goes ``SessionFriendOffer/lifetime`` later.
    public let hangoutEndedAt: Date

    /// Creates a person's entry. The name is cut to the record's bound.
    public init(
        fingerprint: String, displayName: String,
        signingPublicKey: Data, keyAgreementPublicKey: Data, hangoutEndedAt: Date
    ) {
        self.fingerprint = fingerprint
        self.displayName = String(displayName.prefix(Self.maxTextBytes / 4))
        self.signingPublicKey = signingPublicKey
        self.keyAgreementPublicKey = keyAgreementPublicKey
        self.hangoutEndedAt = hangoutEndedAt
    }

    /// Whether every field is inside the record's bounds (R3: the peer supplied most of them).
    var isWithinBounds: Bool {
        !fingerprint.isEmpty && fingerprint.utf8.count <= Self.maxTextBytes
            && displayName.utf8.count <= Self.maxTextBytes * 4
            && signingPublicKey.count <= Self.maxKeyBytes && keyAgreementPublicKey.count <= Self.maxKeyBytes
    }
}

/// The "keep as friends" question a force-quit may interrupt, sealed at rest as
/// `PendingFriendOffer.sealed` beside the photos nobody has chosen yet (owner, 2026-12-01, question Q5).
///
/// It is an OFFER, never a friendship: nothing here is trusted, and who may still be offered is asked of
/// the live trust vault each time the question is drawn. It exists only so a relaunch can ask; the moment
/// it is answered, refused by a block, erased or ``lifetime`` old, it goes.
///
/// Frozen at rest: `schemaVersion` and `people` are field names of the sealed record.
///
/// Concurrency: a `Sendable` value type.
public nonisolated struct SessionFriendOffer: Codable, Equatable, Sendable {
    /// The format this build writes and the only one it reads.
    public static let schemaVersion = 1
    /// How long an unanswered offer is kept after its hangout ended: 7 days.
    public static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    /// How far ahead of this phone's clock an entry may be stamped before it is taken as a wrong clock
    /// and dropped, so a clock set back cannot stretch ``lifetime`` without bound.
    static let clockTolerance: TimeInterval = 24 * 60 * 60
    /// The most people one record holds: a full unanswered review plus a full live roster (32 each).
    public static let maxPeople = 64
    /// An offer with nobody in it, which is what no file means.
    public static let empty = SessionFriendOffer(people: [])

    /// The format version of this value (see the static ``schemaVersion``).
    public let schemaVersion: Int
    /// The people, at most ``maxPeople``.
    public let people: [SessionFriendOfferPerson]

    /// Creates an offer in the current format, dropping out-of-bounds entries and any past the cap.
    public init(people: [SessionFriendOfferPerson]) {
        self.schemaVersion = Self.schemaVersion
        self.people = Array(people.filter(\.isWithinBounds).prefix(Self.maxPeople))
    }

    /// Whether an offer for a hangout that ended at `endedAt` may still be asked at `now`.
    public static func isCurrent(endedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(endedAt)
        return age < lifetime && age >= -clockTolerance
    }

    /// This offer without the people whose time has passed.
    public func current(at now: Date) -> SessionFriendOffer {
        SessionFriendOffer(people: people.filter { Self.isCurrent(endedAt: $0.hangoutEndedAt, now: now) })
    }
}

// MARK: - Store

/// The friend offer's half of the pending corpus: one sealed file in the same directory, under the same
/// device-bound key, with its own AEAD purpose.
///
/// It reuses the photos' machinery rather than adding a key: the directory is already excluded from
/// backup, the key row is `AfterFirstUnlockThisDeviceOnly` and never synced, and the duress silent wipe
/// already sweeps it, so every protection the photos have covers this file without a second thing to
/// remember. It differs from the photo index in one way: a record that cannot be used is REMOVED, not
/// kept for a later build. A photo is the person's; an unanswered question is not worth leaving keys on
/// disk past the time that says when they go, which an unreadable record cannot tell.
extension PendingSessionPhotoStore {
    /// The sealed offer's file name. Frozen token.
    public static let friendOfferFileName = "PendingFriendOffer.sealed"
    /// The most bytes a record is read at: far above what ``SessionFriendOffer/maxPeople`` bounded
    /// entries encode to.
    static let maxFriendOfferBytes = 256 * 1024

    private static let friendOfferPurpose = FernletCryptoPurpose.AEAD.privatePendingSessionFriendOfferV1

    private var friendOfferURL: URL { directory.appendingPathComponent(Self.friendOfferFileName) }

    /// What ``loadFriendOffer(now:)`` found.
    public enum FriendOfferLoad: Equatable, Sendable {
        /// The offer, with everyone whose time has passed already dropped (and erased from the file). No
        /// file is ``SessionFriendOffer/empty``.
        case loaded(SessionFriendOffer)
        /// The file exists and cannot be read or opened right now (a locked phone). Never written over.
        case deferred(Deferral)
        /// The record was corrupt, under a key that is gone, or not this build's format; it was removed
        /// (`removed` false: the removal failed, audited).
        case unusable(removed: Bool)
    }

    /// Reads the offer, erasing whatever has expired.
    ///
    /// - Parameter now: This phone's clock, which the lifetime is measured against.
    public func loadFriendOffer(now: Date) -> FriendOfferLoad {
        guard FileManager.default.fileExists(atPath: friendOfferURL.path) else { return .loaded(.empty) }
        let stored: Data
        do {
            stored = try Data(contentsOf: friendOfferURL)
        } catch {
            FernletAuditLog.log("privateMedia.friendOfferDeferred", context: ["reason": "fileUnreadable"])
            return .deferred(.fileUnreadable)
        }
        guard keyProvider.mediaKey() != nil else {
            FernletAuditLog.log("privateMedia.friendOfferDeferred", context: ["reason": "noKey"])
            return .deferred(.noKey)
        }
        guard let offer = openedFriendOffer(stored) else {
            let removed = removeFriendOffer()
            FernletAuditLog.log("privateMedia.friendOfferUnusable", context: ["removed": "\(removed)"])
            return .unusable(removed: removed)
        }
        let current = offer.current(at: now)
        if current != offer, !saveFriendOffer(current) {
            FernletAuditLog.log("privateMedia.friendOfferExpiryNotWritten")
        }
        return .loaded(current)
    }

    /// Opens and decodes a record, or nil when it is too large, does not open, or is not this format.
    private func openedFriendOffer(_ stored: Data) -> SessionFriendOffer? {
        guard stored.count <= Self.maxFriendOfferBytes,
              let opened = keyProvider.gcmOpen(stored, purpose: Self.friendOfferPurpose) else { return nil }
        do {
            let offer = try JSONDecoder().decode(SessionFriendOffer.self, from: opened)
            guard offer.schemaVersion == SessionFriendOffer.schemaVersion else { return nil }
            return SessionFriendOffer(people: offer.people)
        } catch {
            return nil   // the caller removes it and writes the audit line
        }
    }

    /// Seals and atomically writes the offer, or removes the file when nobody is left in it. Nothing is
    /// written without a key or into a directory that could reach a backup.
    ///
    /// - Returns: Whether the file now says exactly `offer`.
    public func saveFriendOffer(_ offer: SessionFriendOffer) -> Bool {
        guard !offer.people.isEmpty else { return removeFriendOffer() }
        guard keyProvider.mediaKey() != nil, prepareDirectory() else {
            FernletAuditLog.log("privateMedia.friendOfferWriteFailed", context: ["error": "unprepared"])
            return false
        }
        do {
            let encoded = try JSONEncoder().encode(offer)
            guard keyProvider.sealAndWrite(encoded, to: friendOfferURL, purpose: Self.friendOfferPurpose) else {
                FernletAuditLog.log("privateMedia.friendOfferWriteFailed", context: ["error": "sealOrWrite"])
                return false
            }
            return true
        } catch {
            FernletAuditLog.log("privateMedia.friendOfferWriteFailed", context: ["error": "encode"])
            return false
        }
    }

    /// Removes the offer. Keyless: it deletes the file, it never opens it.
    ///
    /// - Returns: Whether no offer is on disk (true when there was none).
    public func removeFriendOffer() -> Bool {
        guard FileManager.default.fileExists(atPath: friendOfferURL.path) else { return true }
        do {
            try FileManager.default.removeItem(at: friendOfferURL)
            return true
        } catch {
            FernletAuditLog.log("privateMedia.friendOfferRemoveFailed", context: ["error": "\(error)"])
            return false
        }
    }
}
