import Foundation

/// "Where you've been" as it is sealed under the Private tab's hub key (`b2-where-been`): the rolling
/// 30-day timeline of stops, and Places you return to (a visit count each, never dates).
///
/// Bounded: at most ``maxPlaces`` places (a new place past it is not added) and ``maxStops`` stops (the
/// oldest go first), and no stop older than ``keptDays`` days survives a fold.
///
/// Frozen at rest: `schemaVersion`, `places` and `stops` are field names. Format 2 (World build round 5)
/// keeps a place's reference and the person's own name, never the lookup's name or kind; a format-1 log
/// reads with those dropped (``PlaceRecord``) and is sealed again as format 2 at once
/// (``PlaceLogStore/log(hubKey:)``).
public nonisolated struct PlaceLog: Codable, Equatable, Sendable {
    /// The format this build writes.
    public static let currentSchema = 2
    /// The oldest format this build still reads (and rewrites in the current one).
    public static let oldestReadableSchema = 1
    /// How many days the timeline keeps.
    public static let keptDays = 30
    /// The most places kept.
    public static let maxPlaces = 300
    /// The most stops kept.
    public static let maxStops = 2_000
    /// An empty log.
    public static let empty = PlaceLog(places: [], stops: [])

    public var schemaVersion: Int
    /// Places you return to.
    public var places: [PlaceRecord]
    /// The timeline, oldest first.
    public var stops: [PlaceStop]

    /// A log in the current format.
    public init(places: [PlaceRecord], stops: [PlaceStop]) {
        self.schemaVersion = Self.currentSchema
        self.places = places
        self.stops = stops
    }

    /// The field names at rest (frozen).
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, places, stops
    }

    /// A sealed log, read with any stop this build can't read skipped (`LossyStops`), never failing whole.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        places = try container.decode([PlaceRecord].self, forKey: .places)
        stops = try container.decode(LossyStops.self, forKey: .stops).stops
    }

    /// This log with the device side's captures folded in at `now`: new places added (up to the cap), each
    /// stop added once (a stop already here, from a fold cut short, is skipped and not counted again), each
    /// visit counted on its place, the undone outings' stops taken off, then stops older than ``keptDays``
    /// days dropped. A stop that waited longer
    /// than the timeline keeps (Private not opened for 30 days) is neither added nor counted.
    public func folding(_ device: PlaceDeviceState, now: Date, calendar: Calendar = .current) -> PlaceLog {
        var next = self
        let known = Set(places.map(\.id))
        for place in device.newPlaces where !known.contains(place.id) && next.places.count < Self.maxPlaces {
            next.places.append(PlaceRecord(id: place.id, label: place.label, placeID: place.placeID, point: place.point))
        }
        let seen = Set(stops.map(\.id))
        let firstDay = Self.firstDay(now: now, calendar: calendar)
        for stop in device.pending where !seen.contains(stop.id) && stop.at >= firstDay {
            // A visit to a place the timeline already has a visit to within three hours is the same visit
            // (the map opened again there after Private folded the first one).
            if stop.kind == .visit, next.stops.contains(where: { $0.isSameVisit(as: stop) }) { continue }
            if stop.kind == .visit, let place = stop.placeID {
                guard let index = next.places.firstIndex(where: { $0.id == place }) else { continue }
                next.places[index].visits += 1
            }
            next.stops.append(stop)
        }
        // An Undo while Private was locked (round 7): its walk's or ride's stop leaves now.
        let undone = Set(device.undoneOutings ?? [])
        if !undone.isEmpty { next.stops.removeAll { $0.isOuting && $0.workoutID.map(undone.contains) == true } }
        next.stops.sort { $0.at < $1.at }
        return next.pruned(now: now, calendar: calendar)
    }

    /// This log without stops from before the timeline's first day, and at most ``maxStops`` of them.
    public func pruned(now: Date, calendar: Calendar = .current) -> PlaceLog {
        var next = self
        let firstDay = Self.firstDay(now: now, calendar: calendar)
        next.stops.removeAll { $0.at < firstDay }
        if next.stops.count > Self.maxStops { next.stops.removeFirst(next.stops.count - Self.maxStops) }
        return next
    }

    /// The start of the timeline's first day at `now` (the 30 days include today).
    static func firstDay(now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -(keptDays - 1), to: calendar.startOfDay(for: now)) ?? now
    }

    /// The days that have stops, newest first.
    public func days(calendar: Calendar = .current) -> [Date] {
        let starts = Set(stops.map { calendar.startOfDay(for: $0.at) })
        return starts.sorted(by: >)
    }

    /// The stops on the day that starts at `day`, in time order.
    public func stops(on day: Date, calendar: Calendar = .current) -> [PlaceStop] {
        stops.filter { calendar.isDate($0.at, inSameDayAs: day) }
    }

    /// Places you return to, most visited first (the person's names, then the order they were first
    /// visited in, break ties), without places no visit is left on.
    public var returnedTo: [PlaceRecord] {
        let order = Dictionary(places.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return places.filter { $0.visits > 0 }.sorted { lhs, rhs in
            if lhs.visits != rhs.visits { return lhs.visits > rhs.visits }
            if lhs.label != rhs.label { return (lhs.label ?? "\u{10FFFF}") < (rhs.label ?? "\u{10FFFF}") }
            return order[lhs.id, default: 0] < order[rhs.id, default: 0]
        }
    }

    /// This log without the stops on `day`: each visit taken off its place's count, and a place left with
    /// no visits removed. The walk and run workouts whose stops went, so their saved lines can go too.
    public func deletingDay(_ day: Date, calendar: Calendar = .current) -> (log: PlaceLog, workoutIDs: [UUID], removedPlaces: Set<UUID>) {
        var next = self
        let going = stops(on: day, calendar: calendar)
        let ids = Set(going.map(\.id))
        next.stops.removeAll { ids.contains($0.id) }
        for stop in going where stop.kind == .visit {
            guard let place = stop.placeID, let index = next.places.firstIndex(where: { $0.id == place }) else { continue }
            next.places[index].visits = max(0, next.places[index].visits - 1)
        }
        let emptied = Set(next.places.filter { $0.visits == 0 }.map(\.id))
        next.places.removeAll { emptied.contains($0.id) }
        return (next, going.compactMap(\.workoutID), emptied)
    }

    /// This log without place `id` (W-14, `ref-del-confirm`): its record and every visit to it, on any day.
    /// Every other place keeps its count, and no walk, run, leave or return goes, so no saved line goes
    /// either. Unchanged when no such place is kept. `removedPlaces` names it, so the device side forgets it.
    public func deletingPlace(_ id: UUID) -> (log: PlaceLog, workoutIDs: [UUID], removedPlaces: Set<UUID>) {
        guard places.contains(where: { $0.id == id }) else { return (self, [], []) }
        var next = self
        next.places.removeAll { $0.id == id }
        next.stops.removeAll { $0.kind == .visit && $0.placeID == id }
        return (next, [], [id])
    }

    /// This log without stop `id` (W-14, `ref-del-stop`), by ``deletingDay(_:calendar:)``'s count rule: a
    /// visit takes 1 off its place, and a place left with none goes; a walk's or run's workout id comes
    /// back, so its saved line can go (the workout stays in Move); a leave or a return goes alone, its
    /// home or hotel untouched. Unchanged when no such stop is on the timeline.
    public func deletingStop(_ id: UUID) -> (log: PlaceLog, workoutIDs: [UUID], removedPlaces: Set<UUID>) {
        guard let stop = stops.first(where: { $0.id == id }) else { return (self, [], []) }
        var next = self
        next.stops.removeAll { $0.id == id }
        var emptied = Set<UUID>()
        if stop.kind == .visit, let place = stop.placeID, let index = next.places.firstIndex(where: { $0.id == place }) {
            next.places[index].visits = max(0, next.places[index].visits - 1)
            if next.places[index].visits == 0 {
                next.places.remove(at: index)
                emptied.insert(place)
            }
        }
        return (next, stop.workoutID.map { [$0] } ?? [], emptied)
    }

    /// This log without the walk, run or bike ride whose workout is `workoutID` (a bike ride's note's Undo,
    /// Refinements group 19): every outing stop that names it goes; places, visits, leaves and returns stay.
    public func deletingOuting(workoutID: UUID) -> PlaceLog {
        var next = self
        next.stops.removeAll { $0.isOuting && $0.workoutID == workoutID }
        return next
    }

    /// This log with place `id` given the person's own name `name` (trimmed, at most
    /// ``PlaceRecord/maxNameLength``), its label from now on; an empty name changes nothing.
    public func renaming(_ id: UUID, to name: String) -> PlaceLog {
        guard let label = PlaceRecord.validLabel(name), let index = places.firstIndex(where: { $0.id == id }) else { return self }
        var next = self
        next.places[index].label = label
        return next
    }

    /// This log in the current format: a log read from an older one (whose records' lookup names and kinds
    /// were dropped as it was read) is marked current, so it is sealed again without them.
    public var migrated: PlaceLog {
        var next = self
        next.schemaVersion = Self.currentSchema
        return next
    }

    /// How long the person was out and about on the day that starts at `day` (`ref-home-where`): from each
    /// time they left a home or their hotel to the next time they got back that day. Nil when no leave was
    /// followed by a return that day.
    public func outAndAbout(on day: Date, calendar: Calendar = .current) -> TimeInterval? {
        var total: TimeInterval = 0
        var leftAt: Date?
        for stop in stops(on: day, calendar: calendar) {
            switch stop.kind {
            case .leftHome: leftAt = stop.at
            case .cameHome:
                if let leftAt, stop.at > leftAt { total += stop.at.timeIntervalSince(leftAt) }
                leftAt = nil
            case .visit, .walk, .run, .ride: continue
            }
        }
        return total > 0 ? total : nil
    }
}

/// The places log's device side, sealed under the map vault's after-first-unlock buffer key: what was
/// captured while Private was closed, waiting to be folded under the hub key, and the allowed places'
/// points and references (no names) that visits are matched against.
///
/// Bounded: at most ``maxPending`` stops wait (the oldest go first) and at most ``PlaceLog/maxPlaces`` places
/// are known.
///
/// World build round 6 adds two optional parts that live only here, because the map reads them with
/// Private closed (and Always mode's visits with the phone locked): the person's homes and hotel
/// (``homes``) and the places they eat out at (``restaurants``). Neither is ever folded into the log.
///
/// Round 7 adds ``undoneOutings``: the walks and rides whose stop an Undo took while Private was locked,
/// so the next fold takes it off the timeline too (owner 2026-10-29).
///
/// The place buildings (2026-12-01) add ``trainingVotes``: what each workout logged at a kept gym or a
/// workout space says about which building it stands as (``PlaceBuilding``), so the map can refine it.
///
/// The Customize sheet (2026-12-01) adds ``buildingChoices``: the person's own building and colour picks
/// for a kept place, which always win over the automatic ones.
///
/// The meal sheet's usual meals (owner-approved 2026-12-02) add ``placeMeals``: the names of the meals
/// logged at a home, the hotel of a stay, a remembered place or a workout space (``PlaceMealBook``), with no
/// time, day or coordinate. Like the places to eat's meals, they are never folded into the log.
///
/// Frozen at rest: `schemaVersion`, `known`, `pending`, `newPlaces`, `homes`, `restaurants`,
/// `undoneOutings`, `trainingVotes`, `buildingChoices` and `placeMeals` are field names. A first-format state (no `schemaVersion`; its new places held the lookup's names and kinds) reads
/// with those dropped and is sealed again at once (``PlaceLogStore/deviceState()``).
public nonisolated struct PlaceDeviceState: Codable, Equatable, Sendable {
    /// The format this build writes.
    public static let currentSchema = 2
    /// The most stops that wait for a fold.
    public static let maxPending = 500
    /// How near a reading must be to a known place to count as being there, in metres.
    public static let matchRadius = 75.0
    /// How long after a visit to a place another visit there counts as the same one.
    public static let sameVisitWindow: TimeInterval = 3 * 60 * 60
    /// Nothing known, nothing waiting.
    public static let empty = PlaceDeviceState(known: [], pending: [], newPlaces: [])

    /// The format it was written in; nil for the first format.
    public var schemaVersion: Int?
    /// The allowed places' points and references.
    public var known: [KnownPlace]
    /// Stops waiting to be folded, oldest first.
    public var pending: [PlaceStop]
    /// New places (a point and a reference, and the person's own name for a place they added), waiting to
    /// be folded.
    public var newPlaces: [PlaceRecord]
    /// The homes and hotel (round 6); nil until one is marked.
    public var homes: HomeBook?
    /// The places the person eats out at (round 6); nil until a meal is noted at one.
    public var restaurants: [EatingPlace]?
    /// The workouts whose outing stop an Undo removed while Private was locked (round 7), oldest first: the
    /// next fold takes their stops off the log, then forgets them. Nil when none waits.
    public var undoneOutings: [UUID]?
    /// The workouts logged at each kept gym or workout space (2026-12-01), for its building; nil until one is.
    public var trainingVotes: [TrainingPlaceVotes]?
    /// The person's own building and colour picks per place (2026-12-01); nil until one is made.
    public var buildingChoices: [PlaceBuildingChoice]?
    /// The meals logged at each known place that is not a place to eat (2026-12-02); nil until one is noted.
    public var placeMeals: PlaceMealBook?

    /// A device state in the current format.
    public init(known: [KnownPlace], pending: [PlaceStop], newPlaces: [PlaceRecord], homes: HomeBook? = nil,
                restaurants: [EatingPlace]? = nil, trainingVotes: [TrainingPlaceVotes]? = nil,
                buildingChoices: [PlaceBuildingChoice]? = nil, placeMeals: PlaceMealBook? = nil) {
        self.schemaVersion = Self.currentSchema
        self.known = known
        self.pending = pending
        self.newPlaces = newPlaces
        self.homes = homes
        self.restaurants = restaurants
        self.trainingVotes = trainingVotes
        self.buildingChoices = buildingChoices
        self.placeMeals = placeMeals
    }

    /// The field names at rest (frozen).
    private enum CodingKeys: String, CodingKey {
        case schemaVersion, known, pending, newPlaces, homes, restaurants, undoneOutings, trainingVotes, buildingChoices
        case placeMeals
    }

    /// A sealed device side, read with any waiting stop this build can't read skipped (`LossyStops`),
    /// never failing whole.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion)
        known = try container.decode([KnownPlace].self, forKey: .known)
        pending = try container.decode(LossyStops.self, forKey: .pending).stops
        newPlaces = try container.decode([PlaceRecord].self, forKey: .newPlaces)
        homes = try container.decodeIfPresent(HomeBook.self, forKey: .homes)
        restaurants = try container.decodeIfPresent([EatingPlace].self, forKey: .restaurants)
        undoneOutings = try container.decodeIfPresent([UUID].self, forKey: .undoneOutings)
        trainingVotes = try container.decodeIfPresent([TrainingPlaceVotes].self, forKey: .trainingVotes)
        buildingChoices = try container.decodeIfPresent([PlaceBuildingChoice].self, forKey: .buildingChoices)
        placeMeals = try container.decodeIfPresent(PlaceMealBook.self, forKey: .placeMeals)
    }

    /// The homes and hotel (empty when none was ever marked).
    public var homeBook: HomeBook { homes ?? .empty }

    /// The places to eat (none until a meal was noted at one).
    public var eatingPlaces: [EatingPlace] { restaurants ?? [] }

    /// This state with `book` as the homes and hotel. A home or hotel that no longer stands in `book` (removed,
    /// replaced, or a stay that ended) takes the meals logged there with it (``placeMeals``).
    public func withHomes(_ book: HomeBook) -> PlaceDeviceState {
        var next = self
        next.homes = book
        let gone = Set(homeBook.bases.map(\.id)).subtracting(book.bases.map(\.id))
        return gone.isEmpty ? next : next.forgettingPlaceMeals(at: gone)
    }

    /// This state with `meal` noted at the place to eat `id` (Apple's reference `placeID`, the person's
    /// point `point`), which is added when new (up to ``EatingPlace/maxPlaces``). A meal already noted
    /// anywhere is not noted again.
    public func notingMeal(_ meal: EatingMeal, at id: UUID, placeID: String, point: GeoPoint) -> PlaceDeviceState {
        var places = eatingPlaces
        guard !places.hasNoted(meal.id) else { return self }
        if let index = places.firstIndex(where: { $0.id == id || $0.placeID == placeID }) {
            places[index] = places[index].noting(meal)
        } else {
            guard places.count < EatingPlace.maxPlaces else { return self }
            places.append(EatingPlace(id: id, placeID: placeID, point: point).noting(meal))
        }
        var next = self
        next.restaurants = places
        return next
    }

    /// This state with the place to eat `id` seeded with `building` (from Apple's kind of place, read and
    /// dropped by the caller), when it has none yet; a building already seeded is never replaced.
    public func seedingEatingBuilding(_ building: PlaceBuilding, at id: UUID) -> PlaceDeviceState {
        guard building.family == .food, let index = eatingPlaces.firstIndex(where: { $0.id == id }),
              eatingPlaces[index].building == nil else { return self }
        var next = self
        next.restaurants?[index].building = building
        return next
    }

    /// The votes of the workouts logged at the training place `id` (none when it has none).
    public func trainingVotes(at id: UUID) -> [PlaceBuilding?] {
        trainingVotes?.first { $0.id == id }?.votes.map { PlaceBuilding.token($0.building) } ?? []
    }

    /// This state with the workout `workoutID` noted at the training place `id` with its `vote` (once
    /// anywhere; the oldest dropped past ``TrainingPlaceVotes/maxVotes``, the place added up to
    /// ``TrainingPlaceVotes/maxPlaces``).
    public func notingWorkout(_ workoutID: UUID, vote: PlaceBuilding?, at id: UUID) -> PlaceDeviceState {
        var all = trainingVotes ?? []
        guard !all.contains(where: { $0.hasNoted(workoutID) }) else { return self }
        let entry = TrainingPlaceVotes.Vote(workout: workoutID, building: vote?.rawValue)
        if let index = all.firstIndex(where: { $0.id == id }) {
            all[index] = all[index].noting(entry)
        } else {
            guard all.count < TrainingPlaceVotes.maxPlaces else { return self }
            all.append(TrainingPlaceVotes(id: id, votes: []).noting(entry))
        }
        var next = self
        next.trainingVotes = all
        return next
    }

    /// This state with `choice` as the person's picks for its place (in place of any earlier ones; removed when
    /// everything is automatic again). A new place's picks are kept up to ``PlaceBuildingChoice/maxChoices``.
    public func choosingBuilding(_ choice: PlaceBuildingChoice) -> PlaceDeviceState {
        var all = buildingChoices ?? []
        let existed = all.contains { $0.id == choice.id }
        all.removeAll { $0.id == choice.id }
        if !choice.isAutomatic {
            guard existed || all.count < PlaceBuildingChoice.maxChoices else { return self }
            all.append(choice)
        }
        var next = self
        next.buildingChoices = all.isEmpty ? nil : all
        return next
    }

    /// This state with the place to eat `id` given the person's own name (a rename in Where you've been
    /// reaches the map's bowl too); an empty name changes nothing.
    public func renamingEatingPlace(_ id: UUID, to name: String) -> PlaceDeviceState {
        guard let label = PlaceRecord.validLabel(name), let index = eatingPlaces.firstIndex(where: { $0.id == id }) else { return self }
        var next = self
        next.restaurants?[index].label = label
        return next
    }

    /// Whether it was read from an older format and must be sealed again in the current one.
    public var needsMigration: Bool { schemaVersion != Self.currentSchema }

    /// The known place nearest `point` within ``matchRadius``, or nil.
    public func knownPlace(near point: GeoPoint) -> KnownPlace? {
        known.map { (place: $0, metres: $0.point.distance(to: point)) }
            .filter { $0.metres <= Self.matchRadius }
            .min { $0.metres < $1.metres }?.place
    }

    /// The known place the lookup refers to as `placeID`, or nil (none given, or none known).
    public func knownPlace(withPlaceID placeID: String?) -> KnownPlace? {
        guard let placeID else { return nil }
        return known.first { $0.placeID == placeID }
    }

    /// This state with a visit to `place` at `date`, unless one is already waiting there from the last
    /// ``sameVisitWindow`` (a visit Private already folded is caught by the fold itself, ``PlaceLog/folding(_:now:calendar:)``).
    public func recordingVisit(to place: UUID, at date: Date) -> PlaceDeviceState {
        let visit = PlaceStop(kind: .visit, at: date, placeID: place)
        guard !pending.contains(where: { $0.isSameVisit(as: visit) }) else { return self }
        return appending(visit)
    }

    /// This state with a new place learned at its first visit, `date`: known for matching, its record waiting
    /// for the fold, and the visit itself. Unchanged when ``PlaceLog/maxPlaces`` places are already known.
    public func learning(_ place: PlaceRecord, at date: Date) -> PlaceDeviceState {
        guard known.count < PlaceLog.maxPlaces else { return self }
        var next = self
        next.known.append(KnownPlace(id: place.id, point: place.point, placeID: place.placeID))
        next.newPlaces.append(place)
        return next.appending(PlaceStop(kind: .visit, at: date, placeID: place.id))
    }

    /// This state with `stop` waiting, the oldest dropped past ``maxPending``.
    public func appending(_ stop: PlaceStop) -> PlaceDeviceState {
        var next = self
        next.pending.append(stop)
        if next.pending.count > Self.maxPending { next.pending.removeFirst(next.pending.count - Self.maxPending) }
        return next
    }

    /// This state without the waiting walk, run or bike ride whose workout is `workoutID` (a bike ride's
    /// note's Undo, Refinements group 19); everything else stays.
    public func removingOuting(workoutID: UUID) -> PlaceDeviceState {
        var next = self
        next.pending.removeAll { $0.isOuting && $0.workoutID == workoutID }
        return next
    }

    /// This state with workout `workoutID`'s outing stop queued to leave the log at the next fold (an Undo
    /// while Private is locked), once, at most ``maxPending`` waiting.
    public func queuingOutingRemoval(workoutID: UUID) -> PlaceDeviceState {
        var undone = undoneOutings ?? []
        guard !undone.contains(workoutID), undone.count < Self.maxPending else { return self }
        undone.append(workoutID)
        var next = self
        next.undoneOutings = undone
        return next
    }

    /// Whether anything waits for a fold: stops, new places or undone outings.
    public var waitsForFold: Bool {
        !pending.isEmpty || !newPlaces.isEmpty || !(undoneOutings ?? []).isEmpty
    }

    /// This state after a fold: nothing waits; the known points, the homes, the places to eat and the meals
    /// logged at the known places stay.
    public var folded: PlaceDeviceState {
        PlaceDeviceState(known: known, pending: [], newPlaces: [], homes: homes, restaurants: restaurants,
                         trainingVotes: trainingVotes, buildingChoices: buildingChoices, placeMeals: placeMeals)
    }

    /// This state without the known places in `ids` (a day's delete emptied them), nor their meals out.
    public func forgetting(_ ids: Set<UUID>) -> PlaceDeviceState {
        guard !ids.isEmpty else { return self }
        var next = self
        next.known.removeAll { ids.contains($0.id) }
        next.newPlaces.removeAll { ids.contains($0.id) }
        next.pending.removeAll { $0.placeID.map(ids.contains) ?? false }
        next.restaurants?.removeAll { ids.contains($0.id) }
        next.trainingVotes?.removeAll { ids.contains($0.id) }
        next.buildingChoices?.removeAll { ids.contains($0.id) }
        return next.forgettingPlaceMeals(at: ids)
    }

    /// This state without the deleted `places` (W-14): forgotten for matching and no longer waiting, and
    /// the place to eat that is the same place (its id, or Apple's reference) gone with its map icon. The
    /// meals stay in the food log; the homes and hotel are untouched.
    public func forgettingPlaces(_ places: [PlaceRecord]) -> PlaceDeviceState {
        guard !places.isEmpty else { return self }
        let references = Set(places.compactMap(\.placeID))
        var next = forgetting(Set(places.map(\.id)))
        next.restaurants?.removeAll { references.contains($0.placeID) }
        return next
    }

    /// What "Delete all of it" leaves: the homes and hotel alone, which stay until they are removed in
    /// Settings › Home map (the approved policy sentence). The meals logged at them go with the rest.
    public var keepingOnlyHomes: PlaceDeviceState {
        PlaceDeviceState(known: [], pending: [], newPlaces: [], homes: homes)
    }
}
