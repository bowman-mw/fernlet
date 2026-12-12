// HouseholdPushTests.swift
// Which silent pushes are the household's (plan sections 2, "Handling", and 18, "Live updates between
// one's own devices"): its own three subscriptions on this account, and never the mirror's.

import CloudKit
import FernletDomainModel
import Foundation
import Testing
@testable import CloudKitSync

@Suite struct HouseholdPushTests {
    private static let digits = String(repeating: "0a", count: 16)
    private static let moved = "hh-" + String(repeating: "1b", count: 16)
    private let own = HouseholdOwnZoneNames(shelf: "hh-" + digits, movedShelves: [moved], drawer: "ho-" + String(repeating: "2c", count: 16),
                                            blocks: "hb-" + String(repeating: "3d", count: 16))
    private let account = "_anna"

    private func shared(id: String? = "household-v1", scope: CKDatabase.Scope? = .shared, owner: String? = "_anna") -> HouseholdPush.Facts {
        HouseholdPush.Facts(change: .database, subscriptionID: id, scope: scope, subscriptionOwner: owner)
    }

    private func zone(_ name: String, zoneOwner: String = "_anna", id: String?, scope: CKDatabase.Scope? = .private,
                      owner: String? = "_anna") -> HouseholdPush.Facts {
        HouseholdPush.Facts(change: .zone(name: name, owner: zoneOwner), subscriptionID: id, scope: scope, subscriptionOwner: owner)
    }

    private func isOurs(_ facts: HouseholdPush.Facts) -> Bool {
        HouseholdPush.isOurs(facts, ownZones: own, accountRecordName: account)
    }

    // MARK: Ids

    @Test func anIDIsAFixedBeginningAndTheZonesDigits() {
        #expect(HouseholdPush.ownSubscriptionID(forShelf: own.shelf) == "household-own-" + Self.digits)
        #expect(HouseholdPush.drawerSubscriptionID(forDrawer: own.drawer) == "household-drawer-" + String(repeating: "2c", count: 16))
        // A drawer is no shelf, and a shelf no drawer.
        #expect(HouseholdPush.ownSubscriptionID(forShelf: own.drawer) == "household-own-")
        #expect(HouseholdPush.drawerSubscriptionID(forDrawer: own.shelf) == "household-drawer-")
    }

    // MARK: What others share

    @Test func theSharedDatabasesPushIsOurs() {
        #expect(isOurs(shared()))
        #expect(isOurs(shared(owner: nil)), "a push that names no account")
        #expect(HouseholdPush.isOurs(shared(owner: nil), ownZones: nil, accountRecordName: nil))
        #expect(HouseholdPush.isOurs(shared(), ownZones: nil, accountRecordName: account))
    }

    @Test(arguments: [CKDatabase.Scope.private, .public, nil])
    func theSharedIDFromAnotherDatabaseIsNot(scope: CKDatabase.Scope?) {
        #expect(!isOurs(shared(scope: scope)))
    }

    @Test(arguments: ["household-v2", "household-v1 ", "com.apple.coredata.cloudkit.shared.subscription", "", nil])
    func anotherSubscriptionIsNot(id: String?) {
        #expect(!isOurs(shared(id: id)))
    }

    @Test func anotherAccountsPushIsNot() {
        #expect(!isOurs(shared(owner: "_eve")))
        #expect(!HouseholdPush.isOurs(shared(), ownZones: own, accountRecordName: nil), "nobody knows who is signed in")
        #expect(!isOurs(zone(own.shelf, id: "household-own-" + Self.digits, owner: "_eve")))
    }

    // MARK: One's own zones

    @Test func onesOwnShelfAndDrawerAreOurs() {
        #expect(isOurs(zone(own.shelf, id: HouseholdPush.ownSubscriptionID(forShelf: own.shelf))))
        #expect(isOurs(zone(own.drawer, id: HouseholdPush.drawerSubscriptionID(forDrawer: own.drawer))))
        #expect(isOurs(zone(own.shelf, zoneOwner: CKCurrentUserDefaultName, id: HouseholdPush.ownSubscriptionID(forShelf: own.shelf))))
        #expect(isOurs(zone(Self.moved, id: HouseholdPush.ownSubscriptionID(forShelf: Self.moved))), "a shelf that was moved")
    }

    @Test func theIDHasToBeThatZonesOwn() {
        #expect(!isOurs(zone(own.shelf, id: HouseholdPush.ownSubscriptionID(forShelf: Self.moved))))
        #expect(!isOurs(zone(own.shelf, id: HouseholdPush.drawerSubscriptionID(forDrawer: own.drawer))))
        #expect(!isOurs(zone(own.drawer, id: HouseholdPush.ownSubscriptionID(forShelf: own.shelf))))
        #expect(!isOurs(zone(own.shelf, id: HouseholdCloudLimits.sharedSubscription)))
        #expect(!isOurs(zone(own.shelf, id: nil)))
    }

    @Test func anotherZoneIsNotWhateverItsID() {
        let foreign = "hh-" + String(repeating: "9e", count: 16)
        #expect(!isOurs(zone(foreign, id: HouseholdPush.ownSubscriptionID(forShelf: foreign))))
        #expect(!isOurs(zone(own.blocks, id: "household-own-" + String(repeating: "3d", count: 16))))
        #expect(!isOurs(zone("com.apple.coredata.cloudkit.zone", id: "household-own-")))
        #expect(!isOurs(zone(own.shelf, zoneOwner: "_eve", id: HouseholdPush.ownSubscriptionID(forShelf: own.shelf))),
                "somebody else's zone of the same name")
    }

    @Test(arguments: [CKDatabase.Scope.shared, .public, nil])
    func anOwnZonesPushComesFromThePrivateDatabase(scope: CKDatabase.Scope?) {
        #expect(!isOurs(zone(own.shelf, id: HouseholdPush.ownSubscriptionID(forShelf: own.shelf), scope: scope)))
    }

    @Test func withNoZonesKnownNoZonesPushIsOurs() {
        let push = zone(own.shelf, id: HouseholdPush.ownSubscriptionID(forShelf: own.shelf))
        #expect(!HouseholdPush.isOurs(push, ownZones: nil, accountRecordName: account))
    }

    @Test func aNameThatIsNoZonesNameIsNeverHeardThrough() {
        // Names a broken record could hold: the id would be the bare beginning, which is nobody's.
        let broken = HouseholdOwnZoneNames(shelf: "x", drawer: "y", blocks: "z")
        for (name, id) in [("x", "household-own-"), ("y", "household-drawer-")] {
            #expect(!HouseholdPush.isOurs(zone(name, id: id), ownZones: broken, accountRecordName: account))
        }
    }

    @Test func anyOtherKindIsNot() {
        let query = HouseholdPush.Facts(change: .other, subscriptionID: "household-v1", scope: .shared, subscriptionOwner: account)
        #expect(!isOurs(query))
    }

    // MARK: A push as iOS hands it over

    private func push(_ kind: String, _ fields: [String: Any], account: String? = "_anna") -> [AnyHashable: Any] {
        var ck: [String: Any] = ["ce": 2, "cid": "iCloud.MBO.Fernlet", "nid": "n", kind: fields]
        ck["ckuserid"] = account
        return ["aps": ["content-available": 1], "ck": ck]
    }

    private func isOurs(_ userInfo: [AnyHashable: Any]) -> Bool {
        HouseholdPush.isOurs(userInfo, ownZones: own, accountRecordName: account)
    }

    @Test func aHandMadePushOfTheSharedDatabaseIsRead() throws {
        let userInfo = push("met", ["dbs": 3, "sid": "household-v1"])
        let notification = try #require(CKNotification(fromRemoteNotificationDictionary: userInfo))
        #expect(HouseholdPush.facts(of: notification) == shared())
        #expect(isOurs(userInfo))
        #expect(isOurs(push("met", ["dbs": 3, "sid": "household-v1"], account: nil)))
        #expect(!isOurs(push("met", ["dbs": 1, "sid": "household-v1"])))
        #expect(!isOurs(push("met", ["dbs": 3, "sid": "household-v1"], account: "_eve")))
    }

    @Test func aHandMadePushOfOnesOwnZoneIsRead() throws {
        let id = HouseholdPush.ownSubscriptionID(forShelf: own.shelf)
        let userInfo = push("fet", ["dbs": 1, "sid": id, "zid": own.shelf, "zoid": "_anna"])
        let notification = try #require(CKNotification(fromRemoteNotificationDictionary: userInfo))
        #expect(HouseholdPush.facts(of: notification) == zone(own.shelf, id: id))
        #expect(isOurs(userInfo))
        #expect(!isOurs(push("fet", ["dbs": 1, "sid": id])), "no zone named")
    }

    @Test func theMirrorsPushAndEverythingElseIsNot() {
        let mirror = push("fet", ["dbs": 1, "sid": "com.apple.coredata.cloudkit.private.subscription",
                                  "zid": "com.apple.coredata.cloudkit.zone", "zoid": "_anna"])
        #expect(!isOurs(mirror))
        #expect(!isOurs(push("met", ["dbs": 1, "sid": "com.apple.coredata.cloudkit.private.subscription"])))
        #expect(!isOurs(push("qry", ["dbs": 3, "sid": "household-v1", "rid": "r", "zid": own.shelf, "zoid": "_anna", "fo": 1])))
        for userInfo: [AnyHashable: Any] in [[:], ["aps": ["alert": "hello"]], ["ck": "hello"], ["ck": [String: String]()], ["ck": ["met": "x"]],
                                             ["ck": ["met": ["dbs": "3", "sid": 9]]]] {
            #expect(!isOurs(userInfo))
        }
    }
}
