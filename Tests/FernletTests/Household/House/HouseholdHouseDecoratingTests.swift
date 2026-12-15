import Foundation
import Testing
@testable import Fernlet
@testable import FernletHousehold

/// One visit to Decorate (step 4a): a thing from the list goes on the free spot tapped next, a thing in the room moves there, Take it
/// out takes it out, the full room takes no more, Undo goes back one change of this visit and no further than it keeps, and what
/// is written is only what differs from the room as it opened.
@MainActor
@Suite struct HouseholdHouseDecoratingTests {
    typealias Fix = HouseholdHouseFixtures

    private func spot(_ col: Int, _ row: Int) throws -> HouseholdHouseSpot { try #require(HouseholdHouseSpot(col: col, row: row)) }

    @Test func aThingFromTheListGoesOnTheFreeSpotTappedNext() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        visit.tapList(.bench)
        #expect(visit.pickedThing == .bench && visit.freeSpots.allSatisfy { !$0.isWall } && !visit.freeSpots.isEmpty)
        #expect(!visit.tapSpot(try spot(2, 0)) { Fix.item(90) }, "a bench doesn't hang on the wall")
        #expect(!visit.tapSpot(try spot(1, 1)) { Fix.item(90) }, "the sofa's spot is taken")
        #expect(visit.tapSpot(try spot(0, 3)) { Fix.item(90) })
        #expect(visit.room.piece(Fix.item(90))?.spot == (try spot(0, 3)) && visit.picked == nil && visit.outlined == Fix.item(90))
        #expect(visit.freeSpots.isEmpty, "the grid shows only while something is picked")
    }

    @Test func aThingInTheRoomMovesOrIsTakenOut() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        visit.tapPiece(Fix.sofa)
        #expect(visit.pickedPiece?.thing == .sofa)
        #expect(visit.tapSpot(try spot(5, 3)) { Fix.item(91) })
        #expect(visit.room.piece(Fix.sofa)?.spot == (try spot(5, 3)) && visit.room.pieces.count == 7)
        visit.tapPiece(Fix.sofa)
        visit.takeOut()
        #expect(visit.room.piece(Fix.sofa) == nil && visit.picked == nil)
    }

    @Test func theFullRoomTakesNothingNewButThingsStillMove() throws {
        var visit = HouseholdHouseDecorating(room: Fix.fullRoom)
        #expect(visit.room.isFull && visit.room.pieces.count == 24)
        visit.tapList(.cactus)
        #expect(visit.picked == nil, "nothing is picked from the list while the room is full")
        let first = try #require(visit.room.pieces.first { !$0.spot.isWall })
        visit.tapPiece(first.id)
        #expect(visit.tapSpot(try spot(7, 3)) { Fix.item(92) })
    }

    @Test func undoGoesBackOneChangeOfThisVisitAtATime() throws {
        let opened = Fix.room()
        var visit = HouseholdHouseDecorating(room: opened)
        #expect(!visit.canUndo)
        visit.tapPiece(Fix.sofa)
        visit.tapSpot(try spot(0, 2)) { Fix.item(93) }
        let moved = visit.room
        visit.tapPiece(Fix.sofa)
        visit.takeOut()
        visit.undo()
        #expect(visit.room == moved)
        visit.undo()
        #expect(visit.room == opened && !visit.canUndo && !visit.hasChanges)
    }

    @Test func undoKeepsABoundedNumberOfChanges() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        let a = try spot(0, 3), b = try spot(1, 3)
        // R2: bounded, ten past the depth.
        for index in 0 ..< HouseholdHouseDecorating.undoDepth + 10 {
            visit.tapPiece(Fix.sofa)
            visit.tapSpot(index % 2 == 0 ? a : b) { Fix.item(94) }
        }
        var undone = 0
        // R2: bounded, one past what it can keep.
        while visit.canUndo, undone <= HouseholdHouseDecorating.undoDepth {
            visit.undo()
            undone += 1
        }
        #expect(undone == HouseholdHouseDecorating.undoDepth)
    }

    @Test func voiceOverMovesStepToTheNextFreeSpotThatTakesTheThing() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        // The sofa at the back on the left: to the right, the next free spot of the back row.
        #expect(visit.move(Fix.sofa, .right))
        #expect(visit.room.piece(Fix.sofa)?.spot == (try spot(2, 1)))
        #expect(visit.move(Fix.sofa, .front) && visit.room.piece(Fix.sofa)?.spot == (try spot(2, 2)))
        #expect(visit.move(Fix.sofa, .back) && visit.room.piece(Fix.sofa)?.spot == (try spot(2, 1)))
        #expect(!visit.move(Fix.sofa, .back), "the wall's spots don't take a sofa")
        let picture = try #require(visit.room.pieces.first { $0.thing == .picture })
        #expect(!visit.move(picture.id, .front), "a picture stays on the wall")
        #expect(visit.move(picture.id, .left) && visit.room.piece(picture.id)?.spot == (try spot(3, 0)))
    }

    @Test func onlyWhatDiffersFromTheRoomAsItOpenedIsWritten() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        visit.tapPiece(Fix.sofa)
        visit.tapSpot(try spot(6, 3)) { Fix.item(95) }
        visit.tapList(.daisy)
        visit.tapSpot(try spot(0, 3)) { Fix.item(96) }
        let changes = HouseholdHouseRoom.changes(from: visit.opened, to: visit.room)
        #expect(Set(changes.put.map(\.id)) == [Fix.sofa, Fix.item(96)] && changes.removed.isEmpty)
        // Moved and moved back: nothing to write.
        var back = HouseholdHouseDecorating(room: Fix.room())
        back.tapPiece(Fix.sofa)
        back.tapSpot(try spot(6, 3)) { Fix.item(97) }
        back.tapPiece(Fix.sofa)
        back.tapSpot(try spot(1, 1)) { Fix.item(97) }
        #expect(!back.hasChanges)
    }

    @Test func theChipsShowTheirThingsAndAllShowsEveryThing() {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        #expect(visit.listed == HouseholdHouseSprites.listOrder && Set(visit.listed) == Set(HouseholdHouseThing.allCases))
        visit.chip = .seats
        #expect(visit.listed == [.sofa, .bench])
        visit.chip = .walls
        #expect(visit.listed == [.picture, .shelf])
        visit.chip = .plants
        #expect(visit.listed == [.basil, .monstera, .cactus, .daisy, .sprig])
    }
}
