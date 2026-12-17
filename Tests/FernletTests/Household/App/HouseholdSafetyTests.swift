import CloudKitSync
import FernletConnections
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// Blocking and reporting someone you live with (household step 2c, integration): Friends & Blocks' four
/// doors reach the household by person, the block is kept in the person's own blocks zone and holds on their
/// other device, someone who is not a friend can be blocked from the household page, and a reported name shows
/// as "Household" on this device only.
@MainActor
@Suite(.serialized)
struct HouseholdSafetyTests {
    /// Maple Street with Rae's iPad in, and Rae's phone open in `app` with her blocks zone over `drawers`.
    private func raesPhone(_ drawers: HouseholdDrawerFakeCloud) async throws
        -> (house: SimHouse, app: FernletStore, runtime: HouseholdRuntime) {
        let house = SimHouse()
        try await house.foundHousehold(["mike", "rae", "sam"])
        for (label, name) in [("mike", "Mike"), ("rae", "Rae"), ("sam", "Sam")] {
            try await house.put(label, .member, .random(), name)
        }
        let rae = await house.phone("rae")
        try await house.join("rae-ipad", host: "rae", as: rae.member)
        await house.refreshAll(rounds: 3)
        let app = HouseholdAppRig.store(identity: rae.identity, cloud: house.cloud, client: "rae-app", member: rae.member)
        let runtime = try await HouseholdAppRig.open("rae", of: house, in: app, drawers: drawers)
        await runtime.refresher.pulledDown()
        return (house, app, runtime)
    }

    @Test func theChangesFollowTheZoneAndThisDevice() {
        let sam = HouseholdMemberID(firstPhone: Data(repeating: 1, count: 32))
        let mia = HouseholdMemberID(firstPhone: Data(repeating: 2, count: 32))
        let fromZone = HouseholdBlocks.changes(zone: [sam], zoneHasRead: true, here: [], replica: [mia])
        #expect(fromZone == HouseholdBlockChanges(block: [sam], unblock: [mia], keep: []))
        let unread = HouseholdBlocks.changes(zone: [], zoneHasRead: false, here: [], replica: [mia])
        #expect(unread.isEmpty, "nobody is unblocked for being missing from a zone not read to the end")
        let here = HouseholdBlocks.changes(zone: [], zoneHasRead: true, here: [sam], replica: [])
        #expect(here == HouseholdBlockChanges(block: [sam], unblock: [], keep: [sam]), "this device's block goes in the zone")
        #expect(HouseholdBlocks.item(sam).bytes == sam.bytes)
    }

    @Test func aBlockedFriendKeyBlocksThePersonAndHoldsOnTheirOtherDevice() async throws {
        let drawers = HouseholdDrawerFakeCloud()
        let (house, app, runtime) = try await raesPhone(drawers)
        let sam = await house.phone("sam")
        app.blockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await runtime.session.replica.blocked.contains(sam.member) })
        let rows = await runtime.blocks?.visible(.block) ?? []
        #expect(HouseholdBlocks.members(in: rows) == [sam.member], "kept by person in Rae's blocks zone")

        // Rae's iPad reads her blocks zone after its next refresh: Sam is blocked there too.
        let ipad = await house.phone("rae-ipad")
        let tablet = HouseholdAppRig.store(identity: ipad.identity, cloud: house.cloud, client: "rae-ipad-app",
                                           member: ipad.member)
        let other = try await HouseholdAppRig.open("rae-ipad", of: house, in: tablet, drawers: drawers)
        tablet.refreshHouseholdBlocks()
        #expect(await HouseholdAppRig.wait { await other.session.replica.blocked.contains(sam.member) })

        // Unblocked in Friends & Blocks: the household follows, and the zone forgets it.
        app.unblockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await runtime.session.replica.blocked.contains(sam.member) == false })
        #expect(await runtime.blocks?.visible(.block).isEmpty == true)
    }

    @Test func theUnblockRowsLetGoWithoutAZoneReadToTheEndAndABlockStillWins() {
        let sam = HouseholdMemberID(firstPhone: Data(repeating: 1, count: 32))
        let mia = HouseholdMemberID(firstPhone: Data(repeating: 2, count: 32))
        let unblocked = HouseholdBlocks.changes(zone: [], zoneHasRead: false, unblocked: [sam], here: [], replica: [sam, mia])
        #expect(unblocked == HouseholdBlockChanges(block: [], unblock: [sam], keep: []), "Mia, missing from no row, stays")
        let mine = HouseholdBlocks.changes(zone: [], zoneHasRead: false, unblocked: [sam], here: [sam], replica: [sam])
        #expect(mine == HouseholdBlockChanges(block: [], unblock: [], keep: [sam]), "blocked here: stays, and the block goes back")
    }

    /// Spec section 20: Rae's phone and iPad, whose blocks zones never meet in iCloud, hand each other who is blocked in person.
    @Test func ownDevicesTellEachOtherWhoIsBlockedInPerson() async throws {
        let (house, app, runtime) = try await raesPhone(HouseholdDrawerFakeCloud())
        let sam = await house.phone("sam")
        let ipad = await house.phone("rae-ipad")
        let tablet = HouseholdAppRig.store(identity: ipad.identity, cloud: house.cloud, client: "rae-ipad-app", member: ipad.member)
        let other = try await HouseholdAppRig.open("rae-ipad", of: house, in: tablet, drawers: HouseholdDrawerFakeCloud())
        let handOver = { (from: HouseholdRuntime, to: HouseholdRuntime) async -> Bool in
            let rows = await from.blocks?.inPersonBlockRows(now: Date()) ?? []
            return await to.blocks?.takeInPerson(rows, now: Date()) ?? false
        }

        app.blockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await runtime.session.replica.blocked.contains(sam.member) })
        #expect(await handOver(runtime, other))
        await tablet.reconcileHouseholdBlocksHeldHere()?.value
        #expect(await other.session.replica.blocked.contains(sam.member), "blocked on the iPad too")

        app.unblockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await runtime.session.replica.blocked.contains(sam.member) == false })
        #expect(await handOver(runtime, other))
        await tablet.reconcileHouseholdBlocksHeldHere()?.value
        #expect(await other.session.replica.blocked.contains(sam.member) == false, "unblocked, with no zone read to the end")

        // Blocked again in the iPad's Friends & Blocks: the phone's older unblock changes nothing there, and the block goes back.
        tablet.blockProximityPeer(signingPublicKey: sam.identity.keys.signing)
        #expect(await HouseholdAppRig.wait { await other.session.replica.blocked.contains(sam.member) })
        #expect(await !handOver(runtime, other))
        #expect(await handOver(other, runtime))
        await app.reconcileHouseholdBlocksHeldHere()?.value
        #expect(await runtime.session.replica.blocked.contains(sam.member))
    }

    @Test func someoneWhoIsNotAFriendIsBlockedOrReportedFromTheHouseholdPage() async throws {
        let (house, app, runtime) = try await raesPhone(HouseholdDrawerFakeCloud())
        let sam = await house.phone("sam")
        let mike = await house.phone("mike")
        #expect(!app.isTrustedProximityPeer(signingPublicKey: sam.identity.keys.signing), "precondition: not a friend")
        #expect(await app.household.actions.block(sam.member))
        #expect(app.isBlockedProximitySigningKey(sam.identity.keys.signing), "in Friends & Blocks, where Unblock is")
        #expect(await runtime.session.replica.blocked.contains(sam.member))
        #expect(await app.household.actions.report(mike.member, .spam))
        #expect(app.proximityTrustVault.peer(signingPublicKey: mike.identity.keys.signing)?.reportedAt != nil)
        #expect(await runtime.session.replica.blocked.contains(mike.member), "a report blocks, in the household too")
        #expect(await app.household.actions.block(await runtime.session.replica.me) == false, "never oneself")
    }

    @Test func aReportedNameShowsAsHouseholdOnThisDeviceOnly() async throws {
        let (house, app, _) = try await raesPhone(HouseholdDrawerFakeCloud())
        try await house.putJoint("mike", .householdName, .random(), "Maple Street")
        await house.refresh(["mike"])
        app.household.actions.reportName(.offensive)
        #expect(app.household.model.title == .household)
        #expect(app.household.nameIsReported)
        await app.householdRuntime?.refresher.pulledDown()
        app.refreshHouseholdSnapshot()
        #expect(await HouseholdAppRig.wait { app.household.model.people.count == 3 })
        #expect(app.household.model.title == .household, "a rebuild keeps it hidden here")
        let mikes = HouseholdRowReading.householdName(in: await house.phone("mike").replica)
        #expect(mikes == "Maple Street", "the others still see it")
    }

    @Test func theReportIsAMarkInTheHouseholdsFolder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hh-report-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let place = HouseholdPlace(folder: folder)
        #expect(!place.nameIsReported)
        #expect(place.noteNameReported() && place.nameIsReported)
        #expect(place.removeNameReport() && !place.nameIsReported)
        let nowhere = HouseholdPlace(folder: folder.appendingPathComponent("gone"))
        #expect(!nowhere.noteNameReported(), "never where no household lives")
    }
}
