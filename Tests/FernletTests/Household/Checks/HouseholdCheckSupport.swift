// HouseholdCheckSupport.swift
// Helpers for the household core's "check" suites: asserting regression tests for the faults the
// plan session's check found on 2026-12-03 (the plan's section 17). Every name here starts with
// `HouseholdCheck`, so the file can sit beside the other Household test files in one target.

import CryptoKit
import FernletCrypto
import FernletDomainModel
import Foundation
import Testing
@testable import FernletHousehold

/// What the check suites share: statements signed by hand, members with no shelf, and short reads
/// of a plan.
enum HouseholdCheckKit {
    /// One day, in seconds.
    static let day: TimeInterval = 86_400

    /// A `takenOut` of one phone, signed by another phone with a stamp the test chooses. Not
    /// committed anywhere: the caller decides where it goes.
    static func takenOut(of target: SimPhone, by signer: SimPhone, stamp: HouseholdStamp) async throws -> HouseholdAuthoredRow {
        let replica = await signer.replica
        let phone = target.identity.keys.signing
        guard let membership = replica.roster.view.memberships.first(where: { $0.keys.signing == phone }) else {
            throw HouseholdEditError.notFound
        }
        let body = HouseholdStatementBody.ending(takenOut: true, target: membership.addID,
                                                 honored: replica.roster.honoredStatements(signedBy: phone))
        let draft = try HouseholdStatement.draft(body: body, household: replica.household, author: signer.member,
                                                 device: signer.identity.keys.signing, stamp: stamp)
        return try await signer.identity.sign(draft)
    }

    /// Whether a list of peers names this member.
    static func names(_ peers: [HouseholdShelfPeer], _ member: HouseholdMemberID) -> Bool {
        peers.contains { $0.member == member.bytes }
    }

    /// The plan a phone would hand its carrier now, by its own clock.
    static func plan(_ label: String, in house: SimHouse) async -> HouseholdTransportPlan {
        let at = await house.now(for: label)
        return await house.phone(label).replica.transportPlan(now: at)
    }

    /// Adds a person who never has a shelf (no iCloud): they are handed everything in person, and
    /// neither they nor anyone else can ever reach a shelf of theirs.
    @discardableResult
    static func joinWithoutShelf(_ label: String, host: String, in house: SimHouse) async throws -> SimPhone {
        let phone = try await house.join(label, host: host)
        let unreachable = await house.cloud.unreachable
        await house.cloud.setUnreachable(unreachable.union([phone.member.bytes]))
        return phone
    }

    /// Refreshes one phone once and returns the session's own report.
    static func refresh(_ label: String, in house: SimHouse,
                        sending: HouseholdSending = .everything) async -> HouseholdRefreshReport {
        let at = await house.now(for: label)
        return await house.phone(label).session.refresh(now: at, sending: sending)
    }

    /// The names of the key wraps a shelf holds, as its owner reads them.
    static func wrapNames(onShelfOf label: String, in house: SimHouse) async -> Set<String> {
        let owner = await house.phone(label).member
        let rows = await house.rows(onShelfOf: owner, reader: label)
        return Set(rows.filter { $0.value.header.kind.known == .keyWrap }.keys)
    }

    /// The text of the row a shelf holds under a name, opened with a reader's keys.
    static func text(named name: String, onShelfOf owner: HouseholdMemberID, reader label: String,
                     in house: SimHouse) async -> String? {
        guard let bytes = await house.openRecord(named: name, on: owner, reader: label),
              let row = try? HouseholdLastingRow.decode(bytes) else { return nil }
        return String(decoding: row.body, as: UTF8.self)
    }
}
