import FernletDomainModel
import Foundation

/// One of a person's usuals for a meal cell on Log meal: a meal they have logged there at least twice.
nonisolated struct MealUsual: Identifiable, Equatable {
    /// The newest logged copy of the meal: what a tap logs again, as it was last time.
    let meal: Meal
    /// How many times a meal of this name was logged in the cell, among the meals read.
    let count: Int
    /// The meal's folded name (``MealUsuals/foldedName(_:)``): what groups its logs, and what
    /// "Don't show here" remembers.
    let key: String

    /// One usual per folded name.
    var id: String { key }
}

/// A meal the person took off the usuals ("Don't show here") that is still among the meals read, so it has
/// a name to show and something to bring back.
nonisolated struct HiddenMealUsual: Identifiable, Equatable {
    /// The newest logged copy: its name is the newest spelling.
    let meal: Meal
    /// The hidden folded name (``MealUsuals/foldedName(_:)``).
    let key: String

    /// One entry per hidden name.
    var id: String { key }
}

/// The usuals of every meal cell, worked out once when Log meal opens (and again after "Don't show
/// here" and "Show again"). The sheet reads a cell's row from it while the person types, so nothing is ranked or
/// written on a keystroke.
nonisolated struct MealUsualsBoard: Equatable {
    /// Each cell's row, most-logged first. A cell with no usuals has no entry.
    private var rows: [MealType: [MealUsual]]
    /// The meals taken off every cell, by name: what "Hidden meals" counts and lists.
    let hidden: [HiddenMealUsual]

    /// - Parameters:
    ///   - rows: Each cell's usuals, in display order.
    ///   - hidden: The meals taken off the rows, in display order.
    init(rows: [MealType: [MealUsual]] = [:], hidden: [HiddenMealUsual] = []) {
        self.rows = rows.filter { !$0.value.isEmpty }
        self.hidden = hidden
    }

    /// The usuals for `type`, in display order; empty when the cell has none.
    func usuals(for type: MealType) -> [MealUsual] {
        rows[type] ?? []
    }

    /// Whether no cell has a usual (there may still be hidden ones).
    var isEmpty: Bool { rows.isEmpty }
}

/// The ranking behind Log meal's usuals row (owner, 2026-12-02): pure, with no view and no store.
///
/// A meal is a usual of a cell once it has been logged there twice, among the meals handed in (the
/// caller passes today's meals and the store's newest 50). Most-logged first; the newest wins a tie.
/// Names are matched folded, as Recent's dedupe folds them, so "Greek Yogurt" and "greek yogurt " are
/// one usual.
nonisolated enum MealUsuals {
    /// The most usuals a cell shows: two rows of five.
    static let limit = 10
    /// How many logs in a cell make a meal a usual there.
    static let minimumLogs = 2
    /// The most meals one ranking reads (the bound on its loop): today's meals and the store's 50
    /// recent ones fit several times over.
    static let maxMealsRead = 400

    /// `name` as usuals compare it: trimmed, then case- and diacritic-folded with no locale (this is
    /// matching, not display). The same fold as `FernletStore.dedupedRecentMeals(from:limit:)`.
    static func foldedName(_ name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The usuals for one meal cell.
    ///
    /// - Parameters:
    ///   - meals: The logged meals to read, in any order. A meal handed in twice (today's meals are
    ///     also among the recent ones) counts once, by its id.
    ///   - type: The cell. Only meals filed under it count.
    ///   - hidden: Folded names the person took off the row ("Don't show here").
    ///   - preferred: Folded names to put first, in their ranked order (a later "logged here"
    ///     ordering). Nothing is added or dropped by it.
    ///   - limit: The most usuals to return.
    /// - Returns: Up to `limit` usuals: `preferred` ones first, then by count, then by newest log.
    static func rank(
        meals: [Meal],
        for type: MealType,
        hidden: Set<String>,
        preferred: Set<String> = [],
        limit: Int = MealUsuals.limit
    ) -> [MealUsual] {
        guard limit > 0, !meals.isEmpty else { return [] }
        let ranked = groups(of: meals, in: type, hidden: hidden)
            .filter { $0.count >= minimumLogs }
            .sorted(by: precedes)
        guard !preferred.isEmpty else { return Array(ranked.prefix(limit)) }
        // A stable split: each half keeps its ranked order.
        let front = ranked.filter { preferred.contains($0.key) }
        let rest = ranked.filter { !preferred.contains($0.key) }
        return Array((front + rest).prefix(limit))
    }

    /// Every cell's usuals at once: what Log meal holds while it is open.
    ///
    /// - Parameters:
    ///   - meals: The logged meals to read (see ``rank(meals:for:hidden:preferred:limit:)``).
    ///   - hidden: Folded names the person took off the row.
    ///   - preferred: Folded names to put first in every cell.
    static func board(meals: [Meal], hidden: Set<String>, preferred: Set<String> = []) -> MealUsualsBoard {
        guard !meals.isEmpty else { return MealUsualsBoard() }
        var rows: [MealType: [MealUsual]] = [:]
        for type in MealType.allCases {
            rows[type] = rank(meals: meals, for: type, hidden: hidden, preferred: preferred)
        }
        return MealUsualsBoard(rows: rows, hidden: hiddenMeals(in: meals, hidden: hidden))
    }

    /// The hidden names that still have a meal behind them, each with its newest copy, by name. A hidden
    /// name no meal has any more is left out: there is nothing to show and nothing to bring back.
    ///
    /// - Parameters:
    ///   - meals: The meals the usuals are read from. Bounded by ``maxMealsRead``.
    ///   - hidden: Folded names the person took off the row.
    static func hiddenMeals(in meals: [Meal], hidden: Set<String>) -> [HiddenMealUsual] {
        guard !hidden.isEmpty else { return [] }
        var newest: [String: Meal] = [:]
        for meal in meals.prefix(maxMealsRead) where meal.unknownMealTypeToken == nil {
            let key = foldedName(meal.name)
            guard hidden.contains(key) else { continue }
            if let known = newest[key], known.loggedAt >= meal.loggedAt { continue }
            newest[key] = meal
        }
        return newest.map { HiddenMealUsual(meal: $0.value, key: $0.key) }.sorted { $0.key < $1.key }
    }

    /// The meals filed under `type`, grouped by folded name: each group's newest copy and its count.
    /// Bounded by ``maxMealsRead``.
    private static func groups(of meals: [Meal], in type: MealType, hidden: Set<String>) -> [MealUsual] {
        var seen = Set<UUID>()
        var groups: [String: MealUsual] = [:]
        for meal in meals.prefix(maxMealsRead) where meal.mealType == type {
            // A slot this build could not read is parked under a stand-in type: it is no cell's meal.
            guard meal.unknownMealTypeToken == nil, seen.insert(meal.id).inserted else { continue }
            let key = foldedName(meal.name)
            guard !key.isEmpty, !hidden.contains(key) else { continue }
            guard let group = groups[key] else {
                groups[key] = MealUsual(meal: meal, count: 1, key: key)
                continue
            }
            let newest = meal.loggedAt > group.meal.loggedAt ? meal : group.meal
            groups[key] = MealUsual(meal: newest, count: group.count + 1, key: key)
        }
        return Array(groups.values)
    }

    /// The row's order: more logs first, then the newer log, then the name (so two runs agree).
    private static func precedes(_ lhs: MealUsual, _ rhs: MealUsual) -> Bool {
        if lhs.count != rhs.count { return lhs.count > rhs.count }
        if lhs.meal.loggedAt != rhs.meal.loggedAt { return lhs.meal.loggedAt > rhs.meal.loggedAt }
        return lhs.key < rhs.key
    }
}
