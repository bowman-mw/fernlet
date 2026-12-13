// HouseholdFoodPublishing.swift
// FernletHousehold
//
// Carrying the person's acts on their foods out on their shelf (household step 2e; plan section 18, rules 1, 2 and 10).
// THE ONLY PLACE A `product` OR `food` ROW IS WRITTEN, and what it is handed is an act, never a list of foods
// (`HouseholdFoodWallTests`). Removing and sharing against each other go exactly as for a recipe
// (`HouseholdRecipeStep.make`); the food itself is one part, so where the own row has moved the act made later stands whole,
// at the same second the act's, and what loses is listed among the row's earlier texts.

import FernletDomainModel
import Foundation

/// What became of one food's waiting acts.
public nonisolated enum HouseholdFoodOutcome: Equatable, Sendable {
    /// They are on the shelf's way: the row says what they said.
    case done
    /// The person's other device changed the food later than this one did: that stays, and what this one said is listed as an
    /// earlier text.
    case overtaken
    /// It was taken out of the household, or shared again, on the person's other device: nothing was written for what was done
    /// here.
    case gaveWay
    /// Not now: products are off on this device, or nothing may be written yet. The acts wait.
    case waits
    /// A newer Fernlet wrote the row: this one may not change it. The acts wait until Fernlet is updated here.
    case needsUpdate
    /// The food is larger than a household can hold, or its numbers are none. The acts are given up; the person's own is whole.
    case tooLarge
    /// There was nothing to put in. The acts are given up.
    case lost
}

/// What carrying acts out comes to, worked out on a replica without changing it.
nonisolated struct HouseholdFoodStep: Equatable {
    /// What to write.
    enum Write: Equatable {
        /// Nothing.
        case nothing
        /// The removal of these rows, for everyone, as of when the person said so.
        case removal([HouseholdFoodKind], at: Date)
        /// The row.
        case row(HouseholdFoodKind, body: Data)
    }

    /// What to write.
    var write: Write
    /// What to say of it.
    var outcome: HouseholdFoodOutcome

    /// Works out what `acts` on `item` come to, as the replica stands now.
    static func make(_ acts: HouseholdWaitingFood, item: HouseholdItemID, in replica: HouseholdReplica) -> HouseholdFoodStep {
        // Own switches differ on purpose: with products off here, nothing is published or removed (rule 10).
        guard replica.isOn(HouseholdRowKind(.product)) else { return HouseholdFoodStep(write: .nothing, outcome: .waits) }
        let held = replica.ownFoodRow(item), row = held?.row, isLive = row?.header.state == .live
        if let sharing = acts.sharing, !sharing.shares { return removal(sharing, item: item, row: row, isLive: isLive, in: replica) }
        if let sharing = acts.sharing, !isLive, let row, row.digest != sharing.startedFrom,
           HouseholdRemovalNote.date(of: row) > HouseholdRecipeStep.floor(sharing.at) {
            // Taken out on the other device after it was shared here.
            return HouseholdFoodStep(write: .nothing, outcome: .gaveWay)
        }
        guard isLive || acts.sharing?.shares == true else {
            // Not shared any more: an edit made before knowing gives way.
            return HouseholdFoodStep(write: .nothing, outcome: .gaveWay)
        }
        if let row, HouseholdReplica.isFromANewerFernlet(row) { return HouseholdFoodStep(write: .nothing, outcome: .needsUpdate) }
        let base = isLive ? row : held.flatMap { replica.lastLiveOwnRow($0.kind.row, item: item) }
        return change(acts, kind: held?.kind, base: base, row: isLive ? row : nil)
    }

    private static func removal(_ sharing: HouseholdSharingAct, item: HouseholdItemID, row: HouseholdLastingRow?, isLive: Bool,
                                in replica: HouseholdReplica) -> HouseholdFoodStep {
        // A removal stands against an edit the other device made without knowing of it, however late, and not against the food
        // having been put in again after it.
        if isLive, let row, row.digest != sharing.startedFrom, let shared = (try? HouseholdFoodBody(decoding: row.body))?.sharedAt,
           shared > HouseholdRecipeStep.floor(sharing.at) {
            return HouseholdFoodStep(write: .nothing, outcome: .gaveWay)
        }
        // Taken out there before: said again all the same, since the person may have put it in after that on a device this one
        // has not heard from. Both rows, where two devices that did not know of each other chose differently.
        let kinds = HouseholdFoodKind.allCases.filter { kind in
            guard let held = replica.ownRow(kind.row, item: item) else { return false }
            return held.header.state == .live || HouseholdRemovalNote.date(of: held) < HouseholdRecipeStep.floor(sharing.at)
        }
        return HouseholdFoodStep(write: kinds.isEmpty ? .nothing : .removal(kinds, at: sharing.at), outcome: .done)
    }

    /// The row as the acts leave it. `row` is the live one, `base` what it is made from: that, or the last live form of one
    /// that was taken out, so that sharing again brings back its link and what a later Fernlet wrote in it.
    private static func change(_ acts: HouseholdWaitingFood, kind: HouseholdFoodKind?, base: HouseholdLastingRow?, row: HouseholdLastingRow?) -> HouseholdFoodStep {
        var body = base.flatMap { try? HouseholdFoodBody(decoding: $0.body) } ?? HouseholdFoodBody()
        let before = body
        var outcome = HouseholdFoodOutcome.done
        do {
            if let act = acts.text { outcome = try say(act, isMoved: row.map { $0.digest != act.startedFrom } ?? false, in: &body) }
            // Also when it is there already: the person said so again, and an older "stop" of another device gives way to it.
            if let sharing = acts.sharing { body.setSharedAt(max(sharing.at, body.sharedAt ?? sharing.at)) }
            if let link = acts.link { try body.setVersion(link) }
            if let bookID = acts.bookID { body.setBookID(bookID) }
            guard body.hasFood, let food = body.food(item: base?.header.item ?? HouseholdItemID(uuid: UUID())) else {
                return HouseholdFoodStep(write: .nothing, outcome: .lost)
            }
            guard row == nil || body != before else { return HouseholdFoodStep(write: .nothing, outcome: outcome) }
            return HouseholdFoodStep(write: .row(kind ?? HouseholdFoodKind(of: food), body: try body.encoded()), outcome: outcome)
        } catch {
            return HouseholdFoodStep(write: .nothing, outcome: .tooLarge)
        }
    }

    /// Writes the act's food into the row as it is now. `isMoved` is whether a live row is another than the one the person was
    /// looking at: then the later of the two stands.
    private static func say(_ act: HouseholdFoodTextAct, isMoved: Bool, in body: inout HouseholdFoodBody) throws(HouseholdRecipeBodyError) -> HouseholdFoodOutcome {
        let mine = act.digest
        if isMoved, let held = body.digest, held.full != mine.full, (body.actAt ?? .distantPast) > HouseholdRecipeStep.floor(act.at) {
            body.noteEarlier([mine] + act.betweenDigests)
            return .overtaken
        }
        // Said already: nothing of it changes, not even when it was last changed.
        if body.digest?.full != mine.full { try body.take(act.food, at: max(act.at, body.actAt ?? act.at)) }
        body.noteEarlier(act.betweenDigests)
        return .done
    }
}

/// What carrying one food's acts out came to.
public nonisolated struct HouseholdFoodCarriedOut: Equatable, Sendable {
    /// What became of them.
    public let outcome: HouseholdFoodOutcome
    /// The row that says what they said, when one was written: the acts are kept until it is on the shelf.
    public let rowDigest: Data?
}

extension HouseholdSession {
    /// Carries one food's acts out, and says what became of them. The caller keeps the acts that wait. Nothing goes anywhere
    /// yet: the refresher sends the row with the person's edits.
    ///
    /// Call it only after a refresh has finished in this opening (read, put, send).
    func carryOutFood(_ acts: HouseholdWaitingFood, item: HouseholdItemID, now: Date) async -> HouseholdFoodCarriedOut {
        func without(_ outcome: HouseholdFoodOutcome) -> HouseholdFoodCarriedOut { HouseholdFoodCarriedOut(outcome: outcome, rowDigest: nil) }
        guard mayRunNow, replica.status.isIn else { return without(.waits) }
        let step = HouseholdFoodStep.make(acts, item: item, in: replica)
        do {
            switch step.write {
            case .nothing: return without(step.outcome)
            case .removal(let kinds, let at):
                for kind in kinds { try await remove(kind.row, item: item, now: now, decidedAt: at) }
                return without(step.outcome)
            case .row(let kind, let body):
                // A photo is none of this build's: what a later Fernlet put beside the row stays there.
                try await put(kind.row, item: item, body: body, photo: .keep, now: now)
                return HouseholdFoodCarriedOut(outcome: step.outcome, rowDigest: replica.ownRow(kind.row, item: item)?.digest)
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

extension HouseholdReplica {
    /// This person's own row of a food, whichever of the two kinds it has: live before removed, then the newer one. Two
    /// devices that shared it first without hearing of each other may have chosen differently.
    func ownFoodRow(_ item: HouseholdItemID) -> (kind: HouseholdFoodKind, row: HouseholdLastingRow)? {
        HouseholdFoodKind.allCases.compactMap { kind in ownRow(kind.row, item: item).map { (kind, $0) } }
            .max { HouseholdReplica.foodOrder($0.1, $1.1) }
    }

    /// Whether `rhs` is the one to go by, of two rows of one food.
    static func foodOrder(_ lhs: HouseholdLastingRow, _ rhs: HouseholdLastingRow) -> Bool {
        let (here, there) = (lhs.header.state == .live, rhs.header.state == .live)
        return here == there ? lhs.header.stamp < rhs.header.stamp : there
    }
}
