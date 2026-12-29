@testable import ProximityKit
import FernletSocial
import FernletConnections
import Foundation
import Testing
import FernletFoundation
import FernletDomainModel
import FernletExchange
import AIProviders
import AppServices
@testable import Fernlet

struct RecipeShareCodecTests {
    @MainActor
    @Test func payloadRoundTripsThroughJSON() throws {
        let fixture = makeRecipeFixture()
        let payload = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        let data = try JSONEncoder().encode(payload)
        let json = try #require(String(data: data, encoding: .utf8))

        let decoded = try RecipeShareCodec.decodePayload(from: json)

        #expect(decoded == payload)
    }

    /// Text an OLDER build shared still imports, alone or inside a message someone wrote around it.
    /// Builds stopped writing this format on 2026-09-30 (the share sheet sends `RecipeShareText`);
    /// the reader is unchanged, and this frozen literal is what holds it.
    @Test func legacyShareTextStillImports() throws {
        let frozen = LegacyRecipeShareTextFixture.frozenText
        #expect(try RecipeShareCodec.decodePayload(from: frozen) == LegacyRecipeShareTextFixture.frozenPayload)

        let wrapped = "Try this after training.\n\n\(frozen)\n\nSent from Fernlet."
        #expect(try RecipeShareCodec.decodePayload(from: wrapped) == LegacyRecipeShareTextFixture.frozenPayload)
    }

    /// The test helper that rebuilds the old text for other suites' fixtures writes exactly what
    /// older builds shared, and the marker it matches is the frozen English token.
    @Test func theLegacyFixtureIsWhatOlderBuildsShared() throws {
        #expect(try LegacyRecipeShareTextFixture.text(for: LegacyRecipeShareTextFixture.frozenPayload)
                == LegacyRecipeShareTextFixture.frozenText)
        #expect(RecipeShareCodec.legacyPayloadMarker == "Fernlet recipe data:")
        #expect(LegacyRecipeShareTextFixture.frozenText.contains("\n\(RecipeShareCodec.legacyPayloadMarker)\n{"))
    }

    /// The store imports an older build's text end to end: its name, ingredients and steps.
    @MainActor
    @Test func theFixturesLegacyTextImportsIntoTheStore() throws {
        let fixture = makeRecipeFixture()
        let payload = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        let store = makeTestStore()
        let imported = try store.importRecipe(from: try LegacyRecipeShareTextFixture.text(for: payload))
        #expect(imported.name == "Training Bowl")
        #expect(imported.ingredients.count == 3)
        #expect(imported.steps?.map(\.text) == ["Combine oats and yogurt.", "Top with berries and chill."])
    }

    @Test func decodeRejectsTextWithoutPayloadMarker() {
        #expect(throws: RecipeImportError.missingPayload) {
            try RecipeShareCodec.decodePayload(from: "Recipe: oats, yogurt, berries")
        }
    }

    @Test func decodeRejectsInvalidJSONAfterMarker() {
        #expect(throws: RecipeImportError.invalidPayload) {
            try RecipeShareCodec.decodePayload(from: "Fernlet recipe data:\n{not valid json}")
        }
    }

    @MainActor
    @Test func decodeRejectsUnsupportedFormatVersion() throws {
        let fixture = makeRecipeFixture()
        var payload = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        payload.version = 2
        let data = try JSONEncoder().encode(payload)
        let json = try #require(String(data: data, encoding: .utf8))

        #expect(throws: RecipeImportError.unsupportedFormat) {
            try RecipeShareCodec.decodePayload(from: json)
        }
    }

    @MainActor
    @Test func proximityPayloadForLocalRecipePreservesSharePayload() throws {
        let fixture = makeRecipeFixture()
        let expected = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)

        let payload = RecipeShareCodec.proximityPayload(for: fixture.recipe, foodItems: fixture.foodItems)
        let decoded = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(payload))

        #expect(decoded.format == "fernlet.proximity.recipe")
        #expect(decoded.version == 1)
        #expect(decoded.recipe.kind == .local)
        #expect(decoded.recipe.local == expected)
        #expect(decoded.recipe.saved == nil)
    }

    @MainActor
    @Test func proximityPayloadForSavedRecipePreservesSavedRecipeFields() throws {
        let recipe = makeSavedRecipe()
        let webImport = try #require(recipe.webImport)

        let payload = RecipeShareCodec.proximityPayload(for: recipe, foodItems: [])
        let decoded = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(payload))
        let saved = try #require(decoded.recipe.saved)

        #expect(decoded.recipe.kind == .saved)
        #expect(decoded.recipe.local == nil)
        #expect(saved.name == recipe.name)
        #expect(saved.sourceURLString == webImport.sourceURLString)
        #expect(saved.ingredients == webImport.ingredientLines)
        #expect(saved.summary == recipe.notes)
        #expect(saved.servings == recipe.servings)
        #expect(saved.protein == webImport.macros.protein)
        #expect(saved.carbs == webImport.macros.carbs)
        #expect(saved.fat == webImport.macros.fat)
    }

    @MainActor
    @Test func omittingShareNotesRemovesLocalRecipeNotesOnly() throws {
        let fixture = makeRecipeFixture()
        let payload = RecipeShareCodec.proximityPayload(for: fixture.recipe, foodItems: fixture.foodItems)

        let stripped = payload.omittingShareNotes()

        #expect(payload.hasShareNotes)
        #expect(stripped.recipe.local?.notes == "")
        // F5: user-authored steps are free text and must be withheld with the notes.
        #expect(payload.recipe.local?.steps?.isEmpty == false)
        #expect(stripped.recipe.local?.steps == nil)
        #expect(stripped.recipe.local?.name == payload.recipe.local?.name)
        #expect(stripped.recipe.local?.ingredients == payload.recipe.local?.ingredients)
    }

    @MainActor
    @Test func omittingShareNotesRemovesSavedRecipeSummaryOnly() {
        let payload = RecipeShareCodec.proximityPayload(for: makeSavedRecipe(), foodItems: [])

        let stripped = payload.omittingShareNotes()

        #expect(payload.hasShareNotes)
        #expect(stripped.recipe.saved?.summary == "")
        // F5: a saved/web recipe's steps come from a public source, so they ride along.
        #expect(stripped.recipe.saved?.steps == payload.recipe.saved?.steps)
        #expect(stripped.recipe.saved?.name == payload.recipe.saved?.name)
        #expect(stripped.recipe.saved?.ingredients == payload.recipe.saved?.ingredients)
    }

    @MainActor
    @Test func importProximityLocalRecipeCreatesRecipeAndIngredients() throws {
        let fixture = makeRecipeFixture()
        let store = makeTestStore()
        let payload = RecipeShareCodec.proximityPayload(for: fixture.recipe, foodItems: fixture.foodItems)

        let importedName = try store.importProximityRecipeShare(payload).name
        let imported = try #require(store.recipes.first)

        #expect(importedName == "Training Bowl")
        #expect(imported.name == "Training Bowl")
        #expect(imported.servings == 2)
        #expect(imported.ingredients.count == 3)
        #expect(store.foodItems.filter { $0.tags.contains("imported") }.count == 3)
    }

    @MainActor
    @Test func importProximitySavedRecipeAddsSavedRecipe() throws {
        let store = makeTestStore()
        let recipe = makeSavedRecipe()
        let webImport = try #require(recipe.webImport)
        let payload = RecipeShareCodec.proximityPayload(for: recipe, foodItems: [])

        let importedName = try store.importProximityRecipeShare(payload).name
        let imported = try #require(store.savedRecipes.first)
        let importedWebImport = try #require(imported.webImport)

        #expect(importedName == recipe.name)
        #expect(imported.name == recipe.name)
        #expect(importedWebImport.sourceURLString == webImport.sourceURLString)
        #expect(importedWebImport.ingredientLines == webImport.ingredientLines)
        #expect(imported.notes == recipe.notes)
        #expect(imported.servings == recipe.servings)
        #expect(importedWebImport.macros == webImport.macros)
        #expect(imported.isWebImport)
    }

    @MainActor
    @Test func importProximityRecipeRejectsUnsupportedVersion() {
        let store = makeTestStore()
        var payload = RecipeShareCodec.proximityPayload(for: makeSavedRecipe(), foodItems: [])
        payload.version = 2

        #expect(throws: RecipeImportError.unsupportedFormat) {
            try store.importProximityRecipeShare(payload)
        }
    }

    // MARK: - Safari-presentable URL guard (SFSafariViewController crashes on non-http(s) URLs)

    @Test func safariPresentableGuardAcceptsWebSchemesOnly() throws {
        // http/https are the only schemes SFSafariViewController accepts.
        #expect(try #require(URL(string: "https://example.com/recipe")).isSafariPresentable)
        #expect(try #require(URL(string: "http://example.com/recipe")).isSafariPresentable)
        #expect(try #require(URL(string: "HTTPS://EXAMPLE.COM")).isSafariPresentable)   // scheme is case-insensitive
        // Everything else must be rejected — these are exactly the shapes that crash the Safari sheet.
        #expect(!(try #require(URL(string: "file:///etc/passwd")).isSafariPresentable))
        #expect(!URL(fileURLWithPath: "/").isSafariPresentable)
        #expect(!(try #require(URL(string: "javascript:alert(1)")).isSafariPresentable))
        #expect(!(try #require(URL(string: "tel:1")).isSafariPresentable))
        #expect(!(try #require(URL(string: "recipes.html")).isSafariPresentable))       // schemeless relative
    }

    @MainActor
    @Test func importProximitySavedRecipeBlanksNonWebSourceURLButKeepsRecipe() throws {
        let store = makeTestStore()
        // A peer sends a saved recipe whose source URL is a file:// path — a real string that parses via
        // URL(string:) but would crash the in-app Safari sheet. The recipe must survive; only the bad
        // source link is blanked to "no source".
        let malicious = RecipeDefinition(
            name: "Shared Bowl",
            servings: 2,
            ingredients: [],
            notes: "From a friend.",
            source: MealLogSource.webImport,
            createdAt: Date(timeIntervalSince1970: 1_779_664_800),
            updatedAt: Date(timeIntervalSince1970: 1_779_664_800),
            webImport: RecipeWebImport(
                sourceURLString: "file:///etc/passwd",
                ingredientLines: ["Oats", "Yogurt"],
                macros: Macros(protein: 20, carbs: 30, fat: 5),
                micronutrients: Micronutrients()
            )
        )
        let payload = RecipeShareCodec.proximityPayload(for: malicious, foodItems: [])

        let importedName = try store.importProximityRecipeShare(payload).name
        let imported = try #require(store.savedRecipes.first)
        let importedWebImport = try #require(imported.webImport)

        #expect(importedName == "Shared Bowl")
        #expect(imported.name == "Shared Bowl")
        #expect(importedWebImport.ingredientLines == ["Oats", "Yogurt"])   // recipe body preserved
        #expect(importedWebImport.sourceURLString == "")                    // bad URL blanked
        #expect(importedWebImport.sourceURL == nil)                         // derived link is now absent
    }

    // MARK: - Retained trust policy enforces revoked keys at the envelope layer
    //
    // Regression for the manager-side weak-trust-policy deallocation (cloned from the heart-manager bug):
    // ProximityRecipeShareManager created its FriendSessionTrustPolicy as a local in `handleChannelReady`
    // and passed it to a ProximityCoordinator that holds it only `weak`. The local deallocated when
    // handleChannelReady returned, so by the time an envelope arrived the coordinator's revoked/blocked-key
    // rejection + audit calls all no-op'd against nil. The fix retains the policy on the connection record
    // (today the pair session's `PairConnection`: the session asks its host for the policy,
    // `makeProximityTrustPolicy()`, and still retains it there).
    // This drives a connection the manager actually built (and retains in its `connections` array); after
    // the seam returns the local policy is gone, so the coordinator's weak ref survives ONLY because the
    // connection holds it. A BLOCKED-key envelope is then dropped (`.failed("revokedKey")`) and audited —
    // enforcement that silently no-op'd before the fix. (Phase-2 friend lifecycle semantics moved the
    // friend-mode transport ban to blocked keys only — a revoked-only "Removed" peer may handshake
    // again — so this test blocks rather than revokes; block() sets both timestamps and fires the same
    // coordinator gate.) Mirrors HeartShareTests.retainedTrustPolicyDropsEnvelopeFromBlockedKey.
    @MainActor
    @Test func retainedTrustPolicyDropsEnvelopeFromBlockedKey() async throws {
        let host = RecipeRevokedKeyTestHost()
        let (remote, remoteID) = try makeProvisionedIdentity(); defer { KeychainItem.deleteAll(service: remoteID) }

        // Trust then BLOCK the remote's signing key in the host's vault (the manager's policy reads it).
        let remotePeer = ProximityCoordinator.PeerIdentity(
            id: UUID(),
            displayName: "Revoked",
            signingPublicKey: remote.localSigningPublicKey,
            keyAgreementPublicKey: remote.localKeyAgreementPublicKey,
            fingerprint: remote.localFingerprint,
            rangingMode: .none,
            firstSeenAt: Date(timeIntervalSince1970: 1_780_000_000)
        )
        host.proximityTrustVault.trust(remotePeer, mode: .friend)
        host.proximityTrustVault.block(signingPublicKey: remote.localSigningPublicKey)

        let manager = ProximityRecipeShareManager(store: host)
        let transport = MockMultipeerTransport()
        let peer = PeerHandle(
            id: UUID(),
            displayHint: "Revoked",
            discoveryInfo: ["fp": remote.localFingerprint],
            advertisedFingerprint: remote.localFingerprint
        )
        // The manager builds AND retains the connection — its FriendSessionTrustPolicy lives on the
        // connection struct, and the coordinator holds it only `weak`, so this exercises the retention fix.
        let coordinator = manager.makeRetainedConnectionCoordinatorForTesting(
            peer: peer, transport: transport, ranging: MockRangingProvider()
        )

        let intro = try ProximityIdentityEnvelope.signed(
            identityService: remote,
            senderDisplayName: "Revoked",
            payloadType: .identityIntroduction,
            payloadSummary: PayloadSummary(title: "Hello"),
            payload: Data()
        )
        // Trainer harness reaches handleInbound with the simplest deterministic path (tapToConfirm); the
        // banned-key gate there runs before any mode-specific identity handling, so it exercises the same
        // enforcement the friend-mode production session relies on.
        await coordinator.begin(role: .browser, policy: .trainer)
        transport.simulateConnected(peer: peer)
        // Poll for the state the hop SETTLES on: a connected trainer passes the tap gate and sends its
        // introduction within the one hop (ProximityCoordinatorTests'
        // `nonUWBTrainerAutoAdvancesPastTheTapGate`), so `.awaitingTapConfirmation` is never observable.
        // A wait for it ran to its poll floor every time: 2.5 s alone, 15.9 s beside the mesh-features
        // line (MEASURED 2026-10-17). The `tapToConfirm()` below stays the no-op it was.
        await waitUntil { if case .awaitingIdentityIntroduction = coordinator.state { return true }; return false }
        await coordinator.tapToConfirm()
        transport.simulateInboundData(try JSONEncoder().encode(intro), from: peer)
        await waitUntil { if case .failed = coordinator.state { return true }; return false }

        guard case .failed(let reason) = coordinator.state else {
            Issue.record("Expected .failed from blocked-key drop, got \(coordinator.state)")
            return
        }
        #expect(reason.contains("revokedKey"))
        #expect(host.proximityTrustVault.auditEvents.contains { $0.kind == .revokedPeerBlocked })
    }

    @MainActor
    private func makeProvisionedIdentity() throws -> (IdentityService, String) {
        let id = "com.fernlet.proximity.recipe.trust.test.\(UUID().uuidString)"
        let service = IdentityService(keychainService: id)
        try service.ensureProvisioned()
        return (service, id)
    }

    /// Gives up only once the deadline has passed AND `minimumPolls` observations have really been
    /// made. A `ContinuousClock` deadline alone measures wall clock, which keeps advancing while
    /// this `@MainActor` suite is starved in a loaded full-suite run — so it can expire having
    /// genuinely looked only a handful of times. Counting observations ties the give-up decision
    /// to scheduling received rather than to time elapsed, and still terminates: `polls` only
    /// climbs, and every turn of the loop sleeps.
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
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: - Peer-supplied source provenance (M4)

    /// A mesh-received recipe's source URL was chosen by a STRANGER, so it must be marked as such —
    /// that flag is what keeps the source-link connection pre-warm from beaconing to the sender's
    /// host on every open (Docs/No-Tracking-Wall.md 4b).
    @MainActor
    @Test func meshImportedRecipeIsMarkedPeerSupplied() throws {
        let store = makeTestStore()
        let payload = RecipeShareCodec.proximityPayload(for: makeSavedRecipe(), foodItems: [])

        _ = try store.importProximityRecipeShare(payload)

        let savedRecipe = try #require(store.savedRecipes.first)
        let webImport = try #require(savedRecipe.webImport)
        #expect(webImport.sourceIsPeerSupplied == true)
        // The URL itself must be PRESERVED: `recipe(matchingSourceURL:)` decides the keep-existing
        // duplicate rule from this exact string, so "simplifying" the fix into blanking the source
        // URL would silently re-break the owner's 2026-08-09 decision.
        #expect(webImport.sourceURLString == "https://example.com/saved-training-bowl")
    }

    /// A URL the user pasted or shared in is NOT peer-supplied — the pre-warm must keep working for
    /// the recipes it was introduced for.
    @MainActor
    @Test func pastedAndSharedImportsAreNotPeerSupplied() throws {
        let imported = ImportedRecipe(
            sourceURL: try #require(URL(string: "https://example.com/oats")),
            name: "Oats",
            ingredients: ["Oats", "Milk"],
            summary: "Simmer.",
            servings: 1,
            protein: 12,
            carbs: 40,
            fat: 6
        )

        let recipe = RecipeDefinition(importedRecipe: imported)

        #expect(recipe.webImport?.sourceIsPeerSupplied == nil)
    }

    /// The pure policy behind the pre-warm modifier, testable without rendering a view.
    @MainActor
    @Test func prewarmURLIsNilForPeerSuppliedImports() throws {
        let peerSupplied = RecipeWebImport(
            sourceURLString: "https://peer.example.com/recipe",
            ingredientLines: [],
            sourceIsPeerSupplied: true
        )
        let userChosen = RecipeWebImport(
            sourceURLString: "https://example.com/recipe",
            ingredientLines: []
        )

        #expect(SourceLinkPrewarmModifier.prewarmURL(for: peerSupplied) == nil)
        #expect(SourceLinkPrewarmModifier.prewarmURL(for: userChosen)?.host() == "example.com")
        #expect(SourceLinkPrewarmModifier.prewarmURL(for: nil) == nil)
        // A recipe with no usable source link warms nothing either.
        #expect(SourceLinkPrewarmModifier.prewarmURL(
            for: RecipeWebImport(sourceURLString: "", ingredientLines: [])) == nil)
    }

    /// A legacy synced blob predates the provenance flag: it must decode to nil (keep pre-warming),
    /// never fail the whole recipe.
    @MainActor
    @Test func legacyWebImportBlobDecodesWithoutTheProvenanceFlag() throws {
        let legacy = #"{"sourceURLString":"https://example.com/oats","ingredientLines":["Oats"],"macros":{"protein":10,"carbs":20,"fat":3}}"#
        let data = try #require(legacy.data(using: .utf8))

        let decoded = try JSONDecoder().decode(RecipeWebImport.self, from: data)

        #expect(decoded.sourceIsPeerSupplied == nil)
        #expect(decoded.sourceURLString == "https://example.com/oats")
    }

    /// M8's saved arm: a payload built IN-PROCESS never meets the wire decoder, so the store's own
    /// clamps have to stop `Macros.calories` from trapping on the first render.
    @MainActor
    @Test func savedProximityImportClampsHostileMacros() throws {
        let store = makeTestStore()
        let payload = ProximityRecipeSharePayload(
            recipe: ProximitySharedRecipe(
                kind: .saved,
                saved: SharedSavedRecipePayload(
                    name: "Hostile bowl",
                    sourceURLString: "https://example.com/hostile",
                    ingredients: ["Oats"],
                    summary: "",
                    servings: 2,
                    protein: .max,
                    carbs: .max,
                    fat: .max,
                    micronutrients: Micronutrients(sodium: 1e300)
                )
            )
        )

        _ = try store.importProximityRecipeShare(payload)

        let savedRecipe = try #require(store.savedRecipes.first)
        let webImport = try #require(savedRecipe.webImport)
        #expect(webImport.macros.protein == SharedRecipeLimits.maxMacroGrams)
        #expect(webImport.macros.calories == SharedRecipeLimits.maxMacroGrams * 17)
        #expect(webImport.micronutrients.sodium == nil)
    }

    // MARK: - Decimal ingredient grams (2026-09-29)

    /// An older build's paste text carries the fractional grams in its JSON; the reader keeps them.
    @MainActor
    @Test func decimalGramsSurviveAnOlderBuildsPasteImport() throws {
        let fixture = makeDecimalRecipeFixture()
        let sent = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        let text = try LegacyRecipeShareTextFixture.text(for: sent)

        let payload = try RecipeShareCodec.decodePayload(from: text)
        let granola = try #require(payload.ingredients.first { $0.name == "House granola" })
        #expect(granola.protein == 3 && granola.carbs == 25 && granola.fat == 1)
        #expect(granola.preciseMacros == PreciseMacros(protein: 3.4, carbs: 24.5, fat: 0.5))
        #expect(payload.ingredients.first { $0.name == "Rolled oats" }?.preciseMacros == nil)

        let store = makeTestStore()
        let imported = try store.importRecipe(from: text)
        let foods = store.foodItems.filter { food in imported.ingredients.contains { $0.foodItemId == food.id } }
        #expect(foods.first { $0.name == "House granola" }?.exactMacros == PreciseMacros(protein: 3.4, carbs: 24.5, fat: 0.5))
        #expect(foods.first { $0.name == "Rolled oats" }?.preciseMacros == nil)
    }

    @MainActor
    @Test func decimalGramsSurviveAMeshShare() throws {
        let fixture = makeDecimalRecipeFixture()
        let store = makeTestStore()
        let share = RecipeShareCodec.proximityPayload(for: fixture.recipe, foodItems: fixture.foodItems)
        let received = try JSONDecoder().decode(ProximityRecipeSharePayload.self, from: JSONEncoder().encode(share))

        #expect(try store.importProximityRecipeShare(received).name == "Granola bowl")
        let imported = try #require(store.recipes.first)
        let granola = try #require(store.foodItems.first { food in
            food.name == "House granola" && imported.ingredients.contains { $0.foodItemId == food.id }
        })
        #expect(granola.exactMacros.protein == 3.4)
        #expect(granola.macros == Macros(protein: 3, carbs: 25, fat: 1))
    }

    @MainActor
    @Test func hostileOrInconsistentFractionsAreRefused() throws {
        let fixture = makeDecimalRecipeFixture()
        let payload = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(payload), as: UTF8.self)
        let precise = #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":3.4}"#
        try #require(json.contains(precise))

        let hostile = [
            // Disagrees with the whole-gram fields an older reader sees (7.4 would round to 7, not 3).
            json.replacingOccurrences(of: precise, with: #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":7.4}"#),
            // Negative.
            json.replacingOccurrences(of: precise, with: #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":-3.4}"#),
            // Over the ceiling, even with whole grams that agree.
            json.replacingOccurrences(of: precise, with: #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":10000.4}"#)
                .replacingOccurrences(of: #""protein":3,"quantity":40"#, with: #""protein":10000,"quantity":40"#),
            // Not numbers at all.
            json.replacingOccurrences(of: precise, with: #""preciseMacros":{"carbs":"lots","fat":0.5,"protein":3.4}"#)
        ]
        for text in hostile {
            #expect(text != json)
            #expect(throws: RecipeImportError.invalidPayload) { try RecipeShareCodec.decodePayload(from: text) }
        }
        var inProcess = payload
        inProcess.ingredients[0].preciseMacros = PreciseMacros(protein: 9.4, carbs: 24.5, fat: 0.5)
        #expect(throws: ExchangePacketError.invalidPayload) { try ExchangeRecipePayloadValidator.validate(inProcess) }
    }

    /// Fix round 1 (2026-09-30): the wire fraction is judged at the tenths an importing food stores it
    /// at, so a newer and an older reader always count the same whole grams.
    @MainActor
    @Test func aWireFractionMustAgreeWithTheWholeGramsAtTenths() throws {
        let fixture = makeDecimalRecipeFixture()
        let payload = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(payload), as: UTF8.self)
        let precise = #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":3.4}"#
        try #require(json.contains(precise))

        // 3.46 rounds raw to the whole 3 an older reader sees, but an importer stores it as 3.5,
        // which counts 4: refused.
        let disagreeing = json.replacingOccurrences(of: precise, with: #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":3.46}"#)
        #expect(throws: RecipeImportError.invalidPayload) { try RecipeShareCodec.decodePayload(from: disagreeing) }
        var inProcess = payload
        inProcess.ingredients[0].preciseMacros = PreciseMacros(protein: 3.46, carbs: 24.5, fat: 0.5)
        #expect(throws: ExchangePacketError.invalidPayload) { try ExchangeRecipePayloadValidator.validate(inProcess) }

        // 3.44 is stored as 3.4, which still counts 3: accepted, and imported at tenths.
        let agreeing = json.replacingOccurrences(of: precise, with: #""preciseMacros":{"carbs":24.5,"fat":0.5,"protein":3.44}"#)
        let store = makeTestStore()
        let imported = try store.importRecipe(from: agreeing)
        let granola = try #require(store.foodItems.first { food in
            food.name == "House granola" && imported.ingredients.contains { $0.foodItemId == food.id }
        })
        #expect(granola.exactMacros == PreciseMacros(protein: 3.4, carbs: 24.5, fat: 0.5))
        #expect(granola.macros == Macros(protein: 3, carbs: 25, fat: 1))
    }

    /// The sender writes a scaled fraction at tenths: 24 g of the 40 g granola is 0.6 servings, so
    /// 14.7 g carbs (not a binary 14.700000000000001) and 2.04 g protein as the 2 a row shows.
    @MainActor
    @Test func aScaledFractionIsSentAtTenths() throws {
        var fixture = makeDecimalRecipeFixture()
        fixture.recipe.ingredients[0].quantity = 24
        let payload = RecipeShareCodec.payload(for: fixture.recipe, foodItems: fixture.foodItems)
        let granola = try #require(payload.ingredients.first { $0.name == "House granola" })
        #expect(granola.preciseMacros == PreciseMacros(protein: 2, carbs: 14.7, fat: 0.3))
        #expect(granola.protein == 2 && granola.carbs == 15 && granola.fat == 0)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(payload), as: UTF8.self)
        #expect(json.contains(#""preciseMacros":{"carbs":14.7,"fat":0.3,"protein":2}"#))
        #expect(try RecipeShareCodec.decodePayload(from: json) == payload)
    }

    /// A custom granola typed as 3.4 g protein / 24.5 g carbs / 0.5 g fat per 40 g, beside whole-gram oats.
    private func makeDecimalRecipeFixture() -> (recipe: RecipeDefinition, foodItems: [FoodItem]) {
        let granola = FoodItem(name: "House granola", servingSize: 40, servingUnit: RecipeUnit.gram.rawValue,
                               macros: Macros(protein: 0, carbs: 0, fat: 0), micronutrients: Micronutrients(),
                               category: "custom ingredient", source: .manual, tags: ["recipe", "custom"],
                               preciseMacros: PreciseMacros(protein: 3.4, carbs: 24.5, fat: 0.5))
        let oats = foodItem(name: "Rolled oats", servingSize: 40, servingUnit: RecipeUnit.gram.rawValue,
                            macros: Macros(protein: 5, carbs: 27, fat: 3))
        let recipe = RecipeDefinition(
            name: "Granola bowl",
            servings: 1,
            ingredients: [
                RecipeIngredient(foodItemId: granola.id, quantity: 40, unit: RecipeUnit.gram.rawValue),
                RecipeIngredient(foodItemId: oats.id, quantity: 80, unit: RecipeUnit.gram.rawValue)
            ],
            notes: "",
            source: "manual",
            createdAt: Date(timeIntervalSince1970: 1_779_664_800),
            updatedAt: Date(timeIntervalSince1970: 1_779_664_800)
        )
        return (recipe, [granola, oats])
    }

    private func makeRecipeFixture() -> (recipe: RecipeDefinition, foodItems: [FoodItem]) {
        let oats = foodItem(
            name: "Rolled oats",
            servingSize: 40,
            servingUnit: RecipeUnit.gram.rawValue,
            macros: Macros(protein: 5, carbs: 27, fat: 3)
        )
        let yogurt = foodItem(
            name: "Greek yogurt",
            servingSize: 170,
            servingUnit: RecipeUnit.gram.rawValue,
            macros: Macros(protein: 18, carbs: 6, fat: 0)
        )
        let berries = foodItem(
            name: "Blueberries",
            servingSize: 100,
            servingUnit: RecipeUnit.gram.rawValue,
            macros: Macros(protein: 1, carbs: 14, fat: 0)
        )
        let recipe = RecipeDefinition(
            name: "Training Bowl",
            servings: 2,
            ingredients: [
                RecipeIngredient(foodItemId: oats.id, quantity: 80, unit: RecipeUnit.gram.rawValue),
                RecipeIngredient(foodItemId: yogurt.id, quantity: 340, unit: RecipeUnit.gram.rawValue),
                RecipeIngredient(foodItemId: berries.id, quantity: 150, unit: RecipeUnit.gram.rawValue)
            ],
            notes: "Chill before serving.",
            source: "manual",
            createdAt: Date(timeIntervalSince1970: 1_779_664_800),
            updatedAt: Date(timeIntervalSince1970: 1_779_664_800),
            steps: [
                RecipeStep(text: "Combine oats and yogurt."),
                RecipeStep(text: "Top with berries and chill.")
            ]
        )
        return (recipe, [oats, yogurt, berries])
    }

    private func makeSavedRecipe() -> RecipeDefinition {
        let savedAt = Date(timeIntervalSince1970: 1_779_664_800)
        return RecipeDefinition(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000777")!,
            name: "Saved Training Bowl",
            servings: 3,
            ingredients: [],
            notes: "A saved web recipe summary.",
            source: MealLogSource.webImport,
            createdAt: savedAt,
            updatedAt: savedAt,
            webImport: RecipeWebImport(
                sourceURLString: "https://example.com/saved-training-bowl",
                ingredientLines: ["Oats", "Greek yogurt", "Blueberries"],
                macros: Macros(protein: 24, carbs: 42, fat: 6),
                micronutrients: Micronutrients()
            ),
            steps: [RecipeStep(text: "Follow the linked recipe.")]
        )
    }

    private func foodItem(name: String, servingSize: Double, servingUnit: String, macros: Macros) -> FoodItem {
        FoodItem(
            name: name,
            brandSource: nil,
            servingSize: servingSize,
            servingUnit: servingUnit,
            macros: macros,
            micronutrients: Micronutrients(),
            category: "test",
            source: .manual,
            tags: ["recipe"]
        )
    }
}

/// Minimal `ProximityHost` for the trust-policy regression test — the manager only reads the display name
/// and the trust vault, and delegates block checks to the vault so it is the single source of truth.
@MainActor
private final class RecipeRevokedKeyTestHost: ProximityHost {
    var proximityDisplayName: String { "Tester" }
    var trustedProximityPeers: [ProximityTrustedPeerRecord] { proximityTrustVault.trustedPeers }
    let proximityTrustVault = ProximityTrustVault()
    var proximityTrustStore: any ProximityTrustStore { proximityTrustVault }
    let proximityNamespace = ProximityNamespace.fernlet
    let proximityInstallBinding: any ProximityInstallBinding = FernletDeviceBindingAdapter()
    func makeProximityTrustPolicy() -> any ProximityTrustPolicy { FriendSessionTrustPolicy(vault: proximityTrustVault) }
    func isBlockedFingerprint(_ fingerprint: String) -> Bool {
        proximityTrustVault.isBlockedFingerprint(fingerprint)
    }
    func blockProximityPeer(signingPublicKey: Data) {
        proximityTrustVault.block(signingPublicKey: signingPublicKey)
    }
}
