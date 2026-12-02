import CryptoKit
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The names of the meals logged at a known place (owner-approved 2026-12-02, option A): the book's
/// bounds, what removes a meal or a place from it, and how it rides the places file's device side, a file
/// sealed before the field existed included.
@MainActor
struct PlaceMealBookTests {
    private static let home = GeoPoint(45.5205, -122.6255)
    private static let cafe = GeoPoint(45.5047, -122.6359)
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)

    private static func meal(_ name: String) -> EatingMeal {
        EatingMeal(id: UUID(), name: name)
    }

    // MARK: The book

    /// A meal is noted once anywhere, never without a name, and a place keeps its newest 30.
    @Test func aMealIsNotedOnceAndAPlaceKeepsItsNewestThirty() {
        let place = UUID(), other = UUID()
        let oats = Self.meal("Oat bowl")
        var book = PlaceMealBook.empty.noting(oats, at: place)
        #expect(book.noting(oats, at: place) == book, "once at its place")
        #expect(book.noting(oats, at: other) == book, "and once anywhere")
        #expect(book.noting(Self.meal("   "), at: place) == book, "a meal with no name is not kept")
        #expect(book.meals(at: place) == [oats] && book.meals(at: other).isEmpty)
        for index in 0..<(PlaceMealBook.maxMeals + 4) { book = book.noting(Self.meal("meal \(index)"), at: place) }
        let kept = book.meals(at: place)
        #expect(kept.count == PlaceMealBook.maxMeals && PlaceMealBook.maxMeals == 30)
        #expect(kept.first?.name == "meal 4" && kept.last?.name == "meal 33", "the oldest go first")
        #expect(!book.hasNoted(oats.id))
    }

    /// At most 100 places: the place noted longest ago goes first, and noting at a place makes it the newest.
    @Test func thePlaceNotedLongestAgoGoesFirst() {
        let first = UUID(), second = UUID()
        var book = PlaceMealBook.empty.noting(Self.meal("a"), at: first).noting(Self.meal("b"), at: second)
        book = book.noting(Self.meal("c"), at: first)
        #expect(book.places.map(\.id) == [second, first], "noting again moves a place to the newest end")
        for _ in 0..<(PlaceMealBook.maxPlaces - 1) { book = book.noting(Self.meal("x"), at: UUID()) }
        #expect(book.places.count == PlaceMealBook.maxPlaces)
        #expect(book.meals(at: second).isEmpty, "the place noted longest ago went")
        #expect(book.meals(at: first).map(\.name) == ["a", "c"])
        #expect(PlaceMealBook(places: [PlaceMealBook.Place(id: UUID(), meals: [])]).isEmpty, "a place with no meals is left out")
    }

    /// A deleted meal leaves no name (a place left with none goes), and a removed place takes its meals.
    @Test func aMealOrAPlaceCanBeForgotten() {
        let place = UUID(), other = UUID()
        let oats = Self.meal("Oat bowl"), toast = Self.meal("Toast"), soup = Self.meal("Soup")
        let book = PlaceMealBook.empty.noting(oats, at: place).noting(toast, at: place).noting(soup, at: other)
        #expect(book.forgettingMeal(oats.id).meals(at: place) == [toast])
        #expect(book.forgettingMeal(soup.id).places.map(\.id) == [place], "a place left with no meal goes")
        #expect(book.forgettingMeal(UUID()) == book)
        #expect(book.forgetting([place]).places.map(\.id) == [other])
        #expect(book.forgetting([]) == book && book.forgetting([place, other]).isEmpty)
    }

    // MARK: The device side

    /// What is sealed for a place is its id and each meal's id and name: no time, no day, no coordinate.
    @Test func onlyIdsAndNamesAreKept() throws {
        let state = PlaceDeviceState.empty.notingMeal(Self.meal("Oat bowl"), atPlace: UUID())
        let data = try JSONEncoder().encode(try #require(state.placeMeals))
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["places"])
        let place = try #require((object["places"] as? [[String: Any]])?.first)
        #expect(Set(place.keys) == ["id", "meals"])
        let meal = try #require((place["meals"] as? [[String: Any]])?.first)
        #expect(Set(meal.keys) == ["id", "name"])
    }

    /// A device side sealed before the field existed reads as it was, with no meals; a state with none
    /// writes no field at all (so an older build's file and this build's are the same bytes); and a state
    /// with meals reads back whole.
    @Test func anOlderSealedStateReadsWithNoMeals() throws {
        let older = Data(#"{"schemaVersion":2,"known":[],"pending":[],"newPlaces":[]}"#.utf8)
        let read = try JSONDecoder().decode(PlaceDeviceState.self, from: older)
        #expect(read == .empty && read.placeMeals == nil && read.mealBook.isEmpty && !read.needsMigration)

        let book = HomeBook.empty.savingHome(HomePlace(kind: .home, label: "Home", point: Self.home))
        let eating = EatingPlace(placeID: "I-x", point: Self.cafe).noting(Self.meal("Ramen"))
        let before = PlaceDeviceState(known: [], pending: [], newPlaces: [], homes: book, restaurants: [eating])
        let sealed = String(decoding: try JSONEncoder().encode(before), as: UTF8.self)
        #expect(!sealed.contains("placeMeals"), "nothing kept: no field written")
        #expect(try JSONDecoder().decode(PlaceDeviceState.self, from: Data(sealed.utf8)) == before)

        let after = before.notingMeal(Self.meal("Oat bowl"), atPlace: try #require(book.homes.first).id)
        let again = try JSONDecoder().decode(PlaceDeviceState.self, from: JSONEncoder().encode(after))
        #expect(again == after && again.mealBook.places.count == 1 && again.eatingPlaces == [eating])
        let oats = try #require(after.mealBook.places.first?.meals.first)
        #expect(after.forgettingPlaceMeal(oats.id) == before, "the last meal gone: no field again")
    }

    /// A home that is removed or replaced, and a hotel stay that ends, take the meals logged there; a home
    /// that is renamed or moved keeps them.
    @Test func aRemovedHomeOrAnEndedStayTakesItsMeals() throws {
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        let hotel = HomePlace(kind: .hotel, label: "Ace", point: Self.cafe)
        let book = HomeBook.empty.savingHome(home).checkingIn(hotel)
        let state = PlaceDeviceState.empty.withHomes(book)
            .notingMeal(Self.meal("Oat bowl"), atPlace: home.id).notingMeal(Self.meal("Club sandwich"), atPlace: hotel.id)
        #expect(state.mealBook.places.count == 2)
        var renamed = home
        renamed.label = "The flat"
        #expect(state.withHomes(book.savingHome(renamed)).mealBook == state.mealBook)
        let checkedOut = state.withHomes(book.checkedOut)
        #expect(checkedOut.mealBook.places.map(\.id) == [home.id], "the stay ended: its meals went")
        let removed = state.withHomes(book.removing(home.id))
        #expect(removed.mealBook.places.map(\.id) == [hotel.id])
        #expect(state.withHomes(.empty).placeMeals == nil)
    }

    /// A place forgotten on the device side (deleted in Where you've been, or its last visit deleted) takes
    /// the meals logged there, as it takes its place to eat and its building.
    @Test func aForgottenPlaceTakesItsMeals() {
        let office = UUID(), gym = UUID()
        let state = PlaceDeviceState.empty.notingMeal(Self.meal("Salad"), atPlace: office).notingMeal(Self.meal("Shake"), atPlace: gym)
        #expect(state.forgetting([office]).mealBook.places.map(\.id) == [gym])
        #expect(state.forgettingPlaces([PlaceRecord(id: gym, label: "Gym", point: Self.cafe)]).mealBook.places.map(\.id) == [office])
        #expect(state.forgettingPlaceMeals(at: [office, gym]).placeMeals == nil)
    }

    // MARK: The files

    /// The meals stay through a fold, go with "Delete all of it" (the homes stay, their meals do not) and
    /// with the lock reset's reach.
    @Test func theMealsStayThroughAFoldAndGoWithDeleteAllOfIt() throws {
        let vault = WorldMapVault.ephemeral()
        let store = PlaceLogStore(vault: vault)
        let key = SymmetricKey(size: .bits256)
        let home = HomePlace(kind: .home, label: "Home", point: Self.home)
        let book = HomeBook.empty.savingHome(home)
        let oats = Self.meal("Oat bowl")
        try store.saveDeviceState(PlaceDeviceState.empty.withHomes(book).learning(PlaceRecord(point: Self.cafe), at: Self.now)
            .notingMeal(oats, atPlace: home.id))
        _ = try store.fold(hubKey: key, now: Self.now)
        let folded = try store.deviceState()
        #expect(!folded.waitsForFold && folded.mealBook.meals(at: home.id) == [oats], "a fold keeps the meals on the device side")
        #expect(store.deleteAll())
        #expect(try store.deviceState() == PlaceDeviceState.empty.withHomes(book), "Delete all of it keeps the homes, not their meals")
        try store.updateDeviceState { $0.notingMeal(oats, atPlace: home.id) }
        #expect(try store.deviceState().mealBook.hasNoted(oats.id))
        #expect(store.deleteEverything())
        #expect(try store.deviceState() == .empty)
        #expect(vault.clearAll())
    }
}
