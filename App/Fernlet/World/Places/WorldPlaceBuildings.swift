import FernletDomainModel
import FernletUI
import SwiftUI
import WorldMapStore

/// What a kept place stands as on the map (owner-approved draft 3, 2026-12-01): one of the eleven little
/// buildings in its wall and awning colours, or, for a workout space made from the home, apartment or hotel
/// preset, that preset's own Your spaces sprite (G5–G7).
nonisolated enum WorldMarkerLook: Equatable, Sendable {
    /// A building of `building`'s kind, in `wall` and `awning`.
    case building(PlaceBuilding, wall: WorldPlaceBuildingArt.Wall, awning: WorldPlaceBuildingArt.Awning)
    /// A workout space drawn as its preset's sprite (`home-setup`, `apartment-gym`, `hotel-gym`).
    case space(templateID: String)

    /// The presets whose spaces keep their own sprite.
    static let spaceTemplates: Set<String> = ["home-setup", "apartment-gym", "hotel-gym"]

    /// `building` in its standard colours.
    static func standard(_ building: PlaceBuilding) -> WorldMarkerLook {
        let look = WorldPlaceBuildingArt.standard(building)
        return .building(building, wall: look.wall, awning: look.awning)
    }
}

/// Owner's pick B (2026-12-01): two places of the same kind within about 400 m get different walls (and, for
/// a shop, a different awning), chosen from the place's own id, so a place's colours never change as the
/// map pans. A pure function over every kept place at once, never over what's on screen.
nonisolated enum WorldBuildingColours {
    /// How near two places of one kind must be to get different colours, in metres.
    static let neighbourRadius = 400.0
    /// The most places coloured at once (every kept place, well within this).
    static let maxPlaces = 1_000

    /// The colours other than a kind's standard ones, in the order they're offered (the draft's trio first).
    static let shopAlternates: [(WorldPlaceBuildingArt.Wall, WorldPlaceBuildingArt.Awning)] = [
        (.cream, .blue), (.butter, .gold), (.sage, .green), (.sky, .red), (.rose, .plum), (.stone, .pink),
        (.cream, .red), (.butter, .green), (.sky, .gold), (.rose, .blue),
    ]

    /// Each place's look: its kind's standard colours, unless a same-kind place within ``neighbourRadius``
    /// that comes before it (by id) already has them; then the first colours its id picks that no such
    /// neighbour has. Places are ordered by id, so the answer doesn't depend on the order given.
    static func looks(for places: [(id: UUID, point: GeoPoint, building: PlaceBuilding)]) -> [UUID: WorldMarkerLook] {
        let ordered = places.prefix(maxPlaces).sorted { $0.id.uuidString < $1.id.uuidString }
        var chosen: [(id: UUID, point: GeoPoint, building: PlaceBuilding, wall: WorldPlaceBuildingArt.Wall, awning: WorldPlaceBuildingArt.Awning)] = []
        var looks: [UUID: WorldMarkerLook] = [:]
        for place in ordered {
            let near = chosen.filter { $0.building == place.building && $0.point.distance(to: place.point) <= neighbourRadius }
            let colours = pick(for: place.building, id: place.id, takenWalls: Set(near.map(\.wall)),
                               takenAwnings: Set(near.map(\.awning)))
            chosen.append((place.id, place.point, place.building, colours.wall, colours.awning))
            looks[place.id] = .building(place.building, wall: colours.wall, awning: colours.awning)
        }
        return looks
    }

    /// The standard colours when no near neighbour has them, else an alternate the id picks among those no
    /// neighbour has (a shop's wall and awning both new; a hall's or studio's wall).
    static func pick(for building: PlaceBuilding, id: UUID, takenWalls: Set<WorldPlaceBuildingArt.Wall>,
                     takenAwnings: Set<WorldPlaceBuildingArt.Awning>) -> (wall: WorldPlaceBuildingArt.Wall, awning: WorldPlaceBuildingArt.Awning) {
        let standard = WorldPlaceBuildingArt.standard(building)
        let shop = standard.body.hasAwning
        let free = { (wall: WorldPlaceBuildingArt.Wall, awning: WorldPlaceBuildingArt.Awning) in
            !takenWalls.contains(wall) && (!shop || !takenAwnings.contains(awning))
        }
        if free(standard.wall, standard.awning) { return (standard.wall, standard.awning) }
        let offered = shop ? shopAlternates : WorldPlaceBuildingArt.Wall.allCases.map { ($0, standard.awning) }
        let open = offered.filter { free($0.0, $0.1) && ($0.0 != standard.wall || $0.1 != standard.awning) }
        guard !open.isEmpty else { return (standard.wall, standard.awning) }
        let index = Int(id.stableSeed % UInt64(open.count))
        return (open[index].0, open[index].1)
    }
}

extension FernletStore {
    /// How far a workout's end and the reading that places it may be apart (place buildings).
    static let worldWorkoutFixWindow: TimeInterval = 45 * 60

    /// `markers` dressed as their buildings: each one's kind, then its colours among same-kind neighbours
    /// (owner's pick B). A marker already given a space's look keeps it.
    func worldDressedMarkers(_ markers: [WorldMapMarker]) -> [WorldMapMarker] {
        let built = markers.compactMap { marker -> (id: UUID, point: GeoPoint, building: PlaceBuilding)? in
            guard marker.look == nil else { return nil }
            return (marker.id, marker.point, marker.building ?? marker.kind.fallbackBuilding)
        }
        let looks = WorldBuildingColours.looks(for: built)
        return markers.map { marker in
            var dressed = marker
            if dressed.look == nil { dressed.look = looks[marker.id] }
            return dressed
        }
    }

    /// The building a training place stands as: its seed refined by the workouts noted there.
    func worldTrainingBuilding(seed: PlaceBuilding?, at id: UUID) -> PlaceBuilding {
        let votes = worldPlaces.trainingVotes.first { $0.id == id }?.votes.map { PlaceBuilding.token($0.building) } ?? []
        return PlaceBuilding.refined(seed: seed, family: .training, votes: votes)
    }

    /// Notes today's workouts logged at a kept gym or workout space (place buildings, owner's pick A): a
    /// workout that ended within ``worldWorkoutFixWindow`` of the latest precise reading, when that reading
    /// stands within a space pin's match radius of the place. Only the workout's id and the building it points
    /// to are kept. Nothing in a decoy.
    func noteWorldWorkoutsAtPlaces() {
        guard !duressSessionActive, let fix = worldLocation.latest, fix.isPrecise else { return }
        let gyms = worldPlaces.keptPlaces.filter { $0.icon == .gym }.map { (id: $0.id, point: $0.point) }
        let spaces = worldSpaceMarkers(near: nil).map { (id: $0.id, point: $0.point) }
        guard let place = (spaces + gyms).map({ (id: $0.id, metres: $0.point.distance(to: fix.point)) })
            .filter({ $0.metres <= SpacePinStore.matchRadius }).min(by: { $0.metres < $1.metres }) else { return }
        let votes = day.workouts.filter { abs($0.completedAt.timeIntervalSince(fix.at)) <= Self.worldWorkoutFixWindow }
            .map { (workout: $0.id, vote: Self.worldBuildingVote(for: $0)) }
        guard !votes.isEmpty else { return }
        worldPlaces.noteWorkouts(votes, at: place.id)
    }

    /// The building a workout points to: yoga and its kin the studio, swimming the pool, boxing and martial arts
    /// the glove, strength the gym; anything else nothing.
    nonisolated static func worldBuildingVote(for workout: Workout) -> PlaceBuilding? {
        switch workout.activityType {
        case .yoga, .pilates, .barre, .mindAndBody, .flexibility, .taiChi: return .yoga
        case .swimmingPool, .swimmingOpenWater: return .pool
        case .boxing, .kickboxing, .martialArts, .wrestling: return .boxing
        case .functionalStrengthTraining, .traditionalStrengthTraining, .crossTraining, .coreTraining: return .gym
        case nil: return workout.mode == .strengthTraining ? .gym : nil
        default: return nil
        }
    }
}

extension WorldPlacesKeeper {
    /// Notes `votes` (each workout once anywhere) at the kept gym or workout space `id`. Nothing in a decoy.
    func noteWorkouts(_ votes: [(workout: UUID, vote: PlaceBuilding?)], at id: UUID) {
        guard !isDecoy, !votes.isEmpty else { return }
        update { state in
            votes.prefix(TrainingPlaceVotes.maxVotes).reduce(state) { $0.notingWorkout($1.workout, vote: $1.vote, at: id) }
        }
    }
}

nonisolated extension WorldMapMarker.Kind {
    /// The building a marker of this kind stands as when nothing else is known.
    var fallbackBuilding: PlaceBuilding {
        isEatingPlace ? .restaurant : .gym
    }
}

/// A kept place's building on the map (draft 3), with the photos taken there as a small print on its board.
/// Each art pixel is a whole number of device pixels, about 7 on a 3× screen (``pixel(displayScale:)``), so a
/// building is about 44 × 63 points.
struct WorldPlaceBuildingView: View {
    let marker: WorldMapMarker
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        ZStack(alignment: .topTrailing) {
            WorldSpriteView(sprite: sprite, scale: scale)
                .shadow(color: WorldPalette.ink.opacity(0.3), radius: 0, x: 0, y: 3)
            if let photos = marker.photos, !photos.photoIDs.isEmpty {
                WorldMiniPrint(count: photos.photoIDs.count)
                    .offset(x: 12, y: -10)
            }
        }
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }

    /// Points per art pixel: 7 device pixels on a 3× screen, the nearest whole number of device pixels on
    /// any other.
    static func pixel(displayScale: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return max(1, (7 * scale / 3).rounded()) / scale
    }

    /// Points per pixel of a space's preset sprite: 5/3 of a building's (the draft's 10 to 6), whole device pixels.
    static func spacePixel(displayScale: CGFloat) -> CGFloat {
        let scale = max(displayScale, 1)
        return max(1, (35 * scale / 9).rounded()) / scale
    }

    private var look: WorldMarkerLook { marker.look ?? .standard(marker.building ?? marker.kind.fallbackBuilding) }

    private var sprite: WorldSprite {
        switch look {
        case .building(let building, let wall, let awning): WorldPlaceBuildingArt.sprite(for: building, wall: wall, awning: awning)
        case .space(let templateID): YourSpacesSprites.sprite(forTemplate: templateID)
        }
    }

    private var scale: CGFloat {
        switch look {
        case .building: Self.pixel(displayScale: displayScale)
        case .space: Self.spacePixel(displayScale: displayScale)
        }
    }
}
