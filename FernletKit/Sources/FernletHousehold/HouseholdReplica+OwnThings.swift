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
        /// sent: the removal stays, and is said again above it (``draftRemovalsAgain(now:)``).
        case removalWaits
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
        case (.live, .removed): return .removalArrived
        case (.removed, .live): return .removalWaits
        default: return .neither
        }
    }

    /// Drafts again, with a stamp above everything seen, each removal of this device's that an edit on the own
    /// shelf is dated after: the edit was made without knowing, and the removal has to win on every phone.
    mutating func draftRemovalsAgain(now: Date) -> [HouseholdAuthoredDraft] {
        guard status == .active else { return [] }
        let mine = holdings[me] ?? [:]
        var drafts: [HouseholdAuthoredDraft] = []
        // R2: bounded by the own shelf's records, and by one batch.
        for name in mine.keys.sorted() where drafts.count < Self.resignBatch {
            guard let held = rows[name], case .authored(let removal) = held, removal.author == me,
                  removal.device == device.signing, held.header.state == .removed, let kind = held.header.kind.known,
                  let shown = mine[name], shown.digest != held.digest, let stamp = shown.stamp,
                  stamp >= held.header.stamp,
                  let draft = try? draftAuthored(kind, item: held.header.item, body: Data(), photoDigest: nil,
                                                 state: .removed, now: now) else { continue }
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

    /// Says again the removals an edit on the own shelf is dated after. They go up as the person's edits.
    func sayRemovalsAgain(now: Date) async {
        for draft in replica.draftRemovalsAgain(now: now) {
            guard let row = try? await codeIdentity.sign(draft) else { continue }
            do { try replica.commit(row) } catch { continue }
        }
    }
}
