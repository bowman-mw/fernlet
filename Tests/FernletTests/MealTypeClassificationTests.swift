// MealTypeClassificationTests.swift
// FernletTests
//
// Food search review finding F13 (owner's decision, 2026-11-30): `MealParser.classifyMealType` checked its
// keywords before the hour, and food words counted as keywords, so "sandwich" filed a meal as Lunch at 10 pm and
// "pancake", "waffle" and "oatmeal" as Breakfast at any hour. Only the slot words override the clock now
// (breakfast, lunch, dinner or supper, snack, and the pre-workout and post-workout phrases); with none of them the
// hour table decides, unchanged: before 10 breakfast, before 14 lunch, before 17 snack, otherwise dinner.

import Foundation
import Testing
import FernletDomainModel
import FernletScoring

@MainActor
struct MealTypeClassificationTests {
    /// The hour the classifier is handed for a fixed clock time on 2026-11-30: read off the device's calendar from
    /// a date built on that calendar, the way the function's own default reads it off `.now`.
    private static func fixedHour(_ hour: Int, minute: Int = 0) throws -> Int {
        let calendar = Calendar.current
        let parts = DateComponents(year: 2026, month: 11, day: 30, hour: hour, minute: minute)
        let date = try #require(calendar.date(from: parts))
        return calendar.component(.hour, from: date)
    }

    /// The hour table on its own, as a description with no words reads it.
    private static func slotByTheClock(_ hour: Int) -> MealType {
        if hour < 10 { return .breakfast }
        if hour < 14 { return .lunch }
        if hour < 17 { return .snack }
        return .dinner
    }

    // MARK: Slot words

    /// A slot word wins at every hour of the day, whatever food is named beside it.
    @Test func slotWordsWinAtAnyHour() {
        let cases: [(text: String, slot: MealType)] = [
            ("breakfast burrito", .breakfast),
            ("Late LUNCH at my desk", .lunch),
            ("dinner leftovers", .dinner),
            ("sunday supper", .dinner),
            ("afternoon snack", .snack),
            ("pancakes for dinner", .dinner),
            ("sandwich as a snack", .snack),
            ("oatmeal for lunch", .lunch)
        ]
        // Bounded: 24 hours by 8 cases.
        for hour in 0..<24 {
            for item in cases {
                #expect(MealParser.classifyMealType(item.text, hour: hour) == item.slot,
                        "\"\(item.text)\" at hour \(hour)")
            }
        }
    }

    /// The pre-workout and post-workout phrases still pick their slots at every hour.
    @Test func workoutPhrasesAreUnchanged() {
        let cases: [(text: String, slot: MealType)] = [
            ("pre-workout shake", .preWorkout),
            ("banana before gym", .preWorkout),
            ("toast before lifting", .preWorkout),
            ("post-workout shake", .postWorkout),
            ("protein bar after gym", .postWorkout),
            ("eggs after lifting", .postWorkout)
        ]
        // Bounded: 24 hours by 6 cases.
        for hour in 0..<24 {
            for item in cases {
                #expect(MealParser.classifyMealType(item.text, hour: hour) == item.slot,
                        "\"\(item.text)\" at hour \(hour)")
            }
        }
    }

    // MARK: Food words

    /// The finding's own examples: a sandwich at 10 pm is dinner, pancakes at 1 pm are lunch, and oatmeal at 8 am
    /// is breakfast because of the hour, not the word.
    @Test func foodWordsFollowTheClock() throws {
        let eightInTheMorning = try Self.fixedHour(8)
        let oneInTheAfternoon = try Self.fixedHour(13)
        let threeInTheAfternoon = try Self.fixedHour(15)
        let sevenAtNight = try Self.fixedHour(19)
        let tenAtNight = try Self.fixedHour(22)
        let halfPastTenAtNight = try Self.fixedHour(22, minute: 30)

        #expect(MealParser.classifyMealType("sandwich", hour: tenAtNight) == .dinner)
        #expect(MealParser.classifyMealType("turkey sandwich", hour: halfPastTenAtNight) == .dinner)
        #expect(MealParser.classifyMealType("pancakes", hour: oneInTheAfternoon) == .lunch)
        #expect(MealParser.classifyMealType("oatmeal", hour: eightInTheMorning) == .breakfast)
        #expect(MealParser.classifyMealType("oatmeal", hour: threeInTheAfternoon) == .snack)
        #expect(MealParser.classifyMealType("waffles", hour: sevenAtNight) == .dinner)
        #expect(MealParser.classifyMealType("sandwich", hour: eightInTheMorning) == .breakfast)
        #expect(MealParser.classifyMealType("handful of almonds", hour: tenAtNight) == .dinner)
    }

    /// At every hour a food word answers exactly as a description with no words does.
    @Test func foodWordsNeverMoveTheSlot() {
        let foods = ["oatmeal", "pancake", "pancakes", "waffle", "sandwich", "handful of almonds", "Oatmeal Pancakes"]
        // Bounded: 24 hours by 7 descriptions.
        for hour in 0..<24 {
            let byTheClock = MealParser.classifyMealType("", hour: hour)
            for food in foods {
                #expect(MealParser.classifyMealType(food, hour: hour) == byTheClock, "\"\(food)\" at hour \(hour)")
            }
        }
    }

    // MARK: The hour table

    /// The table is the one it was: before 10 breakfast, before 14 lunch, before 17 snack, otherwise dinner.
    @Test func theHourTableIsUnchanged() {
        #expect(MealParser.classifyMealType("", hour: 0) == .breakfast)
        #expect(MealParser.classifyMealType("", hour: 9) == .breakfast)
        #expect(MealParser.classifyMealType("", hour: 10) == .lunch)
        #expect(MealParser.classifyMealType("", hour: 13) == .lunch)
        #expect(MealParser.classifyMealType("", hour: 14) == .snack)
        #expect(MealParser.classifyMealType("", hour: 16) == .snack)
        #expect(MealParser.classifyMealType("", hour: 17) == .dinner)
        #expect(MealParser.classifyMealType("", hour: 23) == .dinner)
        // Bounded: 24 hours.
        for hour in 0..<24 {
            #expect(MealParser.classifyMealType("chicken and rice", hour: hour) == Self.slotByTheClock(hour),
                    "hour \(hour)")
        }
    }
}
