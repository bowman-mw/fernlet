import CryptoKit
import FernletFoundation
import Foundation
import Security

/// What reading a coach's key came to.
enum CoachKeyReading {
    /// The key.
    case found(Curve25519.Signing.PrivateKey)
    /// There is none.
    case absent
    /// The keychain did not answer, so nobody knows.
    case unreadable
}

/// Where the keys are that this phone is known by, one for each coach. A failure throws ``CoachBookProblem/keychain``.
protocol CoachKeys {
    /// The key of the record `id`.
    func read(_ id: UUID) -> CoachKeyReading
    /// Keeps `key` for the record `id`, in place of an earlier one.
    func save(_ key: Curve25519.Signing.PrivateKey, for id: UUID) throws
    /// Removes the key of the record `id`. None there is fine.
    func delete(_ id: UUID) throws
    /// Removes every key.
    func deleteAll() throws
}

/// The keys in the keychain, which iCloud Keychain carries to the person's next phone.
///
/// Because they sync, an item says nothing about the coach: its account is the record's own random id and its
/// data the private key. Whose it is stands only in ``CoachBook``'s file. A key opens nothing that is stored;
/// it only proves to that one coach that this is the phone they paired.
struct CoachKeychain: CoachKeys {
    /// The keychain service. FROZEN.
    static let service = "com.fernlet.coach-key"

    /// The service used; a test brings its own.
    var keychainService = CoachKeychain.service

    func read(_ id: UUID) -> CoachKeyReading {
        switch KeychainItem.loadDistinguishingAbsence(account: id.uuidString, service: keychainService) {
        case .absent: return .absent
        case .unreadable: return .unreadable
        case .found(let data):
            do {
                return .found(try Curve25519.Signing.PrivateKey(rawRepresentation: data))
            } catch {
                // Not a key: no retry can mend it, and pairing again does.
                FernletAuditLog.log("coachBook.key.malformed")
                return .absent
            }
        }
    }

    func save(_ key: Curve25519.Signing.PrivateKey, for id: UUID) throws {
        let data = key.rawRepresentation
        // In place first: `store` deletes before it adds, and could lose the earlier key.
        var status = KeychainItem.updateReportingStatus(data, account: id.uuidString, service: keychainService)
        if status == errSecItemNotFound {
            status = KeychainItem.store(data, account: id.uuidString, service: keychainService,
                                        accessibility: kSecAttrAccessibleAfterFirstUnlock, synchronizable: true)
        }
        try check(status)
    }

    func delete(_ id: UUID) throws {
        try check(KeychainItem.deleteReportingStatus(account: id.uuidString, service: keychainService))
    }

    func deleteAll() throws {
        try check(KeychainItem.deleteAllReportingStatus(service: keychainService))
    }

    private func check(_ status: OSStatus) throws {
        guard status != errSecSuccess else { return }
        FernletAuditLog.log("coachBook.keychain.failed", context: ["status": "\(status)"])
        throw CoachBookProblem.keychain
    }
}
