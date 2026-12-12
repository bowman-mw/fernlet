// HouseholdRecipePublishing.swift
// FernletHousehold
//
// Carrying the person's acts out on their shelf (household step 2d; plan section 18, rules 1, 2, 4, 5 and 10).
// THE ONLY PLACE A `recipe` ROW IS WRITTEN: `HouseholdActsOnlyWallTests` holds the rest of the source to that, and
// what this file is handed is an act (``HouseholdWaitingActs``), never a book.
//
// An act starts from the row the person was looking at. Where the own row has moved since (their other device
// wrote it), the act made later wins, and at the same second the act; a photo or a sharing act touches only its
// own part; a removal stands against an edit made without knowing of it; and the text that loses is listed among
// the row's earlier ones, or both devices' books would go on showing it.

import FernletDomainModel
import Foundation

/// What became of one recipe's waiting acts.
public nonisolated enum HouseholdActOutcome: Equatable, Sendable {
    /// They are on the shelf's way: the row says what they said.
    case done
    /// The person's other device changed the words later than this device did: theirs stay, and this device's
    /// text is listed as an earlier one.
    case overtaken(HouseholdTextDigest)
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
        /// The removal, for everyone.
        case removal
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
            return HouseholdRecipeStep(write: isLive ? .removal : .nothing, outcome: .done)
        }
        if let sharing = acts.sharing, !isLive, let row, row.digest != sharing.startedFrom, row.header.stamp.date > sharing.at {
            // Taken out on the other device after it was shared here.
            return HouseholdRecipeStep(write: .nothing, outcome: .gaveWay)
        }
        guard isLive || acts.sharing?.shares == true else {
            // Not shared any more: an edit made before knowing gives way. A new photo waits for the next sharing.
            return HouseholdRecipeStep(write: .nothing, outcome: .gaveWay)
        }
        if let row, HouseholdReplica.isFromANewerFernlet(row) { return HouseholdRecipeStep(write: .nothing, outcome: .needsUpdate) }
        return change(acts, parts: parts, row: row, isLive: isLive, last: replica.lastLiveOwnRow(.recipe, item: item))
    }

    /// The row as the acts leave it.
    private static func change(_ acts: HouseholdWaitingActs, parts: HouseholdActParts, row: HouseholdLastingRow?,
                               isLive: Bool, last: HouseholdLastingRow?) -> HouseholdRecipeStep {
        let base = isLive ? row : last
        var body = base.flatMap { try? HouseholdRecipeBody(decoding: $0.body) } ?? HouseholdRecipeBody()
        let before = body
        var outcome = HouseholdActOutcome.done
        do {
            if let act = acts.text, let words = parts.content {
                if isLive, row?.digest != act.startedFrom, let theirs = body.actAt, theirs > floor(act.at) {
                    let mine = HouseholdTextDigest(text: words)
                    body.noteLost(mine)
                    outcome = .overtaken(mine)
                } else {
                    try body.take(act.isAnArrivedCopy ? restored(words, from: base) : words, at: act.at)
                }
            }
            var photo = HouseholdPhotoEdit.keep
            // A photo that can't be read back changes nothing: only the person's own "no photo" takes one off.
            if let act = acts.photo, act.photo == nil || parts.photo != nil,
               !(isLive && row?.digest != act.startedFrom && (body.photoAt ?? .distantPast) > floor(act.at)) {
                photo = parts.photo.map(HouseholdPhotoEdit.set) ?? .none
                body.setPhotoAt(act.at)
            }
            if !isLive, let sharing = acts.sharing { body.setSharedAt(sharing.at) }
            if let link = acts.link { try body.setVersion(original: link.original, basedOn: link.basedOn, kept: link.kept) }
            if let bookID = acts.bookID { body.setBookID(bookID) }
            guard body.hasRecipe else { return HouseholdRecipeStep(write: .nothing, outcome: .lost) }
            guard !isLive || body != before || photo != .keep else { return HouseholdRecipeStep(write: .nothing, outcome: outcome) }
            return HouseholdRecipeStep(write: .row(body: try body.encoded(), photo: photo), outcome: outcome)
        } catch {
            return HouseholdRecipeStep(write: .nothing, outcome: .tooLarge)
        }
    }

    /// A body carries whole seconds: at the same second the act wins.
    private static func floor(_ date: Date) -> Date {
        Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
    }

    private static func restored(_ arrived: HouseholdRecipeContent, from row: HouseholdLastingRow?) -> HouseholdRecipeContent {
        guard let row, let body = try? HouseholdRecipeBody(decoding: row.body),
              let held = try? body.content(item: row.header.item, isOwn: true) else { return arrived }
        return HouseholdRecipeOlderBuilds.restored(arrived, from: held)
    }
}

extension HouseholdSession {
    /// Carries one recipe's acts out, and says what became of them. The caller keeps the acts that wait. Nothing
    /// goes anywhere yet: the refresher sends the row with the person's edits.
    ///
    /// Call it only after a refresh has finished in this opening (read, put, send): the row the acts are weighed
    /// against has to be the newest the shelf holds.
    public func carryOut(_ acts: HouseholdWaitingActs, parts: HouseholdActParts, item: HouseholdItemID,
                         now: Date) async -> HouseholdActOutcome {
        guard mayRunNow, replica.status.isIn else { return .waits }
        let step = HouseholdRecipeStep.make(acts, parts: parts, item: item, in: replica)
        do {
            switch step.write {
            case .nothing: break
            case .removal: try await remove(.recipe, item: item, now: now)
            case .row(let body, let photo): try await put(.recipe, item: item, body: body, photo: photo, now: now)
            }
            return step.outcome
        } catch HouseholdEditError.newerFormat {
            return .needsUpdate
        } catch HouseholdEditError.tooLarge {
            return .tooLarge
        } catch {
            // Stopped meanwhile, the identity could not sign, or the row moved while it signed: next time.
            return .waits
        }
    }
}
