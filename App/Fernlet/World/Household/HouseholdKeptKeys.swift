// HouseholdKeptKeys.swift
// Fernlet
//
// Whether the keychain holds the household's item, asked without opening the household's store, which would
// make one (household step 2c, plan section 18, "Reinstalled Fernlet keeps its identity"). Fernlet deleted
// and put back has lost its store folder, while the keychain item outlives the app: the device is still in,
// and begins again from its person's shelf, or, when the item cannot be used, is shown "This device needs the
// household's keys" (`o_keys`).
//
// The item's account is `HouseholdKeychainSecrets.account` inside FernletHousehold, a frozen token; a test
// writes through a real store and reads it back here, so the two cannot drift apart.

import FernletFoundation
import FernletHousehold
import Foundation

/// Whether the household's keychain item is there.
nonisolated enum HouseholdKeptKeys {
    /// The keychain item's account (FernletHousehold's frozen `secrets`).
    static let account = "secrets"

    /// Whether the keychain holds the household's item under `service`, readable just now or not: a locked
    /// phone's item is still there.
    static func holdsAnItem(service: String = HouseholdLocalStore.keychainService) -> Bool {
        switch KeychainItem.loadDistinguishingAbsence(account: account, service: service, synchronizable: .local) {
        case .found, .unreadable: true
        case .absent: false
        }
    }
}
