// HouseholdRecipePublishing.swift
// FernletHousehold
//
// Carrying the person's acts out on their shelf (household step 2d; plan section 18, rules 1, 2, 4, 5 and 10).
// THE ONLY PLACE A `recipe` ROW IS WRITTEN: `HouseholdActsOnlyWallTests` holds the rest of the source to that, and
// what this file is handed is an act (``HouseholdWaitingActs``), never a book.
//
// An act starts from the row the person was looking at. Where the own row has moved since (their other device wrote it),
// the two are put together part by part (``HouseholdRecipeMerge``): each keeps what only it changed, and of a part both
// changed the later stands, at the same second the act's. A photo or a sharing act touches only its own part; a removal
// stands against an edit made without knowing of it; and what loses is listed among the row's earlier texts, or both
// devices' books would go on showing it.

import FernletDomainModel
import Foundation

/// What became of one recipe's waiting acts.
public nonisolated enum HouseholdActOutcome: Equatable, Sendable {
    /// They are on the shelf's way: the row says what they said.
    case done
    /// The person's other device changed some of the same parts later than this device did: those stay as they are there, and
    /// this device's are listed as earlier ones. What only this device changed is in.
    case overtaken([HouseholdPartEntry])
    /// The person's other device shared the recipe with other words, and nothing says what the two had in common: the
    /// household's stay, the book keeps its own, and the person is asked.
    case unsure
    /// The recipe was taken out of the household, or shared again, on the person's other device: nothing was
    /// written for what was done here.
    case gaveWay
    /// Not now: recipes are off on this device, or nothing may be written yet. The acts wait.
    case waits
    /// A newer Fernlet wrote the row: this one may not change it. The acts wait until Fernlet is updated here
    /// ("Update Fernlet to change this").
    case needsUpdate
    /// The recipe is larger than a household can hold. The acts are given up; the recipe in the book is whole.
    case tooLarge
    /// What was written down for the act can't be read back. The acts are given up; nothing was written.
    case lost
}

/// What a put needs that is kept outside the replica: the words and the photo of the acts.
public nonisolated struct HouseholdActParts: Equatable, Sendable {
    /// The words of the text act.
    public var content: HouseholdRecipeContent?
    /// The bytes of the photo act, when it sets one.
    public var photo: Data?

    /// Makes parts.
    public init(content: HouseholdRecipeContent? = nil, photo: Data? = nil) {
        self.content = content
        self.photo = photo
    }
}

/// What carrying acts out comes to, worked out on a replica without changing it.
nonisolated struct HouseholdRecipeStep: Equatable {
    /// What to write.
    enum Write: Equatable {
        /// Nothing.
        case nothing
        /// The removal, for everyone, as of when the person said so.
        case removal(at: Date)
        /// The row.
        case row(body: Data, photo: HouseholdPhotoEdit)
    }

    /// What to write.
    var write: Write
    /// What to say of it.
    var outcome: HouseholdActOutcome
}

extension HouseholdRecipeStep {
    /// Works out what `acts` on `item` come to, as the replica stands now.
    static func make(_ acts: HouseholdWaitingActs, parts: HouseholdActParts, item: HouseholdItemID,
                     in replica: HouseholdReplica) -> HouseholdRecipeStep {
        // Own switches differ on purpose: with recipes off here, nothing is published or removed (rule 10).
        guard replica.isOn(HouseholdRowKind(.recipe)) else { return HouseholdRecipeStep(write: .nothing, outcome: .waits) }
        let row = replica.ownRow(.recipe, item: item)
        let isLive = row?.header.state == .live
        if let sharing = acts.sharing, !sharing.shares {
            // A removal stands against an edit the other device made without knowing of it, however late. It does not stand
            // against the recipe having been put in again after it: that one was the later of the two decisions.
            if isLive, let row, row.digest != sharing.startedFrom,
               let shared = (try? HouseholdRecipeBody(decoding: row.body))?.sharedAt, shared > floor(sharing.at) {
                return HouseholdRecipeStep(write: .nothing, outcome: .gaveWay)
            }
            // Taken out there before: said again all the same, since the person may have put it in after that on a device this
            // one has not heard from, and this is the later of the two decisions.
            let isLater = row.map { HouseholdRemovalNote.date(of: $0) < floor(sharing.at) } ?? false
            return HouseholdRecipeStep(write: isLive || isLater ? .removal(at: sharing.at) : .nothing, outcome: .done)
        }
        if let sharing = acts.sharing, !isLive, let row, row.digest != sharing.startedFrom, HouseholdRemovalNote.date(of: row) > floor(sharing.at) {
            // Taken out on the other device after it was shared here.
            return HouseholdRecipeStep(write: .nothing, outcome: .gaveWay)
        }
        guard isLive || acts.sharing?.shares == true else {
            // Not shared any more: an edit made before knowing gives way. A new photo waits for the next sharing.
            return HouseholdRecipeStep(write: .nothing, outcome: .gaveWay)
        }
        if let row, HouseholdReplica.isFromANewerFernlet(row) { return HouseholdRecipeStep(write: .nothing, outcome: .needsUpdate) }
        return change(acts, parts: parts, row: row, isLive: isLive, last: replica.lastLiveOwnRow(.recipe, item: item)) { id in
            replica.ownRow(.recipe, item: HouseholdItemID(uuid: id))?.header.state == .removed
        }
    }

    /// The row as the acts leave it. `isTakenOut` tells a recipe of this person's that was in the household and is not any more.
    private static func change(_ acts: HouseholdWaitingActs, parts: HouseholdActParts, row: HouseholdLastingRow?, isLive: Bool,
                               last: HouseholdLastingRow?, isTakenOut: (UUID) -> Bool) -> HouseholdRecipeStep {
        let base = isLive ? row : last
        var body = base.flatMap { try? HouseholdRecipeBody(decoding: $0.body) } ?? HouseholdRecipeBody()
        let before = body
        var outcome = HouseholdActOutcome.done
        do {
            if let act = acts.text, let words = parts.content {
                outcome = try say(act, words, isMoved: isLive && row?.digest != act.startedFrom, item: base?.header.item, in: &body, isTakenOut: isTakenOut)
            }
            var photo = HouseholdPhotoEdit.keep
            // A photo that can't be read back changes nothing: only the person's own "no photo" takes one off.
            if let act = acts.photo, act.photo == nil || parts.photo != nil,
               !(isLive && row?.digest != act.startedFrom && (body.photoAt ?? .distantPast) > floor(act.at)) {
                photo = parts.photo.map(HouseholdPhotoEdit.set) ?? .none
                body.setPhotoAt(act.at)
            }
            // Also when it is there already: the person said so again, and an older "stop" of another device gives way to it.
            if let sharing = acts.sharing { body.setSharedAt(max(sharing.at, body.sharedAt ?? sharing.at)) }
            if let link = acts.link { try body.setVersion(original: link.original, basedOn: link.basedOn, kept: link.kept) }
            if let bookID = acts.bookID { body.setBookID(bookID) }
            guard body.hasRecipe else { return HouseholdRecipeStep(write: .nothing, outcome: .lost) }
            guard !isLive || body != before || photo != .keep else { return HouseholdRecipeStep(write: .nothing, outcome: outcome) }
            return HouseholdRecipeStep(write: .row(body: try body.encoded(), photo: photo), outcome: outcome)
        } catch {
            return HouseholdRecipeStep(write: .nothing, outcome: .tooLarge)
        }
    }

    /// Writes the act's words into the row as it is now: only what the act changed (``HouseholdRecipeMerge``). `isMoved` is whether
    /// a live row is another than the one the words were made from.
    private static func say(_ act: HouseholdTextAct, _ words: HouseholdRecipeContent, isMoved: Bool, item: HouseholdItemID?,
                            in body: inout HouseholdRecipeBody, isTakenOut: (UUID) -> Bool) throws(HouseholdRecipeBodyError) -> HouseholdActOutcome {
        let times = Dictionary(act.times.compactMap { token, at in HouseholdPartKey(token: token).map { ($0, at) } }, uniquingKeysWith: { first, _ in first })
        let between = act.between.compactMap { HouseholdPartEntry(token: $0) }
        guard let item, body.hasRecipe, isMoved || act.base != nil else {
            try body.take(words, at: act.at, times: times)
            body.noteEarlier(between)
            return .done
        }
        let before = body, whole = try body.content(item: item, isOwn: true).inOnePiece()
        // A recipe inside that the words use and do not bring is in the household by itself now, unless it was taken out since.
        let brought = Set(words.blocks.map(\.id))
        let held = whole.leavingOut(words.usedIDs.filter { !brought.contains($0) && !isTakenOut($0) })
        guard let base = act.base else {
            return HouseholdRecipeParts(words).differing(from: HouseholdRecipeParts(held)).isEmpty ? .done : .unsure
        }
        let merged = HouseholdRecipeMerge.act(words, said: act.changed, base: base, with: held) { key in
            before.changedAt(key).map { $0 <= floor(act.time(key)) } ?? true
        }
        if !merged.kept.isEmpty { try body.take(merged.content, at: max(act.at, before.actAt ?? act.at), times: times) }
        body.noteEarlier(merged.lost + between)
        return merged.lost.isEmpty ? .done : .overtaken(merged.lost)
    }

    /// A body carries whole seconds: at the same second the act wins.
    static func floor(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }
}

/// What carrying one recipe's acts out came to.
public nonisolated struct HouseholdCarriedOut: Equatable, Sendable {
    /// What became of them.
    public let outcome: HouseholdActOutcome
    /// The row that says what they said, when one was written: the acts are kept until it is on the shelf.
    public let rowDigest: Data?
}

extension HouseholdSession {
    /// Carries one recipe's acts out, and says what became of them. The caller keeps the acts that wait. Nothing
    /// goes anywhere yet: the refresher sends the row with the person's edits.
    ///
    /// Call it only after a refresh has finished in this opening (read, put, send): the row the acts are weighed
    /// against has to be the newest the shelf holds.
    public func carryOut(_ acts: HouseholdWaitingActs, parts: HouseholdActParts, item: HouseholdItemID,
                         now: Date) async -> HouseholdCarriedOut {
        func without(_ outcome: HouseholdActOutcome) -> HouseholdCarriedOut { HouseholdCarriedOut(outcome: outcome, rowDigest: nil) }
        guard mayRunNow, replica.status.isIn else { return without(.waits) }
        let step = HouseholdRecipeStep.make(acts, parts: parts, item: item, in: replica)
        do {
            switch step.write {
            case .nothing: return without(step.outcome)
            case .removal(let at):
                try await remove(.recipe, item: item, now: now, decidedAt: at)
                return without(step.outcome)
            case .row(let body, let photo):
                try await put(.recipe, item: item, body: body, photo: photo, now: now)
                return HouseholdCarriedOut(outcome: step.outcome, rowDigest: replica.ownRow(.recipe, item: item)?.digest)
            }
        } catch HouseholdEditError.newerFormat {
            return without(.needsUpdate)
        } catch HouseholdEditError.tooLarge {
            return without(.tooLarge)
        } catch {
            // Stopped meanwhile, the identity could not sign, or the row moved while it signed: next time.
            return without(.waits)
        }
    }
}
