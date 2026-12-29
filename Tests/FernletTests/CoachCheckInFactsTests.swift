import DiaryStore
@testable import Fernlet
@testable import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing

/// A store that stands on December 20, 2026, with a saved coach.
@MainActor
struct CheckInFactsBench {
    let bench = CoachBookBench(), store: FernletStore, coach: CoachRecord, now: Date
    static let coachID = HandOverSamples.id(1)

    init() throws {
        now = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 12)))
        store = makeTestStore(date: now)
        (store.coachBook, store.coachLinkInbox, store.coachFiles) = (bench.book, bench.inbox, CoachFiles(vault: CoachFileBench().vault()))
        let paired = try bench.pair("Sam")
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: paired.id)
        coach = try bench.book.record(paired.id)
        try #require(store.todayKey == Self.key(20))
    }

    static func key(_ day: Int) -> String { "2026-12-\(day < 10 ? "0" : "")\(day)" }

    func gather(weights: [String: Double] = [:], usesImperial: Bool = true) throws -> CoachCheckInFacts {
        try #require(try CoachCheckInFacts.gather(for: coach, in: store, weights: weights, now: now, usesImperial: usesImperial))
    }

    /// Notes that the coach has one that was about the days up to `day`.
    func noteSent(until day: Int) throws {
        let until = try CheckInSamples.day(day)
        try store.coachBook.noteSent(CheckIn(made: 1, since: until, until: until), id: UUID(), at: now, switches: [.sleep], to: coach.id)
    }

    func eat(_ name: String, _ type: MealType = .lunch, on day: Int, hour: Int = 12, note: String = "") throws {
        let at = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour)))
        store.diary.appendMeal(Meal(name: name, mealType: type, macros: Macros(protein: 12, carbs: 54, fat: 6), calorieSnapshot: 320, quality: .good,
                                    confidence: "high", note: note, source: "typed", loggedAt: at), date: Self.key(day))
    }

    static func workout(_ name: String, _ lines: [String], notes: String = "", minutes: Int? = 40, results: [ExerciseResult]? = nil,
                        cameAlong: [String]? = nil, walkedWith: [String]? = nil) -> Workout {
        Workout(name: name, type: .lower, exercises: lines.joined(separator: "\n"), rpe: nil, notes: notes, duration: minutes, intensity: .moderate,
                exerciseResults: results, cameAlong: cameAlong, walkedWith: walkedWith)
    }

    static func planned(_ lines: String, coach: PlannedWorkoutCoach?, notes: String = "") -> PlannedWorkout {
        PlannedWorkout(name: "Lower body", split: .lower, source: .coach, exercises: lines, notes: notes, duration: 45, coach: coach)
    }
}

/// What Fernlet gathers for a check-in, from a store with made-up days.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachCheckInFactsTests {
    private typealias Bench = CheckInFactsBench

    // MARK: The days

    @Test("The first one is about fourteen days")
    func first() throws {
        let bench = try Bench()
        bench.store.settings.proximityDisplayName = "Alex"
        let facts = try bench.gather()
        #expect(try facts.since == CheckInSamples.day(7) && facts.until == CheckInSamples.day(20) && facts.dayCount == 14)
        #expect(facts.name == "Alex" && facts.savedPlans.isEmpty && facts.savedVideos.isEmpty)
    }

    @Test("The next one begins the day after the last, and never goes back more than fourteen days")
    func next() throws {
        for (last, since, count) in [(17, 18, 3), (19, 20, 1), (1, 7, 14)] {
            let bench = try Bench()
            try bench.noteSent(until: last)
            let facts = try bench.gather()
            #expect(try facts.since == CheckInSamples.day(since) && facts.until == CheckInSamples.day(20) && facts.dayCount == count)
        }
    }

    @Test("Another one on the same day is about that day")
    func sameDay() throws {
        let bench = try Bench()
        try bench.noteSent(until: 20)
        try bench.eat("Soup", on: 20)
        try bench.eat("Bread", on: 19)
        let facts = try bench.gather()
        #expect(try facts.since == CheckInSamples.day(20) && facts.dayCount == 1 && facts.food.map(\.day) == [CheckInSamples.day(20)])
    }

    @Test("In a decoy, during a wipe and with the feature off there is nothing")
    func nothing() throws {
        let bench = try Bench()
        func isNothing() throws -> Bool { try CoachCheckInFacts.gather(for: bench.coach, in: bench.store, weights: [:], now: bench.now) == nil }
        #expect(try !isNothing())
        #expect(try CoachMeetingFeature.$testOverride.withValue(false) { try isNothing() })
        bench.store.duressSessionActive = true
        #expect(try isNothing())
    }

    // MARK: Food, sleep and water

    @Test("The food log goes by day and by the hour, without empty days")
    func food() throws {
        let bench = try Bench()
        try bench.eat("Curry", .dinner, on: 18, hour: 19)
        try bench.eat("Oatmeal", .breakfast, on: 18, hour: 8)
        try bench.eat("Apple", .snack, on: 20, hour: 10)
        try bench.eat("Too long ago", on: 6)
        try bench.eat("\u{0}", on: 19)
        func meal(_ name: String, _ time: CheckIn.FoodDay.Meal.Time) -> CheckIn.FoodDay.Meal { .init(name, time: time, calories: 320, protein: 12, carbs: 54, fat: 6) }
        let days = [CheckIn.FoodDay(day: try CheckInSamples.day(18), meals: [meal("Oatmeal", .breakfast), meal("Curry", .dinner)]),
                    .init(day: try CheckInSamples.day(20), meals: [meal("Apple", .snack)])]
        #expect(try bench.gather().food == days)
    }

    @Test("A meal before or after a workout goes without a time of day")
    func aroundWorkouts() throws {
        let bench = try Bench()
        try bench.eat("Banana", .preWorkout, on: 20, hour: 9)
        try bench.eat("Shake", .postWorkout, on: 20, hour: 11)
        let facts = try bench.gather(), meals = try #require(facts.food.first).meals
        #expect(meals.map(\.name) == ["Banana", "Shake"] && meals.map(\.time) == [nil, nil])
        #expect(try CheckInDraftSamples.read(facts, CoachCheckInChoices()).checkIn.food == facts.food)
    }

    @Test("Typed sleep is an average of the nights there are")
    func typedSleep() throws {
        let bench = try Bench()
        #expect(try bench.gather().sleep == nil)
        bench.store.setSleep(hours: 7, quality: .good, note: "", date: Bench.key(18))
        bench.store.setSleep(hours: 8.5, quality: .good, note: "", date: Bench.key(20))
        bench.store.setSleep(hours: nil, quality: .good, note: "", date: Bench.key(19))
        let facts = try bench.gather()
        #expect(facts.sleep == CheckIn.Sleep(minutes: 465, nights: 2) && !facts.isSleepFromHealth)
    }

    @Test("Sleep from Apple Health is said to be, and one typed night among it is enough not to say so")
    func healthSleep() throws {
        let bench = try Bench()
        bench.store.day.healthContext = HealthDailyContext(body: HealthBodyContext(sleepHours: 7.5))
        var facts = try bench.gather()
        #expect(facts.sleep == CheckIn.Sleep(minutes: 450, nights: 1) && facts.isSleepFromHealth)
        bench.store.day.healthContext = HealthDailyContext(healthKitSleepLogHours: 7.5)
        bench.store.setSleep(hours: 7.5, quality: .good, note: "", date: Bench.key(20))
        #expect(try bench.gather().isSleepFromHealth)
        bench.store.setSleep(hours: 6.5, quality: .good, note: "", date: Bench.key(20))
        facts = try bench.gather()
        #expect(facts.sleep == CheckIn.Sleep(minutes: 390, nights: 1) && !facts.isSleepFromHealth, "what was typed counts")
    }

    @Test("Water is an average of the days with any, in the person's unit")
    func water() throws {
        let bench = try Bench()
        #expect(try bench.gather().water == nil)
        bench.store.settings.bottleOz = 20
        bench.store.setBottleCount(2, date: Bench.key(18))
        bench.store.setBottleCount(3, date: Bench.key(20))
        let ounces = try bench.gather(), metric = try bench.gather(usesImperial: false)
        #expect(try ounces.water == CheckInSamples.amount(50_000, .fluidOunce) && ounces.waterDays == 2)
        #expect(try metric.water == CheckInSamples.amount(1_480_000, .milliliter), "1,478.7 ml, to the nearest ten")
    }

    // MARK: About the person

    @Test("The last weigh-in goes with its day, in pounds or kilograms")
    func weighed() throws {
        let bench = try Bench()
        bench.store.settings.userProfile.weightPounds = 200
        let weights = [Bench.key(12): 80.0, Bench.key(19): 74.5, "2026-12-21": 60]
        let pounds = try bench.gather(weights: weights), kilograms = try bench.gather(weights: weights, usesImperial: false)
        #expect(try pounds.weight == CheckInSamples.measured(.bodyWeight, 164_200, .pound, on: 19) && pounds.isWeightDated)
        #expect(try kilograms.weight == CheckInSamples.measured(.bodyWeight, 74_500, .kilogram, on: 19) && kilograms.isWeightDated)
    }

    @Test("A typed weight has no day of its own, and one never given isn't made up")
    func typedWeight() throws {
        let bench = try Bench()
        #expect(try bench.gather().weight == nil)
        bench.store.settings.userProfile.weightPounds = 165
        let pounds = try bench.gather(), kilograms = try bench.gather(usesImperial: false)
        #expect(try pounds.weight == CheckInSamples.measured(.bodyWeight, 165_000, .pound, on: 20) && !pounds.isWeightDated)
        #expect(try kilograms.weight == CheckInSamples.measured(.bodyWeight, 74_800, .kilogram, on: 20) && !kilograms.isWeightDated)
    }

    @Test("Only an age that was entered is theirs, and the goal goes by its name")
    func age() throws {
        let bench = try Bench()
        #expect(try bench.gather().age == nil, "a new profile says thirty")
        bench.store.settings.userProfile.age = 47
        bench.store.settings.selectedGoal = .strength
        #expect(try bench.gather().age == 47 && bench.gather().goal == GoalType.strength.displayName)
        bench.store.settings.userProfile.age = 30
        bench.store.settings.bodyProfileSaved = true
        #expect(try bench.gather().age == 30)
    }

    @Test("What a severe area rules out is among what to avoid, and a mild one's isn't")
    func limits() throws {
        let bench = try Bench()
        var facts = try bench.gather()
        #expect(facts.movements.isEmpty && facts.areas.isEmpty && facts.injuryNote == nil && !facts.hasInjuryNotes)
        bench.store.settings.workoutProfile.injuryAreas = [.knee: .severe, .shoulder: .mild]
        bench.store.settings.workoutProfile.injuryNotes = " Since May \n"
        facts = try bench.gather()
        #expect(facts.movements == [.squat, .lunge] && facts.injuryNote == "Since May" && facts.hasInjuryNotes)
        #expect(facts.areas == [.init(area: .shoulder, severity: .mild), .init(area: .knee, severity: .severe)])
        bench.store.settings.workoutProfile.avoidedMovements = [.twist]
        #expect(try bench.gather().movements.contains(.twist))
    }
}
