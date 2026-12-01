//
//  StoragePreferenceToggle.swift
//  Fernlet
//
//  The iCloud switches' save: reload the Core Data stack first, then record only what the switch
//  changed. State-map risk `storage-preferences-blob#1` (2026-11-30): the switches used to snapshot
//  the whole record, await a reload that can take seconds, then write the snapshot back over the
//  record — dropping any other write made meanwhile (a Sealed backup "catch-up owed" flag, a Health
//  switch).
//

import FernletFoundation

/// Applies one storage switch around the Core Data reload it needs.
///
/// The reload is configured from the record as it stands now with `change` applied, and once it has
/// landed `change` alone is applied to the record as it stands THEN — never a whole-record copy taken
/// before the await. A failed reload writes nothing.
@MainActor
enum StoragePreferenceToggle {
    /// Reloads with `change` applied to the current record, then applies `change` to the record.
    ///
    /// - Parameters:
    ///   - change: The fields this switch sets; applied twice (to the reload's copy, then to the
    ///     record), so it must only assign values, never read-modify-write.
    ///   - store: The app's one storage-preferences store.
    ///   - reload: The Core Data reload for the changed record.
    /// - Throws: The reload's error, with nothing written.
    static func apply(
        _ change: (inout StoragePreferences) -> Void,
        to store: StoragePreferencesStore,
        reload: (StoragePreferences) async throws -> Void
    ) async throws {
        var target = store.preferences
        change(&target)
        try await reload(target)
        store.update(change)
    }
}
