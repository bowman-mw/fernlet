import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// Today's tray on the Food panel (game-feel item 6, approved 2026-12-02): which slots show, in what
/// order, and which of today's meals sit in each. Question 6 (pick A): the workout slots show when that
/// type was logged today or in the last 14 days.
struct FoodTraySlotsTests {
    /// A fixed "now" and a UTC Gregorian calendar, so the 14 days never move with the machine's zone.
    private static let now = Date(timeIntervalSince1970: 1_796_000_000)
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    private func meal(_ name: String, _ type: MealType, daysAgo: Int = 0) -> Meal {
        let macros = Macros(protein: 10, carbs: 20, fat: 5)
        let loggedAt = Self.calendar.date(byAdding: .day, value: -daysAgo, to: Self.now) ?? Self.now
        return Meal(name: name, mealType: type, macros: macros, quality: .good, confidence: "high",
                    note: "", source: "manual", loggedAt: loggedAt)
    }

    private func tray(today: [Meal], recent: [Meal] = []) -> FoodTraySlots {
        FoodTraySlots(todayMeals: today, recentMeals: recent, now: Self.now, calendar: Self.calendar)
    }

    /// A day with no meals: the four everyday slots, all empty, in the tray's order.
    @Test func anEmptyDayShowsTheFourDottedSlots() {
        let slots = tray(today: [])
        #expect(slots.slots.map(\.type) == [.breakfast, .lunch, .dinner, .snack])
        #expect(slots.slots.allSatisfy { $0.isEmpty })
        #expect(slots.isDayEmpty)
    }

    /// A second meal of a type stacks in the same slot, in the order logged: the first one is in front.
    @Test func mealsOfOneTypeShareTheirSlotInLoggedOrder() {
        let today = [
            meal("Greek yogurt with berries", .breakfast),
            meal("Chicken rice bowl", .lunch),
            meal("Apple and almonds", .snack),
            meal("Leftover lentil soup", .lunch),
        ]
        let slots = tray(today: today)
        #expect(slots.slots.map(\.type) == [.breakfast, .lunch, .dinner, .snack])
        #expect(slots.slots[1].meals.map(\.name) == ["Chicken rice bowl", "Leftover lentil soup"])
        #expect(slots.slots[2].isEmpty)
        #expect(slots.slots[3].meals.map(\.name) == ["Apple and almonds"])
        #expect(slots.isDayEmpty == false)
    }

    /// A workout meal logged today brings its slot, after the four; the other workout slot stays away.
    @Test func aWorkoutMealTodayAddsItsSlot() {
        let slots = tray(today: [meal("Banana and peanut butter toast", .preWorkout)])
        #expect(slots.slots.map(\.type) == [.breakfast, .lunch, .dinner, .snack, .preWorkout])
        #expect(slots.slots[4].meals.count == 1)
    }

    /// A workout type logged within the last 14 days keeps its slot, empty, on a day without one.
    @Test func aWorkoutTypeUsedInTheLastFourteenDaysShowsEmpty() {
        let recent = [meal("Protein shake", .postWorkout, daysAgo: 14), meal("Oats", .breakfast, daysAgo: 1)]
        let slots = tray(today: [], recent: recent)
        #expect(slots.slots.map(\.type) == [.breakfast, .lunch, .dinner, .snack, .postWorkout])
        #expect(slots.slots[4].isEmpty)
        // A meal from a past day never fills a slot today.
        #expect(slots.slots[0].isEmpty)
    }

    /// Older than 14 days, a workout type no longer holds a slot.
    @Test func aWorkoutTypeLastUsedFifteenDaysAgoDropsOut() {
        let recent = [meal("Protein shake", .postWorkout, daysAgo: 15), meal("Rice cakes", .preWorkout, daysAgo: 30)]
        #expect(tray(today: [], recent: recent).slots.map(\.type) == [.breakfast, .lunch, .dinner, .snack])
    }

    /// Both workout slots, pre before post, whichever was logged first.
    @Test func bothWorkoutSlotsKeepTheirOrder() {
        let recent = [meal("Protein shake", .postWorkout, daysAgo: 2), meal("Banana", .preWorkout, daysAgo: 3)]
        let slots = tray(today: [], recent: recent)
        #expect(slots.slots.map(\.type) == [.breakfast, .lunch, .dinner, .snack, .preWorkout, .postWorkout])
    }

    /// The UI-test identifiers: `food.tray.` and the frozen raw value, lowercased with no spaces.
    @Test func slotIdentifiers() {
        let recent = [meal("Protein shake", .postWorkout), meal("Banana", .preWorkout)]
        let ids = tray(today: [], recent: recent).slots.map(\.accessibilityIdentifier)
        #expect(ids == ["food.tray.breakfast", "food.tray.lunch", "food.tray.dinner", "food.tray.snack",
                        "food.tray.pre-workout", "food.tray.post-workout"])
    }

    /// The slot sheet's live list and the tray read the same filter.
    @Test func theSlotSheetReadsTheSameMeals() {
        let today = [meal("A", .lunch), meal("B", .dinner), meal("C", .lunch)]
        #expect(FoodTraySlots.meals(of: .lunch, in: today).map(\.name) == ["A", "C"])
        #expect(FoodTraySlots.meals(of: .breakfast, in: today).isEmpty)
    }
}
