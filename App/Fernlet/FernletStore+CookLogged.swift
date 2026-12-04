//
//  FernletStore+CookLogged.swift
//  Fernlet
//
//  "You logged Chili at 6:40 PM." (owner, 2026-12-03): a dish cooked on one device can already be in the
//  day's food, logged on the person's other device. The cook's "Log this meal" stays either way.
//

import FernletDomainModel
import Foundation

extension FernletStore {
    /// The newest meal that looks like this cook's, already logged: on the day the cook began, at or after
    /// its start, under the recipe's name (``MealUsuals/foldedName(_:)``: trimmed, case and accents aside).
    /// Nil when there is none.
    ///
    /// Only the meal itself is compared, never which device logged it: one logged by hand on this device
    /// answers the same question. A decoy session shows the same meals on Food, so the line is the same there.
    func mealAlreadyLogged(sinceCooking run: CookingRunState) -> Meal? {
        let name = MealUsuals.foldedName(run.recipeName)
        guard !name.isEmpty, !run.startedDayKey.isEmpty else { return nil }
        // A stored day keeps whole seconds, so the cook's start is read as whole seconds too.
        let start = Date(timeIntervalSinceReferenceDate: run.startedAt.timeIntervalSinceReferenceDate.rounded(.down))
        return loadDay(for: run.startedDayKey).meals
            .filter { $0.loggedAt >= start && MealUsuals.foldedName($0.name) == name }
            .max { $0.loggedAt < $1.loggedAt }
    }
}
