import Foundation
import Testing
@testable import FernletHousehold

/// How the room is laid out from its rows, and what a visit to Decorate writes (household step 4a): the same on every device,
/// at most 24 things, one on a spot, each on a spot of its kind; and only what differs.
@Suite struct HouseholdHouseRoomTests {
    private typealias Rig = HouseholdHouseSample

    @Test func atMostTwentyFourThingsAreDrawnTheFirstOnes() {
        let wanted = Rig.floor.map { HouseholdHousePiece(id: .random(), thing: .bench, spot: $0) }
        #expect(wanted.count == 24)
        let more = wanted + [Rig.piece(.picture, 0, 0), Rig.piece(.lamp, 0, 1)]
        let room = HouseholdHouseRoom(arranging: more)
        #expect(room.pieces.count == HouseholdBounds.maxHouseThings && room.pieces == wanted && room.isFull)
        #expect(HouseholdBounds.maxHouseThings == 24 && HouseholdHouseRoom.maxPieces == 24)
        #expect(room.adding(.picture, at: Rig.spot(3, 0), id: .random()) == nil, "a 25th isn't put in")
    }

    @Test func aPictureOrAShelfNeverHangsOverAWindow() {
        let over = [0, 1, 2, 5, 6, 7].map { Rig.spot($0, 0) }, between = (3 ... 4).map { Rig.spot($0, 0) }
        #expect(over.allSatisfy { !$0.takes(.picture) && !$0.takes(.shelf) && !$0.takes(.sofa) })
        #expect(between.allSatisfy { $0.takes(.picture) && $0.takes(.shelf) && !$0.takes(.lamp) })
        let room = HouseholdHouseRoom(arranging: [Rig.piece(.picture, 7, 0)])
        #expect(room.pieces.first?.spot == Rig.spot(4, 0), "a picture a row put over a window hangs beside it")
        #expect(HouseholdHouseRoom().adding(.shelf, at: Rig.spot(0, 0), id: .random()) == nil)
    }

    @Test func aThingOnATakenSpotStandsOnTheNearestFreeOne() {
        let first = Rig.piece(.sofa, 3, 2), second = Rig.piece(.bench, 3, 2), third = Rig.piece(.lamp, 3, 2)
        let room = HouseholdHouseRoom(arranging: [first, second, third])
        #expect(room.piece(first.id)?.spot == Rig.spot(3, 2))
        #expect(room.piece(second.id)?.spot == Rig.spot(3, 1), "one step away, the back and the left first among equals")
        #expect(room.piece(third.id)?.spot == Rig.spot(2, 2))
        // The same item twice is one thing.
        #expect(HouseholdHouseRoom(arranging: [first, first]).pieces == [first])
    }

    @Test func aThingOnASpotOfTheWrongKindStandsOnTheNearestOfItsKind() {
        let picture = Rig.piece(.picture, 5, 3), plant = Rig.piece(.basil, 2, 0)
        let room = HouseholdHouseRoom(arranging: [picture, plant])
        #expect(room.piece(picture.id)?.spot == Rig.spot(4, 0), "a wall thing on the floor hangs on the wall nearest")
        #expect(room.piece(plant.id)?.spot == Rig.spot(2, 1), "a floor thing on the wall stands at the back")
        // A wall full of pictures leaves no spot for another.
        let wall = (3 ... 4).map { Rig.piece(.picture, $0, 0) }
        #expect(HouseholdHouseRoom(arranging: wall + [Rig.piece(.shelf, 3, 0)]).pieces == wall)
    }

    @Test func changesNameWhatDiffersAndNothingElse() throws {
        let sofa = Rig.piece(.sofa, 1, 3), lamp = Rig.piece(.lamp, 0, 1), rug = Rig.piece(.rug, 4, 2)
        let from = HouseholdHouseRoom(arranging: [sofa, lamp, rug])
        var to = try #require(from.moving(sofa.id, to: Rig.spot(2, 3)))
        to = to.removing(lamp.id)
        let picture = HouseholdItemID.random()
        to = try #require(to.adding(.picture, at: Rig.spot(3, 0), id: picture))
        let changes = HouseholdHouseRoom.changes(from: from, to: to)
        #expect(changes.put.map(\.id) == [sofa.id, picture] && changes.put.first?.spot == Rig.spot(2, 3))
        #expect(changes.removed == [lamp.id])
        #expect(HouseholdHouseRoom.changes(from: to, to: to).put.isEmpty && HouseholdHouseRoom.changes(from: to, to: to).removed.isEmpty)
        // Moved there and back: nothing.
        let away = try #require(from.moving(rug.id, to: Rig.spot(5, 2)))
        let back = try #require(away.moving(rug.id, to: Rig.spot(4, 2)))
        #expect(HouseholdHouseRoom.changes(from: from, to: back).put.isEmpty)
    }

    @Test func aSpotTakesOneThingOfItsKind() {
        let room = HouseholdHouseRoom(arranging: [Rig.piece(.sofa, 1, 1)])
        #expect(room.adding(.bench, at: Rig.spot(1, 1), id: .random()) == nil)
        #expect(room.adding(.bench, at: Rig.spot(1, 0), id: .random()) == nil)
        #expect(room.adding(.shelf, at: Rig.spot(1, 2), id: .random()) == nil)
        #expect(room.adding(.shelf, at: Rig.spot(1, 0), id: .random()) == nil, "over a window")
        #expect(room.adding(.shelf, at: Rig.spot(3, 0), id: .random()) != nil)
        #expect(HouseholdHouseSpot(col: 8, row: 0) == nil && HouseholdHouseSpot(col: 0, row: 4) == nil && HouseholdHouseSpot.all.count == 32)
    }
}
