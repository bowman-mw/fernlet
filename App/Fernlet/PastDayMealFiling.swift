//
//  PastDayMealFiling.swift
//  Fernlet
//
//  How Log meal files a meal on a day that is not today: Journal › a day › Edit day opens the full
//  Log meal sheet for that day (owner, 2026-11-30). Two things a log to today takes from the clock
//  are wrong for another day, so they come from the meal's slot instead:
//
//  - the time: a meal logged to last Tuesday was stamped "now" (today's date, today's hour). It is
//    filed at its slot's time on that day: breakfast 8:00, lunch 12:30, snack 15:00, dinner 18:30
//    (the owner's four); pre-workout 16:00 and post-workout 17:30 sit either side of an
//    afternoon session.
//  - the slot: "Auto" reads a slot word in what was typed ("dinner", "lunch") and otherwise
//    guesses from the hour right now, which says nothing about another day. On another day Auto
//    keeps the word and, without one, asks for a pick instead of guessing.
//

import DiaryStore
import FernletDomainModel
import FernletFoundation
import FernletScoring
import Foundation

/// The slot rules for a meal logged to a day other than today (see the file note).
enum PastDayMealFiling {
    /// The clock time a meal in `type` is filed at on another day.
    static func clockTime(for type: MealType) -> (hour: Int, minute: Int) {
        switch type {
        case .breakfast: (8, 0)
        case .lunch: (12, 30)
        case .snack: (15, 0)
        case .preWorkout: (16, 0)
        case .postWorkout: (17, 30)
        case .dinner: (18, 30)
        }
    }

    /// The moment a meal in `type` is filed at on `dayKey`, or nil when the key is not a day.
    static func loggedAt(for type: MealType, onDayKey dayKey: String, calendar: Calendar = .current) -> Date? {
        guard let day = FernletDate.date(fromDayKey: dayKey) else { return nil }
        let time = clockTime(for: type)
        return calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day)
    }

    /// The slot a word in `description` names, or nil when Auto would fall back on the clock.
    ///
    /// Asked of `MealParser.classifyMealType` itself, at a morning and an evening hour: a slot word
    /// gives the same answer at both, the clock never does (8:00 is breakfast, 20:00 dinner). So this
    /// follows whatever words the parser reads as a slot, without a second list to keep in step.
    static func slotWordMealType(in description: String) -> MealType? {
        let morning = MealParser.classifyMealType(description, hour: 8)
        let evening = MealParser.classifyMealType(description, hour: 20)
        return morning == evening ? morning : nil
    }
}

extension FernletStore {
    /// Files `meals`, already logged to `dayKey`, at their slots' times on that day
    /// (``PastDayMealFiling/clockTime(for:)``). Today's meals keep the moment they were logged.
    ///
    /// - Returns: Whether the day was written (a past day's repository write can fail, R7). True for
    ///   today, where nothing changes.
    @discardableResult
    func fileAtMealTimes(_ meals: [Meal], on dayKey: String) -> Bool {
        guard dayKey != todayKey, meals.isEmpty == false else { return true }
        let ids = Set(meals.prefix(Self.maxMealsFiledAtOnce).map(\.id))
        let written = diary.mutateDay(date: dayKey) { day in
            for index in day.meals.indices where ids.contains(day.meals[index].id) {
                let type = day.meals[index].mealType
                if let stamp = PastDayMealFiling.loggedAt(for: type, onDayKey: dayKey) {
                    day.meals[index].loggedAt = stamp
                }
            }
        }
        if !written {
            FernletAuditLog.log("diary.pastDayWriteFailed", context: ["op": "fileAtMealTimes", "dayKey": dayKey])
        }
        return written
    }

    /// Bounds one filing pass (Power of 10 rule 2): one log never commits more meals than this.
    private static let maxMealsFiledAtOnce = 50
}
