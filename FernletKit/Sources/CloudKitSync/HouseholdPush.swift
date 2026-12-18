// HouseholdPush.swift
// CloudKitSync
//
// Whether a silent push is the household's (the household plan of 2026-12-03, sections 2 and 18). A push
// is a hint that something changed and carries nothing of ours; opening Fernlet is what is relied on.
// The same delivery also brings the mirror's own pushes, which must never be taken for ours.
//
// Deliberately not here, and nowhere in the app: the app delegate's method that is handed a push, and registering for
// pushes, because iOS would then hand Fernlet the mirror's pushes too, on every phone. So nothing calls `isOurs` yet, and a
// household is read only while Fernlet is in front, also since households were switched on (2026-12-17).

import CloudKit
import FernletDomainModel
import Foundation

/// Tells the household's silent pushes from every other, and names the subscriptions that cause them.
public nonisolated enum HouseholdPush {
    /// What a push says, as far as it is looked at.
    nonisolated struct Facts: Equatable, Sendable {
        /// What kind of change it reports.
        nonisolated enum Change: Equatable, Sendable {
            /// Something in a database.
            case database
            /// Something in a zone.
            case zone(name: String, owner: String)
            /// Anything else.
            case other
        }

        /// What kind of change it reports.
        var change: Change
        /// Which subscription caused it.
        var subscriptionID: String?
        /// Which database it is about.
        var scope: CKDatabase.Scope?
        /// The record id of the account the subscription belongs to, when the push names one.
        var subscriptionOwner: String?
    }

    /// The id of the subscription on one's own shelf: a fixed beginning and the zone's 32 digits. A name
    /// that is no shelf's gives an id no push is ever taken for.
    public static func ownSubscriptionID(forShelf shelf: String) -> String {
        HouseholdCloudLimits.ownSubscriptionPrefix + digits(of: shelf, prefix: HouseholdCloudLimits.shelfPrefix)
    }

    /// The id of the subscription on one's own drawer. As ``ownSubscriptionID(forShelf:)``.
    public static func drawerSubscriptionID(forDrawer drawer: String) -> String {
        HouseholdCloudLimits.drawerSubscriptionPrefix + digits(of: drawer, prefix: HouseholdCloudLimits.drawerPrefix)
    }

    /// Whether a push is the household's.
    ///
    /// - Parameters:
    ///   - userInfo: The push as iOS hands it over.
    ///   - ownZones: The names of this person's own zones, or `nil` when they are not known: then only
    ///     the subscription on what others share counts.
    ///   - accountRecordName: The record id of the account signed in now, or `nil` when it is not known:
    ///     then a push that names an account is not taken for ours.
    public static func isOurs(_ userInfo: [AnyHashable: Any], ownZones: HouseholdOwnZoneNames?, accountRecordName: String?) -> Bool {
        guard let notification = CKNotification(fromRemoteNotificationDictionary: userInfo) else { return false }
        return isOurs(facts(of: notification), ownZones: ownZones, accountRecordName: accountRecordName)
    }

    /// The decision, on plain values.
    static func isOurs(_ facts: Facts, ownZones: HouseholdOwnZoneNames?, accountRecordName: String?) -> Bool {
        if let owner = facts.subscriptionOwner, owner != accountRecordName { return false }
        switch facts.change {
        case .database:
            return facts.scope == .shared && facts.subscriptionID == HouseholdCloudLimits.sharedSubscription
        case .zone(let name, let owner):
            guard facts.scope == .private, let ownZones, let id = facts.subscriptionID,
                  owner == CKCurrentUserDefaultName || owner == accountRecordName else { return false }
            return isOwnZone(name, heardThrough: id, of: ownZones)
        case .other:
            return false
        }
    }

    /// Whether a zone is one of the two listened to, and the subscription the one that belongs to it.
    private static func isOwnZone(_ name: String, heardThrough id: String, of own: HouseholdOwnZoneNames) -> Bool {
        if name == own.drawer, HouseholdCloudLimits.isZoneName(name, prefix: HouseholdCloudLimits.drawerPrefix) {
            return id == drawerSubscriptionID(forDrawer: name)
        }
        guard name == own.shelf || own.movedShelves.contains(name),
              HouseholdCloudLimits.isZoneName(name, prefix: HouseholdCloudLimits.shelfPrefix) else { return false }
        return id == ownSubscriptionID(forShelf: name)
    }

    /// Reads a push, and nothing else of it.
    static func facts(of notification: CKNotification) -> Facts {
        var facts = Facts(change: .other, subscriptionID: notification.subscriptionID,
                          subscriptionOwner: notification.subscriptionOwnerUserRecordID?.recordName)
        if let database = notification as? CKDatabaseNotification {
            facts.change = .database
            facts.scope = database.databaseScope
        } else if let zone = notification as? CKRecordZoneNotification, let id = zone.recordZoneID {
            facts.change = .zone(name: id.zoneName, owner: id.ownerName)
            facts.scope = zone.databaseScope
        }
        return facts
    }

    private static func digits(of name: String, prefix: String) -> String {
        guard HouseholdCloudLimits.isZoneName(name, prefix: prefix) else { return "" }
        return String(name.dropFirst(prefix.count))
    }
}
