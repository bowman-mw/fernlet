//
//  ProximityWorkoutShareTests.swift
//  FernletTests
//
//  Finished workouts to someone nearby (2026-12-12), on the recipe radio since 2026-12-17: for five days a
//  workout had a manager, a radio row and a namespace of its own; now the ONE share manager
//  (`ProximityRecipeShareManager`) takes recipes and workouts on the ONE recipe radio, whose record lists the
//  feature `workout`, and a workout is offered only to a phone whose record lists it.
//
//  What the cells hold:
//    - the recipe profile lists the feature `workout` and nothing else, the record on the air carries it,
//      and the retired row (`_fernlet-workout._udp`) is in none of Fernlet's radios nor in Info.plist;
//    - one manager takes both: a recipe envelope waits with the recipes, a workout envelope with the
//      workouts, any other payload is ignored unread, and a sender's three seconds count across both;
//    - a workout's inbound rules: size before any decoding, then format, version, packet size and the app's
//      own check; one share per sender every three seconds, eight waiting, the same payload replaces itself;
//    - workouts are hidden from a phone without the flag: its row is in the recipe list and not in the
//      workout list, and a workout sent to it anyway goes nowhere;
//    - an older phone's recipe still works both ways: a recipe to a row with no features is dialled through
//      the pair session as it always was, and a recipe from such a phone waits for review;
//    - the one radio comes up and goes down with the manager, and a wipe leaves nothing waiting;
//    - nothing a workout share says names a recipe, and the sheet builds no payload the other phone refuses;
//    - the app's own manager (`store.recipeShareManager`) reads a shared-workout packet.
//
//  The hangout's half (a share to a person linked in a hangout goes over its link) is in
//  `HangoutShareTests`. The run policy's half is in `ProximityRunSeamsTests`; the payload token's and the
//  Bonjour type's are in their goldens and walls.
//

@testable import ProximityKit
@testable import FernletSocial
import FernletConnections
import FernletDomainModel
import FernletExchange
import FernletFoundation
import Foundation
import Testing
@testable import Fernlet

/// A host the share manager can be built over, with a vault of its own.
private final class WorkoutShareTestHost: ProximityHost {
    var proximityDisplayName: String { "Tester" }
    let vault = ProximityTrustVault()
    let proximityNamespace = ProximityNamespace.fernlet
    let proximityInstallBinding: any ProximityInstallBinding = FernletDeviceBindingAdapter()
    func makeProximityTrustPolicy() -> any ProximityTrustPolicy { FriendSessionTrustPolicy(vault: vault) }
    func isBlockedFingerprint(_ fingerprint: String) -> Bool { vault.isBlockedFingerprint(fingerprint) }
    func blockProximityPeer(signingPublicKey: Data) { vault.block(signingPublicKey: signingPublicKey) }
}

@MainActor
@Suite(.serialized)
struct ProximityWorkoutShareTests {

    // MARK: Fixtures

    /// The one share manager over the in-memory radio and a keychain service of its own.
    private struct Rig {
        let host: WorkoutShareTestHost
        let radio: FakeRecipeShareRadioSession
        let manager: ProximityRecipeShareManager
        let service: String
    }

    /// The manager built as the app builds it: a pair session under the recipe profile on the host's
    /// namespace, and the app's answer to "is this packet a workout".
    private func makeRig(accepting: @escaping @MainActor (Data) -> Bool = { FernletStore.isSharedWorkoutPacket($0) }) -> Rig {
        let service = "com.fernlet.test.workout-share.\(UUID().uuidString)"
        let host = WorkoutShareTestHost()
        let radio = FakeRecipeShareRadioSession()
        let session = ProximityPairSession(
            host: host, profile: .recipeShare(in: host.proximityNamespace), makeRadio: { radio },
            identity: IdentityService(namespace: .fernlet, keychainService: service))
        let manager = ProximityRecipeShareManager(pairSession: session, acceptsWorkoutPacket: accepting)
        return Rig(host: host, radio: radio, manager: manager, service: service)
    }

    private func packet(lines: [String] = ["Bench press - 3 x 8", "Row - 3 x 10"], weights: Bool = false) throws -> WorkoutPlanExchangePacket {
        let plan = ExchangeWorkoutPlanBuilder.finishedPlan(id: UUID(), name: "Push day", isActivity: false, lines: lines)
        return try WorkoutPlanExchangePacket(
            plan: plan, weights: weights ? [ExchangeWorkoutWeight(line: 0, weight: 135, unit: .lb)] : nil)
    }

    private func wire(_ packet: WorkoutPlanExchangePacket) throws -> Data {
        try JSONEncoder().encode(ProximityWorkoutSharePayload(packetData: packet.encodedData()))
    }

    private func recipePayload() -> ProximityRecipeSharePayload {
        let date = Date(timeIntervalSince1970: 1_779_664_800)
        let recipe = RecipeDefinition(
            name: "Oats", servings: 1, ingredients: [], notes: "", source: "manual", createdAt: date, updatedAt: date)
        return RecipeShareCodec.proximityPayload(for: recipe, foodItems: [])
    }

    private func recipeWire() throws -> Data {
        try JSONEncoder().encode(recipePayload())
    }

    /// Hands `plaintext` to `manager` as a verified envelope from a sender of that name, through the door
    /// the pair session's pairings deliver by.
    private func deliver(
        _ plaintext: Data, as type: PayloadType = .workoutShare, from name: String = "Maya",
        peer: ProximityCoordinator.PeerIdentity? = nil, to manager: ProximityRecipeShareManager
    ) {
        let envelope = ProximityIdentityEnvelope(
            schemaVersion: ProximityIdentityEnvelope.currentSchemaVersion, envelopeID: UUID(),
            senderSigningPublicKey: Data(), senderKeyAgreementPublicKey: Data(), senderDisplayName: name,
            recipientFingerprint: nil, payloadType: type, payloadEncryption: .none,
            payloadSummary: PayloadSummary(title: "Share"), payload: plaintext, createdAt: Date(),
            expiresAt: nil, signature: Data())
        let coordinator = ProximityCoordinator(
            identity: IdentityService(keychainService: "test.workout.wire.\(UUID().uuidString)"),
            transport: MockMultipeerTransport(), ranging: MockRangingProvider(), inspector: nil,
            replayCache: ReplayCache(), displayName: "Local", timeoutSeconds: 0)
        manager.proximityCoordinator(coordinator, didReceive: envelope, plaintext: plaintext, from: peer)
    }

    /// A browsed record on the recipe radio, named in its TXT record as the QUIC radio names one, listing
    /// `features` under the key `f`. None is the record a Fernlet from before 2026-12-17 publishes.
    private func browsed(_ name: String, features: Set<String> = []) -> PeerHandle {
        PeerHandle(
            id: UUID(), displayHint: "",
            discoveryInfo: ProximityPairAdvertisement.publishedFields(
                from: ProximityPairAdvertisement.ownerFields(
                    mode: ProximityPairProfile.recipeShare(in: .fernlet).advertisementMode, name: name,
                    friendTags: [], features: features),
                sessionID: UUID().uuidString),
            advertisedFingerprint: nil, endpoint: PeerEndpointKey())
    }

    /// A verified sender with keys of its own, as a pairing's introduction leaves it.
    private func sender(_ name: String, key: UInt8) -> ProximityCoordinator.PeerIdentity {
        let signing = Data(repeating: key, count: 32)
        return ProximityCoordinator.PeerIdentity(
            id: UUID(), displayName: name, signingPublicKey: signing,
            keyAgreementPublicKey: Data(repeating: key &+ 1, count: 32),
            fingerprint: IdentityService.fingerprint(of: signing), rangingMode: .none,
            firstSeenAt: Date(timeIntervalSince1970: 1_800_000_000), capabilities: nil)
    }

    // MARK: One radio

    /// The recipe profile's frozen tokens, and the one feature it lists: `workout`, a token the record
    /// can carry. The record on the air carries it under `f`.
    @Test func theRecipeProfileListsWorkoutAndNothingElse() {
        let profile = ProximityPairProfile.recipeShare(in: .fernlet)
        #expect(profile == ProximityPairProfile(
            auditArea: "recipeShare", radio: ProximityNamespace.fernlet.family.radios.pair,
            advertisementMode: "recipe", advertisedFeatures: ["workout"], policy: .friendOnceVerified))
        #expect(ProximityPairProfile.takesWorkoutsFeature == "workout")
        #expect(profile.advertisedFeatures == [ProximityPairProfile.takesWorkoutsFeature], "one feature, no other")
        #expect(ProximityPairAdvertisement.arePublishable(features: profile.advertisedFeatures))
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        #expect(rig.manager.pairSession.profile == profile)
        #expect(rig.manager.discoveryInfoForTesting[ProximityPairAdvertisement.featuresKey] == "workout")
        #expect(rig.manager.discoveryInfoForTesting[ProximityPairAdvertisement.modeKey] == "recipe")
    }

    /// The radio row workouts had for five days is in none of Fernlet's radios and is no longer declared:
    /// nothing browses or advertises it.
    @Test func theRetiredWorkoutRowIsGone() throws {
        let radios = ProximityNamespace.fernlet.family.radios
        let rows = [radios.statedMesh, radios.presence, radios.pair]
        #expect(!rows.map(\.serviceType).contains("_fernlet-workout._udp"))
        #expect(!rows.map(\.alpn).contains("fernlet-workout-v1"))
        #expect(try !NoTrackingBoundaryTests.declaredBonjourServiceTypes().contains("_fernlet-workout._udp"),
                "a declared type nothing uses is a row App Review asks about")
        #expect(try NoTrackingBoundaryTests.declaredBonjourServiceTypes().contains(radios.pair.serviceType),
                "the recipe radio keeps its own row")
    }

    /// The one radio comes up and goes down with the manager, under the recipe mode, saying it takes a
    /// workout and no name.
    @Test func theOneRadioListensAndStops() {
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        rig.manager.apply(.foregroundOnly)
        #expect(rig.manager.isListening && rig.radio.isStarted)
        #expect(rig.radio.advertised.last?["mode"] == "recipe")
        #expect(rig.radio.advertised.last?["f"] == "workout")
        #expect(rig.radio.advertised.last?["name"] == nil, "no name on the air by default")
        rig.manager.apply(.stop)
        #expect(!rig.manager.isListening && !rig.radio.isStarted)
    }

    // MARK: What arrives

    /// One manager takes both: a recipe waits with the recipes and a workout with the workouts, any other
    /// payload is ignored unread, and a sender's three seconds count whichever of the two they sent.
    @Test func oneManagerTakesBothAndIgnoresTheRest() throws {
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        deliver(try recipeWire(), as: .recipeShare, from: "Maya", to: rig.manager)
        deliver(try wire(packet()), as: .workoutShare, from: "Sam", to: rig.manager)
        #expect(rig.manager.pendingRecipeShares.map(\.senderDisplayName) == ["Maya"])
        #expect(rig.manager.pendingRecipeShares.first?.payload.recipe.title == "Oats")
        #expect(rig.manager.pendingWorkoutShares.map(\.senderDisplayName) == ["Sam"])
        let lines = rig.manager.diagnosticEvents.count
        deliver(try recipeWire(), as: .roadTrip, from: "Rae", to: rig.manager)
        deliver(try wire(packet()), as: .friendState, from: "Rae", to: rig.manager)
        #expect(rig.manager.pendingRecipeShares.count == 1 && rig.manager.pendingWorkoutShares.count == 1)
        #expect(rig.manager.diagnosticEvents.count == lines, "another payload is not read, so nothing is said of it")
        deliver(try wire(packet()), as: .workoutShare, from: "Maya", to: rig.manager)
        #expect(rig.manager.pendingWorkoutShares.count == 1, "Maya's recipe was under three seconds ago")
        #expect(rig.manager.diagnosticEvents.last?.message == "Rate-limited workout share from Maya.")
    }

    /// Both packet versions arrive whole, and the payload around them says nothing of when.
    @Test func bothPacketVersionsArriveAndThePayloadHoldsNoDate() throws {
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        let (plain, weighted) = (try packet(), try packet(weights: true))
        #expect(plain.formatVersion == 1 && weighted.formatVersion == 2)
        deliver(try wire(plain), from: "Ma\u{200B}ya", to: rig.manager)
        deliver(try wire(weighted), from: "Sam", to: rig.manager)
        let waiting = rig.manager.pendingWorkoutShares
        #expect(waiting.map(\.senderDisplayName) == ["Sam", "Maya"])
        #expect(waiting.map(FernletStore.sharedWorkoutPacket(in:)) == [weighted, plain])

        let object = try #require(JSONSerialization.jsonObject(with: wire(weighted)) as? [String: Any])
        #expect(Set(object.keys) == ["format", "version", "id", "packetData"])
        #expect(object["format"] as? String == "fernlet.proximity.workout" && object["version"] as? Int == 1)
        let inside = String(decoding: try weighted.encodedData(), as: UTF8.self).lowercased()
        #expect(!inside.contains("daykey") && !inside.contains("date"))
    }

    /// Size first, before anything is decoded; then the format, the version and the app's own check.
    @Test func whatIsNotASharedWorkoutIsRefused() throws {
        var asked = 0
        let rig = makeRig { data in
            asked += 1
            return FernletStore.isSharedWorkoutPacket(data)
        }
        defer { KeychainItem.deleteAll(service: rig.service) }
        deliver(Data(count: ProximityWorkoutSharePayload.maxWireBytes + 1), to: rig.manager)
        #expect(rig.manager.diagnosticEvents.last?.message.contains("oversized") == true)
        deliver(Data("{]".utf8), from: "A", to: rig.manager)
        var wrong = ProximityWorkoutSharePayload(packetData: try packet().encodedData())
        wrong.version = 2
        deliver(try JSONEncoder().encode(wrong), from: "B", to: rig.manager)
        wrong.version = 1
        wrong.format = "fernlet.proximity.recipe"
        deliver(try JSONEncoder().encode(wrong), from: "C", to: rig.manager)
        let large = ProximityWorkoutSharePayload(packetData: Data(count: ProximityWorkoutSharePayload.maxPacketBytes + 1))
        deliver(try JSONEncoder().encode(large), from: "D", to: rig.manager)
        #expect(asked == 0, "none of those reach the packet reader")
        deliver(try JSONEncoder().encode(ProximityWorkoutSharePayload(packetData: Data("no".utf8))), from: "E", to: rig.manager)
        var trainer = try packet().plan
        trainer.coachDisplayName = "Coach Lee"
        deliver(try wire(WorkoutPlanExchangePacket(plan: trainer)), from: "F", to: rig.manager)
        #expect(asked == 2)
        #expect(rig.manager.pendingWorkoutShares.isEmpty, "a trainer's plan never arrives this way")
        #expect(rig.manager.pendingRecipeShares.isEmpty, "and a refused workout is never filed as a recipe")
        #expect(rig.manager.diagnosticEvents.last?.message == "Dropped a workout share this Fernlet can't read from F.")
    }

    /// A manager nobody told what a workout is refuses every packet: the module cannot read one itself.
    @Test func aManagerWithNoPacketReaderTakesNoWorkout() throws {
        let service = "com.fernlet.test.workout-share.\(UUID().uuidString)"
        defer { KeychainItem.deleteAll(service: service) }
        let host = WorkoutShareTestHost()
        let manager = ProximityRecipeShareManager(
            store: host, makeSession: { FakeRecipeShareRadioSession() },
            identity: IdentityService(namespace: .fernlet, keychainService: service))
        deliver(try wire(packet()), to: manager)
        #expect(manager.pendingWorkoutShares.isEmpty)
        deliver(try recipeWire(), as: .recipeShare, from: "Sam", to: manager)
        #expect(manager.pendingRecipeShares.count == 1, "recipes need no reader")
        manager.acceptsWorkoutPacket = { FernletStore.isSharedWorkoutPacket($0) }
        deliver(try wire(packet()), from: "Rae", to: manager)
        #expect(manager.pendingWorkoutShares.count == 1, "the reader is settable, as the store sets it")
    }

    /// The cap spelled in FernletSocial is FernletExchange's, and the largest packet fits the wire gate.
    @Test func theSizeCapsAgree() throws {
        #expect(ProximityWorkoutSharePayload.maxPacketBytes == ExchangeLimits.maxMessagePacketBytes)
        let largest = ProximityWorkoutSharePayload(packetData: Data(repeating: 0xFF, count: ProximityWorkoutSharePayload.maxPacketBytes))
        #expect(try largest.wireData().count <= ProximityWorkoutSharePayload.maxWireBytes)
        #expect(!FernletStore.isSharedWorkoutPacket(Data(count: ExchangeLimits.maxMessagePacketBytes + 1)))
    }

    /// One share per sender every three seconds and eight waiting, as for recipes; a payload that arrives
    /// again replaces itself.
    @Test func theRateLimitAndTheQueueCapHold() throws {
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        let first = try wire(packet())
        deliver(first, to: rig.manager)
        deliver(try wire(packet()), to: rig.manager)
        #expect(rig.manager.pendingWorkoutShares.count == 1, "the same sender again within three seconds")
        deliver(first, from: "Sam", to: rig.manager)
        #expect(rig.manager.pendingWorkoutShares.count == 1)
        // R2: bounded by one past the cap.
        for index in 0..<8 { deliver(try wire(packet()), from: "Sender \(index)", to: rig.manager) }
        #expect(rig.manager.pendingWorkoutShares.count == 8)
        #expect(rig.manager.diagnosticEvents.last?.message.contains("queue full") == true)
        let dropped = try #require(rig.manager.pendingWorkoutShares.first)
        rig.manager.dismissWorkoutShare(id: dropped.id)
        #expect(rig.manager.pendingWorkoutShares.count == 7)
    }

    // MARK: Who is offered a workout

    /// Two phones on the radio, one whose record lists `workout` and one from before 2026-12-17: the
    /// workout list holds only the first, the recipe list both, and a workout sent to the second anyway
    /// goes nowhere and says nothing.
    @Test func workoutsAreHiddenFromPhonesWithoutTheFlag() throws {
        let rig = makeRig()
        defer {
            rig.manager.stop()
            KeychainItem.deleteAll(service: rig.service)
        }
        rig.manager.markRunningForTesting()
        let (newer, older) = (browsed("Newer phone", features: ["workout"]), browsed("Older phone"))
        rig.radio.onPeerDiscovered?(newer)
        rig.radio.onPeerDiscovered?(older)
        #expect(rig.manager.nearbyRecipients(for: .workout).map(\.id) == [newer.id])
        #expect(rig.manager.nearbyRecipients(for: .recipe).map(\.displayName) == ["Newer phone", "Older phone"])
        #expect(rig.manager.nearbyRecipients == rig.manager.nearbyRecipients(for: .recipe))
        let rows = rig.manager.nearbyRecipients
        let newerRow = try #require(rows.first { $0.id == newer.id })
        let olderRow = try #require(rows.first { $0.id == older.id })
        #expect(newerRow.features == ["workout"] && olderRow.features.isEmpty)
        #expect(!ProximityRecipeShareManager.isHangoutRow(newerRow) && !ProximityRecipeShareManager.isHangoutRow(olderRow))

        let payload = ProximityWorkoutSharePayload(packetData: try packet().encodedData())
        rig.manager.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: olderRow)
        #expect(rig.radio.dials.isEmpty && rig.radio.sent.isEmpty, "nothing goes to a phone that would drop it unread")
        #expect(rig.manager.lastShareOutcome == nil && rig.manager.sendState == .idle)
        #expect(rig.manager.engagedRecipientID == nil && rig.manager.transferForTesting == nil)

        rig.manager.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: newerRow)
        #expect(rig.radio.dials.map { $0.peer.id } == [newer.id], "the phone that takes one is dialled")
        #expect(rig.manager.sendState == .connecting(recipientName: "Newer phone"))
        #expect(rig.manager.engagedRecipientID == newer.id)
    }

    /// A record that lists something else, or a value that is no feature token, is a phone that takes no
    /// workout: the flag is the exact token, never "has features".
    @Test func onlyTheExactTokenShowsAWorkoutRow() {
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        var loud = browsed("Loud", features: ["workout"])
        loud = PeerHandle(
            id: loud.id, displayHint: "",
            discoveryInfo: (loud.discoveryInfo ?? [:]).merging([ProximityPairAdvertisement.featuresKey: "Workout"]) { $1 },
            advertisedFingerprint: nil, endpoint: PeerEndpointKey())
        rig.radio.onPeerDiscovered?(browsed("Other", features: ["photos"]))
        rig.radio.onPeerDiscovered?(loud)
        rig.radio.onPeerDiscovered?(browsed("Both", features: ["photos", "workout"]))
        #expect(rig.manager.nearbyRecipients(for: .workout).map(\.displayName) == ["Both"])
        #expect(rig.manager.nearbyRecipients(for: .recipe).count == 3)
    }

    /// An older phone's recipe still works both ways. To it: a recipe to a row with no features is minted
    /// and dialled through the pair session exactly as before the record had features. From it: its recipe
    /// envelope waits for review under its verified fingerprint.
    @Test func anOlderPhonesRecipeStillWorksBothWays() throws {
        let rig = makeRig()
        defer {
            rig.manager.stop()
            KeychainItem.deleteAll(service: rig.service)
        }
        rig.manager.markRunningForTesting()
        let older = browsed("Older phone")
        #expect(older.discoveryInfo?[ProximityPairAdvertisement.featuresKey] == nil, "the record 0.3.0 wrote")
        rig.radio.onPeerDiscovered?(older)
        let row = try #require(rig.manager.nearbyRecipients.first)
        #expect(row.id == older.id && row.features.isEmpty)

        rig.manager.sendRecipeShare(recipePayload(), to: row)
        #expect(rig.radio.dials.map { $0.peer.id } == [older.id], "dialled on the recipe radio")
        #expect(rig.radio.dials.first?.helloSID == rig.radio.advertisedSessionID)
        #expect(rig.manager.sendState == .connecting(recipientName: "Older phone"))
        #expect(rig.manager.engagedRecipientID == older.id)
        #expect(rig.manager.transferForTesting != nil, "a share was minted")
        #expect(rig.manager.lastShareOutcome == nil, "and has not ended")
        #expect(rig.manager.diagnosticEvents.contains { $0.message == "Connecting to Older phone." })

        let them = sender("Older phone", key: 41)
        deliver(try recipeWire(), as: .recipeShare, from: "Older phone", peer: them, to: rig.manager)
        let waiting = try #require(rig.manager.pendingRecipeShares.first)
        #expect(waiting.senderDisplayName == "Older phone" && waiting.senderFingerprint == them.fingerprint)
        #expect(waiting.payload.recipe.title == "Oats")
        #expect(rig.manager.diagnosticEvents.last?.message == "Received recipe share from Older phone.")
    }

    // MARK: Sending, stopping and wiping

    /// A workout to a row that has gone ends in one outcome under the workout's name, and its sentences
    /// are a workout's.
    @Test func aWorkoutToARowThatIsGoneEndsInOneOutcome() throws {
        let rig = makeRig()
        defer {
            rig.manager.stop()
            KeychainItem.deleteAll(service: rig.service)
        }
        rig.manager.markRunningForTesting()
        let payload = ProximityWorkoutSharePayload(packetData: try packet().encodedData())
        let gone = ProximityPairPeer(
            id: UUID(), displayName: "Sam", fingerprint: nil, features: [ProximityPairProfile.takesWorkoutsFeature])
        rig.manager.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: gone)
        let outcome = try #require(rig.manager.lastShareOutcome)
        #expect(outcome.subject == "Push day" && outcome.recipientID == gone.id)
        #expect(outcome.result == .notSent(.recipientUnavailable))
        #expect(rig.manager.sendLane == .workout)
        #expect(rig.manager.diagnosticEvents.contains { $0.message == "Workout share failed: Sam is no longer available." })
        #expect(!rig.manager.diagnosticEvents.contains { $0.message.lowercased().contains("recipe") })

        let unflagged = ProximityPairPeer(id: UUID(), displayName: "Rae", fingerprint: nil)
        rig.manager.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: unflagged)
        #expect(rig.manager.lastShareOutcome?.id == outcome.id, "a row without the flag starts no share at all")
    }

    /// Delete everything drops what waits of both kinds and the identity's rows.
    @Test func theWipeLeavesNothing() throws {
        let rig = makeRig()
        defer { KeychainItem.deleteAll(service: rig.service) }
        let before = IdentityService(namespace: .fernlet, keychainService: rig.service)
        try before.ensureProvisioned()
        let fingerprint = before.localFingerprint
        deliver(try wire(packet()), to: rig.manager)
        deliver(try recipeWire(), as: .recipeShare, from: "Sam", to: rig.manager)
        #expect(rig.manager.pendingWorkoutShares.count == 1 && rig.manager.pendingRecipeShares.count == 1)
        try rig.manager.wipeIdentityForDeleteAll()
        #expect(rig.manager.pendingWorkoutShares.isEmpty && rig.manager.pendingRecipeShares.isEmpty)
        #expect(rig.manager.lastShareOutcome == nil)
        let after = IdentityService(namespace: .fernlet, keychainService: rig.service)
        try after.ensureProvisioned()
        #expect(!fingerprint.isEmpty && after.localFingerprint != fingerprint, "a row outlived the wipe")
    }

    // MARK: Words

    /// Nothing a workout share says names a recipe, on the status line, in the log or on the panel.
    @Test func aWorkoutShareNeverSaysRecipe() {
        let failures: [ProximityPairSession.Status.Failure] = [
            .searchRefusedWhilePaired(pairedWith: "Sam"), .recipientUnavailable, .connectingToAnother,
            .pairedWithAnother(pairedWith: "Sam"), .noAnswer(recipientName: "Sam"), .couldNotConnect(recipientName: "Sam"),
            .duplicateSend, .sendFailed
        ]
        // R2: bounded by the eight failures.
        for failure in failures {
            guard case .failed(let message) = ProximityRecipeShareManager.sendState(for: .failed(failure), lane: .workout) else {
                Issue.record("\(failure) is not shown as a failure")
                continue
            }
            #expect(!message.lowercased().contains("recipe"), "\(message)")
            #expect(ProximityRecipeShareManager.sendState(for: .failed(failure), lane: .recipe)
                    == ProximityRecipeShareManager.sendState(for: .failed(failure)), "the recipe's line is the recipe's")
        }
        // R2: bounded by the frozen event rows.
        for row in FernletFeatureGoldenTests.frozenRecipeEventRenderings {
            let line = ProximityRecipeShareManager.diagnostic(for: row.event, lane: .workout)
            #expect(!line.lowercased().contains("recipe"), "\(line)")
            #expect(ProximityRecipeShareManager.diagnostic(for: row.event, lane: .recipe) == row.line)
        }
        let causes: [(ProximityPairSendFailure, String?)] = [
            (.pairedWithAnother, "Robin"), (.pairedWithAnother, nil), (.connectingToAnother, nil), (.noAnswer, nil)
        ]
        // R2: bounded by the four causes.
        for (failure, other) in causes {
            let outcome = ProximityPairSendOutcome(
                recipientID: UUID(), recipientName: "Sam", subject: "Push day", otherPeerName: other, result: .notSent(failure))
            let words = String(localized: RecipeShareConfirmation(outcome, lane: .workout).detail)
            #expect(!words.lowercased().contains("recipe"), "\(words)")
        }
    }

    /// The status line follows what the share now under way is: a workout's words after a workout was
    /// sent, a recipe's again after a recipe.
    @Test func theStatusLineFollowsWhatWasSent() throws {
        let rig = makeRig()
        defer {
            rig.manager.stop()
            KeychainItem.deleteAll(service: rig.service)
        }
        rig.manager.markRunningForTesting()
        #expect(rig.manager.sendLane == .recipe, "a recipe until a workout is sent")
        let gone = ProximityPairPeer(
            id: UUID(), displayName: "Sam", fingerprint: nil, features: [ProximityPairProfile.takesWorkoutsFeature])
        rig.manager.sendWorkoutShare(
            ProximityWorkoutSharePayload(packetData: try packet().encodedData()), title: "Push day", exerciseCount: 2, to: gone)
        #expect(rig.manager.sendLane == .workout)
        rig.manager.sendRecipeShare(recipePayload(), to: gone)
        #expect(rig.manager.sendLane == .recipe)
        #expect(rig.manager.diagnosticEvents.contains { $0.message == "Recipe share failed: Sam is no longer available." })
        #expect(rig.manager.lastShareOutcome?.subject == "Oats")
    }

    /// The sheet sends only what the other phone would take.
    @Test func aWorkoutTooLongForTheOtherPhoneHasNoPayload() throws {
        let fits = try packet()
        let draft = ProximityWorkoutShareDraft(title: "Push day", packet: fits)
        let fitsData = try fits.encodedData()
        #expect(draft.exerciseCount == 2 && draft.payload?.packetData == fitsData)
        let long = try packet(lines: (0..<60).map { "\(String(repeating: "Very long press ", count: 20))\($0) - 3 x 8" })
        #expect(ProximityWorkoutShareDraft(title: "Long", packet: long).payload == nil)
    }

    // MARK: The app's manager

    /// The app has one share manager, on the recipe profile, signing as this device, and it reads a
    /// shared-workout packet with the app's own check (`FernletStore.isSharedWorkoutPacket`).
    @Test func theStoresOneManagerTakesWorkouts() throws {
        let store = makeTestStore()
        let manager = store.recipeShareManager
        #expect(manager.pairSession.profile == .recipeShare(in: .fernlet))
        #expect(manager.nameDisclosureInputs?() != nil, "who sees the name follows the recipe radio's rule")
        let good = try packet().encodedData()
        #expect(FernletStore.isSharedWorkoutPacket(good) && manager.acceptsWorkoutPacket(good))
        #expect(!manager.acceptsWorkoutPacket(Data("no".utf8)))
        deliver(try wire(packet()), to: manager)
        deliver(try recipeWire(), as: .recipeShare, from: "Sam", to: manager)
        #expect(manager.pendingWorkoutShares.count == 1 && manager.pendingRecipeShares.count == 1)
        let identity = IdentityService.fernletApp(namespace: .fernlet)
        #expect(identity.keychainService == "com.fernlet.identity")
        #expect(identity.provisioningParticipant is SealedBackupEscrowKey)
    }
}
