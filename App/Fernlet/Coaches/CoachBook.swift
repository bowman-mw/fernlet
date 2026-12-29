import CryptoKit
import FernletCoachPairing
import FernletCrypto
import FernletFoundation
import Foundation

/// The coaches this phone is paired with.
///
/// One JSON file with complete data protection, and a key for each coach in ``CoachKeys``. The file is in no
/// iCloud record and nothing else reads it; it goes along in the phone's own backup, unless the person
/// keeps local data out of that, which is how a new phone knows a coach's name. A file that can't be read throws and is left alone. Every change either happens whole
/// or throws a ``CoachBookProblem`` with everything as it was.
///
/// The rules of a hand-over decide which standing counts. This saves what they say, in the order they say it.
@MainActor
@Observable
final class CoachBook {
    /// The app's book.
    static let shared = CoachBook()
    /// The most coaches kept.
    nonisolated static let maxCoaches = 20

    /// The coaches as last read or written.
    private var shown: [CoachRecord] = []
    /// The planned workouts that really came from a paired coach, as last read: each one's id, and the coach's own.
    private var givers: [UUID: UUID] = [:]
    /// Every workout a coach's plan put on this phone, also of a coach who isn't paired, as last read.
    private var fromPlans: Set<UUID> = []
    @ObservationIgnored private let fileManager = FileManager.default
    @ObservationIgnored private let fileURL: URL?
    @ObservationIgnored private let keys: any CoachKeys
    @ObservationIgnored let inbox: CoachLinkInbox
    @ObservationIgnored private let phoneMark: @MainActor () -> String?
    @ObservationIgnored private let isKeptFromBackup: @MainActor () -> Bool

    /// A book over `fileURL`, or over the app's own file.
    ///
    /// - Parameters:
    ///   - keys: Where the private keys are; nil for the keychain.
    ///   - inbox: Where the receiving choices and the receipts are; nil for the app's own.
    ///   - phoneMark: What stands for this phone; nil while that can't be read.
    ///   - isKeptFromBackup: Whether the person keeps Fernlet's local data out of the phone's backup.
    init(fileURL: URL? = nil, keys: (any CoachKeys)? = nil, inbox: CoachLinkInbox? = nil,
         phoneMark: @escaping @MainActor () -> String? = { CoachBook.currentPhoneMark() },
         isKeptFromBackup: @escaping @MainActor () -> Bool = { StoragePreferencesStore.currentPreferences().localBackupExcludedFromiOSBackup }) {
        self.fileURL = fileURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Fernlet", isDirectory: true)
            .appendingPathComponent("Coaches.json", isDirectory: false)
        (self.keys, self.inbox, self.phoneMark) = (keys ?? CoachKeychain(), inbox ?? .shared, phoneMark)
        self.isKeptFromBackup = isKeptFromBackup
    }

    /// A digest of this install's random id, which never leaves the phone it was made on.
    static func currentPhoneMark() -> String? {
        DeviceBindingID.current().map { CoachLinkFingerprint.digest(["coach-phone-mark", $0.base64EncodedString()]) }
    }

    // MARK: For the pages

    /// The coaches, in the order they were first paired. None while ``CoachMeetingFeature`` is off; a decoy must
    /// not ask. Observed; call ``refresh()`` when the screen appears.
    var coaches: [CoachRecord] { CoachMeetingFeature.isOn ? shown : [] }

    /// Reads the file again for ``coaches``. Reads nothing while the feature is off.
    func refresh() {
        guard CoachMeetingFeature.isOn else { return }
        do {
            _ = try records()
        } catch {
            FernletAuditLog.log("coachBook.unreadable")
        }
        do {
            let all = try inbox.contents().receipts, receipts = all.filter { $0.isFromPairedCoach == true }
            let pairs = receipts.flatMap { receipt in receipt.coachID.map { coach in receipt.rows.map { ($0.rowID, coach) } } ?? [] }
            let found = Dictionary(pairs, uniquingKeysWith: { newest, _ in newest })
            if givers != found { givers = found }
            let rows = Set(all.flatMap { $0.rows.map(\.rowID) })
            if fromPlans != rows { fromPlans = rows }
        } catch {
            FernletAuditLog.log("coachBook.receipts.unreadable")
        }
    }

    /// Whether the planned workout `row` came from the paired coach `coachID`, as of the last ``refresh()``. The id a plan carries proves
    /// nothing: a pasted plan or a stranger's link can hold any. Only workouts from today on are known.
    func isPlan(_ row: UUID, from coachID: UUID) -> Bool { CoachMeetingFeature.isOn && givers[row] == coachID }

    /// Whether the workout planned as `row` came with any coach's plan, as of the last ``refresh()``. Still true once it is done, when the plan no
    /// longer has it.
    func isFromPlan(_ row: UUID) -> Bool { CoachMeetingFeature.isOn && fromPlans.contains(row) }

    /// The name of the coach whose own id is `coachID`, or nil when no record has it or the file can't be read.
    func name(ofCoach coachID: UUID) -> String? {
        do {
            return try records().first { $0.coachID == coachID }?.name
        } catch {
            FernletAuditLog.log("coachBook.unreadable")
            return nil
        }
    }

    /// How much has come from the coach of the record `id`, by the receipts under their own id. A link that only
    /// claims that id, without anything to vouch for it, doesn't count.
    ///
    /// - Parameter recipeIDs: The recipes in the book now.
    func counts(for id: UUID, recipeIDs: Set<UUID>) throws -> CoachReceivedCounts {
        guard let coachID = try record(id).coachID else { return CoachReceivedCounts() }
        let receipts = try inbox.contents().receipts.filter { $0.coachID == coachID && $0.isFromPairedCoach == true }
        return CoachReceivedCounts(plans: Set(receipts.filter { $0.kind == .plan }.map(\.contentID)).count,
                                   recipes: Set(receipts.filter { $0.kind == .recipe }.map(\.contentID)).intersection(recipeIDs).count)
    }

    /// Whether this phone can still meet the coach of the record `id`.
    func phoneState(for id: UUID) throws -> CoachPhoneState {
        let record = try record(id)
        switch keys.read(id) {
        case .unreadable: return .cannotTell
        case .absent: return .needsPairingAgain
        case .found:
            guard let mark = phoneMark() else { return .cannotTell }
            return mark == record.phoneMark ? .ready : .isOnNewPhone
        }
    }

    /// Whether plans and recipes from the coach of the record `id` are taken.
    func isReceiving(from id: UUID) throws -> Bool {
        let record = try record(id)
        guard let coachID = record.coachID else { return record.isReceivingBeforeKnown }
        return try CoachLinkReceivingChoices(inbox: inbox).isReceiving(from: coachID)
    }

    /// Switches plans and recipes from the coach of the record `id` on or off.
    func setReceiving(_ isOn: Bool, from id: UUID) throws {
        if let coachID = try record(id).coachID {
            try CoachLinkReceivingChoices(inbox: inbox).setReceiving(isOn, from: coachID)
        } else {
            try change(id) { $0.isReceivingBeforeKnown = isOn }
        }
    }

    // MARK: Pairing

    /// Saves a coach who was just paired, with the key this phone made for them. The same coach key as a saved
    /// record takes that record over: its phone key, its date and the name to show, and nothing else.
    @discardableResult func pair(_ coach: PairedCoach, key: Curve25519.Signing.PrivateKey, now: Date = Date()) throws -> CoachRecord {
        var kept = try records()
        guard let mark = phoneMark() else { throw CoachBookProblem.keychain }
        let place = kept.firstIndex { $0.coachKey == coach.key }
        guard place != nil || kept.count < Self.maxCoaches else { throw CoachBookProblem.full }
        var record = place.map { kept[$0] } ?? CoachRecord(id: UUID(), coachKey: coach.key, name: "", pairedAt: now, phoneMark: mark)
        (record.name, record.pairedAt, record.phoneMark) = (coach.name.text, now, mark)
        if let place { kept[place] = record } else { kept.append(record) }
        let earlier = keys.read(record.id)
        if case .unreadable = earlier { throw CoachBookProblem.keychain }
        try keys.save(key, for: record.id)
        do {
            try write(kept)
        } catch {
            putBack(earlier, for: record.id)
            throw error
        }
        return record
    }

    /// Takes a coach nothing is known of yet out again, key and all, and gives back what was there. When that fails the coach stays, without an id.
    func takeOut(_ id: UUID) throws -> CoachHeldPairing {
        let record = try record(id)
        guard record.standing == nil else { throw CoachBookProblem.notThisCoach }
        guard case .found(let key) = keys.read(id) else { throw CoachBookProblem.keychain }
        try remove(id)
        return CoachHeldPairing(record: record, key: key)
    }

    /// Puts a pairing that was taken out in the place of the coach with the id in `standing`, who made a new key. The coach's id stays, and with
    /// it their plans, their recipes and whether they are taken. The old key goes last: until the file is written the old pairing still works.
    func replace(with held: CoachHeldPairing, standing: CoachStanding) throws {
        var kept = try records()
        guard let place = kept.firstIndex(where: { $0.coachID == standing.coach }) else { throw CoachBookProblem.unknownCoach }
        guard let mark = phoneMark() else { throw CoachBookProblem.keychain }
        let old = kept[place]
        var record = held.record
        (record.standing, record.phoneMark) = (CoachStoredStanding(standing), mark)
        // The coach says it again under the new key, and until then what they called this person still holds. A key that the old one vouched for
        // counts no more, so it doesn't come along.
        record.address = record.address ?? old.address
        record.checkIns = record.checkIns ?? old.checkIns
        kept[place] = record
        let choices = CoachLinkReceivingChoices(inbox: inbox)
        let mustSwitchOff = try !record.isReceivingBeforeKnown && choices.isReceiving(from: standing.coach)
        if mustSwitchOff { try choices.setReceiving(false, from: standing.coach) }
        do {
            try keys.save(held.key, for: record.id)
            try write(kept)
        } catch {
            undo { try keys.delete(record.id) }
            if mustSwitchOff { undo { try choices.setReceiving(true, from: standing.coach) } }
            throw error
        }
        // Nothing asks for this one again. Should it stay, it opens nothing.
        undo { try keys.delete(old.id) }
    }

    /// The key this phone is known by to the coach of the record `id`.
    func key(for id: UUID) -> CoachKeyReading { keys.read(id) }

    // MARK: Hand-overs

    /// What the rules of a hand-over need to know about the coach of the record `id`: always with the ids of all the others.
    func known(_ id: UUID) throws -> KnownCoach {
        let kept = try records()
        guard let record = kept.first(where: { $0.id == id }) else { throw CoachBookProblem.unknownCoach }
        return KnownCoach(key: record.coachKey, standing: record.standing?.value, otherCoaches: Self.coachIDs(in: kept, except: id),
                          address: record.address)
    }

    /// Saves what the coach of the record `id` calls this person, in place of what was there.
    func keepAddress(_ address: UUID, for id: UUID) throws {
        guard try record(id).address != address else { return }
        try change(id) { $0.address = address }
    }

    /// The receiving key that a notice brought for the coach of the record `id`, or nil when there was none. For `NewKeyNotice.answer(for:accepted:)` and
    /// `AcceptedKey.current(for:_:)`, which always want it said.
    func acceptedKey(for id: UUID) throws -> AcceptedKey? { try record(id).acceptedKey?.value }

    /// Saves a receiving key that the person typed the number of, beside the standing.
    func keep(_ key: AcceptedKey, for id: UUID) throws {
        let record = try record(id)
        guard key.coachKey == record.coachKey, key.coach == record.coachID else { throw CoachBookProblem.notThisCoach }
        if let earlier = record.acceptedKey?.value, earlier.coachKey == key.coachKey, earlier.edition > key.edition { throw CoachBookProblem.olderStanding }
        try change(id) { $0.acceptedKey = CoachStoredKey(key) }
    }

    /// Saves what the coach's device says about them. The first one says who they are, and takes a switched-off
    /// ``CoachRecord/isReceivingBeforeKnown`` over to the receiving choices.
    func keep(_ standing: CoachStanding, for id: UUID) throws {
        let kept = try records()
        let record = try Self.record(id, in: kept)
        guard !Self.coachIDs(in: kept, except: id).contains(standing.coach) else { throw CoachBookProblem.notThisCoach }
        if let earlier = record.standing?.value {
            guard earlier.coach == standing.coach else { throw CoachBookProblem.notThisCoach }
            guard earlier.edition <= standing.edition else { throw CoachBookProblem.olderStanding }
        }
        let choices = CoachLinkReceivingChoices(inbox: inbox)
        let mustSwitchOff = try record.standing == nil && !record.isReceivingBeforeKnown && choices.isReceiving(from: standing.coach)
        // The switch first: the other way round, a failure between the two would let things in.
        if mustSwitchOff { try choices.setReceiving(false, from: standing.coach) }
        let mark = phoneMark()
        do {
            try change(id) {
                $0.standing = CoachStoredStanding(standing)
                $0.phoneMark = mark ?? $0.phoneMark
            }
        } catch {
            if mustSwitchOff { undo { try choices.setReceiving(true, from: standing.coach) } }
            throw error
        }
    }

    /// The coach's device was met on this phone, so it is no longer a new one. To be called for every
    /// hand-over that connects: one with nothing new about the coach never comes to ``keep(_:for:)``.
    func noteMeeting(with id: UUID) throws {
        guard let mark = phoneMark() else { throw CoachBookProblem.keychain }
        guard try record(id).phoneMark != mark else { return }
        try change(id) { $0.phoneMark = mark }
    }

    // MARK: Removing

    /// Removes a coach: their key, their record and their place among the switched-off ones. Plans and recipes stay.
    func remove(_ id: UUID) throws {
        let kept = try records()
        let record = try Self.record(id, in: kept)
        let key = keys.read(id)
        if case .unreadable = key { throw CoachBookProblem.keychain }
        try keys.delete(id)
        do {
            try write(kept.filter { $0.id != id })
        } catch {
            putBack(key, for: id)
            throw error
        }
        guard let coachID = record.coachID else { return }
        do {
            let choices = CoachLinkReceivingChoices(inbox: inbox)
            if try !choices.isReceiving(from: coachID) { try choices.setReceiving(true, from: coachID) }
        } catch {
            undo { try write(kept) }
            putBack(key, for: id)
            throw error
        }
    }

    /// Removes the file and every key, for the delete-everything funnel. Both are tried; it throws when either is left.
    func reset() throws {
        (shown, givers, fromPlans) = ([], [:], [])
        var problem: (any Error)?
        do {
            guard let fileURL else { throw CoachBookProblem.notWritten }
            if fileManager.fileExists(atPath: fileURL.path) { try fileManager.removeItem(at: fileURL) }
        } catch {
            problem = error
        }
        try keys.deleteAll()
        if let problem { throw problem }
    }

    // MARK: The file

    /// Every coach, in the order they were first paired.
    func records() throws -> [CoachRecord] {
        guard let fileURL else { throw CoachBookProblem.unreadable }
        var found: [CoachRecord] = []
        if fileManager.fileExists(atPath: fileURL.path) {
            do {
                found = try JSONDecoder().decode([CoachRecord].self, from: Data(contentsOf: fileURL))
            } catch {
                throw CoachBookProblem.unreadable
            }
            guard found.count <= Self.maxCoaches else { throw CoachBookProblem.unreadable }
        }
        if shown != found { shown = found }
        return found
    }

    func record(_ id: UUID) throws -> CoachRecord { try Self.record(id, in: records()) }

    private static func record(_ id: UUID, in kept: [CoachRecord]) throws -> CoachRecord {
        guard let record = kept.first(where: { $0.id == id }) else { throw CoachBookProblem.unknownCoach }
        return record
    }

    private static func coachIDs(in kept: [CoachRecord], except id: UUID) -> Set<UUID> {
        Set(kept.filter { $0.id != id }.compactMap(\.coachID))
    }

    func change(_ id: UUID, _ body: (inout CoachRecord) -> Void) throws {
        var kept = try records()
        guard let place = kept.firstIndex(where: { $0.id == id }) else { throw CoachBookProblem.unknownCoach }
        body(&kept[place])
        try write(kept)
    }

    private func write(_ kept: [CoachRecord]) throws {
        do {
            guard let fileURL else { throw CoachBookProblem.notWritten }
            try fileManager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            try encoder.encode(kept).write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            FernletAuditLog.log("coachBook.writeFailed")
            throw CoachBookProblem.notWritten
        }
        shown = kept
        // Every write makes a new file, and the mark stays behind on the old one.
        if isKeptFromBackup() { applyBackupExclusion(excluded: true) }
    }

    /// Keeps the file out of the phone's backup, or lets it in again.
    func applyBackupExclusion(excluded: Bool) {
        guard let fileURL, fileManager.fileExists(atPath: fileURL.path) else { return }
        BackupExclusion.apply(fileURL: fileURL, excluded: excluded)
    }

    /// Makes the keychain what it was before a step that failed.
    private func putBack(_ earlier: CoachKeyReading, for id: UUID) {
        undo {
            if case .found(let key) = earlier { try keys.save(key, for: id) } else { try keys.delete(id) }
        }
    }

    private func undo(_ step: () throws -> Void) {
        do {
            try step()
        } catch {
            FernletAuditLog.log("coachBook.undo.failed")
        }
    }
}
