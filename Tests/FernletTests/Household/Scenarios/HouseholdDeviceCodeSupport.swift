import Foundation
import Testing
@testable import FernletHousehold

/// The four codes as two devices of one person show them to each other, for the scenarios.
extension SimHouse {
    /// The record id Apple made for a person in this app, as the scenarios give it: one account a person.
    static func account(of member: HouseholdMemberID) -> String { "_acc-" + member.hex }

    /// Adds a device of `hostLabel`'s person by the four codes: code 1 on the new device, code 2 on the
    /// device that is in, the new device's yes and code 3, then code 4 read piece by piece. Registers the
    /// new device under `label` with the replica code 4 made.
    @discardableResult
    func addByCodes(_ label: String, host hostLabel: String, kind: HouseholdDeviceKind = .iPad,
                    identity: TestHouseholdIdentity = TestHouseholdIdentity()) async throws -> SimPhone {
        let host = phone(hostLabel)
        let account = Self.account(of: host.member)
        var (run, code1) = try await HouseholdNewDeviceRun.begin(identity: identity, kind: kind, account: account,
                                                                current: nil, now: now(for: label))
        let offer = try HouseholdDeviceOffer.read(code1: try relay(code1), account: account, now: now(for: hostLabel))
        let (hostRun, code2) = try await host.session.ownDeviceCode2(for: offer, display: Data("Maple Street, Sam".utf8),
                                                                     account: account, now: now(for: hostLabel))
        _ = try await run.read(code2: try relay(code2, run: run.number), identity: identity, account: account, now: now(for: label))
        let code3 = try await run.consent(identity: identity, now: now(for: label))
        let code4 = try await host.session.ownDeviceCode4(hostRun, code3: try relay(code3), now: now(for: hostLabel))
        let replica = try await run.read(code4: try relay(code4, run: run.number), identity: identity, now: now(for: label))
        setKind(label, kind)
        return register(label, member: replica.me, identity: identity, replica: replica)
    }

    /// What a device's ring holds, by key id.
    func keyIDs(_ label: String) async -> Set<HouseholdKeyID> {
        Set(await phone(label).replica.ring.keys.keys)
    }
}

/// A code shown as a moving code and read back as a scanner would: pieces out of order, one repeated.
func relay(_ code: Data, run: Data? = nil) throws -> Data {
    var pieces = HouseholdDeviceCodePieces.split(code)
    guard let first = pieces.first else { throw HouseholdDeviceCodeError.malformed }
    pieces.reverse()
    pieces.insert(first, at: pieces.count / 2)
    var assembler = HouseholdDeviceCodeAssembler(run: run)
    for piece in pieces {
        if let whole = try assembler.add(piece) { return whole }
    }
    throw HouseholdDeviceCodeError.malformed
}
