// HouseholdReplica+OwnThings.swift
// FernletHousehold
//
// What step 2d asks of the core about a person's own shared things (plan section 18, "What the core must
// still do", 2d):
//   - a put that keeps the photo the row has, so that changing the words of a recipe never loses it;
//   - the last live form of a row that was removed, so that sharing the thing again, from either of the
//     person's devices, brings back its photo and what its body carried;
//   - removing against editing, made on two devices without knowing of each other: the removal stands. One
//     not yet sent beats what the own shelf shows; an edit not yet sent, made before its device saw the
//     removal, gives way to it. Sharing again after seeing the removal is a newer row and wins as before.

import FernletCrypto
import Foundation

/// When the person took a recipe out of the household: the body of its removal. The row's stamp can't say it, since a stamp is
/// always above everything its device has seen. Which of two decisions was the later hangs on it.
///
/// KEY (frozen; it is inside signed rows): `at`, whole seconds since 1970.
nonisolated struct HouseholdRemovalNote: Codable {
    /// When.
    let at: Int64

    /// The note of a removal decided at `date`.
    static func body(_ date: Date) -> Data {
        Data(#"{"at":\#(Int64(max(0, date.timeIntervalSince1970.rounded(.down))))}"#.utf8)
    }

    /// When the thing `removal` is of was taken out; the row's own date where it does not say.
    static func date(of removal: HouseholdLastingRow) -> Date {
        let said = try? JSONDecoder().decode(HouseholdRemovalNote.self, from: removal.body)
        return said.map { Date(timeIntervalSince1970: Double($0.at)) } ?? HouseholdRecipeStep.floor(removal.header.stamp.date)
    }
}

/// What a put does with the row's photo.
public nonisolated enum HouseholdPhotoEdit: Equatable, Sendable {
    /// The photo stays what it was: that of the live row, or of the last live one when the row was removed.
    case keep
    /// This photo, from now on.
    case set(Data)
    /// No photo.
    case none
}

extension HouseholdReplica {
    /// How an own row that arrived from the own shelf stands against the one held, where one of the two is a
    /// removal and the other an edit made without knowing of it.
    enum RemovalAgainstEdit {
        /// The shelf brings a removal this device had not seen, over an edit of this device's that was never
        /// sent: the edit gives way.
        case removalArrived
        /// The shelf brings an edit this device had not seen, over a removal of this device's that was never
        /// sent: the removal stays, and is said again above it (``draftDecisionsAgain(now:)``).
        case removalWaits
        /// The shelf brings the thing shared again after this device's removal, which was never sent: that was the later of the
        /// two decisions, and the removal gives way.
        case sharedAgain
        /// The same the other way round: this device shared it again after the removal the shelf brings, and that was never sent.
        /// It stays, and is said again above the removal (``draftDecisionsAgain(now:)``).
        case sharedAgainHere
        /// Neither: the ordinary rule.
        case neither
    }

    /// The kinds whose last live row is kept: what a person shares, removes and may share again.
    static let kindsKeptWhenRemoved: Set<HouseholdKnownKind> = [.recipe, .product, .food]

    // MARK: - The last live row

    /// The last live form of an own thing that has been removed since, or `nil`: never shared, live now, or
    /// removed before this device ever held it.
    public func lastLiveOwnRow(_ kind: HouseholdKnownKind, item: HouseholdItemID) -> HouseholdLastingRow? {
        lastLive[namer.name(kind: HouseholdRowKind(kind), author: me, item: item)]
    }

    /// Notes what `name` held before `row` takes its place: a live own thing that is being removed is kept, and
    /// one that is live again needs no keeping. Bounded by the person's own rows (one a name held).
    mutating func noteLastLive(_ name: String, becoming row: HouseholdLastingRow) {
        guard row.author == me, let kind = row.header.kind.known, Self.kindsKeptWhenRemoved.contains(kind) else { return }
        if row.header.state == .live {
            lastLive[name] = nil
        } else if let held = rows[name], held.header.state == .live {
            lastLive[name] = held
        }
    }

    /// Adds the last live rows that changed since they were last written down.
    mutating func drainLastLive(into changes: inout HouseholdStoreChanges) {
        // R2: bounded by the own rows held.
        for name in Set(lastLive.keys).union(lastLiveSaved.keys) {
            let digest = lastLive[name]?.digest
            guard digest != lastLiveSaved[name] else { continue }
            changes.rows[HouseholdReplica.lastLivePrefix + name] = .some(lastLive[name]?.bytes)
            lastLiveSaved[name] = digest
        }
    }

    // MARK: - A put that keeps the photo

    /// Drafts a change of a row this person owns, saying what becomes of its photo. The photo of a live row
    /// that a former phone signed is kept too.
    mutating func draftOwn(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data, photo: HouseholdPhotoEdit,
                           now: Date) throws(HouseholdEditError) -> HouseholdAuthoredDraft {
        switch photo {
        case .set(let bytes):
            return try draftAuthored(kind, item: item, body: body, photo: bytes, now: now)
        case .none:
            return try draftAuthored(kind, item: item, body: body, photo: nil, now: now)
        case .keep:
            let held = ownRow(kind, item: item)
            let source = held?.header.state == .live ? held : lastLiveOwnRow(kind, item: item)
            return try draftAuthored(kind, item: item, body: body, photoDigest: source?.header.photoDigest, state: .live, now: now)
        }
    }

    // MARK: - Removing against editing

    /// Which of the two stands, for an own row read from the person's own shelf. Told by what the shelf held
    /// before, never by the stamps: only a row the shelf has not had yet is unsent, and only one this device
    /// had not seen there is news. Without an earlier look at the shelf nothing is concluded.
    func removalAgainstEdit(_ row: HouseholdLastingRow, name: String) -> RemovalAgainstEdit {
        guard let before = heldOnOwnShelfBefore[name], let held = rows[name], case .authored(let mine) = held,
              mine.device == device.signing, held.digest != before, row.digest != before, held.digest != row.digest,
              row.header.kind.known != .device else { return .neither }
        switch (held.header.state, row.header.state) {
        case (.live, .removed): return wasSharedAgain(held, after: row) ? .sharedAgainHere : .removalArrived
        case (.removed, .live): return wasSharedAgain(row, after: held) ? .sharedAgain : .removalWaits
        default: return .neither
        }
    }

    /// Keeps the row of a shared recipe or food that gave way to the one held now under `name`, when both are live (``rowsUnder``).
    mutating func noteRowUnder(_ name: String, _ row: HouseholdLastingRow?) {
        guard let row, let held = rows[name], held.bytes != row.bytes, Self.isShared(row.header.kind),
              row.header.state == .live, held.header.state == .live else { return }
        rowsUnder[name] = row
    }

    /// Whether a row is of something a person shares, takes out and may share again: its body says when.
    private static func isShared(_ kind: HouseholdRowKind) -> Bool { kind.known.map(kindsKeptWhenRemoved.contains) ?? false }

    /// Whether the person shared the thing that `row` is (again) after `removal`.
    private func wasSharedAgain(_ row: HouseholdLastingRow, after removal: HouseholdLastingRow) -> Bool {
        let said: Date?
        switch row.header.kind.known {
        case .recipe: said = (try? HouseholdRecipeBody(decoding: row.body))?.sharedAt
        case .product, .food: said = (try? HouseholdFoodBody(decoding: row.body))?.sharedAt
        default: said = nil
        }
        guard let shared = said else { return false }
        // A body carries whole seconds: in the same second the removal stands.
        return shared > HouseholdRemovalNote.date(of: removal)
    }

    /// Drafts again, with a stamp above everything seen, what this device decided and its own shelf shows otherwise, dated after:
    /// a removal over an edit made without knowing of it, and a thing shared again over a removal made before that. Whichever
    /// stands here has to win on every phone.
    mutating func draftDecisionsAgain(now: Date) -> [HouseholdAuthoredDraft] {
        guard status == .active else { return [] }
        let mine = holdings[me] ?? [:]
        var drafts: [HouseholdAuthoredDraft] = []
        // R2: bounded by the own shelf's records, and by one batch.
        for name in mine.keys.sorted() where drafts.count < Self.resignBatch {
            guard let held = rows[name], case .authored(let decision) = held, decision.author == me,
                  decision.device == device.signing, let kind = held.header.kind.known, held.header.state == .removed || Self.isShared(held.header.kind),
                  let shown = mine[name], shown.digest != held.digest, let stamp = shown.stamp,
                  stamp >= held.header.stamp,
                  let draft = try? draftAuthored(kind, item: held.header.item, body: held.body, photoDigest: held.header.photoDigest,
                                                 state: held.header.state, now: now) else { continue }
            drafts.append(draft)
        }
        return drafts
    }

    /// Whether the person's shelf was made again less than a day ago: their other device may have been wiped,
    /// so nothing is asked about what is missing from a book yet.
    public func wasJustSharedAgain(now: Date) -> Bool {
        guard let sharedAgainAt else { return false }
        return now.timeIntervalSince(sharedAgainAt) < HouseholdBounds.allGoneSeconds
    }
}

extension HouseholdSession {
    /// Writes a row this person owns and says what becomes of its photo (``HouseholdPhotoEdit``). Throws
    /// ``HouseholdEditError/invalid`` when a newer copy of the row came in while this phone signed: nothing
    /// was changed, and the caller decides afresh.
    public func put(_ kind: HouseholdKnownKind, item: HouseholdItemID, body: Data, photo: HouseholdPhotoEdit,
                    now: Date) async throws {
        guard mayRunNow else { throw HouseholdEditError.notIn }
        let before = replica.ownRow(kind, item: item)?.digest
        let draft = try replica.draftOwn(kind, item: item, body: body, photo: photo, now: now)
        if case .set(let bytes) = photo, let digest = draft.header.photoDigest { keepPhoto(bytes, digest: digest) }
        let row = try await codeIdentity.sign(draft)
        guard mayRunNow else { throw HouseholdEditError.notIn }
        guard replica.ownRow(kind, item: item)?.digest == before else { throw HouseholdEditError.invalid }
        try replica.commit(row)
        keepWhatChanged()
    }

    /// Says again what this device decided and the own shelf shows otherwise. It goes up as the person's edits.
    func sayDecisionsAgain(now: Date) async {
        for draft in replica.draftDecisionsAgain(now: now) {
            guard let row = try? await codeIdentity.sign(draft) else { continue }
            do { try replica.commit(row) } catch { continue }
        }
    }
}
