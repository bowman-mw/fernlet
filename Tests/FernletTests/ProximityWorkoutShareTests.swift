//
//  ProximityWorkoutShareTests.swift
//  FernletTests
//
//  Finished workouts over the nearby radio (2026-12-12): the lane's own radio and namespace, its host, what
//  it accepts and refuses, and that the recipe lane is untouched. The run policy's half is in
//  `ProximityRunSeamsTests`; the payload token's and the Bonjour type's are in their goldens and walls.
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

/// A host the lane can be built over, with a vault of its own.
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

    /// One workout lane over the in-memory radio and a keychain service of its own.
    private struct Lane {
        let host: WorkoutShareTestHost
        let radio: FakeRecipeShareRadioSession
        let manager: ProximityRecipeShareManager
        let service: String
    }

    private func makeLane(accepting: @escaping @MainActor (Data) -> Bool = { FernletStore.isSharedWorkoutPacket($0) }) -> Lane {
        let service = "com.fernlet.test.workout-share.\(UUID().uuidString)"
        let host = WorkoutShareTestHost()
        let laneHost = WorkoutShareLaneHost(base: host) { IdentityService(namespace: $0, keychainService: service) }
        let radio = FakeRecipeShareRadioSession()
        let session = ProximityPairSession(
            host: laneHost, profile: .workoutShare(in: laneHost.proximityNamespace), makeRadio: { radio })
        let manager = ProximityRecipeShareManager(
            pairSession: session, lane: .workout, laneHost: laneHost, acceptsWorkoutPacket: accepting)
        return Lane(host: host, radio: radio, manager: manager, service: service)
    }

    private func packet(lines: [String] = ["Bench press - 3 x 8", "Row - 3 x 10"], weights: Bool = false) throws -> WorkoutPlanExchangePacket {
        let plan = ExchangeWorkoutPlanBuilder.finishedPlan(id: UUID(), name: "Push day", isActivity: false, lines: lines)
        return try WorkoutPlanExchangePacket(
            plan: plan, weights: weights ? [ExchangeWorkoutWeight(line: 0, weight: 135, unit: .lb)] : nil)
    }

    private func wire(_ packet: WorkoutPlanExchangePacket) throws -> Data {
        try JSONEncoder().encode(ProximityWorkoutSharePayload(packetData: packet.encodedData()))
    }

    /// Hands `plaintext` to `manager` as a verified envelope from a sender of that name.
    private func deliver(
        _ plaintext: Data, as type: PayloadType = .workoutShare, from name: String = "Maya",
        to manager: ProximityRecipeShareManager
    ) {
        let envelope = ProximityIdentityEnvelope(
            schemaVersion: ProximityIdentityEnvelope.currentSchemaVersion, envelopeID: UUID(),
            senderSigningPublicKey: Data(), senderKeyAgreementPublicKey: Data(), senderDisplayName: name,
            recipientFingerprint: nil, payloadType: type, payloadEncryption: .none,
            payloadSummary: PayloadSummary(title: "Workout share"), payload: plaintext, createdAt: Date(),
            expiresAt: nil, signature: Data())
        let coordinator = ProximityCoordinator(
            identity: IdentityService(keychainService: "test.workout.wire.\(UUID().uuidString)"),
            transport: MockMultipeerTransport(), ranging: MockRangingProvider(), inspector: nil,
            replayCache: ReplayCache(), foregroundAnchor: nil, displayName: "Local", timeoutSeconds: 0)
        manager.proximityCoordinator(coordinator, didReceive: envelope, plaintext: plaintext, from: nil)
    }

    private func recipeWire() throws -> Data {
        let date = Date(timeIntervalSince1970: 1_779_664_800)
        let recipe = RecipeDefinition(
            name: "Oats", servings: 1, ingredients: [], notes: "", source: "manual", createdAt: date, updatedAt: date)
        return try JSONEncoder().encode(RecipeShareCodec.proximityPayload(for: recipe, foodItems: []))
    }

    // MARK: The lane's radio and namespace

    /// The lane's frozen tokens. The service name is at most the 15 characters Bonjour allows.
    @Test func theWorkoutProfileIsItsFrozenTokens() throws {
        let profile = ProximityPairProfile.workoutShare(in: .fernlet)
        #expect(profile == ProximityPairProfile(
            auditArea: "workoutShare",
            radio: ProximityNamespace.Radio(serviceType: "_fernlet-workout._udp", alpn: "fernlet-workout-v1"),
            advertisementMode: "workout"))
        let name = try #require(profile.radio.serviceType.split(separator: ".").first).dropFirst()
        #expect(name == "fernlet-workout" && name.count <= 15)
        #expect(ProximityPairProfile.recipeShare(in: .fernlet).radio == ProximityNamespace.fernlet.family.radios.pair,
                "the recipe radio keeps its own row")
        #expect(try NoTrackingBoundaryTests.declaredBonjourServiceTypes().contains(profile.radio.serviceType),
                "undeclared, discovery dies silently on device")
    }

    /// The lane's namespace is Fernlet's with one row moved: the same labels, vocabulary, keychain rows,
    /// storage names and name policy, so it is the same device to every peer and to Delete everything.
    @Test func theLanesNamespaceIsFernletsButForThePairRadio() {
        let fernlet = ProximityNamespace.fernlet
        let lane = fernlet.forWorkoutShares()
        #expect(lane.soundness == .sound)
        #expect(lane.installation == fernlet.installation, "keychain rows, storage names, log stream and name policy")
        #expect(lane.family.purposes == fernlet.family.purposes)
        #expect(lane.family.vocabulary == fernlet.family.vocabulary)
        #expect(lane.family.verifyQR == fernlet.family.verifyQR)
        let (ours, theirs) = (lane.family.radios, fernlet.family.radios)
        #expect(ours.pair != theirs.pair)
        let backOnTheRecipeRow = ProximityNamespace.Radios(
            mesh: ours.mesh, presence: ours.presence, pair: theirs.pair, meshHeartbeat: ours.meshHeartbeat,
            meshInstanceNamePrefix: ours.meshInstanceNamePrefix,
            presenceInstanceNamePrefix: ours.presenceInstanceNamePrefix, tlsCommonName: ours.tlsCommonName)
        #expect(backOnTheRecipeRow == theirs, "only the pair row differs")
        #expect(lane.forWorkoutShares() == lane)
    }

    /// A workout profile over a host that isn't the lane's starts no radio: the recipe row never carries one.
    @Test func theProfileRunsOnlyOverTheLanesHost() {
        let host = WorkoutShareTestHost()
        let service = "com.fernlet.test.workout-share.\(UUID().uuidString)"
        defer { KeychainItem.deleteAll(service: service) }
        let session = ProximityPairSession(
            host: host, profile: .workoutShare(in: .fernlet), makeRadio: { FakeRecipeShareRadioSession() },
            identity: IdentityService(namespace: .fernlet, keychainService: service))
        session.start()
        #expect(!session.isListening)
    }

    // MARK: The lane's host

    /// The host answers with the app's own rules: a person blocked in the app is blocked here, at once.
    @Test func theLanesHostForwardsToTheApps() {
        let host = WorkoutShareTestHost()
        let lane = WorkoutShareLaneHost(base: host) { IdentityService(namespace: $0) }
        let key = Data(repeating: 7, count: 32)
        let policy = lane.makeProximityTrustPolicy()
        #expect(!policy.isBlockedProximitySigningKey(key) && policy.isTrustedProximityPeer(signingPublicKey: key))
        lane.blockProximityPeer(signingPublicKey: key)
        #expect(host.vault.isBlockedProximitySigningKey(key))
        #expect(policy.isBlockedProximitySigningKey(key) && policy.isRevokedProximitySigningKey(key))
        #expect(lane.isBlockedFingerprint(IdentityService.fingerprint(of: key)))
        #expect(lane.proximityDisplayName == "Tester")
        #expect(lane.proximityFallbackDisplayName == (host as any ProximityHost).proximityFallbackDisplayName)
        #expect(lane.proximitySupportDirectory == (host as any ProximityHost).proximitySupportDirectory)
        #expect(lane.makeProximityIdentity().namespace == lane.proximityNamespace)
    }

    /// The manager keeps its host alive (the pair session doesn't), nothing keeps the app's alive, and a
    /// host that outlives the app's refuses everyone.
    @Test func theLanesHostLivesAsLongAsItsManagerAndNoLonger() async throws {
        weak var weakBase: WorkoutShareTestHost?
        weak var weakLaneHost: WorkoutShareLaneHost?
        weak var weakManager: ProximityRecipeShareManager?
        let service = "com.fernlet.test.workout-share.\(UUID().uuidString)"
        defer { KeychainItem.deleteAll(service: service) }
        var orphan: WorkoutShareLaneHost?
        do {
            let base = WorkoutShareTestHost()
            weakBase = base
            orphan = WorkoutShareLaneHost(base: base) { IdentityService(namespace: $0, keychainService: service) }
            let manager = ProximityRecipeShareManager(
                workoutsFor: base, makeIdentity: { IdentityService(namespace: $0, keychainService: service) },
                acceptsWorkoutPacket: { _ in true })
            weakManager = manager
            weakLaneHost = manager.laneHost
            #expect(weakLaneHost != nil)
            // Read through the pair session's unowned host: a trap here is a host released early.
            manager.pairSession.setNameDisclosure(toEveryone: true, friendTags: [])
            #expect(manager.pairSession.discoveryInfoForTesting["name"] == "Tester")
            #expect(manager.pairSession.discoveryInfoForTesting["mode"] == "workout")
        }
        // R2: bounded by 400 polls; the release may take a turn of the main actor.
        for _ in 0..<400 where weakManager != nil || weakBase != nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(weakManager == nil && weakLaneHost == nil && weakBase == nil, "a cycle keeps the app's store alive")
        let policy = orphan?.makeProximityTrustPolicy()
        let key = Data(repeating: 7, count: 32)
        #expect(policy?.isBlockedProximitySigningKey(key) == true && policy?.isTrustedProximityPeer(signingPublicKey: key) == false)
        #expect(orphan?.isBlockedFingerprint("anyone") == true)
    }

    /// The app's own manager signs as this device: the same keychain rows as every other radio.
    @Test func theStoresWorkoutManagerIsThisDevice() {
        let store = makeTestStore()
        let manager = store.workoutShareManager
        #expect(manager.lane == .workout && store.recipeShareManager.lane == .recipe)
        #expect(manager.pairSession.profile == .workoutShare(in: .fernlet))
        #expect(manager.nameDisclosureInputs?() != nil, "who sees the name follows the recipe radio's rule")
        let identity = IdentityService.fernletApp(namespace: ProximityNamespace.fernlet.forWorkoutShares())
        #expect(identity.keychainService == "com.fernlet.identity")
        #expect(identity.provisioningParticipant is SealedBackupEscrowKey)
    }

    // MARK: What arrives

    /// Both packet versions arrive whole, and the payload around them says nothing of when.
    @Test func bothPacketVersionsArriveAndThePayloadHoldsNoDate() throws {
        let lane = makeLane()
        defer { KeychainItem.deleteAll(service: lane.service) }
        let (plain, weighted) = (try packet(), try packet(weights: true))
        #expect(plain.formatVersion == 1 && weighted.formatVersion == 2)
        deliver(try wire(plain), from: "Ma\u{200B}ya", to: lane.manager)
        deliver(try wire(weighted), from: "Sam", to: lane.manager)
        let waiting = lane.manager.pendingWorkoutShares
        #expect(waiting.map(\.senderDisplayName) == ["Sam", "Maya"])
        #expect(waiting.map(FernletStore.sharedWorkoutPacket(in:)) == [weighted, plain])

        let object = try #require(JSONSerialization.jsonObject(with: wire(weighted)) as? [String: Any])
        #expect(Set(object.keys) == ["format", "version", "id", "packetData"])
        #expect(object["format"] as? String == "fernlet.proximity.workout" && object["version"] as? Int == 1)
        let inside = String(decoding: try weighted.encodedData(), as: UTF8.self).lowercased()
        #expect(!inside.contains("daykey") && !inside.contains("date"))
    }

    /// Each lane ignores the other's payload, unread.
    @Test func neitherLaneReadsTheOthersPayload() throws {
        let lane = makeLane()
        defer { KeychainItem.deleteAll(service: lane.service) }
        let recipes = ProximityRecipeShareManager(
            store: lane.host, makeSession: { FakeRecipeShareRadioSession() },
            identity: IdentityService(namespace: .fernlet, keychainService: lane.service))
        deliver(try recipeWire(), as: .recipeShare, to: lane.manager)
        deliver(try wire(packet()), to: recipes)
        #expect(lane.manager.pendingRecipeShares.isEmpty && lane.manager.pendingWorkoutShares.isEmpty)
        #expect(recipes.pendingRecipeShares.isEmpty && recipes.pendingWorkoutShares.isEmpty)
        #expect(lane.manager.diagnosticEvents.isEmpty && recipes.diagnosticEvents.isEmpty)
        deliver(try recipeWire(), as: .recipeShare, to: recipes)
        #expect(recipes.pendingRecipeShares.count == 1, "the recipe lane still takes recipes")
    }

    /// Size first, before anything is decoded; then the format, the version and the app's own check.
    @Test func whatIsNotASharedWorkoutIsRefused() throws {
        var asked = 0
        let lane = makeLane { data in
            asked += 1
            return FernletStore.isSharedWorkoutPacket(data)
        }
        defer { KeychainItem.deleteAll(service: lane.service) }
        deliver(Data(count: ProximityWorkoutSharePayload.maxWireBytes + 1), to: lane.manager)
        #expect(lane.manager.diagnosticEvents.last?.message.contains("oversized") == true)
        deliver(Data("{]".utf8), from: "A", to: lane.manager)
        var wrong = ProximityWorkoutSharePayload(packetData: try packet().encodedData())
        wrong.version = 2
        deliver(try JSONEncoder().encode(wrong), from: "B", to: lane.manager)
        wrong.version = 1
        wrong.format = "fernlet.proximity.recipe"
        deliver(try JSONEncoder().encode(wrong), from: "C", to: lane.manager)
        let large = ProximityWorkoutSharePayload(packetData: Data(count: ProximityWorkoutSharePayload.maxPacketBytes + 1))
        deliver(try JSONEncoder().encode(large), from: "D", to: lane.manager)
        #expect(asked == 0, "none of those reach the packet reader")
        deliver(try JSONEncoder().encode(ProximityWorkoutSharePayload(packetData: Data("no".utf8))), from: "E", to: lane.manager)
        var trainer = try packet().plan
        trainer.coachDisplayName = "Coach Lee"
        deliver(try wire(WorkoutPlanExchangePacket(plan: trainer)), from: "F", to: lane.manager)
        #expect(asked == 2)
        #expect(lane.manager.pendingWorkoutShares.isEmpty, "a trainer's plan never arrives this way")
    }

    /// The cap spelled in FernletSocial is FernletExchange's, and the largest packet fits the wire gate.
    @Test func theSizeCapsAgree() throws {
        #expect(ProximityWorkoutSharePayload.maxPacketBytes == ExchangeLimits.maxMessagePacketBytes)
        let largest = ProximityWorkoutSharePayload(packetData: Data(repeating: 0xFF, count: ProximityWorkoutSharePayload.maxPacketBytes))
        #expect(try JSONEncoder().encode(largest).count <= ProximityWorkoutSharePayload.maxWireBytes)
        #expect(!FernletStore.isSharedWorkoutPacket(Data(count: ExchangeLimits.maxMessagePacketBytes + 1)))
    }

    /// One share per sender every three seconds and eight waiting, as for recipes; a payload that arrives
    /// again replaces itself.
    @Test func theRateLimitAndTheQueueCapHold() throws {
        let lane = makeLane()
        defer { KeychainItem.deleteAll(service: lane.service) }
        let first = try wire(packet())
        deliver(first, to: lane.manager)
        deliver(try wire(packet()), to: lane.manager)
        #expect(lane.manager.pendingWorkoutShares.count == 1, "the same sender again within three seconds")
        deliver(first, from: "Sam", to: lane.manager)
        #expect(lane.manager.pendingWorkoutShares.count == 1)
        // R2: bounded by one past the cap.
        for index in 0..<8 { deliver(try wire(packet()), from: "Sender \(index)", to: lane.manager) }
        #expect(lane.manager.pendingWorkoutShares.count == 8)
        #expect(lane.manager.diagnosticEvents.last?.message.contains("queue full") == true)
        let dropped = try #require(lane.manager.pendingWorkoutShares.first)
        lane.manager.dismissWorkoutShare(id: dropped.id)
        #expect(lane.manager.pendingWorkoutShares.count == 7)
    }

    // MARK: Sending, stopping and wiping

    /// A share ends in one outcome under the workout's name; the recipe lane sends no workout.
    @Test func aWorkoutIsSentOnlyOnItsOwnLane() throws {
        let lane = makeLane()
        defer { KeychainItem.deleteAll(service: lane.service) }
        let payload = ProximityWorkoutSharePayload(packetData: try packet().encodedData())
        let gone = ProximityPairPeer(id: UUID(), displayName: "Sam", fingerprint: nil)
        lane.manager.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: gone)
        #expect(lane.manager.lastShareOutcome?.subject == "Push day")
        #expect(lane.manager.lastShareOutcome?.result == .notSent(.recipientUnavailable))
        let recipes = ProximityRecipeShareManager(
            store: lane.host, makeSession: { FakeRecipeShareRadioSession() },
            identity: IdentityService(namespace: .fernlet, keychainService: lane.service))
        recipes.sendWorkoutShare(payload, title: "Push day", exerciseCount: 2, to: gone)
        #expect(recipes.lastShareOutcome == nil && recipes.sendState == .idle && !recipes.isListening)
    }

    /// The lane's radio comes up and goes down with the manager.
    @Test func theLaneListensAndStops() {
        let lane = makeLane()
        defer { KeychainItem.deleteAll(service: lane.service) }
        lane.manager.apply(.foregroundOnly)
        #expect(lane.manager.isListening && lane.radio.isStarted)
        #expect(lane.radio.advertised.last?["mode"] == "workout")
        #expect(lane.radio.advertised.last?["name"] == nil, "no name on the air by default")
        lane.manager.apply(.stop)
        #expect(!lane.manager.isListening && !lane.radio.isStarted)
    }

    /// Delete everything drops what waits and the one identity's rows: the second namespace leaves nothing.
    @Test func theWipeLeavesNothingOfTheLane() throws {
        let lane = makeLane()
        defer { KeychainItem.deleteAll(service: lane.service) }
        let before = IdentityService(namespace: .fernlet, keychainService: lane.service)
        try before.ensureProvisioned()
        let fingerprint = before.localFingerprint
        deliver(try wire(packet()), to: lane.manager)
        #expect(lane.manager.pendingWorkoutShares.count == 1)
        try lane.manager.wipeIdentityForDeleteAll()
        #expect(lane.manager.pendingWorkoutShares.isEmpty && lane.manager.lastShareOutcome == nil)
        let after = IdentityService(namespace: .fernlet, keychainService: lane.service)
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

    /// The sheet sends only what the other phone would take.
    @Test func aWorkoutTooLongForTheOtherPhoneHasNoPayload() throws {
        let fits = try packet()
        let draft = ProximityWorkoutShareDraft(title: "Push day", packet: fits)
        let fitsData = try fits.encodedData()
        #expect(draft.exerciseCount == 2 && draft.payload?.packetData == fitsData)
        let long = try packet(lines: (0..<60).map { "\(String(repeating: "Very long press ", count: 20))\($0) - 3 x 8" })
        #expect(ProximityWorkoutShareDraft(title: "Long", packet: long).payload == nil)
    }
}
