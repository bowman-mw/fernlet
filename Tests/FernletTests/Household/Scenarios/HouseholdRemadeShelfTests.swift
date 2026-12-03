import Foundation
import Testing
@testable import FernletHousehold

/// A shelf that is made again is reached another way than before (seen on a real phone, 2026-12-03:
/// a zone shared again gets a new link). The statement saying so sits on the new shelf, which nobody
/// can read yet, so it has to pass in person and then be repeated from shelf to shelf.
@Suite struct HouseholdRemadeShelfTests {
    private static let labels = ["a", "b", "c", "d"]

    /// Four people; a writes a recipe and a grocery line; a's shelf is deleted and a shares again.
    private func houseWhereAsShelfWasRemade() async throws -> (SimHouse, recipe: HouseholdItemID, line: HouseholdItemID) {
        let house = SimHouse()
        try await house.foundHousehold(Self.labels)
        let recipe = HouseholdItemID.random()
        let line = HouseholdItemID.random()
        try await house.put("a", .recipe, recipe, "soup")
        try await house.putJoint("a", .grocery, line, "leeks")
        await house.refresh(Self.labels, rounds: 3)
        let a = await house.phone("a")
        await house.cloud.deleteShelf(a.member.bytes)
        await house.refresh(["a"])
        #expect(await a.replica.status == .ownShelfGone)
        try await a.session.edit { $0.shareAgain() }
        await house.refresh(["a"], rounds: 2)
        return (house, recipe, line)
    }

    @Test func sharingAgainEndsInANewLinkStatementWithTheNewWayIn() async throws {
        let (house, _, _) = try await houseWhereAsShelfWasRemade()
        let a = await house.phone("a")
        let replica = await a.replica
        #expect(replica.status == .active)
        let access = try #require(replica.roster.view.access(for: a.member))
        #expect(String(decoding: access, as: UTF8.self).hasPrefix("remade-"))
        #expect(replica.accessToAnnounce == nil)
        // One statement, not one a refresh.
        await house.refresh(["a"], rounds: 3)
        let links = await a.replica.roster.statements.values.filter {
            if case .link = $0.content { return $0.signerMember == a.member }
            return false
        }
        #expect(links.count == 1)
    }

    @Test func everythingOfThePersonsOwnGoesUpAgainNotOnlyWhatWasUnsent() async throws {
        let (house, recipe, line) = try await houseWhereAsShelfWasRemade()
        let a = await house.phone("a")
        let replica = await a.replica
        let onShelf = await house.cloud.recordNames(on: a.member.bytes)
        #expect(onShelf.contains(await house.name(.recipe, recipe, by: a.member, asSeenBy: "a")))
        #expect(onShelf.contains(await house.name(.grocery, line, asSeenBy: "a")))
        for statement in replica.roster.statements.values where replica.roster.view.validStatements.contains(statement.id) {
            #expect(onShelf.contains(replica.namer.name(for: .authored(statement.row))), "a roster statement is not repeated on the new shelf")
        }
        #expect(await house.outbox("a").isEmpty)
    }

    @Test func theNewLinkPassesInPersonAndThenFromShelfToShelf() async throws {
        let (house, _, _) = try await houseWhereAsShelfWasRemade()
        let a = await house.phone("a")
        // Nobody can read the new shelf yet: its statement is on it. Nothing a holds is lost meanwhile.
        try await house.put("a", .recipe, .random(), "written after the shelf was made again")
        await house.refresh(Self.labels, rounds: 3)
        #expect(await house.texts("b", .recipe) == ["soup"])
        #expect(await house.texts("a", .recipe).sorted() == ["soup", "written after the shelf was made again"])
        // a meets b only, and hands over the statement as it was signed.
        let link = try #require(await a.replica.roster.statements.values.first {
            if case .link = $0.content { return $0.signerMember == a.member }
            return false
        })
        let at = await house.now
        _ = try await house.phone("b").session.edit { $0.take(handedOver: [link.row.bytes], now: at) }
        await house.refresh(Self.labels, rounds: 4)
        // b reads the new shelf and repeats the statement; c and d take it from b's shelf.
        for label in ["b", "c", "d"] {
            let view = await house.phone(label).replica.roster.view
            #expect(view.access(for: a.member) == link.row.body.dropFirst(5), "\(label) still reaches a the old way")
            #expect(await house.texts(label, .recipe).sorted() == ["soup", "written after the shelf was made again"], "\(label)")
        }
        #expect(await house.agree(Self.labels))
    }

    @Test func anOlderWayInNeverWinsOverTheNewOne() async throws {
        let (house, _, _) = try await houseWhereAsShelfWasRemade()
        let a = await house.phone("a")
        let view = await a.replica.roster.view
        let newest = try #require(view.access(for: a.member))
        // The `added` that first put a in carries the old way in and is still a valid statement.
        let old = view.memberships.first { $0.member == a.member }?.access
        #expect(old != nil && old != newest)
        // Shelves made again twice: the later statement wins on every phone that holds both.
        await house.cloud.deleteShelf(a.member.bytes)
        await house.refresh(["a"])
        try await a.session.edit { $0.shareAgain() }
        await house.advance(60)
        await house.refresh(["a"], rounds: 2)
        let later = try #require(await a.replica.roster.view.access(for: a.member))
        #expect(later != newest)
        let rows = await a.replica.roster.statements.values.map(\.row.bytes)
        let at = await house.now
        _ = try await house.phone("c").session.edit { $0.take(handedOver: rows.reversed(), now: at) }
        #expect(await house.phone("c").replica.roster.view.access(for: a.member) == later)
    }
}
