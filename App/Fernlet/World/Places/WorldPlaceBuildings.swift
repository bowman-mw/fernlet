import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// What a kept place stands as on the map (owner-approved draft 3, 2026-12-01): one of the eleven little
/// buildings in its wall and awning colours, or, for a workout space made from the home, apartment or hotel
/// preset, that preset's own Your spaces sprite (G5–G7).
nonisolated enum WorldMarkerLook: Hashable, Sendable {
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

    /// `markers` dressed as their buildings: the person's own building pick first (the Customize sheet), else
    /// its kind; then its colours among same-kind neighbours (owner's pick B), with the person's own wall and
    /// awning over them. A marker already given a space's look keeps it unless the person picked a building.
    func worldDressedMarkers(_ markers: [WorldMapMarker]) -> [WorldMapMarker] {
        let choices = Dictionary(worldPlaces.buildingChoices.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        return WorldBuildingPicks.dressed(markers, choices: choices)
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

/// How the person's own picks (the Customize sheet, owner-approved 2026-12-01: C1 + C2, P1, building + colours
/// + name, own family only) change a marker: pure, so the rules are tested without a store.
nonisolated enum WorldBuildingPicks {
    /// The buildings the sheet offers a marker: its own family only (owner's Q4). A place to eat gets the seven
    /// shops; a gym or workout space the four training buildings and the three Your spaces presets.
    static func offered(for kind: WorldMapMarker.Kind) -> [WorldMarkerLook] {
        if kind.isEatingPlace {
            return PlaceBuilding.allCases.filter { $0.family == .food }.map(WorldMarkerLook.standard)
        }
        return PlaceBuilding.allCases.filter { $0.family == .training }.map(WorldMarkerLook.standard)
            + ["home-setup", "apartment-gym", "hotel-gym"].map { WorldMarkerLook.space(templateID: $0) }
    }

    /// `markers` dressed: the automatic look of each (its kind in neighbour colours) kept as
    /// ``WorldMapMarker/automaticLook``, and the look it stands as with the person's `choices` over it.
    static func dressed(_ markers: [WorldMapMarker], choices: [UUID: PlaceBuildingChoice]) -> [WorldMapMarker] {
        let automatic = neighbourDressed(markers)
        let picked = neighbourDressed(markers.map { applyingBuilding(choices[$0.id], to: $0) })
        return zip(picked, automatic).map { picked, automatic in
            var dressed = picked
            dressed.look = picked.look.map { applyingColours(choices[picked.id], to: $0) }
            dressed.automaticLook = automatic.look
            return dressed
        }
    }

    /// `markers` with each building given its colours among same-kind neighbours (a space's preset keeps its look).
    static func neighbourDressed(_ markers: [WorldMapMarker]) -> [WorldMapMarker] {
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

    /// What the Customize sheet previews: the `automatic` look, or the picked building in its standard colours,
    /// with the picked wall and awning over either.
    static func preview(automatic: WorldMarkerLook, kind: WorldMapMarker.Kind, choice: PlaceBuildingChoice) -> WorldMarkerLook {
        guard choice.building != nil else { return applyingColours(choice, to: automatic) }
        let picked = applyingBuilding(choice, to: WorldMapMarker(id: choice.id, kind: kind, name: "", point: GeoPoint(0, 0), look: automatic))
        let look = picked.look ?? .standard(picked.building ?? kind.fallbackBuilding)
        return applyingColours(choice, to: look)
    }

    /// The token a picked look is kept as: the building's raw value, or the preset's id.
    static func token(for look: WorldMarkerLook) -> String {
        switch look {
        case .building(let building, _, _): building.rawValue
        case .space(let templateID): templateID
        }
    }

    /// `marker` with the person's building pick in `choice` (when it's one of its family's), else as it was.
    static func applyingBuilding(_ choice: PlaceBuildingChoice?, to marker: WorldMapMarker) -> WorldMapMarker {
        guard let token = choice?.building else { return marker }
        var picked = marker
        if WorldMarkerLook.spaceTemplates.contains(token), !marker.kind.isEatingPlace {
            picked.look = .space(templateID: token)
            picked.building = nil
        } else if let building = PlaceBuilding.token(token), building.family == marker.kind.fallbackBuilding.family {
            picked.look = nil
            picked.building = building
        }
        return picked
    }

    /// `look` with the person's own wall and awning in `choice` over its colours (a space's preset sprite has none).
    static func applyingColours(_ choice: PlaceBuildingChoice?, to look: WorldMarkerLook) -> WorldMarkerLook {
        guard case .building(let building, let wall, let awning) = look, let choice else { return look }
        return .building(building, wall: choice.wall.flatMap(WorldPlaceBuildingArt.Wall.init(rawValue:)) ?? wall,
                         awning: choice.awning.flatMap(WorldPlaceBuildingArt.Awning.init(rawValue:)) ?? awning)
    }
}

extension WorldPlacesKeeper {
    /// Keeps `choice` as the person's picks for its place (removed when all automatic again). Nothing in a decoy.
    func chooseBuilding(_ choice: PlaceBuildingChoice) {
        guard !isDecoy else { return }
        update { $0.choosingBuilding(choice) }
    }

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

    private var sprite: WorldSprite { Self.art(for: marker, displayScale: displayScale).sprite }

    private var scale: CGFloat { Self.art(for: marker, displayScale: displayScale).scale }

    /// `marker`'s sprite and its points per pixel on a `displayScale` screen: its building, or its space's
    /// preset. The map widget's one-colour picture draws the same art (``WorldWidgetMonoCanvas``).
    static func art(for marker: WorldMapMarker, displayScale: CGFloat) -> (sprite: WorldSprite, scale: CGFloat) {
        switch marker.look ?? .standard(marker.building ?? marker.kind.fallbackBuilding) {
        case .building(let building, let wall, let awning):
            (WorldPlaceBuildingArt.sprite(for: building, wall: wall, awning: awning), pixel(displayScale: displayScale))
        case .space(let templateID):
            (YourSpacesSprites.sprite(forTemplate: templateID), spacePixel(displayScale: displayScale))
        }
    }
}

/// Which kept places' name tags have room on the map (owner, 2026-12-01: "if there is a lot of overlap, hide the
/// name tag until it has been zoomed in enough to have space to show the names"). Every building always shows;
/// tags are placed in the markers' order (nearest the person first), and a tag that would overlap a building or
/// a tag already placed waits until zooming in gives it room. The sizes follow ``WorldMapMarkerView``: a building
/// about 44 × 63 points, 4 points of gap, then a 26-point tag about 8.6 points a letter wide plus its frame,
/// the whole stack centred on the place's point.
nonisolated enum WorldNameTagLayout {
    /// A building's size, in points.
    static let building = CGSize(width: 44, height: 63)
    /// The gap between a building and its tag, and the tag's height.
    static let gap: CGFloat = 4
    static let tagHeight: CGFloat = 26
    /// How much two shapes may touch before they count as overlapping, in points.
    static let tolerance: CGFloat = 2
    /// The most markers laid out (every kept place, well within this).
    static let maxMarkers = 300

    /// A tag's width for `name`, in points (15-pt DM Sans Bold, 10 points of padding a side, the 3-point frame).
    static func tagWidth(_ name: String) -> CGFloat {
        min(CGFloat(name.count) * 8.6 + 26, 280)
    }

    /// The building's frame for a marker centred on `point` (its stack's centre).
    static func buildingFrame(at point: CGPoint) -> CGRect {
        let top = point.y - (building.height + gap + tagHeight) / 2
        return CGRect(x: point.x - building.width / 2, y: top, width: building.width, height: building.height)
    }

    /// The tag's frame for `name` on a marker centred on `point`.
    static func tagFrame(at point: CGPoint, name: String) -> CGRect {
        let top = point.y - (building.height + gap + tagHeight) / 2 + building.height + gap
        let width = tagWidth(name)
        return CGRect(x: point.x - width / 2, y: top, width: width, height: tagHeight)
    }

    /// The ids whose tags show: each in turn, unless its tag would overlap another marker's building or a tag
    /// already shown.
    static func shown(_ markers: [(id: UUID, point: CGPoint, name: String)]) -> Set<UUID> {
        let laid = Array(markers.prefix(maxMarkers))
        let buildings = laid.map { (id: $0.id, frame: buildingFrame(at: $0.point).insetBy(dx: tolerance, dy: tolerance)) }
        var placed: [CGRect] = []
        var shown = Set<UUID>()
        for marker in laid where !marker.name.isEmpty {
            let tag = tagFrame(at: marker.point, name: marker.name).insetBy(dx: tolerance, dy: tolerance)
            let hitsBuilding = buildings.contains { $0.id != marker.id && $0.frame.intersects(tag) }
            guard !hitsBuilding, !placed.contains(where: { $0.intersects(tag) }) else { continue }
            placed.append(tag)
            shown.insert(marker.id)
        }
        return shown
    }
}
