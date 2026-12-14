// HouseholdTodayStoreTests.swift
// The board's one block (household step 3a): written beside the drawer's, gone with every wipe, and never
// a reason a household does not open.

import FernletDomainModel
import Foundation
import Synchronization
import Testing
@testable import FernletHousehold

@Suite(.serialized) struct HouseholdTodayStoreTests {
    private static let now = HouseholdTodayHouse.start + 3_600

    /// A block kept in memory, or a store that cannot be read or written just now.
    private final class Block: HouseholdTodayStoring {
        private let state: Mutex<(data: Data?, isLocked: Bool)>
        init(_ data: Data? = nil, isLocked: Bool = false) { state = Mutex((data, isLocked)) }
        func loadToday() throws -> Data? {
            let (data, isLocked) = state.withLock { $0 }
            if isLocked { throw HouseholdLocalStoreError.storeUnavailable }
            return data
        }
        func saveToday(_ block: Data) throws { state.withLock { $0.data = block } }
    }

    private func board(from store: any HouseholdTodayStoring, _ house: HouseholdTodayHouse) throws -> HouseholdTodayBoard {
        try HouseholdTodayBoard.stored(in: store, household: house.household, me: house.mine.member, device: house.mine.device)
    }

    private func full(_ house: HouseholdTodayHouse) throws -> HouseholdTodayBoard {
        var board = house.board()
        let dish = try house.row(by: house.sam, item: HouseholdItemID.random(), body: Data("soup".utf8))
        let rows = [dish, try house.state(.fridge, of: dish, by: house.rae, at: HouseholdTodayHouse.start + 200),
                    try house.row("picnic", by: house.rae, owner: house.sam.member, item: HouseholdItemID.random()),
                    try house.row(by: house.stranger, item: HouseholdItemID.random())]
        _ = board.take(rows.map(\.bytes), from: house.sam.device, roster: house.view, now: Self.now)
        return board
    }

    @Test func aBoardReadsBackAsItWas() async throws {
        let house = try await HouseholdTodayHouse()
        let store = Block()
        #expect(try board(from: store, house).isOn, "on by default, and empty")
        var before = try full(house)
        before.isOn = false
        try store.saveToday(before.persisted)
        let after = try board(from: store, house)
        #expect(after.heldBytes == before.heldBytes && after.count == 3 && after.forTheRoster.count == 1)
        #expect(after.clock == before.clock && !after.isOn)
        #expect(after.persisted == before.persisted)
    }

    @Test func theBlocksHeadIsFrozen() async throws {
        let house = try await HouseholdTodayHouse()
        var board = house.board()
        var head = Data([1, 0])
        head.append(house.household.bytes)
        head.append(house.mine.member.bytes)
        #expect(board.persisted.prefix(34) == head)
        #expect(board.persisted.count == 62, "the head, the clock and two counts")
        board.isOn = false
        #expect(board.persisted.prefix(2) == Data([1, 1]))
    }

    /// Damaged in any way, cut off anywhere, or from a newer Fernlet: an empty board, with the switch as it was.
    @Test func aBlockThatCannotBeReadIsAnEmptyBoard() async throws {
        let house = try await HouseholdTodayHouse()
        var whole = try full(house)
        whole.isOn = false
        let block = whole.persisted
        for count in stride(from: 2, to: block.count, by: 37) {
            let read = try board(from: Block(Data(block.prefix(count))), house)
            #expect(read.heldBytes.isEmpty && read.forTheRoster.isEmpty && !read.isOn, "cut at \(count)")
            #expect(read.clock == HouseholdClock())
        }
        var newer = block
        newer[newer.startIndex] = 2
        #expect(try board(from: Block(newer), house).heldBytes.isEmpty && board(from: Block(newer), house).isOn == false)
        whole.isOn = true
        newer = whole.persisted
        newer[newer.startIndex] = 2
        #expect(try board(from: Block(newer), house).isOn)
        #expect(try board(from: Block(Data()), house).isOn == false, "where not even the switch can be read, it is off")
        #expect(try board(from: Block(block + Data([0])), house).heldBytes.isEmpty)
        var huge = Data(block.prefix(54))
        huge.append(Data([0xff, 0xff, 0xff, 0xff]))
        #expect(try board(from: Block(huge), house).heldBytes.isEmpty)
        let other = try await HouseholdTodayHouse()
        #expect(try board(from: Block(block), other).heldBytes.isEmpty, "another household's")
    }

    @Test func aStoreThatIsLockedSaysSo() async throws {
        let house = try await HouseholdTodayHouse()
        let store = Block(isLocked: true)
        #expect(throws: HouseholdLocalStoreError.storeUnavailable) { try board(from: store, house) }
    }

    @Test func theBlockLiesBesideTheDrawersAndGoesWithEveryWipe() async throws {
        let house = try await HouseholdTodayHouse()
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        let store = try fixture.open()
        #expect(try store.loadToday() == nil && HouseholdLocalStore.todayKey == "today")
        #expect(!HouseholdOwnZone.allCases.contains { "\($0)" == HouseholdLocalStore.todayKey })
        let block = try full(house).persisted
        try store.saveDrawer(Data([1]), zone: .drawer)
        try store.saveToday(block)
        try store.saveDrawer(Data([2]), zone: .blocks)
        try store.saveToday(block)
        let again = try fixture.open()
        #expect(try again.loadToday() == block && again.loadDrawer(.drawer) == Data([1]) && again.loadDrawer(.blocks) == Data([2]))
        #expect(try board(from: again, house).count == 3)
        try again.wipe()
        #expect(try again.loadToday() == nil && again.loadDrawer(.drawer) == nil)
        #expect(try !fixture.storeFileBytes().contains(Data("soup".utf8)), "and nothing of it lingers in the file")
        try again.saveToday(block)
        _ = HouseholdLocalStore.wipeOrdinaryPlaces(directory: fixture.directory, keychainService: fixture.service)
        #expect(!FileManager.default.fileExists(atPath: fixture.directory.path))
        #expect(try fixture.open().loadToday() == nil)
    }

    /// What passes only in person opens or not; the household opens all the same.
    @Test func aDamagedBlockDoesNotStopTheHouseholdFromOpening() async throws {
        let house = try await HouseholdTodayHouse()
        let fixture = HouseholdStoreFixture()
        defer { fixture.cleanUp() }
        var replica = house.me.replica
        let store = try fixture.open()
        try store.apply(replica.drainChanges())
        try store.saveToday(Data([9, 9, 9]))
        let again = try fixture.open()
        #expect(try again.load() != nil)
        #expect(try board(from: again, house).heldBytes.isEmpty)
    }
}
