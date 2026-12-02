import FernletDomainModel
import Foundation
import Testing
import WorldMapStore
@testable import Fernlet

/// The blue button's arrival offers at a restaurant or a gym (owner's picks N1 to N7, 2026-11-27): the drive-end
/// lookup's kinds per switch, the foreground stop lookup's hand-off, the rule order, the gym's plan-due and no-plan
/// choices, the words without a place name, and when the offer goes.
@MainActor
struct WorldArrivalOfferTests {
    private static let end = GeoPoint(45.5047, -122.6359)
    private static let now = Date(timeIntervalSince1970: 2_000_000_000)

    // MARK: The switches and the drive-end kinds (N1-B, N5-B)

    /// A drive's end asks only for the kinds whose switch is on: hotels and gyms ride "Remember places I stop at",
    /// restaurants "Remember places I eat out"; with both off it asks nothing.
    @Test func theDriveEndAsksOnlyForTheKindsWhoseSwitchIsOn() {
        #expect(WorldArrivalRules.driveEndCategories(remembersPlaces: true, remembersEatingOut: true) == [.hotel, .restaurant, .gym])
        #expect(WorldArrivalRules.driveEndCategories(remembersPlaces: true, remembersEatingOut: false) == [.hotel, .gym])
        #expect(WorldArrivalRules.driveEndCategories(remembersPlaces: false, remembersEatingOut: true) == [.restaurant])
        #expect(WorldArrivalRules.driveEndCategories(remembersPlaces: false, remembersEatingOut: false).isEmpty)
        #expect(WorldArrivalRules.allows(.restaurant, remembersPlaces: false, remembersEatingOut: true))
        #expect(!WorldArrivalRules.allows(.restaurant, remembersPlaces: true, remembersEatingOut: false))
        #expect(WorldArrivalRules.allows(.gym, remembersPlaces: true, remembersEatingOut: false))
        #expect(!WorldArrivalRules.allows(.gym, remembersPlaces: false, remembersEatingOut: true))
    }

    /// The store reads the kinds from the Home map switches; with every switch off the gate asks nothing, and an
    /// offer whose own switch is off is never held. A wipe's hand-off forgets what is held.
    @Test func theStoreReadsTheSwitchesAndKeepsTheHotelGate() throws {
        let defaults = try #require(UserDefaults(suiteName: "WorldArrivalOfferTests.\(UUID().uuidString)"))
        let store = makeTestStore()
        #expect(store.worldDriveEndCategories(defaults: defaults) == [.hotel, .restaurant, .gym], "both on by default")
        WorldMapPreferences.setRemembersPlaces(false, in: defaults)
        #expect(store.worldDriveEndCategories(defaults: defaults) == [.restaurant])
        #expect(store.worldArrivalSwitchIsOn(.restaurant, defaults: defaults) && !store.worldArrivalSwitchIsOn(.gym, defaults: defaults))
        WorldMapPreferences.setRemembersEatingOut(false, in: defaults)
        #expect(store.worldDriveEndCategories(defaults: defaults).isEmpty)
        #expect(!store.worldHotelLookupAllowed(at: Self.end, defaults: defaults), "every switch off: nothing asked")
        store.worldArrivalFound(Self.offer(.restaurant), defaults: defaults)
        #expect(store.worldLocation.hotelOffers.arrival == nil)
        WorldMapPreferences.setRemembersEatingOut(true, in: defaults)
        store.worldArrivalFound(Self.offer(.gym), defaults: defaults)
        #expect(store.worldLocation.hotelOffers.arrival == nil, "a gym rides Remember places I stop at, which is off")
        store.worldLocation.hotelOffers.arrive(Self.offer(.restaurant))
        store.worldArrivalFound(nil, defaults: defaults)
        #expect(store.worldLocation.hotelOffers.arrival == nil, "a wipe forgets it")
    }

    // MARK: The drive-end lookup (N1-B, N7-A)

    /// The same one request asks for every kind allowed; the nearest restaurant or gym within 150 m is the arrival
    /// offer, a hotel the check-in offer, and the gate saying no kinds asks nothing.
    @Test func theDriveEndRequestCarriesTheArrivalKinds() async {
        let keeper = WorldHotelOfferKeeper()
        let finder = ArrivalNearbyFinder()
        keeper.finder = finder
        keeper.mayLook = { _ in true }
        keeper.categories = { [.hotel, .restaurant, .gym] }
        finder.answer = [WorldNearbyPlace(category: .gym, name: "Iron Works", point: Self.end.offset(east: 90, north: 0)),
                         WorldNearbyPlace(category: .restaurant, name: "Hoshi", point: Self.end.offset(east: 40, north: 0)),
                         WorldNearbyPlace(category: .restaurant, name: "Far Diner", point: Self.end.offset(east: 400, north: 0))]
        keeper.driveEnded(at: Self.end, now: Self.now)
        await keeper.lookup?.value
        #expect(finder.asked.count == 1 && finder.asked.first?.categories == [.hotel, .restaurant, .gym])
        #expect(finder.asked.first?.radius == HomeBook.sameHotelRadius)
        #expect(keeper.arrival?.kind == .restaurant && keeper.arrival?.name == "Hoshi" && keeper.offer == nil)

        finder.answer = [WorldNearbyPlace(category: .gym, name: "Iron Works", point: Self.end.offset(east: 90, north: 0)),
                         WorldNearbyPlace(category: .hotel, name: "The Ace", point: Self.end.offset(east: 30, north: 0))]
        keeper.driveEnded(at: Self.end, now: Self.now)
        await keeper.lookup?.value
        #expect(keeper.arrival?.kind == .gym && keeper.offer?.name == "The Ace", "both held; the button ranks the hotel first")

        keeper.categories = { [] }
        keeper.driveEnded(at: Self.end, now: Self.now)
        await keeper.lookup?.value
        #expect(finder.asked.count == 2 && keeper.arrival == nil, "every switch off: no request at all")
    }

    // MARK: The foreground stop lookup (N1-B)

    /// The stop lookup that already runs while the map is open hands a food-and-drink place or a gym on, by its
    /// kind and Apple's name, under that kind's switch; a park hands nothing, and a wipe hands the forgetting on.
    @Test func theForegroundStopLookupHandsOnARestaurantOrGym() async {
        var eatsOut = true
        let lookup = ArrivalPlaceLookup(answer: [NearbyPlace(name: "Hoshi", kind: .allowed(.foodAndDrink), metres: 8, placeID: "I-hoshi")])
        let keeper = WorldPlacesKeeper(vault: WorldMapVault.ephemeral(), lookup: lookup, remembersPlaces: { false },
                                       remembersEatingOut: { eatsOut })
        var handed: [WorldArrivalOffer?] = []
        keeper.onArrival = { handed.append($0) }
        let fix = WorldFix(point: Self.end, accuracy: 10, at: Self.now, isPrecise: true)
        _ = await keeper.stayed(at: fix, until: Self.now)
        #expect(handed.count == 1 && handed.first??.kind == .restaurant && handed.first??.name == "Hoshi")
        #expect(lookup.calls == 1, "no lookup of its own")

        eatsOut = false
        keeper.offerArrival(.named(placeID: "I-hoshi", name: "Hoshi", category: .foodAndDrink), at: Self.end, now: Self.now)
        keeper.offerArrival(.named(placeID: "I-iron", name: "Iron Works", category: .gym), at: Self.end, now: Self.now)
        keeper.offerArrival(.named(placeID: "I-park", name: "Laurelhurst", category: .park), at: Self.end, now: Self.now)
        #expect(handed.count == 1, "a restaurant with its switch off, a gym with its switch off and a park hand nothing")

        keeper.forget()
        #expect(handed.count == 2 && handed.last == .some(nil), "a wipe forgets the offers held elsewhere too")
    }

    // MARK: A known place (owner, 2026-11-29)

    /// A known gym that isn't kept is told by Apple's reference (no points-of-interest lookup) and gives a gym's
    /// offer with "Remember places I stop at" on; with it off, none.
    @Test func aKnownUnkeptGymGivesTheOfferUnderItsSwitch() async throws {
        let on = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false)
        _ = await on.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(on.handed.offers.map(\.kind) == [.gym] && on.handed.offers.first?.name == "Iron Works")
        #expect(on.handed.offers.first?.point == Self.end && on.lookup.nearbyCalls == 0 && on.lookup.nameCalls == 1)

        let off = try Self.known(names: ["I-iron": Self.ironWorks], places: false, eatsOut: true)
        _ = await off.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(off.handed.offers.isEmpty, "a gym rides Remember places I stop at, which is off")
        #expect(off.lookup.nearbyCalls == 0 && off.lookup.nameCalls == 1, "the place-to-eat check's own ask, shared")
    }

    /// A known restaurant that isn't kept gives a restaurant's offer only with "Remember places I eat out" on.
    @Test func aKnownUnkeptRestaurantGivesTheOfferOnlyWithEatingOutOn() async throws {
        let on = try Self.known(placeID: "I-hoshi", names: ["I-hoshi": Self.hoshi], places: false, eatsOut: true)
        _ = await on.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(on.handed.offers.map(\.kind) == [.restaurant] && on.handed.offers.first?.name == "Hoshi")
        #expect(on.keeper.eatingVisit?.placeID == "I-hoshi", "the place-to-eat check took the same answer")

        let off = try Self.known(placeID: "I-hoshi", names: ["I-hoshi": Self.hoshi], places: true, eatsOut: false)
        _ = await off.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(off.handed.offers.isEmpty)
    }

    /// A kept gym or restaurant is offered from the icon it keeps, with no request at all and no name of Apple's.
    @Test func aKeptGymOrRestaurantIsOfferedWithNoRequest() async throws {
        let gym = try Self.known(places: true, eatsOut: true, kept: .gym)
        _ = await gym.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(gym.handed.offers.map(\.kind) == [.gym] && gym.handed.offers.first?.name == "")
        #expect(gym.lookup.nearbyCalls == 0 && gym.lookup.nameCalls == 0, "no request: the icon tells the kind")
        #expect(gym.keeper.eatingVisit == nil, "a kept gym is no place to eat")

        let eat = try Self.known(placeID: "I-hoshi", places: false, eatsOut: true, kept: .eat)
        _ = await eat.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(eat.handed.offers.map(\.kind) == [.restaurant] && eat.lookup.nameCalls == 0 && eat.lookup.nearbyCalls == 0)
        #expect(eat.keeper.eatingVisit?.placeID == "I-hoshi", "the icon told the place-to-eat check too")

        let quiet = try Self.known(places: true, eatsOut: false, kept: .eat)
        _ = await quiet.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(quiet.handed.offers.isEmpty && quiet.lookup.nameCalls == 0, "a kept restaurant with eating out off")
    }

    /// One stop asks for the name at most once, even with the remember spot and the place-to-eat check also
    /// needing it; later readings in the stop ask nothing, and an offer already held skips the ask.
    @Test func oneStopAsksForTheNameAtMostOnce() async throws {
        let both = try Self.known(placeID: "I-hoshi", names: ["I-hoshi": Self.hoshi], places: true, eatsOut: true)
        _ = await both.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(both.lookup.nameCalls == 1 && both.handed.offers.count == 1)
        #expect(both.keeper.rememberSpot?.appleName == "Hoshi", "the remember spot took the same answer")
        for minute in 1...3 {
            let at = Self.now.addingTimeInterval(Double(minute) * 60)
            _ = await both.keeper.handleForeground(WorldFix(point: Self.end, accuracy: 10, at: at, isPrecise: true), now: at)
        }
        #expect(both.lookup.nameCalls == 1 && both.handed.offers.count == 1, "once a stop")

        // A quiet "don't ask here" mark: no remember spot, yet the arrival still asks, unless an offer is held.
        let held = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false, quiet: true)
        held.keeper.holdsArrival = { true }
        _ = await held.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(held.keeper.rememberSpot == nil && held.lookup.nameCalls == 0 && held.handed.offers.isEmpty)
        let free = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false, quiet: true)
        _ = await free.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(free.keeper.rememberSpot == nil && free.lookup.nameCalls == 1 && free.handed.offers.map(\.kind) == [.gym])
    }

    /// Nothing in a decoy, and an answer that comes back after a decoy opened, even one closed again, is dropped.
    @Test func aDecoyGivesNothingAndALateAnswerIsDropped() async throws {
        let decoy = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: true)
        decoy.keeper.setDecoy(true)
        _ = await decoy.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(decoy.handed.offers.isEmpty && decoy.lookup.nameCalls == 0)

        let late = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false)
        late.lookup.whileAsking = { [weak keeper = late.keeper] in keeper?.setDecoy(true) }
        _ = await late.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(late.lookup.nameCalls == 1 && late.handed.offers.isEmpty && late.handed.forgets == 1)

        let reopened = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false)
        reopened.lookup.whileAsking = { [weak keeper = reopened.keeper] in
            keeper?.setDecoy(true)
            keeper?.setDecoy(false)
        }
        _ = await reopened.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(reopened.lookup.nameCalls == 1 && reopened.handed.offers.isEmpty, "asked before the decoy: dropped")
    }

    /// The visit at a known place counts as it did before the offer: once, whether or not an offer is handed.
    @Test func theVisitCountIsUnchanged() async throws {
        let offered = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false)
        let plain = try Self.known(names: ["I-iron": Self.ironWorks], places: true, eatsOut: false)
        plain.keeper.onArrival = nil
        for keeper in [offered.keeper, plain.keeper] {
            #expect(await keeper.stayed(at: Self.endFix, until: Self.now), "the stop's visit is noted")
            let later = Self.now.addingTimeInterval(10 * 60)
            #expect(!(await keeper.handleForeground(WorldFix(point: Self.end, accuracy: 10, at: later, isPrecise: true), now: later)))
        }
        let counts = try [offered, plain].map { known in
            try known.keeper.store.deviceState().pending.filter { $0.kind == .visit && $0.placeID == known.placeID }.count
        }
        #expect(counts == [2, 2], "the learning visit and this stop's, no double visit")
        #expect(offered.handed.offers.count == 1)
    }

    /// A favourite place to eat still leads with the usual over a restaurant's arrival offer.
    @Test func aFavouriteEatingPlaceStillLeadsWithTheUsual() throws {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.arrival = .restaurant
        context.eatingPlace = WorldQuickStartContext.EatingOut(id: UUID(), name: "Hoshi", meals: 4, usual: "Ramen")
        let card = try #require(WorldQuickStart.card(for: context))
        #expect(card.heading == .eatingPlace("Hoshi") && card.options.first == .logUsual(meal: "Ramen", meals: 4))
    }

    // MARK: The rule order (N2-A, N3-A)

    /// A hotel's check-in outranks a restaurant or gym, a home outranks all of them, and a favourite place to eat
    /// keeps its own offers over a new restaurant's.
    @Test func aHotelAHomeAndAFavouriteOutrankTheArrival() throws {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.arrival = .restaurant
        context.hotelOffer = "The Ace"
        #expect(WorldQuickStart.card(for: context)?.heading == .hotel("The Ace"))
        context.hotelOffer = nil
        context.base = WorldQuickStartContext.Base(name: "Home", isHotel: false)
        #expect(WorldQuickStart.card(for: context)?.heading == .home("Home"))
        context.base = nil
        context.eatingPlace = WorldQuickStartContext.EatingOut(id: UUID(), name: "Hoshi", meals: 4, usual: "Ramen")
        let favourite = try #require(WorldQuickStart.card(for: context))
        #expect(favourite.heading == .eatingPlace("Hoshi") && favourite.options.contains(.findMenu(place: "Hoshi")))
        context.eatingPlace = nil
        let new = try #require(WorldQuickStart.card(for: context))
        #expect(new.heading == .arrivedToEat && new.options == [.arrival(.logMeal), .arrival(.findMenu)])
        #expect(WorldQuickStart.glyph(for: context) == .eat)
    }

    /// At a gym: today's plan when one is due, else Log a workout with Suggest a workout below it; a pinned space
    /// keeps its own card, and a resting day's card comes first.
    @Test func atAGymThePlanLeadsWhenOneIsDue() throws {
        var context = WorldQuickStartContext()
        context.arrival = .gym
        context.canWalk = true
        let free = try #require(WorldQuickStart.card(for: context))
        #expect(free.heading == .arrivedAtGym && free.options == [.arrival(.logWorkout), .arrival(.suggestWorkout)])
        context.plannedSession = "Upper body"
        let planned = try #require(WorldQuickStart.card(for: context))
        #expect(planned.options == [.arrival(.startPlan(session: "Upper body"))])
        #expect(WorldQuickStart.glyph(for: context) == .space)

        context.space = WorldQuickStartContext.Space(id: UUID(), name: "Full gym", equipment: "Free weights", itemCount: 12)
        #expect(WorldQuickStart.card(for: context)?.heading == .space("Full gym"), "a pinned space keeps its card")
        context.space = nil
        context.isResting = true
        #expect(WorldQuickStart.card(for: context)?.heading == .gentle)
        context.isResting = false
        context.isDecoy = true
        #expect(WorldQuickStart.card(for: context)?.options == [.walkTogether], "a decoy offers only the walk")
    }

    // MARK: The words (N4-B)

    /// No place name on the button, the card or its choices: "Log a meal here", "Start a workout here".
    @Test func theWordsNeverNameThePlace() throws {
        var context = WorldQuickStartContext()
        context.arrival = .restaurant
        let eat = try #require(WorldQuickStart.card(for: context))
        #expect(WorldQuickStartCopy.offerLabel(eat) == "Log a meal here")
        #expect(WorldQuickStartCopy.heading(eat.heading) == "Eating out")
        #expect(eat.options.map(WorldQuickStartCopy.title) == ["Log a meal", "Find the menu"])
        context.arrival = .gym
        let gym = try #require(WorldQuickStart.card(for: context))
        #expect(WorldQuickStartCopy.offerLabel(gym) == "Start a workout here")
        #expect(WorldQuickStartCopy.heading(gym.heading) == "At the gym")
        #expect(gym.options.map(WorldQuickStartCopy.title) == ["Log a workout", "Suggest a workout"])
        #expect(WorldQuickStartCopy.title(.arrival(.startPlan(session: "Upper body"))) == "Start today's plan")
        #expect(WorldQuickStartCopy.offerLabel(WorldQuickStartCard(heading: .walk, note: nil, options: [.walkTogether])) == nil)
    }

    /// "Log a meal" opens with the meal type picked by the time of day.
    @Test func logAMealPicksTheMealByTheTimeOfDay() {
        #expect(WorldArrivalRules.mealType(hour: 8) == .breakfast)
        #expect(WorldArrivalRules.mealType(hour: 12) == .lunch)
        #expect(WorldArrivalRules.mealType(hour: 15) == .snack)
        #expect(WorldArrivalRules.mealType(hour: 19) == .dinner)
    }

    // MARK: When it goes

    /// The offer goes 120 m from both the place and where it was found, on a new drive, once used, and with a
    /// meal (a restaurant's) or a workout (a gym's) logged since it was found.
    @Test func theOfferGoesWhenLeftUsedOrReplaced() {
        let keeper = WorldHotelOfferKeeper()
        keeper.arrive(Self.offer(.restaurant))
        keeper.noteReading(Self.end.offset(east: 100, north: 0))
        #expect(keeper.arrival != nil, "still at the door")
        keeper.noteReading(Self.end.offset(east: -300, north: 0))
        #expect(keeper.arrival == nil, "left")

        keeper.arrive(Self.offer(.gym))
        keeper.driveStarted()
        #expect(keeper.arrival == nil, "a new drive")
        keeper.arrive(Self.offer(.gym))
        keeper.clearArrival()
        #expect(keeper.arrival == nil, "a workout started from it")

        let meal = Self.offer(.restaurant)
        #expect(!meal.isSpent(mealsLoggedAt: [Self.now.addingTimeInterval(-600)], workoutsLoggedAt: [Self.now.addingTimeInterval(60)]))
        #expect(meal.isSpent(mealsLoggedAt: [Self.now.addingTimeInterval(60)], workoutsLoggedAt: []))
        let gym = Self.offer(.gym)
        #expect(!gym.isSpent(mealsLoggedAt: [Self.now.addingTimeInterval(60)], workoutsLoggedAt: []))
        #expect(gym.isSpent(mealsLoggedAt: [], workoutsLoggedAt: [Self.now.addingTimeInterval(60)]))
    }

    // MARK: A gym that stands at one of the person's spaces (owner, 2026-12-02)

    /// The gym arrived at is the space whose pin is within 100 m of it, the nearest of them; a restaurant, no offer
    /// or no space that near is none, and a remembered gym's own marker is never a space.
    @Test func aGymStandingAtASpaceIsThatSpace() {
        let near = WorldMapMarker(id: UUID(), kind: .space, name: "Full gym", point: Self.end.offset(east: 80, north: 0))
        let nearer = WorldMapMarker(id: UUID(), kind: .space, name: "Studio", point: Self.end.offset(east: 30, north: 0))
        let far = WorldMapMarker(id: UUID(), kind: .space, name: "Home setup", point: Self.end.offset(east: 900, north: 0))
        let kept = WorldMapMarker(id: UUID(), kind: .keptGym, name: "Iron Works", point: Self.end)
        #expect(WorldMapMarker.space(atArrival: Self.offer(.gym), in: [far, kept, near]) == near.id)
        #expect(WorldMapMarker.space(atArrival: Self.offer(.gym), in: [near, far, nearer]) == nearer.id, "the nearest")
        #expect(WorldMapMarker.space(atArrival: Self.offer(.gym), in: [far, kept]) == nil, "none within 100 m")
        #expect(WorldMapMarker.space(atArrival: Self.offer(.restaurant), in: [near]) == nil, "a restaurant has no space")
        #expect(WorldMapMarker.space(atArrival: nil, in: [near]) == nil)
    }

    /// Its card is the space's own: today's plan there when one is due, else Move's suggestion for its equipment,
    /// gently on a resting day. A favourite place to eat the person stands at still wins over it, as it never does
    /// over a space they stand at.
    @Test func aGymAtASpaceShowsTheSpacesCard() throws {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.arrival = .gym
        context.space = WorldQuickStartContext.Space(id: UUID(), name: "Full gym", equipment: "Free weights", itemCount: 12)
        context.spaceFromArrival = true
        let free = try #require(WorldQuickStart.card(for: context))
        #expect(free.heading == .space("Full gym") && free.note == .nothingPlanned(items: 12))
        #expect(free.options.first == .suggestWorkout(space: "Full gym", equipment: "Free weights", gentle: false))
        #expect(!free.options.contains(.arrival(.logWorkout)) && free.arrivalKind == nil, "not the plain gym card")
        context.plannedSession = "Upper body"
        #expect(WorldQuickStart.card(for: context)?.options.first == .todaysPlan(space: "Full gym", session: "Upper body"))
        #expect(WorldQuickStart.glyph(for: context) == .space)

        context.isResting = true
        let resting = try #require(WorldQuickStart.card(for: context))
        #expect(resting.heading == .space("Full gym") && resting.note == .restingCounts)
        context.isResting = false

        context.eatingPlace = WorldQuickStartContext.EatingOut(id: UUID(), name: "Hoshi", meals: 4, usual: "Ramen")
        #expect(WorldQuickStart.card(for: context)?.heading == .eatingPlace("Hoshi"), "a favourite stood at wins")
        context.spaceFromArrival = false
        #expect(WorldQuickStart.card(for: context)?.heading == .space("Full gym"), "a space stood at wins, as before")
    }

    /// The store stands the space in only while the gym's offer stands and the person stands at no space of their
    /// own: never for a restaurant's offer, with no offer, or in a decoy.
    @Test func theStoreStandsTheSpaceInOnlyWhileTheGymOfferStands() {
        let store = makeTestStore()
        let gym = WorkoutLocation(name: "Riverside Gym", ownedEquipment: [])
        let home = WorkoutLocation(name: "Garage", ownedEquipment: [])
        store.setWorkoutLocations([gym, home], activeID: home.id)
        func context(standingAt spaceID: UUID? = nil) -> WorldQuickStartContext {
            store.worldQuickStartContext(spaceID: spaceID, arrivalSpaceID: gym.id, includingPlans: false)
        }
        #expect(context().space == nil && !context().spaceFromArrival, "no offer")
        store.worldLocation.hotelOffers.arrive(Self.offer(.gym))
        #expect(context().arrival == .gym && context().space?.id == gym.id && context().spaceFromArrival)
        #expect(WorldQuickStart.card(for: context())?.heading == .space(gym.displayedName))
        #expect(context(standingAt: home.id).space?.id == home.id && !context(standingAt: home.id).spaceFromArrival,
                "the space stood at wins")
        #expect(store.worldQuickStartContext(spaceID: nil, includingPlans: false).space == nil, "no space at the gym")
        store.worldLocation.hotelOffers.arrive(Self.offer(.restaurant))
        #expect(context().space == nil, "a restaurant's offer stands no space in")
        store.worldLocation.hotelOffers.arrive(Self.offer(.gym))
        store.duressSessionActive = true
        #expect(context().space == nil && context().arrival == nil, "nothing in a decoy")
        store.duressSessionActive = false
    }

    // MARK: A meal logged from a drive-end restaurant's offer (owner, 2026-12-02)

    /// The drive-end offer carries Apple's reference for a restaurant only, in memory; a gym's carries none, and
    /// neither does an offer the foreground lookup hands on (its own visit counts the meal).
    @Test func theDriveEndOfferCarriesTheRestaurantsReference() async throws {
        let keeper = WorldHotelOfferKeeper()
        let finder = ArrivalNearbyFinder()
        keeper.finder = finder
        keeper.mayLook = { _ in true }
        keeper.categories = { [.hotel, .restaurant, .gym] }
        finder.answer = [WorldNearbyPlace(category: .restaurant, name: "Hoshi", point: Self.end.offset(east: 40, north: 0), placeID: "I-hoshi")]
        keeper.driveEnded(at: Self.end, now: Self.now)
        await keeper.lookup?.value
        #expect(keeper.arrival?.kind == .restaurant && keeper.arrival?.placeID == "I-hoshi")

        finder.answer = [WorldNearbyPlace(category: .gym, name: "Iron Works", point: Self.end.offset(east: 40, north: 0), placeID: "I-iron")]
        keeper.driveEnded(at: Self.end, now: Self.now)
        await keeper.lookup?.value
        #expect(keeper.arrival?.kind == .gym && keeper.arrival?.placeID == nil, "nothing of a gym's is kept")

        let stop = try Self.known(placeID: "I-hoshi", names: ["I-hoshi": Self.hoshi], places: true, eatsOut: true)
        _ = await stop.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(stop.handed.offers.map(\.kind) == [.restaurant] && stop.handed.offers.first?.placeID == nil,
                "the foreground lookup's offer carries none")
        let kept = try Self.known(placeID: "I-hoshi", places: false, eatsOut: true, kept: .eat)
        _ = await kept.keeper.stayed(at: Self.endFix, until: Self.now)
        #expect(kept.handed.offers.count == 1 && kept.handed.offers.first?.placeID == nil, "nor a kept place's")
    }

    /// A meal logged from the offer counts at that place to eat: only Apple's reference, the person's own point
    /// and the meal are kept, each meal once, with no request; the third makes it a favourite. Nothing with
    /// "Remember places I eat out" off, in a decoy, or without a reference.
    @Test func aMealLoggedFromTheOfferCountsAtThatRestaurant() throws {
        var eatsOut = true
        let lookup = KnownPlaceLookup(names: [:])
        let keeper = WorldPlacesKeeper(vault: WorldMapVault.ephemeral(), lookup: lookup, remembersPlaces: { false },
                                       remembersEatingOut: { eatsOut })
        let meals = (0..<4).map { WorldLoggedMeal(id: UUID(), name: $0 == 3 ? "Gyoza" : "Ramen", loggedAt: Self.now) }
        #expect(keeper.noteArrivalMeals([meals[0]], placeID: "I-hoshi", at: Self.end))
        let first = try #require(keeper.eatingPlaces.first)
        #expect(keeper.eatingPlaces.count == 1 && first.placeID == "I-hoshi" && first.point == Self.end)
        #expect(first.mealCount == 1 && !first.isFavourite)
        #expect(!keeper.noteArrivalMeals([meals[0]], placeID: "I-hoshi", at: Self.end), "each meal once")

        #expect(keeper.noteArrivalMeals([meals[1], meals[2]], placeID: "I-hoshi", at: Self.end.offset(east: 60, north: 0)))
        let third = try #require(keeper.eatingPlaces.first)
        #expect(keeper.eatingPlaces.count == 1 && third.id == first.id && third.point == Self.end, "the place keeps its id and point")
        #expect(third.mealCount == 3 && third.isFavourite)
        #expect(lookup.nearbyCalls == 0 && lookup.nameCalls == 0, "no request")

        #expect(!keeper.noteArrivalMeals([meals[3]], placeID: "", at: Self.end), "no reference, nowhere to count it")
        #expect(!keeper.noteArrivalMeals([], placeID: "I-hoshi", at: Self.end))
        eatsOut = false
        #expect(!keeper.noteArrivalMeals([meals[3]], placeID: "I-hoshi", at: Self.end), "Remember places I eat out is off")
        eatsOut = true
        keeper.setDecoy(true)
        #expect(!keeper.noteArrivalMeals([meals[3]], placeID: "I-hoshi", at: Self.end), "nothing in a decoy")
        keeper.setDecoy(false)
        #expect(keeper.eatingPlaces.first?.mealCount == 3)
    }

    /// A meal the visit under way at another place to eat covers is left to that visit: the stop the map saw
    /// outranks the nearest restaurant to where the car stopped. A visit at the same place counts it once.
    @Test func aVisitUnderWayElsewhereCountsTheMealInstead() throws {
        let keeper = WorldPlacesKeeper(vault: WorldMapVault.ephemeral(), lookup: KnownPlaceLookup(names: [:]),
                                       remembersPlaces: { false }, remembersEatingOut: { true })
        keeper.startEatingVisit("I-taco", at: Self.end, now: Self.now)
        let meal = WorldLoggedMeal(id: UUID(), name: "Tacos", loggedAt: Self.now.addingTimeInterval(120))
        #expect(!keeper.noteArrivalMeals([meal], placeID: "I-pizza", at: Self.end), "left to the visit next door")
        #expect(keeper.eatingPlaces.isEmpty)
        #expect(keeper.noteMeals([meal], now: Self.now.addingTimeInterval(180)))
        #expect(keeper.eatingPlaces.map(\.placeID) == ["I-taco"])

        let later = WorldLoggedMeal(id: UUID(), name: "Flan", loggedAt: Self.now.addingTimeInterval(240))
        #expect(keeper.noteArrivalMeals([later], placeID: "I-taco", at: Self.end), "the same place: counted from the offer")
        #expect(!keeper.noteMeals([later], now: Self.now.addingTimeInterval(300)), "and not again by the visit")
        #expect(keeper.eatingPlaces.count == 1 && keeper.eatingPlaces.first?.mealCount == 2)
    }

    /// Where the meal counts is the person's own point: the latest precise reading, else where the drive ended;
    /// never Apple's point for the restaurant, and nowhere without a restaurant's reference.
    @Test func theMealPlaceIsThePersonsOwnPoint() throws {
        let apple = Self.end.offset(east: 40, north: 0)
        let offer = WorldArrivalOffer(kind: .restaurant, name: "Hoshi", point: apple, anchor: Self.end, since: Self.now, placeID: "I-hoshi")
        let table = Self.end.offset(east: 35, north: 10)
        let precise = WorldFix(point: table, accuracy: 10, at: Self.now, isPrecise: true)
        let coarse = WorldFix(point: table, accuracy: 3_000, at: Self.now, isPrecise: false)
        #expect(WorldArrivalMealPlace(offer: offer, latest: precise) == WorldArrivalMealPlace(placeID: "I-hoshi", point: table))
        #expect(WorldArrivalMealPlace(offer: offer, latest: coarse)?.point == Self.end, "an approximate reading: the drive's end")
        #expect(WorldArrivalMealPlace(offer: offer, latest: nil)?.point == Self.end)
        #expect(WorldArrivalMealPlace(offer: offer, latest: nil)?.point != apple)
        #expect(WorldArrivalMealPlace(offer: Self.offer(.restaurant), latest: precise) == nil, "no reference")
        #expect(WorldArrivalMealPlace(offer: nil, latest: precise) == nil)
        let gym = WorldArrivalOffer(kind: .gym, name: "Iron Works", point: apple, anchor: Self.end, since: Self.now, placeID: "I-iron")
        #expect(WorldArrivalMealPlace(offer: gym, latest: precise) == nil, "never a gym")
    }

    /// The meal sheet opened from the offer reports through a reporter that counts the meal at the restaurant
    /// before the toast hears of it; a sheet opened any other way counts nothing.
    @Test func theOffersMealSheetCountsWhatItLogs() throws {
        let store = makeTestStore()
        let place = WorldArrivalMealPlace(placeID: "I-hoshi", point: Self.end)
        let meal = Meal(name: "Ramen", mealType: .dinner, macros: Macros(protein: 20, carbs: 60, fat: 20), quality: .ok,
                        confidence: MealConfidence.foodMatch.token, note: "", source: "test")
        var toasted: [UUID] = []
        let toast = MealLogReporter { meals, _, _ in toasted += meals.map(\.id) }
        WorldMenuSearch(seed: store.worldArrivalMealSeed()).reporter(toast, store: store)([meal])
        #expect(toasted == [meal.id] && store.worldPlaces.eatingPlaces.isEmpty, "no offer behind the sheet: nothing counted")
        WorldMenuSearch(seed: store.worldArrivalMealSeed(), countsAt: place).reporter(toast, store: store)([meal])
        #expect(toasted == [meal.id, meal.id], "the toast still hears of it")
        #expect(store.worldPlaces.eatingPlaces.map(\.placeID) == ["I-hoshi"] && store.worldPlaces.eatingPlaces.first?.mealCount == 1)
    }

    /// At a place Fernlet already knows by the same reference, the meal counts under that place's own id and point.
    @Test func aMealAtAKnownPlaceKeepsThatPlacesIdAndPoint() throws {
        let stop = try Self.known(placeID: "I-hoshi", places: true, eatsOut: true)
        let meal = WorldLoggedMeal(id: UUID(), name: "Ramen", loggedAt: Self.now)
        #expect(stop.keeper.noteArrivalMeals([meal], placeID: "I-hoshi", at: Self.end.offset(east: 70, north: 0)))
        let place = try #require(stop.keeper.eatingPlaces.first)
        #expect(place.id == stop.placeID && place.point == Self.end && place.mealCount == 1)
    }

    /// The store names where the meal counts only for a restaurant's offer that carries a reference, by the
    /// person's own point (where the drive ended, with no reading), and counts only a meal logged to today.
    @Test func theStoreCountsOnlyTodaysMealAtTheOffersRestaurant() throws {
        let store = makeTestStore()
        #expect(store.worldArrivalMealPlace() == nil, "no offer")
        store.worldLocation.hotelOffers.arrive(Self.offer(.restaurant))
        #expect(store.worldArrivalMealPlace() == nil, "an offer with no reference (the foreground lookup's)")
        store.worldLocation.hotelOffers.arrive(WorldArrivalOffer(kind: .gym, name: "Iron Works", point: Self.end, anchor: Self.end,
                                                                 since: Self.now, placeID: "I-iron"))
        #expect(store.worldArrivalMealPlace() == nil, "never a gym")
        store.worldLocation.hotelOffers.arrive(WorldArrivalOffer(kind: .restaurant, name: "Hoshi", point: Self.end.offset(east: 40, north: 0),
                                                                 anchor: Self.end, since: Self.now, placeID: "I-hoshi"))
        let place = try #require(store.worldArrivalMealPlace())
        #expect(place == WorldArrivalMealPlace(placeID: "I-hoshi", point: Self.end), "the person's own point, not Apple's")

        let meal = Meal(name: "Ramen", mealType: .dinner, macros: Macros(protein: 20, carbs: 60, fat: 20), quality: .ok,
                        confidence: MealConfidence.foodMatch.token, note: "", source: "test")
        store.noteWorldArrivalMeals([meal], loggedTo: "1999-01-01", at: place)
        #expect(store.worldPlaces.eatingPlaces.isEmpty, "a meal logged to another day wasn't eaten here now")
        store.duressSessionActive = true
        store.noteWorldArrivalMeals([meal], loggedTo: nil, at: place)
        store.duressSessionActive = false
        #expect(store.worldPlaces.eatingPlaces.isEmpty, "nothing in a decoy")
        store.noteWorldArrivalMeals([meal], loggedTo: nil, at: place)
        #expect(store.worldPlaces.eatingPlaces.map(\.placeID) == ["I-hoshi"] && store.worldPlaces.eatingPlaces.first?.mealCount == 1)
        store.noteWorldArrivalMeals([meal], loggedTo: store.todayKey, at: place)
        #expect(store.worldPlaces.eatingPlaces.first?.mealCount == 1, "each meal once")
    }

    /// An offer of `kind` found at the drive's end at ``now``.
    private static func offer(_ kind: WorldArrivalKind) -> WorldArrivalOffer {
        WorldArrivalOffer(kind: kind, name: "Somewhere", point: end, anchor: end, since: now)
    }

    private static let endFix = WorldFix(point: end, accuracy: 10, at: now, isPrecise: true)
    private static let ironWorks = WorldPlaceName(name: "Iron Works", category: .gym)
    private static let hoshi = WorldPlaceName(name: "Hoshi", category: .foodAndDrink)

    /// A keeper that already knows the place at ``end`` (Apple's reference `placeID`, learned a day before), kept with
    /// `kept`'s icon or marked quiet when asked, under the switches given; with what it hands on collected.
    private static func known(placeID: String = "I-iron", names: [String: WorldPlaceName] = [:], places: Bool, eatsOut: Bool,
                              kept: WorldKeptPlace.Icon? = nil, quiet: Bool = false) throws -> KnownStop {
        let lookup = KnownPlaceLookup(names: names)
        let keeper = WorldPlacesKeeper(vault: WorldMapVault.ephemeral(), lookup: lookup, remembersPlaces: { places },
                                       remembersEatingOut: { eatsOut })
        let record = PlaceRecord(placeID: placeID, point: end)
        #expect(keeper.update { $0.learning(record, at: now.addingTimeInterval(-86_400)) })
        if let kept {
            let place = WorldKeptPlace(id: record.id, point: end, placeID: placeID, icon: kept, label: nil)
            #expect(keeper.marks.save(WorldPlaceMarks.empty.keeping(place)))
        }
        if quiet { #expect(keeper.marks.save(WorldPlaceMarks.empty.addingQuiet(end))) }
        let handed = HandedOffers()
        keeper.onArrival = { offer in
            if let offer { handed.offers.append(offer) } else { handed.forgets += 1 }
        }
        return KnownStop(keeper: keeper, lookup: lookup, handed: handed, placeID: record.id)
    }
}

/// A keeper over a known place, its lookup, what it handed on, and the known place's id.
@MainActor
private struct KnownStop {
    let keeper: WorldPlacesKeeper
    let lookup: KnownPlaceLookup
    let handed: HandedOffers
    let placeID: UUID
}

/// The arrival offers a keeper handed on, and how many times it handed the forgetting on.
@MainActor
private final class HandedOffers {
    var offers: [WorldArrivalOffer] = []
    var forgets = 0
}

/// A lookup that names places by reference from a fixed table, counting both kinds of request, and can act while a
/// name is being asked for (a decoy opening).
@MainActor
private final class KnownPlaceLookup: WorldPlaceLooking {
    let names: [String: WorldPlaceName]
    private(set) var nearbyCalls = 0
    private(set) var nameCalls = 0
    /// Runs while a name is asked for, before the answer comes back.
    var whileAsking: (() -> Void)?

    init(names: [String: WorldPlaceName]) {
        self.names = names
    }

    func nearbyPlaces(around point: GeoPoint) async -> [NearbyPlace]? {
        nearbyCalls += 1
        return []
    }

    func placeName(for placeID: String) async -> WorldPlaceName? {
        nameCalls += 1
        whileAsking?()
        return names[placeID]
    }

    func forgetNames() {}
}

/// Apple Maps' drive-end answer as a test sets it, with what each lookup asked for.
@MainActor
private final class ArrivalNearbyFinder: WorldNearbyFinding {
    /// What the next lookup returns (nil: no answer).
    var answer: [WorldNearbyPlace]? = []
    /// Each lookup's point, radius and kinds, in order.
    private(set) var asked: [(point: GeoPoint, radius: Double, categories: [WorldNearbyCategory])] = []

    func places(around point: GeoPoint, radius: Double, categories: [WorldNearbyCategory]) async -> [WorldNearbyPlace]? {
        asked.append((point, radius, categories))
        return answer
    }
}

/// The foreground stop lookup with a fixed answer, counting how often it is asked.
@MainActor
private final class ArrivalPlaceLookup: WorldPlaceLooking {
    let answer: [NearbyPlace]?
    private(set) var calls = 0

    init(answer: [NearbyPlace]?) {
        self.answer = answer
    }

    func nearbyPlaces(around point: GeoPoint) async -> [NearbyPlace]? {
        calls += 1
        return answer
    }

    func placeName(for placeID: String) async -> WorldPlaceName? {
        nil
    }

    func forgetNames() {}
}
