//
//  MealLogToastRouting.swift
//  Fernlet
//
//  How a food surface hands the meals it just logged to the host's meal-logged toast
//  (`ContentView.showMealLogNotification`), and how a cooking cover holds its meal until it has gone.
//
//  The sounds-and-haptics investigation (2026-10-20, item B1) found six logging paths that confirmed
//  nothing: cooking mode's "Log this meal", the recipe editor's "Log & save", the meal planner's Log
//  pill, the import screen's "already saved" recipe, and Home's forgotten-favorite and nutrient
//  "add it" chips. No toast, no Undo, and nothing for VoiceOver to say. The owner's call the same day:
//  "meal toasts should be added". Every one of them now reports here.
//
//  One of them can log to a day that is not today: a cook that began before midnight logs to the day
//  it began. So the report carries the day, and the toast undoes the meals from the day they went to.
//
//  A log can also land with something to read beside it: the meal sheet keeps a meal whose photo
//  couldn't be sealed, and says so (B9). The report carries that too, and the toast plays `caveat` in
//  place of its `done`. The sheet used to play its own `caveat` right after the toast's `done`: two
//  notification haptics in one instant, felt as a blur rather than as what happened.
//

import FernletDomainModel
import SwiftUI

/// The meals one log put in one day.
struct MealLogDay: Equatable {
    /// The day, as the app names its days.
    let dayKey: String
    /// The meals, in the order they were logged.
    let meals: [Meal]
}

/// The host's meal-logged toast, as the food surfaces that report to it see it.
///
/// Call it with the meals a log just committed. `onMealsLogged([meal])` is a log to today, the common
/// case and every call site that predates back-dated logs. `onMealsLogged([meal], loggedTo: dayKey)` is a
/// log filed on a named day: a cooking run that began before midnight. The day travels to the toast so
/// its Undo removes the meals from the day they went to, and so the toast never passes a meal on another
/// day off as today's.
///
/// `onLogged(meals, landedWithCaveat: true)` is a log to today that kept something the person needs to
/// read beside it: the meal sheet's photo that couldn't be sealed. The toast then lands with `caveat`
/// instead of `done`, so the log is felt once, as what it was.
///
/// A value, not a bare closure, so the calls read as what they are and ``none`` can stand in at a
/// construction site with no toast host.
struct MealLogReporter {
    /// The same for one log whose meals went to more than one day (a household's dishes, step 3b).
    private let reportDays: ([MealLogDay]) -> Void
    /// Hands the meals, the day they were logged to (`nil` = today), and whether they landed with a
    /// caveat, to the toast.
    private let report: ([Meal], String?, Bool) -> Void

    /// Creates a reporter around the host's presenter.
    ///
    /// - Parameter report: Receives the logged meals, their day key (`nil` for today), and whether
    ///   they landed with something the person needs to read beside them.
    /// - Parameter days: Receives one log whose meals went to more than one day; without it each day is reported by itself.
    init(report: @escaping ([Meal], String?, Bool) -> Void, days: (([MealLogDay]) -> Void)? = nil) {
        self.report = report
        // R2: a log of a few days at most.
        reportDays = days ?? { $0.forEach { report($0.meals, $0.dayKey, false) } }
    }

    /// Reports one log whose meals went to these days: one strip, and one Undo that takes back all of them. With one day it is
    /// the report it always was.
    func callAsFunction(days: [MealLogDay]) {
        let days = days.filter { !$0.meals.isEmpty }
        guard let first = days.first else { return }
        if days.count == 1 { report(first.meals, first.dayKey, false) } else { reportDays(days) }
    }

    /// A reporter that reports nowhere: the default for a view built outside a toast host.
    static let none = MealLogReporter { _, _, _ in }

    /// Reports meals logged to today.
    func callAsFunction(_ meals: [Meal]) {
        report(meals, nil, false)
    }

    /// Reports meals logged to `dayKey`, which may be a day other than today, and whether they landed
    /// with a caveat.
    func callAsFunction(_ meals: [Meal], loggedTo dayKey: String, landedWithCaveat: Bool = false) {
        report(meals, dayKey, landedWithCaveat)
    }

    /// Reports meals logged to today that landed with a caveat when `landedWithCaveat` is true: the log
    /// stands, and the reporting surface shows a line about what didn't (the meal sheet's photo that
    /// couldn't be sealed). The toast then plays `caveat` in place of its `done`, so the surface plays
    /// nothing of its own.
    func callAsFunction(_ meals: [Meal], landedWithCaveat: Bool) {
        report(meals, nil, landedWithCaveat)
    }

    /// This reporter, followed by `after` once the meals have been handed on.
    ///
    /// The recipe book uses it to close itself when it is a sheet: the toast overlays the tab pages,
    /// so a sheet left standing would hide it, and its Undo, from the person who just logged.
    func then(_ after: @escaping () -> Void) -> MealLogReporter {
        MealLogReporter(report: { meals, dayKey, landedWithCaveat in
            report(meals, dayKey, landedWithCaveat)
            after()
        }, days: { days in
            reportDays(days)
            after()
        })
    }

    /// This reporter, with `before` handed the meals and their day key (`nil` for today) first.
    ///
    /// Log meal uses it to seal the Bodybuilding goal's Free meal tag for exactly the meals it logged,
    /// on the day they landed, before the toast reports them (`bb-free`).
    func first(_ before: @escaping ([Meal], String?) -> Void) -> MealLogReporter {
        MealLogReporter(report: { meals, dayKey, landedWithCaveat in
            before(meals, dayKey)
            report(meals, dayKey, landedWithCaveat)
        }, days: { days in
            days.forEach { before($0.meals, $0.dayKey) }
            reportDays(days)
        })
    }

    /// This reporter, with a report for "today" (`nil`) passed on as a report for `dayKey`.
    ///
    /// Log meal opened for another day (Journal's Edit day) logs every meal to that day while its own
    /// reporting calls still say "today"; this names the real day once, outermost, so every `first`
    /// beneath it, and the host, hear where the meals went. A `nil` `dayKey` is this reporter as it is.
    func loggedTo(_ dayKey: String?) -> MealLogReporter {
        guard let dayKey else { return self }
        return MealLogReporter(report: { meals, reportedDay, landedWithCaveat in
            report(meals, reportedDay ?? dayKey, landedWithCaveat)
        }, days: reportDays)
    }

    /// A reporter that keeps what it is handed in `held`, for a sheet that opens one editor after another
    /// (``HeldMealLogs``). The map's note of where the meals were logged is made at once: it wants a meal
    /// logged just now, and the sheet may be open for minutes more.
    static func holding(in held: Binding<HeldMealLogs>, store: FernletStore) -> MealLogReporter {
        MealLogReporter { meals, dayKey, landedWithCaveat in
            store.noteMealsLoggedHere(meals, loggedTo: dayKey)
            held.wrappedValue.hold(meals, loggedTo: dayKey ?? store.todayKey, landedWithCaveat: landedWithCaveat)
        }
    }
}

/// The meals logged inside a sheet that opens one editor after another, held until the whole sheet has gone.
///
/// The import of several recipes (a share's list, a dish's parts) opens an editor for each, and each has
/// "Log & save". Raised from inside, the toast spent its window behind the next editor, Undo and all, and
/// the next log replaced it unseen; a recipe book that is itself a sheet was told to close with the recipes
/// still to come. So the sheet's presenter holds what was logged and releases it from
/// the sheet's `onDismiss`: one toast, whose Undo takes back every meal in it.
///
/// A plain value in the presenter's `@State`, written by ``MealLogReporter/holding(in:store:)``. A sheet
/// closed without a log releases nothing.
struct HeldMealLogs {
    /// The meals logged to one day, in the order they were logged.
    private struct DayLogs {
        let dayKey: String
        var meals: [Meal]
        var landedWithCaveat: Bool
    }

    /// The logs held, by day, the latest day last: two days only when midnight passed inside the sheet.
    private var days: [DayLogs] = []

    /// Holds what an editor logged beside what it already holds.
    mutating func hold(_ meals: [Meal], loggedTo dayKey: String, landedWithCaveat: Bool = false) {
        guard !meals.isEmpty else { return }
        if let index = days.firstIndex(where: { $0.dayKey == dayKey }) {
            days[index].meals += meals
            days[index].landedWithCaveat = days[index].landedWithCaveat || landedWithCaveat
        } else {
            days.append(DayLogs(dayKey: dayKey, meals: meals, landedWithCaveat: landedWithCaveat))
        }
    }

    /// Hands the held meals to `reporter`, one report a day, then forgets them, so a second dismissal
    /// cannot confirm them twice. Holding nothing reports nothing.
    ///
    /// - Returns: Whether any meal was reported: the toast then speaks for the sheet, and a host that
    ///   has an "added" line of its own leaves it unspoken.
    @discardableResult
    mutating func release(to reporter: MealLogReporter) -> Bool {
        let released = days
        days = []
        // R2: bounded by the days a sheet was open across.
        for day in released {
            reporter(day.meals, loggedTo: day.dayKey, landedWithCaveat: day.landedWithCaveat)
        }
        return !released.isEmpty
    }
}

/// The meal a cooking cover logged, held until the cover has finished leaving.
///
/// Cooking mode is a full-screen cover, and the meal-logged toast overlays the tab pages beneath it.
/// Raised the moment "Log this meal" is tapped, the toast would spend the start of its window behind the
/// closing cover, and its announcement would race the cover's own dismissal. So the cover's owner holds
/// what the finish screen logged and releases it from the cover's `onDismiss`, once the cover is gone.
///
/// A plain value in the owner's `@State`: ``hold(_:loggedTo:)`` from the cover's log callback,
/// ``release(to:)`` from its `onDismiss`. A cover closed without logging releases nothing.
struct CookedMealHandoff {
    /// The meal the finish screen logged, if it logged one and it has not been released yet.
    private var meal: Meal?
    /// The day key `meal` was logged to: the day the cook began.
    private var dayKey = ""

    /// Holds what the finish screen logged, replacing anything held before.
    ///
    /// - Parameters:
    ///   - meal: The logged meal, or `nil` when the recipe built none (nothing was logged, so nothing
    ///     is confirmed).
    ///   - dayKey: The day the meal was logged to.
    mutating func hold(_ meal: Meal?, loggedTo dayKey: String) {
        self.meal = meal
        self.dayKey = dayKey
    }

    /// Hands the held meal to `reporter` with its day, then forgets it, so a second dismissal cannot
    /// confirm the same meal twice. Holding nothing reports nothing.
    mutating func release(to reporter: MealLogReporter) {
        guard let meal else { return }
        self.meal = nil
        reporter([meal], loggedTo: dayKey)
    }
}

extension EnvironmentValues {
    /// The host's meal-logged toast, for a page far from the root that logs a meal now and then: the household's table under
    /// Settings (step 3b). The app's root sets it; `nil` without a host, and then nothing is reported.
    @Entry var mealLogReporter: MealLogReporter?
}
