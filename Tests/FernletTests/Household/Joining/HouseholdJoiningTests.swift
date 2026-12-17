import CryptoKit
import FernletConnections
import FernletCrypto
import FernletDomainModel
import FernletFoundation
import Foundation
import Testing
@testable import FernletHousehold
@testable import FernletSocial
@testable import ProximityKit

/// Household step 2c, joining in a hangout, end to end between simulated phones over the joining exchange's own
/// doors: the whole join (ask, yes, hand-over, way in, request, consent, the signed statement) with real ProximityKit
/// identities signing through the household twins; the household made at the first yes; the refusals (Not now,
/// already in a household, eight people, one account twice); a person blocked or reached only through someone else;
/// the five minutes; replayed, out-of-step and tampered messages; and a person's new device after their old one is
/// taken out.
@Suite(.serialized) @MainActor
struct HouseholdJoiningTests {

    /// Mike's household with Rae linked to him, and Rae's way in.
    private func mikeAndRae() async throws -> (JoinRig, HouseholdSession) {
        let rig = JoinRig()
        try rig.phone("mike")
        try rig.phone("rae")
        rig.link("mike", "rae")
        let session = try await rig.found("mike", account: "acct-mike")
        rig.the("rae").wayIn = Data("acct-rae".utf8)
        return (rig, session)
    }

    // MARK: - The whole join

    /// Mike asks Rae; she sees the ask and says yes; she ends up in with her own phone as her member, her way in
    /// in her `added`, Mike's recipe handed over, and Mike sees Joined. Every step went once, in order.
    @Test func theWholeJoinRunsBetweenTwoPhones() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        try await session.put(.recipe, item: .random(), body: Data("banana bread".utf8), now: rig.clock)
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .notYet)
        #expect(await rig.settle { !rae.asked.isEmpty })
        let incoming = try #require(rae.asked.first)
        #expect(incoming.id == id && incoming.ask.householdName == "Maple Street" && !incoming.isInAnotherHousehold)
        #expect(IdentityService.fingerprintsMatch(incoming.fingerprint, mike.fingerprint))
        #expect(rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil))
        #expect(await rig.settle { rae.joined != nil && mike.statuses[rae.fingerprint.lowercased()] == .joined })
        let joined = try #require(rae.joined)
        #expect(joined.me == rae.member && joined.roster.view.isCurrent(device: rae.identity.keys.signing, of: rae.member))
        #expect(joined.roster.view.access(for: rae.member) == Data("acct-rae".utf8), "her way in is in her added")
        #expect(joined.visibleRows(of: .recipe).count == 1, "Mike's recipe was handed over")
        let hostView = await session.replica.roster.view
        #expect(hostView.isCurrent(device: rae.identity.keys.signing, of: rae.member))
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .joined)
        #expect(mike.sent.map(\.kind) == [.ask, .handover, .request, .added])
        #expect(rae.sent.map(\.kind) == [.answer, .ready, .consent])
        #expect(rae.endedAsks.isEmpty, "a join is not an ask that ended")
    }

    /// The founder's shelf is linked only while Rae is joining: the statement waits for it, so she has the way to it.
    @Test func theStatementWaitsForTheHostsOwnLink() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        let mike = try rig.phone("mike"), rae = try rig.phone("rae")
        rig.link("mike", "rae")
        let replica = try await mike.identity.found(HouseholdFoundingDraft(keys: mike.identity.keys, access: nil, now: rig.clock))
        let session = rig.makeSession(replica, for: mike)
        mike.session = session
        let clock = rig.clock
        mike.exchange.untilOwnShelfIsLinked = {
            do {
                let draft = try await session.edit { try $0.draftLink(access: Data("acct-mike".utf8), now: clock) }
                let row = try await mike.identity.sign(draft)
                try await session.edit { try $0.commit(row) }
            } catch { Issue.record(error) }
        }
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.joined != nil })
        #expect(rae.joined?.roster.view.access(for: mike.member) == Data("acct-mike".utf8))
    }

    /// Rae said yes, then a household began on her phone: she signs nothing, and Mike sees Not yet.
    @Test func aHouseholdBegunAfterTheYesEndsTheJoining() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        rae.exchange.prepareShelf = { [weak rae] _ in
            rae?.saysInAHousehold = true
            return Data("acct-rae".utf8)
        }
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        #expect(rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil))
        #expect(await rig.settle { rae.endedAsks == [id] })
        #expect(rae.joined == nil && rae.sentCount(.ready) == 0 && rae.sentCount(.consent) == 0)
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .notYet)
        #expect(await !session.replica.roster.view.isCurrent(rae.member))
    }

    /// An ask that came first is not answered once this phone is in a household, and a yes can be taken back.
    @Test func anOldAskIsNotAnsweredAndAYesIsTakenBack() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        #expect(rae.exchange.takeBackYes() && rae.endedAsks.isEmpty, "an ask still open is left")
        rae.saysInAHousehold = true
        #expect(!rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil))
        #expect(rae.sent.isEmpty)
        rae.saysInAHousehold = false
        rig.clock += HouseholdJoiningExchange.askInterval + 1
        let next = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { rae.asked.count == 2 })
        #expect(rae.exchange.answer(next, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil))
        #expect(rae.exchange.takeBackYes() && rae.endedAsks == [next])
        #expect(await rig.settle { mike.sentCount(.handover) == 1 })
        #expect(rae.joined == nil && rae.sentCount(.ready) == 0)
    }

    /// The joined replica runs: a session over it reads Mike's shelf and writes Rae's, and Mike reads hers.
    @Test func theJoinedReplicaRunsASession() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.joined != nil })
        let raeSession = rig.makeSession(try #require(rae.joined), for: rae)
        _ = await session.refresh(now: rig.clock)
        _ = await raeSession.refresh(now: rig.clock)
        try await raeSession.put(.recipe, item: .random(), body: Data("pesto".utf8), now: rig.clock)
        // R2: bounded by three rounds.
        for _ in 0 ..< 3 {
            _ = await raeSession.refresh(now: rig.clock)
            _ = await session.refresh(now: rig.clock)
        }
        let mikes = await session.replica
        #expect(mikes.visibleRows(of: .recipe).count == 1, "Mike reads what Rae put in")
    }

    /// "Maple Street starts with the first yes": a host with no household yet makes it when the yes comes.
    @Test func theHouseholdIsMadeAtTheFirstYes() async throws {
        let rig = JoinRig()
        defer { rig.forget() }
        let mike = try rig.phone("mike"), rae = try rig.phone("rae")
        rig.link("mike", "rae")
        var founded = 0
        mike.exchange.sessionForYes = { _, _, _ in
            if mike.session == nil { mike.session = try? await rig.found("mike", account: "acct-mike") }
            founded += 1
            return mike.session
        }
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(mike.session == nil, "nothing is made by asking")
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.joined != nil })
        #expect(founded == 1 && mike.session != nil)
    }

    // MARK: - Refusals

    /// Not now: Mike sees Not yet, nothing of the household is sent, Rae's ask closes without a note.
    @Test func notNowSendsNothingOfTheHousehold() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        #expect(rae.exchange.answer(id, joins: false, as: nil, account: nil))
        #expect(await rig.settle { rig.lastDelivered(.answer, from: "rae") != nil })
        await rig.quiesce()
        #expect(mike.sentCount(.handover) == 0 && mike.statuses.isEmpty && mike.refusals.isEmpty)
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .notYet, "a no is never shown")
        #expect(rig.lastDelivered(.answer, from: "rae") == .answer(.notYet, id: id))
        #expect(!rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil),
                "a closed ask takes no second answer")
    }

    /// A phone already in a household sends nothing back (2c review, finding 5): an answer at once would tell the
    /// asker, by its timing, that it is in another household. Only its own person is told ("You're in Cedar
    /// House"); the asker sees Not yet, as for anyone who has not answered, until the ask runs out.
    @Test func aPhoneInAnotherHouseholdSendsNothingBack() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        rae.saysInAHousehold = true
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        #expect(rae.asked.first?.isInAnotherHousehold == true)
        await rig.quiesce()
        #expect(rae.sent.isEmpty && rig.lastDelivered(.answer, from: "rae") == nil, "no answer at all")
        #expect(mike.sentCount(.handover) == 0 && mike.refusals.isEmpty)
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .notYet)
        // The same ask again is dropped as one already seen, and still nothing goes back.
        let ask = try #require(rig.lastDelivered(.ask, from: "mike"))
        rig.replay(ask, from: "mike", to: "rae")
        await rig.quiesce()
        #expect(rae.sent.isEmpty && rae.asked.count == 1)
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .notYet)
    }

    /// Eight people are checked on the host: a ninth person's yes gets nothing of the household, the host is told
    /// Maple Street is full, and the person asked sees the ask end.
    @Test func aNinthPersonIsRefusedOnTheHost() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        // R2: bounded by seven people.
        for index in 0 ..< 7 {
            try await coreAdd(TestHouseholdIdentity(), to: session, account: "acct-\(index)", at: rig.clock)
        }
        let full = await session.replica.roster.view
        #expect(full.currentMembers.count == 8)
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.endedAsks == [id] })
        #expect(mike.refusals == [.householdFull] && mike.sentCount(.handover) == 0 && rae.joined == nil)
        #expect(mike.exchange.status(of: rae.fingerprint, in: id) == .notYet)
    }

    /// One iCloud account is never let in twice: an account mark that is a member's is refused before anything is
    /// handed over, and a way in on a member's account is refused before the request.
    @Test func oneAccountIsNeverLetInTwice() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let first = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { rae.asked.count == 1 })
        _ = rae.exchange.answer(first, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil),
                                account: Data("acct-mike".utf8))
        #expect(await rig.settle { mike.refusals == [.sameAccount] })
        #expect(mike.sentCount(.handover) == 0, "nothing of the household reached a device on Mike's account")
        rig.clock += HouseholdJoiningExchange.askInterval + 1
        rae.wayIn = Data("acct-mike".utf8)
        let second = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { rae.asked.count == 2 })
        _ = rae.exchange.answer(second, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { mike.refusals == [.sameAccount, .sameAccount] && rae.endedAsks.contains(second) })
        #expect(mike.sentCount(.request) == 0 && rae.joined == nil)
    }

    /// The core's own refusals reach the host's prompts by name: eight people, three devices a person, a roster this
    /// phone can sign no more of, a phone that is out; anything else is unavailable.
    @Test func theCoresRefusalsReachTheHostByName() {
        let cases: [(HouseholdEditError, HouseholdJoinRefusal)] = [
            (.householdFull, .householdFull), (.tooManyDevices, .tooManyDevices), (.rosterFull, .rosterFull),
            (.notIn, .notIn), (.notAllowed, .alreadyIn), (.tooLarge, .tooLarge), (.invalid, .unavailable)
        ]
        // R2: bounded by the cases.
        for (error, refusal) in cases {
            #expect(HouseholdJoiningExchange.refusal(for: error) == refusal, "\(error)")
        }
        #expect(HouseholdJoiningExchange.refusal(for: HouseholdCryptoError.identityUnavailable) == .unavailable)
    }

    /// A host that cannot compare accounts (no closure) lets nobody in, and hands nothing over.
    @Test func anAccountThatCannotBeComparedIsNeverLetIn() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        mike.exchange.accountsMatch = nil
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { !mike.refusals.isEmpty && rae.endedAsks == [id] })
        #expect(mike.refusals == [.unavailable] && mike.sentCount(.handover) == 0 && rae.joined == nil)
    }

    // MARK: - Who can be reached

    /// Someone this phone has blocked is no link: they cannot be asked, and what they send is dropped.
    @Test func aBlockedPersonIsNeitherAskedNorHeard() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        rig.unlink("mike", "rae")
        #expect(mike.exchange.reachablePeople().isEmpty)
        #expect(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]) == nil, "nobody to ask")
        rig.replay(.answer(.yes(HouseholdJoinPerson(name: "Rae", look: nil), account: nil), id: id), from: "rae", to: "mike")
        await rig.quiesce()
        #expect(mike.sentCount(.handover) == 0, "an answer from a blocked person is dropped")
    }

    /// The mesh's gate: a slot is a link only when committed, connected, its fingerprints match, its peer
    /// advertises `household`, and it is not blocked.
    @Test func theMeshGateTakesOnlyACommittedVerifiedUnblockedDirectLink() throws {
        let rig = JoinRig()
        defer { rig.forget() }
        let rae = try rig.phone("rae")
        let capabilities = ProximityNamespace.fernlet.family.vocabulary.capabilities
        let peer = rae.peerIdentity
        func link(_ fingerprint: String?, _ state: ProximityCoordinator.State, blocked: Bool = false) -> HouseholdJoinLink? {
            HouseholdJoinMeshGate.link(slotFingerprint: fingerprint, state: state, capabilities: capabilities) { _ in blocked }
        }
        #expect(link(peer.fingerprint, .connected(peer: peer)) == rae.link)
        #expect(link(peer.fingerprint, .transferring(peer: peer, progress: 0.5)) == rae.link)
        #expect(link(nil, .connected(peer: peer)) == nil, "a candidate not committed yet")
        #expect(link(peer.fingerprint, .awaitingManualCommit(peer: peer)) == nil, "not connected")
        #expect(link("0000000000000000", .connected(peer: peer)) == nil, "the slot's fingerprint is someone else's")
        #expect(link(peer.fingerprint, .connected(peer: peer), blocked: true) == nil, "blocked")
        let old = ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: "Rae", signingPublicKey: peer.signingPublicKey,
            keyAgreementPublicKey: peer.keyAgreementPublicKey, fingerprint: peer.fingerprint, rangingMode: .rssi,
            firstSeenAt: peer.firstSeenAt, capabilities: [ProximityCapability.roadTrip.rawValue])
        #expect(link(peer.fingerprint, .connected(peer: old)) == nil, "a build without households")
    }

    /// Someone in the hangout reached only through another person is not linked directly: not offered, not asked,
    /// and not heard.
    @Test func aStrangerNotLinkedDirectlyCannotJoin() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), sam = try rig.phone("sam")
        rig.link("rae", "sam")
        #expect(!mike.exchange.reachablePeople().contains { IdentityService.fingerprintsMatch($0, sam.fingerprint) })
        #expect(mike.exchange.ask(rig.ask(from: "Mike"), to: [sam.fingerprint]) == nil)
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rig.the("rae").fingerprint]))
        rig.replay(.answer(.yes(HouseholdJoinPerson(name: "Sam", look: nil), account: nil), id: id), from: "sam", to: "mike")
        await rig.quiesce()
        #expect(mike.sentCount(.handover) == 0 && sam.asked.isEmpty)
    }

    // MARK: - Ends

    /// Five minutes end an ask on both sides: the asked phone's dialog closes, a late yes goes nowhere, and the
    /// host's round is gone.
    @Test func anAskEndsAfterFiveMinutes() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        rig.clock += HouseholdJoiningExchange.askLifetime + 1
        #expect(!rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil))
        #expect(rae.endedAsks == [id])
        rig.replay(.answer(.yes(HouseholdJoinPerson(name: "Rae", look: nil), account: nil), id: id), from: "rae", to: "mike")
        await rig.quiesce()
        #expect(mike.sentCount(.handover) == 0 && mike.exchange.status(of: rae.fingerprint, in: id) == nil)
    }

    /// The asker stops: the person asked sees the ask end and nothing they send moves it; the hangout ending ends
    /// every ask on the asked phone.
    @Test func stoppingAndTheHangoutEndingEndTheAsk() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let first = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { rae.asked.count == 1 })
        mike.exchange.stopAsking(first)
        #expect(await rig.settle { rae.endedAsks == [first] })
        rig.replay(.answer(.yes(HouseholdJoinPerson(name: "Rae", look: nil), account: nil), id: first), from: "rae", to: "mike")
        await rig.quiesce()
        #expect(mike.sentCount(.handover) == 0)
        rig.clock += HouseholdJoiningExchange.askInterval + 1
        let second = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { rae.asked.count == 2 })
        rae.exchange.endAll()
        #expect(rae.endedAsks == [first, second])
    }

    // MARK: - Replays and tampering

    /// Each step is taken once: a replayed ask is not shown again, a replayed yes gets no second hand-over, and a
    /// second ask from the same host within twenty seconds is dropped.
    @Test func aReplayedMessageMovesNothing() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        let ask = try #require(rig.lastDelivered(.ask, from: "mike"))
        rig.replay(ask, from: "mike", to: "rae")
        #expect(rae.asked.count == 1, "the same ask is shown once")
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { mike.sentCount(.handover) == 1 })
        let yes = try #require(rig.lastDelivered(.answer, from: "rae"))
        rig.replay(yes, from: "rae", to: "mike")
        #expect(await rig.settle { rae.joined != nil })
        rig.replay(yes, from: "rae", to: "mike")
        rig.replay(ask, from: "mike", to: "rae")
        await rig.quiesce()
        #expect(mike.sentCount(.handover) == 1 && rae.asked.count == 1)
        _ = mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint])
        await rig.quiesce()
        #expect(rae.asked.count == 1, "a second ask within twenty seconds is dropped")
    }

    /// A consent changed in flight does not verify on the host: no statement is signed, the person sees the ask
    /// end, and the host is told.
    @Test func aTamperedConsentIsRefused() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        rig.tamper = { payload in
            guard payload.kind == .consent, var signature = payload.consent?.signature else { return payload }
            signature[signature.startIndex] ^= 0x01
            return .consent(HouseholdJoinConsent(signature: signature), id: payload.askID)
        }
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.endedAsks == [id] })
        #expect(mike.refusals == [.unavailable] && mike.sentCount(.added) == 0 && rae.joined == nil)
        let view = await session.replica.roster.view
        #expect(!view.isCurrent(device: rae.identity.keys.signing))
    }

    /// A signed statement changed in flight is not taken: the phone is not in, and its ask ends.
    @Test func aTamperedStatementIsNotTaken() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        rig.tamper = { payload in
            guard payload.kind == .added, let rows = payload.added?.rows else { return payload }
            let flipped = rows.map { row -> Data in
                var row = row
                row[row.index(before: row.endIndex)] ^= 0x01
                return row
            }
            return .added(HouseholdJoinAdded(rows: flipped), id: payload.askID)
        }
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.endedAsks == [id] })
        #expect(rae.joined == nil)
    }

    /// A hand-over that names another member than the ask said, or a household the host is not in, is refused on
    /// the asked phone: nothing is consented to.
    @Test func aHandoverThatDoesNotMatchTheAskIsRefused() async throws {
        let (rig, _) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        rig.tamper = { payload in
            guard payload.kind == .handover, let handover = payload.handover else { return payload }
            let other = HouseholdJoinHandover(household: handover.household, member: HouseholdMemberID.random().bytes,
                                              nameKey: handover.nameKey, ring: handover.ring, rows: handover.rows)
            return .handover(other, id: payload.askID)
        }
        let id = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.endedAsks == [id] })
        #expect(rae.sentCount(.ready) == 0 && rae.sentCount(.consent) == 0)
    }

    // MARK: - A new device

    /// A person whose phone was lost is added again on a new one, as themselves: the new device sees who adds it and
    /// as whom, the host takes the old device out and adds the new one in the same exchange, and the person keeps
    /// their member id (and their own iCloud account, which is not "one account twice").
    @Test func aNewDeviceJoinsAsAnExistingMember() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        let oldPhone = TestHouseholdIdentity()
        let sam = HouseholdMemberID(firstPhone: oldPhone.keys.signing)
        try await coreAdd(oldPhone, to: session, account: "acct-sam", at: rig.clock)
        let mike = rig.the("mike"), newPhone = try rig.phone("sam-new")
        rig.link("mike", "sam-new")
        newPhone.wayIn = Data("acct-sam".utf8)
        let ask = rig.ask(from: "Mike", asMember: HouseholdJoinMember(member: sam, name: "Sam"))
        let id = try #require(mike.exchange.ask(ask, to: [newPhone.fingerprint]))
        #expect(await rig.settle { !newPhone.asked.isEmpty })
        #expect(newPhone.asked.first?.ask.asMember?.memberID == sam && newPhone.asked.first?.ask.host.name == "Mike")
        _ = newPhone.exchange.answer(id, joins: true, as: HouseholdJoinPerson(name: "Sam", look: nil), account: nil)
        #expect(await rig.settle { newPhone.joined != nil })
        let joined = try #require(newPhone.joined)
        #expect(joined.me == sam && joined.roster.view.isCurrent(device: newPhone.identity.keys.signing, of: sam))
        let view = await session.replica.roster.view
        #expect(view.currentDevices(of: sam).map(\.signing) == [newPhone.identity.keys.signing], "the old one is out")
        let added = joined.roster.statements.values.first { $0.addition?.keys.signing == newPhone.identity.keys.signing }
        if case .added(_, _, _, let after)? = added?.content {
            #expect(!after.isEmpty, "the added names the old device's ending")
        } else {
            Issue.record("no added for the new device")
        }
        #expect(added?.signer == mike.identity.keys.signing, "everyone can read that Mike added it")
    }

    /// Added, and never heard of it (the link dropped, or Fernlet closed, just then): asked again, the yes gets the
    /// hand-over, and the phone is in by the statement it had signed for. Nothing is signed twice.
    @Test func somebodyAddedWhoNeverHeardOfItIsAskedAgain() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let first = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { !rae.asked.isEmpty })
        _ = rae.exchange.answer(first, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil)
        #expect(await rig.settle { rae.joined != nil && mike.statuses[rae.fingerprint.lowercased()] == .joined })
        let statements = await session.replica.roster.statements.count
        // As if the last message never came.
        rae.joined = nil
        rig.clock += 600
        let again = try #require(mike.exchange.ask(rig.ask(from: "Mike"), to: [rae.fingerprint]))
        #expect(await rig.settle { rae.asked.count == 2 })
        #expect(rae.exchange.answer(again, joins: true, as: HouseholdJoinPerson(name: "Rae", look: nil), account: nil))
        #expect(await rig.settle { rae.joined != nil && mike.exchange.status(of: rae.fingerprint, in: again) == .joined })
        let joined = try #require(rae.joined)
        #expect(joined.status.isIn && joined.me == rae.member && joined.roster.view.isCurrent(device: rae.identity.keys.signing, of: rae.member))
        #expect(await session.replica.roster.statements.count == statements && mike.refusals.isEmpty)
        let replica = await session.replica
        #expect(HouseholdJoiningExchange.resumes(rae.link, in: replica, asking: rig.ask(from: "Mike",
            asMember: HouseholdJoinMember(member: .random(), name: "Kim"))) == nil, "never as somebody else")
        #expect(HouseholdJoiningExchange.resumes(mike.link, in: replica, asking: rig.ask(from: "Mike")) == nil)
    }

    /// A new device is never for this phone's own person (their own devices go by codes), nor for someone the
    /// household never had.
    @Test func aNewDeviceIsOnlyForSomeoneElseWhoLivesThere() async throws {
        let (rig, session) = try await mikeAndRae()
        defer { rig.forget() }
        let mike = rig.the("mike"), rae = rig.the("rae")
        let replica = await session.replica
        let own = rig.ask(from: "Mike", asMember: HouseholdJoinMember(member: replica.me, name: "Mike"))
        let stranger = rig.ask(from: "Mike", asMember: HouseholdJoinMember(member: .random(), name: "Kim"))
        let link = rae.link
        #expect(mike.exchange.plannedMember(for: link, in: replica, asking: own, account: nil) == .failure(.unavailable))
        #expect(mike.exchange.plannedMember(for: link, in: replica, asking: stranger, account: nil) == .failure(.unavailable))
        #expect(mike.exchange.plannedMember(for: link, in: replica, asking: rig.ask(from: "Mike"), account: nil)
            == .success(rae.member))
        #expect(mike.exchange.plannedMember(for: mike.link, in: replica, asking: rig.ask(from: "Mike"), account: nil)
            == .failure(.alreadyIn), "a device that is in already")
    }
}
