import FernletDomainModel
import Foundation

/// Device-local memory of the meals a person took off Log meal's usuals row ("Don't show here"): their
/// folded names (``MealUsuals/foldedName(_:)``), oldest first.
///
/// Deliberately a `UserDefaults` sidecar in the shape of ``BarcodeServingMemory``, NOT a
/// `FernletSettings` field: it never needs to sync and must not widen the synced blob. The names are
/// food names the person typed, so the delete funnel clears it (``clearAll(defaults:)``). One bounded
/// array under a single key.
nonisolated enum MealUsualsHiddenMemory {
    /// The key (a frozen token).
    static let defaultsKey = "fernlet.mealUsuals.hidden"

    /// R3: one entry per hidden meal, so the list is capped; at the cap the oldest entry is let go
    /// (that meal may show among the usuals again).
    static let maxHiddenNames = 200

    /// The hidden folded names.
    static func hiddenNames(defaults: UserDefaults = .standard) -> Set<String> {
        Set(storedNames(in: defaults))
    }

    /// Hides `foldedName` from the usuals. No-op for an empty name or one already hidden.
    static func hide(_ foldedName: String, defaults: UserDefaults = .standard) {
        guard !foldedName.isEmpty else { return }
        var names = storedNames(in: defaults)
        guard !names.contains(foldedName) else { return }
        names.append(foldedName)
        defaults.set(Array(names.suffix(maxHiddenNames)), forKey: defaultsKey)
    }

    /// Shows `foldedName` among the usuals again ("Show again"). No-op for a name that is not hidden.
    static func show(_ foldedName: String, defaults: UserDefaults = .standard) {
        let names = storedNames(in: defaults)
        guard names.contains(foldedName) else { return }
        defaults.set(names.filter { $0 != foldedName }, forKey: defaultsKey)
    }

    /// Forgets every hidden name. For the store's wipe path (`resetAll`), beside the other
    /// device-local sidecars. A plain `UserDefaults` removal: no failure signal.
    static func clearAll(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: defaultsKey)
    }

    /// What is stored, newest last, never more than the cap.
    private static func storedNames(in defaults: UserDefaults) -> [String] {
        guard let stored = defaults.stringArray(forKey: defaultsKey) else { return [] }
        return Array(stored.suffix(maxHiddenNames))
    }
}

/// Log meal's usuals on the store (owner, 2026-12-02): the meals logged at least twice in a meal cell,
/// read from today's meals and the newest 50 (``MealUsuals``). Nothing new is stored but the names
/// taken off the row. Nothing in a decoy.
extension FernletStore {
    /// Every meal cell's usuals and the hidden ones, for the Log meal sheet to hold while it is open.
    /// Empty in a decoy.
    ///
    /// - Parameters:
    ///   - preferred: Folded names to put first in every cell (a "logged here" order); nothing is
    ///     added or dropped by it.
    ///   - defaults: Where the hidden names are kept (tests pass their own suite).
    func mealUsualsBoard(preferred: Set<String> = [], defaults: UserDefaults = .standard) -> MealUsualsBoard {
        guard !duressSessionActive else { return MealUsualsBoard() }
        return MealUsuals.board(meals: day.meals + recentMeals,
                                hidden: MealUsualsHiddenMemory.hiddenNames(defaults: defaults),
                                preferred: preferred)
    }

    /// "Don't show here": takes `usual` off the usuals row on this iPhone. The meal stays in the log
    /// and in Recent. Does nothing in a decoy.
    ///
    /// - Parameters:
    ///   - usual: The usual to hide, by its folded name.
    ///   - defaults: Where the hidden names are kept (tests pass their own suite).
    func hideMealUsual(_ usual: MealUsual, defaults: UserDefaults = .standard) {
        guard !duressSessionActive else { return }
        MealUsualsHiddenMemory.hide(usual.key, defaults: defaults)
    }

    /// "Show again": brings a hidden usual back to the usuals row on this iPhone. Does nothing in a decoy.
    ///
    /// - Parameters:
    ///   - hidden: The hidden usual, by its folded name.
    ///   - defaults: Where the hidden names are kept (tests pass their own suite).
    func showMealUsual(_ hidden: HiddenMealUsual, defaults: UserDefaults = .standard) {
        guard !duressSessionActive else { return }
        MealUsualsHiddenMemory.show(hidden.key, defaults: defaults)
    }
}
