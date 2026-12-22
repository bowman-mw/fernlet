import Foundation
import Testing
import FernletDomainModel

/// Grep-wall backstop for the S3 privacy wall (WI-4, Docs/Security-Hardening-Plan-2026-06-27.md).
///
/// The compiler wall (`DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR`) covers the package modules
/// `AIProviders`/`CloudKitSync`, but the AI prompt-builders that still live in the APP target are
/// outside the package, so the compiler wall cannot reach them. This test is their only backstop: it
/// scans every AI-facing source for any token that would mean it reached a sealed `Private*` store
/// directly instead of consuming the typed, de-identified `AIContext` payloads.
///
/// AI-facing files are DISCOVERED dynamically (any file that uses the Apple FoundationModels API), so a
/// new on-device-AI call site is auto-covered. A hard-coded FLOOR additionally pins the known boundary
/// files — including the de-identification types that do not themselves use the API — and fails loudly
/// if one is renamed/moved out of coverage (no silent fail-soft).
///
/// It also carries the proximity ↔ cloud rule (`proximityAndCloudSyncDoNotImportEachOther`), which the
/// compiler wall structurally CANNOT enforce: `CloudKit` is an SDK framework, and
/// `DIAGNOSE_MISSING_TARGET_DEPENDENCIES` only diagnoses missing dependencies on package targets.
struct S3BoundaryTests {
    /// Roots scanned for AI-facing sources: the whole app target (which lives OUTSIDE the compiler
    /// wall) plus the two package modules that build/relay AI payloads (belt-and-suspenders — these are
    /// already compiler-walled).
    ///
    /// Not `private`: `PowerOfTenBoundaryTests.everyAppTargetIsInTheListsOfItsBundleFiles()` requires every
    /// `App/` target here, since the compiler wall reaches none of them.
    static let scanRoots = [
        "App/Fernlet",
        "FernletKit/Sources/AIProviders",
        "FernletKit/Sources/AIContext",
        // AppServices hosts the meal-photo recognition path (Vision classifier + recognizer) that
        // composes an AI-bound meal description. These files carry no FoundationModels marker, so they
        // are pinned as floor files below; the root is scanned so the floor `locate` can reach them and
        // so any future AI-facing AppServices file is auto-covered.
        "FernletKit/Sources/AppServices",
        // The widget extension is standalone (it can't link the FernletKit umbrella, so it can't
        // reach a sealed store by construction) — scanned anyway as belt-and-braces so future
        // widget code can't silently grow an AI-facing file that names sealed tokens.
        "App/FernletWidgets",
        // The other three extensions, on the same terms: no AI-facing file today.
        "App/FernletShareExtension", "App/FernletMessagesExtension", "App/FernletFoodDownloader", "App/FernletWatch", "App/FernletWatchWidgets"
    ]

    /// Markers identifying an on-device-AI prompt builder (Apple FoundationModels API). Any Swift file
    /// under `scanRoots` containing one of these is treated as AI-facing and scanned.
    private static let aiMarkers = [
        "LanguageModelSession",
        "SystemLanguageModel",
        "@Generable",
        "import FoundationModels"
    ]

    /// Files that MUST always be covered even if they stop matching `aiMarkers` (the de-identification
    /// boundary types) plus the two app-resident prompt builders the old hard-coded list omitted. A
    /// missing floor file is a HARD failure — it means coverage silently dropped via a rename/move.
    private static let floorFiles = [
        "AIContextPayload.swift",            // the sanctioned de-identified AI egress payload
        "AIAuditLog.swift",                  // AI audit trail
        "MemoryAgent.swift",                 // memory -> AI de-identification gate
        "FoundationFoodSelection.swift",     // AIProviders prompt builder
        "LaunchPreparationService.swift",    // app-resident: memory -> AI launch path
        "FoundationDishDecomposition.swift", // app-resident prompt builder (previously uncovered)
        "FoodProductWebImporter.swift",      // app-resident prompt builder (previously uncovered)
        // The meal-photo recognition path composes a text meal description that feeds the AI cascade.
        // Neither file uses the FoundationModels API (no marker), so pin them explicitly — a rename/move
        // that drops them out of coverage is then a hard failure, not a silent gap (F1(a), §2.5).
        "MealPhotoRecognizer.swift",         // app-resident: composes the AI-bound meal description
        "FoodImageClassifier.swift",         // AppServices: Vision classifier feeding that description
        // Since 2026-12-12 the on-device model itself may read the ONE meal photo a person asks Fernlet to
        // identify. The reader takes that picture as an argument and may name no photo store;
        // `MealPhotoPrivacyTests` holds the rest of the rule (one file, the `picture` tier, never a server).
        "FoundationMealPhotoReader.swift",   // AIProviders: the one place a picture reaches a model
        "MealPhotoReading.swift",            // AIProviders: the seam the app hands that picture through
        "MealPhotoPayload.swift"             // the sanctioned words that go with the picture
    ]

    /// Tokens naming a raw sealed/private store type, repository, controller, sealed value type, or a
    /// direct sealed-module import. An AI-facing file containing any of these has reached past the
    /// `AIContext` de-identification boundary, which the S3 wall forbids.
    private static let forbiddenPrivateStoreTokens = [
        // Sealed narrative/log stores, repositories + the private persistence controller.
        "PrivatePersistenceController",
        "MenstrualNarrativeRepository", "JournalNarrativeRepository", "IntimacyLogRepository",
        "WorryNarrativeRepository",
        "MenstrualNarrative", "JournalNarrative", "IntimacyLog", "WorryNarrative",
        // Raw cycle/intimacy value types — must travel only as de-identified AIContext payloads.
        // `CycleRecord` also matches its repository, its store and every type spelled from it.
        "CyclePhase", "CycleDayEntry", "UserLoggedCycleEvent", "PeriodTrackerStore", "IntimacyLogStore", "CycleRecord",
        // The sealed body tallies (World bodybuilding, round 7): bathroom visits and free-meal tags.
        "BodyDayTally", "BodyTallyRepository", "BodyTallyStore",
        // The Core memories a person kept private (G9-3): their sealed repository, its seam, page and
        // the app's funnel. A private memory never reaches an AI prompt.
        "PrivateMemoryRepository", "PrivateMemoryStoring", "PrivateMemoryPage", "PrivateMemoryVault",
        "privateMemories", "keepMemoryPrivate",
        // Sealed media stores + the pending-narrative buffer/payload and its storage scope.
        "PrivateMediaStore", "MealPhotoStore", "ProgressPhotoStore", "PendingNarrativeBuffer", "PendingNarrativePayload",
        "PendingNarrativeStorageScope",
        // The disposable camera's photos on your own (World build, 2026-10-24): never handed to the AI.
        "SoloCameraPhotoStore", "SoloCameraRoll",
        // Raw tier-two behavioral memory record (WI-7b). `TierTwoMemoryRecord` lives in
        // `FernletDomainModel`, a direct dependency of BOTH walled consumers — so the compiler wall
        // cannot keep it out of an AI prompt builder. AI may only receive `MemoryAgent`'s de-identified
        // String projection (recency/confidence/diagnostic-filtered + char-capped), never the raw
        // record. Naming the type in any AI-facing file OTHER than the sanctioned `MemoryAgent` gate
        // (see `sanctionedGateExemptions`) means a builder reached past that boundary.
        "TierTwoMemoryRecord",
        // Any direct import of a sealed module — the highest-value check: it fails a reach into a
        // sealed store regardless of which type is named.
        "import PrivateHealthStore", "import PrivateMemoryStore",
        "import PrivateMediaStore", "import PrivateStoreCore"
    ]

    /// Per-file token exemptions for the *sanctioned* de-identification gate(s). A gate is allowed to
    /// name the raw type it gates on — that is its entire job — while every OTHER forbidden token stays
    /// enforced for that file (so the gate still cannot, e.g., `import PrivateHealthStore`).
    ///
    /// `MemoryAgent` is the sole sanctioned reader of raw `TierTwoMemoryRecord`s: `filteredContext`
    /// projects them down to a recency/confidence/diagnostic-filtered, char-capped String before any
    /// prompt sees them. Exempting only the `TierTwoMemoryRecord` token here keeps the gate green while
    /// still flagging any NEW AI-facing file that reaches the raw record directly.
    private static let sanctionedGateExemptions: [String: Set<String>] = [
        "MemoryAgent.swift": ["TierTwoMemoryRecord"]
    ]

    @Test func aiFacingSourcesCannotReachRawPrivateStoreTypes() throws {
        let repoRoot = RepoRoot.url

        // 1) Discover AI-facing sources by marker across the scan roots (keyed by path to dedupe).
        var covered: [String: URL] = [:]
        for root in Self.scanRoots {
            let rootURL = repoRoot.appendingPathComponent(root)
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                guard let source = try? String(contentsOf: url, encoding: .utf8) else { continue }
                if Self.aiMarkers.contains(where: { source.contains($0) }) {
                    covered[url.path] = url
                }
            }
        }

        // 2) Pin the floor. A missing floor file is a hard failure (coverage silently dropped).
        for name in Self.floorFiles {
            if let url = locate(name, under: Self.scanRoots, repoRoot: repoRoot) {
                covered[url.path] = url
            } else {
                Issue.record("S3 grep-wall floor file '\(name)' not found under \(Self.scanRoots) — renamed/moved? Coverage dropped.")
            }
        }

        // Discovery must never collapse to empty (a broken root would otherwise pass vacuously).
        #expect(!covered.isEmpty, "S3 grep-wall discovered zero AI-facing files — discovery is broken.")

        // 3) Scan every covered file for forbidden sealed-store tokens, minus any token the file is the
        //    sanctioned gate for (e.g. MemoryAgent may name TierTwoMemoryRecord — every OTHER token still
        //    applies to it).
        for url in covered.values.sorted(by: { $0.path < $1.path }) {
            let source = try String(contentsOf: url, encoding: .utf8)
            let name = url.lastPathComponent
            let exempt = Self.sanctionedGateExemptions[name] ?? []
            let hits = Self.forbiddenTokens(in: source).filter { !exempt.contains($0) }
            #expect(
                hits.isEmpty,
                "\(name) must consume typed, de-identified AIContext payloads, not sealed-store token(s) \(hits)"
            )
        }
    }

    /// Fixture: prove the matcher actually catches a planted sealed-store token (so the scan above is
    /// not vacuously passing). A synthetic AI-facing source that reaches a sealed module/type is flagged;
    /// one that only names the sanctioned de-identified payload is clean.
    @Test func forbiddenTokenMatcherFlagsPlantedSealedTokens() {
        let leaky = """
        import FoundationModels
        import PrivateHealthStore
        @MainActor func build() {
            let session = LanguageModelSession()
            _ = CyclePhase.self
            _ = session
        }
        """
        let hits = S3BoundaryTests.forbiddenTokens(in: leaky)
        #expect(hits.contains("import PrivateHealthStore"))
        #expect(hits.contains("CyclePhase"))

        let clean = """
        import FoundationModels
        @MainActor func build() {
            let session = LanguageModelSession()
            _ = AIContextPayload.self
            _ = session
        }
        """
        #expect(S3BoundaryTests.forbiddenTokens(in: clean).isEmpty)
    }

    /// WI-7b: the raw `TierTwoMemoryRecord` is a forbidden token, and the sanctioned-gate exemption is
    /// scoped to exactly `MemoryAgent.swift` + exactly that token — so the de-identification gate stays
    /// green while any OTHER AI-facing file reaching the raw record is flagged, and the gate cannot use
    /// the exemption to smuggle a different sealed-store token.
    @Test func tierTwoMemoryRecordTokenIsGatedToMemoryAgentOnly() {
        let names = "func filteredContext(from m: [TierTwoMemoryRecord]) -> String { \"\" }"

        // The pure matcher flags the raw record type.
        #expect(S3BoundaryTests.forbiddenTokens(in: names).contains("TierTwoMemoryRecord"))

        // The sanctioned gate (MemoryAgent) is exempted for that one token -> clean.
        func hits(_ source: String, file: String) -> [String] {
            let exempt = S3BoundaryTests.sanctionedGateExemptions[file] ?? []
            return S3BoundaryTests.forbiddenTokens(in: source).filter { !exempt.contains($0) }
        }
        #expect(hits(names, file: "MemoryAgent.swift").isEmpty)

        // Any OTHER AI-facing file naming the raw record is still a wall breach.
        #expect(hits(names, file: "SomeFuturePromptBuilder.swift").contains("TierTwoMemoryRecord"))

        // The exemption is token-scoped: it does NOT let the gate reach a different sealed store.
        let leakyGate = "import PrivateHealthStore\nfunc f(_ m: [TierTwoMemoryRecord]) {}"
        #expect(hits(leakyGate, file: "MemoryAgent.swift").contains("import PrivateHealthStore"))
    }

    /// The proximity ↔ cloud separation, which the plan credits to the compiler wall but the compiler
    /// wall cannot enforce: `DIAGNOSE_MISSING_TARGET_DEPENDENCIES` diagnoses missing dependencies on
    /// PACKAGE targets, and `CloudKit` is an SDK framework — importing it needs no package edge, so it
    /// compiles clean from anywhere. This grep rule is the actual enforcement.
    ///
    /// Both directions matter, for different reasons:
    /// - ProximityKit must not import CloudKit. The mesh subsystem is the one place that holds
    ///   transport-verified peer identities and unsealed peer payloads; a CKDatabase call from inside
    ///   it would put that data on a server without passing the app-layer seal/dead-drop seam. The
    ///   heart dead-drop is the deliberate shape: FernletDomainModel declares `HeartDropTransporting`,
    ///   and the app injects CloudKitSync's implementation into the dead-drop service it builds
    ///   (`FernletStore.heartDropService`), so CloudKit only ever sees rotating day tags + ciphertext.
    ///   ProximityKit's own import is held by its own package tests, which travel with it: the platform
    ///   wall's W1 (`ProximityPlatformNeutralityTests`) refuses CloudKit by name, as an import or a
    ///   `canImport`, whatever row is written (since ProximityKit plan step A1.1.15). The modules here
    ///   that ride it must not import CloudKit either, and this cell holds them.
    ///   `FernletProximityUI` is held to the same rule: its review screens left ProximityKit's `UI/`
    ///   folder (ProximityKit plan step A0.1) and still render held peer photos and peer names.
    ///   `FernletConnections` is too: it holds Fernlet's protocol identity and payload vocabulary, and
    ///   Fernlet's connection rules on top of the mesh: its session trust policies and its trust vault.
    ///   `FernletSocial` is too: it holds Fernlet's social features over the mesh, presence (the
    ///   manager that recognizes kept friends nearby by rotating pairwise tags and delivers in-person
    ///   hearts, and the pair secret and the tags themselves), the heart dead-drop (its service, sealer,
    ///   prekey store, outbox, dedup store, peer-bundle cache and sealed sidecars, whose one CloudKit
    ///   leg is the injected transport above), the mesh features its `FernletMeshFeatures` composes
    ///   over the engine (the session photos with their held corpus, wall and review, chat, the
    ///   session hearts and the heart ledger, the clothing shop, activities, the moderation report
    ///   relay and friend state's exchange), Fernlet's social records (moderation's ban store, ledger
    ///   and content hash, the closeness ledger, the friend-state cache) and the parked chat payload,
    ///   device-local by design, so a CloudKit call from inside it is how who is nearby, who reported
    ///   whom, who feels close, a friend's shared state and a session's photos and messages would
    ///   follow the user into iCloud.
    /// - CloudKitSync must not import ProximityKit. It is the walled sync module; reaching the identity
    ///   service or a wire payload type would let it sync something richer than the sealed blobs it is
    ///   allowed to carry, and would invert that injection seam. The same holds for
    ///   `FernletConnections`, the home of Fernlet's wire identity, its payload vocabulary and its
    ///   trust records, and for `FernletSocial`, the home of those device-local social records.
    /// - The household core (`FernletHousehold`, household step 2a) is held the same way, in both
    ///   directions. It never names CloudKit: its carrier lives behind `HouseholdTransporting` in
    ///   FernletDomainModel, as the dead-drop's lives behind `HeartDropTransporting`, so iCloud is handed
    ///   sealed records under opaque names and nothing else. And the two walled modules, CloudKitSync
    ///   and AIProviders, never import it, so neither ever sees a household row or a household key.
    ///
    /// Comments naming CloudKit are fine and expected (the dead-drop is documented in both modules) —
    /// only an actual `import` line is a breach.
    @Test func proximityAndCloudSyncDoNotImportEachOther() throws {
        let repoRoot = RepoRoot.url

        for (module, forbidden) in [
            ("FernletKit/Sources/FernletProximityUI", "CloudKit"),
            ("FernletKit/Sources/FernletConnections", "CloudKit"),
            ("FernletKit/Sources/FernletSocial", "CloudKit"),
            ("FernletKit/Sources/CloudKitSync", "ProximityKit"),
            ("FernletKit/Sources/CloudKitSync", "FernletConnections"),
            ("FernletKit/Sources/CloudKitSync", "FernletSocial"),
            ("FernletKit/Sources/FernletHousehold", "CloudKit"),
            ("FernletKit/Sources/CloudKitSync", "FernletHousehold"),
            ("FernletKit/Sources/AIProviders", "FernletHousehold")
        ] {
            let moduleURL = repoRoot.appendingPathComponent(module)
            var scanned = 0
            guard let enumerator = FileManager.default.enumerator(at: moduleURL, includingPropertiesForKeys: nil) else {
                Issue.record("Could not enumerate \(module) — moved or renamed? The proximity/cloud wall is unenforced.")
                continue
            }
            for case let url as URL in enumerator where url.pathExtension == "swift" {
                let source = try String(contentsOf: url, encoding: .utf8)
                scanned += 1
                let offending = Self.importedModules(in: source).filter { $0 == forbidden }
                #expect(
                    offending.isEmpty,
                    "\(url.lastPathComponent) imports \(forbidden) — \(module) must reach it only through an injected seam (e.g. HeartDropTransporting), never directly."
                )
            }
            // A broken path would otherwise pass vacuously.
            #expect(scanned > 0, "Scanned zero Swift files under \(module) — discovery is broken.")
        }
    }

    /// Fixture: the import matcher sees real import lines (including attributed ones) and does NOT see
    /// a module named in prose, in a string, or as part of a longer module name.
    @Test func importMatcherSeesOnlyRealImports() {
        #expect(S3BoundaryTests.importedModules(in: "import CloudKit").contains("CloudKit"))
        #expect(S3BoundaryTests.importedModules(in: "  @preconcurrency import CloudKit  ").contains("CloudKit"))
        #expect(S3BoundaryTests.importedModules(in: "@testable import ProximityKit").contains("ProximityKit"))
        #expect(S3BoundaryTests.importedModules(in: "import CloudKit.CKDatabase").contains("CloudKit"))

        #expect(!S3BoundaryTests.importedModules(in: "// the CloudKit dead-drop (Increment 3)").contains("CloudKit"))
        #expect(!S3BoundaryTests.importedModules(in: "/// Set by CloudKitSync's HeartDropCloudTransport").contains("CloudKit"))
        #expect(!S3BoundaryTests.importedModules(in: "import CloudKitSync").contains("CloudKit"))
        #expect(!S3BoundaryTests.importedModules(in: #"let s = "import CloudKit""#).contains("CloudKit"))
    }

    /// The modules `source` imports: the first path component of every `import` DECLARATION, so
    /// submodule imports (`import CloudKit.CKDatabase`) still report their top-level module while a
    /// longer module name (`CloudKitSync`) is never confused for it. Attribute prefixes
    /// (`@preconcurrency`, `@testable`) are tolerated; anything after a leading `//` is not an import.
    static func importedModules(in source: String) -> Set<String> {
        var modules: Set<String> = []
        for line in source.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.hasPrefix("//") else { continue }
            var tokens = trimmed.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            while let first = tokens.first, first.hasPrefix("@") { tokens.removeFirst() }
            guard tokens.first == "import", tokens.count >= 2 else { continue }
            modules.insert(tokens[1].split(separator: ".").map(String.init).first ?? tokens[1])
        }
        return modules
    }

    /// F12: identifier-boundary matching must NOT fire on a sealed token embedded in a longer,
    /// unrelated identifier (the source of false-positive CI hard-fails), but MUST still catch the
    /// sealed symbol used as a whole identifier or qualified member access.
    @Test func forbiddenTokenMatcherIgnoresSubstringsOfLongerIdentifiers() {
        // Benign longer identifiers that merely CONTAIN a forbidden token as a substring → no hit.
        #expect(S3BoundaryTests.forbiddenTokens(in: "let x = CyclePhaseResolver()").isEmpty)
        #expect(S3BoundaryTests.forbiddenTokens(in: "protocol JournalNarrativeStoring {}").isEmpty)
        #expect(S3BoundaryTests.forbiddenTokens(in: "struct IntimacyLogFormatter {}").isEmpty)

        // Real whole-identifier uses → still flagged.
        #expect(S3BoundaryTests.forbiddenTokens(in: "let p: CyclePhase = .follicular").contains("CyclePhase"))
        #expect(S3BoundaryTests.forbiddenTokens(in: "PrivateHealthStore.MenstrualNarrative.self")
            .contains("MenstrualNarrative"))
        #expect(S3BoundaryTests.forbiddenTokens(in: "import PrivateMemoryStore").contains("import PrivateMemoryStore"))
    }

    /// The forbidden sealed-store tokens present in `source`, matched at IDENTIFIER BOUNDARIES so a
    /// token never fires as a substring of a longer, unrelated identifier (e.g. `CyclePhase` must not
    /// match `CyclePhaseResolver`; `JournalNarrative` must not match `JournalNarrativeStoring`). This
    /// removes false-positive CI hard-fails while still catching every real use of the sealed symbol
    /// (real uses appear as whole identifiers or `import X` lines). Pure + testable.
    static func forbiddenTokens(in source: String) -> [String] {
        forbiddenPrivateStoreTokens.filter { containsAtIdentifierBoundary(source, $0) }
    }

    /// True iff `token` occurs in `source` NOT flanked by identifier characters ([A-Za-z0-9_]) on its
    /// alphanumeric ends — i.e. as a whole symbol, not embedded in a longer identifier. Boundary hits
    /// are a strict subset of plain-substring hits, so this can only ever REMOVE false positives; it
    /// never lets a real whole-identifier breach slip through.
    static func containsAtIdentifierBoundary(_ source: String, _ token: String) -> Bool {
        guard !token.isEmpty else { return false }
        let chars = Array(source)
        let tok = Array(token)
        guard chars.count >= tok.count else { return false }
        func isIdentifierChar(_ c: Character) -> Bool { c == "_" || c.isLetter || c.isNumber }
        for start in 0...(chars.count - tok.count) where Array(chars[start..<(start + tok.count)]) == tok {
            let leftIsIdentifier = start > 0 && isIdentifierChar(chars[start - 1])
            let rightIndex = start + tok.count
            let rightIsIdentifier = rightIndex < chars.count && isIdentifierChar(chars[rightIndex])
            if !leftIsIdentifier && !rightIsIdentifier { return true }
        }
        return false
    }

    /// Finds the first file named `filename` under any of `roots`. Returns nil if absent (caller
    /// decides whether that is a hard failure).
    private func locate(_ filename: String, under roots: [String], repoRoot: URL) -> URL? {
        for root in roots {
            let rootURL = repoRoot.appendingPathComponent(root)
            guard let enumerator = FileManager.default.enumerator(at: rootURL, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in enumerator where url.lastPathComponent == filename {
                return url
            }
        }
        return nil
    }
}

// MARK: - G9-2: the recovery code's crypto stays out of the walled modules

extension S3BoundaryTests {
    /// The recovery code's word list, derivation and HPKE live in FernletCrypto, next to the escrow
    /// key's custody in the app. `CloudKitSync` carries only the opaque `RecoveryEscrowRecord`, and
    /// neither walled module may import FernletCrypto, so neither can name a recovery key.
    @Test func theWalledModulesNeverImportTheRecoveryCodesCrypto() throws {
        for module in ["FernletKit/Sources/CloudKitSync", "FernletKit/Sources/AIProviders"] {
            let url = RepoRoot.url.appendingPathComponent(module)
            let files = (FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? [])
                .filter { $0.pathExtension == "swift" }
            #expect(!files.isEmpty, "scanned zero Swift files under \(module)")
            for file in files {
                let source = try String(contentsOf: file, encoding: .utf8)
                #expect(!Self.importedModules(in: source).contains("FernletCrypto"), "\(file.lastPathComponent) imports FernletCrypto")
                #expect(!source.contains("RecoveryEscrowSeal.") && !source.contains("RecoveryCode("),
                        "\(file.lastPathComponent) names the recovery code's crypto")
            }
        }
    }
}
