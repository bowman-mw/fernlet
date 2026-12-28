import Foundation

/// What a trainee sends their coach between two meetings, each part of it only if they switched it on.
///
/// **Every part can be missing, and one that is missing wasn't sent.** An empty list says something else: that there was nothing. The coach's app says
/// "not sent" for the first and never guesses why. ``switchedOn`` says what the trainee meant to send, so a part that is in there and missing was
/// switched on with nothing to show for it.
public struct CheckIn: Equatable, Codable, Sendable {
    /// What the trainee switches on or off. **The words here are never changed.**
    public enum Part: String, Codable, CaseIterable, Sendable {
        case weight, age, injuryNotes, avoid, workouts, food, measurements, sleep, water, goal, note, photos
    }

    /// When it was made, in whole seconds since 1970.
    public var made: Int
    /// The first and the last day it is about.
    public var since: CalendarDay?, until: CalendarDay?
    /// What the trainee's phone calls them. The coach's own name for them stays as it is.
    public var name: String?
    public var switchedOn: Set<Part>

    public var weight: Measured?
    /// Whole years, and never a date of birth.
    public var age: Int?
    public var injuryNotes: InjuryNotes?
    public var avoid: Avoid?
    public var workouts: [Workout]?
    public var food: [FoodDay]?
    /// Body weight has its own place.
    public var measurements: [Measured]?
    public var sleep: Sleep?
    /// A day, on average.
    public var water: Amount?
    public var goal: String?
    public var note: String?

    /// The plans of this coach that are saved on the phone, and the videos of theirs that arrived, by id. They go with every check-in: without
    /// them the coach can't tell what still has to be handed over.
    public var savedPlans: [UUID]?
    public var savedVideos: [UUID]?

    public init(made: Int, since: CalendarDay? = nil, until: CalendarDay? = nil, name: String? = nil, switchedOn: Set<Part> = []) {
        (self.made, self.since, self.until, self.name, self.switchedOn) = (made, since, until, name, switchedOn)
    }

    /// The injury notes the trainee picked, one by one.
    public struct InjuryNotes: Equatable, Codable, Sendable {
        public var areas: [Area]
        /// The trainee's own note, all of it. Nil when they didn't pick it.
        public var note: String?
        public init(areas: [Area] = [], note: String? = nil) { (self.areas, self.note) = (areas, note) }

        /// One area of the body to work around.
        public struct Area: Equatable, Codable, Sendable {
            /// **The words here are never changed.**
            public enum Severity: String, Codable, CaseIterable, Sendable { case mild, severe }

            /// Fernlet's word for it: the raw value of its `BodyArea`. A reader leaves out one it doesn't know.
            public var area: String
            public var severity: Severity
            public init(_ area: String, _ severity: Severity) { (self.area, self.severity) = (area, severity) }
        }
    }

    /// What the trainee keeps out of their workouts, without saying why.
    public struct Avoid: Equatable, Codable, Sendable {
        /// Fernlet's words: the raw values of `MovementPattern` and `MuscleGroup`. A reader that doesn't know one has to say so: it can't check a plan
        /// against it.
        public var movements: [String], muscles: [String]
        /// Exercises by name.
        public var exercises: [String]
        public init(movements: [String] = [], muscles: [String] = [], exercises: [String] = []) {
            (self.movements, self.muscles, self.exercises) = (movements, muscles, exercises)
        }
    }

    /// How long they slept a night, on average.
    public struct Sleep: Equatable, Codable, Sendable {
        public var minutes: Int
        /// The nights it is worked out from.
        public var nights: Int
        public init(minutes: Int, nights: Int) { (self.minutes, self.nights) = (minutes, nights) }
    }

    /// One finished workout.
    public struct Workout: Equatable, Codable, Sendable {
        public var id: UUID
        public var day: CalendarDay
        public var title: String
        /// The coach's plan it is from, and which of its days, counted from zero.
        public var plan: UUID?, planDay: Int?
        public var minutes: Int?
        public var exercises: [Exercise]

        public init(id: UUID, day: CalendarDay, title: String, plan: UUID? = nil, planDay: Int? = nil, minutes: Int? = nil, exercises: [Exercise] = []) {
            (self.id, self.day, self.title, self.plan, self.planDay, self.minutes, self.exercises) = (id, day, title, plan, planDay, minutes, exercises)
        }
    }

    /// One exercise of a workout.
    public struct Exercise: Equatable, Codable, Sendable {
        public var name: String
        /// The exercise in the plan that this one was done for.
        public var insteadOf: String?
        /// Nothing of it was done.
        public var isSkipped: Bool
        public var sets: [Set]

        public init(name: String, insteadOf: String? = nil, isSkipped: Bool = false, sets: [Set] = []) {
            (self.name, self.insteadOf, self.isSkipped, self.sets) = (name, insteadOf, isSkipped, sets)
        }

        /// One set, with whatever was written down of it.
        public struct Set: Equatable, Codable, Sendable {
            public var reps: Int?, seconds: Int?
            public var weight: Amount?, distance: Amount?
            public init(reps: Int? = nil, seconds: Int? = nil, weight: Amount? = nil, distance: Amount? = nil) {
                (self.reps, self.seconds, self.weight, self.distance) = (reps, seconds, weight, distance)
            }
        }
    }

    /// What was eaten on one day, by meal.
    public struct FoodDay: Equatable, Codable, Sendable {
        public var day: CalendarDay
        public var meals: [Meal]
        public init(day: CalendarDay, meals: [Meal]) { (self.day, self.meals) = (day, meals) }

        /// One thing in the food log. Grams and calories are whole.
        public struct Meal: Equatable, Codable, Sendable {
            /// **The words here are never changed.**
            public enum Time: String, Codable, CaseIterable, Sendable { case breakfast, lunch, dinner, snack }

            public var time: Time?
            public var name: String
            public var calories: Int
            public var protein: Int?, carbs: Int?, fat: Int?

            public init(_ name: String, time: Time? = nil, calories: Int, protein: Int? = nil, carbs: Int? = nil, fat: Int? = nil) {
                (self.name, self.time, self.calories, self.protein, self.carbs, self.fat) = (name, time, calories, protein, carbs, fat)
            }
        }
    }
}

/// How much one check-in holds. The phone's app cuts to these before it makes one, and the coach's device reads nothing beyond them.
public enum CheckInLimits {
    /// All of it as a document.
    public static let documentBytes = 512 * 1_024
    /// The food log goes back to the last check-in, and never more days than this.
    public static let foodDays = 14
    /// In all of the food log: fourteen meals and snacks a day.
    public static let meals = 200
    public static let workouts = 100, exercises = 40, sets = 40
    public static let injuryAreas = 20, avoided = 100, measurements = 100, ids = 500
    /// Characters of a name of anything, of the goal, and of a note, about an injury or otherwise.
    public static let nameLength = 120, goalLength = 500, noteLength = 2_000
    /// Letters of a word of Fernlet's.
    static let wordLength = 40
}

// MARK: Checking

extension CheckIn {
    /// Nil unless it is whole: every part switched on that is there, and every number, text and list within its bounds.
    ///
    /// It is the document of a ``CheckInFile``: JSON with its keys in order, so one check-in has one spelling.
    func document() -> Data? {
        guard isGood else { return nil }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(Ordered(self)), data.count <= CheckInLimits.documentBytes else { return nil }
        return data
    }

    /// Reads one. A field nobody knows yet is left out. One that a reader must not miss gets a new ``CheckInFile/version``.
    init?(document: Data) {
        guard document.count <= CheckInLimits.documentBytes, let read = try? JSONDecoder().decode(CheckIn.self, from: document), read.isGood else { return nil }
        self = read
    }

    /// A set has no order of its own.
    private struct Ordered: Encodable {
        let checkIn: CheckIn
        init(_ checkIn: CheckIn) { self.checkIn = checkIn }

        func encode(to encoder: any Encoder) throws {
            try checkIn.encode(to: encoder)
            var box = encoder.container(keyedBy: CodingKeys.self)
            try box.encode(checkIn.switchedOn.sorted { $0.rawValue < $1.rawValue }, forKey: .switchedOn)
        }
    }

    /// What is in it.
    var parts: Set<Part> {
        let there: [Part: Bool] = [.weight: weight != nil, .age: age != nil, .injuryNotes: injuryNotes != nil, .avoid: avoid != nil, .workouts: workouts != nil,
                                   .food: food != nil, .measurements: measurements != nil, .sleep: sleep != nil, .water: water != nil, .goal: goal != nil, .note: note != nil]
        return Set(there.filter(\.value).keys)
    }

    var isGood: Bool {
        parts.isSubset(of: switchedOn) && (0...Int(UInt32.max)).contains(made) && areFactsGood && areTextsGood && areListsGood && isFoodGood
    }

    private var areFactsGood: Bool {
        (weight?.what ?? .bodyWeight) == .bodyWeight && age.map { (1...120).contains($0) } ?? true
            && sleep.map { (0...1_440).contains($0.minutes) && (1...366).contains($0.nights) } ?? true
            && water.map { [.fluidOunce, .milliliter].contains($0.unit) } ?? true && (since?.number ?? 0) <= (until?.number ?? .max)
    }

    private var areTextsGood: Bool {
        PlainText.areGood([name, goal].compactMap(\.self), count: 2, most: CheckInLimits.goalLength)
            && PlainText.areGood([note, injuryNotes?.note].compactMap(\.self), count: 2, most: CheckInLimits.noteLength, lines: true)
            && PlainText.areGood(avoid?.exercises, count: CheckInLimits.avoided, most: CheckInLimits.nameLength)
            && Self.areWords(injuryNotes?.areas.map(\.area) ?? [], most: CheckInLimits.injuryAreas)
            && Self.areWords(avoid?.movements ?? [], most: CheckInLimits.avoided) && Self.areWords(avoid?.muscles ?? [], most: CheckInLimits.avoided)
    }

    /// Words of Fernlet's, each one once.
    private static func areWords(_ words: [String], most: Int) -> Bool {
        words.count <= most && Set(words).count == words.count
            && words.allSatisfy { (1...CheckInLimits.wordLength).contains($0.utf8.count) && $0.utf8.allSatisfy { (0x41...0x5A).contains($0) || (0x61...0x7A).contains($0) } }
    }

    private var areListsGood: Bool {
        [savedPlans, savedVideos].allSatisfy { ($0?.count ?? 0) <= CheckInLimits.ids }
            && (measurements ?? []).count <= CheckInLimits.measurements && !(measurements ?? []).contains { $0.what == .bodyWeight }
            && (workouts ?? []).count <= CheckInLimits.workouts && (workouts ?? []).allSatisfy(\.isGood)
    }

    /// Each day once, and all of them within the days a food log may cover.
    private var isFoodGood: Bool {
        guard let food, let first = food.map(\.day).min(), let last = food.map(\.day).max() else { return true }
        return last.number - first.number < CheckInLimits.foodDays && Set(food.map(\.day)).count == food.count
            && food.reduce(0) { $0 + $1.meals.count } <= CheckInLimits.meals && food.allSatisfy { $0.meals.allSatisfy(\.isGood) }
    }
}

extension CheckIn.Workout {
    fileprivate var isGood: Bool {
        PlainText.isGood(title, most: CheckInLimits.nameLength) && minutes.map { (0...1_440).contains($0) } ?? true && planDay.map { (0...999).contains($0) } ?? true
            && exercises.count <= CheckInLimits.exercises && exercises.allSatisfy(\.isGood)
    }
}

extension CheckIn.Exercise {
    fileprivate var isGood: Bool {
        PlainText.areGood([name, insteadOf].compactMap(\.self), count: 2, most: CheckInLimits.nameLength)
            && sets.count <= CheckInLimits.sets && !(isSkipped && !sets.isEmpty) && sets.allSatisfy(\.isGood)
    }
}

extension CheckIn.Exercise.Set {
    fileprivate var isGood: Bool {
        reps.map { (0...10_000).contains($0) } ?? true && seconds.map { (0...86_400).contains($0) } ?? true
            && weight.map { [.pound, .kilogram].contains($0.unit) } ?? true && distance.map { [.meter, .kilometer, .mile].contains($0.unit) } ?? true
    }
}

extension CheckIn.FoodDay.Meal {
    fileprivate var isGood: Bool {
        PlainText.isGood(name, most: CheckInLimits.nameLength) && [calories, protein ?? 0, carbs ?? 0, fat ?? 0].allSatisfy { (0...100_000).contains($0) }
    }
}
