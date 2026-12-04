// HouseholdReadersHold.swift
// Fernlet
//
// Nobody is added to a shelf's readers before this device has read who its person blocked (household step 2c;
// 2b's hand-over, "Blocking": the blocks zone's `hasRead` gates adding readers). A block made on the person's
// other device lives in their own `hb-` zone (`HouseholdBlocks`); until this device has read that zone to the end,
// its replica may not know of it, and arranging the shelf's readers from the replica alone would put the blocked
// person back on the shelf. So the session's carrier is wrapped: while the blocks zone has not been read, `arrange`
// does nothing and answers that it could not say the shelf is clear, which keeps whatever waited for a block
// waiting too (`readersAreOwed`). Reading, writing and settling go straight through.
//
// No core seam: the core already asks `arrange` whether the readers are set, and a carrier may always say no.

import FernletDomainModel
import FernletFoundation
import FernletHousehold
import Foundation
import Synchronization

/// The household session's carrier, holding back who may read the person's shelf until the blocks zone is read.
nonisolated final class HouseholdReadersHold: HouseholdTransporting {
    /// The carrier itself.
    private let inner: any HouseholdTransporting
    /// The person's blocks zone on this device, once made; `nil` while there is none (nothing to wait for).
    private let blocks = Mutex<HouseholdDrawerSession?>(nil)

    /// Wraps `inner`. Nothing is held until ``holdUntilRead(_:)`` names the blocks zone.
    init(_ inner: any HouseholdTransporting) {
        self.inner = inner
    }

    /// From now on, readers are arranged only after `blocks` has read the zone to the end at its last reading.
    func holdUntilRead(_ blocks: HouseholdDrawerSession?) {
        self.blocks.withLock { $0 = blocks }
    }

    /// Whether the readers may be arranged now: no blocks zone, or its last reading reached the end.
    func mayArrange() async -> Bool {
        guard let blocks = blocks.withLock({ $0 }) else { return true }
        return await blocks.hasRead
    }

    func fetch(_ plan: HouseholdTransportPlan) async -> HouseholdFetchResult {
        await inner.fetch(plan)
    }

    func settle() async {
        await inner.settle()
    }

    /// Arranges the readers once the blocks zone was read; until then nothing changes, and the answer is no.
    func arrange(_ plan: HouseholdTransportPlan) async -> Bool {
        guard await mayArrange() else {
            FernletAuditLog.log("household.readers.heldForBlocks")
            return false
        }
        return await inner.arrange(plan)
    }

    func save(_ records: [HouseholdSealedRecord], removing names: [String]) async -> HouseholdSaveOutcome {
        await inner.save(records, removing: names)
    }
}
