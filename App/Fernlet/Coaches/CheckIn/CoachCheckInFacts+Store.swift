import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation
import ProximityKit

extension CoachCheckInFacts {
    /// A check-in goes back to the last one, and never more days than this.
    static let mostDays = CheckInLimits.foodDays

    /// Gathers what Fernlet has for a check-in. Nil where nothing about a coach may be shown, in a decoy above all.
    ///
    /// - Parameters:
    ///   - now: Today.
    ///   - weights: Kilograms by day key, from Apple Health. Empty when it may not be read.
    ///   - shown: Whether pounds and inches are shown. Nil for the phone's own setting.
    @MainActor static func gather(for coach: CoachRecord, in store: FernletStore, weights: [String: Double], now: Date,
                                  usesImperial shown: Bool? = nil) throws -> CoachCheckInFacts? {
        guard store.mayShowCoaches, let until = CalendarDay(key: FernletDate.dayKey(for: now)) else { return nil }
        let memory = try store.coachBook.checkIns(for: coach.id)
        let keys = dayKeys(after: memory.sent.first?.until, through: now)
        guard let first = keys.first, let since = CalendarDay(key: first) else { return nil }
        let all = store.loadDays(), days = keys.map { all[$0] ?? store.loadDay(for: $0) }
        let settings = store.settings, usesImperial = shown ?? BodyMeasurementEntry.usesImperial
        var facts = CoachCheckInFacts(since: since, until: until, dayCount: keys.count, name: store.resolvedProximityDisplayName, usesImperial: usesImperial)
        facts.workouts = CoachCheckInWorkouts.finished(in: days, done: memory.done)
        facts.healthWorkouts = Set(days.flatMap(\.workouts).filter(\.isHealthImported).map(\.id))
        facts.food = days.compactMap(food)
        facts.takeSleep(from: days)
        facts.takeWater(from: days, bottleOunces: settings.bottleOz)
        facts.takeWeight(weights, settings: settings, through: keys.last ?? first)
        // The starting profile says thirty. Only an age the person entered is theirs.
        if settings.bodyProfileWasEntered, (1...120).contains(settings.userProfile.age) { facts.age = settings.userProfile.age }
        facts.goal = settings.selectedGoal.displayName
        facts.takeLimits(from: settings.workoutProfile)
        guard let coachID = coach.coachID else { return facts }
        facts.savedPlans = try store.coachBook.savedPlans(from: coachID)
        facts.savedVideos = store.coachFiles.videos(from: coachID).map(\.id).sorted { $0.uuidString < $1.uuidString }
        return facts
    }

    /// The days from the one after `last` to today, and today alone when that was today. Oldest first.
    static func dayKeys(after last: CalendarDay?, through now: Date, calendar: Calendar = .current) -> [String] {
        let keys = (0..<mostDays).compactMap { calendar.date(byAdding: .day, value: -$0, to: now).map(FernletDate.dayKey) }
        let new = keys.filter { key in last.map { last in CalendarDay(key: key).map { $0 > last } ?? false } ?? true }
        return new.isEmpty ? Array(keys.prefix(1)) : new.reversed()
    }

    private static func food(_ day: FernletDay) -> CheckIn.FoodDay? {
        guard let date = CalendarDay(key: day.date) else { return nil }
        let meals = day.meals.sorted { $0.loggedAt < $1.loggedAt }.compactMap { meal -> CheckIn.FoodDay.Meal? in
            guard let name = CoachCheckInText.line(meal.name) else { return nil }
            return CheckIn.FoodDay.Meal(name, time: time(meal.mealType), calories: whole(meal.calorieSnapshot), protein: whole(meal.macroSnapshot.protein),
                                        carbs: whole(meal.macroSnapshot.carbs), fat: whole(meal.macroSnapshot.fat))
        }
        return meals.isEmpty ? nil : CheckIn.FoodDay(day: date, meals: meals)
    }

    private static func whole(_ number: Int) -> Int { min(max(number, 0), 100_000) }

    /// Nil for the two the shared format has no word for: before and after a workout.
    private static func time(_ type: MealType) -> CheckIn.FoodDay.Meal.Time? {
        switch type {
        case .breakfast: .breakfast
        case .lunch: .lunch
        case .dinner: .dinner
        case .snack: .snack
        case .preWorkout, .postWorkout: nil
        }
    }

    private mutating func takeSleep(from days: [FernletDay]) {
        let nights = days.compactMap { day -> (hours: Double, isFromHealth: Bool)? in
            let health = day.healthContext?.healthKitSleepLogHours ?? day.healthContext?.body?.sleepHours
            guard let hours = day.sleep?.hours ?? health, hours.isFinite, hours > 0, hours <= 24 else { return nil }
            return (hours, hours == health)
        }
        guard !nights.isEmpty else { return }
        sleep = CheckIn.Sleep(minutes: Int((nights.reduce(0) { $0 + $1.hours } * 60 / Double(nights.count)).rounded()), nights: nights.count)
        isSleepFromHealth = nights.allSatisfy(\.isFromHealth)
    }

    /// Days nothing was logged on don't count: they say nothing about how much was drunk.
    private mutating func takeWater(from days: [FernletDay], bottleOunces: Int) {
        let bottles = days.map(\.bottleCount).filter { $0 > 0 }
        guard !bottles.isEmpty else { return }
        let ounces = Double(bottles.reduce(0, +) * max(bottleOunces, 0)) / Double(bottles.count), millilitersPerOunce = 29.5735
        let shown = usesImperial ? ounces.rounded() : (ounces * millilitersPerOunce / 10).rounded() * 10
        water = Amount(thousandths: Int(min(shown, 90_000)) * 1_000, unit: usesImperial ? .fluidOunce : .milliliter)
        waterDays = bottles.count
    }

    /// The last weigh-in in Apple Health, else the weight typed into the profile, which has no day of its own.
    private mutating func takeWeight(_ weights: [String: Double], settings: FernletSettings, through today: String) {
        let last = weights.filter { $0.key <= today }.max { $0.key < $1.key }
        guard let kilograms = last?.value ?? settings.userProfile.givenWeightPounds.map({ $0 / BodyMeasurementEntry.poundsPerKilogram }) else { return }
        let shown = usesImperial ? kilograms * BodyMeasurementEntry.poundsPerKilogram : kilograms
        guard shown.isFinite, (0...10_000).contains(shown),
              let amount = Amount(thousandths: Int((shown * 10).rounded()) * 100, unit: usesImperial ? .pound : .kilogram) else { return }
        weight = Measured(.bodyWeight, amount, on: last.flatMap { CalendarDay(key: $0.key) } ?? until)
        isWeightDated = last != nil
    }

    private mutating func takeLimits(from profile: WorkoutProfile) {
        let limits = profile.injuryLimits
        let avoided = limits.severeAreas.reduce(into: limits.avoidedMovements) { $0.formUnion($1.movements) }
        movements = MovementPattern.allCases.filter(avoided.contains)
        areas = BodyArea.allCases.compactMap { area in profile.injuryAreas[area].map { Area(area: area, severity: $0) } }
        injuryNote = CoachCheckInText.lines(profile.injuryNotes)
    }
}

extension CalendarDay {
    /// From one of Fernlet's own day keys, "2026-12-13".
    nonisolated init?(key: String) {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    /// Midnight of it here, to be written out for the person.
    nonisolated var date: Date { Calendar.current.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast }
}

/// Reads the finished workouts out of the diary's rows.
@MainActor enum CoachCheckInWorkouts {
    static func finished(in days: [FernletDay], done: [CoachCheckInMemory.Done]) -> [CheckIn.Workout] {
        let done = Dictionary(done.map { ($0.workout, $0) }, uniquingKeysWith: { newest, _ in newest })
        return days.flatMap { day -> [CheckIn.Workout] in
            guard let date = CalendarDay(key: day.date) else { return [] }
            return day.workouts.sorted { $0.completedAt < $1.completedAt }.compactMap { one($0, on: date, done: $0.plannedWorkoutID.flatMap { done[$0] }) }
        }
    }

    private static func one(_ workout: Workout, on day: CalendarDay, done: CoachCheckInMemory.Done?) -> CheckIn.Workout? {
        guard let title = CoachCheckInText.line(workout.name) else { return nil }
        var results = workout.exerciseResults ?? []
        let lines = workout.exerciseLines.filter { !WorkoutWarmUpSets.isRampLine($0) }
        let exercises = lines.compactMap { line -> CheckIn.Exercise? in
            guard var made = exercise(line, mayBeNote: workout.plannedWorkoutID != nil, results: &results) else { return nil }
            made.insteadOf = done?.insteadOf[made.name].flatMap { CoachCheckInText.line($0) }
            return made
        }
        return CheckIn.Workout(id: workout.id, day: day, title: title, plan: done?.plan, planDay: done?.planDay.flatMap { (0...999).contains($0) ? $0 : nil },
                               minutes: workout.duration.flatMap { (1...1_440).contains($0) ? $0 : nil }, exercises: Array(exercises.prefix(CheckInLimits.exercises)))
    }

    /// What was recorded set by set, else what the line says. A line that says no sets goes in as it was typed.
    ///
    /// - Parameter mayBeNote: The workout was planned. One that was planned without exercises has its notes in their place, and notes never go, so a
    ///   line of it that says no sets stays out.
    private static func exercise(_ line: String, mayBeNote: Bool, results: inout [ExerciseResult]) -> CheckIn.Exercise? {
        let skipped = " - skipped"
        if line.hasSuffix(skipped) { return CoachCheckInText.line(String(line.dropLast(skipped.count))).map { CheckIn.Exercise(name: $0, isSkipped: true) } }
        if let place = results.firstIndex(where: { !$0.name.isEmpty && line.hasPrefix($0.name + " - ") }) {
            let result = results.remove(at: place)
            return CoachCheckInText.line(result.name).map { CheckIn.Exercise(name: $0, sets: sets(of: result)) }
        }
        if let parsed = ExerciseLineParser.parse(line) {
            return CoachCheckInText.line(parsed.name).map { CheckIn.Exercise(name: $0, sets: sets(of: parsed)) }
        }
        if let timed = line.wholeMatch(of: /(.+) - (\d{1,3}) min/), let minutes = Int(timed.output.2) {
            return CoachCheckInText.line(String(timed.output.1)).map { CheckIn.Exercise(name: $0, sets: [.init(seconds: minutes * 60)]) }
        }
        return mayBeNote ? nil : CoachCheckInText.line(line).map { CheckIn.Exercise(name: $0) }
    }

    private static func sets(of result: ExerciseResult) -> [CheckIn.Exercise.Set] {
        result.loggedSets.prefix(CheckInLimits.sets).map { .init(reps: (0...10_000).contains($0.reps) ? $0.reps : nil, weight: weight($0.weight, isKilograms: result.unit == .kg)) }
    }

    private static func sets(of line: ExerciseLineParser.Parsed) -> [CheckIn.Exercise.Set] {
        let load = weight(line.weight, isKilograms: line.weightUnit == "kg")
        let first = line.reps.flatMap { Int($0.prefix { $0.isNumber }) }.flatMap { (0...10_000).contains($0) ? $0 : nil }
        let isHold = line.reps?.hasSuffix(" s") == true
        let set = CheckIn.Exercise.Set(reps: isHold ? nil : first, seconds: isHold ? first : nil, weight: load)
        return Array(repeating: set, count: min(max(line.sets ?? 0, 0), CheckInLimits.sets))
    }

    private static func weight(_ value: Double?, isKilograms: Bool) -> Amount? {
        guard let value, value.isFinite, value > 0, value <= 10_000 else { return nil }
        return Amount(thousandths: Int((value * 1_000).rounded()), unit: isKilograms ? .kilogram : .pound)
    }
}
