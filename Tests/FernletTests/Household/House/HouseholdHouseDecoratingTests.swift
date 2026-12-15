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

    /// A spot of the grid, which lists the wall's first and each row left to right.
    private func spot(_ col: Int, _ row: Int) -> HouseholdHouseSpot { HouseholdHouseSpot.all[row * HouseholdHouseSpot.columns + col] }

    @Test func aThingFromTheListGoesOnTheFreeSpotTappedNext() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        visit.tapList(.bench)
        #expect(visit.pickedThing == .bench && visit.freeSpots.allSatisfy { !$0.isWall } && !visit.freeSpots.isEmpty)
        let did1 = visit.tapSpot(spot(2, 0)) { Fix.item(90) }
        #expect(!did1, "a bench doesn't hang on the wall")
        let did2 = visit.tapSpot(spot(1, 1)) { Fix.item(90) }
        #expect(!did2, "the sofa's spot is taken")
        let did3 = visit.tapSpot(spot(0, 3)) { Fix.item(90) }
        #expect(did3)
        #expect(visit.room.piece(Fix.item(90))?.spot == (spot(0, 3)) && visit.picked == nil && visit.outlined == Fix.item(90))
        #expect(visit.freeSpots.isEmpty, "the grid shows only while something is picked")
    }

    @Test func aThingInTheRoomMovesOrIsTakenOut() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        visit.tapPiece(Fix.sofa)
        #expect(visit.pickedPiece?.thing == .sofa)
        let did4 = visit.tapSpot(spot(5, 3)) { Fix.item(91) }
        #expect(did4)
        #expect(visit.room.piece(Fix.sofa)?.spot == (spot(5, 3)) && visit.room.pieces.count == 7)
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
        let did5 = visit.tapSpot(spot(7, 3)) { Fix.item(92) }
        #expect(did5)
    }

    @Test func undoGoesBackOneChangeOfThisVisitAtATime() throws {
        let opened = Fix.room()
        var visit = HouseholdHouseDecorating(room: opened)
        #expect(!visit.canUndo)
        visit.tapPiece(Fix.sofa)
        visit.tapSpot(spot(0, 2)) { Fix.item(93) }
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
        let a = spot(0, 3), b = spot(1, 3)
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
        let did6 = visit.move(Fix.sofa, .right)
        #expect(did6)
        #expect(visit.room.piece(Fix.sofa)?.spot == (spot(2, 1)))
        let did7 = visit.move(Fix.sofa, .front)
        #expect(did7 && visit.room.piece(Fix.sofa)?.spot == (spot(2, 2)))
        let did8 = visit.move(Fix.sofa, .back)
        #expect(did8 && visit.room.piece(Fix.sofa)?.spot == (spot(2, 1)))
        let did9 = visit.move(Fix.sofa, .back)
        #expect(!did9, "the wall's spots don't take a sofa")
        let picture = try #require(visit.room.pieces.first { $0.thing == .picture })
        let did10 = visit.move(picture.id, .front)
        #expect(!did10, "a picture stays on the wall")
        let did11 = visit.move(picture.id, .left)
        #expect(did11 && visit.room.piece(picture.id)?.spot == (spot(2, 0)), "past the shelf, to the next free spot")
    }

    @Test func onlyWhatDiffersFromTheRoomAsItOpenedIsWritten() throws {
        var visit = HouseholdHouseDecorating(room: Fix.room())
        visit.tapPiece(Fix.sofa)
        visit.tapSpot(spot(6, 3)) { Fix.item(95) }
        visit.tapList(.daisy)
        visit.tapSpot(spot(0, 3)) { Fix.item(96) }
        let changes = HouseholdHouseRoom.changes(from: visit.opened, to: visit.room)
        #expect(Set(changes.put.map(\.id)) == [Fix.sofa, Fix.item(96)] && changes.removed.isEmpty)
        // Moved and moved back: nothing to write.
        var back = HouseholdHouseDecorating(room: Fix.room())
        back.tapPiece(Fix.sofa)
        back.tapSpot(spot(6, 3)) { Fix.item(97) }
        back.tapPiece(Fix.sofa)
        back.tapSpot(spot(1, 1)) { Fix.item(97) }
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
