import CloudKitSync
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// A real `FernletStore` wired for household tests: its own account switch, joining on, a test identity, and
/// households that begin here kept in memory over the core's fake cloud. Nothing touches iCloud, the keychain
/// or the disk.
@MainActor
enum HouseholdAppRig {
    /// A store whose household, when one begins, is `identity`'s over `cloud`, labelled `client`. `member` is
    /// whom the carrier reads for: the person `identity` first joined as, by default.
    static func store(identity: TestHouseholdIdentity, cloud: HouseholdFakeCloud, client: String,
                      member: HouseholdMemberID? = nil) -> FernletStore {
        let app = makeTestStore()
        app.householdAccountSwitch = HouseholdCloudSwitch()
        app.householdIdentityFactory = { identity }
        app.householdJoiningForTesting = true
        let memberBytes = (member ?? HouseholdMemberID(firstPhone: identity.keys.signing)).bytes
        app.householdRuntimeMaker = HouseholdRuntimeMaker(
            carrier: {
                HouseholdFreshCarrier(gate: HouseholdRunGate(),
                                      transport: HouseholdFakeTransport(cloud: cloud, member: memberBytes, client: client),
                                      handle: .quiet)
            },
            store: { try HouseholdLocalStore(inMemory: true) }, place: { nil }, account: { nil },
            accountRecord: { "_test-account" }, wipePlaces: { true })
        return app
    }

    /// A fresh carrier over `cloud` for `member`, as the rig's maker makes them; with `drawers`, the person's
    /// private zones (who they blocked) are carried over that fake too.
    static func carrier(cloud: HouseholdFakeCloud, member: HouseholdMemberID, client: String,
                        drawers: HouseholdDrawerFakeCloud? = nil) -> HouseholdFreshCarrier {
        var handle = HouseholdCarrierHandle.quiet
        handle.drawer = drawers.map { HouseholdDrawerFakeCarrier(cloud: $0) }
        return HouseholdFreshCarrier(gate: HouseholdRunGate(),
                                     transport: HouseholdFakeTransport(cloud: cloud, member: member.bytes, client: client),
                                     handle: handle)
    }

    /// The household `label`'s phone holds in `house`, opened in `app` over the house's cloud.
    static func open(_ label: String, of house: SimHouse, in app: FernletStore,
                     drawers: HouseholdDrawerFakeCloud? = nil) async throws -> HouseholdRuntime {
        let phone = await house.phone(label)
        let carrier = carrier(cloud: house.cloud, member: phone.member, client: "\(label)-app", drawers: drawers)
        return try await app.beginHouseholdHere(await phone.replica, identity: phone.identity, carrier: carrier)
    }

    /// Waits until `condition` holds, a bounded number of times. Returns whether it did.
    @discardableResult
    static func wait(_ condition: () async -> Bool) async -> Bool {
        // R2: bounded at 300 polls of 10 ms.
        for _ in 0 ..< 300 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }
}
