import CryptoKit
@testable import FernletCoachPairing
import FernletFoundation
import Foundation
import Security
import Testing
@testable import Fernlet

/// Keys in memory, with failures to order.
@MainActor
final class CoachKeysInMemory: CoachKeys {
    var kept: [UUID: Curve25519.Signing.PrivateKey] = [:]
    var isUnreadable = false, failsToSave = false, failsToDelete = false

    func read(_ id: UUID) -> CoachKeyReading { isUnreadable ? .unreadable : kept[id].map { .found($0) } ?? .absent }
    func save(_ key: Curve25519.Signing.PrivateKey, for id: UUID) throws {
        if failsToSave { throw CoachBookProblem.keychain }
        kept[id] = key
    }
    func delete(_ id: UUID) throws {
        if failsToDelete { throw CoachBookProblem.keychain }
        kept[id] = nil
    }
    func deleteAll() throws {
        if failsToDelete { throw CoachBookProblem.keychain }
        kept = [:]
    }
}

/// A coach book over files of its own.
@MainActor
final class CoachBookBench {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("coach-book-\(UUID().uuidString)", isDirectory: true)
    let keys = CoachKeysInMemory()
    let inbox: CoachLinkInbox
    private(set) var book: CoachBook
    var phone: String? = "this phone"
    /// The person keeps local data out of the phone's backup.
    var isKeptFromBackup = false

    init() {
        inbox = CoachLinkInbox(fileURL: folder.appendingPathComponent("CoachLinkInbox.json"))
        book = CoachBook(fileURL: folder.appendingPathComponent("Coaches.json"), keys: keys, inbox: inbox, phoneMark: { nil }, isKeptFromBackup: { false })
        relaunch()
    }

    var fileURL: URL { folder.appendingPathComponent("Coaches.json") }

    /// A new book over the same file, as after a relaunch.
    func relaunch() {
        book = CoachBook(fileURL: fileURL, keys: keys, inbox: inbox, phoneMark: { [unowned self] in phone },
                         isKeptFromBackup: { [unowned self] in isKeptFromBackup })
    }

    /// Makes writing `name` fail, or work again: an immutable file can be read and not replaced.
    func block(_ name: String, _ isBlocked: Bool = true) throws {
        try FileManager.default.setAttributes([.immutable: isBlocked], ofItemAtPath: folder.appendingPathComponent(name).path)
    }

    static func coach(_ name: String, key: Curve25519.Signing.PrivateKey = .init()) throws -> PairedCoach {
        PairedCoach(key: PublicHalf(of: key), name: try #require(ShownName(name)))
    }

    @discardableResult func pair(_ name: String) throws -> CoachRecord { try book.pair(Self.coach(name), key: .init()) }
}

/// The coaches this phone is paired with: who is who, and that a failed step changes nothing.
@MainActor
@Suite(.serialized) struct CoachBookTests {
    private typealias Bench = CoachBookBench

    @Test("The file follows the person's choice about the phone's backup, through every write")
    func backup() throws {
        let bench = Bench()
        func isExcluded() throws -> Bool? {
            var url = bench.fileURL
            url.removeAllCachedResourceValues()
            return try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }
        bench.book.applyBackupExclusion(excluded: true)
        #expect(!FileManager.default.fileExists(atPath: bench.fileURL.path))
        try bench.pair("Sam")
        #expect(try isExcluded() != true)
        bench.book.applyBackupExclusion(excluded: true)
        #expect(try isExcluded() == true)
        bench.isKeptFromBackup = true
        try bench.pair("Riley")
        #expect(try isExcluded() == true)
        bench.book.applyBackupExclusion(excluded: false)
        #expect(try isExcluded() != true)
    }

    // MARK: Pairing

    @Test("Two coaches with one name are two records, each with its own key, and survive a relaunch")
    func twoCoaches() throws {
        let bench = Bench(), one = try bench.pair("Sam"), two = try bench.pair("Sam")
        #expect(one.id != two.id && one.coachKey != two.coachKey)
        #expect(Set(bench.keys.kept.keys) == [one.id, two.id])
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: one.id)
        try bench.book.keep(HandOverSamples.standing(coach: 2), for: two.id)
        bench.relaunch()
        #expect(try bench.book.records().map(\.id) == [one.id, two.id])
        let known = try bench.book.known(one.id)
        #expect(try known == KnownCoach(key: one.coachKey, standing: HandOverSamples.standing(coach: 1), otherCoaches: [HandOverSamples.id(2)]))
        #expect(try bench.book.known(two.id).otherCoaches == [HandOverSamples.id(1)])
        #expect(bench.book.name(ofCoach: HandOverSamples.id(2)) == "Sam" && bench.book.name(ofCoach: UUID()) == nil)
        #expect(throws: CoachBookProblem.unknownCoach) { try bench.book.known(UUID()) }
    }

    @Test("Pairing with the same coach key again takes the record over and keeps the standing")
    func sameKey() throws {
        let bench = Bench(), coachKey = Curve25519.Signing.PrivateKey(), second = Curve25519.Signing.PrivateKey()
        let first = try bench.book.pair(Bench.coach("Sam", key: coachKey), key: .init(), now: Date(timeIntervalSince1970: 1))
        try bench.pair("Riley")
        try bench.book.keep(HandOverSamples.standing(edition: 3), for: first.id)
        let again = try bench.book.pair(Bench.coach("Samira", key: coachKey), key: second, now: Date(timeIntervalSince1970: 2))
        #expect(again.id == first.id && again.pairedAt == Date(timeIntervalSince1970: 2))
        #expect(try again.standing?.value == HandOverSamples.standing(edition: 3))
        #expect(try bench.book.records().map(\.name) == ["Samira", "Riley"])
        #expect(bench.keys.kept[first.id]?.rawRepresentation == second.rawRepresentation && bench.keys.kept.count == 2)
    }

    @Test("A pairing that can't be saved leaves no key, and an earlier one as it was")
    func failedPairing() throws {
        let bench = Bench(), coachKey = Curve25519.Signing.PrivateKey(), first = Curve25519.Signing.PrivateKey()
        bench.keys.failsToSave = true
        #expect(throws: CoachBookProblem.keychain) { try bench.pair("Sam") }
        #expect(try bench.book.records().isEmpty)
        bench.keys.failsToSave = false
        let record = try bench.book.pair(Bench.coach("Sam", key: coachKey), key: first)
        try bench.block("Coaches.json")
        #expect(throws: CoachBookProblem.notWritten) { try bench.pair("Riley") }
        #expect(throws: CoachBookProblem.notWritten) { try bench.book.pair(Bench.coach("Sam", key: coachKey), key: .init()) }
        #expect(bench.keys.kept.mapValues(\.rawRepresentation) == [record.id: first.rawRepresentation])
        #expect(try bench.book.records() == [record])
        try bench.block("Coaches.json", false)
        bench.keys.isUnreadable = true
        #expect(throws: CoachBookProblem.keychain) { try bench.book.pair(Bench.coach("Sam", key: coachKey), key: .init()) }
    }

    @Test("Twenty coaches and no more, but one of them can be paired again")
    func bounded() throws {
        let bench = Bench(), coachKey = Curve25519.Signing.PrivateKey()
        try bench.book.pair(Bench.coach("Sam", key: coachKey), key: .init())
        for number in 2...CoachBook.maxCoaches { try bench.pair("Coach \(number)") }
        #expect(throws: CoachBookProblem.full) { try bench.pair("One more") }
        #expect(bench.keys.kept.count == CoachBook.maxCoaches)
        try bench.book.pair(Bench.coach("Sam", key: coachKey), key: .init())
        #expect(try bench.book.records().count == CoachBook.maxCoaches)
    }

    @Test("A file that can't be read is left alone, and nothing pairs")
    func unreadable() throws {
        let bench = Bench(), record = try bench.pair("Sam")
        try bench.book.keep(HandOverSamples.standing(key: 7, removed: [1]), for: record.id)
        // One removed device cut short: read as none, it would let that device in again.
        let whole = try String(contentsOf: bench.fileURL, encoding: .utf8)
        let broken = whole.replacingOccurrences(of: WireSamples.bytes(1).base64EncodedString().replacingOccurrences(of: "/", with: "\\/"), with: "AQE=")
        try #require(broken != whole)
        for text in [broken, "not json"] {
            try Data(text.utf8).write(to: bench.fileURL)
            #expect(throws: CoachBookProblem.unreadable) { try bench.pair("Riley") }
            #expect(throws: CoachBookProblem.unreadable) { try bench.book.known(record.id) }
            #expect(throws: CoachBookProblem.unreadable) { try bench.book.remove(record.id) }
            #expect(try String(contentsOf: bench.fileURL, encoding: .utf8) == text)
        }
        #expect(bench.keys.kept.count == 1)
    }

    // MARK: The standing

    @Test("A standing is saved as it came; an older one, another coach's id and a changed id are not")
    func standings() throws {
        let bench = Bench(), sam = try bench.pair("Sam"), riley = try bench.pair("Riley")
        try bench.book.keep(HandOverSamples.standing(coach: 1, edition: 2, key: 9, removed: [4, 5]), for: sam.id)
        bench.relaunch()
        #expect(try bench.book.known(sam.id).standing == HandOverSamples.standing(coach: 1, edition: 2, key: 9, removed: [4, 5]))
        #expect(throws: CoachBookProblem.olderStanding) { try bench.book.keep(HandOverSamples.standing(coach: 1, edition: 1), for: sam.id) }
        #expect(throws: CoachBookProblem.notThisCoach) { try bench.book.keep(HandOverSamples.standing(coach: 3, edition: 9), for: sam.id) }
        #expect(throws: CoachBookProblem.notThisCoach) { try bench.book.keep(HandOverSamples.standing(coach: 1, edition: 9), for: riley.id) }
        try bench.block("Coaches.json")
        #expect(throws: CoachBookProblem.notWritten) { try bench.book.keep(HandOverSamples.standing(coach: 1, edition: 3), for: sam.id) }
        #expect(try bench.book.known(sam.id).standing?.edition == 2)
        #expect(try bench.book.known(riley.id).standing == nil)
        try bench.block("Coaches.json", false)
    }

    // MARK: Receiving

    @Test("Switched off before the coach's id is known, it stays off once it is")
    func switchCarriedOver() throws {
        let bench = Bench(), sam = try bench.pair("Sam"), riley = try bench.pair("Riley"), choices = CoachLinkReceivingChoices(inbox: bench.inbox)
        #expect(try bench.book.isReceiving(from: sam.id))
        try bench.book.setReceiving(false, from: sam.id)
        #expect(try !bench.book.isReceiving(from: sam.id) && bench.book.isReceiving(from: riley.id))
        try bench.block("Coaches.json")
        #expect(throws: CoachBookProblem.notWritten) { try bench.book.keep(HandOverSamples.standing(coach: 1), for: sam.id) }
        #expect(try choices.isReceiving(from: HandOverSamples.id(1)), "a failed write left the switch behind")
        try bench.block("Coaches.json", false)
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: sam.id)
        try bench.book.keep(HandOverSamples.standing(coach: 2), for: riley.id)
        #expect(try !choices.isReceiving(from: HandOverSamples.id(1)) && choices.isReceiving(from: HandOverSamples.id(2)))
        // From now on the shared choice is the only one, and a later standing doesn't switch it back.
        try bench.book.setReceiving(true, from: sam.id)
        try bench.book.keep(HandOverSamples.standing(coach: 1, edition: 2), for: sam.id)
        #expect(try bench.book.isReceiving(from: sam.id) && choices.isReceiving(from: HandOverSamples.id(1)))
    }

    // MARK: Removing

    @Test("Removing a coach takes the key, the record and the switch, and nobody else's")
    func remove() throws {
        let bench = Bench(), sam = try bench.pair("Sam"), riley = try bench.pair("Riley"), choices = CoachLinkReceivingChoices(inbox: bench.inbox)
        for (record, number) in [(sam, UInt8(1)), (riley, 2)] {
            try bench.book.keep(HandOverSamples.standing(coach: number), for: record.id)
            try bench.book.setReceiving(false, from: record.id)
        }
        try bench.book.remove(sam.id)
        #expect(try bench.book.records().map(\.id) == [riley.id])
        #expect(Set(bench.keys.kept.keys) == [riley.id])
        #expect(try choices.isReceiving(from: HandOverSamples.id(1)) && !choices.isReceiving(from: HandOverSamples.id(2)))
        #expect(try bench.book.known(riley.id).otherCoaches.isEmpty)
    }

    @Test("A coach who can't be removed whole stays whole, and can be removed later")
    func failedRemoval() throws {
        let bench = Bench(), sam = try bench.pair("Sam")
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: sam.id)
        try bench.book.setReceiving(false, from: sam.id)
        let before = try bench.book.records(), key = bench.keys.kept[sam.id]?.rawRepresentation
        func isWhole() throws -> Bool {
            try bench.book.records() == before && bench.keys.kept[sam.id]?.rawRepresentation == key && !bench.book.isReceiving(from: sam.id)
        }
        bench.keys.failsToDelete = true
        #expect(throws: CoachBookProblem.keychain) { try bench.book.remove(sam.id) }
        #expect(try isWhole())
        bench.keys.failsToDelete = false
        for name in ["Coaches.json", "CoachLinkInbox.json"] {
            try bench.block(name)
            #expect(throws: (any Error).self) { try bench.book.remove(sam.id) }
            #expect(try isWhole(), "\(name) could not be written")
            try bench.block(name, false)
        }
        try bench.book.remove(sam.id)
        #expect(try bench.book.records().isEmpty && bench.keys.kept.isEmpty)
    }

    // MARK: A new phone

    @Test("On a new phone the key decides whether to pair again, until the coach is met here")
    func newPhone() throws {
        let bench = Bench(), sam = try bench.pair("Sam")
        #expect(try bench.book.phoneState(for: sam.id) == .ready)
        bench.phone = "another phone"
        #expect(try bench.book.phoneState(for: sam.id) == .isOnNewPhone)
        bench.keys.isUnreadable = true
        #expect(try bench.book.phoneState(for: sam.id) == .cannotTell)
        bench.keys.isUnreadable = false
        try bench.book.noteMeeting(with: sam.id)
        #expect(try bench.book.phoneState(for: sam.id) == .ready)
        bench.phone = "a third phone"
        try bench.book.keep(HandOverSamples.standing(), for: sam.id)
        #expect(try bench.book.phoneState(for: sam.id) == .ready)
        bench.phone = nil
        #expect(try bench.book.phoneState(for: sam.id) == .cannotTell)
        bench.keys.kept = [:]
        #expect(try bench.book.phoneState(for: sam.id) == .needsPairingAgain)
    }

    @Test("What stands for this phone is a digest, and always the same")
    func phoneMark() throws {
        let mark = try #require(CoachBook.currentPhoneMark())
        #expect(mark == CoachBook.currentPhoneMark() && mark.count == 32)
    }

    // MARK: The pages

    @Test("The pages see the coaches only while the feature is on")
    func shown() throws {
        let bench = Bench()
        try bench.pair("Sam")
        bench.relaunch()
        CoachMeetingFeature.$testOverride.withValue(false) {
            bench.book.refresh()
            #expect(bench.book.coaches.isEmpty)
        }
        CoachMeetingFeature.$testOverride.withValue(true) {
            #expect(bench.book.coaches.isEmpty, "read while the feature was off")
            bench.book.refresh()
            #expect(bench.book.coaches.map(\.name) == ["Sam"])
        }
    }

    @Test("Counts are by the coach's id: a plan once, a recipe while it is in the book")
    func counts() throws {
        let bench = Bench(), sam = try bench.pair("Sam"), plan = UUID(), kept = UUID(), gone = UUID()
        #expect(try bench.book.counts(for: sam.id, recipeIDs: []) == CoachReceivedCounts())
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: sam.id)
        func receipt(_ kind: CoachLinkReceiptKind, _ content: UUID, from coach: UInt8 = 1, isVouchedFor: Bool? = true) -> CoachLinkReceipt {
            CoachLinkReceipt(digest: UUID().uuidString, kind: kind, contentID: content, title: "", coachID: HandOverSamples.id(coach), isFromPairedCoach: isVouchedFor, coachName: "Sam", savedAt: Date())
        }
        try bench.inbox.update {
            $0.receipts = [receipt(.plan, plan), receipt(.plan, plan), receipt(.plan, UUID()), receipt(.plan, UUID(), from: 2),
                           receipt(.recipe, kept), receipt(.recipe, gone)]
        }
        #expect(try bench.book.counts(for: sam.id, recipeIDs: [kept, UUID()]) == CoachReceivedCounts(plans: 2, recipes: 1))
        // Links that only say they are from this coach.
        let claimed = UUID()
        try bench.inbox.update { $0.receipts += [receipt(.plan, UUID(), isVouchedFor: nil), receipt(.recipe, claimed, isVouchedFor: nil)] }
        #expect(try bench.book.counts(for: sam.id, recipeIDs: [kept, claimed]) == CoachReceivedCounts(plans: 2, recipes: 1))
    }

    // MARK: Delete everything

    @Test("Deleting everything takes the file and the keys, and tries both")
    func wipe() async throws {
        let bench = Bench(), store = makeTestStore()
        (store.coachBook, store.coachLinkInbox) = (bench.book, bench.inbox)
        try bench.pair("Sam")
        _ = await store.deleteAllData(includingHealthKitSamples: false)
        #expect(!FileManager.default.fileExists(atPath: bench.fileURL.path) && bench.keys.kept.isEmpty)
        // One that fails is said, and the other goes all the same.
        try bench.pair("Sam")
        bench.keys.failsToDelete = true
        #expect(throws: CoachBookProblem.keychain) { try bench.book.reset() }
        #expect(!FileManager.default.fileExists(atPath: bench.fileURL.path))
        bench.keys.failsToDelete = false
        try bench.pair("Sam")
        try bench.block("Coaches.json")
        #expect(throws: (any Error).self) { try bench.book.reset() }
        #expect(bench.keys.kept.isEmpty)
        try bench.block("Coaches.json", false)
    }
}

/// The real keychain: a coach's key syncs, and its item says nothing about the coach.
struct CoachKeychainTests {
    private static func attributes(_ service: String) throws -> [String: Any] {
        var result: AnyObject?
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrSynchronizable as String: kSecAttrSynchronizableAny, kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true, kSecReturnData as String: true, kSecUseDataProtectionKeychain as String: true
        ]
        #expect(SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess)
        let rows = try #require(result as? [[String: Any]])
        #expect(rows.count == 1, "one item for one coach")
        return try #require(rows.first)
    }

    @MainActor
    @Test("One synced item, after first unlock, with the record's id and the key and nothing else")
    func attributes() throws {
        let service = "com.fernlet.coach-key.test.\(UUID().uuidString)", id = UUID()
        let keys = CoachKeychain(keychainService: service), first = Curve25519.Signing.PrivateKey(), second = Curve25519.Signing.PrivateKey()
        defer { KeychainItem.deleteAll(service: service) }
        func reads(_ key: Curve25519.Signing.PrivateKey?) -> Bool {
            switch keys.read(id) {
            case .found(let found): found.rawRepresentation == key?.rawRepresentation
            case .absent: key == nil
            case .unreadable: false
            }
        }
        #expect(reads(nil))
        try keys.save(first, for: id)
        #expect(reads(first))
        try keys.save(second, for: id)
        #expect(reads(second))
        let row = try Self.attributes(service)
        #expect(row[kSecAttrAccount as String] as? String == id.uuidString)
        #expect(row[kSecValueData as String] as? Data == second.rawRepresentation)
        #expect(row[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlock as String)
        #expect((row[kSecAttrSynchronizable as String] as? NSNumber)?.boolValue == true)
        for silent in [kSecAttrLabel, kSecAttrDescription, kSecAttrComment, kSecAttrGeneric] {
            let value = row[silent as String]
            #expect(value == nil || (value as? String)?.isEmpty == true || (value as? Data)?.isEmpty == true, "\(silent) is set")
        }
        try keys.delete(id)
        #expect(reads(nil))
        try keys.delete(id)
        try keys.save(first, for: id)
        try keys.save(second, for: UUID())
        try keys.deleteAll()
        #expect(reads(nil))
        #expect(CoachKeychain.service == "com.fernlet.coach-key" && CoachKeychain().keychainService == CoachKeychain.service)
    }
}
