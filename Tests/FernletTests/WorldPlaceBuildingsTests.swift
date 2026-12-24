import FernletDomainModel
import FernletLook
import Foundation
import Testing
import UIKit
import WorldMapStore
@testable import Fernlet

/// The place buildings (owner-approved draft 3, 2026-12-01) and the lumpy home and hotel clearing (D1): the
/// building a place stands as (Apple's kind first, refined by what's logged there), the frozen, tolerant
/// building token, the art's shape, the neighbour colours, and the clearing's lumps.
@MainActor
struct WorldPlaceBuildingsTests {
    private static let here = GeoPoint(45.5047, -122.6359)

    // MARK: - Which building

    @Test func mealNamesPointToBuildings() {
        #expect(PlaceBuilding.vote(forMeal: "Tonkotsu ramen") == .noodles)
        #expect(PlaceBuilding.vote(forMeal: "Pho tai") == .noodles)
        #expect(PlaceBuilding.vote(forMeal: "Iced oat latte") == .cafe)
        #expect(PlaceBuilding.vote(forMeal: "Café con leche") == .cafe)
        #expect(PlaceBuilding.vote(forMeal: "Affogato") == .iceCream)
        #expect(PlaceBuilding.vote(forMeal: "Margherita pizza") == .pizza)
        #expect(PlaceBuilding.vote(forMeal: "Almond croissant") == .bakery)
        #expect(PlaceBuilding.vote(forMeal: "Hazy IPA") == .bar)
        #expect(PlaceBuilding.vote(forMeal: "Pad thai") == nil)
        #expect(PlaceBuilding.vote(forMeal: "Pan-seared salmon") == nil)
        #expect(PlaceBuilding.vote(forMeal: "Teapot noodle") == .noodles)
    }

    @Test func oneOddMealDoesNotFlipABuilding() {
        let votes: [PlaceBuilding?] = [nil, nil, .noodles, nil]
        #expect(PlaceBuilding.refined(seed: .restaurant, family: .food, votes: votes) == .restaurant)
        #expect(PlaceBuilding.refined(seed: nil, family: .food, votes: [.noodles]) == .restaurant)
    }

    @Test func enoughMealsRefineTheSeed() {
        #expect(PlaceBuilding.refined(seed: .restaurant, family: .food, votes: [.noodles, nil, .noodles, nil]) == .noodles)
        #expect(PlaceBuilding.refined(seed: .restaurant, family: .food, votes: [.cafe, .cafe, nil, nil, nil, nil]) == .restaurant)
        // A tie keeps the seed when the seed leads too.
        #expect(PlaceBuilding.refined(seed: .cafe, family: .food, votes: [.cafe, .cafe, .bakery, .bakery]) == .cafe)
    }

    @Test func refiningNeverCrossesFamilies() {
        #expect(PlaceBuilding.refined(seed: .gym, family: .food, votes: []) == .restaurant)
        #expect(PlaceBuilding.refined(seed: .gym, family: .training, votes: [.cafe, .cafe, .cafe]) == .gym)
        #expect(PlaceBuilding.refined(seed: nil, family: .training, votes: [.yoga, .yoga, .gym]) == .yoga)
    }

    @Test func workoutsPointToTrainingBuildings() {
        let yoga = Workout(name: "Flow", type: .cardio, mode: .activity, activityType: .yoga, exercises: "", rpe: nil, notes: "",
                           duration: 45, intensity: .light)
        let swim = Workout(name: "Laps", type: .cardio, mode: .activity, activityType: .swimmingPool, exercises: "", rpe: nil,
                           notes: "", duration: 30, intensity: .moderate)
        let lift = Workout(name: "Push", type: .upper, exercises: "", rpe: nil, notes: "", duration: 50, intensity: .moderate)
        let run = Workout(name: "Run", type: .cardio, mode: .activity, activityType: .running, exercises: "", rpe: nil, notes: "",
                          duration: 30, intensity: .moderate)
        #expect(FernletStore.worldBuildingVote(for: yoga) == .yoga)
        #expect(FernletStore.worldBuildingVote(for: swim) == .pool)
        #expect(FernletStore.worldBuildingVote(for: lift) == .gym)
        #expect(FernletStore.worldBuildingVote(for: run) == nil)
    }

    // MARK: - The frozen token

    @Test func buildingTokensAreFrozen() {
        #expect(PlaceBuilding.allCases.map(\.rawValue) == ["restaurant", "noodles", "cafe", "pizza", "bakery", "bar", "iceCream",
                                                            "gym", "boxing", "yoga", "pool"])
    }

    @Test func anUnknownBuildingTokenReadsAsNone() throws {
        let json = """
        {"id":"6C000000-0000-0000-0000-000000000001","placeID":"I-x","point":{"latitude":45.5,"longitude":-122.6},
         "meals":[],"mealCount":3,"building":"spaceship"}
        """
        let place = try JSONDecoder().decode(EatingPlace.self, from: Data(json.utf8))
        #expect(place.building == nil)
        #expect(place.mealCount == 3)
        let seeded = EatingPlace(placeID: "I-x", point: Self.here, building: .cafe)
        let again = try JSONDecoder().decode(EatingPlace.self, from: JSONEncoder().encode(seeded))
        #expect(again == seeded)
    }

    @Test func anOldEatingPlaceReadsWithNoBuilding() throws {
        let json = """
        {"id":"6C000000-0000-0000-0000-000000000001","placeID":"I-x","point":{"latitude":45.5,"longitude":-122.6},
         "meals":[{"id":"6C000000-0000-0000-0000-000000000009","name":"Ramen"}],"mealCount":1}
        """
        let place = try JSONDecoder().decode(EatingPlace.self, from: Data(json.utf8))
        #expect(place.building == nil)
        #expect(place.standingBuilding == .restaurant)
    }

    @Test func keptPlaceMarksReadOverAnUnknownBuilding() throws {
        let marks = WorldPlaceMarks(quiet: [], kept: [WorldKeptPlace(id: UUID(), point: Self.here, placeID: "I-g", icon: .gym, label: nil,
                                                                      building: .yoga)])
        var json = try #require(String(data: JSONEncoder().encode(marks), encoding: .utf8))
        #expect(json.contains("\"yoga\""))
        json = json.replacingOccurrences(of: "\"yoga\"", with: "\"trampoline\"")
        let read = try JSONDecoder().decode(WorldPlaceMarks.self, from: Data(json.utf8))
        #expect(read.kept.count == 1)
        #expect(read.kept.first?.building == nil)
        #expect(read.seedingBuilding(.pool, at: marks.kept[0].id).kept.first?.building == .pool)
        #expect(marks.seedingBuilding(.pool, at: marks.kept[0].id).kept.first?.building == .yoga)
    }

    @Test func workoutsAreNotedOnceAndBounded() throws {
        let space = UUID(), workout = UUID()
        var state = PlaceDeviceState.empty.notingWorkout(workout, vote: .yoga, at: space)
        state = state.notingWorkout(workout, vote: .yoga, at: space)
        #expect(state.trainingVotes(at: space) == [.yoga])
        for _ in 0..<(TrainingPlaceVotes.maxVotes + 5) { state = state.notingWorkout(UUID(), vote: .pool, at: space) }
        #expect(state.trainingVotes(at: space).count == TrainingPlaceVotes.maxVotes)
        let read = try JSONDecoder().decode(PlaceDeviceState.self, from: JSONEncoder().encode(state))
        #expect(read == state)
        #expect(read.forgetting([space]).trainingVotes(at: space).isEmpty)
    }

    @Test func aSeedIsNeverReplaced() {
        let place = EatingPlace(placeID: "I-x", point: Self.here)
        let state = PlaceDeviceState(known: [], pending: [], newPlaces: [], restaurants: [place])
        let seeded = state.seedingEatingBuilding(.cafe, at: place.id)
        #expect(seeded.eatingPlaces.first?.building == .cafe)
        #expect(seeded.seedingEatingBuilding(.bar, at: place.id).eatingPlaces.first?.building == .cafe)
        #expect(state.seedingEatingBuilding(.gym, at: place.id) == state)
    }

    // MARK: - The art

    @Test func everyBuildingIsTheDraftsShape() {
        for building in PlaceBuilding.allCases {
            let sprite = WorldPlaceBuildingArt.sprite(for: building, wall: .cream, awning: .red)
            #expect(sprite.height == 27, "\(building)")
            #expect(sprite.rows.allSatisfy { $0.count == WorldPlaceBuildingArt.width }, "\(building)")
            let keys = Set(sprite.rows.joined()).subtracting(["."])
            #expect(keys.isSubset(of: Set(sprite.palette.keys)), "\(building)")
            let emblem = WorldPlaceBuildingArt.emblem(of: building)
            #expect(emblem.count <= 9 && emblem.allSatisfy { $0.count <= 11 }, "\(building)")
        }
    }

    @Test func theBoardCentresItsEmblem() {
        let board = WorldPlaceBuildingArt.board(WorldPlaceBuildingArt.emblem(of: .restaurant))
        #expect(board.count == 9 && board.allSatisfy { $0.count == 11 })
        // The bowl is 9 × 6: one column and one row of cream above and to the left.
        #expect(board[1] == "ccccccckkcc")
    }

    @Test func awningStripesAreTwoPixelsWide() {
        let rows = WorldPlaceBuildingArt.rows(for: .cafe, body: .shop)
        let awning = rows[16]
        #expect(awning == "AAccAAccAAccAAccAAc")
    }

    @Test func aBuildingIsSevenDevicePixelsAPixelOnAThreeTimesScreen() {
        #expect(WorldPlaceBuildingView.pixel(displayScale: 3) * 3 == 7)
        #expect(WorldPlaceBuildingView.pixel(displayScale: 2) * 2 == 5)
        #expect(WorldPlaceBuildingView.spacePixel(displayScale: 3) == 4)
    }

    // MARK: - Neighbour colours (pick B)

    @Test func nearbyPlacesOfOneKindGetOtherColours() {
        let a = UUID(uuidString: "00000000-0000-0000-0000-00000000000A") ?? UUID()
        let b = UUID(uuidString: "00000000-0000-0000-0000-00000000000B") ?? UUID()
        let c = UUID(uuidString: "00000000-0000-0000-0000-00000000000C") ?? UUID()
        let places = [(id: b, point: Self.here.offset(east: 150, north: 0), building: PlaceBuilding.cafe),
                      (id: a, point: Self.here, building: PlaceBuilding.cafe),
                      (id: c, point: Self.here.offset(east: 0, north: 3_000), building: PlaceBuilding.cafe)]
        let looks = WorldBuildingColours.looks(for: places)
        #expect(looks[a] == .standard(.cafe))
        #expect(looks[c] == .standard(.cafe))
        guard case .building(_, let wallB, let awningB)? = looks[b] else { Issue.record("no look"); return }
        #expect(wallB != .sage && awningB != .green)
        // The same answer whatever order the places come in.
        #expect(WorldBuildingColours.looks(for: places.reversed()) == looks)
    }

    @Test func differentKindsNeverAskForOtherColours() {
        let places = [(id: UUID(), point: Self.here, building: PlaceBuilding.cafe),
                      (id: UUID(), point: Self.here.offset(east: 20, north: 0), building: PlaceBuilding.pizza)]
        let looks = WorldBuildingColours.looks(for: places)
        #expect(looks[places[0].id] == .standard(.cafe))
        #expect(looks[places[1].id] == .standard(.pizza))
    }

    // MARK: - The lumpy clearing (D1)

    @Test func theSameIdGivesTheSameLumps() {
        let id = UUID(uuidString: "6C000000-0000-0000-0000-000000000002") ?? UUID()
        let first = MercatorHexGrid.lumpyDisc(around: Self.here, radius: 1_000, shape: LumpyClearing(id: id))
        let again = MercatorHexGrid.lumpyDisc(around: Self.here, radius: 1_000, shape: LumpyClearing(id: id))
        #expect(Set(first) == Set(again))
        #expect(LumpyClearing(id: id) == LumpyClearing(id: id))
        // FNV-1a over the id's bytes: fixed forever, never Swift's per-launch hash.
        #expect(UUID(uuidString: "00000000-0000-0000-0000-000000000000")?.stableSeed == 0x8820_1FB9_60FF_6465)
        #expect(id.stableSeed == UUID(uuidString: id.uuidString)?.stableSeed)
        #expect(Set(first) != Set(MercatorHexGrid.disc(around: Self.here, radius: 1_000)))
    }

    @Test func theReachStaysInBounds() {
        for n in 0..<40 {
            let shape = LumpyClearing(id: UUID())
            #expect(shape.harmonics.first.map { [3, 4].contains($0.lobes) } == true)
            for step in 0..<360 {
                let reach = shape.reach(toward: Double(step) * .pi / 180)
                #expect(reach >= LumpyClearing.minReach && reach <= LumpyClearing.maxReach, "shape \(n) at \(step)°")
            }
        }
    }

    @Test func theAreaStaysCloseToTheCircles() {
        let circle = Double(MercatorHexGrid.disc(around: Self.here, radius: 1_000).count)
        for _ in 0..<12 {
            let lumps = Double(MercatorHexGrid.lumpyDisc(around: Self.here, radius: 1_000, shape: LumpyClearing(id: UUID())).count)
            #expect(abs(lumps / circle - 1) < 0.06)
        }
    }

    @Test func theCellsReachOutAndInWithTheLumps() {
        let shape = LumpyClearing(id: UUID(uuidString: "6C000000-0000-0000-0000-000000000003") ?? UUID())
        let cells = MercatorHexGrid.lumpyDisc(around: Self.here, radius: 500, shape: shape)
        let reaches = cells.map { MercatorHexGrid.centreGeo(of: $0).distance(to: Self.here) }
        let far = reaches.max() ?? 0
        #expect(far <= 500 * LumpyClearing.maxReach + 25)
        #expect(far > 500 * 1.05)
    }

    // MARK: - The Customize sheet's picks (owner-approved 2026-12-01)

    @Test func picksAreKeptAndDropWhenAutomaticAgain() throws {
        let id = UUID()
        var state = PlaceDeviceState.empty.choosingBuilding(PlaceBuildingChoice(id: id, building: "cafe", wall: "sky"))
        #expect(state.buildingChoices?.first?.building == "cafe")
        state = state.choosingBuilding(PlaceBuildingChoice(id: id, building: "bakery"))
        #expect(state.buildingChoices?.count == 1 && state.buildingChoices?.first?.wall == nil)
        let read = try JSONDecoder().decode(PlaceDeviceState.self, from: JSONEncoder().encode(state))
        #expect(read == state)
        #expect(state.choosingBuilding(PlaceBuildingChoice(id: id)).buildingChoices == nil)
        #expect(state.forgetting([id]).buildingChoices?.isEmpty ?? true)
    }

    @Test func aPickWinsWithinItsFamilyOnly() {
        let cafe = WorldMapMarker(id: UUID(), kind: .eatingPlace(placeID: "I-x"), name: "Lune", point: Self.here, building: .cafe)
        #expect(WorldBuildingPicks.applyingBuilding(PlaceBuildingChoice(id: cafe.id, building: "bakery"), to: cafe).building == .bakery)
        #expect(WorldBuildingPicks.applyingBuilding(PlaceBuildingChoice(id: cafe.id, building: "yoga"), to: cafe).building == .cafe)
        #expect(WorldBuildingPicks.applyingBuilding(PlaceBuildingChoice(id: cafe.id, building: "home-setup"), to: cafe).look == nil)
        let space = WorldMapMarker(id: UUID(), kind: .space, name: "Garage", point: Self.here, building: .gym)
        let house = WorldBuildingPicks.applyingBuilding(PlaceBuildingChoice(id: space.id, building: "home-setup"), to: space)
        #expect(house.look == .space(templateID: "home-setup") && house.building == nil)
        #expect(WorldBuildingPicks.applyingBuilding(PlaceBuildingChoice(id: space.id, building: "spaceship"), to: space) == space)
    }

    @Test func theSheetOffersTheOwnFamily() {
        #expect(WorldBuildingPicks.offered(for: .eatingPlace(placeID: "I-x")).count == 7)
        let training = WorldBuildingPicks.offered(for: .keptGym)
        #expect(training.count == 7)
        #expect(training.contains(.space(templateID: "hotel-gym")))
    }

    @Test func pickedColoursPaintOverTheNeighbourColours() {
        let a = WorldMapMarker(id: UUID(), kind: .eatingPlace(placeID: "I-a"), name: "A", point: Self.here, building: .cafe)
        let b = WorldMapMarker(id: UUID(), kind: .eatingPlace(placeID: "I-b"), name: "B", point: Self.here.offset(east: 50, north: 0),
                               building: .cafe)
        let choice = PlaceBuildingChoice(id: a.id, wall: "rose", awning: "plum")
        let dressed = WorldBuildingPicks.dressed([a, b], choices: [a.id: choice])
        let first = dressed.first { $0.id == a.id }
        guard case .building(.cafe, let wall, let awning)? = first?.look else { Issue.record("no look"); return }
        #expect(wall == .rose && awning == .plum)
        #expect(first?.automaticLook != first?.look)
        #expect(dressed.first { $0.id == b.id }?.automaticLook == dressed.first { $0.id == b.id }?.look)
    }

    @Test func aCardFromABuildingEndsWithCustomize() {
        var context = WorldQuickStartContext()
        context.canWalk = true
        context.customizes = .init(markerID: UUID(), name: "Hoshi", isEatingPlace: true)
        #expect(WorldQuickStart.card(for: context)?.options.last == .customizePlace)
        context.isDecoy = true
        #expect(WorldQuickStart.card(for: context)?.options.contains(.customizePlace) == false)
        var bare = WorldQuickStartContext()
        bare.customizes = .init(markerID: UUID(), name: "Ironworks", isEatingPlace: false)
        #expect(WorldQuickStart.card(for: bare)?.options == [.customizePlace])
    }

    // MARK: - Name tags with room (owner 2026-12-01)

    @Test func overlappingTagsWaitForRoom() {
        let a = UUID(), b = UUID(), c = UUID()
        let crowded = WorldNameTagLayout.shown([(a, CGPoint(x: 100, y: 100), "Hoshi Noodle Bar"),
                                                (b, CGPoint(x: 130, y: 110), "Morning Owl"),
                                                (c, CGPoint(x: 400, y: 400), "Lupin")])
        #expect(crowded.contains(c))
        #expect(!(crowded.contains(a) && crowded.contains(b)))
        // Zoomed in, the same places are far apart: every tag shows.
        let roomy = WorldNameTagLayout.shown([(a, CGPoint(x: 100, y: 100), "Hoshi Noodle Bar"),
                                              (b, CGPoint(x: 300, y: 300), "Morning Owl"),
                                              (c, CGPoint(x: 500, y: 500), "Lupin")])
        #expect(roomy == [a, b, c])
    }

    @Test func theNearestPlaceKeepsItsTag() {
        let near = UUID(), far = UUID()
        let shown = WorldNameTagLayout.shown([(near, CGPoint(x: 100, y: 100), "Near"), (far, CGPoint(x: 105, y: 100), "Far")])
        #expect(shown == [near])
    }

    // MARK: - The map widget (owner 2026-12-01: "give the widget the buildings too")

    /// The one-colour picture draws a building as its ink alone over its clear ring: an ink cell is lit, a wall
    /// cell inside it is clear.
    @Test func theTintedWidgetDrawsABuildingsInkAlone() throws {
        let size = WorldWidgetMap.pictureSize, scale = WorldWidgetMap.pictureScale
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let base = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 248 / 255, green: 248 / 255, blue: 242 / 255, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
        let viewport = MapViewport.around(Self.here, heightMetres: Double(size.height) * WorldWidgetMap.metresPerPoint, size: size)
        var place = WorldMapMarker(id: UUID(), kind: .eatingPlace(placeID: "I-x"), name: "", point: Self.here, building: .cafe)
        place.look = .standard(.cafe)
        var content = WorldWidgetMapContent()
        content.places = [place]
        let png = try #require(WorldWidgetMonoCanvas.png(base: base, viewport: viewport, content: content, size: size, scale: scale))
        let image = try #require(UIImage(data: png)?.cgImage)
        let bytes = try #require(WidgetMapMonoTests.rgba(image))
        let alphaAt = { (x: Double, y: Double) -> UInt8 in bytes[(Int(y) * image.width + Int(x)) * 4 + 3] }
        // The building's top-left corner in pixels: centred on the picture's middle, 7 pixels a cell.
        let left = Double(image.width) / 2 - 19 * 7 / 2, top = Double(image.height) / 2 - 27 * 7 / 2
        #expect(alphaAt(left + 3.5 * 7, top + 0.5 * 7) > 200, "the board's frame, in ink")
        #expect(alphaAt(left + 1.5 * 7, top + 14.5 * 7) == 0, "the wall, cleared")
        let colour = WorldWidgetMapCanvas.png(base: base, viewport: viewport, content: content, dark: false, size: size, scale: scale)
        #expect(colour != nil)
    }

    // MARK: - Gyms and your spaces (owner-approved 2026-12-01: L1 both sheets, L2 ask, L3 new space, L4 fold)

    @Test func aRememberedGymAtASpaceFoldsIntoIt() {
        let space = WorldMapMarker(id: UUID(), kind: .space, name: "Full gym", point: Self.here)
        let gym = WorldMapMarker(id: UUID(), kind: .keptGym, name: "Ironworks", point: Self.here.offset(east: 60, north: 0))
        let far = WorldMapMarker(id: UUID(), kind: .keptGym, name: "Other", point: Self.here.offset(east: 400, north: 0))
        let cafe = WorldMapMarker(id: UUID(), kind: .eatingPlace(placeID: "I-x"), name: "Lune", point: Self.here)
        #expect(gym.foldsIntoSpace(among: [space]))
        #expect(!far.foldsIntoSpace(among: [space]))
        #expect(!cafe.foldsIntoSpace(among: [space]))
        #expect(!gym.foldsIntoSpace(among: []))
    }

    @Test func linkingStandsTheSpaceHereAndAsksOnlyWhenItMovesFar() {
        let store = makeTestStore()
        let space = WorkoutLocation(name: "Riverside Gym", ownedEquipment: [])
        store.setWorkoutLocations([space], activeID: space.id)
        #expect(store.worldSpacePinDistance(space.id, from: Self.here) == nil, "no spot yet: nothing to ask")
        #expect(store.worldSpacesToLink(near: Self.here).first?.metresAway == nil)
        #expect(store.worldLinkSpace(space.id, at: Self.here))
        #expect(store.worldSpacePin(for: space.id) == Self.here)
        #expect(store.worldSpacePinDistance(space.id, from: Self.here.offset(east: 40, north: 0)) == nil, "already here")
        let away = store.worldSpacePinDistance(space.id, from: Self.here.offset(east: 3_000, north: 0)) ?? 0
        #expect(away > 2_900 && away < 3_100)
        #expect(!store.worldLinkSpace(UUID(), at: Self.here), "only a space of the person's own")
        store.duressSessionActive = true
        #expect(!store.worldLinkSpace(space.id, at: Self.here.offset(east: 500, north: 0)))
        store.duressSessionActive = false
    }

    @Test func theSpaceListSaysWhereEachStands() {
        #expect(WorldGymLinkCopy.whereItIs(nil) == String(localized: WorldGymLinkCopy.noSpot))
        #expect(WorldGymLinkCopy.whereItIs(40) == String(localized: WorldGymLinkCopy.standsHere))
        #expect(WorldGymLinkCopy.whereItIs(3_200).contains("away"))
        #expect(WorldTagKind.allCases.last == .gym)
    }
}
