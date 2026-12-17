import Foundation
import Testing
@testable import FernletHousehold

/// Which wraps count as "that phone has the key" (switch-on review, finding 14). Nobody but the phone a wrap is for
/// can tell whether it opens, so one person who did not make the key is not enough.
@Suite struct HouseholdWrapCoverTests {
    private static let people = ["a", "b", "c", "d", "e"]

    @Test func oneOtherPersonsWrapIsNotEnoughAndTheMakersOrTwoAre() async throws {
        let house = SimHouse()
        try await house.foundHousehold(Self.people)
        await house.refresh(Self.people, rounds: 3)
        let key = try #require(await house.phone("a").replica.writeKey)
        var others: [SimPhone] = []
        for label in Self.people {
            let phone = await house.phone(label)
            if phone.member != key.certificate.makerMember { others.append(phone) }
        }
        try #require(others.count == 4)
        let reader = others[0], recipient = others[3].identity.keys
        var replica = await reader.replica
        let item = HouseholdKeyWrap.item(key: key.certificate.id, recipient: recipient.signing)
        #expect(!replica.hasMissingWraps, "the maker's wraps cover everybody")

        for (name, row) in replica.rows where row.header.kind.known == .keyWrap && row.header.item == item { replica.rows[name] = nil }
        #expect(replica.hasMissingWraps)

        try await add(item, of: key, for: recipient, by: others[1], to: &replica)
        #expect(replica.hasMissingWraps && !replica.wrapsCoveredByOthers().contains(item), "one person's word")
        try await add(item, of: key, for: recipient, by: others[2], to: &replica)
        #expect(!replica.hasMissingWraps && replica.wrapsCoveredByOthers().contains(item), "two people's")
    }

    /// Puts `writer`'s wrap on their shelf, as `replica` has read it.
    private func add(_ item: HouseholdItemID, of key: HouseholdKey, for recipient: HouseholdDeviceKeys, by writer: SimPhone,
                     to replica: inout HouseholdReplica) async throws {
        let wrap = try HouseholdKeyWrap.make(key, for: recipient)
        let header = HouseholdRowHeader(household: replica.household, kind: HouseholdRowKind(.keyWrap), item: item,
                                        stamp: replica.nextStamp(now: replica.clock.latest.date))
        let draft = try HouseholdAuthoredDraft(header: header, author: writer.member, device: writer.identity.keys.signing, body: wrap.body)
        let row = HouseholdLastingRow.authored(try await writer.identity.sign(draft))
        let name = replica.namer.name(for: row)
        replica.rows[name] = row
        replica.holdings[writer.member, default: [:]][name] = HouseholdHolding(digest: row.digest, stamp: header.stamp, keyID: nil, changeTag: nil)
    }
}
