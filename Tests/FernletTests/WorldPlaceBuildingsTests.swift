import FernletDomainModel
import Foundation
import Testing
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
}
