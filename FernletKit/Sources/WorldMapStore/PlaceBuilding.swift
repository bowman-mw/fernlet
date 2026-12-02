import Foundation

/// Which little building a kept place to eat or train stands as on the map (owner-approved draft 3,
/// 2026-12-01): seven for food, four for training.
///
/// Fernlet's own key, never Apple's: the first one comes from the kind of place Apple Maps reported at the
/// moment the place was kept (read and dropped there), and the meals or workouts
/// logged at the place refine it later (``refined(seed:family:votes:)``). Only this key is stored, never
/// Apple's name or category (the MapKit terms).
///
/// Frozen at rest: the raw values are tokens in the places files and never localize.
public nonisolated enum PlaceBuilding: String, Codable, CaseIterable, Sendable {
    /// E1: a restaurant, anything else (the bowl).
    case restaurant
    /// E2: noodles, ramen, pho.
    case noodles
    /// E3: a café, coffee, tea (the cup).
    case cafe
    /// E4: pizza.
    case pizza
    /// E5: a bakery (the loaf).
    case bakery
    /// E6: a bar, brewery or winery (the mug).
    case bar
    /// E7: ice cream and dessert (the cone).
    case iceCream
    /// G1: a gym, strength (the dumbbell, the hall).
    case gym
    /// G2: boxing and martial arts (the glove, the hall).
    case boxing
    /// G3: yoga and Pilates (the lotus, the studio).
    case yoga
    /// G4: a pool (the waves, the studio).
    case pool

    /// The two families a building belongs to: a refinement never crosses from one to the other.
    public enum Family: Sendable {
        /// A place to eat or drink.
        case food
        /// A place to train.
        case training

        /// The family's building when nothing else is known.
        public var fallback: PlaceBuilding {
            switch self {
            case .food: .restaurant
            case .training: .gym
            }
        }
    }

    /// The family this building belongs to.
    public var family: Family {
        switch self {
        case .restaurant, .noodles, .cafe, .pizza, .bakery, .bar, .iceCream: .food
        case .gym, .boxing, .yoga, .pool: .training
        }
    }

    /// A known token's building, or nil for one this build doesn't know (a newer build's), so reading
    /// an older or newer file never fails over it: the place then stands as its family's fallback.
    public static func token(_ raw: String?) -> PlaceBuilding? {
        raw.flatMap(PlaceBuilding.init(rawValue:))
    }
}

// MARK: - Refining from what's logged there

extension PlaceBuilding {
    /// The fewest matching meals or workouts that change a place's building, so one odd meal never does.
    public static let refineMinimum = 2
    /// The share of what's logged at a place the leading building needs to change it (2 in 5).
    public static let refineShare = 0.4
    /// The most votes read (a place to eat keeps at most 30 meals; a space's workouts are capped likewise).
    public static let maxVotes = 60

    /// The building a place stands as: the leading building among `votes` (one per meal or workout logged
    /// there, nil for one that says nothing) when it has at least ``refineMinimum`` of them and
    /// ``refineShare`` of every vote cast, else `seed`, else the family's fallback. Only buildings of
    /// `family` count; a tie keeps the seed when the seed is one of the leaders, else the one listed first.
    public static func refined(seed: PlaceBuilding?, family: Family, votes: [PlaceBuilding?]) -> PlaceBuilding {
        let base = seed.flatMap { $0.family == family ? $0 : nil } ?? family.fallback
        let read = votes.suffix(maxVotes)
        guard !read.isEmpty else { return base }
        var counts: [PlaceBuilding: Int] = [:]
        for vote in read {
            guard let vote, vote.family == family else { continue }
            counts[vote, default: 0] += 1
        }
        guard let best = counts.values.max(), best >= refineMinimum,
              Double(best) >= refineShare * Double(read.count) else { return base }
        if counts[base] == best { return base }
        return allCases.first { counts[$0] == best } ?? base
    }

    /// The building a meal's name points to, or nil when it says nothing particular ("Lunch", "Pad thai").
    /// Matching inputs, never shown: English and Spanish words, lowercased, whole words or phrases.
    public static func vote(forMeal name: String) -> PlaceBuilding? {
        let words = " " + name.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .map { $0.isLetter || $0.isNumber ? $0 : " " }.reduce(into: "") { $0.append($1) } + " "
        for (building, keys) in mealWords {
            if keys.contains(where: { words.contains(" \($0) ") }) { return building }
        }
        return nil
    }

    /// The words that point a meal to a building, in the order they're tried (ice cream before café, so
    /// "affogato" isn't a coffee; pizza before bakery).
    static let mealWords: [(PlaceBuilding, [String])] = [
        (.iceCream, ["ice cream", "gelato", "sundae", "froyo", "frozen yogurt", "sorbet", "affogato", "helado", "milkshake"]),
        (.noodles, ["ramen", "pho", "udon", "soba", "noodle", "noodles", "laksa", "lo mein", "chow mein", "fideos"]),
        (.pizza, ["pizza", "pizzas", "calzone", "margherita"]),
        (.bar, ["beer", "beers", "ipa", "lager", "pint", "stout", "pilsner", "ale", "wine", "cocktail", "cocktails",
                "margarita", "mojito", "negroni", "spritz", "cerveza", "cana", "vino", "whisky", "whiskey", "cider"]),
        (.cafe, ["latte", "coffee", "espresso", "cappuccino", "americano", "flat white", "mocha", "macchiato", "cortado",
                 "chai", "matcha", "tea", "cafe con leche", "cafe"]),
        (.bakery, ["croissant", "croissants", "bagel", "bagels", "muffin", "muffins", "scone", "scones", "pastry",
                   "pastries", "donut", "doughnut", "danish", "bread", "sourdough", "baguette", "brioche", "napolitana"]),
    ]
}

/// The workouts logged at one kept gym or workout space (place buildings, 2026-12-01): each workout's id,
/// so it is noted once, and the building it points to (its token, nil for one that says nothing). Never
/// its time, day or anything else about it.
///
/// Frozen at rest: `id`, `votes`, `workout` and `building` are field names; `building` holds a
/// ``PlaceBuilding`` raw value, read tolerantly (``PlaceBuilding/token(_:)``).
public nonisolated struct TrainingPlaceVotes: Codable, Equatable, Identifiable, Sendable {
    /// The most workouts remembered per place.
    public static let maxVotes = 30
    /// The most training places remembered.
    public static let maxPlaces = 100

    /// One workout's vote.
    public struct Vote: Codable, Equatable, Sendable {
        /// The workout's id in the log.
        public let workout: UUID
        /// The building it points to, as a token; nil when it says nothing.
        public let building: String?

        /// The workout `workout`'s vote for `building`.
        public init(workout: UUID, building: String?) {
            self.workout = workout
            self.building = building
        }
    }

    /// The kept gym's or workout space's id.
    public let id: UUID
    /// The votes, oldest first, at most ``maxVotes``.
    public var votes: [Vote]

    /// The place `id` with `votes`.
    public init(id: UUID, votes: [Vote]) {
        self.id = id
        self.votes = Array(votes.suffix(Self.maxVotes))
    }

    /// Whether the workout `id` is noted here.
    public func hasNoted(_ id: UUID) -> Bool {
        votes.contains { $0.workout == id }
    }

    /// This place with `vote` noted (the oldest dropped past ``maxVotes``).
    public func noting(_ vote: Vote) -> TrainingPlaceVotes {
        guard !hasNoted(vote.workout) else { return self }
        var next = self
        next.votes.append(vote)
        if next.votes.count > Self.maxVotes { next.votes.removeFirst(next.votes.count - Self.maxVotes) }
        return next
    }
}

/// The person's own picks for how one kept place stands on the map (the Customize sheet, owner-approved
/// 2026-12-01): a building, a wall and an awning, each nil for automatic. Their pick always wins over the
/// automatic one. Fernlet's own tokens only, kept on this iPhone beside the place.
///
/// Frozen at rest: `id`, `building`, `wall` and `awning` are field names. `building` holds a
/// ``PlaceBuilding`` raw value or a workout-space preset's id (`home-setup`, `apartment-gym`, `hotel-gym`);
/// `wall` and `awning` hold the app's colour tokens. All are plain strings, so a token this build doesn't
/// know reads as a string and is drawn as automatic.
public nonisolated struct PlaceBuildingChoice: Codable, Equatable, Identifiable, Sendable {
    /// The most places with a pick kept.
    public static let maxChoices = 400

    /// The kept place's, place to eat's or workout space's id.
    public let id: UUID
    /// The building picked, as a token; nil for automatic.
    public var building: String?
    /// The wall colour picked, as a token; nil for automatic.
    public var wall: String?
    /// The awning colour picked, as a token; nil for automatic.
    public var awning: String?

    /// The picks for place `id`.
    public init(id: UUID, building: String? = nil, wall: String? = nil, awning: String? = nil) {
        self.id = id
        self.building = building
        self.wall = wall
        self.awning = awning
    }

    /// Whether everything is automatic again (nothing to keep).
    public var isAutomatic: Bool { building == nil && wall == nil && awning == nil }
}
