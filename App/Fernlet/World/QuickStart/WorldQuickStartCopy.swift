import FernletDomainModel
import Foundation

/// The quick start's words (designs `b1-qs-*`, `b3-qs-*`, `b1-home-walk`), in the person's language.
/// The card's model (``WorldQuickStartCard``) holds facts; this turns them into lines.
nonisolated enum WorldQuickStartCopy {
    static let buttonLabel = LocalizedStringResource("worldQuickStart.label", defaultValue: "Quick start",
                                                     comment: "World Home: the blue button's name, for VoiceOver and Voice Control")
    static let buttonHint = LocalizedStringResource("worldQuickStart.hint", defaultValue: "Shows what you can start here.",
                                                    comment: "World Home: what the blue quick-start button does, for VoiceOver")

    /// The card's heading.
    static func heading(_ heading: WorldQuickStartCard.Heading) -> String {
        switch heading {
        case .space(let name):
            return name
        case .session(let names):
            let list = names.formatted(.list(type: .and))
            return String(localized: "worldQuickStart.heading.session", defaultValue: "With \(list)",
                          comment: "World Home quick-start card heading in a friend session: the friends' first names, e.g. 'With Sam and Rae'")
        case .walk:
            // `ref-run-first` (approved 2026-10-25): a walk or a run, told apart afterwards by the pace.
            return String(localized: "worldQuickStart.heading.walkOrRun", defaultValue: "Go for a walk or run",
                          comment: "World Home quick-start card heading when nothing is saved where the person stands (Spanish: Salir a caminar o correr)")
        case .gentle:
            return String(localized: "worldQuickStart.heading.gentle", defaultValue: "A gentle day",
                          comment: "World Home quick-start card heading on a resting or unwell day, away from a workout space")
        case .walking:
            return String(localized: "worldQuickStart.heading.walking", defaultValue: "On your walk",
                          comment: "World Home quick-start card heading while a walk is recording")
        case .savedLine:
            return String(localized: "worldQuickStart.heading.savedLine", defaultValue: "Your walk from here",
                          comment: "World Home quick-start card heading where one of the person's saved walks starts")
        case .savedRun:
            return String(localized: "worldQuickStart.heading.savedRun", defaultValue: "Your run from here",
                          comment: "World Home quick-start card heading where one of the person's saved run routes starts")
        case .running:
            return String(localized: "worldQuickStart.heading.running", defaultValue: "On your run",
                          comment: "World Home quick-start card heading while a run records")
        case .airport(let name):
            return name
        case .workout(let title):
            return title
        case .friendNearby(let names):
            return friendsAreNearby(names)
        case .inPerson:
            return String(localized: "worldQuickStart.heading.inPerson", defaultValue: "Together, in person",
                          comment: "World Home quick-start card heading when friends nearby is the only choice")
        case .eatingPlace(let name), .home(let name), .hotel(let name), .household(let name):
            return name
        case .arrivedToEat: return WorldArrivalCopy.eatingOut
        case .arrivedAtGym: return WorldArrivalCopy.atTheGym
        case .driving, .rideKind: return WorldDriveCopy.heading(heading)
        case .walkers(let names): return HouseholdWalksCopy.heading(names)
        }
    }

    /// "Sam is nearby", or "Sam and Rae are nearby".
    static func friendsAreNearby(_ names: [String]) -> String {
        guard names.count > 1 else { return FriendsNearbyCopy.isNearby(names.first ?? "") }
        let list = names.formatted(.list(type: .and))
        return String(localized: "worldQuickStart.heading.friendsNearby", defaultValue: "\(list) are nearby",
                      comment: "World Home quick-start card heading: two friends nearby, e.g. 'Sam and Rae are nearby'")
    }

    /// What VoiceOver hears on the blue button with a friend nearby: "Sam is nearby. Start a hangout or
    /// an activity." (its first choice is "Start a hangout with Sam", form answer 33). Nil otherwise.
    static func spokenStatus(_ card: WorldQuickStartCard?) -> String? {
        guard case .friendNearby(let names) = card?.heading else { return nil }
        return String(localized: "worldQuickStart.status.friendNearbyHangout",
                      defaultValue: "\(friendsAreNearby(names)). Start a hangout or an activity.",
                      comment: "World Home: the blue button's VoiceOver value with a friend nearby; the heading, e.g. 'Sam is nearby' (Spanish: … Empieza una quedada o una actividad.)")
    }

    /// The line under the heading.
    static func note(_ note: WorldQuickStartCard.Note) -> String {
        switch note {
        case .nothingPlanned(let items):
            return String(localized: "worldQuickStart.note.nothingPlanned",
                          defaultValue: "Nothing planned yet. Fernlet can put something together from this space's \(items) items.",
                          comment: "World Home quick-start card at a workout space with no plan today; the number is how many pieces of equipment the space holds. Plural on the number")
        case .nothingSaved:
            return String(localized: "worldQuickStart.note.nothingSaved.run",
                          defaultValue: "Nothing saved here yet. It shows up once you've trained, run, hiked or eaten here a few times.",
                          comment: "World Home quick-start card away from any saved place (`ref-run-first`)")
        case .restingCounts:
            return String(localized: "worldQuickStart.note.resting",
                          defaultValue: "Resting counts today. These are here if you want them.",
                          comment: "World Home quick-start card on a resting or unwell day, before the gentle choices")
        case .walkedFromHere(let times):
            return String(localized: "worldQuickStart.note.walkedFromHere", defaultValue: "You've walked from here \(times) times",
                          comment: "World Home quick-start card where saved walks start: how many recent walks started here. Plural on the number")
        case .ranFromHere(let times):
            return String(localized: "worldQuickStart.note.ranFromHere", defaultValue: "You've run this route \(times) times",
                          comment: "World Home quick-start card where a saved run route starts: how many recent runs started here. Plural on the number")
        case .atAirport:
            return String(localized: "worldQuickStart.note.atAirport", defaultValue: "You're at the airport.",
                          comment: "World Home quick-start card inside an airport's grounds, under its name (Spanish: Estás en el aeropuerto.)")
        case .loggedMealsHere(let times):
            return String(localized: "worldQuickStart.note.loggedMealsHere", defaultValue: "You've logged meals here \(times) times",
                          comment: "World Home quick-start card at a favourite place to eat: how many meals were logged there. Plural on the number")
        case .atHome:
            return String(localized: "worldQuickStart.note.atHome", defaultValue: "You're home. Here's what's handy.",
                          comment: "World Home quick-start card at one of the person's homes (`ref-home-blue`; Spanish: Estás en casa. Esto tienes a mano.)")
        case .comeIn:
            return AddressedCopy.plain(HouseholdHouseCopy.comeIn)
        }
    }

    /// A choice's name.
    static func title(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .todaysPlan(let space, _):
            return String(localized: "worldQuickStart.todaysPlan", defaultValue: "Today's plan at \(space)",
                          comment: "World Home quick start: starts today's guided workout at the named workout space")
        case .suggestWorkout:
            return String(localized: "worldQuickStart.suggest", defaultValue: "Suggest today's workout",
                          comment: "World Home quick start at a workout space: opens Move's workout suggestion for it")
        case .gentleStretch:
            return String(localized: "worldQuickStart.gentleStretch", defaultValue: "Gentle stretch",
                          comment: "World Home quick start on a resting day: a guided gentle stretch")
        case .walkTogether:
            return String(localized: "worldQuickStart.walkOrRun", defaultValue: "Walk or run together",
                          comment: "World Home quick start: start a walk or a run with the companion, recorded on the map and logged as one or the other from its pace (Spanish: Caminar o correr juntos)")
        case .walkSavedLine:
            return String(localized: "worldQuickStart.savedLine", defaultValue: "Walk it again",
                          comment: "World Home quick start where a saved walk starts: walk that same line again")
        case .runSavedLine:
            return String(localized: "worldQuickStart.savedRun", defaultValue: "Run it again",
                          comment: "World Home quick start where a saved run route starts: run that same route again")
        case .sessionCamera, .soloCamera:
            return String(localized: "worldQuickStart.camera", defaultValue: "Disposable camera",
                          comment: "World Home quick start: opens the disposable camera")
        case .backToWorkout(let title):
            return String(localized: "worldQuickStart.backToWorkout", defaultValue: "Back to \(title)",
                          comment: "World Home quick start during a guided workout: returns to it; the workout's name")
        case .takeATrip:
            return AddressedCopy.plain(WorldTripCopy.takeATrip)
        case .endTrip(let city):
            return WorldTripCopy.endTrip(city: city)
        case .startSession(let friend):
            return FriendsNearbyCopy.startHangout(with: friend)
        case .startActivity:
            return String(localized: "worldQuickStart.startActivity", defaultValue: "Start an activity",
                          comment: "World Home quick start with a friend nearby: opens Activities to plan one friends nearby can join")
        case .friendsNearby:
            return String(localized: "worldQuickStart.friendsNearby", defaultValue: "Friends nearby",
                          comment: "World Home quick start: opens Friends nearby, to start or join a hangout with friends in person")
        case .logUsual(let meal, _):
            return String(localized: "worldQuickStart.logUsual", defaultValue: "Log your usual: \(meal)",
                          comment: "World Home quick start at a favourite place to eat: logs the meal logged there most often; its name, e.g. 'Log your usual: tonkotsu ramen'")
        case .findMenu(let place):
            return String(localized: "worldQuickStart.findMenu", defaultValue: "Find \(place)'s menu",
                          comment: "World Home quick start at a favourite place to eat: searches the web for its menu by the place's name (Spanish: Buscar el menú de …)")
        case .loopFromDoor:
            return String(localized: "worldQuickStart.loopFromDoor", defaultValue: "Around the block again",
                          comment: "World Home quick start at home: walk or run the latest loop from the person's door again (Spanish: Otra vuelta a la manzana)")
        case .customizePlace: return AddressedCopy.plain(WorldCustomizeCopy.cardRow)
        case .goIntoHouse: return AddressedCopy.plain(HouseholdHouseCopy.goIn)
        case .cookSomething:
            return String(localized: "worldQuickStart.cookSomething", defaultValue: "Cook something",
                          comment: "World Home quick start at home: opens the recipe book (Spanish: Cocinar algo)")
        case .roomWorkout:
            return String(localized: "worldQuickStart.roomWorkout", defaultValue: "Suggest a room workout",
                          comment: "World Home quick start at a hotel: Move's workout suggestion with no equipment, for the hotel room")
        case .checkIn(let hotel):
            return checkIn(at: hotel)
        case .arrival(let choice): return WorldArrivalCopy.title(choice)
        case .endRide, .rideKind, .rideIs: return WorldDriveCopy.title(option)
        case .joinWalk, .walkWith, .letPeopleJoin: return WorldWalkTogetherCopy.title(option)
        }
    }

    /// A choice's line.
    static func detail(_ option: WorldQuickStartOption) -> String {
        switch option {
        case .todaysPlan(_, let session): return session
        case .suggestWorkout(let space, let equipment, let gentle):
            return gentle ? String(localized: "worldQuickStart.suggest.gentle", defaultValue: "\(space) · only if you feel up to it",
                                   comment: "World Home quick start on a resting day at a workout space: the space's name, then a gentle qualifier")
                : [space, equipment].filter { !$0.isEmpty }.joined(separator: " · ")
        case .gentleStretch:
            return String(localized: "worldQuickStart.gentleStretch.detail", defaultValue: "About 8 min · no equipment",
                          comment: "World Home quick start: the gentle stretch's length and what it needs")
        case .walkTogether:
            return String(localized: "worldQuickStart.walkOrRun.detail", defaultValue: "Precise location for this walk or run only",
                          comment: "World Home quick start: under Walk or run together; precise location is used for this walk or run only")
        case .walkSavedLine(let metres):
            let distance = WorldWalkCopy.distance(metres)
            return String(localized: "worldQuickStart.savedLine.detail", defaultValue: "\(distance) · your saved line",
                          comment: "World Home quick start: under 'Walk it again'; the saved walk's length")
        case .runSavedLine(let metres):
            let distance = WorldWalkCopy.distance(metres)
            return String(localized: "worldQuickStart.savedRun.detail", defaultValue: "\(distance) · your saved route",
                          comment: "World Home quick start: under 'Run it again'; the saved run route's length")
        case .sessionCamera(let shots):
            return String(localized: "worldQuickStart.camera.session", defaultValue: "\(shots) shots left · shared with the hangout",
                          comment: "World Home quick start in a hangout (a friend session): the shared film's shots left. Plural on the number")
        case .soloCamera:
            return String(localized: "worldQuickStart.camera.solo", defaultValue: "Yours only · 10 a day · they appear tonight",
                          comment: "World Home quick start on your own: the disposable camera's rules (10 photos a day, shown after the companion sleeps)")
        case .backToWorkout:
            return String(localized: "worldQuickStart.backToWorkout.detail", defaultValue: "Your workout is still going",
                          comment: "World Home quick start during a guided workout: under 'Back to …'")
        case .takeATrip(let companion): return WorldTripCopy.takeATripDetail(companion: companion)
        case .endTrip: return AddressedCopy.plain(WorldTripCopy.endTripDetail)
        case .startSession: return FriendsNearbyCopy.sessionDetail
        case .startActivity:
            return String(localized: "worldQuickStart.startActivity.detail", defaultValue: "A walk, coffee or meal that friends nearby can join",
                          comment: "World Home quick start: under 'Start an activity'")
        case .friendsNearby:
            return String(localized: "worldQuickStart.friendsNearby.detail", defaultValue: "Start or join a hangout, in person",
                          comment: "World Home quick start: under 'Friends nearby', for people who are already friends (someone new is met by tapping phones) (Spanish: Empieza o únete a una quedada, en persona)")
        case .logUsual(_, let meals):
            return String(localized: "worldQuickStart.logUsual.detail", defaultValue: "From your \(meals) meals here",
                          comment: "World Home quick start: under 'Log your usual'; how many meals were logged at this place. Plural on the number")
        case .findMenu:
            return String(localized: "worldQuickStart.findMenu.detail", defaultValue: "Searches the web by name. Your location isn't sent.",
                          comment: "World Home quick start: under 'Find …'s menu'")
        case .loopFromDoor(let metres):
            let distance = WorldWalkCopy.distance(metres)
            return String(localized: "worldQuickStart.loopFromDoor.detail", defaultValue: "\(distance) loop from your door",
                          comment: "World Home quick start: under 'Around the block again'; the loop's length, e.g. '2.1 km loop from your door' (Spanish: Circuito de 2,1 km desde tu puerta)")
        case .cookSomething:
            return String(localized: "worldQuickStart.cookSomething.detail", defaultValue: "From your recipe book",
                          comment: "World Home quick start: under 'Cook something' (Spanish: De tu recetario)")
        case .roomWorkout(let gentle):
            return gentle ? String(localized: "worldQuickStart.roomWorkout.gentle", defaultValue: "No equipment · only if you feel up to it",
                                   comment: "World Home quick start at a hotel on a resting day: under 'Suggest a room workout'")
                : String(localized: "worldQuickStart.roomWorkout.detail", defaultValue: "No equipment · nothing to set up",
                         comment: "World Home quick start at a hotel: under 'Suggest a room workout'; the workout needs no equipment and no workout space")
        case .checkIn, .customizePlace, .goIntoHouse, .joinWalk, .walkWith, .letPeopleJoin: return placeDetail(option)
        case .arrival(let choice): return WorldArrivalCopy.detail(choice)
        case .endRide, .rideKind, .rideIs: return WorldDriveCopy.detail(option)
        }
    }

    /// The line under "Check in at the Ace", or under "Customize this place"; none under "Go in" (the house's card); walks together's
    /// lines (household step 4c) are ``WorldWalkTogetherCopy``'s.
    static func placeDetail(_ option: WorldQuickStartOption) -> String {
        if option.walker != nil || WorldWalkTogether.isSwitch(option) { return WorldWalkTogetherCopy.detail(option) }
        if case .checkIn = option { return checkInDetail }
        if option == .goIntoHouse { return "" }
        return AddressedCopy.plain(WorldCustomizeCopy.cardDetail)
    }

    /// The line under "Check in at the Ace".
    static var checkInDetail: String {
        String(localized: "worldQuickStart.checkIn.detail", defaultValue: "Encrypted on this iPhone only · uncovers the map around it",
               comment: "World Home quick start after a drive ended at a hotel: under 'Check in at …'; the hotel is kept on this iPhone only and uncovers the map around it")
    }

    /// "Check in at the Ace": the blue button's check-in row, and the word that slides out beside the button.
    /// The words beside the button for `card`'s offer: "Check in at the Ace" after a drive ended at a hotel, "Log a
    /// meal here" or "Start a workout here" on arriving at a restaurant or gym; nil with none.
    static func offerLabel(_ card: WorldQuickStartCard) -> String? {
        if let hotel = card.checkInHotel { return checkIn(at: hotel) }
        return card.arrivalKind.map(WorldArrivalCopy.buttonLabel)
    }

    static func checkIn(at hotel: String) -> String {
        String(localized: "worldQuickStart.checkIn", defaultValue: "Check in at \(hotel)",
               comment: "World Home quick start after a drive ended at a hotel: checks in there; the hotel's name as Apple Maps gives it, e.g. 'Check in at The Ace Hotel' (Spanish: Registrarse en …)")
    }
}
