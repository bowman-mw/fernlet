import FernletDomainModel
import Foundation

/// Which slots today's tray on the Food panel shows, and which of today's meals sit in each (game-feel
/// item 6, approved by the owner 2026-12-02: "Approve with my picks", review page `Rg2AnDCS4BJo8h9ULevfxu`).
///
/// Breakfast, Lunch, Dinner and Snack always show, in that order. Pre-workout and Post-workout show
/// only when a meal of that type is logged today or was logged in the last 14 days (question 6, pick A),
/// so a person who never eats around training never sees two empty slots. A slot's meals keep the
/// day's own order, so the front picture of a stack is the first meal logged to it. Display only:
/// nothing here is stored.
nonisolated struct FoodTraySlots: Equatable {
    /// One slot: a meal type and today's meals of that type, in the day's order (empty for a dotted slot).
    struct Slot: Identifiable, Equatable {
        let type: MealType
        let meals: [Meal]

        var id: MealType { type }

        /// Whether nothing is logged to this slot today (it draws dotted, and a tap logs to it).
        var isEmpty: Bool { meals.isEmpty }

        /// The slot's UI-test identifier: `food.tray.` and the type's frozen raw value, lowercased with
        /// no spaces (`food.tray.lunch`, `food.tray.pre-workout`).
        var accessibilityIdentifier: String {
            "food.tray." + type.rawValue.lowercased().replacingOccurrences(of: " ", with: "")
        }
    }

    /// The four slots every day shows, in the tray's order.
    static let everyDayTypes: [MealType] = [.breakfast, .lunch, .dinner, .snack]
    /// The two slots that show only when they are in use, after the four.
    static let workoutTypes: [MealType] = [.preWorkout, .postWorkout]
    /// How far back a logged workout meal keeps its slot on the tray (question 6: "the last 14 days").
    static let workoutLookbackDays = 14

    /// The slots in the order the tray draws them.
    let slots: [Slot]

    /// - Parameters:
    ///   - todayMeals: Today's meals (`store.day.meals`), in the day's order.
    ///   - recentMeals: The store's recent meals window (the last 50 logged, any day), read only for
    ///     whether a workout type was used lately.
    ///   - now: The current time; a recent meal logged on or after `now` minus 14 days counts.
    ///   - calendar: The calendar the 14 days are counted in.
    init(todayMeals: [Meal], recentMeals: [Meal], now: Date, calendar: Calendar = .current) {
        let cutoff = calendar.date(byAdding: .day, value: -Self.workoutLookbackDays, to: now) ?? now
        assert(cutoff <= now, "the lookback runs backwards from now")
        let usedLately = Set(recentMeals.prefix(200).filter { $0.loggedAt >= cutoff }.map(\.mealType))
        let workoutTypes = Self.workoutTypes.filter { type in
            usedLately.contains(type) || todayMeals.contains { $0.mealType == type }
        }
        slots = (Self.everyDayTypes + workoutTypes).map { type in
            Slot(type: type, meals: Self.meals(of: type, in: todayMeals))
        }
    }

    /// Whether today has no meals at all (the tray then shows today's "Nothing yet" line under the slots).
    var isDayEmpty: Bool { slots.allSatisfy(\.isEmpty) }

    /// The meals of `type` in `meals`, in their own order. The slot sheet reads its live list through
    /// this, so it and the tray always agree on what a slot holds.
    static func meals(of type: MealType, in meals: [Meal]) -> [Meal] {
        meals.filter { $0.mealType == type }
    }
}
