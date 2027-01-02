// swift-tools-version: 6.2
import PackageDescription

// FernletKit — the local Swift package for the SPM module carve-up (plan §6).
// The layered DAG below (33 targets, one umbrella product) IS the S3 privacy
// wall: the walled AI (`AIProviders`) and iCloud-sync (`CloudKitSync`) targets
// have no dependency edge to the sealed `Private*` stores, and the build runs with
// `DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR` so a forbidden import is a
// hard build error (see Scripts/spm-wall-check.sh).
//
// `defaultIsolation(MainActor.self)` is set per target up front: MainActor
// isolation is NOT inherited from the app target's SWIFT_DEFAULT_ACTOR_ISOLATION
// build setting, so SPM targets must opt in explicitly (plan §7).
// `defaultLocalization` is what lets a target own a `Localizable.xcstrings` and
// resolve `String(localized:bundle: .module)` against it. It is declared here for
// the whole package; a module only gains a catalog once it actually has one, and
// until then every lookup falls through to the English literal in the code.
//
// NOTE for anyone adding module strings: inside a package, BOTH `String(localized:)`
// and SwiftUI's `LocalizedStringKey` resolve against `Bundle.main` unless
// `bundle: .module` is passed — and getting that wrong FAILS SILENTLY (the string
// simply stays English forever). `Tests/FernletTests/LocalizationBoundaryTests` is
// the grep-wall that makes the omission a test failure instead.
let package = Package(
    name: "FernletKit",
    defaultLocalization: "en",
    // iOS 27 is the floor the app claims. It is a string because `.v27` needs tools version 6.4, and this
    // manifest has no other use for that.
    // macOS 26 is declared package-wide, which is how SwiftPM declares a platform. The Mac-ready set
    // builds for it: the eleven modules a Mac host of Fernlet's will need (FernletFoundation,
    // FernletCrypto, FernletDomainModel, FernletScoring, FernletExchange, FoodCatalog, FernletUI, FernletLook, FernletExerciseArt, FernletCoachLink and FernletCoachPairing), each named
    // in the `MacReady` product, which Scripts/macos-build-check.sh builds on every push (plan step
    // A0.6). ProximityKit builds for macOS in its own repository, whose CI builds and tests it there
    // (plan step A1.3). Every other target is iOS-only until a plan step says otherwise.
    // watchOS 27 is declared for the same reason and as narrowly: the Apple Watch app links the
    // `WatchReady` product and nothing else here, and Scripts/watchos-build-check.sh builds it.
    platforms: [
        .iOS("27.0"),
        .macOS(.v26),
        .watchOS("27.0"),
    ],
    products: [
        // The app and its tests link the umbrella product, and ProximityKit's own product from its
        // repository beside it (an umbrella names its own targets only, so it carries no remote one).
        // An extension that needs only a portable exchange boundary links `FernletExchangeWire` directly,
        // avoiding the app's wider module graph and the domain model.
        .library(name: "FernletKit", targets: ["FernletFoundation", "FernletCrypto", "WebScrapingKit", "FernletDomainCore", "FernletDomainWords", "FernletDomainWire", "FernletDomainModel", "FernletExchangeWire", "FernletExchange", "FernletScoring", "FoodCatalog", "FernletPersistence", "LocalPersistence", "PrivateStoreCore", "PrivateHealthStore", "PrivateMemoryStore", "PrivateMediaStore", "PeriodContextBridge", "AIContext", "AIProviders", "CloudKitSync", "StoreCore", "DiaryStore", "HealthKitGateway", "FernletLock", "FernletLockUI", "AppServices", "FernletUI", "FernletProximityUI", "FernletConnections", "FernletSocial", "WorldMapStore", "FernletHousehold", "FernletLook", "FernletExerciseArt", "FernletCoachLink", "FernletCoachPairing"]),
        .library(name: "FernletExchange", targets: ["FernletExchange"]),
        // The half of the exchange core the Messages extension links: the packets, the envelope and the
        // App Group stores, over `FernletDomainCore` and `FernletDomainWire`. `FernletExchange` names the domain model,
        // which a Swift binary would carry whole (about 5 MB a slice), for what only the iPhone app
        // calls. MessagesExtensionBoundaryTests pins that the extension links this product and no other.
        .library(name: "FernletExchangeWire", targets: ["FernletExchangeWire"]),
        // The narrow products the Coach app links, one module each, so it never links the umbrella and
        // with it the sealed stores, sync, AI or Health modules.
        .library(name: "FernletDomainModel", targets: ["FernletDomainModel"]),
        .library(name: "FernletScoring", targets: ["FernletScoring"]),
        .library(name: "FoodCatalog", targets: ["FoodCatalog"]),
        .library(name: "FernletUI", targets: ["FernletUI"]),
        .library(name: "FernletLook", targets: ["FernletLook"]),
        .library(name: "FernletExerciseArt", targets: ["FernletExerciseArt"]),
        .library(name: "FernletCoachLink", targets: ["FernletCoachLink"]),
        .library(name: "FernletCoachPairing", targets: ["FernletCoachPairing"]),
        // The Mac-ready set, each module named: FernletFoundation, FernletCrypto, FernletDomainModel,
        // FernletScoring, FernletExchange, FoodCatalog, FernletUI, FernletLook, FernletExerciseArt,
        // FernletCoachLink and FernletCoachPairing, which a Mac host of Fernlet's (workstream B, the Coach app) needs. Each is named rather than
        // reached through an edge, so each one's Mac build is checked on its own.
        // Scripts/macos-build-check.sh builds this product's scheme for native macOS on every push, and
        // ProximityPlatformBoundaryTests pins this line. No app target links it.
        .library(name: "MacReady", targets: ["FernletFoundation", "FernletCrypto", "FernletDomainModel", "FernletScoring", "FernletExchange", "FoodCatalog", "FernletUI", "FernletLook", "FernletExerciseArt", "FernletCoachLink", "FernletCoachPairing"]),
        // The Apple Watch app's one product (watch plan step 8): the portable value types and nothing
        // that stores, syncs, seals or reads Health. Since 2027-01-01 without the domain model, which a
        // binary would carry whole (about 5 MB a slice): its value types come from `FernletDomainCore`
        // and the sixteen words it draws from `FernletDomainWords`. WatchBoundaryTests pins this line
        // and that the FernletWatch target links no other product.
        .library(name: "WatchReady", targets: ["FernletFoundation", "FernletDomainCore", "FernletDomainWords"]),
        // The Apple Watch widgets' one product: the shared file's helpers and the companion state token,
        // without the domain model. A binary keeps every type of each module it links, so linking
        // `WatchReady` for one enum cost the widgets 4.4 MB a slice (app size audit, 2027-01-01).
        // WatchBoundaryTests pins this line and that the FernletWatchWidgets target links no other product.
        .library(name: "WatchWidgetsReady", targets: ["FernletFoundation", "FernletDomainCore"]),
    ],
    dependencies: [
        // CryptoSwift supplies the memory-hard Scrypt KDF used by FernletLock's passphrase
        // derivation (the one third-party package the carve-up needs), from Fernlet's fork: upstream
        // 1.10.0 with only Package.swift's iOS floor raised to 26.0, so swiftc signs class_ro_t for
        // arm64e and ld keeps that flag on the app image (Docs/Enhanced-Security.md). Pinned exactly,
        // as the app target's pbxproj reference pins it, so SPM resolves a single shared CryptoSwift
        // (CIGateSelectorBoundaryTests holds all four spellings to the tag's commit).
        .package(url: "https://github.com/bowman-mw/CryptoSwift", exact: "1.10.0-fernlet.2"),
        // ProximityKit, the peer-to-peer subsystem ([S]: the radios, identity, the signed envelope,
        // sealing and replay, the session coordinator, ranging, the protocol namespace its host
        // supplies, the routed mesh engine, the presence radio and the one-to-one pair session), from
        // its own repository since plan step A1.3. Pinned exactly, as the app target's pbxproj
        // reference pins it, so the workspace and `-project` resolve one revision
        // (CIGateSelectorBoundaryTests holds both Package.resolved files to the same pin). It depends on
        // nothing; FernletProximityUI, FernletConnections and FernletSocial depend on its product, never
        // the reverse.
        .package(url: "https://github.com/bowman-mw/proximitykit", exact: "0.5.0"),
    ],
    targets: [
        .target(
            name: "FernletFoundation",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 0 — pure sealing primitives (CryptoKit only). References no
        // FernletFoundation symbols, so it declares no in-package dependency.
        .target(
            name: "FernletCrypto",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 0 — shared web-scraping substrate + the private-browsing URLSession.
        // ZERO in-package dependencies, pure Foundation, and it must STAY that way:
        // the walled `AIProviders` depends on this target, so every edge added here
        // is inherited by walled AI code. That is precisely why this is its own
        // module rather than helpers bolted onto FernletFoundation — routing
        // AIProviders through FernletFoundation to reach two regex helpers would
        // also have handed it KeychainHelpers/StoragePreferences. Nothing here can
        // reach a Private* store because nothing here can reach anything at all.
        //
        // Also the single home of `EphemeralWebSession`, the no-cookie/no-cache/
        // no-credential URLSession that BOTH web importers fetch through (the
        // "private tab" guarantee, Docs/No-Tracking-Wall.md §2a).
        //
        // NO defaultIsolation(MainActor.self): pure nonisolated statics, called from
        // the MainActor-default app target, from MainActor-default AIProviders, and
        // from off-main parsing paths alike.
        .target(
            name: "WebScrapingKit"
        ),
        // World build only (branch world-ui, never main): the live-map Home's geometry and, from later
        // steps, its device-only location stores (sealed with FernletCrypto's purposes, keyed through
        // FernletFoundation's keychain helpers). NOT a dependency of
        // CloudKitSync, AIProviders, AIContext, FernletSocial or FernletConnections, so the strict
        // build (Scripts/spm-wall-check.sh) fails any of them that imports it.
        .target(
            name: "WorldMapStore",
            dependencies: ["FernletCrypto", "FernletFoundation"]
        ),
        // Layer 1 — the portable domain value types (nutrition/workout/wellbeing/
        // companion + settings aggregate, WorkoutProgram, FoodItemSearch). Color
        // stripped (lives in FernletUI). Uses FernletDate from FernletFoundation.
        //
        // NO defaultIsolation(MainActor.self): this target is pure value types with
        // zero @Observable/MainActor members, so per plan §7 it stays on the package
        // default (nonisolated). Uniform nonisolation is required because these
        // value types cross-reference each other's statics/inits (e.g. FernletSettings
        // defaults reference WorkoutProfile.fullGym / FernletShortcut.defaultQuickLog);
        // a mixed MainActor/nonisolated split produces cross-actor errors. It is also
        // the correct portability stance for the [C] shared core.
        .target(
            name: "FernletDomainModel",
            dependencies: ["FernletFoundation", "FernletDomainCore", "FernletDomainWords", "FernletDomainWire"]
        ),
        // Layer 0 — the few domain tokens a small target (the Apple Watch widgets) needs without the
        // whole domain model: frozen raw values only, no display strings, no resources. ZERO in-package
        // dependencies. FernletDomainModel re-exports it, so nothing else imports it by name. Builds
        // for iOS, macOS and watchOS. Nonisolated, like the domain model.
        // Since 2027-01-01 it also holds the value types the Apple Watch app counts a guided run with
        // (a lift's tempo, the heart-rate counters, the load and last-rep tokens), which links it through
        // `WatchReady` in place of the domain model.
        .target(
            name: "FernletDomainCore"
        ),
        // Layer 0 — the few words of the domain model a small target (the Apple Watch app) draws
        // without linking it: the words of a lift's tempo and the six moods' labels, as extensions of
        // FernletDomainCore's types, with their own string catalog (`bundle: .module`). Depends on
        // FernletDomainCore alone. FernletDomainModel re-exports it, so nothing else imports it by
        // name. Builds for iOS, macOS and watchOS. Nonisolated, like the domain model.
        .target(
            name: "FernletDomainWords",
            dependencies: ["FernletDomainCore"]
        ),
        // Layer 0 — the two wire formats a Messages card carries, as stored and encoded: the coach plan
        // (`CoachPlan` and what it is made of) and the shared recipe (`SharedRecipePayload` and what it is
        // made of), with their limits and bounded decodes. No strings, no resources. Depends on
        // FernletDomainCore alone (a prescribed weight's unit). FernletDomainModel re-exports it and keeps
        // what reads a catalogue or draws words as extensions. It is a module of its own, and not part of
        // FernletDomainCore, so the Apple Watch app and its widgets do not carry its type records
        // (measured 2027-01-01: about 250 KB a slice each). Builds for iOS, macOS and watchOS. Nonisolated.
        .target(
            name: "FernletDomainWire",
            dependencies: ["FernletDomainCore"]
        ),
        // Portable packets, card metadata, and serverless Messages envelopes, with the App Group stores
        // the Messages extension and the app share. Its product is the only FernletKit dependency the
        // Messages extension receives: Foundation, CryptoKit, Compression, FernletDomainCore and
        // FernletDomainWire only, never the domain model, a store, sync, HealthKit, Proximity, or a
        // private module. Builds for iOS and the Mac. Nonisolated.
        .target(
            name: "FernletExchangeWire",
            dependencies: ["FernletDomainCore", "FernletDomainWire"]
        ),
        // What only the iPhone app and the Coach app call of the exchange core: a packet built from a saved
        // recipe or a planned workout, and the two questions a shared workout's lines ask the exercise
        // catalogue. Re-exports FernletExchangeWire, so `import FernletExchange` names the packets too.
        .target(
            name: "FernletExchange",
            dependencies: ["FernletDomainModel", "FernletExchangeWire"]
        ),
        // Layer 1 — a coach's plan or recipe as a fernlet.com link, written by the Coach app and read by
        // Fernlet. It reuses FernletExchange's DEFLATE and base64url (`package` there) and its recipe
        // validator, and FernletCoachPairing signs and checks with the coach's key. It must never depend on
        // any `Private*`, `AIProviders`, `CloudKitSync` or HealthKit-holding module. Builds for iOS and the Mac; in `MacReady`. Nonisolated.
        .target(
            name: "FernletCoachLink",
            dependencies: ["FernletDomainModel", "FernletExchange", "FernletCoachPairing"]
        ),
        // Layer 0 — the rules by which a coach's device and a trainee's phone pair in person and then hand
        // things over, for both sides, and the bytes they send: Fernlet runs the phone's side, the Coach
        // app the coach's. Foundation and CryptoKit only. ZERO in-package dependencies, and it must STAY
        // that way: no radio, no store, no screen and nothing on either side of the S3 wall. Builds for
        // iOS and the Mac; in `MacReady`. Nonisolated.
        .target(
            name: "FernletCoachPairing"
        ),
        // Layer 1 — scoring/goal-weight/meal-parse/workout-plan engine + the
        // abstract period-scoring SIGNAL types that scoring consumes (the raw→
        // abstract conversion stays up in PeriodContextBridge). Pure logic, no
        // @Observable, so NO defaultIsolation (nonisolated, like DomainModel).
        .target(
            name: "FernletScoring",
            dependencies: ["FernletFoundation", "FernletDomainModel"]
        ),
        // Layer 1.5 — the SwiftUI design system: theme palette + hex parsing
        // (FernletTheme), type roles/fonts/metrics/motion (FernletDesignSystem),
        // the adaptive color tokens + screen/sheet primitives (FernletUIComponents,
        // FernletPrimitives), and the domain-enum color extensions (ModelColors —
        // the §5a strip re-added package-side). Depends only on DomainModel;
        // deliberately NO app-navigation types (FernletTab/FernletSheet stay in the
        // app). MainActor: SwiftUI surface. Builds for iOS and the Mac. Fonts resolve by
        // PostScript name: the files are resources here, registered by the host app's
        // `FernletFonts.register()` at launch. The UI sounds are resources here too; the
        // `fernlet-cue-*` files stay in the app, where the system looks up a notification's sound.
        .target(
            name: "FernletUI",
            dependencies: ["FernletDomainModel"],
            resources: [
                // The ten faces and their SIL Open Font License texts (FernletFonts).
                .process("Resources/Fonts"),
                // The seven game sounds (FernletSound).
                .process("Resources/Sounds"),
            ],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 1.5 — Fernlet's look, shared with the Coach app: colours, sprites and dish art.
        // It must never depend on any `Private*`, `AIProviders`, `CloudKitSync`, HealthKit-holding or
        // location-history module (`WorldMapStore`). Builds for iOS and the Mac; in `MacReady`.
        .target(
            name: "FernletLook",
            dependencies: ["FernletFoundation", "FernletDomainModel", "FernletUI"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 1.5 — the exercise animations and the demonstration tile, shared with the Coach app.
        // The same wall position as `FernletLook`. Builds for iOS and the Mac; in `MacReady`.
        .target(
            name: "FernletExerciseArt",
            dependencies: ["FernletFoundation", "FernletDomainModel", "FernletUI"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 2 — persistence contract: FernletRepository protocol + the
        // FernletSnapshot aggregate + the cycle-strip (forStorage factory). Pure
        // value types/protocol, nonisolated (no defaultIsolation).
        .target(
            name: "FernletPersistence",
            dependencies: ["FernletDomainModel"]
        ),
        // Layer 2 — Foundation-only LocalFernletRepository + LocalFernletDatabase
        // + *LogRecord DTOs + the derived-signal/Tier-2 engines (kept here since
        // they are tightly coupled to the DB derived-table rebuild). Nonisolated.
        .target(
            name: "LocalPersistence",
            dependencies: ["FernletFoundation", "FernletDomainModel", "FernletScoring", "FernletPersistence"]
        ),
        // Layer 1 — USDA food search/scoring + dish lexicon. Owns the bundled
        // read-only resources (loaded via Bundle.module, NOT Bundle.main). Pure
        // services (nonisolated), so no defaultIsolation.
        .target(
            name: "FoodCatalog",
            dependencies: ["FernletFoundation", "FernletDomainModel", "FernletScoring"],
            // DishTemplates.json + DishTemplateLexicon stay in the app target:
            // DishTemplateLexicon.resolve assembles meals via the @MainActor,
            // AI-coupled app service MealBuilder, so it can't live in this
            // nonisolated layer-1 module. Only FoodCatalog.sqlite is owned here.
            resources: [
                .copy("Resources/FoodCatalog.sqlite"),
                // Hand-authored good-sources table for the F2 micronutrient nudge
                // (CuratedNutrientSources). Small read-once JSON, loaded via Bundle.module.
                .copy("Resources/CuratedNutrientSources.json"),
                // The 26 zero-energy SR Legacy foods the committed catalog's build dropped (salt,
                // baking soda, waters, teas), served beside it by BundledFoodSupplement.
                // Regenerated only by Scripts/food-catalog/sr_zero_energy_supplement.py.
                .copy("Resources/FoodCatalogSupplement.json"),
                // The alcohol grams of the catalog's drinks and the 19 spirits its builds left out
                // (BundledAlcohol). Regenerated only by Scripts/food-catalog/alcohol_figures.py.
                .copy("Resources/FoodCatalogAlcohol.json"),
                // The generic layers unioned in by FoodCatalog.bundled (BundledFoodLayers): FNDDS
                // 2021-2023's survey foods the base lacks, and the Canadian Nutrient File 2026 foods.
                // Regenerated only by Scripts/food-catalog/generic_layers.py.
                .copy("Resources/FoodCatalogSurvey.sqlite"),
                .copy("Resources/FoodCatalogCNF.sqlite"),
                // Regional foods (RegionalFoods): Spain's from AESAN's labels and the dishes Fernlet worked out.
                // Regenerated only by Scripts/food-catalog/regional_layer.py.
                .copy("Resources/FoodCatalogRegional.sqlite"),
                // The built-in foods' names in each language beyond English, drawn by FoodNames and never an
                // identity. Built only by Scripts/food-catalog/food_names.py from FoodDataSource/FoodNames-*.json.
                .copy("Resources/FoodNames-es.sqlite"),
                .copy("Resources/FoodNames-de.sqlite"),
                .copy("Resources/FoodNames-fr.sqlite"),
                .copy("Resources/FoodNames-zh.sqlite"),
                .copy("Resources/FoodNames-vi.sqlite"),
                .copy("Resources/FoodNames-pt.sqlite"),
            ]
        ),
        // Layer 2.5 — shared sealed-storage substrate on the PROTECTED side of the
        // S3 wall. The sealed (local-only, never-iCloud) CoreData stack
        // (PrivatePersistenceController + the 4 sealed entities — MenstrualNarrative,
        // JournalNarrative, IntimacyLog, WorryNarrative — + the history
        // pruner) plus the pending-narrative buffer. Shared by BOTH PrivateHealthStore
        // and PrivateMemoryStore (the plan implicitly placed the controller in
        // PrivateHealthStore, but the journal repo + the lock service need it too)
        // and drained by FernletLock. This MUST stay off any module that
        // AIProviders/CloudKitSync import, or AI/sync code could reach the sealed
        // store — so it is its own protected-side target, not part of FernletFoundation.
        // Nonisolated: the nonisolated repositories (e.g. JournalNarrativeRepository)
        // call the pruner/controller directly, so a MainActor default would force
        // cross-actor hops. The static singleton is nonisolated(unsafe) (non-Sendable
        // CoreData container), matching its prior app-target behaviour.
        .target(
            name: "PrivateStoreCore",
            dependencies: ["FernletCrypto", "FernletFoundation", "FernletDomainModel"]
        ),
        // Layer 3 — sealed cycle/intimacy store (S3). PeriodTrackerStore (@Observable),
        // CyclePredictionEngine, MenstrualNarrativeRepository, IntimacyLogRepository +
        // the RAW cycle value types (CyclePhase, CycleDayEntry, UserLoggedCycleEvent, …).
        // Raw cycle types deliberately live HERE, not in FernletDomainModel: AIProviders
        // imports DomainModel, so exposing CyclePhase there would defeat the
        // PeriodContextBridge abstraction. Imports HealthKit ([S]) via a narrow injected
        // PeriodHealthKitServicing seam (the HealthKitService conformance stays app-side).
        // MainActor: PeriodTrackerStore is @Observable.
        .target(
            name: "PrivateHealthStore",
            dependencies: ["PrivateStoreCore", "FernletCrypto", "FernletFoundation", "FernletDomainModel"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 3 — sealed journal store (S3). Just the raw at-rest journal repository
        // (JournalNarrativeRepository). NONisolated (plain final class; its CoreData
        // performAndWait closures run nonisolated under strict concurrency). Note: the
        // memory "gatekeeper" MemoryAgent + the AIAuditLog sink are NOT here — they are
        // pure, AI-facing control plane (every AI provider calls them) and live in the
        // AIContext module, so placing them in this sealed module would have been an
        // AIProviders -> Private* wall violation.
        .target(
            name: "PrivateMemoryStore",
            dependencies: ["PrivateStoreCore", "FernletCrypto", "FernletFoundation", "FernletDomainModel"]
        ),
        // Layer 3 — at-rest GCM-sealed photo index (S3). PrivateMediaStore +
        // PrivateMediaKeyStore (keychain key provider) + UIImage helpers + MealPhotoStore,
        // hoisted out of the otherwise-black-box Proximity/ subtree. NONisolated (plain
        // structs/classes). No FernletCrypto dep — these seal via CryptoKit directly with
        // their own keychain key, not ColumnCrypto. FriendPhotoPayload (their wire DTO) was
        // hoisted to FernletDomainModel in the C1 prep. The SwiftUI FriendPhotoReviewSheet
        // lives in FernletProximityUI.
        .target(
            name: "PrivateMediaStore",
            dependencies: ["FernletCrypto", "FernletFoundation", "FernletDomainModel"]
        ),
        // Layer 4 — sanctioned egress. Converts RAW cycle data (CyclePhase, from
        // PrivateHealthStore) into the ABSTRACT period signals the scoring layer
        // consumes (PeriodPhaseSignal in FernletScoring); raw cycle types stay behind
        // this boundary. The app supplies non-sensitive wellbeing scores INTO the
        // bridge via its seam protocols (no upward edge). MainActor (@Observable bridge
        // + @MainActor seams); pure engines/value types marked nonisolated within.
        .target(
            name: "PeriodContextBridge",
            dependencies: ["PrivateHealthStore", "FernletScoring", "FernletFoundation", "FernletDomainModel"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 4 — sanctioned egress: the typed AI context payloads (the
        // de-identification contract). Pure Sendable DTOs — AIProviders consume ONLY
        // these typed payloads, never raw sealed data. deps [FernletDomainModel] (uses
        // AIDestination). Nonisolated.
        .target(
            name: "AIContext",
            dependencies: ["FernletDomainModel"]
        ),
        // Layer 5 — AI providers (FoundationModels). THE WALLED CONSUMERS. The on-device
        // Foundation-model inference files whose deps are cleanly satisfiable below the
        // wall. Dependency list OMITS every Private* store BY CONSTRUCTION, so no sealed
        // type (CyclePhase, JournalNarrative, MenstrualNarrativeRepository, PrivateMediaStore,
        // …) is nameable here — `import PrivateHealthStore` is a compile error. The only
        // path to sealed data is the typed AIContext payloads. MainActor.
        //
        // NOTE: three further AI files (FoundationDishDecomposition, FoodProductWebImporter,
        // LaunchPreparationService) remain in the app for now — they reference app-target
        // helpers (MealBuilder/DishTemplateLexicon, NutritionLabelScanner, FernletStore) that
        // a package module cannot import. They are verified sealed-free and grep-covered by
        // FernletTests/S3BoundaryTests, which discovers every FoundationModels-using app file
        // dynamically and pins these three as a hard floor. Their move awaits helper extraction
        // (MealBuilder carve to FoodCatalog; a NutritionLabelScanning seam; a FernletStore launch seam).
        //
        // The `WebScrapingKit` edge (RecipeWebImporter's HTML/JSON-LD helpers + the
        // private-browsing URLSession) is wall-safe BY CONSTRUCTION: that target has
        // zero dependencies of its own, so it widens AIProviders' reachable surface by
        // exactly three pure-Foundation types and nothing else.
        .target(
            name: "AIProviders",
            dependencies: ["AIContext", "FernletDomainModel", "FernletScoring", "FoodCatalog", "WebScrapingKit"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 6 — iCloud-synced persistence. THE OTHER WALLED CONSUMER. The CoreData +
        // CloudKit repository, sync service, persistence controller, and the synced
        // SavedRecipe entity. Its dependency list OMITS every Private* store — the synced
        // blob must never name a sealed type (it references sealed entity names only as
        // string literals for iCloud EXCLUSION). Enforced as a hard error by the
        // DIAGNOSE_MISSING_TARGET_DEPENDENCIES=YES_ERROR build flag. MainActor.
        .target(
            name: "CloudKitSync",
            dependencies: ["FernletPersistence", "LocalPersistence", "FernletFoundation", "FernletDomainModel"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 7 — the central store-side services lifted out of the app target:
        // DerivedSignalsService/DerivedSignalsRebuilder (derived-signal rebuild),
        // SnapshotSaveCoordinator (debounced snapshot persistence), AIRetryQueueService
        // (meal-analysis retry queue), SavedRecipeService (saved-recipe state), and the
        // per-row ledger trio CoinLedgerService, MilestoneLedgerService, and
        // CustomItemService (append-only coin/milestone/custom-item stores). The
        // 7 service classes are individually @MainActor; DerivedSignalsRebuilder is a
        // plain nonisolated struct — so NO defaultIsolation(MainActor.self) here.
        // SavedRecipeService was inverted onto the SavedRecipeRepositoring protocol
        // (in FernletPersistence) so this module needs NO dependency on CloudKitSync.
        .target(
            name: "StoreCore",
            dependencies: ["FernletFoundation", "FernletDomainModel", "FernletScoring", "FernletPersistence", "LocalPersistence"]
        ),
        // Layer 8 — the portable diary slice carved out of the app's FernletStore. A pure
        // @Observable @MainActor store owning the diary state (day/settings/meals/journals/
        // memories/goals/workshop/foodItems/recipes/dailyScores/companionThought) + the pure
        // diary methods (scoring, meal/recipe/workout/journal-field/settings/care/load). It
        // depends ONLY on portable layers — NEVER any Private*/CloudKitSync/AIProviders/
        // HealthKit/Proximity/PeriodContextBridge module. The app-only collaborators (the 5
        // coordinators, proximity, snapshot machinery, retry/derived/saved-recipe services,
        // the period bridge) stay in the app-side FernletStore facade, which owns a DiaryStore
        // and forwards to it. Two injected closures decouple it from the facade:
        // `scheduleSnapshotSave` (→ the facade's SnapshotSaveCoordinator) and `periodAdjustment`
        // (→ the facade's PeriodContextBridge gate). MainActor: @Observable store.
        .target(
            name: "DiaryStore",
            dependencies: ["StoreCore", "FernletPersistence", "LocalPersistence", "FernletScoring", "FernletDomainModel", "FernletFoundation", "FoodCatalog"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 6 — HealthKit platform shim ([S]). HealthKitService (@MainActor),
        // WorkoutHealthKitSync, ActivityTypeCatalog + the seam types the app/store consume
        // (HealthKitServicing, WorkoutSyncContext, HealthCapability, Authorization*/HealthBodyProfile,
        // HealthKitCacheClearing, HealthAuthorizationPresentation). Depends on PrivateHealthStore for
        // the `extension HealthKitService: PeriodHealthKitServicing` seam conformance — that is an
        // ALLOWED edge (the wall only forbids AIProviders/CloudKitSync from reaching the Private*
        // stores, not the platform gateways). The concrete CoreDataHealthKitCacheCleaner STAYS in the
        // app (it needs CloudKitSync's PersistenceController + LocalPersistence's LocalFernletDatabase)
        // and is injected through the HealthKitCacheClearing seam via an app-set static provider, so
        // this target needs NO CloudKitSync/LocalPersistence edge. MainActor (@MainActor service +
        // @Observable HealthKitAuthorizationViewModel).
        .target(
            name: "HealthKitGateway",
            dependencies: ["PrivateHealthStore", "FernletDomainModel", "FernletFoundation"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
                // Swift 5 language mode (matching the app target's SWIFT_VERSION = 5.0 +
                // SWIFT_APPROACHABLE_CONCURRENCY) so HealthKit's `@Sendable` query completion
                // handlers that capture the non-Sendable observation `handler` closures keep
                // compiling exactly as they did in the app target. The handlers already hop to
                // `@MainActor` via `Task { @MainActor in … }` before touching any state, so this
                // is the source's original, behavior-identical concurrency contract — not a
                // relaxation introduced by the move.
                .swiftLanguageMode(.v5),
            ]
        ),
        // Layer 6 — app-lock platform shim ([S]). FernletLockService (@Observable @MainActor)
        // + its lock-state/credential/crypto-provider seam types. Drains the sealed
        // PendingNarrativeBuffer on unlock and defines FernletLockServicing: PeriodLockContext
        // (the PeriodLockContext seam is owned by PrivateHealthStore — a one-directional edge;
        // PrivateHealthStore never names FernletLock). Uses CryptoSwift's Scrypt directly. The
        // SwiftUI lock surface (FernletLockGate/FernletLockView/FernletLockSetupView/
        // FernletNumericPad) lives in the FernletLockUI module below; only the app's thin
        // OnboardingLockSetupView wrapper stays app-side. MainActor; crypto/date/uptime providers
        // are marked nonisolated within.
        .target(
            name: "FernletLock",
            dependencies: ["FernletCrypto", "FernletFoundation", "FernletDomainModel", "PrivateStoreCore", "PrivateHealthStore", "CryptoSwift"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 6 — assorted app platform services ([S]): NotificationService (UserNotifications),
        // WeatherKitService (@MainActor; WeatherKit + CoreLocation delegate), NutritionLabelScanner
        // (Vision/CoreImage OCR, nonisolated static helpers), and SharedRecipeImportQueue (App-Group
        // recipe-import queue + the RecipeDefinition(importedRecipe:) bridge, which needs AIProviders'
        // ImportedRecipe — a wall-legal downward edge). NO defaultIsolation: isolation is mixed
        // (WeatherKitService is explicitly @MainActor; the rest are nonisolated value types / off-main
        // Vision helpers), matching the FoodCatalog/StoreCore stance.
        .target(
            name: "AppServices",
            dependencies: ["FernletDomainModel", "AIProviders"]
        ),
        // Layer 6.5 — the lock SwiftUI surface (setup, unlock, numeric pad, and the
        // fernletLockGate modifier), moved out of the app so the lock feature is
        // module-complete (SPM carve-up §14 remaining item 2). Kept separate from
        // FernletLock (the service) so the design system stays a UI-only dependency
        // and the service target stays presentation-free.
        .target(
            name: "FernletLockUI",
            dependencies: ["FernletLock", "FernletUI", "FernletFoundation", "FernletDomainModel"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 6.5 — the in-person review screens (Docs/Plan-FernletCoach-ProximityKit-2026-10-01.md
        // step A0.1): FriendPhotoReviewSheet with its tile, the add-only Photos saver and the shared
        // save-failure alert, KeepFriendsPromptSheet, and FingerprintText, moved out of ProximityKit's
        // UI/ folder so ProximityKit carries no SwiftUI view and no FernletUI edge. Kept separate from
        // FernletUI so the design system stays free of the networking stack and of Photos; the edge
        // runs UI → ProximityKit, never the reverse. Deps: ProximityKit (the roster and name-display
        // types) + FernletSocial (the session-photo answer's failure the review sheet shows, a value of
        // the session photos' review; FernletSocial depends on no UI module, so the edge makes no
        // cycle) + FernletUI + FernletDomainModel (FriendPhotoPayload) +
        // FernletFoundation (the audit log) + FernletConnections (`ProximityNamespace.fernlet`, whose
        // mesh instance-name prefix the name display hides, and the name placeholders the screens
        // render through, `PeerNameDisplay.shown`). MainActor: SwiftUI surface, with the saver's
        // Photos-queue work marked nonisolated within.
        .target(
            name: "FernletProximityUI",
            dependencies: [.product(name: "ProximityKit", package: "proximitykit"), "FernletSocial", "FernletUI", "FernletDomainModel", "FernletFoundation", "FernletConnections"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 6.5 — Fernlet's connection rules on top of ProximityKit's mechanisms
        // (Docs/Plan-FernletCoach-ProximityKit-2026-10-01.md §3.2, owner decision O3). It holds
        // `ProximityNamespace.fernlet`, Fernlet's protocol identity (the 39 domain-separation labels and
        // the feature salts the core's pair secret consumes, the radios' service types, ALPNs,
        // heartbeat and presentation strings, the QR scheme, the payload vocabulary, the keychain rows,
        // the storage names, the log subsystem and the peer-name policy), byte-identical to the
        // literals Fernlet shipped; FernletDeviceBindingAdapter
        // (the install binding) and FernletAuditBridge (the audit sink); Fernlet's session rules
        // (FriendSessionTrustPolicy, CoachSessionTrustPolicy and CoachSessionContract,
        // FriendMintingReview, TrainerExportPayload, and the conversions of ProximityKit's session
        // audit into TrainerAuditEvent and of its session mode into ProximityMode); ProximityTrustVault,
        // Fernlet's trusted-peer records and audit rows; and the name placeholders, its extension of ProximityKit's PeerNameDisplay
        // (`Placeholder`, `shown`, `firstName`, `text(for:)`, over the identifier filter that stays
        // ProximityKit's), whose two phrases resolve against this module's own Localizable.xcstrings
        // (FernletConnectionsCopy, `bundle: .module`). ProximityKit can never name it: the edge runs
        // FernletConnections → ProximityKit, never the reverse. It also holds Fernlet's connection
        // profiles for ProximityKit's pair session: the recipe profile, `ProximityPairProfile.recipeShare(in:)`
        // (FernletPairProfiles); the coach profile and link purposes join it at C1 and C5. And it holds
        // Fernlet's typed view of the signed envelope's payload token (ProximityIdentityEnvelope+PayloadType:
        // `payloadType`, `isUnknownPayloadType`, the typed initializer and `signed`), which Fernlet's
        // features read and sign through over ProximityKit's raw token.
        // Deps: ProximityKit + FernletCrypto (DeviceBindingID, behind the adapter) +
        // FernletFoundation (FernletAuditLog, behind the bridge) + FernletDomainModel (PayloadType and
        // ProximityCapability, whose raw values the vocabulary reads, so each token keeps one spelling,
        // PayloadType also the envelope's typed view's cases; ItemNameModeration, whose name cap the
        // peer-name policy reads; and TrainerAuditEvent and ProximityTrustedPeerRecord with its
        // ProximityMode, the persisted records the vault builds and
        // keeps and the policies and the review read) + FernletCoachPairing (`CoachMeetingNames`, the
        // names both apps meet under, which `ProximityNamespace.coachMeeting` reads). MainActor default: the vault and the two trust
        // policies are main-actor classes, like the main-actor protocols, coordinator, managers and
        // store they serve, beside nonisolated value data and stateless seams (the namespace and its
        // vocabulary, the adapter, the bridge, the review, the export body, the audit and mode
        // conversions, the envelope's typed view and the name placeholders).
        .target(
            name: "FernletConnections",
            dependencies: [.product(name: "ProximityKit", package: "proximitykit"), "FernletCrypto", "FernletFoundation", "FernletDomainModel", "FernletCoachPairing"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Layer 6.5 — Fernlet's social features over ProximityKit's mechanisms
        // (Docs/Plan-FernletCoach-ProximityKit-2026-10-01.md §3.2, steps A0.4 and A0.5): the mesh
        // features and the composition that owns the routed mesh engine they ride (FernletMeshFeatures,
        // over the FernletSocialHost refinement: the session photos and their review, live-session chat,
        // the in-session hearts with the heart ledger, the clothing shop, Group Activities, the moderation
        // report relay, friend-state exchange, the capability list, the vouch list, the content layer and
        // FernletRoutedTypes, the routed-type rows the host hands the engine), the heart dead-drop (its
        // service, sealer, prekey store, outbox and dedup store, peer-bundle cache, sidecar seal,
        // storage scope and format census, the identity's heart-drop derivations, and the mesh stores'
        // keychain services derived beside the heart-drop service), presence (its manager, which drives
        // ProximityKit's presence radio and delivers in-person hearts, and the identity's presence pair
        // secret and epoch tag), moderation's ban store, ledger and content hash, the closeness ledger,
        // the friend-state cache and the parked live-session chat payload, none of which ProximityKit
        // holds (ProximityNamespaceBoundaryTests refuses any of their types there again); and recipe
        // sharing (its manager over ProximityKit's pair session, its diagnostics ring, which presence
        // shares, and its wire types). The edge runs FernletSocial → ProximityKit, never the
        // reverse. Deps:
        // ProximityKit (`IdentityService` with its fingerprint, pair-secret door, static key agreement,
        // signing and verification under the host labels `ProximityCryptographicPurpose`'s
        // `featureSignature(_:framing:)` mints and presence epoch clock, the envelope, the protected
        // sidecar, sealed-payload framing, the prekey bundle and the mesh storage scopes; the mesh engine
        // and its seams — the payload token door, the captured-slot feature send, the origination door,
        // the projection-handler and ledger-judge registrations, the session observer, the capability-list
        // provider and the vouch-list exchange — with the routed rows' column types, the body framing and
        // the generic content union; for presence the host seam, the presence engine with its peer
        // channel, the session coordinator with its public token send and manual commit, ranging, the
        // namespace gate, the observation loop and the peer-name coercion; for recipe sharing the pair
        // session with its profile, status, events, peer row and send outcome; no `package` door;
        // `JSONSidecarFile`, the ledgers' sidecar, is this module's own) + FernletConnections (`FernletFeaturePurposes`' two
        // declared salts, which the heart-drop and presence pair secrets derive under,
        // `ProximityNamespace.fernlet`, whose sidecar root is the production heart-drop scope's directory
        // and whose routed types FernletRoutedTypes reads, the name placeholders,
        // `PeerNameDisplay.firstName` among them, which presence's hearts copy reads, and the envelope's
        // typed view, which the heart dead-drop signs and reads through and presence, the clothing shop
        // and recipe sharing read through) + FernletCrypto
        // (`FernletCryptoPurpose`: the ban-evidence reporter-tag domain the ban store hashes under, the
        // sealed drop's salt, the day-tag prefix and the sidecar's authenticated data the heart dead-drop
        // hands CryptoKit, the presence epoch-tag prefix, and the activities' and the moderation report's
        // four labels, under which their canonical bytes are framed, the three signed ones signed under
        // their host-label twins, `FernletFeatureSignatures`) + FernletDomainModel (the
        // moderation, closeness, friend-state, companion and heart value types the stores keep, the friend
        // records the dead-drop, presence and the session hearts read, the dead-drop's transport seam, the
        // payload types and capabilities the features register, send and check, and the activity,
        // clothing, photo-session and friend-state values the mesh features carry) + FernletFoundation
        // (`KeychainItem`, `MonotonicClock` and `FernletAuditLog`, for the ban store and the heart
        // dead-drop, `FernletAuditLog` for presence and the mesh features too, and `FernletDate`, for a
        // presence or session heart's day key) + PrivateMediaStore (the session photos' friend wall and
        // sealed pending corpus, their keychain key providers and the capture's resize) + FernletHousehold
        // (household step 2c: `HouseholdDeviceIdentity`, which the identity adapter conforms ProximityKit's
        // identity to, and the replica, session and hand-over the joining exchange drives; the edge runs
        // FernletSocial → FernletHousehold, never the reverse: the core reaches no radio). No CloudKit edge
        // and no UI module edge (the dead-drop's CloudKit transport is injected by the app; the photo
        // capture's resize reads UIKit's `UIImage`, a system framework). Its one string catalog holds
        // the camera's hold-failure line, resolved through FernletSocialCopy with `bundle: .module`.
        // MainActor default: the composition, the mesh features, the ban store, the three ledgers, the
        // heart ledger, the dead-drop's service and its four stores and the presence manager are
        // main-actor classes (the observable ones @Observable), beside nonisolated values (the routed
        // rows and bodies, the review values, the feature payloads, the ban record, the cached friend
        // state, the content hash, the chat payload, the ledgers' persisted shapes, the sealer, the
        // storage scope, the format census, the heart-drop tag statics and the presence tag length).
        .target(
            name: "FernletSocial",
            dependencies: [.product(name: "ProximityKit", package: "proximitykit"), "FernletConnections", "FernletCrypto", "FernletDomainModel", "FernletFoundation", "PrivateMediaStore", "FernletHousehold"],
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        // Household steps 2a and 2b: the household core, with no screen, no CloudKit, no radio and no
        // entry point. It holds the sealed rows (a person's own signed rows and the joint ones, with their
        // merge rules), the roster and the rule for which statements count, the key ring and its
        // wraps, the record names and the padded seal, one phone's state machine (`HouseholdReplica`),
        // the session that drives it (`HouseholdSession`) and the local store that keeps it
        // (`HouseholdLocalStore`), and since 2b the names of a person's own zones
        // (`HouseholdZoneNames.swift`), the drawer (a person's private household things, sealed under a
        // key of its own) and the refresher that drives a session. The refresher exists and nothing in
        // the app makes one: the entry point arrives in a later step.
        // Deps, as the household plan's section 11 lists them: FernletDomainModel
        // (`HouseholdTransporting` and the sealed-record values it carries, the carrier seam the core
        // talks to) + FernletFoundation (the keychain helpers the name key and the key ring are kept
        // through) + FernletCrypto (`FernletCryptoPurpose`: the eighteen `fernlet.household.*` labels
        // its signatures, digests, record names and seals are bound to) + FernletConnections (declared
        // for the joining step, which reads a kept friend's device keys there; no file imports it yet).
        // It reaches ProximityKit through no edge of its own: the phone's identity comes in behind the
        // `HouseholdDeviceIdentity` protocol.
        // It must NEVER import CloudKit: the carrier is injected through `HouseholdTransporting`, as
        // the heart dead-drop's is, so iCloud only ever holds sealed records under opaque names; the one
        // carrier that speaks CloudKit is in `CloudKitSync` (`HouseholdCloudTransport`, step 2b)
        // (S3BoundaryTests holds the import, since CloudKit is an SDK framework and needs no edge).
        // `CloudKitSync` and `AIProviders` have no dependency edge to this target, so the strict build
        // (Scripts/spm-wall-check.sh) fails either of them that imports it: the two walled modules
        // never see a household row or key.
        // NO defaultIsolation(MainActor.self): pure value types, two actors and one Core Data store,
        // like PrivateStoreCore, never called from a view. The refresher alone is the main actor's.
        .target(
            name: "FernletHousehold",
            dependencies: ["FernletDomainModel", "FernletFoundation", "FernletCrypto", "FernletConnections"]
        ),
    ]
)

// Build for size (owner, 2026-12-27): release builds optimize for a smaller binary instead of speed.
// The app's own setting (SWIFT_OPTIMIZATION_LEVEL = -Osize in the project's Release configurations)
// does not reach package targets, so each target here asks for it itself. The flag comes after the
// `-O` Xcode passes for a release build, and the last one wins. Debug builds and tests are unchanged.
// Measured on the app's arm64 code: 52.2 MB at `-O`, 42.9 MB at `-Osize`.
for target in package.targets where target.type == .regular {
    target.swiftSettings = (target.swiftSettings ?? [])
        + [.unsafeFlags(["-Osize"], .when(configuration: .release))]
}
