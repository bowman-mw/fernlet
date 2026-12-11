// SyncDeviceKey.swift
// CloudKitSync
//
// This install's random sync device key, shared by the per-device row stores: the day rows (G9-1,
// `DayRecordRepository`) and the book item rows (two devices, Step 2, `BookItemRepository`). Every row
// a device writes carries it, so two devices never write the same CloudKit record and a reader can
// tell this device's own row from the other's. One key for both stores: they were minted in one place
// before the book item rows existed, and an install is one device whichever row it writes.
//
// The defaults key stays a LITERAL at each call site below (the persisted-surface discovery wall's
// house rule, `PersistedSurfaceWipeBoundaryTests`: no generic defaults setter), and Delete everything
// clears it through `DayRecordRepository.deleteAll()` inside `purgeAllPersistedData`.

import Foundation

/// This install's random sync device key, kept in the store's device-local defaults under the
/// FROZEN key `fernlet.sync.dayRowDeviceKey` (the name predates the book item rows; it is a token, so
/// it does not change).
///
/// A random UUID string minted on the first row WRITE, never on a read (an install that has written
/// nothing has no rows to call its own), never synced, never the proximity identity or a hardware
/// id. MainActor-isolated by the module default, like the repositories that call it.
enum SyncDeviceKey {
    /// The stored key, or nil when this install has not written a row since it was installed or
    /// wiped. Never mints: readers use this.
    static func stored(in defaults: any StoreLocalDefaults) -> String? {
        guard let data = defaults.data(forKey: "fernlet.sync.dayRowDeviceKey"),
              let stored = String(data: data, encoding: .utf8), !stored.isEmpty else {
            return nil
        }
        return stored
    }

    /// The stored key, or a fresh one minted and kept now. Writers only.
    static func forWriting(in defaults: any StoreLocalDefaults) -> String {
        if let stored = stored(in: defaults) { return stored }
        let minted = UUID().uuidString
        defaults.set(Data(minted.utf8), forKey: "fernlet.sync.dayRowDeviceKey")
        return minted
    }

    /// Forgets the key, so the next write mints a fresh one. Delete everything only.
    static func forget(in defaults: any StoreLocalDefaults) {
        defaults.removeObject(forKey: "fernlet.sync.dayRowDeviceKey")
    }
}
