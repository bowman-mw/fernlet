import CryptoKit
import FernletCoachPairing
import FernletCrypto
import FernletFoundation
import Foundation
import Security

/// One file from a coach, as ``CoachFileVault``'s list has it. Whose it is stands here as the coach's id, never as a name.
nonisolated struct CoachKeptFile: Codable, Hashable, Sendable {
    /// What it is. Stored, and part of the seal of every piece: FROZEN.
    enum Kind: UInt8, Codable, Sendable {
        /// The coach's own video of an exercise.
        case video = 0x56
        /// A clip of this person, in a copy.
        case clip = 0x43
        /// A copy's own document. Its ``CoachKeptFile/id`` is the copy's.
        case copy = 0x44

        /// Nil for a check-in, which goes the other way.
        init?(_ kind: HandOverFile.Kind) {
            switch kind {
            case .coachVideo: self = .video
            case .clip: self = .clip
            case .checkIn: return nil
            }
        }
    }

    /// The coach's own id.
    let coachID: UUID
    /// The id of the video, the clip or the copy.
    let id: UUID
    let kind: Kind
    /// The name of the sealed file, a random id. Two entries with the same content share one.
    let blob: UUID
    let bytes: Int
    /// The SHA-256 of what is inside.
    let hash: Data
    /// When it began to come, and once all of it is here, when that was.
    var date: Date
    /// All of it is here and it is what the coach offered.
    var isSaved = false

    /// Whether this is an entry for exactly that file.
    func isOf(_ file: HandOverFile, from coach: UUID) -> Bool {
        coachID == coach && id == file.id && kind == Kind(file.kind) && bytes == file.bytes && hash == file.hash
    }
}

/// Why ``CoachFileVault`` did nothing.
nonisolated enum CoachFileProblem: Error, Equatable, Sendable {
    /// The keychain or the disk can't be read or written now, for one because the phone is locked. Nothing is wrong with what is there.
    case unavailable
    /// The bytes aren't what was sealed there.
    case damaged
    /// No such file: it never was, or it was deleted meanwhile.
    case gone
    /// The phone has no room, or there are as many files as Fernlet keeps.
    case noRoom
    /// A piece that isn't the next one, or isn't as long as it has to be.
    case outOfPlace
}

/// Where the vault's key comes from: the keychain, or a test's memory.
nonisolated struct CoachFileKey: Sendable {
    /// The keychain service. FROZEN.
    static let service = "com.fernlet.coach-files"
    private static let account = "key"

    /// The key, made if there is none yet. Throws when the keychain can't be read: a new key then would lose everything.
    let read: @Sendable () throws -> SymmetricKey
    let remove: @Sendable () throws -> Void

    /// The key of this phone. It never syncs and never moves to another phone.
    static func keychain(service: String = CoachFileKey.service) -> CoachFileKey {
        CoachFileKey(read: { try load(service) }, remove: {
            let status = KeychainItem.deleteAllReportingStatus(service: service)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw CoachFileProblem.unavailable }
        })
    }

    /// A key for this process only.
    static func inMemory() -> CoachFileKey {
        let key = SymmetricKey(size: .bits256)
        return CoachFileKey(read: { key }, remove: {})
    }

    private static func load(_ service: String) throws -> SymmetricKey {
        switch KeychainItem.loadDistinguishingAbsence(account: account, service: service) {
        case .found(let data):
            guard data.count == 32 else { throw CoachFileProblem.damaged }
            return SymmetricKey(data: data)
        case .unreadable: throw CoachFileProblem.unavailable
        case .absent:
            let key = SymmetricKey(size: .bits256)
            let status = KeychainItem.store(key.rawBytes, account: account, service: service,
                                            accessibility: kSecAttrAccessibleWhenUnlockedThisDeviceOnly)
            guard status == errSecSuccess else { throw CoachFileProblem.unavailable }
            return key
        }
    }
}
