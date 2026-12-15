import Foundation
import Testing
@testable import FernletHousehold

/// The house between people (household step 4a): one row for each thing, the last move of a thing stands, a visit to Decorate
/// writes only what its person moved, and every device lays the room out alike.
@MainActor
@Suite struct HouseholdHouseRowsTests {
    private typealias Rig = HouseholdHouseRig
    private typealias Sample = HouseholdHouseSample

    @Test func everyDeviceDrawsTheSameRoom() async throws {
        let rig = try await Rig(["rae", "mike"])
        #expect(rig.desk("rae").shelf.isOn && rig.desk("rae").shelf.isReady && rig.desk("rae").shelf.mayWrite && rig.room("rae").pieces.isEmpty)
        await rig.save("rae") { room in
            room = room.adding(.sofa, at: Sample.spot(1, 1), id: Sample.item(0x10)) ?? room
            room = Sample.adding(.picture, 3, 0, to: room)
        }
        // Mike, who hasn't heard, puts a bench on the sofa's spot a minute later: it stands beside it, on both phones.
        await rig.advance(60)
        await rig.save("mike") { $0 = $0.adding(.bench, at: Sample.spot(1, 1), id: Sample.item(0x20)) ?? $0 }
        #expect(rig.desk("mike").shelf.waiting == 1)
        await rig.refresh()
        let room = rig.room("rae")
        #expect(room == rig.room("mike") && room.pieces.count == 3)
        #expect(room.piece(at: Sample.spot(1, 1))?.thing == .sofa && room.piece(at: Sample.spot(0, 1))?.thing == .bench)
        let rows = await rig.rows("rae")
        #expect(rows.count == 3 && rig.desk("mike").shelf.waiting == 0)
    }

    @Test func somebodyElsesLaterMoveOfAnUntouchedThingSurvivesASave() async throws {
        let rig = try await Rig(["rae", "mike"])
        await rig.save("rae") { room in
            room = Sample.adding(.sofa, 1, 3, to: room)
            room = Sample.adding(.lamp, 0, 1, to: room)
        }
        await rig.refresh()
        let lamp = try #require(rig.room("mike").piece(at: Sample.spot(0, 1))), sofa = try #require(rig.room("rae").piece(at: Sample.spot(1, 3)))
        await rig.save("mike") { $0 = $0.moving(lamp.id, to: Sample.spot(7, 1)) ?? $0 }
        await rig.advance(60)
        // Rae, who hasn't heard, moves the sofa only: her save says nothing of the lamp.
        await rig.save("rae") { $0 = $0.moving(sofa.id, to: Sample.spot(5, 3)) ?? $0 }
        await rig.refresh()
        for label in ["rae", "mike"] {
            #expect(rig.room(label).piece(lamp.id)?.spot == Sample.spot(7, 1) && rig.room(label).piece(sofa.id)?.spot == Sample.spot(5, 3), "\(label)")
        }
    }

    @Test func theLastMoveOfAThingWins() async throws {
        let rig = try await Rig(["rae", "mike"])
        await rig.save("rae") { $0 = Sample.adding(.rug, 3, 2, to: $0) }
        await rig.refresh()
        let rug = try #require(rig.room("rae").pieces.first)
        await rig.save("mike") { $0 = $0.moving(rug.id, to: Sample.spot(6, 3)) ?? $0 }
        await rig.advance(60)
        await rig.save("rae") { $0 = $0.moving(rug.id, to: Sample.spot(0, 3)) ?? $0 }
        await rig.refresh()
        #expect(rig.room("rae").piece(rug.id)?.spot == Sample.spot(0, 3) && rig.room("mike") == rig.room("rae"))
        // And taken out later, it is gone for both, as one removed row.
        await rig.advance(60)
        await rig.save("mike") { $0 = $0.removing(rug.id) }
        await rig.refresh()
        #expect(rig.room("rae").pieces.isEmpty && rig.room("mike").pieces.isEmpty)
        #expect(await rig.rows("rae").values.map(\.header.state) == [.removed])
    }

    /// A save that changes nothing, and one that says what the rows say already, write nothing.
    @Test func nothingIsWrittenWhereTheRowSaysItAlready() async throws {
        let rig = try await Rig(["rae", "mike"])
        await rig.save("rae") { $0 = Sample.adding(.daisy, 4, 1, to: Sample.adding(.shelf, 4, 0, to: $0)) }
        await rig.refresh()
        let before = await rig.rows("mike")
        var sent = 0
        rig.desk("mike").onCarriedOut = { sent += 1 }
        rig.desk("mike").apply(from: HouseholdHouseRoom(), to: rig.room("mike"))
        rig.desk("mike").apply(from: rig.room("mike"), to: rig.room("mike"))
        await rig.desk("mike").settled()
        let after = await rig.rows("mike")
        #expect(sent == 0 && after == before)
    }

    @Test func aKeyOfALaterFernletSurvivesAMoveMadeHere() async throws {
        let rig = try await Rig(["rae", "mike"])
        let item = HouseholdItemID.random()
        try await rig.house.putJoint("mike", .houseItem, item, #"{"col":1,"colour":"red","row":1,"thing":"sofa","v":1}"#)
        await rig.refresh()
        #expect(rig.room("rae").piece(item)?.spot == Sample.spot(1, 1))
        await rig.save("rae") { $0 = $0.moving(item, to: Sample.spot(2, 2)) ?? $0 }
        let row = try #require(await rig.rows("rae").values.first)
        #expect(String(decoding: row.body, as: UTF8.self) == #"{"col":2,"colour":"red","row":2,"thing":"sofa","v":1}"#)
    }

    /// A later version, a thing this build doesn't know: kept and said, not drawn, never written over.
    @Test func aNewerFernletsThingIsKeptAndNotDrawn() async throws {
        let rig = try await Rig(["rae", "mike"])
        let later = HouseholdItemID.random(), unknown = HouseholdItemID.random()
        try await rig.house.putJoint("mike", .houseItem, later, #"{"col":1,"row":1,"thing":"sofa","v":2}"#)
        try await rig.house.putJoint("mike", .houseItem, unknown, #"{"col":2,"row":1,"thing":"armchair","v":1}"#)
        await rig.refresh()
        #expect(rig.desk("rae").shelf.hasNewerRows && rig.room("rae").pieces.isEmpty)
        let before = await rig.rows("rae")
        await rig.advance(60)
        let mine = HouseholdHouseRoom(arranging: [Sample.piece(.sofa, 5, 2, id: later), Sample.piece(.bench, 6, 2, id: unknown)])
        rig.desk("rae").apply(from: HouseholdHouseRoom(), to: mine)
        await rig.desk("rae").settled()
        #expect(await rig.rows("rae") == before)
        // A row of no Fernlet's is nothing, and says nothing of a newer one.
        let other = try await Rig(["ana", "leo"])
        try await other.house.putJoint("leo", .houseItem, .random(), #"{"col":9,"row":1,"thing":"sofa","v":1}"#)
        await other.refresh()
        #expect(!other.desk("ana").shelf.hasNewerRows && other.room("ana").pieces.isEmpty)
    }

    /// Two phones each put in the 24th thing while neither had heard: both rows stay, the first 24 are drawn. A phone that holds
    /// 24 doesn't put in another, and still moves and takes out.
    @Test func aTwentyFifthThingIsNotPutIn() async throws {
        let rig = try await Rig(["rae", "mike"])
        await rig.save("rae") { $0 = Sample.benches(23) }
        await rig.refresh()
        await rig.save("rae") { $0 = $0.adding(.lamp, at: Sample.spot(7, 3), id: Sample.item(0x00)) ?? $0 }
        await rig.advance(60)
        await rig.save("mike") { $0 = $0.adding(.sofa, at: Sample.spot(7, 3), id: Sample.last) ?? $0 }
        await rig.refresh()
        #expect(await rig.rows("rae").count == 25)
        #expect(rig.room("rae").pieces.count == 24 && rig.room("rae").piece(at: Sample.spot(7, 3))?.thing == .lamp && rig.room("mike") == rig.room("rae"))
        // The one not drawn is taken out. Full: a picture from a room seen before is refused; taking one out and putting one in goes.
        let held = await rig.rows("rae"), shown = rig.room("rae")
        let hidden = try #require(held.values.first { shown.piece($0.header.item) == nil })
        try await rig.house.removeJoint("mike", .houseItem, hidden.header.item)
        await rig.refresh()
        let first = try #require(rig.room("rae").pieces.first)
        var sent = 0
        rig.desk("rae").onCarriedOut = { sent += 1 }
        let twentyFifth = Sample.adding(.picture, 4, 0, to: HouseholdHouseRoom())
        #expect(twentyFifth.pieces.count == 1, "the put asked for is a real one")
        rig.desk("rae").apply(from: HouseholdHouseRoom(), to: twentyFifth)
        await rig.desk("rae").settled()
        #expect(sent == 0 && rig.room("rae").piece(at: Sample.spot(4, 0)) == nil)
        await rig.save("rae") { $0 = Sample.adding(.picture, 3, 0, to: $0.removing(first.id)) }
        #expect(rig.room("rae").piece(at: Sample.spot(3, 0))?.thing == .picture && rig.room("rae").piece(first.id) == nil && sent == 1)
    }

    /// With more rows than fit (two phones each put in a 24th offline), a thing moved later, its row now the newest, is still drawn:
    /// the rows are laid out by item, never by when they were last written.
    @Test func aThingMovedInAFullRoomIsStillDrawn() async throws {
        let rig = try await Rig(["rae", "mike"])
        let spots = HouseholdHouseSpot.all.filter { !$0.isWall || HouseholdHouseSpot.wallColumns.contains($0.col) }
        func body(_ spot: HouseholdHouseSpot) -> Data {
            Data(#"{"col":\#(spot.col),"row":\#(spot.row),"thing":"\#(spot.isWall ? "picture" : "rug")","v":1}"#.utf8)
        }
        let at = rig.now, bodies = spots.map(body)
        try await rig.house.phone("rae").session.edit { replica in
            for index in 0 ..< 24 {
                try replica.putJoint(.houseItem, item: Sample.item(0x01, index), body: bodies[index], now: at)
            }
            try replica.putJoint(.houseItem, item: Sample.last, body: bodies[24], now: at)
            try replica.putJoint(.houseItem, item: Sample.item(0x01, 0), body: bodies[25], now: at.addingTimeInterval(60))
        }
        let room = HouseholdHouseShelf(await rig.house.phone("rae").replica, mayEdit: true).room
        #expect(room.pieces.count == 24 && room.piece(Sample.item(0x01, 0))?.spot == spots[25] && room.piece(Sample.last) == nil)
    }

    /// At most 200 house rows are read, in the order of their items: a thing past them is kept, not drawn.
    @Test func atMostTwoHundredRowsAreRead() async throws {
        let rig = try await Rig(["rae", "mike"])
        let at = rig.now, sofa = Sample.item(0xFE), late = Sample.item(0xFF)
        try await rig.house.phone("rae").session.edit { replica in
            for index in 0 ..< HouseholdBounds.maxHouseRowsRead - 1 {
                try replica.putJoint(.houseItem, item: Sample.item(0x01, index), body: Data(#"{"v":1}"#.utf8), now: at)
            }
            try replica.putJoint(.houseItem, item: sofa, body: Data(#"{"col":1,"row":1,"thing":"sofa","v":1}"#.utf8), now: at)
            try replica.putJoint(.houseItem, item: late, body: Data(#"{"col":2,"row":1,"thing":"sofa","v":1}"#.utf8), now: at)
        }
        let replica = await rig.house.phone("rae").replica
        #expect(HouseholdHouseShelf(replica, mayEdit: true).room.pieces.map(\.id) == [sofa], "the 200th row is read, the 201st isn't")
        #expect(HouseholdHouseShelf(replica, mayEdit: true).room.piece(late) == nil)
    }

    /// Switched off on one phone: no room there, and nothing written from it.
    @Test func aPhoneWithThePartOffDrawsAndWritesNothing() async throws {
        let rig = try await Rig(["rae", "mike"])
        await rig.save("mike") { $0 = Sample.adding(.cactus, 2, 2, to: $0) }
        await rig.refresh()
        try await rig.house.phone("rae").session.edit { $0.setPart(.house, on: false) }
        rig.desk("rae").householdChanged()
        await rig.desk("rae").settled()
        let off = rig.desk("rae").shelf
        #expect(off.isIn && !off.isOn && !off.mayWrite && off.room.pieces.isEmpty)
        let before = await rig.rows("rae")
        rig.desk("rae").apply(from: HouseholdHouseRoom(), to: Sample.adding(.lamp, 0, 1, to: HouseholdHouseRoom()))
        await rig.desk("rae").settled()
        #expect(await rig.rows("rae") == before)
    }
}
