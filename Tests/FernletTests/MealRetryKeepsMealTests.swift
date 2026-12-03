import Foundation
import Testing
import AIContext
import FernletDomainModel
import FoodCatalog
#if canImport(UIKit)
import UIKit
#endif
@testable import Fernlet

/// The Food page's "Retry oldest" re-estimates a meal without losing what the person gave it, and is
/// offered only while a retry could use the on-device model (state-machine map 2026-11-30,
/// `meal-ai-retry#0` and `#1`).
///
/// It used to delete the meal (and its sealed photo) and re-log `meal.name` with no meal type, so the
/// meal came back without its photo, possibly in another slot, at the retry's time; and the card
/// showed with AI off or on an iPhone that cannot run it, where Retry only logged the same rough
/// guess again and the card never cleared. Owner's picks (2026-11-30): hide the card until AI can run;
/// keep the photo, slot and time; leave the meal alone when the retry comes back with the same guess.
@MainActor
struct MealRetryKeepsMealTests {
    /// A one-food catalog the normal path binds by exact name, so the retry resolves without a model.
    private static func catalog() -> FoodCatalog {
        FoodCatalog(source: InMemoryBundledFoodSource([FoodItem(
            name: "Cheese cheddar",
            servingSize: 100,
            servingUnit: "g",
            macros: Macros(protein: 25, carbs: 1, fat: 33),
            micronutrients: Micronutrients(),
            category: "Survey (FNDDS)",
            source: .usda,
            dataType: .survey,
            tags: []
        )]))
    }

    private static func meal(_ name: String, _ type: MealType, protein: Int) -> Meal {
        Meal(name: name, mealType: type, macros: Macros(protein: protein, carbs: 10, fat: 5),
             quality: .ok, confidence: "low", note: "", source: "test")
    }

    private static func capable(_ on: Bool) -> StaticAIDeviceCapabilityProvider {
        StaticAIDeviceCapabilityProvider(AIDeviceCapability(onDeviceFoundationModels: on))
    }

    // MARK: - #0: the retried meal keeps its photo, slot and time

    @Test func carryOverKeepsPhotoSlotAndTime() {
        var original = Self.meal("pho", .dinner, protein: 1)
        original.photoID = UUID()
        original.loggedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let resolved = [
            Self.meal("pho", .lunch, protein: 20),
            Self.meal("spring rolls", .snack, protein: 4),
        ]
        let resolution = MealResolution(meals: resolved, createdRecipes: [], confidence: .high, isFallback: false)
        let kept = FernletStore.retriedResolution(resolution, keeping: original)
        #expect(kept.meals.count == 2)
        for meal in kept.meals {
            #expect(meal.photoID == original.photoID)
            #expect(meal.mealType == .dinner)
            #expect(meal.loggedAt == original.loggedAt)
        }
        #expect(kept.meals.map(\.macros) == resolved.map(\.macros), "only the person's own fields carry over")
    }

    @Test func onlyABetterAnswerReplacesTheRoughGuess() {
        let meal = Self.meal("pho", .dinner, protein: 1)
        #expect(FernletStore.retryImproves(on: MealResolution(meals: [meal], createdRecipes: [], confidence: .high, isFallback: false)))
        #expect(!FernletStore.retryImproves(on: MealResolution(meals: [meal], createdRecipes: [], confidence: .low, isFallback: true)))
        #expect(!FernletStore.retryImproves(on: MealResolution(meals: [], createdRecipes: [], confidence: .high, isFallback: false)))
    }

    /// End to end on today: the rough guess is replaced in its own slot, keeps its photo id and time,
    /// the sealed photo survives, and the record clears.
    @Test func retryKeepsTodaysMealPhotoAndSlot() async throws {
        let store = makeTestStore(foodCatalog: Self.catalog())
        store.settings.aiStatus = .ready
        store.aiCapabilityProvider = Self.capable(true)
        let roughGuess = store.addMeal(from: "cheese cheddar", type: .dinner)
        let photoID = try #require(Self.savedPhoto(in: store))
        #expect(store.attachMealPhoto(mealID: roughGuess.id, photoID: photoID))
        let logged = try #require(store.day.meals.first { $0.id == roughGuess.id })
        store.queueMealRetry(logged)

        await store.retryOldestMeal()

        #expect(!store.day.meals.contains { $0.id == roughGuess.id }, "the rough guess was replaced")
        let retried = try #require(store.day.meals.first)
        #expect(store.day.meals.count == 1)
        #expect(retried.photoID == photoID)
        #expect(retried.mealType == .dinner)
        #expect(retried.loggedAt == logged.loggedAt)
        #expect(store.mealPhotoHasSealedFile(for: photoID), "the sealed photo is never deleted by a retry")
        #expect(store.pendingRetryCount == 0)
    }

    // MARK: - The replaced guess leaves Recent (owner's yes, 2026-12-03)

    /// One log stays one in Recent and is no usual: the guess a retry replaced used to stay there beside
    /// the new row, so the pair read as two logs of the same food.
    @Test func retryTakesTodaysGuessOutOfRecent() async throws {
        let store = makeTestStore(foodCatalog: Self.catalog())
        store.settings.aiStatus = .ready
        store.aiCapabilityProvider = Self.capable(true)
        let roughGuess = store.addMeal(from: "cheese cheddar", type: .dinner)
        store.queueMealRetry(roughGuess)
        #expect(store.recentMeals.map(\.id) == [roughGuess.id], "precondition: the guess is in Recent")

        await store.retryOldestMeal()

        let retried = try #require(store.day.meals.first)
        #expect(retried.id != roughGuess.id, "precondition: the guess was replaced")
        #expect(store.recentMeals.map(\.id) == [retried.id])
        let suite = "test.mealRetryRecent.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(store.mealUsualsBoard(defaults: defaults).usuals(for: .dinner).isEmpty, "one log is not a usual")
    }

    /// The same for a guess logged to a past day; another log of the same food stays in Recent.
    @Test func retryTakesAPastDaysGuessOutOfRecent() async throws {
        let store = makeTestStore(foodCatalog: Self.catalog())
        store.settings.aiStatus = .ready
        store.aiCapabilityProvider = Self.capable(true)
        let pastDay = "2020-01-01"
        let kept = store.addMeal(from: "cheese cheddar", type: .lunch)
        let roughGuess = store.addMeal(from: "cheese cheddar", type: .dinner, date: pastDay)
        store.queueMealRetry(roughGuess, dayKey: pastDay)

        await store.retryOldestMeal()

        let retried = try #require(store.loadDay(for: pastDay).meals.first)
        #expect(retried.id != roughGuess.id, "precondition: the guess was replaced")
        #expect(Set(store.recentMeals.map(\.id)) == [kept.id, retried.id])
    }

    // MARK: - #1: offered only while a retry could use AI

    @Test func cardHidesWhileARetryCannotUseAI() {
        let store = makeTestStore(foodCatalog: Self.catalog())
        store.queueMealRetry(store.addMeal(from: "cheese cheddar"))
        #expect(store.pendingRetryCount == 1)

        store.settings.aiStatus = .off
        store.aiCapabilityProvider = Self.capable(true)
        #expect(store.offeredMealRetryCount == 0, "the person's AI switch is off")

        store.settings.aiStatus = .ready
        store.aiCapabilityProvider = Self.capable(false)
        #expect(store.offeredMealRetryCount == 0, "this iPhone cannot run the model")

        store.aiCapabilityProvider = Self.capable(true)
        #expect(store.offeredMealRetryCount == 1, "the card comes back once a retry could use AI")
        #expect(store.pendingRetryCount == 1, "the meal stayed queued throughout")
    }

    /// With AI unable to run, Retry does nothing at all: the meal, its photo link and the record stay.
    @Test func retryDoesNothingWhileAICannotRun() async throws {
        let store = makeTestStore(foodCatalog: Self.catalog())
        store.settings.aiStatus = .ready
        store.aiCapabilityProvider = Self.capable(false)
        let roughGuess = store.addMeal(from: "cheese cheddar", type: .dinner)
        store.queueMealRetry(roughGuess)
        let before = store.day.meals
        let recentBefore = store.recentMeals

        await store.retryOldestMeal()

        #expect(store.day.meals == before)
        #expect(store.recentMeals == recentBefore)
        #expect(store.pendingRetryCount == 1)
    }

    private static func savedPhoto(in store: FernletStore) -> UUID? {
        #if canImport(UIKit)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        return store.saveMealPhoto(image)
        #else
        return nil
        #endif
    }
}
