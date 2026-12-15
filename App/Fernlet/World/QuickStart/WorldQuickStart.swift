import Foundation
import WorldMapStore

/// Everything the blue quick-start button needs to know about where the person stands and what they're
/// doing (World app plan step 6b; designs `b1-qs-*`, approved 2026-10-23, and `b3-qs-hike` /
/// `b3-qs-session`, approved 2026-10-24). Plain values, gathered by
/// `FernletStore.worldQuickStartContext(at:includingPlans:)`, so the rules below are tested without a
/// store.
///
/// Nothing here was sent anywhere or asked for: the space match is on this iPhone against the person's
/// own pins (`SpacePinStore`, within 100 m), and it is read only when Home opens or the button is
/// tapped. There are no badges, buzzes or notifications on arrival.
nonisolated struct WorldQuickStartContext: Equatable, Sendable {
    /// A workout space of the person's own whose pin is within 100 m.
    struct Space: Equatable, Sendable {
        let id: UUID
        /// Its name as drawn (`WorkoutLocation/displayedName`).
        let name: String
        /// "Cardio, Free weights, Machines": the categories it has anything in (at most three).
        let equipment: String
        /// How many pieces of equipment it holds.
        let itemCount: Int
    }

    /// A favourite place to eat the person stands at (`b1-qs-food`; three meals or more logged there).
    struct EatingOut: Equatable, Sendable {
        let id: UUID
        /// Its name: the person's own, else Apple's given again by reference, else "A place you eat".
        let name: String
        /// How many meals were logged there.
        let meals: Int
        /// The usual's name, when it can be logged again.
        let usual: String?
    }

    /// A friend session running now.
    struct Session: Equatable, Sendable {
        /// The other people's first names, in roster order.
        let names: [String]
        /// Shots left on the session's shared film.
        let shotsLeft: Int
    }

    /// A walk or run of the person's own, saved on this iPhone, that started within 100 m of here.
    struct SavedLine: Equatable, Sendable {
        /// Its length, in metres.
        let metres: Double
        /// How many recent walks (or runs, for a run's line) started here.
        let walks: Int
        /// A walk's line (a trail, `b1-qs-trail`) or a run's (a saved run route, `b1-qs-run`).
        var kind: WorldWalkRecorder.Kind = .walk
    }

    /// The home or the hotel of the stay the person stands at (`ref-home-blue` draft 2, owner-approved
    /// 2026-10-26): its name as drawn, and which it is.
    struct Base: Equatable, Sendable {
        /// The person's name for it ("Home" until they change it; a hotel's name).
        let name: String
        /// A hotel (the room-workout card) rather than a home.
        let isHotel: Bool
    }

    /// What the person is doing right now.
    enum Activity: Equatable, Sendable {
        case none
        /// A walk (Walk together, or a saved line again) is recording.
        case walking
        /// A run on a saved route is recording.
        case running
        /// A guided workout is under way; its title as drawn.
        case workout(title: String)
        /// Riding along in a car (owner, 2026-11-30): the drive card, never the usual choices.
        case driving
    }

    /// Whether Walk together can be offered: location is already allowed, and the walk can be precise
    /// (precise location, or the temporary-accuracy purpose that asks for it for the walk). Nothing on
    /// Home asks for location; the permission screens are their own step.
    var canWalk = false
    /// A decoy (duress) session: only the walk is offered, and a decoy walk leaves nothing behind.
    var isDecoy = false
    /// A resting or unwell day (`needsRestToday`, or today marked unwell).
    var isResting = false
    var space: Space?
    /// A favourite place to eat within 75 m (`b1-qs-food`, `b3-qs-food-camera`).
    var eatingPlace: EatingOut?
    /// A saved walk that starts here (`b1-qs-trail`, as the data allows: a walk line, unnamed).
    var savedLine: SavedLine?
    /// Today's approved plan's next guided session, as drawn, when there is one.
    var plannedSession: String?
    /// Whether today's rest plan still has its optional gentle stretch to do.
    var hasGentleStretch = false
    var session: Session?
    var activity: Activity = .none
    /// The airport whose grounds hold the person, by name (World-Airports-Spec §5, §7): its card leads with Take a
    /// trip. Nil elsewhere, in a decoy, or while flying.
    var airportName: String?
    /// Take a trip's row (§7): "Take a trip", or "End trip · London" while one is on; nil where it isn't offered
    /// (a decoy, "Airports and flights" off).
    var tripOption: WorldQuickStartOption?
    /// Whether the disposable camera has its on-your-own mode (10 a day;
    /// `WorldDisposableCamera.soloIsAvailable`). Without it the camera is offered only in a session.
    var soloCameraAvailable = false
    /// Whether friends in person are offered at all (`b4-mem-blue-*`): never in a decoy, below the
    /// minimum age, or while Delete everything runs (the radios' own hard stops).
    var canMeetFriends = false
    /// Kept friends the presence radio hears nearby right now, by first name (at most two; empty with
    /// Nearby friends off). Strangers are never here: presence recognises kept friends only, and the
    /// listening Home does for a tap (only while Home is on screen, in the foreground) never feeds this
    /// list or the button; someone new shows only as Home's rings until the phones touch.
    var nearbyFriends: [String] = []
    /// The home or hotel the person stands at (never in a decoy: a decoy has no homes).
    var base: Base?
    /// The hotel a drive just ended at, by Apple's name, to offer a check-in (owner, 2026-11-15): nil at a home or the
    /// current hotel, once the person left, and in a decoy.
    var hotelOffer: String?
    /// What the person said the drive under way really is (owner, 2026-11-30): a train, a bus or a boat; nil for a car.
    var rideLabel: WornRideLabel?
    /// The drive card opened at "Train, bus or boat?": its three choices instead of End ride.
    var picksRideKind = false
    /// The restaurant or gym the person just arrived at (owner's picks, 2026-11-27; `FernletStore+WorldArrivalOffer`):
    /// its kind only, never its name (N4-B). Nil at a home or hotel, once used or left, with its switch off, and in
    /// a decoy.
    var arrival: WorldArrivalKind?
    /// Whether ``space`` is there because the gym the person arrived at stands at it (its pin within 100 m of the
    /// gym; owner, 2026-12-02), not because they stand within 100 m of the pin themselves. A favourite place to
    /// eat they stand at still wins over it.
    var spaceFromArrival = false
    /// The space the card and its choices act at: ``space``, but none while a favourite place to eat the person
    /// stands at leads over a space that is there only from the gym arrived at, so that card's camera and
    /// choices never carry the gym's space.
    var actingSpace: Space? { spaceFromArrival && eatingPlace != nil ? nil : space }
    /// A workout space the person set up at that home (its pin near the home, or the space they stand
    /// at): "Suggest today's workout · Home space" leads the home card only with one (draft 2's note).
    var homeSpace: Space?
    /// The latest loop from the person's door (a saved walk or run starting and ending near a home), in
    /// metres: "Around the block again".
    var loopMetres: Double?
    /// The kept place whose building was tapped to open this card (owner's pick C1, 2026-12-01): the card ends
    /// with "Customize this place" for it. Nil when the blue button opened the card.
    var customizes: Customizes?
    /// The household's house whose picture on the map was tapped to open this card (household step 4a): the card is the house's
    /// alone, "Home. Come in?". Nil when the blue button opened the card, and in a decoy, which has no house.
    var house: House?
    /// Walks together (household step 4c): the walks close by to join and the switch "Let people join"; nil without them (no
    /// household, a decoy, a build without it).
    var walks: WorldWalksTogether?

    /// The household's house on the map: the household's name as a sentence says it.
    struct House: Equatable, Sendable {
        /// "Maple Street", or the word for a household without a name.
        let household: String
        /// The companion's name, for "Sprout's house is here".
        let companion: String
    }

    /// The place a card opened from its building can customize: its marker's id, its name, and whether it's a
    /// place to eat (else a place to train).
    struct Customizes: Equatable, Sendable {
        let markerID: UUID
        let name: String
        let isEatingPlace: Bool
    }
}

/// A saved walk line of the person's own that starts where they stand (`FernletStore.worldSavedLine`):
/// the line to draw while they walk it again, and the facts the card shows.
nonisolated struct WorldSavedLine: Equatable, Sendable {
    /// The walk it was saved with.
    let workoutID: UUID
    /// The line, start to end.
    let points: [GeoPoint]
    /// Its length, in metres.
    let metres: Double
    /// How many recent walks (or runs) started here.
    let walks: Int
    /// A walk's line or a run's.
    var kind: WorldWalkRecorder.Kind = .walk

    /// The card's facts.
    var summary: WorldQuickStartContext.SavedLine { WorldQuickStartContext.SavedLine(metres: metres, walks: walks, kind: kind) }
}

/// One choice on the quick-start card. The view draws the words; these are the facts behind them.
nonisolated enum WorldQuickStartOption: Equatable, Hashable, Sendable {
    /// "Today's plan at Full gym": starts today's guided session with that space active.
    case todaysPlan(space: String, session: String)
    /// "Suggest today's workout": Move's suggestion, for that space (gently, on a resting day).
    case suggestWorkout(space: String, equipment: String, gentle: Bool)
    /// Today's rest plan's gentle stretch, guided.
    case gentleStretch
    /// Walk or run together (`ref-run-first`): the walk bar, the line, and a walk or a run logged from
    /// its pace (``WorldWalkRecorder/paceKind(metres:seconds:)``), changeable in Move afterwards.
    case walkTogether
    /// Walk a saved line again: Walk together, with that line drawn on the map to follow.
    case walkSavedLine(metres: Double)
    /// Run a saved run route again (`b1-qs-run`): recorded and logged as a run, the line drawn to follow.
    case runSavedLine(metres: Double)
    /// The session's disposable camera, on its shared film.
    case sessionCamera(shotsLeft: Int)
    /// The disposable camera on your own (10 a day, the photos appear tonight).
    case soloCamera
    /// Back to the guided workout under way.
    case backToWorkout(title: String)
    /// "Take a trip" (World-Airports-Spec §7): opens Fernlet's ticket; the companion's name for its line.
    case takeATrip(companion: String)
    /// "End trip · London" while a trip is on: ends it; the destination's city, nil with none.
    case endTrip(city: String?)
    /// "Start a hangout with Sam" (`b4-mem-blue-friend`): Friends nearby, where the phones meet.
    case startSession(friend: String)
    /// "Start an activity": Activities, a walk, coffee or meal that friends nearby can join.
    case startActivity
    /// "Friends nearby": the same page, to start or join a hangout with friends when the presence radio
    /// hears no friend (`b4-mem-blue-join`). It is for people who are already friends: someone new is met
    /// only by tapping phones (on Home, or on Friends nearby), never by a choice on the blue button (World Friends spec §1.1).
    case friendsNearby
    /// "Log your usual: tonkotsu ramen" at a favourite place to eat (`b1-qs-food`): logs it again, in one tap.
    case logUsual(meal: String, meals: Int)
    /// "Find Hoshi Noodle Bar's menu": the meal sheet, ready for Fernlet's food lookup by the place's name;
    /// the person's location is never sent.
    case findMenu(place: String)
    /// "Around the block again · 2.1 km loop from your door" (`ref-home-blue`): Walk or run together with
    /// the latest loop from the door drawn to follow.
    case loopFromDoor(metres: Double)
    /// "Cook something · From your recipe book": opens the recipe book.
    case cookSomething
    /// "Suggest a room workout" at a hotel: Move's suggestion with no equipment, so nothing to set up.
    case roomWorkout(gentle: Bool)
    /// "Check in at the Ace" after a drive ended at a hotel (owner, 2026-11-15): starts the stay there.
    case checkIn(hotel: String)
    /// A choice at a restaurant or gym the person arrived at (owner's picks N2-A and N3-A, 2026-11-27).
    case arrival(WorldArrivalChoice)
    /// "End ride" while riding along in a car (owner, 2026-11-30): ends the drive now, with no hold.
    case endRide
    /// "Train, bus or boat?" on the drive card (owner's pick, 2026-11-30: one row): opens the three choices; "On a train"
    /// once one was said.
    case rideKind(WornRideLabel?)
    /// One of the three: says the drive is a train, a bus or a boat; the `chosen` one, tapped again, makes it a car.
    case rideIs(WornRideLabel, chosen: Bool)
    /// "Customize this place" (owner's pick C1, 2026-12-01): last on a card opened from a place's building; opens the
    /// Customize sheet for it.
    case customizePlace
    /// "Go in" on the household's house card (step 4a): opens the house.
    case goIntoHouse
    /// "Join Mike's walk" (household step 4c): starts one's own walk with Mike, and tells his phone.
    case joinWalk(WorldWalkOfferRow)
    /// "Walk with Mike" on one's own walk (household step 4c): adds Mike to it; nothing restarts.
    case walkWith(WorldWalkOfferRow)
    /// "Let people join" (household step 4c): this device's switch, after Walk or run together.
    case letPeopleJoin(HouseholdWalksSwitch)
}

/// The choices the blue button offers at a restaurant or gym the person arrived at (owner's picks, 2026-11-27). No
/// place name on any of them (N4-B).
nonisolated enum WorldArrivalChoice: Equatable, Hashable, Sendable {
    /// "Log a meal": Log meal, with the meal type picked by the time of day (N2-A, first).
    case logMeal
    /// "Find the menu": Log meal, ready for Fernlet's food lookup by the place's name (N2-A, second); the person's
    /// location is never sent.
    case findMenu
    /// "Start today's plan" at a gym with a plan due today (N3-A): its next guided session, as drawn.
    case startPlan(session: String)
    /// "Log a workout" at a gym with no plan due (N3-A, first): Log workout.
    case logWorkout
    /// "Suggest a workout" below it (N3-A, the owner's note): Move's suggestion.
    case suggestWorkout
}

/// The card the blue button opens (the design's `.qs` card): a heading, an optional line, and the
/// choices, the first one leading in teal.
nonisolated struct WorldQuickStartCard: Equatable, Sendable {
    /// The card's heading.
    enum Heading: Equatable, Sendable {
        /// The workout space's name.
        case space(String)
        /// "With Sam and Rae".
        case session([String])
        /// "Go for a walk or run".
        case walk
        /// "Your walk from here": a saved walk starts where the person stands.
        case savedLine
        /// "Your run from here": a saved run route starts where the person stands (`b1-qs-run`).
        case savedRun
        /// The airport's name, inside its grounds (World-Airports-Spec §7, screen 16).
        case airport(String)
        /// "A gentle day": resting, away from a space.
        case gentle
        /// "On your walk": while a walk records.
        case walking
        /// "On your run": while a run records.
        case running
        /// The guided workout's title, while it runs.
        case workout(String)
        /// "Sam is nearby" (`b4-mem-blue-friend`).
        case friendNearby([String])
        /// "Together, in person": nothing else to offer here but friends nearby.
        case inPerson
        /// A favourite place to eat's name (`b1-qs-food`).
        case eatingPlace(String)
        /// The home's name (`ref-home-blue`).
        case home(String)
        /// The hotel's name (`ref-home-blue`'s hotel card).
        case hotel(String)
        /// "Eating out": a restaurant the person arrived at, unnamed (owner's pick N4-B, 2026-11-27).
        case arrivedToEat
        /// "At the gym": a gym the person arrived at, unnamed (N4-B).
        case arrivedAtGym
        /// "On the road" riding along in a car (owner, 2026-11-30), or "On a train" once the person said so.
        case driving(WornRideLabel?)
        /// "What are you on?": the drive card's three choices.
        case rideKind
        /// The household's name, on its house's card (household step 4a).
        case household(String)
        /// "Mike is on a walk", "Mike and Sam are walking" (household step 4c): walks close by to join.
        case walkers([String])
    }

    /// The line under the heading.
    enum Note: Equatable, Sendable {
        /// "Nothing planned yet. Fernlet can put something together from this space's 22 items."
        case nothingPlanned(items: Int)
        /// "Nothing saved here yet. It shows up once you've trained, run, hiked or eaten here a few times."
        case nothingSaved
        /// "Resting counts today. These are here if you want them." (drawn stronger)
        case restingCounts
        /// "You've walked from here 3 times"
        case walkedFromHere(times: Int)
        /// "You're at the airport." (World-Airports-Spec §7, screen 16)
        case atAirport
        /// "You've run this route 8 times"
        case ranFromHere(times: Int)
        /// "You've logged meals here 4 times" (`b1-qs-food`)
        case loggedMealsHere(times: Int)
        /// "You're home. Here's what's handy." (`ref-home-blue`)
        case atHome
        /// "Home. Come in?" on the household's house card (household step 4a).
        case comeIn
    }

    let heading: Heading
    let note: Note?
    let options: [WorldQuickStartOption]
    /// Walks together's words on the card (household step 4c): a walk that went, on top, or "Yours keeps going", under the rows.
    var walkNote: WorldWalkCardNote?
}

/// The blue button's icon.
nonisolated enum WorldQuickStartGlyph: Equatable, Sendable {
    /// Two companions side by side: Walk together.
    case walk
    /// A dumbbell: at a workout space.
    case space
    /// A resting zigzag: a resting or unwell day.
    case rest
    /// The disposable camera: in a session, or during a walk or workout.
    case camera
    /// A tree: at the start of a saved walk.
    case trail
    /// A runner: at the start of a saved run route.
    case run
    /// Two people: a friend nearby, or friends in person.
    case friends
    /// A bowl: at a favourite place to eat (`b1-qs-food`, and with the camera too, `b3-qs-food-camera`).
    case eat
    /// A car: riding along (owner, 2026-11-30).
    case car
    /// A train, a bus or a boat: riding along, said to be one (owner, 2026-11-30).
    case transit(WornRideLabel)
}

/// The blue button's rules (World app plan step 6b), first match wins:
///
/// 1. **A decoy** offers only the walk (and nothing while it walks), so nothing hints at a decoy.
/// 2. **During a walk or run** the camera, when there is one to offer (the walk bar holds End).
/// 3. **During a guided workout** the camera, and the way back to the workout.
/// 3d. **Riding along in a car** (owner, 2026-11-30; it was hidden since `b1-home-car`) End ride, "Train, bus or boat?"
///    (one row opening the three, the owner's pick), then friends: a passenger isn't driving. A bike ride still hides
///    the button.
/// 4. **In a session** the session's camera, then Walk together.
/// 5. **With a friend nearby** (`b4-mem-blue-friend`) "Sam is nearby": Start a hangout with Sam,
///    Start an activity, and the usual choices below so nothing is taken away.
/// 6c. **Where a drive just ended at a hotel** (owner, 2026-11-15), away from a home and the current hotel: the
///    hotel's name, Check in at it first, then Walk or run together.
/// 6h. **At a home** (`ref-home-blue` draft 2) its name, "You're home. Here's what's handy.": Suggest today's
///    workout first only with a workout space at that home, Around the block again (the latest loop from the
///    door), Cook something, Walk or run together. **At a hotel** its name: Suggest a room workout (no
///    equipment), Walk or run together. On a resting day "Resting counts today", the gentle stretch leading.
/// 6r. **At a restaurant just arrived at** (owner's picks N1 to N5, 2026-11-27), away from a pinned space and not a
///    favourite place to eat (6a wins there): "Eating out", Log a meal first, Find the menu second. **At a gym just
///    arrived at**, after the resting day's card: "At the gym", Start today's plan when a plan is due, else Log a
///    workout and Suggest a workout. No place name on either (N4-B); a hotel's check-in (6c) and a home (6h) win.
///    A gym that stands at one of the person's spaces (its pin within 100 m of the gym, the #276 link; owner,
///    2026-12-02) is that space instead: rule 7's card, or rule 6's at the space on a resting day, from as far as
///    the offer reaches.
/// 6a. **At a favourite place to eat** (away from a pinned space the person stands at, round 6: `b1-qs-food`,
///    `b3-qs-food-camera`; a space there only from a gym arrived at doesn't count)
///    its name: Log your usual, the disposable camera on your own, Find its menu; on a resting day too. The
///    button shows the bowl, never badges or buzzes on arrival.
/// 6. **On a resting or unwell day** "Resting counts today" first, the gentle stretch leading, and the
///    usual choices below so nothing is taken away.
/// 7. **At a pinned space** today's plan there (or Move's suggestion when nothing is planned), then
///    Walk together.
/// 8. **At the start of a saved walk** that walk again, its line drawn to follow; **at the start of a saved
///    run route** that run again, then Walk together (`b1-qs-run`).
/// 9. **Anywhere else** Walk together.
///
/// Rules 6 to 9 end with "Friends nearby" while friends are offered at all, so starting or joining a
/// hangout with friends stays reachable when the presence radio hears no friend (`b4-mem-blue-join`). The
/// button never offers to meet someone new ("Make a friend", `-blue-new`, is retired): that is the tap of
/// two phones on Home (World Friends spec §1.1). Friends in a closed hangout are each just a friend nearby
/// here (nothing says they're together, `fr-home-closed`). **Take a trip** (World-Airports-Spec §7) is a row
/// wherever the person is, after those: at an airport it leads instead, the airport's card ahead of rules 6a
/// to 9 (screen 16), and while a trip is on it reads "End trip · London". A card with no choice is no card:
/// the button hides (for example while walking with no camera, or in a decoy with location off).
nonisolated enum WorldQuickStart {
    /// The card for `context`, or nil when the button has nothing to offer.
    static func card(for context: WorldQuickStartContext) -> WorldQuickStartCard? {
        // The household's house (step 4a): its card alone, never in a decoy.
        if let house = context.house, !context.isDecoy {
            return WorldQuickStartCard(heading: .household(house.household), note: .comeIn, options: [.goIntoHouse])
        }
        // Walks together (household step 4c) changes the walk's card, never a decoy's.
        let card = WorldWalkTogether.card(rule(for: context).flatMap { $0.options.isEmpty ? nil : $0 }, context: context)
        guard let place = context.customizes, !context.isDecoy else { return card }
        // C1: a card opened from a place's building ends with Customize; alone, under the place's own name.
        guard let card else {
            return WorldQuickStartCard(heading: place.isEatingPlace ? .eatingPlace(place.name) : .space(place.name), note: nil,
                                       options: [.customizePlace])
        }
        return WorldQuickStartCard(heading: card.heading, note: card.note, options: card.options + [.customizePlace])
    }

    /// The button's icon, or nil when it hides.
    static func glyph(for context: WorldQuickStartContext) -> WorldQuickStartGlyph? {
        guard let card = card(for: context) else { return nil }
        // At a favourite place to eat the bowl stays, camera row or not (`b3-qs-food-camera`).
        if case .eatingPlace = card.heading { return .eat }
        if card.heading == .arrivedToEat { return .eat }
        if case .driving(let label) = card.heading { return label.map { .transit($0) } ?? .car }
        if card.options.contains(where: \.isCamera) { return .camera }
        switch card.heading {
        case .space, .workout, .arrivedAtGym: return context.isResting ? .rest : .space
        case .gentle: return .rest
        case .savedLine: return .trail
        case .savedRun: return .run
        case .airport: return .walk
        case .session, .walk, .walking, .running, .home, .hotel, .household, .walkers: return .walk
        case .friendNearby, .inPerson: return .friends
        case .eatingPlace, .arrivedToEat: return .eat
        case .driving, .rideKind: return .car
        }
    }

    /// The first rule that matches.
    private static func rule(for context: WorldQuickStartContext) -> WorldQuickStartCard? {
        if context.isDecoy {
            guard context.activity == .none, context.canWalk else { return nil }
            return WorldQuickStartCard(heading: .walk, note: .nothingSaved, options: [.walkTogether])
        }
        switch context.activity {
        case .walking:
            return WorldQuickStartCard(heading: .walking, note: nil, options: camera(context).map { [$0] } ?? [])
        case .running:
            return WorldQuickStartCard(heading: .running, note: nil, options: camera(context).map { [$0] } ?? [])
        case .workout(let title):
            return WorldQuickStartCard(heading: .workout(title), note: nil,
                                       options: (camera(context).map { [$0] } ?? []) + [.backToWorkout(title: title)])
        case .driving:
            return driving(context)
        case .none:
            return still(context)
        }
    }

    /// Riding along in a car (owner, 2026-11-30): End ride first, then friends as on foot, since a passenger isn't
    /// driving: Start a hangout and Start an activity with a friend nearby, else Friends nearby. The walk, the camera
    /// and the trip wait until the person is on foot.
    private static func driving(_ context: WorldQuickStartContext) -> WorldQuickStartCard {
        if context.picksRideKind {
            return WorldQuickStartCard(heading: .rideKind, note: nil,
                                       options: WornRideLabel.allCases.map { .rideIs($0, chosen: $0 == context.rideLabel) })
        }
        var friends: [WorldQuickStartOption] = []
        if context.canMeetFriends {
            friends = context.nearbyFriends.first.map { [.startSession(friend: $0), .startActivity] } ?? [.friendsNearby]
        }
        return WorldQuickStartCard(heading: .driving(context.rideLabel), note: nil,
                                   options: [.endRide, .rideKind(context.rideLabel)] + friends)
    }

    /// The rules while nothing is under way: session, a friend nearby, then the usual ones with friends
    /// nearby last.
    private static func still(_ context: WorldQuickStartContext) -> WorldQuickStartCard {
        let walk: [WorldQuickStartOption] = context.canWalk ? [.walkTogether] : []
        if let session = context.session {
            return WorldQuickStartCard(heading: .session(session.names), note: nil,
                                       options: [.sessionCamera(shotsLeft: session.shotsLeft)] + walk)
        }
        let card = usual(context, walk: walk)
        let trip = tripLast(context)
        guard context.canMeetFriends else {
            return WorldQuickStartCard(heading: card.heading, note: card.note, options: card.options + trip)
        }
        if let friend = context.nearbyFriends.first {
            return WorldQuickStartCard(heading: .friendNearby(context.nearbyFriends), note: nil,
                                       options: [.startSession(friend: friend), .startActivity] + card.options + trip)
        }
        guard !card.options.isEmpty else {
            return WorldQuickStartCard(heading: .inPerson, note: nil, options: [.friendsNearby] + trip)
        }
        return WorldQuickStartCard(heading: card.heading, note: card.note, options: card.options + [.friendsNearby] + trip)
    }

    /// The rules without friends: a place to eat, resting, space, saved walk, anywhere.
    private static func usual(_ context: WorldQuickStartContext, walk: [WorldQuickStartOption]) -> WorldQuickStartCard {
        if let airport = context.airportName, let trip = context.tripOption { return atAirport(airport, trip: trip, walk: walk) }
        if let base = context.base { return home(base, context, walk: walk) }
        if let hotel = context.hotelOffer {
            return WorldQuickStartCard(heading: .hotel(hotel), note: nil, options: [.checkIn(hotel: hotel)] + walk)
        }
        if context.actingSpace == nil, let place = context.eatingPlace { return eating(place, context) }
        if context.space == nil, context.arrival == .restaurant { return arrivedToEat() }
        if context.isResting { return resting(context, walk: walk) }
        if context.space == nil, context.arrival == .gym { return arrivedAtGym(plannedSession: context.plannedSession) }
        if let space = context.space {
            let first: WorldQuickStartOption = context.plannedSession.map { .todaysPlan(space: space.name, session: $0) }
                ?? .suggestWorkout(space: space.name, equipment: space.equipment, gentle: false)
            return WorldQuickStartCard(heading: .space(space.name),
                                       note: context.plannedSession == nil ? .nothingPlanned(items: space.itemCount) : nil,
                                       options: [first] + walk)
        }
        if let line = context.savedLine, context.canWalk {
            guard line.kind == .run else {
                return WorldQuickStartCard(heading: .savedLine, note: .walkedFromHere(times: line.walks),
                                           options: [.walkSavedLine(metres: line.metres)])
            }
            return WorldQuickStartCard(heading: .savedRun, note: .ranFromHere(times: line.walks),
                                       options: [.runSavedLine(metres: line.metres)] + walk)
        }
        return WorldQuickStartCard(heading: .walk, note: .nothingSaved, options: walk)
    }

    /// At an airport (World-Airports-Spec §7, screen 16): its name, "You're at the airport.", Take a trip (or End
    /// trip) first, then the walk.
    private static func atAirport(_ name: String, trip: WorldQuickStartOption, walk: [WorldQuickStartOption]) -> WorldQuickStartCard {
        WorldQuickStartCard(heading: .airport(name), note: .atAirport, options: [trip] + walk)
    }

    /// Take a trip as the card's last row: anywhere but an airport, whose card already leads with it.
    private static func tripLast(_ context: WorldQuickStartContext) -> [WorldQuickStartOption] {
        guard let trip = context.tripOption, context.airportName == nil else { return [] }
        return [trip]
    }

    /// A resting or unwell day: the gentle stretch leads; at a space the workout stays, gently;
    /// elsewhere the walk stays.
    private static func resting(_ context: WorldQuickStartContext, walk: [WorldQuickStartOption]) -> WorldQuickStartCard {
        let stretch: [WorldQuickStartOption] = context.hasGentleStretch ? [.gentleStretch] : []
        guard let space = context.space else {
            return WorldQuickStartCard(heading: .gentle, note: .restingCounts, options: stretch + walk)
        }
        return WorldQuickStartCard(heading: .space(space.name), note: .restingCounts,
                                   options: stretch + [.suggestWorkout(space: space.name, equipment: space.equipment, gentle: true)])
    }

    /// At a favourite place to eat (`b1-qs-food`, `b3-qs-food-camera`): the usual in one tap, the camera on
    /// your own second (its solo rules: 10 a day, they appear tonight), and the menu search by name.
    private static func eating(_ place: WorldQuickStartContext.EatingOut, _ context: WorldQuickStartContext) -> WorldQuickStartCard {
        let usual: [WorldQuickStartOption] = place.usual.map { [.logUsual(meal: $0, meals: place.meals)] } ?? []
        let camera: [WorldQuickStartOption] = context.soloCameraAvailable ? [.soloCamera] : []
        return WorldQuickStartCard(heading: .eatingPlace(place.name), note: .loggedMealsHere(times: place.meals),
                                   options: usual + camera + [.findMenu(place: place.name)])
    }

    /// At a restaurant the person arrived at that isn't a favourite (owner's pick N2-A): "Log a meal" first, "Find
    /// the menu" second.
    private static func arrivedToEat() -> WorldQuickStartCard {
        WorldQuickStartCard(heading: .arrivedToEat, note: nil, options: [.arrival(.logMeal), .arrival(.findMenu)])
    }

    /// At a gym the person arrived at that isn't a pinned space (owner's pick N3-A, with the owner's note): "Start
    /// today's plan" when a plan is due today; otherwise "Log a workout", with "Suggest a workout" below it.
    private static func arrivedAtGym(plannedSession: String?) -> WorldQuickStartCard {
        guard let plannedSession else {
            return WorldQuickStartCard(heading: .arrivedAtGym, note: nil, options: [.arrival(.logWorkout), .arrival(.suggestWorkout)])
        }
        return WorldQuickStartCard(heading: .arrivedAtGym, note: nil, options: [.arrival(.startPlan(session: plannedSession))])
    }

    /// At a home or the hotel (`ref-home-blue` draft 2): the home's workout only with a space set up there
    /// (today's plan there when one is planned, as at any space), the loop from the door while a walk can
    /// start, the recipe book and the walk; at a hotel the room workout and the walk. A resting day leads
    /// with the gentle stretch and asks the workouts gently.
    private static func home(_ base: WorldQuickStartContext.Base, _ context: WorldQuickStartContext,
                             walk: [WorldQuickStartOption]) -> WorldQuickStartCard {
        let stretch: [WorldQuickStartOption] = context.isResting && context.hasGentleStretch ? [.gentleStretch] : []
        let note: WorldQuickStartCard.Note? = context.isResting ? .restingCounts : (base.isHotel ? nil : .atHome)
        guard !base.isHotel else {
            return WorldQuickStartCard(heading: .hotel(base.name), note: note,
                                       options: stretch + [.roomWorkout(gentle: context.isResting)] + walk)
        }
        var workout: [WorldQuickStartOption] = []
        if let space = context.homeSpace {
            let planned = context.isResting ? nil : context.plannedSession.map { WorldQuickStartOption.todaysPlan(space: space.name, session: $0) }
            workout = [planned ?? .suggestWorkout(space: space.name, equipment: space.equipment, gentle: context.isResting)]
        }
        let loop: [WorldQuickStartOption] = context.canWalk ? context.loopMetres.map { [.loopFromDoor(metres: $0)] } ?? [] : []
        return WorldQuickStartCard(heading: .home(base.name), note: note,
                                   options: stretch + workout + loop + [.cookSomething] + walk)
    }

    /// The camera to offer: the session's, else the on-your-own one when it exists.
    private static func camera(_ context: WorldQuickStartContext) -> WorldQuickStartOption? {
        if let session = context.session { return .sessionCamera(shotsLeft: session.shotsLeft) }
        return context.soloCameraAvailable ? .soloCamera : nil
    }
}

extension WorldQuickStartCard {
    /// The hotel the card offers a check-in at, for the word beside the button; nil when it offers none.
    nonisolated var checkInHotel: String? {
        for option in options {
            if case .checkIn(let hotel) = option { return hotel }
        }
        return nil
    }

    /// The kind of place the card offers a meal or a workout at on arrival, for the words beside the button ("Log a
    /// meal here", "Start a workout here"); nil when it offers neither.
    nonisolated var arrivalKind: WorldArrivalKind? {
        for option in options {
            guard case .arrival(let choice) = option else { continue }
            return choice == .logMeal || choice == .findMenu ? .restaurant : .gym
        }
        return nil
    }
}

extension WorldQuickStartOption {
    /// Whether this choice opens the disposable camera.
    nonisolated var isCamera: Bool {
        switch self {
        case .sessionCamera, .soloCamera: true
        default: false
        }
    }
}
