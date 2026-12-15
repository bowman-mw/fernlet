import FernletDomainModel
import FernletFoundation
import Foundation
import WorldMapStore

/// What the usuals row leans toward right now.
nonisolated struct MealUsualsContext: Equatable, Sendable {
    /// Why the row leans: a known place the person is at, or the two hours after a workout.
    enum Kind: Equatable, Sendable {
        /// One of the person's homes.
        case home
        /// The hotel of the current stay.
        case hotel
        /// A place the person asked Fernlet to remember.
        case rememberedPlace
        /// A place the person eats at: a favourite, or one they remembered.
        case eatingPlace
        /// One of the person's workout spaces.
        case workoutSpace
        /// A workout ended in the last two hours; no place.
        case afterWorkout
    }

    /// Why the row leans.
    let kind: Kind
    /// The place's own name as the map shows it (the person's label); nil for `.afterWorkout`.
    let placeName: String?
    /// Folded names (``MealUsuals/foldedName(_:)``, the Recent meals dedupe's own fold) of meals logged
    /// here, or after earlier workouts, for `MealUsuals.rank(meals:for:hidden:preferred:limit:)`.
    let preferredNames: Set<String>
}

/// A known place the person stands at, as the meal names kept there are looked up: its id, what kind of
/// place it is, and its name when one is on hand (a remembered place whose Apple name was never changed
/// has one only while the map has asked for it again; Apple's name is never stored).
nonisolated struct MealPlaceHere: Equatable, Sendable {
    /// The home's, hotel's, remembered place's, place to eat's or workout space's id.
    let id: UUID
    /// What kind of place it is (never `.afterWorkout`).
    let kind: MealUsualsContext.Kind
    /// Its name as the map shows it, or nil when none is on hand.
    let name: String?
}

/// The rules of the usuals row's lean (owner-approved 2026-12-02, option A), on plain values so they are
/// tested without a store: which reading may say where the person is, which meal counts as just logged,
/// and which meals were logged after a workout.
nonisolated enum MealPlaceRules {
    /// The oldest reading that may say where the person is.
    static let maxReadingAge: TimeInterval = 15 * 60
    /// The worst accuracy such a reading may have, in metres (the keeper's own rule for telling home).
    static let maxAccuracy = 100.0
    /// How far ahead of the clock a reading's time may be and still count.
    static let clockSlack: TimeInterval = 60
    /// How long after a workout ends the row leans toward after-workout meals, and how long after a workout a
    /// meal counts as one of them.
    static let afterWorkoutWindow: TimeInterval = 2 * 60 * 60
    /// The most recent meals looked at (the store's own cap on recent meals).
    static let maxRecentMeals = 50
    /// The most past days whose workouts are read for the after-workout meals.
    static let maxWorkoutDays = 30

    /// Whether `fix` may say where the person is at `now`: precise, within ``maxAccuracy``, and no older
    /// than ``maxReadingAge``.
    static func isUsable(_ fix: WorldFix, at now: Date) -> Bool {
        let age = now.timeIntervalSince(fix.at)
        return fix.point.isValid && fix.isPrecise && fix.accuracy.isFinite && fix.accuracy >= 0
            && fix.accuracy <= maxAccuracy && age >= -clockSlack && age <= maxReadingAge
    }

    /// Whether a meal logged at `loggedAt` was logged just now (within ``maxReadingAge`` of `now`), so the
    /// reading says where it was logged.
    static func wasJustLogged(_ loggedAt: Date, at now: Date) -> Bool {
        abs(now.timeIntervalSince(loggedAt)) <= maxReadingAge
    }

    /// Whether `date` falls within ``afterWorkoutWindow`` after a workout that ended at `end`.
    static func follows(_ end: Date, at date: Date) -> Bool {
        let gap = date.timeIntervalSince(end)
        return gap >= 0 && gap <= afterWorkoutWindow
    }

    /// Whether any of the workouts that ended at `ends` ended within ``afterWorkoutWindow`` before `now`.
    static func isAfterWorkout(_ ends: [Date], now: Date) -> Bool {
        ends.contains { follows($0, at: now) }
    }

    /// The day keys whose workouts can decide whether `date` is after a workout: its own day, and the day
    /// before when `date` is within ``afterWorkoutWindow`` of midnight.
    static func dayKeys(around date: Date) -> [String] {
        let own = FernletDate.dayKey(for: date)
        let earlier = FernletDate.dayKey(for: date.addingTimeInterval(-afterWorkoutWindow))
        return earlier == own ? [own] : [own, earlier]
    }

    /// The day keys whose workouts are read for `meals`, the newest meal's first, at most
    /// ``maxWorkoutDays`` (only the first ``maxRecentMeals`` meals are looked at).
    static func workoutDayKeys(for meals: [Meal]) -> [String] {
        var keys: [String] = []
        for meal in meals.prefix(maxRecentMeals).sorted(by: { $0.loggedAt > $1.loggedAt }) {
            for key in dayKeys(around: meal.loggedAt) where !keys.contains(key) { keys.append(key) }
            if keys.count >= maxWorkoutDays { break }
        }
        return Array(keys.prefix(maxWorkoutDays))
    }

    /// The folded names of the meals among `meals` (the first ``maxRecentMeals``) logged within
    /// ``afterWorkoutWindow`` after one of the workouts that ended at `workoutEnds`.
    static func namesAfterWorkouts(meals: [Meal], workoutEnds: [Date]) -> Set<String> {
        let after = meals.prefix(maxRecentMeals).filter { meal in workoutEnds.contains { follows($0, at: meal.loggedAt) } }
        return Set(after.map { MealUsuals.foldedName($0.name) }).subtracting([""])
    }
}

/// Log meal's usual meals lean toward where the person is (owner-approved 2026-12-02, option A: "known
/// places and after a workout"; "known places are on the map and anyone can see it when opening fernlet").
///
/// - **Noting** (``noteMealsLoggedHere(_:loggedTo:now:)``): a meal logged for today, just now, at a home,
///   the hotel of a stay, a place the person asked Fernlet to remember or a workout space keeps its id and
///   name with that place (``PlaceMealBook``, in the places file's device side: sealed on this iPhone, never
///   synced, backed up, exported, shared, given to the AI or sent anywhere). Never a time, a day or a
///   coordinate. A place to eat keeps its own meals on its own path (`FernletStore+WorldEatingOut`).
/// - **Reading** (``mealUsualsContext(now:)``): the names kept at the place the person is at, or, for two
///   hours after a workout, the names of recent meals logged after earlier workouts (read from the food and
///   workout logs; nothing new is kept for it).
/// - **Where the person is** comes only from a reading the map's location source already holds
///   (``worldLocationIfStarted``): nothing here builds the source, starts location or asks for it. The
///   reading must be precise, within 100 m and no older than 15 minutes (``MealPlaceRules``).
/// - **Switches**: homes, hotels and remembered places follow "Remember places I stop at", workout spaces
///   the answer to "Remember where your workout spaces are?", places to eat "Remember places I eat out".
///   The place is decided first, then its switch: at a home with its switch off nothing is kept or read,
///   even with a workout space pinned there.
/// - **A decoy** keeps and reads nothing. A deleted meal (the toast's Undo) leaves no name
///   (``forgetMealLoggedHere(_:)``); a removed place takes its meals with it
///   (`PlaceDeviceState.withHomes(_:)`, `forgetting(_:)`, `WorldPlacesKeeper.forgetPlaceMeals(at:)`).
extension FernletStore {
    // MARK: Noting

    /// Keeps the names of `meals` with the known place the person is at, when they were logged for today
    /// (`dayKey` nil or today's) just now. Nothing with no fresh reading already taken, away from a known
    /// place, with the place's switch off, at a place to eat (its own path notes it), or in a decoy.
    /// Whether any was kept.
    @discardableResult
    func noteMealsLoggedHere(_ meals: [Meal], loggedTo dayKey: String? = nil, now: Date = Date()) -> Bool {
        noteMealsLoggedHere(meals, loggedTo: dayKey, reading: worldLocationIfStarted?.latest, now: now)
    }

    /// ``noteMealsLoggedHere(_:loggedTo:now:)`` over the reading `fix` and the switches in `defaults` (the
    /// seam the tests use; the app passes the location source's latest reading, if the source exists).
    @discardableResult
    func noteMealsLoggedHere(_ meals: [Meal], loggedTo dayKey: String?, reading fix: WorldFix?, now: Date,
                             defaults: UserDefaults = .standard) -> Bool {
        guard !duressSessionActive, dayKey == nil || dayKey == todayKey,
              let place = mealPlace(reading: fix, now: now, defaults: defaults), place.kind != .eatingPlace else { return false }
        let logged = meals.prefix(PlaceMealBook.maxMeals)
            .filter { MealPlaceRules.wasJustLogged($0.loggedAt, at: now) }
            .map { EatingMeal(id: $0.id, name: $0.name) }
        return worldPlaces.notePlaceMeals(logged, at: place.id)
    }

    /// Takes the meal `mealID` back off the place it was noted at (the meal was deleted, or its log
    /// undone). Nothing in a decoy.
    func forgetMealLoggedHere(_ mealID: UUID) {
        guard !duressSessionActive else { return }
        worldPlaces.forgetPlaceMeal(mealID)
    }

    // MARK: Reading

    /// What Log meal's usual meals lean toward at `now`: the known place the person is at, once meals have
    /// been logged there, else the two hours after a workout, once recent meals were logged after earlier
    /// ones; nil when neither applies, or in a decoy. The after-workout answer reads up to
    /// ``MealPlaceRules/maxWorkoutDays`` past days from the log, so ask when the sheet opens, not from a
    /// view's `body`.
    func mealUsualsContext(now: Date = Date()) -> MealUsualsContext? {
        mealUsualsContext(reading: worldLocationIfStarted?.latest, now: now)
    }

    /// ``mealUsualsContext(now:)`` over the reading `fix` and the switches in `defaults` (the seam the tests
    /// use). A known place with names kept wins; a place with none yet, or with no name on hand to show,
    /// leaves the after-workout answer.
    func mealUsualsContext(reading fix: WorldFix?, now: Date, defaults: UserDefaults = .standard) -> MealUsualsContext? {
        guard !duressSessionActive else { return nil }
        if let place = mealPlace(reading: fix, now: now, defaults: defaults), let name = place.name {
            let names = mealNames(at: place)
            if !names.isEmpty { return MealUsualsContext(kind: place.kind, placeName: name, preferredNames: names) }
        }
        return mealUsualsAfterWorkout(now: now)
    }

    /// The known place the reading `fix` stands at, when the reading is good enough at `now`
    /// (``MealPlaceRules/isUsable(_:at:)``) and that place's switch is on. Nil otherwise, or in a decoy.
    func mealPlace(reading fix: WorldFix?, now: Date, defaults: UserDefaults = .standard) -> MealPlaceHere? {
        guard !duressSessionActive, let fix, MealPlaceRules.isUsable(fix, at: now),
              let place = mealPlace(at: fix.point) else { return nil }
        return mealPlaceSwitchIsOn(place.kind, defaults: defaults) ? place : nil
    }

    /// The known place at `point`, by each kind's own reach: a home or the hotel (120 m) first, then a
    /// place the person remembered (75 m), then a favourite place to eat (75 m), then a workout space (100 m).
    private func mealPlace(at point: GeoPoint) -> MealPlaceHere? {
        let keeper = worldPlaces
        if let base = keeper.homes.base(near: point) {
            let isHome = base.kind == .home
            let fallback = isHome ? WorldHomeCopy.defaultHomeName : WorldHomeCopy.defaultHotelName
            return MealPlaceHere(id: base.id, kind: isHome ? .home : .hotel, name: base.label.isEmpty ? fallback : base.label)
        }
        let kept = keeper.keptPlaces.prefix(WorldPlaceMarks.maxKept)
            .map { (place: $0, metres: $0.point.distance(to: point)) }
            .filter { $0.metres <= WorldPlaceMarks.keptRadius }
            .min { $0.metres < $1.metres }?.place
        if let kept { return mealPlace(remembered: kept, at: point) }
        if let eating = keeper.eatingPlaces.favourite(near: point) {
            return MealPlaceHere(id: eating.id, kind: .eatingPlace, name: worldEatingName(eating))
        }
        return worldSpace(at: point).map { MealPlaceHere(id: $0.id, kind: .workoutSpace, name: $0.displayedName) }
    }

    /// The remembered place `kept` as a meal place: a remembered place to eat is a place to eat (its meals
    /// are the place to eat's own); a remembered gym standing at one of the person's workout spaces folds
    /// into that space, as it does on the map; anything else is the remembered place itself.
    private func mealPlace(remembered kept: WorldKeptPlace, at point: GeoPoint) -> MealPlaceHere {
        let name = kept.label ?? worldPlaces.eatingNames[kept.id]
        switch kept.icon {
        case .eat:
            let eating = worldPlaces.eatingPlaces.first { $0.id == kept.id || $0.placeID == kept.placeID }
            return MealPlaceHere(id: eating?.id ?? kept.id, kind: .eatingPlace, name: eating.map { worldEatingName($0) } ?? name)
        case .gym:
            if let space = worldSpace(at: point) {
                return MealPlaceHere(id: space.id, kind: .workoutSpace, name: space.displayedName)
            }
            return MealPlaceHere(id: kept.id, kind: .rememberedPlace, name: name)
        case nil:
            return MealPlaceHere(id: kept.id, kind: .rememberedPlace, name: name)
        }
    }

    /// Whether the switch that covers places of `kind` is on in `defaults`.
    func mealPlaceSwitchIsOn(_ kind: MealUsualsContext.Kind, defaults: UserDefaults) -> Bool {
        switch kind {
        case .home, .hotel, .rememberedPlace: WorldMapPreferences.remembersPlaces(in: defaults)
        case .eatingPlace: WorldMapPreferences.remembersEatingOut(in: defaults)
        case .workoutSpace: WorldMapPreferences.rememberSpaces(in: defaults) == true
        case .afterWorkout: true
        }
    }

    /// The folded names of the meals kept at `place`: a place to eat's own meals, else the meal book's.
    /// A meal still in today's or the recent meals is read by its name there (the kept name is cut at 80
    /// characters).
    private func mealNames(at place: MealPlaceHere) -> Set<String> {
        Set(keptMealNames(at: place).map { MealUsuals.foldedName($0) }).subtracting([""])
    }

    /// The names of the meals kept at `place`, oldest first: a place to eat's own meals, else the meal book's.
    /// A meal still in today's or the recent meals goes by its name there (the kept name is cut at 80
    /// characters). Also read for the meal photo's place hint.
    func keptMealNames(at place: MealPlaceHere) -> [String] {
        let kept: [EatingMeal]
        if place.kind == .eatingPlace {
            kept = worldPlaces.eatingPlaces.first { $0.id == place.id }?.meals ?? []
        } else {
            kept = worldPlaces.placeMeals.meals(at: place.id)
        }
        guard !kept.isEmpty else { return [] }
        let current = Dictionary((day.meals + recentMeals).map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return kept.map { current[$0.id] ?? $0.name }
    }

    /// The after-workout lean at `now`: a workout ended in the last two hours (today's, or yesterday's just
    /// before midnight), and some of the recent meals were logged within two hours after a workout on their
    /// own day. Nil otherwise.
    private func mealUsualsAfterWorkout(now: Date) -> MealUsualsContext? {
        let ends = MealPlaceRules.dayKeys(around: now).flatMap { workoutEnds(on: $0) }
        guard MealPlaceRules.isAfterWorkout(ends, now: now) else { return nil }
        let meals = Array(recentMeals.prefix(MealPlaceRules.maxRecentMeals))
        let earlier = MealPlaceRules.workoutDayKeys(for: meals).flatMap { workoutEnds(on: $0) }
        let names = MealPlaceRules.namesAfterWorkouts(meals: meals, workoutEnds: earlier)
        return names.isEmpty ? nil : MealUsualsContext(kind: .afterWorkout, placeName: nil, preferredNames: names)
    }

    /// When each workout logged on the day `key` ended (today's from memory, a past day's from the log).
    private func workoutEnds(on key: String) -> [Date] {
        (key == todayKey ? day : loadDay(for: key)).workouts.map(\.completedAt)
    }
}

extension WorldPlacesKeeper {
    /// Notes `meals` (each once anywhere) at the home, hotel, remembered place or workout space `id`.
    /// Nothing in a decoy. Whether any was kept.
    @discardableResult
    func notePlaceMeals(_ meals: [EatingMeal], at id: UUID) -> Bool {
        guard !isDecoy, !meals.isEmpty else { return false }
        return update { state in
            meals.prefix(PlaceMealBook.maxMeals).reduce(state) { $0.notingMeal($1, atPlace: id) }
        }
    }

    /// Takes the meal `mealID` off the place it was noted at, when the meals as last read hold it (so a
    /// deleted meal that was never noted reads no file). Nothing in a decoy. Whether it was taken off.
    @discardableResult
    func forgetPlaceMeal(_ mealID: UUID) -> Bool {
        guard !isDecoy, placeMeals.hasNoted(mealID) else { return false }
        return update { $0.forgettingPlaceMeal(mealID) }
    }

    /// Forgets the meals kept for the places `ids` (a workout space deleted, or its pin removed; a home's
    /// or a remembered place's go with the place itself). Nothing in a decoy. Whether any went.
    @discardableResult
    func forgetPlaceMeals(at ids: Set<UUID>) -> Bool {
        guard !isDecoy, !ids.isEmpty else { return false }
        return update { $0.forgettingPlaceMeals(at: ids) }
    }
}
