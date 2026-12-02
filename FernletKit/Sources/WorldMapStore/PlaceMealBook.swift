import Foundation

/// The names of the meals logged at the known places that are not places to eat (owner-approved
/// 2026-12-02, option A: "known places and after a workout"): a home, the hotel of a stay, a place the
/// person asked Fernlet to remember, a workout space. Log meal's row of usual meals leans toward the meals
/// logged where the person is.
///
/// Per place, only its id and the meals: each meal's id (so a meal is noted once, and an Undo takes it
/// back) and its name. Never a time, a day or a coordinate: where a place is stays with the place itself
/// (the homes, the remembered places, the workout-space pins). A place to eat keeps its own meals
/// (``EatingPlace/meals``).
///
/// Kept in the places file's device side (``PlaceDeviceState/placeMeals``), sealed on this iPhone: never
/// synced, backed up, exported, shared, given to the AI or sent anywhere; a decoy reads and writes none of
/// it; every wipe, "Delete all of it" and an app-lock reset delete it, and a place's meals go with the
/// place. Plain values, so the rules are tested without a vault.
///
/// Bounded: at most ``maxMeals`` meals a place (the oldest go first) and ``maxPlaces`` places (the place
/// noted longest ago goes first).
///
/// Frozen at rest: `places`, `id` and `meals` are field names.
public nonisolated struct PlaceMealBook: Codable, Equatable, Sendable {
    /// The most meals remembered per place (a place to eat's own cap).
    public static let maxMeals = EatingPlace.maxMeals
    /// The most places with meals kept.
    public static let maxPlaces = 100
    /// No meals anywhere.
    public static let empty = PlaceMealBook(places: [])

    /// The meals logged at one known place.
    public struct Place: Codable, Equatable, Identifiable, Sendable {
        /// The place's id: the home's or hotel's, the remembered place's, or the workout space's.
        public let id: UUID
        /// The meals logged there, oldest first, at most ``PlaceMealBook/maxMeals``.
        public var meals: [EatingMeal]

        /// The place `id` with `meals`.
        public init(id: UUID, meals: [EatingMeal]) {
            self.id = id
            self.meals = Array(meals.suffix(PlaceMealBook.maxMeals))
        }
    }

    /// The places with meals, the one noted longest ago first.
    public var places: [Place]

    /// A book of `places` (the newest ``maxPlaces``; a place with no meals is left out).
    public init(places: [Place]) {
        self.places = Array(places.filter { !$0.meals.isEmpty }.suffix(Self.maxPlaces))
    }

    /// Whether no place has a meal.
    public var isEmpty: Bool { places.isEmpty }

    /// The meals logged at place `id`, oldest first (none when it has none).
    public func meals(at id: UUID) -> [EatingMeal] {
        places.first { $0.id == id }?.meals ?? []
    }

    /// Whether the meal `mealID` is noted at any place.
    public func hasNoted(_ mealID: UUID) -> Bool {
        places.contains { place in place.meals.contains { $0.id == mealID } }
    }

    /// This book with `meal` noted at place `id`: once anywhere, never a meal with no name; the place's
    /// oldest meal dropped past ``maxMeals``, and the place noted longest ago dropped past ``maxPlaces``.
    public func noting(_ meal: EatingMeal, at id: UUID) -> PlaceMealBook {
        guard !meal.name.isEmpty, !hasNoted(meal.id) else { return self }
        var next = self
        let place = Place(id: id, meals: meals(at: id) + [meal])
        next.places.removeAll { $0.id == id }
        next.places.append(place)
        if next.places.count > Self.maxPlaces { next.places.removeFirst(next.places.count - Self.maxPlaces) }
        return next
    }

    /// This book without the meal `mealID` (the meal was deleted, or its log undone); a place left with no
    /// meal goes.
    public func forgettingMeal(_ mealID: UUID) -> PlaceMealBook {
        guard hasNoted(mealID) else { return self }
        var next = self
        for index in next.places.indices { next.places[index].meals.removeAll { $0.id == mealID } }
        next.places.removeAll { $0.meals.isEmpty }
        return next
    }

    /// This book without the places `ids` (each was removed: a home, a hotel stay, a remembered place, a
    /// workout space or its pin).
    public func forgetting(_ ids: Set<UUID>) -> PlaceMealBook {
        guard !ids.isEmpty else { return self }
        var next = self
        next.places.removeAll { ids.contains($0.id) }
        return next
    }
}

extension PlaceDeviceState {
    /// The meals logged at the known places that are not places to eat (none until one is noted).
    public var mealBook: PlaceMealBook { placeMeals ?? .empty }

    /// This state with `book` as the known places' meals (nothing kept for an empty book).
    public func withMealBook(_ book: PlaceMealBook) -> PlaceDeviceState {
        var next = self
        next.placeMeals = book.isEmpty ? nil : book
        return next
    }

    /// This state with `meal` noted at the known place `id` (``PlaceMealBook/noting(_:at:)``).
    public func notingMeal(_ meal: EatingMeal, atPlace id: UUID) -> PlaceDeviceState {
        withMealBook(mealBook.noting(meal, at: id))
    }

    /// This state without the meal `mealID` in the known places' meals (the meal was deleted, or its log
    /// undone). A place to eat's own meals are untouched.
    public func forgettingPlaceMeal(_ mealID: UUID) -> PlaceDeviceState {
        withMealBook(mealBook.forgettingMeal(mealID))
    }

    /// This state without the meals kept for the places `ids` (each place was removed).
    public func forgettingPlaceMeals(at ids: Set<UUID>) -> PlaceDeviceState {
        withMealBook(mealBook.forgetting(ids))
    }
}
