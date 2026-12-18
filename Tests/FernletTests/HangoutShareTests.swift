//
//  HangoutShareTests.swift
//  FernletTests
//
//  Recipes and workouts over a hangout's own link (owner, 2026-12-17). A hangout rests the nearby share
//  radio, so a share to a person linked in the hangout goes over the link the hangout already has: the mesh
//  half is `HangoutShareExchange` (who is reachable, the one send, the gates a received share passes), and
//  the share manager's half is `ProximityHangoutShares.swift` (the rows, the send's one outcome, the door in).
//
//  The rig is one phone: Fernlet's mesh composition over an in-memory radio, the one share manager over the
//  in-memory recipe radio, and linked people whose coordinators ran a real identity handshake, so a slot is
//  committed to a transport-verified peer who advertised what its introduction said. No radio is behind a
//  slot, so the send goes through the exchange's `sendForTesting`.
//
//  What the cells hold:
//    - sending to a linked friend: a person who advertises `shares` is reachable, is listed FIRST for a
//      recipe and for a workout as a hangout row with a stable id, and a share to that row reaches the
//      hangout's send under the right payload type and ends in exactly one outcome, `sent`;
//    - a person who left ends the share as `recipientUnavailable`, a hand-over that failed as
//      `sendIncomplete`, a body the other phone would refuse is not sent, and a second share while one is
//      on its way is ignored;
//    - a linked person on an older Fernlet (no `shares`) gets no hangout row and keeps the radio's route;
//    - nobody is listed twice: a radio row with a linked person's verified fingerprint, or carrying a
//      friend tag of theirs, is left out; one person in two slots is one row; a stranger's row stays;
//    - refusals on receive, each leaving nothing waiting: oversized, malformed, wrong format or version, a
//      workout packet the app refuses; a blocked sender, a sender who is nobody's slot, an impostor of a
//      linked fingerprint, a person who left, a decoy, the nearby-shares switch off;
//    - a well-formed share from a linked person waits for review under their fingerprint, held to the
//      radio's own rate limit and queue cap, in the radio's own queue;
//    - the `shares` capability is advertised last, only with both gates open, and `household` keeps its place;
//    - one envelope is enough for the largest recipe, and a wipe drops the hangout share's outcome;
//    - the app's own wiring: its exchange feeds its one manager, and a decoy or the switch closes it.
//

import CryptoKit
import FernletConnections
import FernletDomainModel
import FernletExchange
import FernletFoundation
import Foundation
import Testing
@testable import FernletSocial
@testable import ProximityKit
@testable import Fernlet

/// Gives up only once the deadline has passed AND `minimumPolls` observations have been made
/// (wall-clock alone expires while a `@MainActor` suite is starved in a loaded full-suite run).
@MainActor
private func waitUntil(
    timeout: Duration = .seconds(2),
    minimumPolls: Int = 400,
    condition: @escaping @MainActor () -> Bool
) async {
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: timeout)
    var polls = 0
    while !condition() {
        polls += 1
        if polls >= minimumPolls, clock.now >= deadline { return }
        // A cancelled sleep ends the wait; the cell's own expectation then reports the state.
        do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
    }
}

/// The body of an identity introduction that advertises capabilities, as the coordinator reads it.
private struct HangoutIntroductionBody: Codable {
    let rangingMode: String
    let discoveryToken: Data?
    let capabilities: [String]?
}

/// One person linked in the rig's hangout: their identity, the verified peer their slot is committed to,
/// and the slot's handle, coordinator and channel (kept, so the link lives as long as the rig).
@MainActor
private struct HangoutLink {
    let identity: IdentityService
    let peer: ProximityCoordinator.PeerIdentity
    let handle: PeerHandle
    let coordinator: ProximityCoordinator
    let transport: MockMultipeerTransport
}

/// What went wrong building the rig.
private enum HangoutRigError: Error {
    /// A linked person's handshake did not end connected.
    case notConnected(String)
}

/// One phone in a hangout: the mesh composition over an in-memory radio, the one share manager over the
/// in-memory recipe radio, the two gates the app wires, and what the hangout's send was asked to carry.
@MainActor
private final class HangoutShareRig {
    /// What a build with hangout shares advertises, in the order it signs them.
    nonisolated static let sharing = [ProximityCapability.photos.rawValue, ProximityCapability.household.rawValue,
                          ProximityCapability.shares.rawValue]
    /// What a build from before 2026-12-17 advertises.
    nonisolated static let older = [ProximityCapability.photos.rawValue, ProximityCapability.household.rawValue]

    /// The host: a test store, kept alive here (the mesh, the features and the pair session hold it unowned).
    let store: FernletStore
    let meshRadio: FakeMeshTransportSession
    let features: FernletMeshFeatures
    let shareRadio: FakeRecipeShareRadioSession
    let manager: ProximityRecipeShareManager
    /// This phone's identity, for its coordinators and its friend tags.
    let local: IdentityService
    /// The app's "not in a decoy".
    var enabled = true
    /// The person's nearby-shares switch.
    var takesShares = true
    /// What the hangout's send answers.
    var handsOver = true
    /// Every send the exchange was asked for: who, under which type, carrying what.
    private(set) var sent: [(fingerprint: String, type: PayloadType, payload: any Encodable)] = []
    private var keychainServices: [String]
    private var links: [HangoutLink] = []

    var exchange: HangoutShareExchange { features.shares }

    init() throws {
        let store = makeTestStore()
        let meshRadio = FakeMeshTransportSession()
        let shareRadio = FakeRecipeShareRadioSession()
        let managerService = "com.fernlet.test.hangout-share.\(UUID().uuidString)"
        let localService = "com.fernlet.test.hangout-share.\(UUID().uuidString)"
        let local = IdentityService(namespace: .fernlet, keychainService: localService)
        self.store = store
        self.meshRadio = meshRadio
        self.shareRadio = shareRadio
        self.local = local
        keychainServices = [managerService, localService]
        features = FernletMeshRig.features(store: store, transport: meshRadio)
        manager = ProximityRecipeShareManager(
            pairSession: ProximityPairSession(
                host: store, profile: .recipeShare(in: .fernlet), makeRadio: { shareRadio },
                identity: IdentityService(namespace: .fernlet, keychainService: managerService)),
            acceptsWorkoutPacket: { FernletStore.isSharedWorkoutPacket($0) })
        try local.ensureProvisioned()
        manager.markRunningForTesting()
        wire()
    }

    /// The app's wiring (`FernletStore.wireHangoutShares`), over the rig's own gates and manager.
    private func wire() {
        let exchange = features.shares
        exchange.isEnabledProvider = { [weak self] in self?.enabled ?? false }
        exchange.takesSharesProvider = { [weak self] in self?.takesShares ?? false }
        exchange.onShare = { [weak self] type, senderName, plaintext, peer in
            self?.manager.receiveHangoutShare(type, senderName: senderName, plaintext: plaintext, from: peer)
        }
        exchange.sendForTesting = { [weak self] fingerprint, type, payload in
            guard let self else { return false }
            self.sent.append((fingerprint, type, payload))
            return self.handsOver
        }
        manager.hangoutShares = exchange
    }

    /// Stops the share radio's timers and removes every keychain row the rig made.
    func cleanUp() {
        manager.stop()
        // R2: bounded by the rig's services.
        for service in keychainServices { KeychainItem.deleteAll(service: service) }
    }

    /// A provisioned identity on a keychain service of its own.
    func person() throws -> IdentityService {
        let service = "com.fernlet.test.hangout-share.\(UUID().uuidString)"
        keychainServices.append(service)
        let identity = IdentityService(namespace: .fernlet, keychainService: service)
        try identity.ensureProvisioned()
        return identity
    }

    /// Links `name` into the hangout: a coordinator of this phone's runs the identity handshake against
    /// their signed introduction, which advertises `capabilities` (nil: an introduction with none, a
    /// legacy peer's), and a slot is committed to the peer it verified.
    ///
    /// - Parameters:
    ///   - name: The name their introduction signs.
    ///   - capabilities: What their build advertises.
    ///   - existing: Their identity, to link the same person a second time; nil makes a new one.
    @discardableResult
    func link(
        _ name: String, capabilities: [String]? = HangoutShareRig.sharing, as existing: IdentityService? = nil
    ) async throws -> HangoutLink {
        let remote = try existing ?? person()
        let transport = MockMultipeerTransport()
        let coordinator = ProximityCoordinator(
            identity: local, transport: transport, ranging: MockRangingProvider(), inspector: nil,
            replayCache: ReplayCache(), foregroundAnchor: nil, displayName: "Local", timeoutSeconds: 0)
        let handle = PeerHandle(
            id: UUID(), displayHint: name, discoveryInfo: ["fp": remote.localFingerprint],
            advertisedFingerprint: remote.localFingerprint)
        let body = try capabilities.map {
            try JSONEncoder().encode(HangoutIntroductionBody(rangingMode: "rssi", discoveryToken: nil, capabilities: $0))
        } ?? Data()
        let introduction = try ProximityIdentityEnvelope.signed(
            identityService: remote, senderDisplayName: name, payloadType: .identityIntroduction,
            payloadSummary: PayloadSummary(title: "Hello from \(name)"), payload: body)
        // The trainer handshake `ProximityCoordinatorTests` drives: connect, the tap, the introduction,
        // the confirmation. Each hop is a `Task` off a Combine sink, so each is waited for by its state.
        await coordinator.begin(role: .browser, mode: .trainer)
        transport.simulateConnected(peer: handle)
        await waitUntil {
            if case .awaitingIdentityIntroduction = coordinator.state { return true }
            return false
        }
        await coordinator.tapToConfirm()
        transport.simulateInboundData(try JSONEncoder().encode(introduction), from: handle)
        await waitUntil {
            if case .awaitingUserConfirmation = coordinator.state { return true }
            return false
        }
        await coordinator.confirmPeerIdentity()
        guard case .connected(let peer) = coordinator.state else {
            throw HangoutRigError.notConnected("\(name): \(coordinator.state)")
        }
        features.mesh.addSlotForTesting(
            coordinator: coordinator, peer: handle, fingerprint: peer.fingerprint,
            verifiedKeyAgreementPublicKey: peer.keyAgreementPublicKey, peerCapabilities: capabilities)
        let link = HangoutLink(identity: remote, peer: peer, handle: handle, coordinator: coordinator, transport: transport)
        links.append(link)
        return link
    }

    /// `link` leaves the hangout: its slot goes.
    func unlink(_ link: HangoutLink) {
        features.mesh.slots.removeAll { $0.id == link.handle.id }
    }

    /// A browsed record on the recipe radio, as the QUIC radio hands one over: named in its TXT record
    /// (or not), listing `features` under `f` and carrying `friendTags`.
    func browsed(_ name: String, features: Set<String> = [], friendTags: Set<String> = []) -> PeerHandle {
        PeerHandle(
            id: UUID(), displayHint: "",
            discoveryInfo: ProximityPairAdvertisement.publishedFields(
                from: ProximityPairAdvertisement.ownerFields(
                    mode: ProximityPairProfile.recipeShare(in: .fernlet).advertisementMode, name: name,
                    friendTags: friendTags, features: features),
                sessionID: UUID().uuidString),
            advertisedFingerprint: nil, endpoint: PeerEndpointKey())
    }

    /// A recipe named "Oats", a fresh payload each time.
    func recipePayload(image: Data? = nil) -> ProximityRecipeSharePayload {
        let date = Date(timeIntervalSince1970: 1_779_664_800)
        let recipe = RecipeDefinition(
            name: "Oats", servings: 1, ingredients: [], notes: "", source: "manual", createdAt: date, updatedAt: date)
        var payload = RecipeShareCodec.proximityPayload(for: recipe, foodItems: [])
        payload.imageJPEGData = image
        return payload
    }

    /// A finished workout named "Push day" as its share payload, a fresh one each time.
    func workoutPayload() throws -> ProximityWorkoutSharePayload {
        let plan = ExchangeWorkoutPlanBuilder.finishedPlan(
            id: UUID(), name: "Push day", isActivity: false, lines: ["Bench press - 3 x 8", "Row - 3 x 10"])
        return ProximityWorkoutSharePayload(packetData: try WorkoutPlanExchangePacket(plan: plan).encodedData())
    }

    /// A kept friend's record for `identity`.
    func record(named name: String, for identity: IdentityService) -> ProximityTrustedPeerRecord {
        ProximityTrustedPeerRecord(
            id: UUID(), displayName: name,
            fingerprint: IdentityService.fingerprint(of: identity.localSigningPublicKey),
            signingPublicKey: identity.localSigningPublicKey,
            keyAgreementPublicKey: identity.localKeyAgreementPublicKey, mode: .friend,
            firstAcceptedAt: Date(timeIntervalSince1970: 1_700_000_000),
            lastSeenAt: Date(timeIntervalSince1970: 1_700_000_000))
    }

    /// A verified-looking identity for `identity` that no slot of this hangout is committed to.
    func outsider(_ name: String, for identity: IdentityService) -> ProximityCoordinator.PeerIdentity {
        ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: name, signingPublicKey: identity.localSigningPublicKey,
            keyAgreementPublicKey: identity.localKeyAgreementPublicKey, fingerprint: identity.localFingerprint,
            rangingMode: .rssi, firstSeenAt: Date(timeIntervalSince1970: 1_800_000_000), capabilities: Self.sharing)
    }
}

/// Recipes and workouts over a hangout's own link: the exchange, the manager's hangout half, and the
/// capability that says a phone takes them.
@Suite(.serialized) @MainActor
struct HangoutShareTests {

    private typealias Manager = ProximityRecipeShareManager

    // MARK: Sending to a linked friend

    /// A linked person who advertises `shares` is reachable and is the FIRST row of the recipe list and of
    /// the workout list, a hangout row with a stable id; a recipe sent to that row reaches the hangout's
    /// send as `.recipeShare` for their fingerprint and ends in exactly one outcome, `sent`.
    @Test func aRecipeToALinkedFriendGoesOverTheHangout() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let people = rig.exchange.reachablePeople()
        #expect(people == [HangoutShareExchange.Person(fingerprint: sam.peer.fingerprint, displayName: sam.peer.displayName)])
        let blair = rig.browsed("Blair", features: [ProximityPairProfile.takesWorkoutsFeature])
        rig.shareRadio.onPeerDiscovered?(blair)

        // R2: bounded by the two lanes.
        for lane in [ProximityShareLane.recipe, .workout] {
            let rows = rig.manager.nearbyRecipients(for: lane)
            #expect(rows.map(\.id) == [Manager.hangoutRowID(for: sam.peer.fingerprint), blair.id], "the hangout first")
            #expect(rows.first.map(Manager.isHangoutRow) == true && rows.last.map(Manager.isHangoutRow) == false)
        }
        let row = try #require(rig.manager.nearbyRecipients.first)
        let person = try #require(people.first)
        #expect(row == Manager.hangoutRow(for: person))
        #expect(row.fingerprint == sam.peer.fingerprint && rig.manager.hangoutRows() == [row])
        #expect(row.features.contains(ProximityPairProfile.takesWorkoutsFeature), "a hangout row takes a workout")
        #expect(Manager.hangoutRowID(for: sam.peer.fingerprint.uppercased()) == row.id, "the same row every time it is read")
        #expect(rig.manager.nearbyRecipients(for: .recipe).first?.id == row.id)

        let payload = rig.recipePayload()
        rig.manager.sendRecipeShare(payload, to: row)
        #expect(rig.manager.engagedRecipientID == row.id && rig.manager.lastShareOutcome == nil)
        #expect(rig.manager.sendState == .sending(recipientName: row.displayName))
        await waitUntil { rig.manager.lastShareOutcome != nil }

        let outcome = try #require(rig.manager.lastShareOutcome)
        #expect(outcome.result == .sent && outcome.recipientID == row.id)
        #expect(outcome.recipientName == row.displayName && outcome.subject == "Oats")
        #expect(rig.sent.count == 1 && rig.sent.first?.type == .recipeShare)
        #expect(IdentityService.fingerprintsMatch(rig.sent.first?.fingerprint ?? "", sam.peer.fingerprint))
        #expect(rig.sent.first?.payload as? ProximityRecipeSharePayload == payload, "the body the radio would send")
        #expect(rig.manager.engagedRecipientID == nil && rig.manager.sendState == .idle)
        #expect(rig.shareRadio.dials.isEmpty && rig.shareRadio.sent.isEmpty, "nothing went over the recipe radio")
        // R2: bounded by twenty turns of the main actor.
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.manager.lastShareOutcome?.id == outcome.id, "exactly one outcome")
        let lines = rig.manager.diagnosticEvents.map(\.message)
        #expect(lines.contains("Sending Oats to \(row.displayName) over the hangout."))
        #expect(lines.contains("Sent Oats to \(row.displayName) over the hangout."))
    }

    /// The same for a workout: `.workoutShare`, under the name this phone shows for it.
    @Test func aWorkoutToALinkedFriendGoesOverTheHangout() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let row = try #require(rig.manager.nearbyRecipients(for: .workout).first)
        #expect(Manager.isHangoutRow(row) && row.id == Manager.hangoutRowID(for: sam.peer.fingerprint))

        let payload = try rig.workoutPayload()
        rig.manager.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: row)
        #expect(rig.manager.engagedRecipientID == row.id && rig.manager.sendLane == .workout)
        await waitUntil { rig.manager.lastShareOutcome != nil }

        let outcome = try #require(rig.manager.lastShareOutcome)
        #expect(outcome.result == .sent && outcome.recipientID == row.id && outcome.subject == "Push day")
        #expect(rig.sent.count == 1 && rig.sent.first?.type == .workoutShare)
        #expect(IdentityService.fingerprintsMatch(rig.sent.first?.fingerprint ?? "", sam.peer.fingerprint))
        #expect(rig.sent.first?.payload as? ProximityWorkoutSharePayload == payload)
        #expect(rig.manager.engagedRecipientID == nil && rig.shareRadio.dials.isEmpty)
        // R2: bounded by twenty turns of the main actor.
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.manager.lastShareOutcome?.id == outcome.id, "exactly one outcome")
    }

    /// A share after a hangout one, over the radio, reads the radio's outcome again; and a second hangout
    /// share while one is on its way is ignored.
    @Test func oneShareAtATimeAndTheOutcomeFollowsTheRoute() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        try await rig.link("Sam")
        let row = try #require(rig.manager.hangoutRows().first)
        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        await waitUntil { rig.manager.lastShareOutcome != nil }
        // R2: bounded by twenty turns of the main actor.
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.sent.count == 1, "the second tap while the first is on its way sends nothing")
        #expect(rig.manager.lastShareOutcome?.result == .sent)

        let gone = ProximityPairPeer(id: UUID(), displayName: "Blair", fingerprint: nil)
        rig.manager.sendRecipeShare(rig.recipePayload(), to: gone)
        #expect(rig.manager.lastShareOutcome?.recipientID == gone.id, "the radio's outcome, not the hangout's last")
        #expect(rig.manager.lastShareOutcome?.result == .notSent(.recipientUnavailable))
    }

    // MARK: When it cannot go

    /// A person who left the hangout since the list was drawn ends the share at once as
    /// `recipientUnavailable`, and so does a decoy begun since; nothing is handed to the link.
    @Test func aPersonWhoLeftEndsTheShareAsUnavailable() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let row = try #require(rig.manager.hangoutRows().first)
        rig.unlink(sam)
        #expect(rig.exchange.reachablePeople().isEmpty && rig.manager.hangoutRows().isEmpty)
        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        let outcome = try #require(rig.manager.lastShareOutcome)
        #expect(outcome.result == .notSent(.recipientUnavailable) && outcome.recipientID == row.id && outcome.subject == "Oats")
        #expect(rig.sent.isEmpty && rig.manager.engagedRecipientID == nil)
        #expect(rig.manager.diagnosticEvents.last?.message == "Share over the hangout failed: \(row.displayName) is no longer linked.")

        let rae = try await rig.link("Rae")
        let raesRow = Manager.hangoutRow(for: HangoutShareExchange.Person(
            fingerprint: rae.peer.fingerprint, displayName: rae.peer.displayName))
        rig.enabled = false
        #expect(rig.manager.hangoutRows().isEmpty, "a decoy lists nobody from the hangout")
        rig.manager.sendWorkoutShare(try rig.workoutPayload(), title: "Push day", exerciseCount: 2, to: raesRow)
        #expect(rig.manager.lastShareOutcome?.result == .notSent(.recipientUnavailable))
        #expect(rig.manager.lastShareOutcome?.recipientID == raesRow.id && rig.sent.isEmpty)
        let handedOver = await rig.exchange.send(.recipeShare, rig.recipePayload(), to: rae.peer.fingerprint)
        #expect(!handedOver, "and the exchange sends nothing in a decoy")
    }

    /// A hand-over the link refuses ends the share as `sendIncomplete`; so does a person who leaves between
    /// the tap and the hand-over, for whom the link is never asked.
    @Test func aFailedHandOverEndsTheShareAsIncomplete() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let row = try #require(rig.manager.hangoutRows().first)
        rig.handsOver = false
        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        await waitUntil { rig.manager.lastShareOutcome != nil }
        #expect(rig.manager.lastShareOutcome?.result == .notSent(.sendIncomplete))
        #expect(rig.manager.lastShareOutcome?.recipientID == row.id && rig.sent.count == 1)
        #expect(rig.manager.engagedRecipientID == nil)
        #expect(rig.manager.diagnosticEvents.last?.message == "Share over the hangout failed while sending to \(row.displayName).")

        rig.handsOver = true
        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        #expect(rig.manager.lastShareOutcome == nil, "the previous outcome is cleared when a share begins")
        rig.unlink(sam)
        await waitUntil { rig.manager.lastShareOutcome != nil }
        #expect(rig.manager.lastShareOutcome?.result == .notSent(.sendIncomplete))
        #expect(rig.sent.count == 1, "a person out of reach is never handed anything")
    }

    /// The exchange sends only the two share types, only to a reachable person, and the person's switch
    /// (which is about receiving) never stops a send.
    @Test func theExchangeSendsOnlySharesToReachablePeople() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let stranger = try rig.person()
        let anotherType = await rig.exchange.send(.roadTrip, rig.recipePayload(), to: sam.peer.fingerprint)
        let toAStranger = await rig.exchange.send(.recipeShare, rig.recipePayload(), to: stranger.localFingerprint)
        #expect(!anotherType && !toAStranger)
        #expect(rig.sent.isEmpty)
        rig.takesShares = false
        #expect(rig.exchange.reachablePeople().count == 1, "the switch is about receiving unasked")
        let workout = try rig.workoutPayload()
        let toSam = await rig.exchange.send(.workoutShare, workout, to: sam.peer.fingerprint.uppercased())
        #expect(toSam)
        #expect(rig.sent.count == 1 && rig.sent.first?.type == .workoutShare)
    }

    // MARK: An older Fernlet

    /// A linked person whose build does not advertise `shares` (a list without it, or a legacy
    /// introduction with no list) is not reachable and gets no hangout row: they keep the radio's route,
    /// so their radio row stays listed for a recipe.
    @Test func anOlderFernletGetsNoHangoutRowAndKeepsTheRadios() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let old = try await rig.link("Old", capabilities: HangoutShareRig.older)
        let legacy = try await rig.link("Legacy", capabilities: nil)
        #expect(rig.features.mesh.slots.count == 2, "both are linked")
        #expect(rig.exchange.reachablePeople().isEmpty && rig.manager.hangoutRows().isEmpty)
        let toOld = await rig.exchange.send(.recipeShare, rig.recipePayload(), to: old.peer.fingerprint)
        #expect(!toOld, "the exchange hands nothing to a phone that would not read it")

        let radioRow = rig.browsed("Old's phone")
        rig.shareRadio.onPeerDiscovered?(radioRow)
        #expect(rig.manager.nearbyRecipients(for: .recipe).map(\.id) == [radioRow.id], "the radio's row stays")
        #expect(rig.manager.nearbyRecipients(for: .workout).isEmpty, "and takes no workout: its record has no flag")
        let verified = ProximityPairPeer(id: radioRow.id, displayName: "Old", fingerprint: old.peer.fingerprint)
        #expect(!rig.manager.isHangoutPerson(verified, among: rig.exchange.reachablePeople()),
                "even verified as Old, the radio row is their only row")
        #expect(!rig.manager.isHangoutPerson(
            ProximityPairPeer(id: UUID(), displayName: "Legacy", fingerprint: legacy.peer.fingerprint),
            among: rig.exchange.reachablePeople()))

        let rae = try await rig.link("Rae")
        #expect(rig.exchange.reachablePeople().map(\.fingerprint) == [rae.peer.fingerprint], "only the one who takes shares")
    }

    // MARK: Nobody twice

    /// (a) A radio row whose pairing verified a linked person's fingerprint is that person: left out.
    /// Driven on `isHangoutPerson` with hand-built rows, because a radio row gets its fingerprint only from
    /// a pairing over a real channel.
    @Test func aRadioRowWithALinkedPersonsFingerprintIsLeftOut() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let linked = rig.exchange.reachablePeople()
        let samsRadioRow = ProximityPairPeer(
            id: UUID(), displayName: "Sam's phone", fingerprint: sam.peer.fingerprint.uppercased(),
            features: [ProximityPairProfile.takesWorkoutsFeature])
        #expect(rig.manager.isHangoutPerson(samsRadioRow, among: linked))
        let other = IdentityService.fingerprint(of: Data(repeating: 7, count: 32))
        #expect(!rig.manager.isHangoutPerson(
            ProximityPairPeer(id: UUID(), displayName: "Blair", fingerprint: other), among: linked))
        #expect(!rig.manager.isHangoutPerson(
            ProximityPairPeer(id: UUID(), displayName: "Unverified", fingerprint: nil), among: linked))
        #expect(!rig.manager.isHangoutPerson(samsRadioRow, among: []), "with nobody linked, every radio row stays")
        // A fingerprint cut short matches nobody: only the canonical sixteen characters do.
        #expect(!rig.manager.isHangoutPerson(
            ProximityPairPeer(id: UUID(), displayName: "Short", fingerprint: String(sam.peer.fingerprint.prefix(8))),
            among: linked))
    }

    /// (b) and (d) A browsed record carrying a friend tag that belongs to a linked friend (this epoch's or
    /// the one before) is that friend: left out of both lists while they are linked, back when they leave.
    /// A stranger's record stays throughout.
    @Test func aRadioRowCarryingALinkedFriendsTagIsLeftOut() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let epoch = IdentityService.presenceEpoch(at: now)
        rig.manager.applyNameDisclosure(
            toEveryone: false, friends: [rig.record(named: "Sam", for: sam.identity)], identity: rig.local, at: now)
        let tag = try sam.identity.recipeFriendTag(for: rig.local.localKeyAgreementPublicKey, epoch: epoch)
            .base64EncodedString()
        let lateTag = try sam.identity.recipeFriendTag(for: rig.local.localKeyAgreementPublicKey, epoch: epoch - 1)
            .base64EncodedString()
        #expect(rig.manager.friendFingerprintsByTag[tag].map {
            IdentityService.fingerprintsMatch($0, sam.peer.fingerprint)
        } == true, "the tag names the friend's fingerprint")
        #expect(rig.manager.friendFingerprintsByTag[lateTag] != nil, "and so does the epoch before's")

        let flag: Set<String> = [ProximityPairProfile.takesWorkoutsFeature]
        let samsRadio = rig.browsed("", features: flag, friendTags: [tag])
        let samsLateRadio = rig.browsed("", features: flag, friendTags: [lateTag, "AAAAAAAAAAA="])
        let stranger = rig.browsed("Stranger", features: flag, friendTags: ["AAAAAAAAAAA="])
        rig.shareRadio.onPeerDiscovered?(samsRadio)
        rig.shareRadio.onPeerDiscovered?(samsLateRadio)
        rig.shareRadio.onPeerDiscovered?(stranger)
        #expect(rig.manager.pairSession.nearbyPeers.count == 3, "the radio browsed all three")
        #expect(rig.manager.pairSession.nearbyPeers.first { $0.id == samsRadio.id }?.friendTags == [tag])

        let hangoutID = Manager.hangoutRowID(for: sam.peer.fingerprint)
        // R2: bounded by the two lanes.
        for lane in [ProximityShareLane.recipe, .workout] {
            #expect(rig.manager.nearbyRecipients(for: lane).map(\.id) == [hangoutID, stranger.id],
                    "Sam once, from the hangout; the stranger stays")
        }

        rig.unlink(sam)
        #expect(Set(rig.manager.nearbyRecipients(for: .recipe).map(\.id)) == [samsRadio.id, samsLateRadio.id, stranger.id],
                "with Sam out of the hangout the radio's rows are their only ones")
        #expect(!rig.manager.nearbyRecipients(for: .recipe).contains(where: Manager.isHangoutRow))
    }

    /// (c) The same person linked in two slots is one reachable person and one row.
    @Test func onePersonInTwoSlotsIsListedOnce() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        try await rig.link("Sam", as: sam.identity)
        let rae = try await rig.link("Rae")
        #expect(rig.features.mesh.slots.count == 3)
        #expect(rig.exchange.reachablePeople().map(\.fingerprint) == [sam.peer.fingerprint, rae.peer.fingerprint],
                "each person once, in the mesh's slot order")
        let rows = rig.manager.nearbyRecipients(for: .recipe)
        #expect(rows.count == 2 && Set(rows.map(\.id)).count == 2 && rows.allSatisfy(Manager.isHangoutRow))
    }

    // MARK: Refusals on receive

    /// What is not a share this phone can review is refused, from a linked person too, and nothing waits:
    /// an oversized body of either kind (before any decoding), malformed JSON, a wrong format or version,
    /// and a workout packet the app refuses. A good one after them lands, so the door was open.
    @Test func oversizedAndMalformedSharesAreRefused() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        func receive(_ type: PayloadType, _ body: Data) {
            rig.exchange.receive(type, senderName: "Sam", plaintext: body, from: sam.peer)
        }
        receive(.recipeShare, Data(count: ProximityRecipeSharePayload.maxWireBytes + 1))
        #expect(rig.manager.diagnosticEvents.last?.message == "Dropped an oversized recipe share from Sam.")
        receive(.workoutShare, Data(count: ProximityWorkoutSharePayload.maxWireBytes + 1))
        #expect(rig.manager.diagnosticEvents.last?.message == "Dropped an oversized workout share from Sam.")
        // A recipe body at a workout's bound is far over it: each kind is held to its own.
        receive(.workoutShare, try JSONEncoder().encode(rig.recipePayload(image: Data(count: 64 * 1024))))
        #expect(rig.manager.diagnosticEvents.last?.message == "Dropped an oversized workout share from Sam.")

        receive(.recipeShare, Data("{]".utf8))
        receive(.workoutShare, Data("{]".utf8))
        receive(.recipeShare, Data())
        var recipe = rig.recipePayload()
        recipe.version = 2
        receive(.recipeShare, try JSONEncoder().encode(recipe))
        recipe.version = 1
        recipe.format = "fernlet.proximity.workout"
        receive(.recipeShare, try JSONEncoder().encode(recipe))
        var workout = try rig.workoutPayload()
        workout.version = 2
        receive(.workoutShare, try JSONEncoder().encode(workout))
        workout.version = 1
        workout.format = "fernlet.proximity.recipe"
        receive(.workoutShare, try JSONEncoder().encode(workout))
        // Each kind's body under the other's token is not that kind.
        receive(.workoutShare, try JSONEncoder().encode(rig.recipePayload()))
        receive(.recipeShare, try JSONEncoder().encode(rig.workoutPayload()))
        // A packet the app refuses: not a workout at all, and one over a card's size.
        receive(.workoutShare, try JSONEncoder().encode(ProximityWorkoutSharePayload(packetData: Data("no".utf8))))
        receive(.workoutShare, try JSONEncoder().encode(
            ProximityWorkoutSharePayload(packetData: Data(count: ProximityWorkoutSharePayload.maxPacketBytes + 1))))
        #expect(rig.manager.diagnosticEvents.last?.message == "Dropped a workout share this Fernlet can't read from Sam.")
        #expect(rig.manager.pendingRecipeShares.isEmpty && rig.manager.pendingWorkoutShares.isEmpty)

        receive(.recipeShare, try JSONEncoder().encode(rig.recipePayload()))
        #expect(rig.manager.pendingRecipeShares.count == 1, "none of the refusals spent Sam's three seconds")
    }

    /// An untrusted share is refused before the manager sees it, and nothing waits or is said: a blocked
    /// sender, a sender who is the peer of no slot, an impostor of a linked fingerprint under another key,
    /// a person who has left, a decoy, and the nearby-shares switch off.
    @Test func untrustedSharesAreRefused() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let rae = try await rig.link("Rae")
        let gone = try await rig.link("Gone")
        let recipe = try JSONEncoder().encode(rig.recipePayload())
        let workout = try JSONEncoder().encode(rig.workoutPayload())
        func nothingWaits(_ why: Comment) {
            #expect(rig.manager.pendingRecipeShares.isEmpty && rig.manager.pendingWorkoutShares.isEmpty, why)
            #expect(rig.manager.diagnosticEvents.isEmpty, why)
        }
        func receive(from peer: ProximityCoordinator.PeerIdentity) {
            rig.exchange.receive(.recipeShare, senderName: peer.displayName, plaintext: recipe, from: peer)
            rig.exchange.receive(.workoutShare, senderName: peer.displayName, plaintext: workout, from: peer)
        }

        rig.store.proximityTrustVault.block(signingPublicKey: rae.peer.signingPublicKey)
        #expect(rig.store.isBlockedFingerprint(rae.peer.fingerprint))
        receive(from: rae.peer)
        nothingWaits("a blocked sender, though linked")
        #expect(rig.exchange.reachablePeople().map(\.fingerprint) == [sam.peer.fingerprint, gone.peer.fingerprint],
                "and a blocked person is not offered a share either")

        receive(from: rig.outsider("Outsider", for: try rig.person()))
        nothingWaits("a sender who is the peer of no committed slot")

        let other = try rig.person()
        let impostor = ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: "Sam", signingPublicKey: other.localSigningPublicKey,
            keyAgreementPublicKey: other.localKeyAgreementPublicKey, fingerprint: sam.peer.fingerprint,
            rangingMode: .rssi, firstSeenAt: Date(), capabilities: HangoutShareRig.sharing)
        receive(from: impostor)
        nothingWaits("a linked fingerprint under a key the slot never verified")

        rig.unlink(gone)
        receive(from: gone.peer)
        nothingWaits("a person who has left the hangout")

        rig.enabled = false
        receive(from: sam.peer)
        nothingWaits("in a decoy")
        rig.enabled = true

        rig.takesShares = false
        receive(from: sam.peer)
        nothingWaits("with the nearby-shares switch off")
        rig.takesShares = true

        rig.exchange.receive(.roadTrip, senderName: "Sam", plaintext: recipe, from: sam.peer)
        nothingWaits("another payload under this door is not a share")

        receive(from: sam.peer)
        #expect(rig.manager.pendingRecipeShares.count == 1, "Sam, linked and unblocked, with both gates open")
    }

    /// An exchange nobody wired takes nothing and reaches nobody: both gates read nil as no.
    @Test func anUnwiredExchangeTakesAndReachesNothing() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        rig.exchange.isEnabledProvider = nil
        #expect(rig.exchange.reachablePeople().isEmpty && !rig.exchange.takesShares)
        rig.exchange.receive(.recipeShare, senderName: "Sam", plaintext: try JSONEncoder().encode(rig.recipePayload()), from: sam.peer)
        rig.exchange.isEnabledProvider = { true }
        rig.exchange.takesSharesProvider = nil
        #expect(!rig.exchange.takesShares)
        rig.exchange.receive(.recipeShare, senderName: "Sam", plaintext: try JSONEncoder().encode(rig.recipePayload()), from: sam.peer)
        #expect(rig.manager.pendingRecipeShares.isEmpty)
    }

    // MARK: What arrives

    /// A well-formed recipe from a linked person waits with the recipes under their verified fingerprint,
    /// and a workout with the workouts; a share whose envelope signed no name is filed under the name they
    /// are linked by.
    @Test func aLinkedPersonsSharesWaitForReview() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let rae = try await rig.link("Rae")
        let recipe = rig.recipePayload()
        rig.exchange.receive(.recipeShare, senderName: "Sam", plaintext: try JSONEncoder().encode(recipe), from: sam.peer)
        let waitingRecipe = try #require(rig.manager.pendingRecipeShares.first)
        #expect(waitingRecipe.id == recipe.id && waitingRecipe.payload.recipe.title == "Oats")
        #expect(waitingRecipe.senderDisplayName == "Sam" && waitingRecipe.senderFingerprint == sam.peer.fingerprint)
        #expect(rig.manager.diagnosticEvents.last?.message == "Received recipe share from Sam.")

        let workout = try rig.workoutPayload()
        rig.exchange.receive(.workoutShare, senderName: "", plaintext: try workout.wireData(), from: rae.peer)
        let waitingWorkout = try #require(rig.manager.pendingWorkoutShares.first)
        #expect(waitingWorkout.id == workout.id && waitingWorkout.senderFingerprint == rae.peer.fingerprint)
        #expect(waitingWorkout.senderDisplayName == ProximityDisplayName.peerDisplayName(rae.peer.displayName, in: .fernlet),
                "an unsigned name falls back to the linked one")
        #expect(FernletStore.sharedWorkoutPacket(in: waitingWorkout) != nil, "the review sheet can open it")
        #expect(rig.manager.pendingRecipeShares.count == 1 && rig.manager.pendingWorkoutShares.count == 1)
    }

    /// The radio's own rules, in the radio's own queue: a second share from the same person inside three
    /// seconds is rate-limited whichever kind it is, and with eight recipes waiting (seven of them from the
    /// radio) a ninth over the hangout is refused; the workouts' queue is its own.
    @Test func theRadiosRateLimitAndQueueCapHoldOverTheHangout() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let rae = try await rig.link("Rae")
        func recipe() throws -> Data { try JSONEncoder().encode(rig.recipePayload()) }
        rig.exchange.receive(.recipeShare, senderName: "Sam", plaintext: try recipe(), from: sam.peer)
        rig.exchange.receive(.recipeShare, senderName: "Sam", plaintext: try recipe(), from: sam.peer)
        #expect(rig.manager.pendingRecipeShares.count == 1)
        #expect(rig.manager.diagnosticEvents.last?.message == "Rate-limited recipe share from Sam.")
        rig.exchange.receive(.workoutShare, senderName: "Sam", plaintext: try rig.workoutPayload().wireData(), from: sam.peer)
        #expect(rig.manager.pendingWorkoutShares.isEmpty)
        #expect(rig.manager.diagnosticEvents.last?.message == "Rate-limited workout share from Sam.")

        // R2: bounded by the seven that fill the queue.
        for index in 0..<7 {
            rig.manager.receive(.recipeShare, senderName: "Radio \(index)", plaintext: try recipe(), from: nil)
        }
        #expect(rig.manager.pendingRecipeShares.count == 8, "one from the hangout and seven from the radio, one queue")
        rig.exchange.receive(.recipeShare, senderName: "Rae", plaintext: try recipe(), from: rae.peer)
        #expect(rig.manager.pendingRecipeShares.count == 8)
        #expect(rig.manager.diagnosticEvents.last?.message == "Dropped recipe share from Rae: queue full.")
        rig.exchange.receive(.workoutShare, senderName: "Rae", plaintext: try rig.workoutPayload().wireData(), from: rae.peer)
        #expect(rig.manager.pendingWorkoutShares.map(\.senderFingerprint) == [rae.peer.fingerprint],
                "a refused share spent none of Rae's three seconds, and the workouts' queue had room")
    }

    // MARK: The capability

    /// `shares` is advertised last and only while this phone would take a share (no decoy, the switch on);
    /// `household` keeps its place either way, and no other token moves.
    @Test func sharesIsAdvertisedLastOnlyWithBothGatesOpen() throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let (household, shares) = (ProximityCapability.household.rawValue, ProximityCapability.shares.rawValue)
        #expect(shares == "shares" && ProximityCapability.allCases.last == .shares, "declared last")
        let open = rig.features.capabilities.localCapabilities()
        #expect(open.last == shares && open.dropLast().last == household)
        #expect(open.filter { $0 == shares }.count == 1)
        #expect(rig.features.mesh.localCapabilitiesProvider?() == open, "what the mesh signs into an introduction")

        rig.takesShares = false
        let switchedOff = rig.features.capabilities.localCapabilities()
        #expect(switchedOff == Array(open.dropLast()), "only the last token goes")
        #expect(switchedOff.last == household)

        rig.takesShares = true
        rig.enabled = false
        #expect(rig.features.capabilities.localCapabilities() == switchedOff, "a decoy advertises none")
        rig.takesShares = false
        #expect(rig.features.capabilities.localCapabilities() == switchedOff)

        rig.enabled = true
        rig.takesShares = true
        #expect(rig.features.capabilities.localCapabilities() == open)
    }

    // MARK: One envelope

    /// One envelope is enough. A recipe's body is at most 1 MiB with its picture
    /// (`ProximityRecipeSharePayload.maxWireBytes`): base64'd into the envelope it is under 1.4 MiB, and
    /// sealed and base64'd again under 2 MiB, against the mesh's 16 MiB ceiling for one whole signed
    /// frame. So a recipe with the largest picture it may carry fits, with no chunking. What does not fit
    /// the other phone's size gate is not sent at all: the mesh's encoder escapes each `/`, so a workout
    /// packet of nothing but slashes at the very top of its bound fits the radio's send and not this one.
    @Test func theLargestRecipeFitsOneEnvelope() async throws {
        // A picture at its cap whose bytes cycle through every value, as a JPEG's roughly do.
        let picture = Data((0..<ProximityRecipeSharePayload.maxImageBytes).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) })
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let largest = rig.recipePayload(image: picture)
        let encoded = try JSONEncoder().encode(largest).count
        #expect(encoded > ProximityRecipeSharePayload.maxImageBytes && encoded <= ProximityRecipeSharePayload.maxWireBytes)
        #expect(Manager.fitsOneHangoutEnvelope(largest, type: .recipeShare))
        let onceBase64d = (ProximityRecipeSharePayload.maxWireBytes + 2) / 3 * 4
        #expect(((onceBase64d + 2) / 3 * 4) < 2 * 1024 * 1024, "the bound, base64'd twice, is under 2 MiB")
        #expect(!Manager.fitsOneHangoutEnvelope(
            rig.recipePayload(image: Data(count: 2 * ProximityRecipeSharePayload.maxImageBytes)), type: .recipeShare))
        #expect(Manager.fitsOneHangoutEnvelope(try rig.workoutPayload(), type: .workoutShare))

        let slashes = ProximityWorkoutSharePayload(
            packetData: Data(repeating: 0xFF, count: ProximityWorkoutSharePayload.maxPacketBytes))
        #expect(try slashes.wireData().count <= ProximityWorkoutSharePayload.maxWireBytes, "the radio's send takes it")
        #expect(!Manager.fitsOneHangoutEnvelope(slashes, type: .workoutShare))
        try await rig.link("Sam")
        let row = try #require(rig.manager.hangoutRows().first)
        rig.manager.sendWorkoutShare(slashes, title: "Push day", exerciseCount: 1, to: row)
        #expect(rig.manager.lastShareOutcome?.result == .notSent(.interrupted), "not sent, and said so at once")
        #expect(rig.sent.isEmpty && rig.manager.engagedRecipientID == nil)
    }

    // MARK: A wipe

    /// Delete everything drops the hangout share's outcome, what waits, and the tags that name a friend's
    /// fingerprint; a share already handed to the link is not recalled, and its ending is never published.
    @Test func aWipeDropsTheHangoutOutcome() async throws {
        let rig = try HangoutShareRig()
        defer { rig.cleanUp() }
        let sam = try await rig.link("Sam")
        let row = try #require(rig.manager.hangoutRows().first)
        rig.manager.applyNameDisclosure(
            toEveryone: false, friends: [rig.record(named: "Sam", for: sam.identity)], identity: rig.local,
            at: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(!rig.manager.friendFingerprintsByTag.isEmpty)
        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        await waitUntil { rig.manager.lastShareOutcome != nil }
        #expect(rig.manager.lastShareOutcome?.result == .sent)
        rig.exchange.receive(.recipeShare, senderName: "Sam", plaintext: try JSONEncoder().encode(rig.recipePayload()), from: sam.peer)
        #expect(rig.manager.pendingRecipeShares.count == 1)

        try rig.manager.wipeIdentityForDeleteAll()
        #expect(rig.manager.lastShareOutcome == nil && rig.manager.engagedRecipientID == nil)
        #expect(rig.manager.pendingRecipeShares.isEmpty && rig.manager.friendFingerprintsByTag.isEmpty)

        rig.manager.sendRecipeShare(rig.recipePayload(), to: row)
        #expect(rig.manager.engagedRecipientID == row.id)
        rig.manager.forgetHangoutSends()
        #expect(rig.manager.engagedRecipientID == nil && rig.manager.sendState == .idle)
        await waitUntil { rig.sent.count == 2 }
        // R2: bounded by twenty turns of the main actor.
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.sent.count == 2, "the share already begun still went")
        #expect(rig.manager.lastShareOutcome == nil, "and its ending is not published after the wipe")
    }

    // MARK: The app's wiring

    /// The app's own composition: both handlers are on its mesh, its exchange hands a share to its one
    /// manager and is the link that manager lists from, and a decoy or the nearby-shares switch closes it.
    @Test func theStoreWiresItsExchangeToItsOneManager() throws {
        let store = makeTestStore()
        let exchange = store.meshFeatures.shares
        #expect(store.meshNetworkManager.hasPayloadHandlerForTesting(forToken: PayloadType.recipeShare.rawValue))
        #expect(store.meshNetworkManager.hasPayloadHandlerForTesting(forToken: PayloadType.workoutShare.rawValue))
        #expect(store.recipeShareManager.hangoutShares === exchange)
        #expect(exchange.onShare != nil && exchange.sendForTesting == nil)
        #expect(store.recipeShareManager.hangoutRows().isEmpty, "no hangout, nobody listed")

        store.settings.allowNearbyRecipeShares = true
        #expect(exchange.takesShares)
        #expect(store.meshFeatures.capabilities.localCapabilities().last == ProximityCapability.shares.rawValue)
        store.settings.allowNearbyRecipeShares = false
        #expect(!exchange.takesShares, "the person's switch")
        #expect(store.meshFeatures.capabilities.localCapabilities().last == ProximityCapability.household.rawValue)
        store.settings.allowNearbyRecipeShares = true
        store.duressSessionActive = true
        #expect(!exchange.takesShares && exchange.reachablePeople().isEmpty, "never in a decoy")
        #expect(store.meshFeatures.capabilities.localCapabilities().last == ProximityCapability.household.rawValue)
        store.duressSessionActive = false
        #expect(exchange.takesShares)
    }
}
