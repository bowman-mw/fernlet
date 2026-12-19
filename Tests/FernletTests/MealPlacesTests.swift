import DiaryStore
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// Log meal's usual meals lean toward where the person is (owner-approved 2026-12-02, option A: "known
/// places and after a workout"): a meal logged at a home, a remembered place or a workout space keeps its
/// name there; the row reads the names kept where the person is, or, for two hours after a workout, the
/// meals logged after earlier workouts. Nothing in a decoy, with the place's switch off, or without a
/// fresh reading the map already took.
@MainActor
struct MealPlacesTests {
    private static let home = GeoPoint(45.5205, -122.6255)
    private static let office = GeoPoint(45.5047, -122.6359)

    /// Noon on a fixed day, so no test sits near midnight unless it means to.
    private static let noon: Date = {
        let parts = DateComponents(calendar: .current, year: 2026, month: 6, day: 10, hour: 12)
        return parts.date ?? Date(timeIntervalSince1970: 1_781_000_000)
    }()

    /// Device-only switches for one test: "Remember places I stop at", the workout spaces answer (nil: never
    /// asked) and "Remember places I eat out".
    private static func switches(places: Bool = true, spaces: Bool? = true, eatingOut: Bool = true) throws -> UserDefaults {
        let defaults = try #require(UserDefaults(suiteName: "MealPlacesTests.\(UUID().uuidString)"))
        WorldMapPreferences.setRemembersPlaces(places, in: defaults)
        if let spaces { WorldMapPreferences.setRememberSpaces(spaces, in: defaults) }
        WorldMapPreferences.setRemembersEatingOut(eatingOut, in: defaults)
        return defaults
    }

    private static func fix(_ point: GeoPoint, at date: Date, isPrecise: Bool = true, accuracy: Double = 10) -> WorldFix {
        WorldFix(point: point, accuracy: accuracy, at: date, isPrecise: isPrecise)
    }

    private static func meal(_ name: String, at date: Date) -> Meal {
        Meal(name: name, mealType: .lunch, macros: Macros(protein: 20, carbs: 30, fat: 10), quality: .ok,
             confidence: "low", note: "", source: "test", loggedAt: date)
    }

    private static func workout(endingAt date: Date) -> Workout {
        Workout(name: "Push", type: .upper, exercises: "", rpe: nil, notes: "", duration: 45, intensity: .moderate,
                completedAt: date)
    }

    /// The names kept for place `id`, as sealed on the device side now.
    private static func keptNames(_ store: FernletStore, at id: UUID) throws -> [String] {
        try store.worldPlaces.store.deviceState().mealBook.meals(at: id).map(\.name)
    }

    // MARK: A known place

    /// A meal logged at home keeps its name with the home, once, and the row then leans toward it there,
    /// by the home's own name. A back-dated log, a meal logged a while ago and a reading away keep nothing.
    @Test func aMealLoggedAtHomeIsKeptThereAndLeansTheRow() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        let here = Self.fix(Self.home.offset(east: 40, north: 0), at: Self.noon.addingTimeInterval(-120))
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults) == nil, "nothing learned yet: no tag")

        let oats = Self.meal("Oat Bowl", at: Self.noon)
        #expect(store.noteMealsLoggedHere([oats], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults))
        #expect(!store.noteMealsLoggedHere([oats], loggedTo: store.todayKey, reading: here, now: Self.noon, defaults: defaults), "once")
        #expect(try Self.keptNames(store, at: home.id) == ["Oat Bowl"])
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults)
                == MealUsualsContext(kind: .home, placeName: "Home", preferredNames: ["oat bowl"]))

        let backDated = Self.meal("Edit-day soup", at: Self.noon)
        #expect(!store.noteMealsLoggedHere([backDated], loggedTo: "2026-06-01", reading: here, now: Self.noon, defaults: defaults))
        let earlier = Self.meal("Breakfast elsewhere", at: Self.noon.addingTimeInterval(-3 * 3_600))
        #expect(!store.noteMealsLoggedHere([earlier], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults))
        let away = Self.fix(Self.home.offset(east: 400, north: 0), at: Self.noon)
        #expect(!store.noteMealsLoggedHere([Self.meal("Picnic", at: Self.noon)], loggedTo: nil, reading: away, now: Self.noon, defaults: defaults))
        #expect(store.mealUsualsContext(reading: away, now: Self.noon, defaults: defaults) == nil)
        #expect(try Self.keptNames(store, at: home.id) == ["Oat Bowl"])
    }

    /// Two places in reach: a home wins, then a place the person remembered, then a workout space; and each
    /// removed place takes its meals with it.
    @Test func aHomeWinsThenARememberedPlaceThenAWorkoutSpace() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        #expect(store.worldPlaces.remember("Studio", at: Self.home.offset(east: 30, north: 0), date: Self.noon))
        let studio = try #require(store.worldPlaces.keptPlaces.first)
        let space = WorkoutLocation(name: "Garage gym", ownedEquipment: [])
        store.settings.workoutLocations = [space]
        #expect(try store.worldSpacePins.setPin(Self.home.offset(east: 0, north: 30), for: space.id))
        let here = Self.fix(Self.home, at: Self.noon)
        let note = { (name: String) in
            store.noteMealsLoggedHere([Self.meal(name, at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults)
        }

        #expect(note("Oat bowl"))
        #expect(try Self.keptNames(store, at: home.id) == ["Oat bowl"])
        #expect(store.mealPlace(reading: here, now: Self.noon, defaults: defaults)?.kind == .home)

        #expect(store.removeWorldHome(home.id))
        #expect(try Self.keptNames(store, at: home.id).isEmpty, "the home's meals went with it")
        #expect(note("Rice bowl"))
        #expect(try Self.keptNames(store, at: studio.id) == ["Rice bowl"])
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults)
                == MealUsualsContext(kind: .rememberedPlace, placeName: "Studio", preferredNames: ["rice bowl"]))

        store.worldPlaces.forgetKeptPlaces([studio.id])
        store.worldPlaces.update { $0.forgetting([studio.id]) }
        #expect(try Self.keptNames(store, at: studio.id).isEmpty, "the remembered place's meals went with it")
        #expect(note("Protein shake"))
        #expect(try Self.keptNames(store, at: space.id) == ["Protein shake"])
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults)
                == MealUsualsContext(kind: .workoutSpace, placeName: "Garage gym", preferredNames: ["protein shake"]))

        store.forgetWorkoutSpacePin(space.id)
        #expect(try store.worldPlaces.store.deviceState().placeMeals == nil, "the space's meals went with its pin")
        #expect(note("Toast") == false && store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults) == nil)
    }

    /// A favourite place to eat reads its own meals (kept on its own path) and is never noted here.
    @Test func aPlaceToEatReadsItsOwnMeals() throws {
        let store = makeTestStore(date: Self.noon)
        let id = UUID()
        store.worldPlaces.update { state in
            ["Tonkotsu Ramen", "Gyoza", "tonkotsu ramen"].reduce(state) {
                $0.notingMeal(EatingMeal(id: UUID(), name: $1), at: id, placeID: "I-hoshi", point: Self.office)
            }
        }
        #expect(store.worldPlaces.renameEatingPlace(id, to: "Hoshi"))
        let here = Self.fix(Self.office.offset(east: 20, north: 0), at: Self.noon)
        let on = try Self.switches()
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: on)
                == MealUsualsContext(kind: .eatingPlace, placeName: "Hoshi", preferredNames: ["tonkotsu ramen", "gyoza"]))
        #expect(!store.noteMealsLoggedHere([Self.meal("Udon", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: on))
        #expect(try store.worldPlaces.store.deviceState().placeMeals == nil)
        let off = try Self.switches(eatingOut: false)
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: off) == nil)
    }

    // MARK: The gates

    /// A decoy keeps nothing and is shown nothing: not a place's meals, not the after-workout lean.
    @Test func aDecoyKeepsAndReturnsNothing() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        let here = Self.fix(Self.home, at: Self.noon)
        let oats = Self.meal("Oat bowl", at: Self.noon)
        #expect(store.noteMealsLoggedHere([oats], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults))
        store.diary.appendWorkout(Self.workout(endingAt: Self.noon.addingTimeInterval(-26 * 3_600)), date: FernletDate.dayKey(for: Self.noon.addingTimeInterval(-26 * 3_600)))
        store.diary.appendWorkout(Self.workout(endingAt: Self.noon.addingTimeInterval(-1_800)), date: store.todayKey)
        store.recentMeals = [Self.meal("Recovery shake", at: Self.noon.addingTimeInterval(-25 * 3_600))]
        #expect(store.mealUsualsContext(reading: nil, now: Self.noon, defaults: defaults)?.kind == .afterWorkout)

        store.duressSessionActive = true
        #expect(!store.noteMealsLoggedHere([Self.meal("Decoy toast", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults))
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults) == nil)
        #expect(store.mealUsualsContext(reading: nil, now: Self.noon, defaults: defaults) == nil)
        #expect(store.mealPlace(reading: here, now: Self.noon, defaults: defaults) == nil)
        store.forgetMealLoggedHere(oats.id)
        #expect(!store.worldPlaces.notePlaceMeals([EatingMeal(id: UUID(), name: "Decoy toast")], at: home.id))
        #expect(!store.worldPlaces.forgetPlaceMeals(at: [home.id]) && store.worldPlaces.placeMeals.isEmpty)
        store.duressSessionActive = false
        #expect(try Self.keptNames(store, at: home.id) == ["Oat bowl"], "the decoy wrote and removed nothing")
    }

    /// With a place's switch off nothing is kept there and nothing kept there is read: "Remember places I
    /// stop at" for homes and remembered places, the workout spaces answer (never asked counts as no) for a
    /// space. The place is decided first, so a space pinned at a home is not used while the home's switch is off.
    @Test func aSwitchOffKeepsAndReturnsNothing() throws {
        let store = makeTestStore(date: Self.noon)
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        let space = WorkoutLocation(name: "Garage gym", ownedEquipment: [])
        store.settings.workoutLocations = [space]
        #expect(try store.worldSpacePins.setPin(Self.home, for: space.id))
        let here = Self.fix(Self.home, at: Self.noon)
        let on = try Self.switches()
        #expect(store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: on))

        let placesOff = try Self.switches(places: false)
        #expect(!store.noteMealsLoggedHere([Self.meal("Soup", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: placesOff))
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: placesOff) == nil)
        #expect(try Self.keptNames(store, at: home.id) == ["Oat bowl"] && Self.keptNames(store, at: space.id).isEmpty)

        #expect(store.removeWorldHome(home.id))
        for answer in [nil, false] as [Bool?] {
            let spacesOff = try Self.switches(spaces: answer)
            #expect(!store.noteMealsLoggedHere([Self.meal("Shake", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: spacesOff))
            #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: spacesOff) == nil)
        }
        #expect(store.noteMealsLoggedHere([Self.meal("Shake", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: on))
        #expect(try Self.keptNames(store, at: space.id) == ["Shake"])
    }

    /// With no reading, or one that is stale, approximate or vague, nothing is kept and nothing is read; and
    /// asking never builds the map's location source (so it never starts location or asks for it).
    @Test func aStaleOrMissingReadingIsNeverUsedAndNeverStartsLocation() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        #expect(store.saveWorldHome(HomePlace(kind: .home, label: "Home", point: Self.home)))
        #expect(store.worldLocationIfStarted == nil, "a test store has built no location source")
        #expect(store.mealUsualsContext() == nil)
        #expect(!store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Date())]))
        #expect(store.mealUsualsContext(now: Self.noon) == nil && !store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, now: Self.noon))
        #expect(store.worldLocationIfStarted == nil, "asking built none")

        let readings = [
            Self.fix(Self.home, at: Self.noon.addingTimeInterval(-16 * 60)),
            Self.fix(Self.home, at: Self.noon.addingTimeInterval(5 * 60)),
            Self.fix(Self.home, at: Self.noon, isPrecise: false),
            Self.fix(Self.home, at: Self.noon, accuracy: 150),
            Self.fix(GeoPoint(120, 400), at: Self.noon),
        ]
        for reading in readings {
            #expect(!MealPlaceRules.isUsable(reading, at: Self.noon))
            #expect(!store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, reading: reading, now: Self.noon, defaults: defaults))
            #expect(store.mealPlace(reading: reading, now: Self.noon, defaults: defaults) == nil)
        }
        #expect(store.mealPlace(reading: nil, now: Self.noon, defaults: defaults) == nil)
        #expect(try store.worldPlaces.store.deviceState().placeMeals == nil)
        let fresh = Self.fix(Self.home, at: Self.noon.addingTimeInterval(-14 * 60), accuracy: 90)
        #expect(MealPlaceRules.isUsable(fresh, at: Self.noon))
        #expect(store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, reading: fresh, now: Self.noon, defaults: defaults))
        #expect(store.worldLocationIfStarted == nil)
        let source = store.worldLocation
        #expect(store.worldLocationIfStarted === source, "once something builds it, the peek sees it")
    }

    // MARK: Removal

    /// The toast's Undo (a deleted meal) takes the name back off the place.
    @Test func undoingAMealTakesItsNameBack() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        let here = Self.fix(Self.home, at: Self.noon)
        let oats = Self.meal("Oat bowl", at: Self.noon), toast = Self.meal("Toast", at: Self.noon)
        store.diary.appendMeal(oats, date: store.todayKey)
        store.diary.appendMeal(toast, date: store.todayKey)
        #expect(store.noteMealsLoggedHere([oats, toast], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults))
        #expect(store.deleteMeal(toast, loggedTo: store.todayKey))
        #expect(try Self.keptNames(store, at: home.id) == ["Oat bowl"])
        store.deleteMeal(oats)
        #expect(try store.worldPlaces.store.deviceState().placeMeals == nil && store.worldPlaces.placeMeals.isEmpty)
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults) == nil)
    }

    /// "Forget workout-space locations" forgets the meals logged at every space; "Delete all of it" keeps the
    /// homes but not their meals; the lock reset's reach takes everything.
    @Test func theClearingPathsTakeTheMeals() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        let space = WorkoutLocation(name: "Garage gym", ownedEquipment: [])
        store.settings.workoutLocations = [space]
        #expect(try store.worldSpacePins.setPin(Self.office, for: space.id))
        let atHome = Self.fix(Self.home, at: Self.noon), atSpace = Self.fix(Self.office, at: Self.noon)
        #expect(store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, reading: atHome, now: Self.noon, defaults: defaults))
        #expect(store.noteMealsLoggedHere([Self.meal("Shake", at: Self.noon)], loggedTo: nil, reading: atSpace, now: Self.noon, defaults: defaults))

        #expect(store.forgetAllWorkoutSpacePins())
        #expect(try Self.keptNames(store, at: space.id).isEmpty && Self.keptNames(store, at: home.id) == ["Oat bowl"])

        #expect(store.deleteAllWorldPlaces(now: Self.noon))
        #expect(try store.worldPlaces.store.deviceState().placeMeals == nil && store.worldPlaces.placeMeals.isEmpty)
        #expect(store.worldPlaces.homes.homes.map(\.id) == [home.id], "the home stays; its meals do not")

        #expect(store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, reading: atHome, now: Self.noon, defaults: defaults))
        store.deleteWorldPlacesForLockReset()
        #expect(try store.worldPlaces.store.deviceState() == .empty && store.worldPlaces.placeMeals.isEmpty)
    }

    // MARK: After a workout

    /// For two hours after a workout the row leans toward the recent meals logged within two hours after
    /// earlier workouts; a known place with meals wins over it, and a place that has learned nothing leaves it.
    @Test func theTwoHoursAfterAWorkoutLeanTowardAfterWorkoutMeals() throws {
        let store = makeTestStore(date: Self.noon)
        let defaults = try Self.switches()
        let yesterdaysEnd = Self.noon.addingTimeInterval(-24 * 3_600)
        store.diary.appendWorkout(Self.workout(endingAt: yesterdaysEnd), date: FernletDate.dayKey(for: yesterdaysEnd))
        store.recentMeals = [
            Self.meal("Late snack", at: yesterdaysEnd.addingTimeInterval(2.5 * 3_600)),
            Self.meal("Protein Shake ", at: yesterdaysEnd.addingTimeInterval(1_800)),
            Self.meal("Pasta", at: yesterdaysEnd.addingTimeInterval(-3 * 3_600)),
        ]
        #expect(store.mealUsualsContext(reading: nil, now: Self.noon, defaults: defaults) == nil, "no workout ended in the last two hours")

        store.diary.appendWorkout(Self.workout(endingAt: Self.noon.addingTimeInterval(-45 * 60)), date: store.todayKey)
        let lean = MealUsualsContext(kind: .afterWorkout, placeName: nil, preferredNames: ["protein shake"])
        #expect(store.mealUsualsContext(reading: nil, now: Self.noon, defaults: defaults) == lean)
        #expect(store.mealUsualsContext(reading: nil, now: Self.noon.addingTimeInterval(76 * 60), defaults: defaults) == nil, "two hours and a minute after it ended")

        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        #expect(store.saveWorldHome(home))
        let here = Self.fix(Self.home, at: Self.noon)
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults) == lean, "home has learned nothing yet")
        #expect(store.noteMealsLoggedHere([Self.meal("Oat bowl", at: Self.noon)], loggedTo: nil, reading: here, now: Self.noon, defaults: defaults))
        #expect(store.mealUsualsContext(reading: here, now: Self.noon, defaults: defaults)?.kind == .home, "a known place wins")
    }

    /// Just after midnight a workout that ended before it still counts, and so does a past meal logged
    /// after midnight following a workout that ended the evening before.
    @Test func aWorkoutBeforeMidnightStillCountsAfterIt() throws {
        let midnight = Calendar.current.startOfDay(for: Self.noon)
        let now = midnight.addingTimeInterval(30 * 60)
        let store = makeTestStore(date: now)
        let defaults = try Self.switches()
        #expect(MealPlaceRules.dayKeys(around: now) == [store.todayKey, FernletDate.dayKey(for: midnight.addingTimeInterval(-60))])
        #expect(MealPlaceRules.dayKeys(around: Self.noon).count == 1)

        let tonight = midnight.addingTimeInterval(-20 * 60)
        store.diary.appendWorkout(Self.workout(endingAt: tonight), date: FernletDate.dayKey(for: tonight))
        let lastNight = tonight.addingTimeInterval(-24 * 3_600)
        store.diary.appendWorkout(Self.workout(endingAt: lastNight), date: FernletDate.dayKey(for: lastNight))
        store.recentMeals = [Self.meal("Recovery oats", at: lastNight.addingTimeInterval(30 * 60))]
        #expect(FernletDate.dayKey(for: lastNight) != FernletDate.dayKey(for: lastNight.addingTimeInterval(30 * 60)), "the meal is on the next day")
        #expect(store.mealUsualsContext(reading: nil, now: now, defaults: defaults)
                == MealUsualsContext(kind: .afterWorkout, placeName: nil, preferredNames: ["recovery oats"]))
    }

    // MARK: The rules, on plain values

    /// A meal counts as after a workout from the moment it ended until two hours later; names are folded as
    /// the Recent meals dedupe folds them, so the row's ranker matches them.
    @Test func afterWorkoutNamesAreFoldedAndBounded() {
        let end = Self.noon
        #expect(MealPlaceRules.follows(end, at: end) && MealPlaceRules.follows(end, at: end.addingTimeInterval(7_200)))
        #expect(!MealPlaceRules.follows(end, at: end.addingTimeInterval(-1)) && !MealPlaceRules.follows(end, at: end.addingTimeInterval(7_201)))
        #expect(MealPlaceRules.isAfterWorkout([end.addingTimeInterval(-90_000), end.addingTimeInterval(-600)], now: end))
        #expect(!MealPlaceRules.isAfterWorkout([], now: end))
        let meals = [Self.meal("  Café Latte ", at: end.addingTimeInterval(600)), Self.meal("cafe latte", at: end.addingTimeInterval(900)),
                     Self.meal("Bagel", at: end.addingTimeInterval(-600)), Self.meal("   ", at: end.addingTimeInterval(700))]
        #expect(MealPlaceRules.namesAfterWorkouts(meals: meals, workoutEnds: [end]) == ["cafe latte"])
        #expect(MealUsuals.foldedName("  Café Latte ") == "cafe latte")
        #expect(FernletStore.dedupedRecentMeals(from: Array(meals.prefix(2))).count == 1, "the dedupe folds the same two names to one")

        let many = (0..<80).map { Self.meal("meal \($0)", at: end.addingTimeInterval(-Double($0) * 86_400)) }
        let keys = MealPlaceRules.workoutDayKeys(for: many)
        #expect(keys.count == MealPlaceRules.maxWorkoutDays && keys.first == FernletDate.dayKey(for: end))
        #expect(MealPlaceRules.namesAfterWorkouts(meals: many, workoutEnds: many.map { $0.loggedAt.addingTimeInterval(-60) }).count
                == MealPlaceRules.maxRecentMeals)
    }
}

/// Where the meal names kept with a place may be named in shipping code: the model, the keeper that mirrors
/// it, and the one store file that notes and reads it. Nothing that builds an export, a backup, a sync
/// record, a widget or an extension names them, and the store file never reaches for the location source
/// that would start location. The on-device meal photo hint (owner, 2026-12-14) is handed a few names by
/// that store file: its payload writes the field's name in the audit log and never touches the book.
struct MealPlacesBoundaryTests {
    /// The only shipping files that may name the meal book or its field.
    static let bookFiles: Set<String> = [
        "FernletKit/Sources/WorldMapStore/PlaceMealBook.swift",
        "FernletKit/Sources/WorldMapStore/PlaceLogDocuments.swift",
        "FernletKit/Sources/WorldMapStore/PlaceLogStore.swift",
        "App/Fernlet/World/Places/WorldPlacesKeeper.swift",
        "App/Fernlet/FernletStore+MealPlaces.swift",
    ]

    /// The payload whose audit log entry carries the field's name.
    static let auditNameFile = "FernletKit/Sources/AIContext/MealPhotoPayload.swift"

    /// Repo-relative paths of the shipping Swift files whose text holds any of `tokens`.
    static func files(naming tokens: [String]) throws -> Set<String> {
        var found: Set<String> = []
        var scanned = 0
        for relative in MapAndLocationConfinementBoundaryTests.shippingRoots {
            let rootURL = RepoRoot.url.appendingPathComponent(relative)
            let base = rootURL.standardizedFileURL.path
            guard let walker = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else {
                Issue.record("cannot walk \(relative)")
                continue
            }
            for case let url as URL in walker where url.pathExtension == "swift" {
                scanned += 1
                let source = try String(contentsOf: url, encoding: .utf8)
                guard tokens.contains(where: { source.contains($0) }) else { continue }
                found.insert(relative + String(url.standardizedFileURL.path.dropFirst(base.count)))
            }
        }
        #expect(scanned > 500, "scanned only \(scanned) shipping Swift files; a root moved")
        return found
    }

    @Test func theMealBookIsNamedOnlyWhereItIsKeptAndRead() throws {
        let namers = try Self.files(naming: ["PlaceMealBook", "placeMeals", "mealBook"])
        #expect(namers == Self.bookFiles.union([Self.auditNameFile]), "the meal book's namers drifted: \(namers.sorted())")
        let payload = MeshRoutedSourceScan.codeOnly(try RepoRoot.source(Self.auditNameFile))
            .replacingOccurrences(of: "\"placeMeals\"", with: "")
        for token in ["PlaceMealBook", "placeMeals", "mealBook"] {
            #expect(!payload.contains(token), "the photo payload reaches the meal book itself: \(token)")
        }
    }

    @Test func theUsualsContextStaysInTheApp() throws {
        let namers = try Self.files(naming: ["MealUsualsContext", "mealUsualsContext", "noteMealsLoggedHere"])
        #expect(namers.contains("App/Fernlet/FernletStore+MealPlaces.swift"))
        for file in namers {
            #expect(file.hasPrefix("App/Fernlet/"), "\(file) names the usuals context outside the app target")
        }
    }

    /// The store file reads only a reading already taken: it never names the property that builds the
    /// location source, nor the homes accessor whose DEBUG scenes read it.
    @Test func theStoreFileNeverBuildsTheLocationSource() throws {
        let code = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore+MealPlaces.swift"))
        #expect(code.contains("worldLocationIfStarted?.latest"))
        #expect(!code.replacingOccurrences(of: "worldLocationIfStarted", with: "").contains("worldLocation"))
        #expect(!code.contains("worldHomes") && !code.contains("requestLocation") && !code.contains("startForeground"))
        let store = try RepoRoot.source("App/Fernlet/FernletStore.swift")
        // The peek is the one the Settings branch built (game-feel integration, 2026-12-02): a flag raised once,
        // where the source is built, and a read that hands the source over only after that.
        #expect(store.components(separatedBy: "worldLocationStarted = true").count == 2, "raised once, where the source is built")
        #expect(store.contains("var worldLocationIfStarted: WorldLocationSource? { worldLocationStarted ? worldLocation : nil }"),
                "the peek no longer waits for the source to be built")
    }

    /// The names handed to the row's ranker are folded by the ranker's own fold, which is the Recent meals
    /// dedupe's: the store file folds nowhere else.
    @Test func theNamesAreFoldedByTheRankersOwnFold() throws {
        let fold = ".folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)"
        #expect(try RepoRoot.source("App/Fernlet/FoodPlanning.swift").contains(fold))
        #expect(try RepoRoot.source("App/Fernlet/World/Food/MealUsuals.swift").contains(fold))
        let code = MeshRoutedSourceScan.codeOnly(try RepoRoot.source("App/Fernlet/FernletStore+MealPlaces.swift"))
        #expect(code.components(separatedBy: "MealUsuals.foldedName(").count == 3 && !code.contains(".folding("))
    }
}
