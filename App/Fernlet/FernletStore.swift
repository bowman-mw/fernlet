import ActivityKit
import ProximityKit
import FernletConnections
import FernletProximityUI
import FernletSocial
import CryptoKit
import CloudKitSync
import FernletLock
import LocalPersistence
import AIProviders
import FernletFoundation
import FernletCrypto
import HealthKit
import Observation
import SwiftUI
import FernletDomainModel
import FernletHousehold
import PrivateMemoryStore
import FernletScoring
import FernletPersistence
import FoodCatalog
import PrivateHealthStore
import PrivateMediaStore
import PrivateStoreCore
import PeriodContextBridge
import StoreCore
import WorldMapStore
import DiaryStore
import HealthKitGateway
import AppServices
import AIContext

/// The central observable app state: the facade every screen reads and mutates, and the app
/// target's one legitimate integration point above the SPM "S3 wall".
///
/// Composition: the portable diary slice lives in `DiaryStore` (`diary`), with settable
/// forwarders here so call sites keep working; this facade owns everything app-only — the
/// per-row ledger services (saved recipes, custom items, coins, milestones), the proximity
/// subsystem (`meshNetworkManager`, `presenceManager`, `recipeShareManager`, trust vault, heart
/// ledger/`heartDropService`, moderation), the coordinators extracted from it
/// (`SnapshotSaveCoordinator`, `JournalSealingCoordinator`, `SealedBackupCoordinator`,
/// ``HealthSyncCoordinator``, workout planning / meal resolution), the sealed photo stores, the
/// AI gate/quota/audit plumbing, and the widget bridge.
///
/// Persistence: mutations schedule a debounced snapshot save through `SnapshotSaveCoordinator`
/// against the active `FernletRepository` (Core Data + CloudKit, or local JSON); remote-change
/// notifications reload state, and the after-save hook republishes the benign widget snapshot.
/// Sensitive data never enters the snapshot: journal/cycle/intimacy text lives in the sealed
/// narrative stores, and device-local sidecars (AI quota + audit log, hearts, closeness,
/// moderation, age assurance, sensitive-visibility resolution) deliberately never sync.
///
/// Invariants worth knowing before editing:
/// - Sensitive-surface gating is DERIVED (`isPeriodTrackingVisible` /
///   `isIntimacyTrackingVisible`) and fail-closed; hiding must also scrub resident plaintext
///   (`periodScrubHook`, `scrubHiddenHealthContext`), and the device-local resolution sidecar
///   protects the choice from mixed-version peers. The duress decoy (``duressSessionActive``)
///   rides that same derivation and must stay purely in-memory — it never writes a preference.
/// - "Delete everything" (`deleteAllData`) is a single ordered funnel: writers stopped first,
///   sealed rows dropped WITHOUT decrypting, then the sealed store FILE destroyed and re-created
///   (`sealedStoreRebuildHook`, keyless) so the row-delete's `-wal`/freelist residue goes too;
///   the synced store gets the same residue pass by checkpoint + vacuum instead
///   (`mainStoreRebuildHook`), because destroying ITS file would discard the CloudKit mirror's
///   pending export queue; every leg reported through ``DeleteAllOutcome`` — an unwired row hook
///   counts as failure, never success.
/// - AI call sites route through `aiGate` (rebuilt per read); the concrete provider type is
///   named only in ``FernletAIComposition`` so this file stays off the S3 grep-wall's AI list.
///
/// Concurrency: `@MainActor` + `@Observable`; collaborators call back via weak hooks onto the
/// main actor. Failure mode by design is best-effort-but-reported: saves, HealthKit calls, and
/// cloud legs may fail individually and surface through outcomes/audit logs rather than crashing.
@MainActor
@Observable
final class FernletStore {
    /// The portable diary slice. Owns the pure diary state + pure diary methods; this facade owns
    /// the app-only collaborators (coordinators, proximity, snapshot machinery, retry/derived/
    /// saved-recipe services, the period bridge) and forwards every diary member to it. Accessing
    /// `diary.<prop>` still participates in observation (the @Observable tracking is on DiaryStore).
    @ObservationIgnored let diary: DiaryStore

    // MARK: - Diary forwarders (state moved to DiaryStore; settable forwarders write through)
    /// Today's record (meals, workouts, journals, sleep, hygiene, health context) — the diary's
    /// canonical "current day", re-keyed on rollover by `refreshCurrentDayIfNeeded`.
    var day: FernletDay {
        get { diary.day }
        set { diary.day = newValue }
    }
    /// The synced user settings blob (goals, visibility toggles, proximity opt-ins, companion
    /// appearance, home-widget order). Prefer the dedicated setters when a side effect (scrub,
    /// radio stop) must accompany the change.
    ///
    /// The setter SCHEDULES A SNAPSHOT SAVE, so a plain SwiftUI binding — `$store.settings.showCalories`
    /// and the dozen other direct bindings in Settings — is durable the moment it is flipped. Without
    /// it those writes only reached memory: `flushPendingSnapshotSave()` on background flushes a
    /// PENDING save, and nothing had scheduled one, so a user who toggled a setting and force-quit
    /// without logging anything found it reverted. The write goes to `diary.settings` directly, which
    /// is what keeps this off the load path — `applyDiarySlice` assigns the diary's own property, so
    /// applying a remote snapshot still never schedules a save of what it just read.
    var settings: FernletSettings {
        get { diary.settings }
        set {
            diary.settings = newValue
            scheduleSnapshotSave()
            // Today's committed plan follows the space, the limits and the hidden exercises (e4).
            refreshTodaysGuidedPlanForChanges()
        }
    }
    /// The AI status actually in effect: the stored (synced) user intent in `settings.aiStatus`
    /// overlaid with this device's local daily call counter (`AICallQuotaStore`). The derived
    /// `.sleepy` / `.resting` states are a read-only overlay — they are NEVER written back into the
    /// synced settings, so one device's usage can't throttle another. Feed the AI status *label*
    /// from this, not from the raw stored value.
    var effectiveAIStatus: AIStatus {
        AIStatusOverlay.effectiveStatus(intent: settings.aiStatus, quota: aiCallQuotaStore.currentQuota())
    }
    /// What Settings says about the helper today: `effectiveAIStatus`, unless this iPhone cannot run the
    /// on-device model, when it says why (`AIStatusPresentation`). Read this for the AI status label and
    /// voice line, never `effectiveAIStatus` alone — its counter never moves on an incapable device.
    var aiStatusPresentation: AIStatusPresentation {
        AIStatusPresentation(effective: effectiveAIStatus, availability: aiDeviceAvailability)
    }
    /// The on-device model's availability as ``refreshAIDeviceAvailability()`` last saw it. Stored and
    /// observed, unlike the `@ObservationIgnored` provider, so a change it records redraws every view
    /// that read ``aiDeviceAvailability`` (state-machine map 2026-12-01, `ai-availability#1`). Nil until
    /// the first refresh. Device-local and never persisted.
    private(set) var observedAIDeviceAvailability: OnDeviceModelAvailability?
    /// Whether this iPhone can run the on-device model right now, and if not, why. Read live from
    /// the provider, so it is always current when read; it also reads
    /// ``observedAIDeviceAvailability`` so that a view reading it is redrawn when a refresh sees a
    /// change. Settings' "Today" row and Move's "Adjust with AI" read this.
    var aiDeviceAvailability: OnDeviceModelAvailability {
        _ = observedAIDeviceAvailability
        return aiCapabilityProvider.onDeviceAvailability
    }
    /// How often ``watchAIDeviceAvailability()`` re-checks while the model is getting ready.
    static let aiDeviceAvailabilityPollInterval: Duration = .seconds(30)
    /// Most re-checks one watch makes (R2): an hour at ``aiDeviceAvailabilityPollInterval``.
    static let aiDeviceAvailabilityMaxPolls = 120

    /// Probes the model now and records the answer when it changed, which redraws the views that read
    /// ``aiDeviceAvailability``. Called when the app comes back to the front, and by
    /// ``watchAIDeviceAvailability()``.
    func refreshAIDeviceAvailability() {
        let current = aiCapabilityProvider.onDeviceAvailability
        guard observedAIDeviceAvailability != current else { return }
        // What iOS answered, each time it changes: the trail that tells a long download from a model iOS
        // never makes ready (a TestFlight report of "Getting ready" that never moved on, 2026-12).
        FernletAuditLog.log("ai.deviceAvailability.changed",
                            context: ["from": observedAIDeviceAvailability.map { String(describing: $0) } ?? "unknown",
                                      "to": String(describing: current)])
        observedAIDeviceAvailability = current
    }

    /// Refreshes the availability, then keeps re-checking every 30 s while the model is still getting
    /// ready (downloading), for at most an hour. Runs as a view's `.task`, so SwiftUI cancels it when
    /// the Settings AI card or Move's plan leaves the screen; there is no stored task.
    func watchAIDeviceAvailability() async {
        for _ in 0..<Self.aiDeviceAvailabilityMaxPolls {
            refreshAIDeviceAvailability()
            guard observedAIDeviceAvailability == .modelNotReady else { return }
            do {
                try await Task.sleep(for: Self.aiDeviceAvailabilityPollInterval)
            } catch {
                return  // The view left the screen.
            }
        }
    }
    var recentMeals: [Meal] {
        get { diary.recentMeals }
        set { diary.recentMeals = newValue }
    }
    var previousJournals: [JournalEntry] {
        get { diary.previousJournals }
        set { diary.previousJournals = newValue }
    }
    var memories: [MemoryNote] {
        get { diary.memories }
        set { diary.memories = newValue }
    }
    var goals: [FitnessGoal] {
        get { diary.goals }
        set { diary.goals = newValue }
    }
    var workshop: WorkshopData {
        get { diary.workshop }
        set { diary.workshop = newValue }
    }
    /// The person's own foods. Read only here: each writer is a method named as an act of the person's or as
    /// background work (household step 2d, `HouseholdActsOnlyWallTests`).
    var foodItems: [FoodItem] { diary.foodItems }
    /// The licence attribution a meal row, the day detail and the export show for `meal` (tracker
    /// §2.6): see `DiaryStore.dataAttribution(for:)`.
    func dataAttribution(for meal: Meal) -> String? { diary.dataAttribution(for: meal) ?? householdDataAttribution(for: meal) }
    var webImportedFoodItems: [FoodItem] { diary.webImportedFoodItems }
    var allowsWebNutritionLookup: Bool { diary.allowsWebNutritionLookup }
    var shouldOfferWebNutritionLookupConsent: Bool { settings.shouldOfferWebNutritionLookupConsent }

    /// Records an affirmative, informed decision immediately before the first eligible lookup.
    func acceptWebNutritionLookupConsent() {
        settings.webNutritionLookupEnabled = true
        settings.webNutritionLookupConsent = .accepted
        scheduleSnapshotSave()
    }

    /// A rejection keeps the normal local resolution path available and suppresses repeat prompts
    /// until the user explicitly re-requests the lane from Settings.
    func declineWebNutritionLookupConsent() {
        settings.webNutritionLookupEnabled = false
        settings.webNutritionLookupConsent = .declined
        scheduleSnapshotSave()
    }

    /// Disabling this setting is revocation, not merely a cosmetic switch: the gate closes before
    /// any future dispatch and a later request must ask for consent again.
    func revokeWebNutritionLookupConsent() {
        settings.webNutritionLookupEnabled = false
        settings.webNutritionLookupConsent = .revoked
        BarcodeAutoLookupChoice.clearAll()
        scheduleSnapshotSave()
    }

    /// Settings may request a new first-use prompt, but may never grant consent itself.
    func requestWebNutritionLookupConsent() {
        settings.webNutritionLookupEnabled = true
        scheduleSnapshotSave()
    }
    /// The person's recipe book, without the saved web recipes. Read only here, as ``foodItems`` is, and a
    /// household's recipes are never among them.
    var recipes: [RecipeDefinition] { diary.recipes }
    var dailyScores: [DailyHealthScore] {
        get { diary.dailyScores }
        set { diary.dailyScores = newValue }
    }
    var companionThought: String? {
        get { diary.companionThought }
        set { diary.companionThought = newValue }
    }

    /// The journal page Home's looking-back card asked Private to open, until the Journal book takes it
    /// (``takeLookBackRequest(isDecoy:)``), Private is left, or a decoy starts. A day, never any words.
    var lookBackRequest: LookBackPage?

    // MARK: - App-only state
    var connectionSessionLogs: [ConnectionSessionLog]
    var showConnectionInspector = false
    var connectionInspector = ConnectionInspector()
    var savedRecipes: [RecipeDefinition] {
        savedRecipeService.savedRecipes
    }
    var trustedProximityPeers: [ProximityTrustedPeerRecord] {
        proximityTrustVault.trustedPeers
    }
    /// The signing keys of every blocked person in the vault — what ProximityKit's
    /// `barredSigningPublicKeys` refuses at the mesh's channel introduction (0.2.1). Bounded by the vault.
    var blockedProximitySigningKeys: Set<Data> {
        Set(proximityTrustVault.trustedPeers.filter { $0.blockedAt != nil }.map(\.signingPublicKey))
    }
    var trainerAuditEvents: [TrainerAuditEvent] {
        proximityTrustVault.auditEvents
    }
    var retryQueue: [AIAnalysisRetryRecord] {
        aiRetryQueueService.retryQueue
    }
    var derivedSignals: [DerivedSignalRecord] {
        guard journalSignalsAreStale else { return derivedSignalsService.derivedSignals }
        return derivedSignalsService.derivedSignals.filter { !Self.journalSignalNames.contains($0.signalName) }
    }
    /// How many days each derived signal has of the days it needs (Trends' gathering card), from the
    /// same rebuild as ``derivedSignals``, so a wipe's rebuild clears both together.
    var signalDayProgress: [SignalDayProgress] {
        guard journalSignalsAreStale else { return derivedSignalsService.signalDayProgress }
        return derivedSignalsService.signalDayProgress.filter { !Self.journalSignalNames.contains($0.signalName) }
    }
    var photowallSeeds: [PhotowallSeed] = []
    var lockState: FernletLockState = .notConfigured
    /// The tab `ContentView` currently presents — mirrored here from its `@State` exactly as
    /// ``lockState`` and ``duressSessionActive`` are (from `handleTabChange` and the launch wiring),
    /// because the run policy's funnel (network migration P7 item 2) reads the tab while the scene's
    /// edges live in `FernletApp`, which has no tab. In-memory only; never persisted.
    var selectedTab: FernletTab = .home
    /// Mirror of `FernletLockService.isDuressSessionActive`: true while the app is showing the
    /// DECOY because the duress PIN was entered (Phase 7).
    ///
    /// Wired in `ContentView` — from the launch `.task`, from the lock-state observer, and from its
    /// own `.onChange` on the service flag (the duress branches of `changeCredential` /
    /// `setBiometricEnabled` can flip it without any lock-state transition to observe).
    ///
    /// **In-memory ONLY, and that is the invariant.** Nothing writes it to `settings`, to the
    /// snapshot, or to a sidecar. `isPeriodTrackingVisible` / `isIntimacyTrackingVisible` AND-in
    /// `!duressSessionActive`, which rides the existing hide machinery — the
    /// `.onChange(of: sensitiveSurfaceVisibility)` scrub drops resident cycle state and the bridge
    /// trends, `PrivateHubSection` hides the sections, and `allowedHealthCapabilities` stops the
    /// HealthKit reads — so the decoy is complete and, when the real passcode clears the flag,
    /// completely reversible. Persisting the forced-hidden value instead (writing
    /// `settings.periodTrackingVisible = false`) would turn a reversible decoy into silent data
    /// hiding, and would reach the sealed-backup toggles that DELETE the iCloud backup. Gate on this
    /// flag; never on a setter.
    var duressSessionActive = false {
        didSet {
            #if DEBUG
            // The Phase 3 gate readout fetches and decrypts the real owner's iCloud manifests and
            // prints real per-corpus photo counts. Numbers that contradict an apparently empty decoy
            // are exactly the disclosure duress mode exists to prevent, so the purchased readings go
            // fail-closed on the engaging edge — the page's own refusal is the second half.
            if duressSessionActive { clearPhase3Evidence() }
            #endif
            // A page asked for from Home's looking-back card is the real journal's: a decoy opens at today.
            if duressSessionActive { lookBackRequest = nil }
            // The World map's fog follows the decoy on the same flag: history hidden, nothing written.
            worldFog.setDecoy(duressSessionActive)
            // The downloaded maps say where the person has been: a decoy draws none of them.
            if worldMapsStarted {
                showWorldMapRegions()
                showWorldMapLand()
            }
            // The watch's ask for the map isn't answered in a decoy, nor kept for after it.
            if duressSessionActive, watchMapStarted { watchMap.forget() }
            if duressSessionActive { forgetWatchTopo() }
            // A road trip's invite, catch-up note and short hangout are the real person's: neither side keeps the other's.
            roadTripMesh.forget()
            // The household stops (its gate closes first) and its screens forget, and goes on when the decoy ends.
            applyHouseholdGate()
            // "Where you've been" captures nothing in a decoy (and Private's Places page shows nothing).
            worldPlaces.setDecoy(duressSessionActive)
            // The solo camera's decoy keeps its shots in memory and drops them when the decoy ends.
            soloCamera.setDecoy(duressSessionActive)
            // Road trip photos (PR 3): a decoy reads, writes and shows none.
            roadTripPhotos.setDecoy(duressSessionActive)
            // Journal, Worry box and progress photos (state-map gaps 1-3, 2026-11-30): the decoy's
            // own entries live in memory and go when it ends; neither side keeps the other's. Only on
            // a real edge: the flag is re-mirrored on every lock-state change, and a re-lock inside
            // one decoy must not drop what that decoy wrote.
            if oldValue != duressSessionActive {
                // A meeting with a coach ends on both edges: neither side goes on with the other's.
                coachMeeting?.stop()
                // A guided run outdoors: neither side keeps the other's line, and the run isn't measured partway.
                guidedOutdoor.decoyChanged(during: guidedRunState)
                // ...and its distance and climb leave the workout card at once.
                guidedOutdoorCardMayHaveChanged()
                workoutRoutesChanged()
                decoyJournal = DecoyJournal()
                decoyProgressPhotos = DecoyProgressPhotos()
                decoySwitches = DecoySwitches()
                scheduleDecoySignalRebuild()
            }
            worryBoxDecoyHook?(duressSessionActive)
            // A walk recording when the decoy opens or closes is dropped with its card, a "Walk done" one too: neither side
            // keeps the other's. Only on a real edge: opening or closing Private mirrors the flag again, and the walk goes on.
            if oldValue != duressSessionActive { dropWorldWalk() }
        }
    }
    /// The duress decoy's journal: entries written while ``duressSessionActive`` is set, in memory
    /// only, emptied on both edges of the decoy. Written only through `FernletStore+DecoyJournal`;
    /// surfaces read it through ``visibleJournals(of:)`` and its siblings, never directly.
    var decoyJournal = DecoyJournal()
    /// The duress decoy's progress photos, in memory only and emptied on both edges of the decoy,
    /// like ``decoyJournal``. Written only through ``addProgressPhoto(data:capturedAt:)`` and its
    /// siblings while ``duressSessionActive`` is set.
    var decoyProgressPhotos = DecoyProgressPhotos()
    /// What the duress decoy's own switches read, in memory only and emptied on both edges, like
    /// ``decoyJournal``. Written only by the setters they belong to while ``duressSessionActive`` is set.
    var decoySwitches = DecoySwitches()
    /// Whether the derived signals were last rebuilt in a decoy (``journalSignalsAreStale``).
    private var signalsAreDecoy = false
    /// One-shot request to show the "Turn on Nearby Friends?" prompt (set when the user keeps
    /// their FIRST friend and presence was never offered before). Observable, memory-only —
    /// the persistent never-re-prompt marker is `settings.hasPromptedForPresence`.
    var presenceEnablePromptRequested = false

    var todayKey: String { diary.todayKey }
    private var repository: FernletRepository { diary.repository }
    @ObservationIgnored let savedRecipeService: SavedRecipeService
    @ObservationIgnored let customItemService: CustomItemService
    @ObservationIgnored let coinLedgerService: CoinLedgerService
    @ObservationIgnored let milestoneLedgerService: MilestoneLedgerService
    @ObservationIgnored let proximityTrustVault: ProximityTrustVault
    @ObservationIgnored let aiRetryQueueService: AIRetryQueueService
    /// Coach links: what waits, what was saved, whose are off. The app's one file; a test hands in its own.
    @ObservationIgnored var coachLinkInbox = CoachLinkInbox.shared
    /// The coaches this phone is paired with. The app's one file and keychain service; a test hands in its own.
    @ObservationIgnored var coachBook = CoachBook.shared
    /// The videos and copies coaches handed over, sealed on this phone. The app's one folder; a test hands in its own.
    @ObservationIgnored var coachFiles = CoachFiles.shared
    /// The meeting with a coach that is under way, so that a decoy and a wipe can stop it. Its page owns it.
    @ObservationIgnored weak var coachMeeting: CoachMeeting?
    /// Fernlet's mesh features and the mesh engine they ride (FernletSocial's composition, ProximityKit
    /// plan step A0.5.5), built on the first touch of this property or of ``meshNetworkManager``: it
    /// asks this store for the device identity once, builds the mesh with it, and owns the mesh and
    /// every feature. The providers below are wired onto the objects that own each one.
    @ObservationIgnored private(set) lazy var meshFeatures: FernletMeshFeatures = {
        let features = FernletMeshFeatures(host: self)
        let manager = features.mesh
        // Clothing shop (Phase 3a): catalogs ride the friend mesh; the opt-out is payload-layer, wired
        // here as app-side closures so `ProximityHost` stays settings-free. While the setting is off the
        // provider returns nil (nothing sent), inbound catalogs drop, and the `shop` capability is not
        // advertised; `setAllowNearbyClothingShares(false)` also clears held state immediately.
        features.clothingShop.isSharingEnabledProvider = { [weak self] in
            self?.settings.allowNearbyClothingShares ?? false
        }
        features.clothingShop.localCatalogProvider = { [weak self] in
            guard let self, self.settings.allowNearbyClothingShares else { return nil }
            return self.buildShopCatalog()
        }
        // The 13+ mesh-chat gate. Withholds the `messages` capability, refuses sends, and drops inbound
        // messages — see `MeshSessionChat.chatAllowedProvider`. `?? false` keeps a deallocated facade
        // fail-closed, matching the nil-means-no contract the provider already documents.
        features.chat.chatAllowedProvider = { [weak self] in self?.ageAssurance.allows(.chat) ?? false }
        // A shop ban silences chat too (decided 2026-11-13): a locally peer-banned seller's messages are
        // dropped and their held rows hidden, the same as a block.
        features.chat.peerBannedProvider = { [weak self] fingerprint in self?.isProximitySellerBanned(fingerprint: fingerprint) ?? false }
        // Phase 3b: one-hop moderation relay — supply our own reports to sign + send; ingest peers' verified rows.
        features.moderation.ownModerationReportsProvider = { [weak self] in self?.moderationLedger.rows ?? [] }
        features.moderation.onModerationRowsReceived = { [weak self] rows in self?.ingestModerationRows(rows) }
        // Phase 4: fuzzy state exchange — advertise/send only when opted in; cache friends' received state.
        features.friendState.isEnabledProvider = { [weak self] in self?.settings.allowNearbyFriendState ?? false }
        features.friendState.payloadProvider = { [weak self] in
            guard let self, self.settings.allowNearbyFriendState else { return nil }
            return FriendStatePayload(state: self.companionState.fuzzy, appearance: self.settings.companionAppearance.forFriends)
        }
        features.friendState.onFriendStateReceived = { [weak self] fingerprint, payload in
            self?.receiveFriendState(fingerprint: fingerprint, payload: payload)
        }
        // Phase 5: an in-person friend session feeds the closeness signal; a link with a device of someone who lives
        // here is the household's "Last caught up" (step 2c).
        features.onFriendSessionCommitted = { [weak self] fingerprint in
            self?.closenessLedger.recordSession(fingerprint: fingerprint)
            self?.noteHouseholdMeeting(fingerprint: fingerprint)
        }
        // A photo exchanged with a friend this session feeds the closeness photo signal.
        features.photos.onFriendPhotoSession = { [weak self] fingerprint in
            self?.closenessLedger.recordPhotoSession(fingerprint: fingerprint)
        }
        // TF b19 item 5: in-session hearts ride the live mesh session (reliable) instead of the fragile
        // on-demand presence connect. Share the SAME device-local ledger the presence path uses so the
        // 5-minute cooldown + received-heart dedup stay consistent across both transports, and route the
        // sent/received closeness signals to the SAME hooks (day-capped downstream).
        features.hearts.heartLedger = heartLedger
        features.hearts.onHeartSent = { [weak self] fingerprint in
            self?.closenessLedger.recordHeartSent(fingerprint: fingerprint)
        }
        features.hearts.onHeartReceived = { [weak self] fingerprint in
            self?.closenessLedger.recordHeartReceived(fingerprint: fingerprint)
        }
        // Away hearts (Increment 3): prekey-bundle gossip over the mesh intros, mirroring the
        // presence path; the `heartsAway` capability advertises only under the user's consent.
        manager.prekeyBundleProvider = { [weak self] in self?.heartDropService.currentLocalBundle() }
        manager.onPeerPrekeyBundle = { [weak self] key, bundle in
            self?.heartDropService.storePeerBundle(bundle, friendSigningKey: key)
        }
        features.capabilities.heartsAwayEnabledProvider = { [weak self] in self?.settings.heartsAwayDelivery ?? false }
        // Road trips (World-RoadTrip-Spec PR 2): the invite, the answers and the catch-up swap, never in a decoy.
        wireRoadTripExchange(features.roadTrip)
        // Households (step 2c): joining in person, where households are switched on (`HouseholdBuild`), never in a decoy.
        wireHouseholdExchange(features.household)
        // Recipes and workouts over the hangout's own link (2026-12-17), never in a decoy.
        wireHangoutShares(features.shares)
        return features
    }()
    /// The mesh engine, which ``meshFeatures`` built and owns; reading it builds the features first.
    var meshNetworkManager: MeshNetworkManager { meshFeatures.mesh }
    /// The one presenter of the session-end photo review (session photos U3, 2026-09-30): first
    /// thing shown, in its own overlay window above every tab and sheet, and the source of the run
    /// policy's `sessionPhotoReviewBlocksDiscovery` fact. It holds this store weakly (as its
    /// ``SessionPhotoReviewHost``); the Photos-library saver is injected HERE, the composition root,
    /// so the coordinator's only route to the camera roll is its post-answer export.
    @ObservationIgnored private(set) lazy var sessionPhotoReviewCoordinator = SessionPhotoReviewCoordinator(
        manager: meshNetworkManager,
        sessionPhotos: meshFeatures.photos,
        host: self,
        presenter: SessionPhotoReviewOverlayPresenter(),
        saveKeptPhotosToLibrary: { try await FriendPhotoLibrarySaver.save($0) }
    )
    @ObservationIgnored private(set) lazy var recipeShareManager: ProximityRecipeShareManager = {
        let manager = ProximityRecipeShareManager(store: self)
        // SEC-L29: the radio advertises no name unless the person chose it; kept friends are named by
        // tags derived here. Weak: the store owns the manager.
        manager.nameDisclosureInputs = { [weak self] in self?.recipeNameDisclosureInputs() }
        // Workouts ride the same radio (2026-12-17): the app says which packets are one
        // (`FernletStore+WorkoutShare.swift`).
        manager.acceptsWorkoutPacket = { FernletStore.isSharedWorkoutPacket($0) }
        return manager
    }()
    /// Meeting someone new by tapping phones (World Friends §1): the tap rendezvous, what Home and Friends
    /// nearby draw for it, and the hand-off to the hangout mesh (`FernletStore+TapToConnect.swift`).
    @ObservationIgnored private(set) lazy var tapToConnect: TapToConnectController = makeTapToConnect()
    /// Whether Home (the map, or the location-off Home) is the front page; Home reports it
    /// (``setHomeFrontmost(_:)``) and the tap rendezvous listens only while it is true.
    @ObservationIgnored var homeIsFrontmost = false
    /// Whether Friends nearby is the front page (``setFriendsNearbyFrontmost(_:)``): the tap rendezvous's other page.
    @ObservationIgnored var friendsNearbyIsFrontmost = false
    /// Whether first-run setup is on screen. The store loads before onboarding, and the opt-out radios
    /// (recipe shares, tap to connect) default on, so without this the run policy started them behind
    /// the welcome and iOS asked for local network access before setup began. Setup's last page says
    /// permissions are asked at first use; this keeps them quiet until it finishes
    /// (``setOnboardingInProgress(_:)``). The app sets it as soon as the store is ready and clears it once the app shows; it is false by default so a store built without the app (tests) behaves as before.
    @ObservationIgnored private(set) var onboardingInProgress = false
    /// The tap hand-off's check loop (``runTapHandOff()``), cancelled when a new one starts.
    @ObservationIgnored var tapHandOffTask: Task<Void, Never>?
    /// A road trip's mesh moments on Home and in the hangout (World-RoadTrip-Spec PR 2): the invite waiting for an
    /// answer, who the catch-up note asks about, the last catch-up's note and a one-tap catch-up's short hangout.
    /// Memory only; a decoy and every wipe drop it.
    @ObservationIgnored let roadTripMesh = RoadTripMeshState()
    /// The household as its screens read it (household step 2c): the screen model and the line marks behind
    /// it. Memory only; a decoy and every wipe drop it (`FernletStore+Household.swift`).
    @ObservationIgnored let household = HouseholdState()
    /// The household at work on this device (gate, session, refresher), while a household store is open
    /// here; `nil` otherwise. Only `FernletStore+Household.swift` sets it.
    @ObservationIgnored var householdRuntime: HouseholdRuntime?
    /// Makes this device's identity for the household: `HouseholdProximityIdentity` over the mesh's live
    /// identity (`meshFeatures.household.deviceIdentity()`), never a new `IdentityService`. Set at wiring; a
    /// test hands its own. Nothing opens a household while it is `nil`.
    @ObservationIgnored var householdIdentityFactory: (@MainActor () -> (any HouseholdDeviceIdentity)?)?
    /// How a household that begins on this device gets its carrier and store: CloudKit and the ordinary place.
    /// A test hands its own, in memory.
    @ObservationIgnored var householdRuntimeMaker = HouseholdRuntimeMaker.cloud
    /// Catching up in person with the household's devices nearby (step 3a): its radio and its desk, for the household open
    /// here; `nil` without one, and always in a build whose `HouseholdBuild.catchesUpInPerson` is off. Only
    /// `FernletStore+HouseholdCatchUp.swift` sets it.
    @ObservationIgnored var householdCatchUp: HouseholdCatchUp?
    /// The household's stopped radio, between the household's step of Delete Everything and the radios' identities'.
    @ObservationIgnored var householdRadioToForget: (any HouseholdCatchUpRadioing)?
    /// Makes the household's radio. A test hands its own.
    @ObservationIgnored var householdCatchUpRadioMaker: HouseholdCatchUp.RadioMaker = {
        FernletStore.householdCatchUpRadio(seat: $0, desk: $1)
    }
    /// The cooking screens that are open, by their claims (``CookingScreenClaim``). Memory only.
    @ObservationIgnored var cookingScreens: Set<UUID> = []
    /// What this device keeps in memory for the household's shared table (step 3b): the cooks whose dishes may go on it, and
    /// the question whether the person had some. Only `FernletStore+HouseholdTable….swift` writes it.
    @ObservationIgnored let householdTableKeeping = HouseholdTableKeeping()
    /// What this device keeps in memory for the household's fridge (step 4d): which dish a meal was had of, and the tubs as last
    /// shown. Only `FernletStore+HouseholdFridge.swift` writes it.
    @ObservationIgnored let householdFridgeKeeping = HouseholdFridgeKeeping()
    #if DEBUG
    /// Test hook: turns catching up in person on or off for a unit test; `nil` leaves it to the build. Read only inside
    /// `#if DEBUG` (`householdCatchesUpInPerson`).
    @ObservationIgnored var householdCatchUpForTesting: Bool?
    /// Test hook: turns household joining on for a unit test, as the DEBUG `join` scene does for a launch.
    /// Read only inside `#if DEBUG` (`householdJoiningIsOn`).
    @ObservationIgnored var householdJoiningForTesting = false
    #endif
    /// The switch that stops what the household asks iCloud for the account: the process's one,
    /// `HouseholdCloud.accountSwitch`. A test hands its own.
    @ObservationIgnored var householdAccountSwitch: HouseholdCloudSwitch = HouseholdCloud.accountSwitch
    /// Device-local hearts state (received hearts + per-friend-per-day rate limit). Deliberately
    /// outside the snapshot: heart activity never enters any synced store.
    ///
    /// On THIS store's proximity root rather than the process-wide one: `resetAll` calls
    /// `clearAll()`, which removes the sidecar file, so a shared path lets any wiping test delete
    /// the received hearts of every concurrently-live store.
    @ObservationIgnored private(set) lazy var heartLedger =
        ProximityHeartLedger(fileURL: ProximityHeartLedger.fileURL(in: proximitySupportRoot))
    /// Device-local moderation reports (never synced). Feeds item-hiding + the escalation/ban.
    ///
    /// On THIS store's proximity root: `resetAll` calls `clearAll()`, which removes the sidecar, so a
    /// process-wide path lets any wiping test delete who-reported-whom for every concurrently-live
    /// store. Unsealed, so the root is the whole fix — no keychain half, unlike the heart sidecars.
    @ObservationIgnored private(set) lazy var moderationLedger =
        ModerationLedger(fileURL: ModerationLedger.fileURL(in: proximitySupportRoot))
    /// Device-local, non-synced daily AI-call counter (Ladder §3.2). Drives the `.sleepy`/`.resting`
    /// overlay on `effectiveAIStatus`; deliberately outside the snapshot — usage never syncs.
    @ObservationIgnored private(set) lazy var aiCallQuotaStore: AICallQuotaStore =
        UserDefaultsAICallQuotaStore(defaults: aiQuotaDefaults)
    /// Reports which AI rungs this device can physically reach (the cloud rungs report `false` on this
    /// SDK). Built by `FernletAIComposition` — the concrete provider type is named ONLY in that helper
    /// file, never here, so this store (which references many sealed `Private*` stores) is not flagged
    /// AI-facing by the S3 grep-wall. Injectable so a test can simulate an incapable device: the setter
    /// is internal for that, and nothing in the app assigns it.
    @ObservationIgnored lazy var aiCapabilityProvider: AIDeviceCapabilityProviding = FernletAIComposition.defaultCapabilityProvider()
    /// Names the foods in the one photo Log meal hands it, on this device only. The store passes no photo
    /// to it and holds none for it. Injectable so a test can hand in a stand-in.
    @ObservationIgnored lazy var mealPhotoReader: any MealPhotoReading = FernletAIComposition.defaultMealPhotoReader()
    /// Whether Log meal asks "What do you call it?" beside a photo: AI features are on and this iPhone's
    /// model can read a picture, however many of today's uses are left. Asks the system, so a sheet reads
    /// it once as it opens, never from a `body`.
    var readsMealPhotosOnDevice: Bool { settings.aiStatus != .off && mealPhotoReader.canReadPhotos }
    /// The routing gate every AI call site funnels through — the capability-capped `FernletModelRouter`
    /// plus the device-local quota store plus the *current* stored AI intent. Rebuilt on each read so a
    /// mid-session AI toggle is always reflected, and so the effective status is derived from the live
    /// counter at dispatch time (§3.2). Never stored — it carries no state of its own.
    var aiGate: FernletAIGate {
        FernletAIGate(
            router: FernletModelRouter(capabilityProvider: aiCapabilityProvider),
            quotaStore: aiCallQuotaStore,
            intent: settings.aiStatus
        )
    }
    /// Who a journal entry's Core Memory asks for its on-device summary (owner decision 2026-09-23 —
    /// see `rememberJournalEntry`). Production is the walled on-device stage; internal-settable ONLY
    /// so a test can hand in a double, since the Foundation model never runs in the simulator.
    @ObservationIgnored lazy var journalMemorySummarizer: any JournalMemorySummarizing = OnDeviceJournalMemorySummarizer()
    /// The one in-flight summary upgrade. R3: at most one — a newer entry cancels it, and the
    /// superseded memory simply keeps its emotion. Cancelled by the delete-all funnel's writer stop.
    /// Internal ONLY so a test can await it; production writes it solely in
    /// `requestJournalMemorySummary`.
    @ObservationIgnored var journalMemorySummaryTask: Task<Void, Never>?
    /// Test-injected override for `aiAuditLogStore` (a temp-path sink), so a delete-all test can assert
    /// the wipe leg without touching the process-global Application Support file. `nil` in production.
    @ObservationIgnored private var injectedAuditLogStore: AIAuditLogPersisting?
    /// Device-local, non-synced AI audit-log sink (Ladder §7.2). Persists the ring buffer of AI-call
    /// metadata to Application Support and is wired into `AIAuditLog.shared` at init so the log survives
    /// relaunch. Deliberately outside the snapshot/CloudKit/export — a "what left my device" record
    /// must never itself leave the device.
    @ObservationIgnored private(set) lazy var aiAuditLogStore: AIAuditLogPersisting = injectedAuditLogStore ?? FileAIAuditLogStore()
    /// Tamper-resistant store bans (Keychain-backed; survives app delete+reinstall and clock changes).
    @ObservationIgnored private(set) lazy var moderationBanStore = ModerationBanStore()
    /// Device-local cache of friends' shared fuzzy state + appearance (Phase 4). Never synced.
    ///
    /// Per-instance root like the ledgers around it, and this one has the widest wipe reach of the
    /// three: besides `resetAll`, turning the fuzzy-state share OFF clears it (`setSharesFuzzyState`),
    /// so an ordinary settings toggle in one test — not just a wipe — used to empty every other live
    /// store's cache.
    @ObservationIgnored private(set) lazy var friendStateCache =
        FriendStateCache(fileURL: FriendStateCache.fileURL(in: proximitySupportRoot))
    /// Device-local closeness signal (in-person interaction counts) + close-slot assignment (Phase 5).
    /// Never synced — closeness is a private, per-device view.
    ///
    /// Per-instance root for the same reason as the two above: `resetAll` clears it.
    @ObservationIgnored private(set) lazy var closenessLedger =
        ClosenessLedger(fileURL: ClosenessLedger.fileURL(in: proximitySupportRoot))
    /// Offline "away" hearts via the CloudKit public-DB dead-drop (bitchat adoptions Increment 3).
    /// All crypto lives on the FernletSocial side; `HeartDropCloudTransport` (CloudKitSync) ferries
    /// only rotating day tags + sealed blobs — the S3 wall seam is `HeartDropTransporting` in
    /// FernletDomainModel. Consent-gated by `settings.heartsAwayDelivery` at queue AND fetch;
    /// shares the SAME heart ledger as the live paths so the 5-minute cooldown stays one gate.
    @ObservationIgnored private(set) lazy var heartDropService: HeartDropService = {
        let service = HeartDropService(
            ledger: heartLedger,
            isEnabled: { [weak self] in self?.settings.heartsAwayDelivery ?? false },
            // A decoy sends and fetches no hearts (owner's pick, 2026-12-03): they wait, unannounced.
            isPaused: { [weak self] in self?.duressSessionActive ?? false },
            activeFriends: { [weak self] in
                (self?.proximityTrustVault.trustedPeers ?? []).filter {
                    $0.blockedAt == nil && $0.revokedAt == nil && !$0.keyAgreementPublicKey.isEmpty
                }
            },
            localDayKey: { FernletDate.dayKey(for: $0) },
            displayName: { [weak self] in self?.proximityDisplayName ?? "" },
            // This device's identity from the app's one factory (`.fernlet`, so the unchanged
            // `com.fernlet.identity` rows, carrying the sealed-backup escrow key): the service's
            // identity has no default since ProximityKit plan step A0.2.3.
            identity: .fernletApp(),
            // Files AND seal key on this store's own scope: `wipeForDeleteAll` destroys both, so
            // under the parallel test runner one store's "delete everything" would otherwise empty
            // every other live store's outbox and delete the key their sidecars are sealed with.
            // Production resolves to the unchanged Application Support paths + `com.fernlet.heartdrop`.
            storage: heartDropStorage
        )
        service.transport = HeartDropCloudTransport()
        return service
    }()
    /// The standing presence radio (mesh redesign Phase 4a/4b): broadcasts rotating pairwise-DH
    /// tags so KEPT friends recognize each other nearby, and — Phase 4b — carries in-person hearts
    /// over on-demand short-lived pairwise connections (the standalone heart radio is deleted).
    /// Lifecycle is owned by ContentView (opt-in `allowNearbyPresence` + scene + tab + lock),
    /// mirroring the other proximity listeners; the opt-out setter stops it immediately. Hearts are
    /// gated by the separate `allowNearbyHearts` setting (send + receive), consulted via the host.
    @ObservationIgnored private(set) lazy var presenceManager: PresenceManager = {
        let manager = PresenceManager(store: self, ledger: heartLedger)
        // Hearts sent/received in person feed the closeness signal (day-capped downstream).
        manager.onHeartSent = { [weak self] fingerprint in self?.closenessLedger.recordHeartSent(fingerprint: fingerprint) }
        manager.onHeartReceived = { [weak self] fingerprint in self?.closenessLedger.recordHeartReceived(fingerprint: fingerprint) }
        // Away hearts (Increment 3): our prekey bundle rides the sealed presence intro; a friend's
        // verified intro hands theirs to the drop cache; a race-window live-send failure falls
        // back to queueing the drop instead of failing outright.
        manager.heartDropBundleProvider = { [weak self] in self?.heartDropService.currentLocalBundle() }
        manager.onPeerPrekeyBundle = { [weak self] key, bundle in
            self?.heartDropService.storePeerBundle(bundle, friendSigningKey: key)
        }
        manager.queueAwayHeart = { [weak self] friend in
            self?.heartDropService.queueHeart(to: friend) == .queued
        }
        // The away-delivery consent, which presence reads only for its not-nearby copy: the same
        // setting the mesh features' capability list is handed above.
        manager.heartsAwayEnabledProvider = { [weak self] in self?.settings.heartsAwayDelivery ?? false }
        return manager
    }()
    @ObservationIgnored let derivedSignalsService = DerivedSignalsService()
    /// The silly stats page and the companion's every-few-days mention: in memory only, rebuilt on
    /// read (some of it comes from Apple Health, which never reaches synced state).
    @ObservationIgnored let sillyStats = SillyStatsService()
    @ObservationIgnored private let healthKitService: (any HealthKitServicing)?
    /// Internal for `WorkoutHealthWrites.swift`, the one other file that writes workouts through it.
    @ObservationIgnored lazy var healthSyncCoordinator = HealthSyncCoordinator(host: self, healthKitService: healthKitService)
    /// Which workouts are being written to Apple Health, so an edit made meanwhile is written too.
    @ObservationIgnored let workoutHealthWrites = WorkoutHealthWrites()
    /// Persisted tombstones for locally-removed workouts, so the workout observer can delete-and-skip an
    /// app-authored Health sample that resurfaces after its row was already removed (see `removeWorkout`).
    @ObservationIgnored private let workoutTombstones = WorkoutTombstoneStore()
    /// Workouts whose Apple Health save failed, tried again (watch plan step 9, E). In the store's device-local
    /// suite, so a test store keeps its own; never synced. Observable itself: the rows read ``WorkoutHealthRetryList/waiting``.
    @ObservationIgnored lazy var workoutHealthRetries = WorkoutHealthRetryList(defaults: sensitiveVisibilityDefaults)
    /// The one contextual Apple Health ask for workouts ("Asked the first time you log a workout…"),
    /// wired by `ContentView` at launch through ``installWorkoutHealthAccessOffer(service:preferencesStore:)``.
    /// Nil in headless stores and in tests that do not drive it — then no workout log ever prompts.
    @ObservationIgnored var workoutHealthAccessOffer: WorkoutHealthAccessOffer?
    /// The claimed offer while it runs. Every workout save awaits it first, so a workout logged while
    /// the Health sheet is up still reaches Health if the user allows it — and never if they decline.
    @ObservationIgnored private var workoutHealthAccessOfferTask: Task<Void, Never>?
    @ObservationIgnored private lazy var workoutPlanningService = WorkoutPlanningService(host: self)
    @ObservationIgnored private lazy var mealResolutionService = MealResolutionService(host: self)
    /// The Sealed backup coordinator (and through it the v2 engine). The journal backup reads and
    /// merges into THIS store's sealed journal repository when it is the concrete one (tests inject an
    /// isolated store; a decorator falls back to the shared one) — the same rows `JournalSealingCoordinator`
    /// writes, whose hook marks the journal upload owed (design 2026-09-30, §4.4).
    @ObservationIgnored private lazy var sealedBackupCoordinator = SealedBackupCoordinator(
        host: self,
        journalRepository: providedJournalNarrativeRepository as? JournalNarrativeRepository
    )
    /// The opt-in own-photo escrow backup (security-hardening Phase 5, step 5b) — the sanctioned
    /// cross-device route for meal / recipe / progress photos once their key is device-bound.
    /// Owns its own store instances over `photoDocumentsDirectory`; see `OwnPhotoBackupCoordinator`.
    @ObservationIgnored private lazy var ownPhotoBackupCoordinator = ownPhotoBackupCoordinatorFactory?(self)
        ?? OwnPhotoBackupCoordinator(host: self, documentsDirectory: photoDocumentsDirectory)
    /// Builds `ownPhotoBackupCoordinator` over this store. Nil in production, where the coordinator
    /// gets the real identity, CloudKit and `UserDefaults.standard`; a test sets it BEFORE the first
    /// photo-backup call, to drive the store's own enable, Retry and wipe legs over a mock record
    /// database (bug confirmation 2026-10-15 §1).
    @ObservationIgnored var ownPhotoBackupCoordinatorFactory: ((FernletStore) -> OwnPhotoBackupCoordinator)?
    @ObservationIgnored private lazy var snapshotSaveCoordinator = SnapshotSaveCoordinator(
        repository: diary.repository,
        buildSnapshot: { [unowned self] in self.currentSnapshot() },
        onAfterSave: { [weak self] didPersist in self?.handleAfterSnapshotSave(didPersist: didPersist) }
    )
    /// Read-only SQLite-backed bundled food store + user-item snapshot. Replaces the old in-memory
    /// `bundledFoodItems` array; see FoodCatalog.swift. Forwarded to DiaryStore (it owns it).
    var foodCatalog: FoodCatalog { diary.foodCatalog }
    /// Loads the full branded catalog (an asset pack Apple hosts) and attaches it to `foodCatalog` at launch;
    /// held for the app session. See BrandedCatalogResourceLoader.
    /// Settings' "Packaged foods" box reads its state and drives its buttons.
    @ObservationIgnored let brandedCatalogLoader = BrandedCatalogResourceLoader()
    @ObservationIgnored private var isReloadingFromRepository = false
    /// A change came in while a reload was running: that reload takes another round.
    @ObservationIgnored private var reloadAskedForAgain = false
    /// The app container's Documents directory — the production root of every own-photo corpus below
    /// and the input to the own-photo key migration. Falls back to the temporary directory only if the
    /// container is unreachable (the historical behavior of each store's inline expression).
    nonisolated static let defaultPhotoDocumentsDirectory: URL =
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        ?? URL(fileURLWithPath: NSTemporaryDirectory())

    /// THIS store's own-photo root — the directory the three own-photo corpora, the escrow backup
    /// coordinator and the key migrator all hang off. Production always resolves it to
    /// `defaultPhotoDocumentsDirectory`.
    ///
    /// Per-instance rather than static because it is shared *mutable on-disk state*: `resetAll` and
    /// `deleteAllData` call `deleteAll()` on all three corpora, so with one process-wide directory any
    /// store that wipes destroys the photos of every other live store. Under the test runner —
    /// XCTest and Swift Testing suites run in parallel in ONE process — that is a live cross-suite
    /// race, not a theoretical one. Injectable so each test store gets its own temp root, mirroring
    /// the `appGroupDirectory` and `webImageAttemptDefaults` seams.
    @ObservationIgnored nonisolated let photoDocumentsDirectory: URL
    /// THIS store's proximity-sidecar root — the friend photo-wall cache + its preferences, built by
    /// `MeshNetworkManager` off `ProximityHost.proximitySupportDirectory` (which the adapter forwards
    /// here). Per-instance for exactly the reason `photoDocumentsDirectory` is: the wall's index is a
    /// whole-file re-save, so a process-wide path lets one live manager overwrite another's album.
    ///
    /// Note this is the OTHER side of the Phase-5 media-key split — the wall stays on the
    /// backup-restorable `friendWall` key — so it deliberately gets its own root rather than hanging
    /// off the own-photo one. Production always resolves to `Application Support/Fernlet`, the path
    /// the cache has always used: `FernletConnections`' `FernletProximityStorage.productionDirectory`,
    /// since ProximityKit computes no directory for any host (plan step A0.6); nothing shipped is
    /// migrated.
    @ObservationIgnored nonisolated let proximitySupportRoot: URL
    /// Keychain service for THIS store's heart-drop material — the prekey private halves and the key
    /// that seals the three heart-drop sidecars, which live under one service by design so a
    /// delete-all takes them together (see `HeartDropSidecarSeal`).
    ///
    /// Injectable for the same reason `proximitySupportRoot` is, and it has to move WITH that root:
    /// `heartDropService.wipeForDeleteAll()` deletes the whole service, so a store whose files were
    /// isolated but whose key was not would still have its sealed sidecars rendered unopenable — and
    /// quarantined — by any other live store's wipe. Production always resolves to the unchanged
    /// `com.fernlet.heartdrop`.
    @ObservationIgnored nonisolated let heartDropKeychainService: String
    /// THIS store's app-group root — the shared `<group.MBO.Fernlet>/FernletWidgets/` directory
    /// holding the guided-run and cooking-run state files, the inbound widget-action queue and the
    /// widget snapshot. NIL means the real container, which is what production always passes.
    ///
    /// One seam for all four because they are genuine co-tenants of ONE directory: a test that wants
    /// a simulated relaunch to see its in-flight run should see its queued widget taps too, which is
    /// what a real relaunch does. `resetAll` clears the two run files and `deleteAllData` clears the
    /// queue, so on the process-wide container any wiping test destroyed all of it for every
    /// concurrently-live store — and `GuidedWorkoutRunStoreTests` reads that very file.
    @ObservationIgnored nonisolated let appGroupDirectory: URL?
    /// Optional direct Messages-catalog directory for tests. Production resolves the distinct
    /// `<group.MBO.Fernlet>/FernletMessages/` directory only when the catalog is activated.
    @ObservationIgnored nonisolated let messagesCatalogDirectory: URL?
    /// Defaults suite backing THIS store's device-local AI-call counter. `.standard` in production.
    ///
    /// The identity here is a UserDefaults SUITE, not a path — the same lesson the heart-drop seal
    /// key taught, one axis over. `deleteAllData` calls `aiCallQuotaStore.reset()`, so on `.standard`
    /// one store's wipe zeroes the counter of every other live store. Deliberately NOT folded into
    /// `sensitiveVisibilityDefaults`: that suite is shared with `AgeAssuranceStore` because both are
    /// sensitive-surface state, and a daily AI-call count is neither.
    @ObservationIgnored let aiQuotaDefaults: UserDefaults
    /// The two halves above as the one value FernletSocial's heart dead-drop takes, so the heart-drop
    /// stores this store builds can never end up half-isolated.
    @ObservationIgnored nonisolated var heartDropStorage: HeartDropStorageScope {
        HeartDropStorageScope(directory: proximitySupportRoot, keychainService: heartDropKeychainService)
    }
    /// THIS store's sealed mesh-session scope (P3 item 2): the directory holding
    /// `MeshSessionContext.sealed` plus the keychain service holding the key that seals it.
    ///
    /// **Derived rather than injected, on purpose.** Both halves ride isolation axes this store
    /// already carries — `proximitySupportRoot` for the file and `heartDropKeychainService` for the
    /// key — so a test store isolated for the friend photo wall and the heart-drop sidecars is
    /// isolated for mesh-session state for free, and one that is NOT already fails
    /// `PhotoDirectoryIsolationTests` (whose `deleteAllData` trigger covers both lists). A fourth
    /// injectable seam would add a fourth way to forget one. Production resolves to
    /// `Application Support/Fernlet` + `com.fernlet.mesh-session`, unchanged, the scope
    /// `MeshSessionStorageScope.production(for: proximityNamespace, directory: proximitySupportRoot,
    /// installBinding: proximityInstallBinding)` would build there. The scope carries
    /// ``proximityNamespace``, which names the file and the seal key's account (plan step A0.2.8), and
    /// ``proximityInstallBinding``, Fernlet's `DeviceBindingID` adapter, which the file is sealed and
    /// opened under (plan step A0.2.9).
    ///
    /// Nothing writes through this scope yet — P3 item 2a builds the store and its wipe; item 2b
    /// wires the session manager to it. The delete-all leg is here from the first commit anyway,
    /// because a persisted surface with no wipe row is what the wall exists to catch.
    @ObservationIgnored nonisolated var meshSessionStorage: MeshSessionStorageScope {
        MeshSessionStorageScope(
            namespace: proximityNamespace,
            directory: proximitySupportRoot,
            keychainService: MeshSessionStorageScope.keychainService(besideHeartDrop: heartDropKeychainService, in: proximityNamespace),
            installBinding: proximityInstallBinding
        )
    }
    /// This store's sealed ROUTED-CONTENT scope (network migration P5 item 3, plan §11/§19.5):
    /// the directory holding `MeshRoutedIndex.sealed`, its `.corrupt` quarantine sibling and the
    /// `MeshRoutedChunks` payload files, plus the keychain service holding the key that seals them.
    ///
    /// **Derived, not injected**, for exactly the reason `meshSessionStorage` above is: both halves
    /// come from seams the test walls already enforce — `proximitySupportRoot` for the files and
    /// `heartDropKeychainService` for the key — so a test store isolated for the friend photo wall
    /// and the heart-drop sidecars is isolated for routed custody for free, and one that is NOT
    /// already fails `PhotoDirectoryIsolationTests`. A fourth injectable seam would add a fourth way
    /// to forget one. Production resolves to `Application Support/Fernlet` +
    /// `com.fernlet.mesh-routed`, unchanged, the scope `MeshRoutedStorageScope.production(for:
    /// proximityNamespace, directory: proximitySupportRoot, installBinding: proximityInstallBinding)`
    /// would build there. The scope carries
    /// ``proximityNamespace``, which names the files and the seal key's account and holds the labels
    /// the store measures under (plan step A0.2.8), and ``proximityInstallBinding``, Fernlet's
    /// `DeviceBindingID` adapter, which the files are sealed and opened under (plan step A0.2.9).
    ///
    /// Its own keychain service rather than a lodger under the mesh-session one: one fate per
    /// service is the only arrangement a service-wide delete can express honestly, and a session
    /// wipe must not leave routed ciphertext on disk as bytes nothing can open.
    ///
    /// Nothing writes through this scope yet — P5 item 3 builds the store and its wipe; item 6 wires
    /// the drain to it. The delete-all leg is here from the first commit anyway, because a persisted
    /// surface with no wipe row is what the wall exists to catch.
    @ObservationIgnored nonisolated var meshRoutedStorage: MeshRoutedStorageScope {
        MeshRoutedStorageScope(
            namespace: proximityNamespace,
            directory: proximitySupportRoot,
            keychainService: MeshRoutedStorageScope.keychainService(besideHeartDrop: heartDropKeychainService, in: proximityNamespace),
            installBinding: proximityInstallBinding
        )
    }
    /// The user's OWN at-rest media key (security-hardening Phase 5), used by all three own-photo
    /// stores below. Separate keychain row from the friend photo wall's, which stays on the
    /// original backup-restorable key inside `MeshNetworkManager`.
    ///
    /// Not `Sendable`: each store constructs its own instance of the same role (they read one
    /// keychain row, so they share the key material and differ only in their private cache), and
    /// every one of them stays on this main-actor store — see `PrivateMediaKeyProviding`.
    /// `ownPhotoLegacyKeyProvider` is the PRE-SPLIT key, injected as the read-path dual-open
    /// fallback for own files not yet re-sealed under the own key — and dropped (nil) the moment the
    /// own key is device-bound, which is what makes that binding mean anything (step 5c). Since
    /// Phase 3 of the crypto standardization plan required the `FMA2` marker on read, that fallback
    /// reaches only marked files and in practice recovers nothing: every file the pre-split key
    /// actually sealed predates the marker. It is kept because dropping it is the BINDING's job and
    /// not a read path's.
    nonisolated private static func ownPhotoKeyProvider() -> KeychainPrivateMediaKeyProvider {
        KeychainPrivateMediaKeyProvider(role: .ownPhotos)
    }
    /// The pre-split (now friend-wall) key, read-only: `mintsIfAbsent: false` so a fallback probe
    /// can never CREATE the wall's row — a fresh random key would open nothing and would install a
    /// row that later looks authoritative.
    ///
    /// Nil once the own-photos row is device-bound. The question is asked of the KEYCHAIN, not of a
    /// persisted flag, so a device restored from a backup taken before the flip (bound row absent,
    /// loose row restored) correctly keeps its fallback. Safe by construction: the row can only be
    /// bound after the media at-rest sweep proved this device could walk and classify every
    /// own-photo location (`OwnPhotoKeyBinder`'s first gate half; it was `OwnPhotoMigrationLatch`
    /// until that pass was retired).
    ///
    /// Internal rather than private purely so `OwnPhotoKeyBindingTests` can pin that biconditional
    /// — "fallback present exactly when the key is not bound" is the property, and asserting it on
    /// the real wiring beats re-deriving it in a test.
    ///
    /// Resolved once per store construction, so a binding that happens mid-session (the launch pass,
    /// or the user's consent tap) leaves the fallback in place until the next launch. Deliberately
    /// not re-resolved: the fallback can only ever open bytes sealed under a key this app owns, the
    /// latch already proved there are none left, and rebuilding live store instances to shed a
    /// no-op code path would be the riskier change.
    nonisolated static func ownPhotoLegacyKeyProvider() -> KeychainPrivateMediaKeyProvider? {
        guard !OwnPhotoKeyBinder.isOwnPhotoKeyDeviceBound() else { return nil }
        return KeychainPrivateMediaKeyProvider(role: .friendWall, mintsIfAbsent: false)
    }
    /// Lazy (rather than an inline initializer) so it can hang off the per-instance
    /// `photoDocumentsDirectory` — see that property for why the root is not static.
    /// Each own-photo corpus carries its W-19 quarantine (`LegacyQuarantine/<corpus>/`), so the
    /// corpus's `deleteAll()` in `deletePhotoCorpora` clears the photos a restore set aside too.
    @ObservationIgnored private lazy var mealPhotoStore = MealPhotoStore(
        directory: OwnPhotoCorpusLayout.mealPhotosDirectory(in: photoDocumentsDirectory),
        keyProvider: FernletStore.ownPhotoKeyProvider(),
        legacyKeyProvider: FernletStore.ownPhotoLegacyKeyProvider(),
        legacyQuarantine: OwnPhotoLegacyQuarantine(
            documentsDirectory: photoDocumentsDirectory, corpusDirectoryName: OwnPhotoCorpusLayout.mealPhotosDirectoryName
        )
    )
    /// The user's gym progress-photo timeline (#11). Body photos, so it seals the bytes AND the dated
    /// index; reuses the same hardened media path as meal photos, in its own directory.
    @ObservationIgnored private lazy var progressPhotoStore = ProgressPhotoStore(
        directory: OwnPhotoCorpusLayout.progressPhotosDirectory(in: photoDocumentsDirectory),
        keyProvider: FernletStore.ownPhotoKeyProvider(),
        legacyKeyProvider: FernletStore.ownPhotoLegacyKeyProvider(),
        legacyQuarantine: OwnPhotoLegacyQuarantine(
            documentsDirectory: photoDocumentsDirectory, corpusDirectoryName: OwnPhotoCorpusLayout.progressPhotosDirectoryName
        )
    )
    /// The recipe's picture (#1), sealed and keyed by the recipe id. Holds the user's own photo —
    /// which always wins — or, since the 2026-08-09 owner decision (reversing the 2026-07-16
    /// "no external image fetch" tester decision), a web-imported recipe's page picture, downloaded
    /// once by a user-present path and sealed through the same normalize-and-encrypt pipeline.
    @ObservationIgnored private lazy var recipePhotoStore = MealPhotoStore(
        directory: OwnPhotoCorpusLayout.recipePhotosDirectory(in: photoDocumentsDirectory),
        keyProvider: FernletStore.ownPhotoKeyProvider(),
        // Recipe photos never had a plaintext generation — fail closed on unsealed on-disk bytes.
        allowsLegacyPlaintextUpgrade: false,
        legacyKeyProvider: FernletStore.ownPhotoLegacyKeyProvider(),
        purpose: FernletCryptoPurpose.AEAD.recipePhotoV2,
        legacyQuarantine: OwnPhotoLegacyQuarantine(
            documentsDirectory: photoDocumentsDirectory, corpusDirectoryName: OwnPhotoCorpusLayout.recipePhotosDirectoryName
        )
    )
    /// Backing store for ``RecipeWebImageAttemptMemory`` — the device-local "one automatic
    /// web-image attempt per device" bookkeeping (the synced half of that contract is
    /// `RecipeWebImport.webImageSuppressed`). Injectable so tests can isolate it from the shared
    /// `.standard` suite, mirroring `pastDayJournalScrubDefaults`.
    @ObservationIgnored var webImageAttemptDefaults: UserDefaults = .standard
    /// Backing store for ``RecipePortionGramsMemory`` — the person's own "grams in one" for a food,
    /// given in the recipe editor in place of a USDA typical size (ingredient-search round, F4b).
    /// Injectable so tests can isolate it from the shared `.standard` suite, like
    /// `webImageAttemptDefaults`; nothing reads it during init.
    @ObservationIgnored var recipePortionGramsDefaults: UserDefaults = .standard
    /// Backing store for ``WorkoutCalibrationDeferral`` — the device-local "Not now" on a strength
    /// check (w4): the moment a check may be offered again. Injectable so tests can isolate it from
    /// the shared `.standard` suite, like `webImageAttemptDefaults`; nothing reads it during init.
    @ObservationIgnored var calibrationDeferralDefaults: UserDefaults = .standard
    /// Backing store for ``FoodSearchCorrectionMemory`` — the device-local record of searches the
    /// user has corrected once (research §26 fix 1.10), republished into `foodCatalog` as a ranking
    /// input.
    ///
    /// An INIT PARAMETER and a `let`, not a settable `var` like `webImageAttemptDefaults`, and that
    /// difference is load-bearing: this suite is READ DURING INIT (`finishCommonWiring` publishes the
    /// alias map into the catalog), so a post-hoc assignment lands after the read and the store spends
    /// its first moments answering searches out of the process-global `.standard` suite. That is the
    /// repo's shared-disk-root hazard class — a correction planted by one test changes what an
    /// uninjected store returns, and persists in the simulator container across runs. Tests pass
    /// `uniqueFoodSearchCorrectionDefaults()`; the launch path passes `.standard`, which is the real
    /// device memory.
    @ObservationIgnored let foodSearchCorrectionDefaults: UserDefaults
    /// This device's HealthKit residue cache — where the HealthKit readings live now that the
    /// storage strip keeps every one of them out of the synced rows and blob (owner decision
    /// 2026-09-23). The diary overlays it on every day it hands out; today's residue is recorded at
    /// the HealthKit ingestion points (`updateHealthContext`, the workout-sync upsert/removal), a
    /// past day's by the diary's past-day write. See `FernletStore+HealthKitResidue.swift`.
    ///
    /// An INIT PARAMETER, like `foodSearchCorrectionDefaults`, because the wiring reads it at once
    /// (today's day is overlaid in `completeDiaryWiring`). Unlike every other isolation seam, nil is
    /// NOT production here: the synchronous initializer (tests, previews) defaults to a fresh
    /// in-memory cache, so a store that is not handed one can never share or wipe another's — which is
    /// why no grep-wall pins direct constructions. The launch path (`FernletStore.load`) always
    /// passes `FileDeviceHealthResidueStore.production`.
    @ObservationIgnored let deviceHealthResidueStore: any DeviceHealthResidueStoring
    /// The file an older build kept its AI day summaries in (``RetiredDaySummaryFile``), removed by the
    /// launch pass and by "Delete everything". Nil, which touches no file, for every store but the
    /// launch path's (`FernletStore.load`), the same rule as ``guidedPlanFile``.
    @ObservationIgnored var retiredDaySummaryFile: RetiredDaySummaryFile?
    /// The travel days Tier-2 reads (G7 follow-on, 2026-11-15): the newest snapshot of this
    /// iPhone's travel days by day key, each with its flight's English cities, published from the
    /// map's vault and the passport by `publishTierTwoTravel(now:)` and read by the Tier-2 refresher
    /// after each save (`FernletStore+HealthKitResidue.swift`). In memory only, never persisted: the
    /// travel days themselves stay in the map's vault. Empty in a decoy, with "Airports and flights"
    /// off, and after "Delete everything".
    @ObservationIgnored let tierTwoTravel = TierTwoTravelHolder()
    /// The World map's sealed, device-only location history (World build; `WorldMapVault`). The test
    /// initializer defaults to an ephemeral vault (a temporary folder, in-memory keys); the launch path
    /// uses the production one. Reached for the wipe through ``worldFog`` (`resetAll`).
    @ObservationIgnored let worldMapVault: WorldMapVault
    /// The World map's fog: whether readings lift it, the lifted cells, and the decoy rule
    /// (`WorldFogKeeper`). Lazy, so a store that never shows the map never reads the vault. Its map-widget
    /// picture (round 6b) is this store's `appGroupDirectory`'s, so a test store's wipes stay in its folder.
    @ObservationIgnored private(set) lazy var worldFog: WorldFogKeeper = {
        let keeper = WorldFogKeeper(vault: worldMapVault)
        keeper.widgetMap = WorldWidgetMapFile(directory: appGroupDirectory)
        // The saved lines go with the vault. ``worldLocation`` takes this over with its diary's part added.
        keeper.onCleared = { [weak self] in self?.workoutRoutesChanged() }
        // The passport's own Sealed backup owes an upload after a saved first visit or a wipe (round 7).
        // A flight added also asks for the map where it lands, if the person chose "Download maps".
        keeper.atlas.onPassportChanged = { [weak self] in
            self?.markSealedBackupDirty(.worldPassport)
            self?.wantWorldMaps()
        }
        // A ride a cycling workout overlaps is no drive (F13 2B): the log holds Fernlet's own bike rides and Health's.
        keeper.cyclingWorkouts = { [weak self] interval in self?.worldCyclingWorkouts(during: interval) ?? [] }
        // Rides count only while background mapping is on as Settings shows it: the switch AND Always still allowed
        // (F13 1A; with iOS dropped to While Using, Settings shows it off, so nothing is counted with Fernlet open).
        keeper.countsRides = { [weak self] in
            Self.countsWorldRides(switchOn: WorldMapPreferences.alwaysLowPower(),
                                  permission: self?.worldLocation.permission ?? .notAsked)
        }
        return keeper
    }()
    /// Whether ``worldMaps`` exists yet, so a decoy's edges don't make it.
    @ObservationIgnored private(set) var worldMapsStarted = false
    /// The downloaded maps (`MapStoreKeeper`; `FernletStore+MapRegions` says which are asked for). Its folder is beside
    /// this store's map vault, so a test store's stays in its own temporary place; a test may put its own keeper here.
    @ObservationIgnored lazy var worldMaps: MapStoreKeeper = adoptWorldMaps(
        MapStoreKeeper(shelf: .beside(worldMapVault), source: AppleHostedMapEdition(), trialLandFiles: { WorldTrialLand.bundled() },
                       hasWatchApp: { [weak self] in self?.watchLink.transport?.hasCounterpart == true },
                       isDecoy: { [weak self] in self?.duressSessionActive ?? true })) {
        didSet { _ = adoptWorldMaps(worldMaps) }
    }
    /// Wires `keeper` to the maps that draw its regions.
    private func adoptWorldMaps(_ keeper: MapStoreKeeper) -> MapStoreKeeper {
        worldMapsStarted = true
        keeper.onRegionsChanged = { [weak self] in self?.showWorldMapRegions() }
        keeper.onLandChanged = { [weak self] in self?.showWorldMapLand() }
        // "Use standard maps" brings the full coast and water from Apple; "Download maps" asks for nothing here.
        keeper.onChoice = { [weak self] answer in
            guard answer == .standard, let self else { return }
            Task { await self.worldShorePack.askIfNeeded() }
        }
        return keeper
    }
    /// Asks Apple for the full coast and water pack while the app is open, and swaps it in under the maps when it
    /// arrives (`WorldShorePackRequest`). Public data, the same file for everyone, so a decoy asks and draws alike.
    @ObservationIgnored private(set) lazy var worldShorePack = WorldShorePackRequest(
        source: WorldShorePackFile.appSource(), choice: { WorldMapPreferences.mapsChoice() },
        hasFull: { [weak self] in self?.worldFog.atlas.hasFullShore ?? true },
        adopt: { [weak self] mask in self?.worldFog.atlas.adoptFullShore(mask) })
    /// Whether ``worldLocation`` exists yet. Observed, so a reader that must never start CoreLocation itself
    /// (Settings' Home map tile, which can draw under the launch screen) shows the permission once it does.
    private(set) var worldLocationStarted = false
    /// ``worldLocation`` once something else has started it, else nil; never starts it (Settings' Home map
    /// tile; Log meal's usual meals, `FernletStore+MealPlaces`, which may use a reading already taken).
    var worldLocationIfStarted: WorldLocationSource? { worldLocationStarted ? worldLocation : nil }
    /// The World map's location (`WorldLocationSource`), following the permission the person gave.
    /// Lazy, so nothing asks CoreLocation for anything until the launch screen lifts (the map's location runs
    /// while Fernlet is open, W-09 (i)), or, with background mapping on, until the store loads
    /// (`armWorldBackgroundMappingAtLaunch()`, W-09 B1); every reading goes to
    /// ``worldFog``, which decides whether it lifts the fog. A source a locked launch already started before the
    /// store (`WorldLockedMapping`, owner 2026-11-09) is taken over rather than a second one built: its drive, fence
    /// or listen carries on, and its car book reads the disk again now the phone allows it. A road trip's passenger
    /// traces no drive (`wireWorldRoadTrip(to:adopted:)`, owner-approved 2026-11-10).
    @ObservationIgnored private(set) lazy var worldLocation: WorldLocationSource = {
        worldLocationStarted = true
        let adopted = WorldLockedMapping.shared.handOver()
        let source = adopted ?? WorldLocationSource()
        if adopted != nil {
            source.cars.isDecoy = duressSessionActive
            source.cars.reload()
        }
        source.onFix = { [weak self] fix in
            self?.liftWorldFog(fix)
            self?.wantWorldMapsAhead(of: fix)
            self?.recordWorldWalk(fix)
            self?.guidedOutdoor.record(fix, in: self?.guidedRunState)
            self?.guidedOutdoorCardMayHaveChanged()
            self?.noteWorldPlace(from: fix)
            self?.watchArrivalMayHaveChanged()
        }
        source.hotelOffers.onArrivalChange = { [weak self] in self?.watchArrivalMayHaveChanged() }
        source.onGuidedLocationLost = { [weak self] in
            self?.guidedOutdoor.locationLost()
            self?.guidedOutdoorCardMayHaveChanged()
        }
        source.onVisit = { [weak self] visit in
            self?.worldPlaces.handleVisit(visit)
        }
        // A walk the person started that ends by itself (owner 2026-11-30): logged as far as it went on foot.
        source.onWalkEnded = { [weak self] end, notAfter in self?.endWorldWalkBySelf(end, notAfter: notAfter) }
        source.walkIsStill = { [weak self] now in self?.worldWalk.isStill(at: now) ?? false }
        // A subway hop the source inferred (owner 2026-11-21): the fog keeper keeps it, never in a decoy.
        source.onSubwayHop = { [weak self] hop in self?.worldFog.keepSubwayHop(hop) }
        // The tracker diary (owner 2026-11-21): sealed in the map's vault, nothing in a decoy, gone with every wipe.
        source.diary.attach(vault: worldMapVault)
        source.diary.mayWrite = { [weak self] in !(self?.duressSessionActive ?? true) }
        worldFog.onCleared = { [weak self, weak source] in
            source?.diary.forget()
            self?.workoutRoutesChanged()
        }
        wireWorldRoadTrip(to: source, adopted: adopted != nil)
        return source
    }()
    /// "Where you've been"'s capture (`WorldPlacesKeeper`; `FernletStore+WorldPlaces`): the stops the map
    /// notes, waiting in the same vault as the fog until Private folds them under its hub key. Lazy, like
    /// the fog, and it follows the decoy.
    @ObservationIgnored private(set) lazy var worldPlaces: WorldPlacesKeeper = {
        let keeper = WorldPlacesKeeper(vault: worldMapVault, lookup: worldPlaceLookup)
        // A stop's look-up, asked again once the person has stayed (W-13), runs only under the same gate as
        // a reading's: the map's own location, the app in front, no decoy.
        keeper.mayRecheck = { [weak self] in self?.worldPlaceNotingAllowed ?? false }
        return keeper
    }()
    /// Where each solo camera photo was taken (`PhotoPlaceStore`; `FernletStore+WorldPlaces`), in the same
    /// vault and cleared with it.
    @ObservationIgnored private(set) lazy var worldPhotoPlaces = PhotoPlaceStore(vault: worldMapVault)
    /// The place lookup visits and photos' places are decided through, and kept places' names asked for again
    /// by reference: Apple's map on the launch path, a lookup with no answer in a test-built store (nothing
    /// named, no photo place kept).
    @ObservationIgnored let worldPlaceLookup: any WorldPlaceLooking
    /// The World map's saved walk lines (`WorldRouteStore`), sealed in the same vault as the fog and
    /// cleared with it. Lazy, like the fog.
    @ObservationIgnored private(set) lazy var worldRoutes = WorldRouteStore(vault: worldMapVault)
    /// The walk recording now, if any (`WorldWalkRecorder`; `FernletStore+WorldWalk`).
    @ObservationIgnored let worldWalk = WorldWalkRecorder()
    /// The walk's card on the Lock Screen and in the Dynamic Island (`WalkLiveActivityController`; hike Live Activity
    /// step 4). Tests put their own in.
    @ObservationIgnored var walkCard = WalkLiveActivityController()
    /// The guided run, walk or ride outdoors recording now, if any (watch plan step 6): the same recorder as a map
    /// walk's, fed the same readings. ``guidedOutdoor`` starts, feeds and drops it.
    @ObservationIgnored let guidedOutdoorRecorder = WorldWalkRecorder()
    /// The workouts with a line on this iPhone, for `hasWorkoutRoute(_:)`: read from the vault on the first ask and
    /// kept until a line is saved or deleted (`workoutRoutesChanged()`). Nil when not read, or when it couldn't be.
    @ObservationIgnored var workoutRouteIDs: Set<UUID>?
    /// Goes up whenever ``workoutRouteIDs`` is forgotten, so a view that asked asks again. Apart from the set, so
    /// that reading the set for a view's first ask changes nothing the view watches.
    var workoutRouteRevision = 0
    /// A walk logged without the walk bar's End (owner 2026-11-30): it ended by itself, or an earlier launch saved it.
    /// Home takes it for its note and sets it back to nil. Memory only.
    var worldWalkEndedBySelf: WorldLoggedWalk?
    /// Where the person's workout spaces are (`SpacePinStore`; `FernletStore+WorldPins`), in the same
    /// vault as the fog and cleared with it.
    @ObservationIgnored private(set) lazy var worldSpacePins = SpacePinStore(vault: worldMapVault)
    /// The disposable camera's roll on your own (`SoloCameraRoll`; `FernletStore+SoloCamera`): today's
    /// film, the sealed device-only solo corpus, and a decoy's shots in memory. Follows the decoy above.
    @ObservationIgnored private(set) lazy var soloCamera: SoloCameraRoll = {
        let roll = SoloCameraRoll(store: SoloCameraPhotoStore(directory: soloCameraDirectory), isDecoy: duressSessionActive)
        // Deleting a solo photo deletes where it was taken (World build step 5c).
        roll.onDeleted = { [weak self] id in self?.forgetSoloPhotoPlaces([id]) }
        return roll
    }()
    /// The road trips' photo roll (`RoadTripPhotoRoll`; `FernletStore+RoadTripPhotos`, World-RoadTrip-Spec PR 3): the
    /// sealed `RoadTripPhotos/` corpus under this store's proximity root and the photos' places in the map's vault,
    /// cleared with it. Follows the decoy above.
    @ObservationIgnored private(set) lazy var roadTripPhotos = RoadTripPhotoRoll(
        store: RoadTripPhotoStore(directory: roadTripPhotoDirectory),
        places: PhotoPlaceStore(vault: worldMapVault, file: .roadTripPhotoPlaces, limit: RoadTripPhotoStore.maxPhotos),
        isDecoy: duressSessionActive)
    /// Recipe ids whose web-image download is currently in flight. Guards the entry to
    /// ``fetchRecipeWebImageIfNeeded(for:)`` so the paste-import fire-and-forget task and the
    /// detail's first-open task — both of which can hold the same not-yet-attempted recipe copy —
    /// never run the download twice concurrently. Memory-only: an in-flight fetch never outlives
    /// the session.
    @ObservationIgnored private var webImageFetchesInFlight: Set<UUID> = []
    /// Injected (or nil → default) journal narrative repository, captured so the lazily-built
    /// `journalSealingCoordinator` can own it.
    @ObservationIgnored private let providedJournalNarrativeRepository: (any JournalNarrativeStoring)?
    @ObservationIgnored private lazy var journalSealingCoordinator = JournalSealingCoordinator(
        host: self,
        narrativeRepository: providedJournalNarrativeRepository ?? JournalNarrativeRepository()
    )
    @ObservationIgnored private var isProcessingSharedRecipeImportQueue = false
    /// Widget bridge (nil until `activateWidgetBridge()` wires it from ContentView at store-ready,
    /// so unit tests stay hermetic — no app-group writes/WidgetCenter pokes unless a test injects
    /// its own mirror). Publishes the benign snapshot after every persisted save.
    @ObservationIgnored var widgetSnapshotMirror: WidgetSnapshotMirror?
    /// Nil until the loaded app explicitly activates the Messages composer catalog. This keeps
    /// tests and headless imports from touching App Group storage without an intentional seam.
    @ObservationIgnored var messagesCatalogPublisher: FernletMessagesCatalogPublisher?
    /// Inbound queue of widget App-Intent actions (injectable directory for tests).
    @ObservationIgnored lazy var pendingWidgetActionQueue =
        PendingWidgetActionQueue(directory: appGroupDirectory)
    @ObservationIgnored private var isProcessingPendingWidgetActions = false
    /// Inbound queue of recipes shared in from the share extension. One instance shared by the drain
    /// and by "delete everything", so a wipe can't miss a queue the drain would still find.
    ///
    /// THIS store's queue file, pinned at init from `sharedRecipeImportQueueFileURL:`. Nil — what
    /// production always passes — means the real
    /// `<group.MBO.Fernlet>/SharedRecipeImports/PendingRecipeURLs.json`. That is a DIFFERENT app-group
    /// subdirectory from `appGroupDirectory`'s `FernletWidgets/`, and the seam is a file rather than a
    /// directory because the queue owns exactly one.
    ///
    /// Injectable for the reason the container roots are: `deleteAllData` calls `clear()` on it, so on
    /// the production path one store's wipe empties the inbox of every concurrently-live store. Unlike
    /// the widget files, nothing in the suite reads the production queue today — this one is latent,
    /// and the natural way to write the test that would trip it (read `store.sharedRecipeImportQueue`
    /// rather than hand-injecting one) is exactly what joins the race.
    ///
    /// Nil meaning production is load-bearing well beyond tests: the share extension is a separate
    /// process with NO seam and its own hand-copied path resolution, so an app that resolved anywhere
    /// else would strand every shared-in recipe in a file nothing drains — and there is no
    /// share-extension test target to catch it.
    @ObservationIgnored var sharedRecipeImportQueue: SharedRecipeImportQueue
    /// Read-only abstract egress from the private cycle data into scoring. Nil until the app wires a
    /// `PeriodContextBridge`; when nil (or the opt-in is off) scoring is byte-identical to period-unaware.
    @ObservationIgnored private(set) var periodScoringContext: (any PeriodScoringContextProviding)?
    /// Read-only stress ("body signals") context for the gentle scoring nudge. Nil until the app wires a
    /// `StressService`; when nil (or the opt-in is off) scoring is byte-identical to stress-unaware.
    @ObservationIgnored private(set) var stressScoringContext: (any StressScoringContextProviding)?

    /// Device-local Worry Box seams (the `WorryBoxService` is a `ContentView` @State, not owned here).
    /// The lifetime "worries let go" count is read through `worriesLetGoProvider` — it stays device-local
    /// (never the synced milestone ledger) so worry metadata honors the box's "never sync" promise —
    /// and `worryBoxResetHook` lets `resetAll` purge the sealed worry rows + count. The hook returns
    /// whether the row delete landed — `Bool` like the sealed delete hooks, so a failed (or unwired)
    /// purge reaches the "delete everything" outcome instead of being swallowed while the dialog
    /// promises "Worry Box notes" are gone.
    @ObservationIgnored var worriesLetGoProvider: (() -> Int)?
    @ObservationIgnored var worryBoxResetHook: (() -> Bool)?
    /// Tells the Worry box (`WorryBoxService.setDecoy(_:)`) when a duress decoy opens or closes;
    /// called from ``duressSessionActive``'s `didSet`. Wired in `ContentView` beside the reset hook.
    @ObservationIgnored var worryBoxDecoyHook: ((Bool) -> Void)?

    /// Scrub seam for the cycle-visibility gate. Same shape as `worryBoxResetHook`: the
    /// `PeriodTrackerStore` is `ContentView` state, not owned here, but hiding must drop its resident
    /// plaintext synchronously — a gate that only refuses the NEXT load would leave up to 240 days of
    /// decrypted narratives in memory until process death.
    ///
    /// Intimacy has no equivalent hook: its caches are `@State` on `CycleTrackerView`, which this
    /// layer cannot reach. That view scrubs itself via `.onChange(of: isIntimacyTrackingVisible)`, and
    /// `loadIntimacyCalendar`'s own gate catches anything that slips past.
    @ObservationIgnored var periodScrubHook: (() -> Void)?

    /// Preference key + current version for the one-time historical past-day journal scrub (WI-1).
    /// Bump `pastDayJournalScrubVersion` to force the full-repository scan to re-run on next activation.
    static let pastDayJournalScrubFlagKey = "pastDayJournalScrubVersion"
    static let pastDayJournalScrubVersion = 1
    /// Counts launches on which the scrub ran but at least one day's seal failed (WI1-1). The run-once
    /// version flag is only advanced on a clean (zero-failure) pass, so a *transiently* failed day is
    /// retried on a later launch; this counter caps that retry loop at `pastDayJournalScrubMaxAttempts`
    /// so a *permanently* failing entry (e.g. malformed content) can't make the bulk scan run on every
    /// launch forever. Cleared whenever the scrub reaches a terminal state (clean pass or give-up).
    static let pastDayJournalScrubAttemptsKey = "pastDayJournalScrubAttempts"
    static let pastDayJournalScrubMaxAttempts = 3
    /// Backing store for the run-once scrub flag. Injectable so tests can isolate the gate from the
    /// shared `.standard` suite (the scrub fires from journal activation, which many tests trigger).
    @ObservationIgnored var pastDayJournalScrubDefaults: UserDefaults = .standard
    /// In-memory, per-app-session guard so the scrub's retry budget counts LAUNCHES, not lock/unlock
    /// activations: `scrubLeakedPastDayJournalsIfNeeded` runs on every activation, so without this a few
    /// lock/unlock cycles in one session would exhaust the budget and give up prematurely (WI1-1 #2). Only
    /// a fresh process launch resets it.
    @ObservationIgnored private var pastDayScrubBudgetConsumedThisSession = false

    /// Device-local sidecar for the sensitive-surface (period/intimacy) visibility RESOLUTION — the marker
    /// a mixed-version peer can never rewrite because it never rides the synced blob. A pre-gate build on a
    /// second device re-encodes the synced settings without the visibility keys; on re-decode the pin would
    /// re-fire (nil ⇒ visible-true) and intimacy would default back to visible, silently re-opening a
    /// deliberately hidden surface. This marker lets a device that has already resolved re-assert its own
    /// values fail-closed instead. See `reconcileSensitiveSurfaceVisibility`.
    ///
    /// Its identity is a UserDefaults SUITE, not a path — the axis `aiQuotaDefaults` is on. `.standard`
    /// means the real sidecar, which is what production always passes. It has to be injectable for the
    /// same reason the container roots do, only more so: every `init` WRITES the three keys through
    /// `reconcileSensitiveSurfaceVisibility`, and `resetAll` clears them (plus `ageAssurance.clear`) —
    /// and `resetAll` is far and away the commonest wipe in the suite. Left on `.standard`, one store's
    /// reset returns every concurrently-live store to "never resolved", so the next read re-derives from
    /// `sex` instead of re-asserting a hidden surface fail-closed.
    ///
    /// Since 2026-09-23 the suite also holds the first-workout Health-offer fact
    /// (`WorkoutHealthAccessOffer.resolvedKey`) — the same class of device-local consent record, isolated
    /// by the same seam, cleared by the same `resetAll`.
    @ObservationIgnored private let sensitiveVisibilityDefaults: UserDefaults

    /// The age determination behind the intimacy (16+) and mesh-chat (13+) gates. Deliberately shares
    /// `sensitiveVisibilityDefaults` rather than taking its own injection point: it is the same kind of
    /// device-local, never-synced sidecar for the same set of sensitive surfaces, and tests that isolate
    /// one want the other isolated with it. That sharing is why the suite is the whole seam — the age
    /// record is never synced, so a store handed someone else's cleared suite has no blob to recover
    /// its verdict from and simply fails closed.
    ///
    /// NOT `@ObservationIgnored` on the inside — `AgeAssuranceStore.record` is observable, so a view that
    /// reads a gate during `body` re-renders when the verdict changes.
    @ObservationIgnored let ageAssurance: AgeAssuranceStore

    /// UserDefaults keys for the device-local sensitive-visibility resolution sidecar (see
    /// `sensitiveVisibilityDefaults`).
    ///
    /// Kept together so the load/store/clear trio can't drift.
    private enum SensitiveVisibilityKeys {
        static let resolved = "sensitiveVisibilityResolved"
        static let period = "sensitiveVisibilityResolvedPeriodVisible"
        static let intimacy = "sensitiveVisibilityResolvedIntimacyVisible"
    }

    /// The synchronous designated initializer (tests, previews, and the pre-async load path):
    /// loads the snapshot and every per-row service on the calling thread, builds the diary,
    /// rewires its closures onto the facade, reconciles sensitive-surface visibility BEFORE any
    /// UI read, reconciles the coin/milestone ledgers, and subscribes to remote-change reloads.
    /// Every repository/service/defaults parameter is an injection seam; nil means production
    /// default. Prefer `FernletStore.load` at app launch — it does the slow work off the first
    /// frame.
    init(date: Date = .now, repository: FernletRepository? = nil, savedRecipeRepository: SavedRecipeRepository? = nil, customItemRepository: (any CustomItemRepositoring)? = nil, coinLedgerRepository: (any CoinLedgerRepositoring)? = nil, milestoneLedgerRepository: (any MilestoneLedgerRepositoring)? = nil, healthKitService: (any HealthKitServicing)? = nil, journalNarrativeRepository: (any JournalNarrativeStoring)? = nil, foodCatalog: FoodCatalog = .bundled(), sensitiveVisibilityDefaults: UserDefaults = .standard, aiAuditLogStore: AIAuditLogPersisting? = nil, appGroupDirectory: URL? = nil, messagesCatalogDirectory: URL? = nil, sharedRecipeImportQueueFileURL: URL? = nil, photoDocumentsDirectory: URL? = nil, proximitySupportDirectory: URL? = nil, heartDropKeychainService: String? = nil, aiQuotaDefaults: UserDefaults = .standard, foodSearchCorrectionDefaults: UserDefaults = .standard, deviceHealthResidueStore: (any DeviceHealthResidueStoring)? = nil, worldMapVault: WorldMapVault? = nil, worldPlaceLookup: (any WorldPlaceLooking)? = nil) {
        // Assigned FIRST: the own-photo corpora, the escrow coordinator and the launch key migration
        // all read it, and the migration kicks off at the end of this initializer.
        self.photoDocumentsDirectory = photoDocumentsDirectory ?? Self.defaultPhotoDocumentsDirectory
        // Nil = a fresh IN-MEMORY cache, not production (see the property): this initializer is the
        // tests' and previews' path; the launch path hands in the production file.
        self.deviceHealthResidueStore = deviceHealthResidueStore ?? InMemoryDeviceHealthResidueStore()
        self.worldMapVault = worldMapVault ?? WorldMapVault.ephemeral()
        self.worldPlaceLookup = worldPlaceLookup ?? FixedPlaceLookup(answer: nil)
        self.proximitySupportRoot = proximitySupportDirectory ?? FernletProximityStorage.productionDirectory
        self.heartDropKeychainService = heartDropKeychainService ?? HeartDropStorageScope.production.keychainService
        self.appGroupDirectory = appGroupDirectory
        self.messagesCatalogDirectory = messagesCatalogDirectory
        // A different app-group subdirectory from the one above, so it gets its own seam. Nil resolves
        // to the real `SharedRecipeImports/PendingRecipeURLs.json` — see `sharedRecipeImportQueue`.
        self.sharedRecipeImportQueue = SharedRecipeImportQueue(fileURL: sharedRecipeImportQueueFileURL)
        self.aiQuotaDefaults = aiQuotaDefaults
        self.foodSearchCorrectionDefaults = foodSearchCorrectionDefaults
        self.sensitiveVisibilityDefaults = sensitiveVisibilityDefaults
        self.ageAssurance = AgeAssuranceStore(defaults: sensitiveVisibilityDefaults)
        self.injectedAuditLogStore = aiAuditLogStore
        let initSignpostID = StartupTiming.begin("FernletStore.init")
        defer { StartupTiming.end("FernletStore.init", signpostID: initSignpostID) }

        let key = FernletDate.dayKey(for: date)
        assert(!key.isEmpty, "today key required")
        let activeRepository = StartupTiming.timed("CoreDataFernletRepository.init") {
            repository ?? CoreDataFernletRepository()
        }
        let snapshot = StartupTiming.timed("FernletRepository.loadSnapshot") {
            activeRepository.loadSnapshot(todayKey: key)
        }
        let services = Self.loadPerRowServicesSync(
            savedRecipeRepository: savedRecipeRepository,
            customItemRepository: customItemRepository,
            coinLedgerRepository: coinLedgerRepository,
            milestoneLedgerRepository: milestoneLedgerRepository
        )
        self.savedRecipeService = services.savedRecipe
        self.customItemService = services.customItem
        self.coinLedgerService = services.coinLedger
        self.milestoneLedgerService = services.milestoneLedger
        self.healthKitService = healthKitService
        self.connectionSessionLogs = snapshot.connectionSessionLogs
        self.proximityTrustVault = ProximityTrustVault(
            initialPeers: snapshot.trustedProximityPeers,
            initialAudit: snapshot.trainerAuditEvents
        )
        self.aiRetryQueueService = AIRetryQueueService(initial: snapshot.retryQueue)
        self.providedJournalNarrativeRepository = journalNarrativeRepository
        self.diary = DiaryStore(
            snapshot: snapshot,
            todayKey: key,
            repository: activeRepository,
            foodCatalog: foodCatalog,
            scheduleSnapshotSave: { },
            periodAdjustment: { _ in .none }
        )
        completeDiaryWiring()
        rebuildDerivedSignals()
        finishCommonWiring()
    }

    /// Builds and synchronously loads the four per-row services both initializers need (nil
    /// repository = the production default). Extracted so the two inits cannot drift.
    private static func loadPerRowServicesSync(
        savedRecipeRepository: SavedRecipeRepository?,
        customItemRepository: (any CustomItemRepositoring)?,
        coinLedgerRepository: (any CoinLedgerRepositoring)?,
        milestoneLedgerRepository: (any MilestoneLedgerRepositoring)?
    ) -> (savedRecipe: SavedRecipeService, customItem: CustomItemService,
          coinLedger: CoinLedgerService, milestoneLedger: MilestoneLedgerService) {
        let savedRecipeService = StartupTiming.timed("SavedRecipeService.init") {
            SavedRecipeService(repository: savedRecipeRepository ?? SavedRecipeRepository())
        }
        savedRecipeService.loadSync()
        let customItemService = StartupTiming.timed("CustomItemService.init") {
            CustomItemService(repository: customItemRepository ?? CustomItemRepository())
        }
        customItemService.loadSync()
        let coinLedgerService = StartupTiming.timed("CoinLedgerService.init") {
            CoinLedgerService(repository: coinLedgerRepository ?? CoinLedgerRepository())
        }
        coinLedgerService.loadSync()
        let milestoneLedgerService = StartupTiming.timed("MilestoneLedgerService.init") {
            MilestoneLedgerService(repository: milestoneLedgerRepository ?? MilestoneLedgerRepository())
        }
        milestoneLedgerService.loadSync()
        return (savedRecipeService, customItemService, coinLedgerService, milestoneLedgerService)
    }

    /// Post-construction wiring shared by BOTH initializers, part 1: hooks the freshly built diary
    /// onto the facade and reconciles the sensitive surfaces before any UI can read them.
    private func completeDiaryWiring() {
        // Wire the two diary closures to the facade now that `self` exists. (Set after the diary is
        // built so the closures can capture `self` weakly without an initialization-order cycle.)
        self.diary.rewireHooks(
            scheduleSnapshotSave: { [weak self] in self?.snapshotSaveCoordinator.schedule() },
            periodAdjustment: { [weak self] key in self?.periodAdjustment(for: key) ?? .none },
            stressModifier: { [weak self] key in self?.stressModifier(for: key) ?? 0 },
            sealedJournalIDs: { [weak self] in self?.journalSealingCoordinator.sealedJournalIDs ?? [] }
        )
        // This device's HealthKit readings, before anything reads a day: the snapshot's today came
        // from a row, which never carries them.
        self.diary.attachHealthKitResidueStore(deviceHealthResidueStore)
        // The micronutrient gaps a day is scored with, read from the derived signals on every call,
        // so a saved day's score carries the nudge Home's does.
        self.diary.attachScoringNutrientGaps { [weak self] key in self?.scoringNutrientGaps(for: key) ?? [] }
        // ...and Tier-2's inputs on the same device: the repository's post-save refresh reads the
        // window with that residue put back, never the stripped rows alone (tracker §2.6).
        attachTierTwoHealthKitResidue()
        // The AI day summaries a much older build left in the persisted score rows are cleared
        // (2026-12-12: the day review's line is plain text worked out when shown).
        self.diary.dropRetiredDaySummaries()
        // Mint the anonymous designer id now (not lazily from a view body) so the first Wardrobe/Studio
        // render is a pure read and never mutates @Observable state mid-update.
        // The 16+ intimacy gate (`intimacyAgeGateIsOpen`: Apple's answer and the person's own age). A
        // closure rather than a cached `Bool` so it re-reads the observable record and profile on every
        // call — that is what lets a view consulting `isIntimateLoggingAllowed` in its body re-render when
        // either changes. `?? false` keeps a deallocated facade fail-closed.
        self.diary.attachAdultVerification { [weak self] in self?.intimacyAgeGateIsOpen ?? false }
        self.diary.ensureLocalDesignerID()
        // Apply the one-time period-visibility migration + the mixed-version fail-closed guard against the
        // just-loaded settings, BEFORE any UI reads `isPeriodTrackingVisible` or a save can persist.
        reconcileSensitiveSurfaceVisibility()
        syncCustomExerciseCatalog()
        self.connectionInspector.attachStore(self)
        proximityTrustVault.onChange = { [weak self] in self?.snapshotSaveCoordinator.schedule() }
        aiRetryQueueService.onChange = { [weak self] in self?.snapshotSaveCoordinator.schedule() }
    }

    /// Post-construction wiring shared by BOTH initializers, part 2: the ledger reconcile, the
    /// remote-change subscription and the AI audit sink. Runs last in either init.
    private func finishCommonWiring() {
        // Credit any active day not yet in the coin ledger (in the sync init this reuses the warm
        // `loadDays()` cache from the derived-signals rebuild). Idempotent — never double-grants.
        reconcileCoinLedger()
        snapshotSaveCoordinator.subscribeRemote { [weak self] in
            await self?.reloadFromRepository()
        }
        configureAIAuditLog()
        // The household signs with the mesh's own live identity, through the adapter; it is asked only when a
        // household store exists here or one begins.
        householdIdentityFactory = { [weak self] in self?.meshFeatures.household.deviceIdentity() }
        // The household screens' actions, made once (`FernletStore+HouseholdActions.swift`).
        wireHouseholdActions()
        // Fix 1.10: hand the catalog this device's remembered corrections. Cheap (one small defaults
        // read) and done here rather than lazily, so the first typeahead keystroke of the session
        // already answers with the user's own choices.
        publishFoodSearchCorrectionAliases()
    }

    /// The async-load twin of the designated initializer: takes the snapshot and the
    /// already-loaded services from `FernletStore.load` and only does the cheap wiring here, so
    /// launch never repeats the store reads on the main thread. Keep the wiring in lockstep with
    /// the synchronous initializer.
    private init(
        snapshot: FernletSnapshot,
        todayKey: String,
        repository: FernletRepository,
        savedRecipeService: SavedRecipeService,
        customItemService: CustomItemService,
        coinLedgerService: CoinLedgerService,
        milestoneLedgerService: MilestoneLedgerService,
        healthKitService: (any HealthKitServicing)? = nil,
        foodCatalog: FoodCatalog = .bundled(),
        deviceHealthResidueStore: any DeviceHealthResidueStoring
    ) {
        // Launch path: always the real container roots and the real keychain service (only tests
        // redirect them).
        self.photoDocumentsDirectory = Self.defaultPhotoDocumentsDirectory
        // `FernletStore.load` passes the production file unless a test hands one in.
        self.deviceHealthResidueStore = deviceHealthResidueStore
        self.worldMapVault = WorldMapVault.production()
        self.worldPlaceLookup = ApplePlaceLookup()
        self.proximitySupportRoot = FernletProximityStorage.productionDirectory
        self.heartDropKeychainService = HeartDropStorageScope.production.keychainService
        // nil / `.standard` = the REAL app-group container and the real defaults. Never a unique
        // value here: the widget extension is a separate process with no seam, so an app that
        // resolved elsewhere would strand every widget tap in a file nothing drains — and the
        // sensitive-visibility sidecar is the launch's own memory of a hidden surface, so a fresh
        // suite per launch would read "never resolved" and forget that choice every single time.
        // The share extension is the same separate-process argument as the widget: it hand-copies its
        // own path resolution, so an app anywhere else strands every shared-in recipe.
        self.appGroupDirectory = nil
        // Same real app-group path as the designated initializer, for the same widget/share-extension
        // separate-process reason as `appGroupDirectory` above: nil resolves to the real catalog location.
        self.messagesCatalogDirectory = nil
        self.sharedRecipeImportQueue = SharedRecipeImportQueue()
        self.aiQuotaDefaults = .standard
        // `.standard` on the launch path for the same reason as the sidecars above: this is the
        // device's own memory of the searches its owner corrected, and a fresh suite per launch would
        // forget every one of them.
        self.foodSearchCorrectionDefaults = .standard
        self.sensitiveVisibilityDefaults = .standard
        self.ageAssurance = AgeAssuranceStore(defaults: .standard)
        // No test-injected audit sink on the launch path; `aiAuditLogStore` falls back to the real
        // file-backed store lazily.
        self.injectedAuditLogStore = nil
        self.savedRecipeService = savedRecipeService
        self.customItemService = customItemService
        self.coinLedgerService = coinLedgerService
        self.milestoneLedgerService = milestoneLedgerService
        self.healthKitService = healthKitService
        self.connectionSessionLogs = snapshot.connectionSessionLogs
        self.proximityTrustVault = ProximityTrustVault(
            initialPeers: snapshot.trustedProximityPeers,
            initialAudit: snapshot.trainerAuditEvents
        )
        self.aiRetryQueueService = AIRetryQueueService(initial: snapshot.retryQueue)
        self.providedJournalNarrativeRepository = nil
        self.diary = DiaryStore(
            snapshot: snapshot,
            todayKey: todayKey,
            repository: repository,
            foodCatalog: foodCatalog,
            scheduleSnapshotSave: { },
            periodAdjustment: { _ in .none }
        )
        completeDiaryWiring()
        finishCommonWiring()
    }

    /// Wires the device-local AI audit-log sink into `AIAuditLog.shared` and adopts whatever survived
    /// the last relaunch. Runs before any AI call could record, so the in-memory session set adopts the
    /// persisted history rather than racing it. Device-local only — never synced/snapshot/exported.
    private func configureAIAuditLog() {
        let auditSink = aiAuditLogStore
        Task { await AIAuditLog.shared.configure(sink: auditSink) }
    }


    /// Today's 0–1 wellness score, recomputed on every read from the live day record, goal
    /// weights, derived nutrient gaps, and the (pre-gated) period/stress adjustments.
    ///
    /// Built by the diary's one input builder (`DiaryStore.scoringInputs(for:journals:)`), the same
    /// one a saved day's score uses, so Home and Journal read the same inputs (owner's pick
    /// 2026-12-01). The background recompute behind the widget reads `companionState`, which reads
    /// this, so it uses the builder too.
    var score: Double {
        // The seam, not `day.journals`: in a duress decoy the score reads the decoy's own mood.
        diary.scoreBreakdown(for: day, journals: todayJournals).overall
    }

    /// The nutrient gaps the micronutrient nudge reads when `dayKey` is scored, one entry per
    /// nutrient: the diary's scoring hook (`DiaryStore.attachScoringNutrientGaps`).
    ///
    /// For today this is every gap the derived signals hold, as Home's score always read them. A
    /// past day reads them only while the signals' window still reaches back to it (the window
    /// starts at `windowStart`, at most `FernletLimits.signalWindowDays` logged days back), so a day
    /// minted or rescored soon after it closed carries the nudge Home showed, and a day edited long
    /// afterwards is not nudged by what was eaten weeks later.
    func scoringNutrientGaps(for dayKey: String) -> [NutrientGap] {
        Self.scoringNutrientGaps(from: derivedSignals, dayKey: dayKey)
    }

    /// ``scoringNutrientGaps(for:)`` over a given set of signals. Pure, for the tests.
    ///
    /// - Parameters:
    ///   - signals: The derived signals.
    ///   - dayKey: The day being scored.
    static func scoringNutrientGaps(from signals: [DerivedSignalRecord], dayKey: String) -> [NutrientGap] {
        let inWindow = signals.filter { $0.windowStart <= dayKey }
        return FernletScoring.dedupedNutrientGaps(from: inWindow.flatMap(\.nutrientGaps))
    }

    /// The companion's mood band derived from `score` (sickness overrides), driving every
    /// companion render and the widget snapshot.
    var companionState: CompanionState {
        FernletScoring.state(for: score, isSick: isSick(on: todayKey))
    }

    var macroTotals: MacroTotals { diary.macroTotals }

    var micronutrientTotals: Micronutrients { diary.micronutrientTotals }

    var nutritionTargets: NutritionTargets { diary.nutritionTargets }

    var tierTwoMemories: [TierTwoMemoryRecord] { diary.tierTwoMemories }

    var personalCareTasks: [PersonalCareTask] { diary.personalCareTasks }

    func personalCareProgress(for targetDay: FernletDay? = nil) -> (completed: Int, total: Int) {
        diary.personalCareProgress(for: targetDay)
    }

    func isPersonalCareTaskCompleted(_ task: PersonalCareTask, in targetDay: FernletDay? = nil) -> Bool {
        diary.isPersonalCareTaskCompleted(task, in: targetDay)
    }

    func recordDayScore(for dateKey: String) {
        diary.recordDayScore(for: dateKey)
    }

    /// Deletes the AI day summaries an older build kept on this device, at every launch until the
    /// folder is gone. A failure is audited where it happens and tried again next launch.
    func removeRetiredDaySummaryFile() {
        guard let file = retiredDaySummaryFile, !file.remove() else { return }
        FernletAuditLog.log("daySummaries.retired.removeFailed")
    }

    func storeCompanionThought(_ text: String) {
        diary.storeCompanionThought(text)
    }

    var storageLocation: String { diary.storageLocation }

    var pendingRetryCount: Int {
        // Food-page badge: meal retries only. Non-meal records the Food "Retry oldest" button can't
        // process must not inflate this count.
        aiRetryQueueService.mealPendingCount
    }

    var isIntimateLoggingAllowed: Bool { diary.isIntimateLoggingAllowed }

    /// Whether cycle surfaces are visible: on for everyone, whatever `sex` says, until the person turns
    /// Period tracking off in Settings (owner, 2026-12-18; it followed `sex` before, and stayed hidden
    /// while that was not set). Separate from intimacy tracking, and distinct from its
    /// `isIntimateLoggingAllowed`-style age gating: there is no age floor on cycle tracking, only a preference.
    ///
    /// This is a HARD gate — see `PeriodTrackerStore.isVisible`. Callers must not treat it as a
    /// display hint.
    ///
    /// A duress session (``duressSessionActive``) forces it shut regardless of the preference — the
    /// decoy's cycle half. Read-only and in-memory: the stored preference is untouched, so the
    /// surfaces come straight back when the real passcode clears the flag.
    var isPeriodTrackingVisible: Bool {
        guard !duressSessionActive else { return false }
        return settings.periodTrackingVisible ?? true
    }

    /// Whether intimate-activity surfaces are visible. Age is a separate, non-overridable floor —
    /// someone 16 or older who hides the feature and an under-16 user are both invisible, but for different
    /// reasons, and the UI must say the right one (see `AgeGateNotice`).
    ///
    /// A duress session forces it shut too, on the same terms as `isPeriodTrackingVisible`.
    var isIntimacyTrackingVisible: Bool {
        guard !duressSessionActive else { return false }
        return isIntimateLoggingAllowed && settings.intimacyTrackingVisible
    }

    /// The gate value for filtering navigation surfaces. Display-only — never persist a list filtered
    /// by this (see `FernletShortcut.visibleQuickLog`).
    var sensitiveSurfaceVisibility: SensitiveSurfaceVisibility {
        SensitiveSurfaceVisibility(
            intimacy: isIntimacyTrackingVisible,
            period: isPeriodTrackingVisible
        )
    }

    /// Flips the cycle-visibility gate and, when hiding, immediately drops every piece of cycle data
    /// already resident. Refusing future loads is not enough on its own: `PeriodTrackerStore.entries`
    /// can hold up to 240 days of decrypted narratives for the life of the process, and the day's
    /// health context would otherwise keep its last cycle value forever (see `scrubHiddenHealthContext`).
    /// Hiding never deletes — the sealed rows and HealthKit samples are untouched and come back if
    /// the user un-hides.
    ///
    /// In a duress decoy it moves only the decoy's own switch: the real setting syncs, and hiding it for
    /// real from inside a decoy would outlive the decoy.
    func setPeriodTrackingVisible(_ visible: Bool) {
        guard !duressSessionActive else { return decoySwitches.period = visible }
        diary.setPeriodTrackingVisible(visible)
        // Record the explicit choice device-locally so a later mixed-version key-drop re-asserts exactly
        // what the user last chose here (fail-closed) rather than re-running the pin-to-visible.
        recordSensitiveVisibilityResolution()
        if !visible {
            periodScrubHook?()
            diary.scrubHiddenHealthContext(periodVisible: false, intimacyVisible: isIntimacyTrackingVisible)
        } else {
            settlePeriodBackupAfterUnhide()
        }
    }

    /// The Private tab's in-flight settle request — `ContentView`'s 300 ms wait after the hub opens,
    /// before it asks the Sealed backup v2 engine for the hub session's pass (design 2026-09-30, §4.5)
    /// — held, not fire-and-forget, so "delete everything" and the tab closing can cancel it before it
    /// asks. Every backup pass itself runs on the engine's own held worker, which the wipe quiesces
    /// (``deleteAllData(includingHealthKitSamples:afterSilentWipe:)``).
    @ObservationIgnored var privateSectionBackupSettleTask: Task<Void, Never>?

    /// The Sealed backup work epoch (design 2026-09-30, §4.7): moved first thing in "Delete
    /// everything"'s first leg (`stopWritersForWipe`) and by the app-lock reset funnel. A v2 pass
    /// captures it at its start and stops at its next gate once it moved — before any decrypt, local
    /// write or upload — and records no bookkeeping. The task's cancellation cannot carry this: the
    /// Private tab closing must not stop a commit whose chunks are already sealed. Memory-only.
    @ObservationIgnored private(set) var sealedBackupWorkEpoch = 0

    /// Settles the sealed period backup when cycle tracking is un-hidden: asks the v2 engine for an
    /// ambient pass — restore while this install's restore is unresolved, then export behind its
    /// gates (design 2026-09-30, §4.5). Both halves need the Private tab's key, and an un-hide happens
    /// in Settings, so this usually finds the tab closed and does nothing; the next hub settle then
    /// runs it. The engine's worker is held and serial, and "delete everything" quiesces it, so a pass
    /// suspended in a CloudKit fetch when the wipe runs fails its gate on resuming and writes nothing.
    ///
    /// Gated on the pref so a backup the user has since turned off is never touched.
    private func settlePeriodBackupAfterUnhide() {
        guard sealedBackupPreferences.sealedBackupPeriodEnabled else { return }
        sealedBackupCoordinator.engine.request([.periodData], trigger: .unhide)
    }

    /// Flips the intimacy-visibility gate; in a duress decoy, only the decoy's own switch.
    func setIntimacyTrackingVisible(_ visible: Bool) {
        guard !duressSessionActive else { return decoySwitches.intimacy = visible }
        diary.setIntimacyTrackingVisible(visible)
        recordSensitiveVisibilityResolution()
        if !visible {
            diary.scrubHiddenHealthContext(periodVisible: isPeriodTrackingVisible, intimacyVisible: false)
        } else {
            settleIntimacyBackupAfterUnhide()
        }
    }

    /// Settles the sealed intimate-log backup when intimacy tracking is un-hidden — the intimacy
    /// counterpart of `settlePeriodBackupAfterUnhide()`: asks the v2 engine for an ambient pass, a
    /// MERGE restore while this install's restore is unresolved, then the export behind its gates
    /// (design 2026-09-30, §4.5, §8). Both halves need the Private tab's key, and an un-hide happens in
    /// Settings, so this usually finds the tab closed and does nothing; the next hub settle runs it.
    /// The engine's worker is held and serial — no second settle can interleave with this one (R2-F15)
    /// — and "delete everything" quiesces it, so a pass suspended in a CloudKit fetch when the wipe
    /// runs fails its gate on resuming and writes nothing.
    ///
    /// Gated on the in-memory pref so a backup the user has since turned off is never touched.
    private func settleIntimacyBackupAfterUnhide() {
        guard sealedBackupPreferences.sealedBackupIntimacyEnabled else { return }
        sealedBackupCoordinator.engine.request([.intimacyLogs], trigger: .unhide)
    }

    // MARK: - Sensitive-surface visibility resolution (device-local, never synced)

    /// Reads the device-local resolution marker from the sidecar. `resolved == false` means this device
    /// has never made a determination (a genuinely fresh device); the period value is a tri-state stored
    /// as an object so `nil` ("not chosen", which shows it) is distinct from an explicit `false`.
    private func loadSensitiveVisibilityResolution() -> SensitiveVisibilityResolution {
        let defaults = sensitiveVisibilityDefaults
        return SensitiveVisibilityResolution(
            resolved: defaults.bool(forKey: SensitiveVisibilityKeys.resolved),
            periodTrackingVisible: defaults.object(forKey: SensitiveVisibilityKeys.period) as? Bool,
            intimacyTrackingVisible: (defaults.object(forKey: SensitiveVisibilityKeys.intimacy) as? Bool) ?? true
        )
    }

    private func storeSensitiveVisibilityResolution(_ resolution: SensitiveVisibilityResolution) {
        let defaults = sensitiveVisibilityDefaults
        defaults.set(resolution.resolved, forKey: SensitiveVisibilityKeys.resolved)
        if let period = resolution.periodTrackingVisible {
            defaults.set(period, forKey: SensitiveVisibilityKeys.period)
        } else {
            defaults.removeObject(forKey: SensitiveVisibilityKeys.period)
        }
        defaults.set(resolution.intimacyTrackingVisible, forKey: SensitiveVisibilityKeys.intimacy)
    }

    /// Clears the device-local marker back to "unresolved" so a full reset returns to a genuinely fresh
    /// device with nothing chosen. Called from `resetAll` alongside the other device-local sidecars.
    private func clearSensitiveVisibilityResolution() {
        let defaults = sensitiveVisibilityDefaults
        defaults.removeObject(forKey: SensitiveVisibilityKeys.resolved)
        defaults.removeObject(forKey: SensitiveVisibilityKeys.period)
        defaults.removeObject(forKey: SensitiveVisibilityKeys.intimacy)
    }

    /// Snapshots the CURRENT explicit visibility values into the device-local marker after the user changes
    /// a toggle. Resolving is implied by the act of choosing.
    private func recordSensitiveVisibilityResolution() {
        storeSensitiveVisibilityResolution(SensitiveVisibilityResolution(
            resolved: true,
            periodTrackingVisible: settings.periodTrackingVisible,
            intimacyTrackingVisible: settings.intimacyTrackingVisible
        ))
    }

    /// Applies the one-time period-visibility migration + the mixed-version fail-closed guard against the
    /// just-loaded settings, using the device-local marker (see `FernletSettings.reconcilingSensitiveVisibility`).
    /// Runs at every settings load/apply. Persists a re-asserted/migrated flip so it survives and syncs from
    /// an up-to-date device; refreshes the device-local record only when a real determination exists — a
    /// blank-slate first load (the synthesized missing-record default) stays genuinely UNRESOLVED, so the
    /// real account blob arriving via sync still gets the migration pin instead of a pristine re-assert.
    private func reconcileSensitiveSurfaceVisibility() {
        let deviceLocal = loadSensitiveVisibilityResolution()
        let result = settings.reconcilingSensitiveVisibility(deviceLocal: deviceLocal)
        if result.settings.periodTrackingVisible != settings.periodTrackingVisible
            || result.settings.intimacyTrackingVisible != settings.intimacyTrackingVisible
            || result.settings.didMigratePeriodVisibility != settings.didMigratePeriodVisibility {
            settings = result.settings
        }
        if result.resolution != deviceLocal {
            storeSensitiveVisibilityResolution(result.resolution)
        }
        if result.settingsChanged {
            snapshotSaveCoordinator.schedule()
        }
    }

    /// Publishes `settings.customExercises` into `WorkoutExerciseCatalog`, the registry the planning
    /// engine, safety filter, rest guidance, and exercise picker all read.
    ///
    /// Called wherever settings become live — both inits and `apply(_:)` for a remote sync — because
    /// the registry is process-global while the settings blob is per-load. Missing the `apply(_:)`
    /// site would leave a device that synced a new exercise from another device unable to see it
    /// until relaunch; missing it after a wipe would leave a deleted exercise alive in the picker.
    /// Registration REPLACES rather than merges, so both directions hold.
    func syncCustomExerciseCatalog() {
        WorkoutExerciseCatalog.registerCustomExercises(settings.customExercises)
    }

    /// Drops any hidden dimension left resident in the day's health context. Called on load as well as
    /// on the toggle, so a day record written before the user hid the feature can't keep serving it.
    func scrubHiddenHealthContext() {
        diary.scrubHiddenHealthContext(
            periodVisible: isPeriodTrackingVisible,
            intimacyVisible: isIntimacyTrackingVisible
        )
    }

    func setSelectedGoal(_ goal: GoalType) {
        diary.setSelectedGoal(goal)
    }

    func setWeightManagementDeficitPercent(_ percent: Int) {
        diary.setWeightManagementDeficitPercent(percent)
    }

    func setHidePredictions(_ hidePredictions: Bool) {
        diary.setHidePredictions(hidePredictions)
    }

    func setHideFertileWindow(_ hideFertileWindow: Bool) {
        diary.setHideFertileWindow(hideFertileWindow)
    }

    func setPeriodAwareScoringEnabled(_ enabled: Bool) {
        diary.setPeriodAwareScoringEnabled(enabled)
    }

    func setStressAwarenessEnabled(_ enabled: Bool) {
        diary.setStressAwarenessEnabled(enabled)
        // Opting out scrubs the device-local sidecar (HealthKit-derived baselines) promptly
        // rather than waiting for the next debounced refresh.
        if !enabled {
            // R7: an unwired context (nil) or a failed sidecar delete both leave HealthKit-derived
            // baselines on disk after the user opted out — named, since the toggle itself has no
            // failure surface to show.
            if stressScoringContext?.scrubStressLocalState() != true {
                FernletAuditLog.log("stress.scrubFailed", context: ["site": "optOutToggle"])
            }
        }
    }

    func markPeriodContextPrimerSeen() {
        diary.markPeriodContextPrimerSeen()
    }

    /// Wires the read-only period→scoring bridge. Called once from `ContentView` after the period store
    /// exists. Held only as the abstract `PeriodScoringContextProviding` — the store never sees a raw
    /// cycle type.
    func attachPeriodScoringContext(_ context: any PeriodScoringContextProviding) {
        periodScoringContext = context
    }

    /// The pre-gated period adjustment for a day, or `.none` when period-aware scoring is opted out or no
    /// bridge is attached. This is the single gate point for the opt-in; the bridge applies the 3-cycle and
    /// confidence gates internally. Supplied to DiaryStore as the injected `periodAdjustment` closure so
    /// the pure scoring methods stay byte-identical without naming the (facade-only) bridge.
    func periodAdjustment(for dayKey: String) -> PeriodScoringAdjustment {
        guard settings.periodAwareScoringEnabled, let periodScoringContext else { return .none }
        return periodScoringContext.scoringAdjustment(forDayKey: dayKey)
    }

    /// Wires the stress ("body signals") context. Called once from `ContentView` after the
    /// `StressService` exists. Held only as the abstract protocol — the store never sees
    /// baselines or raw HealthKit series, just the current gentle assessment.
    func attachStressScoringContext(_ context: any StressScoringContextProviding) {
        stressScoringContext = context
    }

    /// The pre-gated stress scoring modifier for a day, or 0 when the opt-in is off or no
    /// stress context is attached. TODAY-ONLY by design: the assessment describes the current
    /// baseline deviation, so recomputed past days always get the identity 0 (a same-day
    /// stored `DailyHealthScore` may bake today's modifier in — accepted, mirroring the
    /// documented live-vs-stored nutrient-gap divergence). Supplied to DiaryStore as the
    /// injected `stressModifier` closure, twin of `periodAdjustment(for:)`.
    func stressModifier(for dayKey: String) -> Double {
        guard settings.stressAwarenessEnabled, dayKey == todayKey, let stressScoringContext else { return 0 }
        return StressEngine.scoringModifier(for: stressScoringContext.currentStressAssessment?.state)
    }

    /// Whether every scoring adjustment the person has turned ON has its bridge attached — and
    /// therefore whether ``score`` is the app's own number or a lower-fidelity stand-in for it.
    ///
    /// **Why anything asks.** ``periodAdjustment(for:)`` and ``stressModifier(for:)`` both return
    /// the IDENTITY when their bridge is nil, and both bridges are attached in exactly one place:
    /// `ContentView`'s store-ready wiring (`attachPeriodScoringContext` / `attachStressScoringContext`).
    /// A process woken COLD by `BGAppRefreshTask` runs no scene, so on such a wake both are nil and
    /// ``score`` is the app's number minus whatever those two would have moved it by. Publishing
    /// that to the widget is not a stale snapshot but a WRONG one — the widget would carry a
    /// companion the app itself disagrees with until the next foreground publish flipped it back.
    /// Decision D-10.4.6: the refresh handler never publishes a lower-fidelity score.
    ///
    /// **Why a refusal rather than a late attach.** Neither bridge can be built outside a scene.
    /// `PeriodContextBridge`'s source is a `PeriodTrackerStore` the view holds as `@State` and
    /// wires to the lock service it reads from `@Environment` — the sealed-period gate's live
    /// content key, which a background process has no unlocked hub to supply, so a bridge built
    /// without it would be a gate with nothing behind it. The stress context is a `StressService`
    /// the scene attaches together with a HealthKit fetch closure, and §17.2 forbids the refresh a
    /// HealthKit read outright. So the honest background answer is to publish nothing and leave the
    /// widget on its last good snapshot until a foreground run can do better.
    ///
    /// **Both off is not a gap**, and is the common case: both opt-ins are off by default, the
    /// adjustments are then the identity for the FOREGROUND too, and a bridgeless recompute IS the
    /// app's own number.
    ///
    /// It deliberately does not try to prove the narrower thing — that a HIDDEN period feature
    /// would have yielded the identity anyway through the bridge's own fail-closed visibility gate.
    /// That rule belongs to the bridge; a second copy of it here is a copy that drifts.
    var hasCompleteScoringContext: Bool {
        if settings.periodAwareScoringEnabled, periodScoringContext == nil { return false }
        if settings.stressAwarenessEnabled, stressScoringContext == nil { return false }
        return true
    }

    /// Non-sensitive per-day wellbeing component scores (sleep/mood/exercise/nutrition) fed into the period
    /// bridge so its trend engine can correlate them against cycle phase. Sourced from already-computed
    /// `dailyScores`; nothing sensitive flows out.
    ///
    /// Mood is the breakdown's unweighted `"mood"` reading, NOT the `"journal"` component: since
    /// 2026-09-23 every journal entry earns the same journal credit whatever its tag, so `"journal"`
    /// now says only WHETHER the day was written about. A row stored before that change has no
    /// `"mood"` key — and its `"journal"` value was the tag-weighted mood — so it falls back to it.
    ///
    /// Sleep is read the same way: the breakdown's unweighted `"legacySleep"` reading (the sleep
    /// formula every row was scored with before 2026-12-01), NOT the richer `"sleep"` part, so the
    /// trend engine never compares a phase on one scale with a phase on another. A row stored before
    /// the richer score has no `"legacySleep"` key, and its `"sleep"` value was that same reading.
    ///
    /// Exercise and nutrition follow the same rule since the richer food and exercise scores
    /// (formula 3): the unweighted `"legacyWorkout"` and `"legacyMeal"` readings, falling back to
    /// `"workout"` and `"meal"` on a row saved before them.
    var periodWellbeingByDay: [String: PeriodWellbeingSample] {
        var result: [String: PeriodWellbeingSample] = [:]
        for score in dailyScores {
            guard let components = score.componentScores else { continue }
            result[score.dateKey] = PeriodWellbeingSample(
                sleep: components[FernletScoring.legacySleepComponentKey] ?? components["sleep"],
                mood: components["mood"] ?? components["journal"],
                exercise: components[FernletScoring.legacyWorkoutComponentKey] ?? components["workout"],
                nutrition: components[FernletScoring.legacyMealComponentKey] ?? components["meal"]
            )
        }
        return result
    }

    func setConnectionInspectorMode(_ mode: ConnectionInspectorMode) {
        settings.connectionInspectorMode = mode
        if mode != .live {
            showConnectionInspector = false
        }
        snapshotSaveCoordinator.schedule()
    }

    func setCompanionAppearance(_ appearance: CompanionAppearance) {
        diary.setCompanionAppearance(appearance)
        householdLookChanged()
    }

    func setCompanionName(_ name: String) {
        diary.setCompanionName(name)
    }

    // MARK: - Custom items (Creation Studio / Wardrobe)
    // Items live in `customItemService` (own per-row store); the equip map + designer id live in settings.

    var customItems: [CustomizationItem] { customItemService.items }

    /// The items currently equipped, one per occupied slot, in slot order. Stale equip references
    /// (deleted item, slot mismatch) resolve to nothing.
    var equippedCustomItems: [CustomizationItem] {
        let map = settings.equippedItemIDsBySlot
        return ItemSlot.allCases.compactMap { slot in
            guard let id = map[slot.rawValue] else { return nil }
            return customItemService.items.first { $0.id == id && $0.slot == slot }
        }
    }

    func saveCustomItem(_ item: CustomizationItem) { customItemService.upsert(item) }

    func deleteCustomItem(id: UUID) {
        customItemService.delete(id: id)
        diary.clearEquipReferences(forItemID: id)
    }

    func equipCustomItem(id: UUID, slot: ItemSlot) { diary.equipCustomItem(id: id, slot: slot) }
    func unequipCustomSlot(_ slot: ItemSlot) { diary.unequipSlot(slot) }
    /// Records that a starter piece was put on, for the Wardrobe's "Worn lately" sort; a decoy session records
    /// nothing. Items are stamped by ``equipCustomItem(id:slot:)``.
    func recordClosetWorn(key: String) {
        guard !duressSessionActive else { return }
        diary.recordWorn(key: key)
    }
    func setCustomItemShareable(id: UUID, _ shareable: Bool) { customItemService.setShareable(id: id, shareable) }
    func setCustomItemPrice(id: UUID, _ price: Int) { customItemService.setPrice(id: id, price) }

    /// This device's anonymous designer id, stamped onto items the user designs.
    var localDesignerID: UUID { diary.localDesignerID }

    /// Whether `item` was designed on this device.
    func isSelfDesigned(_ item: CustomizationItem) -> Bool { settings.ownedDesignerIDs.contains(item.designer.id) }

    /// Resolves an item's provenance to a display name: "You" for own designs, the locally-learned name
    /// for a known friend-designer, or a generic fallback for a designer this device hasn't met yet.
    func designerDisplayName(for item: CustomizationItem) -> String {
        if isSelfDesigned(item) { return "You" }
        return settings.knownDesignerNames[item.designer.id.uuidString] ?? "a friend"
    }

    // MARK: - Coins (custom-clothing economy)
    // The ledger lives in `coinLedgerService` (its own per-row, union-merged store). Earning is
    // reconciled from the active-day history; spending appends a row. See `CoinEconomy`.

    /// Total coins ever earned (one credit per active day). Monotonic — unaffected by day-history
    /// pruning or HealthKit being disabled, because earned days are recorded as ledger rows, not
    /// re-derived from the (shrinkable) day history.
    var earnedCoins: Int { coinLedgerService.earnedCoins }

    /// Spendable coin balance (earned − spent, floored at zero).
    var coinBalance: Int { coinLedgerService.balance }

    /// Spends `amount` coins if affordable, appending a ledger row keyed by `ref` (idempotent per ref so
    /// a retried buy can't debit twice). Returns `false` when too few coins or the ref was already spent.
    /// Increment 3 calls this on a buy with the purchased item's id as `ref`.
    ///
    /// `ref` is REQUIRED (no default): the idempotency guarantee is entirely on the caller-supplied ref, so
    /// a fresh-UUID default would silently make every call non-idempotent and let a retried buy debit twice.
    ///
    /// R7: the returned refusal is not discardable — a caller that grants goods must know whether the
    /// ledger actually debited (or had provably debited before).
    func spendCoins(_ amount: Int, ref: String) -> Bool {
        coinLedgerService.spend(amount: amount, ref: ref)
    }

    /// Credits any active day not yet in the ledger. Idempotent; called at store launch and on app
    /// foreground so days logged on this or another device accrue exactly once.
    ///
    /// Also folds in the (equally idempotent) milestone reconcile over the same day history, so
    /// every existing trigger point — launch, foreground, remote sync, pre-buy — doubles as a
    /// milestone catch-up and awards feel immediate without new plumbing.
    func reconcileCoinLedger() {
        let days = loadDays()
        coinLedgerService.reconcile(activeDayKeys: Set(days.compactMap { $0.value.hasLoggedContent ? $0.key : nil }))
        reconcileMilestones(days: days)
    }

    // MARK: - Milestones (lifetime care counts — cumulative only, never streaks)
    // Counted events live in `milestoneLedgerService` (its own append-only per-row store, mirroring
    // the coin ledger; see `MilestoneEconomy`). Journal/meal/workout/water events are DERIVED from
    // the day history by `reconcileMilestones` (backfill + steady state — an event that predates
    // pruned/reset history is simply never counted: undercount accepted). Breathing + worry events
    // are not in the diary and arrive only through `recordMilestoneEvent` live hooks.

    /// Lifetime care counts per kind (distinct milestone-event rows — monotonic, union-merged).
    /// NOTE: `.worry` is intentionally NOT sourced here — worry counts are device-local (see
    /// `lifetimeWorriesLetGo`) to honor the Worry Box's "never sync" promise.
    var milestoneCounts: [MilestoneEventKind: Int] { milestoneLedgerService.lifetimeCounts }

    /// Lifetime "worries let go", read from the device-local `WorryBoxService` (never synced).
    var lifetimeWorriesLetGo: Int { worriesLetGoProvider?() ?? 0 }

    /// Records one live milestone event that is NOT derivable from the day history (breathing
    /// session completed, worry released). `ref` is the counted thing's stable identity — the row
    /// id is deterministic from it, so a retried call can't double-count.
    func recordMilestoneEvent(_ kind: MilestoneEventKind, ref: String) {
        milestoneLedgerService.record([
            .event(kind: kind, ref: ref, dayKey: todayKey, at: Date())
        ])
        awardMilestoneCoins()
    }

    /// Mints any milestone-event rows the surviving day history implies but the ledger lacks, then
    /// awards any newly crossed milestone thresholds. Idempotent — deterministic row ids make
    /// re-running with overlapping inputs a no-op.
    func reconcileMilestones(days: [String: FernletDay]? = nil) {
        let allDays = days ?? loadDays()
        let derived = MilestoneEconomy.derivedEvents(
            from: allDays,
            hydrationTarget: settings.hydrationTarget,
            // The ledger's current rows, for the reset boundary inside: days BEFORE a wipe are never
            // re-derived. Day records keep no tombstones (the delete dialog discloses that another
            // device may re-add its most recent days), and a re-derived row carries a fresh
            // reconcile-time `createdAt` — post-boundary by construction — so without this the wiped
            // dated trail would come back through the day history. Not defaulted at the callee, so
            // this can't be forgotten.
            ledgerEntries: milestoneLedgerService.entries,
            // Meals still pending AI resolution are placeholders that will be replaced by a
            // fresh-UUID resolved meal — exclude them so one logged meal isn't counted twice.
            // Scope to meal records: a non-meal retry's sourceId is not a meal id and must not be
            // treated as an excluded meal.
            excludingMealIDs: Set(
                aiRetryQueueService.retryQueue
                    .filter { $0.payloadType == AIRetryQueueService.mealPayloadType }
                    .map(\.sourceId)
            ),
            at: Date()
        )
        milestoneLedgerService.record(derived)
        awardMilestoneCoins()
    }

    /// Appends the coin awards for any milestone threshold reached but not yet awarded.
    /// Exactly-once across devices (deterministic ids `milestone:<kind>:<threshold>`), and never
    /// resurrects awards a full reset voided (`MilestoneEconomy.missingAwards` applies the coin
    /// ledger's reset boundary).
    private func awardMilestoneCoins() {
        let awards = MilestoneEconomy.missingAwards(
            events: milestoneLedgerService.entries,
            coinEntries: coinLedgerService.entries,
            at: Date()
        )
        guard !awards.isEmpty else { return }
        coinLedgerService.grantEarns(awards)
    }

    // MARK: - Clothing shop (in-person friend shop)
    // The catalog exchange rides the friend mesh (`meshFeatures.clothingShop`, Phase 3a):
    // catalogs are sent pairwise-sealed to committed peers during the session, and the shop opens as a
    // 1-hour post-session window on the Friends tab. Buying is local: spend coins + copy the
    // already-received item into the closet, preserving its provenance.

    /// This device's broadcast shop catalog, built from the user's own shareable designs (capped,
    /// deterministically ordered). Supplied to the mesh's `clothingShop` provider (nil when the sharing
    /// opt-out is off) and sent to each committed peer that advertises the `shop` capability.
    func buildShopCatalog() -> ClothingCatalogPayload {
        // A banned store broadcasts nothing, even if local items are still flagged shareable.
        let shareable = moderationBanStore.isSelfBanned ? [] : customItems
        return ClothingShareCodec.catalog(
            forShareable: shareable,
            designerID: localDesignerID,
            displayName: shopDisplayName,
            // Filter by the whole owned designer-id set (matches `isSelfDesigned` / the listing predicate),
            // so an item designed under a superseded-but-owned id — one that shows "In your shop" and
            // consumes the cap — is actually broadcast rather than silently excluded from every peer.
            ownedDesignerIDs: settings.ownedDesignerIDs
        )
    }

    /// The seller name a buyer learns in person — the proximity display name, falling back to the
    /// companion name (may be empty, in which case the buyer just sees "a friend").
    private var shopDisplayName: String {
        let proximity = settings.proximityDisplayName.trimmingCharacters(in: .whitespaces)
        if !proximity.isEmpty { return proximity }
        return settings.companionName.trimmingCharacters(in: .whitespaces)
    }

    /// Records a designer id → display name learned by meeting a friend in person, so bought items resolve
    /// "designed by <friend>".
    func learnDesignerName(id: UUID, name: String) {
        diary.setKnownDesignerName(id: id, name: name)
    }

    /// The outcome of ``buyClothingItem(_:fromDesignerID:sellerName:sellerFingerprint:)``, which
    /// `FriendShopView` maps to user-facing messaging.
    ///
    /// `.bought` covers both a fresh purchase and the free re-grant of an already-paid item
    /// ("buy once, own forever, never charged twice"); the distinct refusals let the shop grid
    /// explain exactly why a buy didn't land.
    enum ClothingPurchaseResult: Equatable {
        case bought
        case alreadyOwned
        case insufficientCoins
        /// The item was reported/hidden or the seller is peer-banned — refused at the store boundary even
        /// if the tap raced a mid-session report/ban that hadn't re-rendered the grid yet.
        case unavailable
    }

    /// Buy an item from a friend's shop. Reloads the per-row stores first so another device's spends and
    /// purchases are seen before guarding, sanitizes the (untrusted, peer-sent) item, debits coins
    /// idempotently keyed by the item id, and lands the item in the closet with the SELLER's designer id
    /// preserved (provenance — it shows "designed by <friend>", never "You"). The bought copy is unlisted
    /// and not auto-equipped.
    func buyClothingItem(_ rawItem: CustomizationItem, fromDesignerID designerID: UUID, sellerName: String,
                         sellerFingerprint: String? = nil) -> ClothingPurchaseResult {
        // See another device's spends / synced-in purchases before guarding (multi-device reconciliation).
        coinLedgerService.reloadFromStore()
        customItemService.reloadFromStore()
        reconcileCoinLedger()

        let item = ClothingShopLimits.sanitizedForShop(rawItem)

        // Moderation gate at the STORE boundary, not just the shop's render-time filter: a verified report
        // or peer-ban can arrive over the mesh mid-session, and an in-flight buy tap can fire against a row
        // the grid hasn't dropped yet. Any future buy surface is covered here too.
        if isProximitySellerBanned(fingerprint: sellerFingerprint)
            || isClothingItemHidden(item, sellerFingerprint: sellerFingerprint) {
            return .unavailable
        }

        learnDesignerName(id: designerID, name: sellerName)

        if customItems.contains(where: { $0.id == item.id }) {
            return .alreadyOwned                                  // still in the closet — nothing to add
        }
        let price = item.price

        // Was this item ALREADY PAID on a prior buy? The spend is idempotent per ref (`spend:<item id>`),
        // so a user who paid once, deleted the item, and re-buys must get it back for FREE — even if their
        // current balance is now below the price ("buy once, own forever, never charged twice"). The
        // balance guard must therefore run only for a genuinely NEW purchase; applying it before the
        // idempotency check would permanently lock a paid-for item behind a balance the user already spent.
        let alreadyPaid = coinLedgerService.entries.contains {
            $0.id == CoinLedgerEntry.spendID(ref: item.id.uuidString)
        }
        if !alreadyPaid {
            guard coinBalance >= price else { return .insufficientCoins }
        }

        // Idempotent spend keyed by the item id: a retried/duplicate buy can't debit twice. When already
        // paid, `spendCoins` is a no-op (returns false) and we re-grant for free. Either way the item lands
        // in the closet, so the outcome is `.bought` — `.alreadyOwned` is reserved for the early return
        // above (item still present), never for a fresh re-grant.
        //
        // R7: the debit result is a decision, not a formality. The item is granted only when the ledger
        // actually debited OR the ref was provably paid before; any other refusal (a balance that moved
        // under the reload above) declines the purchase rather than handing out a free item.
        let debited = spendCoins(price, ref: item.id.uuidString)
        guard debited || alreadyPaid else { return .insufficientCoins }
        var bought = item
        bought.isShareable = false
        // Provenance is the SELLER's declared designer id — NOT the raw per-item `designer` field, which a
        // hostile peer could set to one of the buyer's own ids to forge "self-designed" and re-list someone
        // else's work. If the declared id collides with ANY of this user's designer ids, treat it as unknown
        // provenance so a bought copy can never masquerade as self-made or be re-listed for sale.
        bought.designer = ItemDesigner(id: settings.ownedDesignerIDs.contains(designerID) ? UUID() : designerID)
        // A copy keeps the seller's item id, so a re-buy of an item this person deleted must lift that
        // deletion (G9-1 soft delete), or the store would skip the write and the item would vanish on the
        // next reload. A first purchase has no deletion to lift.
        if alreadyPaid, !customItemService.regrant(bought) {
            FernletAuditLog.log("shop.regrant.restoreFailed")
        } else if !alreadyPaid {
            saveCustomItem(bought)
        }
        return .bought
    }

    // MARK: - Shop listing management (Wardrobe)

    /// The outcome of ``listCustomItemForSale(id:price:)``, consumed by `WardrobeView` and the
    /// Creation Studio's listing confirmation to pick the right alert.
    ///
    /// The refusal cases are deliberately distinct so the UI never shows a misleading reason —
    /// a flagged name, a full shop, an unlistable item, and a banned store each get their own copy.
    enum ShopListingResult: Equatable {
        case listed
        case nameFlagged
        case capReached
        /// The item isn't listable — not found, or not one of your own designs. Distinct from `capReached`
        /// so the UI never shows a misleading "shop is full" message for the wrong reason.
        case notAllowed
        /// This device's store is banned (repeatedly-reported content) — nothing can be listed.
        /// Carries the ban's remaining time, read in the SAME keychain pass that refused the listing,
        /// so the alert can say honestly when the shop reopens instead of "after a while".
        case storeBanned(remainingSeconds: Double)
    }

    /// The user's own designs currently listed for sale.
    var listedShopItems: [CustomizationItem] {
        customItems.filter { $0.isShareable && isSelfDesigned($0) }
    }

    /// Whether another item can be listed (under the cap of `ClothingShopLimits.maxListedItems`).
    var canListMoreShopItems: Bool { listedShopItems.count < ClothingShopLimits.maxListedItems }

    /// Whether the shop's listed set was already changed today (drives the gentle once-per-day note).
    var shopUpdatedToday: Bool { settings.shopLastPublishedDayKey == todayKey }

    /// List one of the user's OWN items for sale at `price`. Enforces the cap (a flagged name keeps the
    /// item unlisted with a notice; an over-cap attempt is refused). Records today for the gentle throttle.
    func listCustomItemForSale(id: UUID, price: Int) -> ShopListingResult {
        let banRemaining = moderationBanStore.selfBanRemainingSeconds()
        if banRemaining > 0 { return .storeBanned(remainingSeconds: banRemaining) }
        guard let item = customItems.first(where: { $0.id == id }), isSelfDesigned(item) else { return .notAllowed }
        if !item.isShareable && !canListMoreShopItems { return .capReached }
        let name = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ItemNameModeration.isAllowedForListing(name) else { return .nameFlagged }
        customItemService.setPrice(id: id, ClothingShopLimits.clampedPrice(price))
        customItemService.setShareable(id: id, true)
        diary.setShopLastPublishedDay(todayKey)
        return .listed
    }

    /// Remove an item from the shop. Always allowed — taking something down is never throttled.
    func unlistCustomItem(id: UUID) {
        customItemService.setShareable(id: id, false)
    }

    func setProximityDisplayName(_ name: String) {
        diary.setProximityDisplayName(name)
    }

    func setShowProximityDebugTools(_ value: Bool) {
        diary.setShowProximityDebugTools(value)
    }

    /// Settings › Nearby friends' "Show my name to everyone" switch (SEC-L29, owner 2026-11-13, option c):
    /// writes the synced setting, re-derives what the recipe radio advertises at once, and schedules the
    /// save. Off (the default), only kept friends see the name, through rotating friend tags.
    func setAdvertiseNameToEveryoneNearby(_ value: Bool) {
        settings.advertiseNameToEveryoneNearby = value
        refreshShareNameDisclosure()
        snapshotSaveCoordinator.schedule()
    }

    /// What the recipe radio's name disclosure reads (SEC-L29): the switch, the trust vault and the
    /// app identity.
    ///
    /// The identity is the presence radio's, which `PresenceManager` provisions when it is built and
    /// Delete everything wipes. Until 2026-11-19 this was a fourth `makeProximityIdentity()` instance
    /// that nothing provisioned, so every friend tag threw `notProvisioned` and kept friends were never
    /// named in the recipe picker (release review since build 460).
    func recipeNameDisclosureInputs() -> ProximityRecipeShareManager.NameDisclosureInputs {
        ProximityRecipeShareManager.NameDisclosureInputs(
            toEveryone: settings.advertiseNameToEveryoneNearby,
            friends: trustedProximityPeers,
            identity: presenceManager.tagDerivationIdentity
        )
    }

    func setAllowNearbyRecipeShares(_ value: Bool) {
        settings.allowNearbyRecipeShares = value
        // P7 item 3: the opt-in is a run-policy INPUT. Re-running the policy here is what stops the
        // listener on OFF (immediately, as before) and starts it on ON; the view's observer of the
        // value covers the synced-snapshot path, which never runs this setter.
        reapplyProximityRunPolicy()
        snapshotSaveCoordinator.schedule()
    }

    /// Privacy & data's "Connect by tapping phones" switch (World Friends spec §1.6): writes the synced
    /// setting and schedules its save. The one setter for it, so the radio that listens for a tap on Home
    /// has one place to follow the switch from.
    func setAllowConnectByTapping(_ value: Bool) {
        settings.allowConnectByTapping = value
        snapshotSaveCoordinator.schedule()
        // Off stops the tap rendezvous at once, and on starts it if Home is in front (§1.6).
        _ = reapplyProximityRunPolicy()
    }

    /// Toggle the clothing-shop sharing opt-out. Payload-layer since Phase 3a (the shop rides the
    /// friend mesh — there is no clothing radio to stop): the providers wired in `meshFeatures`'
    /// initializer gate outbound catalogs, inbound catalogs, and the `shop` capability on this setting,
    /// and turning it OFF additionally drops every held peer catalog and closes any open shop window
    /// immediately — WITHOUT touching the friend-mesh radio (photos keep working).
    func setAllowNearbyClothingShares(_ value: Bool) {
        settings.allowNearbyClothingShares = value
        if !value {
            meshFeatures.clothingShop.clearAll()
        }
        snapshotSaveCoordinator.schedule()
    }

    /// Toggle in-person hearts (mesh redesign Phase 4b). Hearts now ride the presence radio, so
    /// this setter no longer stops a dedicated radio — it only flips the setting. Enforcement is
    /// at the payload layer: `PresenceManager` blocks an outbound heart and drops an inbound one
    /// when this is off (the presence radio itself keeps running under `allowNearbyPresence`).
    func setAllowNearbyHearts(_ value: Bool) {
        settings.allowNearbyHearts = value
        snapshotSaveCoordinator.schedule()
    }

    /// Toggle away-delivery for hearts (bitchat adoptions Increment 3). Enforcement lives inside
    /// `HeartDropService` (queue and fetch both consult the setting), so flipping this off stops
    /// future syncs immediately.
    ///
    /// Turning it OFF also PURGES the dead-drop: the sealed records this device already uploaded are
    /// deleted from the CloudKit public database and the outbox is cleared. Leaving them was the old
    /// behavior and it was wrong — public-database records have no TTL, and once consent is gone
    /// nothing in the app is allowed to name them again, so the copies would sit there forever with
    /// nobody able to remove them. Consequence the Settings copy has to state: queued hearts that
    /// never made it out are dropped, not resumed on re-enable.
    ///
    /// The purge is best-effort over the network, so a failure is not swallowed: the outbox keeps the
    /// record names, `heartsAwayPurgePending` re-derives from them, Settings says so, and the
    /// foreground listener retries via `retryHeartsAwayPurgeIfNeeded()`.
    func setHeartsAwayDelivery(_ value: Bool) {
        settings.heartsAwayDelivery = value
        if value {
            // Re-enabling supersedes any pending purge: whatever survived is back under consent and
            // the service's own cleanup deletes it at the outbox expiry. Nothing to clear here —
            // `heartsAwayPurgePending` reads the consent flag, so it is already false.
            heartDropService.syncNow()
        } else {
            _ = startHeartDropPurgeIfNeeded()
        }
        snapshotSaveCoordinator.schedule()
    }

    /// True when consent is off but this device still has sealed hearts on the public database that a
    /// failed purge could not delete. Surfaced in Settings and retried on the next foreground.
    ///
    /// DERIVED from the outbox, never stored — the outbox already IS the durable record of what we
    /// uploaded, and a second on-disk flag would only add another trace of a feature the user has
    /// just opted out of. The in-memory flag this replaces was wrong on two paths:
    /// - it died with the process, so a purge that failed offline and was followed by an app kill was
    ///   forgotten entirely: nothing retried it, and this device's records stayed on the public
    ///   database indefinitely while the user read "off" as "removed" — there is no server-side
    ///   expiry, and `HeartDropOutbox.entryLifetime` prunes only the LOCAL outbox, so losing the
    ///   outbox loses the only handle that could delete them;
    /// - `heartsAwayDelivery` lives in the SYNCED snapshot, so withdrawing consent on another device
    ///   arrives here as a state change and never runs the setter a flag would have been set in.
    /// Reading it re-derives on both, because both are visible in (consent flag, outbox).
    var heartsAwayPurgePending: Bool {
        // Short-circuits on consent so the derived read can never be true while the feature is on,
        // which is what makes it safe to drive the retry directly off this value.
        guard !settings.heartsAwayDelivery else { return false }
        return heartDropService.hasStrandedDeadDropRecords()
    }

    /// True while a purge is between its capture and its remote delete. The retry seam fires from a
    /// listener chain that re-enters on every scene/tab/lock event, and each `purgeDeadDrop()` bumps
    /// the service's purge generation — so an unguarded second call would supersede the first
    /// mid-flight and multiply the delete round trips instead of finishing the one already running.
    @ObservationIgnored private var isPurgingHeartDropRecords = false

    /// The in-flight dead-drop purge, held so a retry can AWAIT it rather than spin on
    /// `isPurgingHeartDropRecords`. R2: the wait's bound is then that task's completion (a CloudKit
    /// round trip with its own timeouts), visible at the `await` — a yield-spin had no bound at all.
    /// Cleared by the task itself before it completes.
    @ObservationIgnored private var heartDropPurgeTask: Task<Void, Never>?

    /// Set when a WIPE-time purge failed: this device knowingly left sealed hearts on the CloudKit
    /// public database and, after `wipeForDeleteAll()`, can no longer name them. See the delete-all
    /// call site for why it is process-local and one-way.
    @ObservationIgnored private var strandedDeadDropRecordsFromWipe = false

    /// Retry seam for the foreground listener chain (ContentView), driven entirely by the derived
    /// state above: it costs nothing when nothing is outstanding, it picks up a purge owed from a
    /// previous launch, and it picks up consent withdrawn on another device — none of which the
    /// old setter-only wiring could see.
    func retryHeartsAwayPurgeIfNeeded() {
        Task { [weak self] in
            guard let self else { return }
            // Coalesce, don't stack: the listener chain re-enters on every scene/tab/lock
            // event, and a purge already in flight covers this one — waiting here would turn a
            // burst of foreground events into a queue of sequential delete round trips over the
            // same records. If the purge is still owed afterwards, the next event retries.
            guard !self.isPurgingHeartDropRecords else { return }
            // R7: `false` means nothing was owed (the common, benign case) — the fire-and-forget
            // seam has nothing to do with either answer, and the purge itself already reports its
            // own failure, so the value is consumed here and deliberately not acted on.
            _ = await self.retryHeartsAwayPurgeNow()
        }
    }

    /// Awaitable form of the retry seam, mirroring `HeartDropService.syncOnce()` vs `syncNow()`:
    /// production fires and forgets, tests await a settled state. Spinning on the fire-and-forget
    /// version instead made the purge tests flaky under full-suite load, where every `@MainActor`
    /// suite competes for the actor the detached Task needs.
    ///
    /// An in-flight purge is WAITED OUT, not declined (same pattern as `syncOnce()`'s
    /// `while isSyncing`): the toggle-off purge task can still be unwinding its failure when the
    /// retry arrives — under load that window stretches, and declining there meant a retry the
    /// caller was owed silently never ran (it also made the purge tests flaky in exactly that
    /// window). The reentrancy guard's job is preventing CONCURRENT purges, not refusing
    /// successors.
    func retryHeartsAwayPurgeNow() async -> Bool {
        // Wait out an in-flight purge by awaiting ITS task (R2) instead of spinning on the flag:
        // the bound is that task's completion, and the wait now also covers the window between a
        // purge being scheduled and the flag being set — which the spin could slip through.
        await heartDropPurgeTask?.value
        guard heartsAwayPurgePending else { return false }
        await startHeartDropPurgeIfNeeded().value
        return true
    }

    /// Starts the dead-drop purge (or returns the one already running) as a held task, so callers can
    /// await its completion. The task clears the handle before it finishes.
    private func startHeartDropPurgeIfNeeded() -> Task<Void, Never> {
        if let existing = heartDropPurgeTask { return existing }
        let task = Task { [weak self] in
            await self?.purgeHeartDropRecords()
            self?.heartDropPurgeTask = nil
        }
        heartDropPurgeTask = task
        return task
    }

    private func purgeHeartDropRecords() async {
        guard !isPurgingHeartDropRecords else { return }
        isPurgingHeartDropRecords = true
        defer { isPurgingHeartDropRecords = false }
        // Re-checked here, not only at the call site: the setter's task and a foreground retry can
        // both be in flight, and the user may have turned the feature back ON in between — purging
        // then would delete hearts they now expect to be delivered.
        guard !settings.heartsAwayDelivery else { return }
        // The retry is state-driven: a failed purge leaves the entries (and their record names) in
        // the outbox, which is exactly what `heartsAwayPurgePending` reads, so the recovery is
        // already wired. R7: name the failure anyway — a purge that never succeeds leaves sealed
        // hearts on the public database, and that must not be silent.
        if await !heartDropService.purgeDeadDrop() {
            FernletAuditLog.log("heartdrop.purge.deferred", context: ["site": "purgeHeartDropRecords"])
        }
    }

    /// Toggle the nearby-friends presence layer (mirrors `setAllowNearbyRecipeShares`). Either way
    /// the run policy re-runs here (P7 item 3): OFF stops the presence radio immediately, as it
    /// always did, and ON starts it if the scene and tab allow — `ContentView` also observes
    /// the value, for the synced-snapshot path that never runs this setter.
    func setAllowNearbyPresence(_ value: Bool) {
        settings.allowNearbyPresence = value
        reapplyProximityRunPolicy()
        snapshotSaveCoordinator.schedule()
    }

    // MARK: - Mesh background continuation (network migration P8 item 7)

    /// Where the background-continuation claim stands, as the Friends card reads it.
    ///
    /// **Observed, and deliberately a plain `var`.** A refusal that does not repaint the Friends
    /// tab is a refusal nobody is told about, so this is neither derived nor
    /// `@ObservationIgnored` — unlike the poller and timeout task handles below it, which no view
    /// reads. Memory-only: no persisted key, no `snapshotSaveCoordinator.schedule()`, nothing for
    /// the wipe wall to dispose of, and a fresh launch starts at `.idle` because a claim on a task
    /// that no longer exists is a lie.
    ///
    /// **Item 6 sets it**, through ``setMeshContinuation(state:lastAudit:)``, from the thin object
    /// that registers the handler, submits the request and completes the task
    /// (``MeshContinuationTaskHost``); item 7 shipped this projection and
    /// ``MeshContinuationCardPresentation``, which reads it. The property stays a plain settable
    /// `var` rather than `private(set)` so item 7's DEBUG launch hook `FERNLET_MESH_CONTINUATION`
    /// can seed a card at launch without running the policy; the setter is the production writer,
    /// and it is the one that also feeds `ProximityRunPolicy`.
    var meshContinuationState: MeshContinuationState = .idle

    /// The frozen audit token that named the claim's last MOVE, or nil before any.
    ///
    /// The card cannot be read off the state alone: ``MeshContinuationState/completed`` is the
    /// terminal after ANY session end, whether or not a task ever ran, so the six-hour ceiling
    /// would otherwise erase a refusal the person was never shown. Item 6 records the token of
    /// every row that moved the claim and leaves ``MeshContinuationAudit/absorbed`` rows alone —
    /// which is what keeps a refusal readable across the foreground return that a spent claim
    /// absorbs. Observed and memory-only for the same reasons as the state above.
    var meshContinuationLastAudit: MeshContinuationAudit?

    /// The app's continued-processing task host (network migration P8 item 6): the claim, the
    /// registered identifier and the delivered task.
    ///
    /// Lazy, in ``meshNetworkManager``'s own idiom — nothing forces it before the first mesh edge —
    /// and `@ObservationIgnored` because no view reads it; what a view reads is the projection
    /// above, which this feeds. It holds the store and the manager WEAKLY, stores no `Task` handle
    /// and owns no timer (ML1/ML4), and speaks no radio verb: the only way it reaches a radio is
    /// ``setMeshContinuation(state:lastAudit:)``.
    @ObservationIgnored private(set) lazy var meshContinuationHost = MeshContinuationTaskHost(
        store: self, meshNetworkManager: meshNetworkManager
    )

    /// Feeds the background-continuation claim into the run policy (network migration P8 item 6).
    ///
    /// The two nearby opt-in setters' shape exactly — assign, then re-run the policy — minus their
    /// `snapshotSaveCoordinator.schedule()`: the claim is memory-only, has no persisted key, and a
    /// launch that restored one would be asserting a task that no longer exists.
    ///
    /// This is the ONLY production writer of the two projection properties, and the store's sixth
    /// own policy edge (`ProximityRunSeamsTests` counts them).
    ///
    /// - Parameters:
    ///   - state: Where ``MeshContinuationDriver``'s claim stands.
    ///   - lastAudit: The frozen token naming its last move, or nil.
    func setMeshContinuation(state: MeshContinuationState, lastAudit: MeshContinuationAudit?) {
        meshContinuationState = state
        meshContinuationLastAudit = lastAudit
        reapplyProximityRunPolicy()
    }

    // MARK: - Proximity run policy (network migration P7)

    /// The last verdict the run policy computed — its gate half pushed, its radio half executed
    /// through the seams (`ProximityRunSeams.swift`), and the value the next edge is diffed against
    /// (a radio verb runs only on a change). Memory-only, never persisted; nil until the first edge
    /// of the process.
    private(set) var proximityRunVerdict: ProximityRunPolicy.Verdict?

    /// What the Nearby check page reads back (`NearbyCheckRecorder.swift`): each run's inputs and the radios'
    /// counts, with no identifier in them. Memory-only, in every build.
    @ObservationIgnored let nearbyCheck = NearbyCheckRecorder()

    /// Whether `deleteAllData` is between its wipe brackets right now — the run policy's
    /// `deleteAllInProgress` fact (P7 item 2). Memory-only. Also the household's: its gate closes for good
    /// on the rising edge (`applyHouseholdGate()`).
    private(set) var deleteAllInProgress = false {
        didSet {
            if deleteAllInProgress { coachMeeting?.stop() }
            applyHouseholdGate()
        }
    }

    /// The fresh search's five-minute "found nobody" timeout — the tab's half of door 3 — armed and
    /// cancelled by the seams (`ProximityRunSeams.swift`); `ContentView.discoveryTimeoutTask` until
    /// P7 item 3. Replace-on-re-arm, `[weak self]`, cancelled at every stand-down; memory-only.
    @ObservationIgnored var discoveryTimeoutTask: Task<Void, Never>?

    /// The one session poller (P7 item 4): armed and stood down by `ProximitySessionPoller`'s sync
    /// with `meshNetworkManager.isSessionLive`, `[weak self]`, bounded by the ceiling in ticks, and
    /// self-stopping on a poll that reports the session gone. Memory-only.
    @ObservationIgnored var sessionPollTask: Task<Void, Never>?

    /// Whether the seams' executor last stood this session's search down with
    /// `holdCommittedLinks()` — the background row of a running continued task — and no fresh search
    /// or teardown has run since. Written only by `executeProximityRunActions(_:)`
    /// (`ProximityRunSeams.swift`), read only by the policy funnel, which feeds it as
    /// `ProximityRunPolicy.Input.searchOwedAfterBackgroundHold` so a foreground return re-opens the
    /// search on any tab. Memory-only: a relaunch holds no links, so there is nothing to remember.
    @ObservationIgnored var meshSearchHeldInBackground = false

    /// The nearby share sheets that need their lane's radio, by claim: open, or closed on a share that is
    /// still draining. Written only by ``nearbyShareSheetOpened(on:replacing:)`` and
    /// ``nearbyShareSheetClosed(_:on:keepingRadio:)``; the run policy reads its lanes.
    @ObservationIgnored var nearbyShareSheets: [UUID: ProximityShareLane] = [:]

    /// Whether the Friends search found nobody for five minutes and gave up, with no "Look again" and no
    /// tab change since (state map `discovery-radio#0`). Friends nearby reads it to say "Stopped
    /// looking" instead of "Looking for nearby friends…" over dark radios, and the policy reads it as
    /// ``ProximityRunPolicy/Input/nearbySearchGaveUp``. Raised by the funnel (`settleNearbySearchGaveUp`)
    /// from ProximityKit's own answer, `MeshNetworkManager.sessionSearchGaveUp` (public since 0.2.1:
    /// the tab's timeout and the manager's give-up clock both end the search through it), and from a
    /// wanted search that is down for another reason with no hangout held; cleared by
    /// ``lookForNearbyFriendsAgain()``, a fresh search and any other tab. Observed (the page repaints
    /// on it) and memory-only: nothing persisted.
    var nearbySearchGaveUp = false

    /// Whether the person has already answered ProximityKit's current give-up — "Look again", or
    /// leaving the Friends tab — so the package's flag, which stays up until the next search actually
    /// starts, is not read as a fresh give-up. Lowered whenever the package's flag is down.
    /// Memory-only.
    @ObservationIgnored private var nearbyGiveUpAnswered = false

    /// The three scene-side facts of the last edge, retained so the view's and the store's own edges
    /// can re-run the policy without a scene (P7 item 3).
    @ObservationIgnored private(set) var proximityEdgeFacts: ProximityEdgeFacts?

    /// The scene-side facts of one edge: what only `FernletApp` samples (the phase and the
    /// protected-data fact) and what the lock service says about duress at that instant. Fernlet's
    /// own app lock was a fourth until P9-3-A's fix (2026-09-22) retired it from the policy.
    struct ProximityEdgeFacts {

        /// The scene phase at the edge.
        let scenePhase: ScenePhase

        /// iOS data protection at the edge.
        let protectedDataAvailable: Bool

        /// A duress session is active at the edge.
        let duressSessionActive: Bool

        /// The facts assumed before the first scene edge of the process: the most restrictive scene
        /// (backgrounded, protected data unavailable), so a store-side or view-side edge that lands
        /// before `FernletApp`'s launch push pushes the fail-closed gate every manager already holds
        /// and asks every radio for `stop` or `hold` — never a start.
        static func beforeFirstEdge(duressSessionActive: Bool) -> ProximityEdgeFacts {
            ProximityEdgeFacts(
                scenePhase: .background, protectedDataAvailable: false,
                duressSessionActive: duressSessionActive
            )
        }
    }

    /// A SCENE edge (network migration P7 item 2): `FernletApp`'s six — the launch mount, the two
    /// scene legs, the two protected-data notifications and the duress observer. Retains the three
    /// facts for the other two entries and runs the policy.
    ///
    /// `duressSessionActive` is a PARAMETER rather than a read of ``duressSessionActive``
    /// deliberately: that mirror is written by `ContentView`'s observer and can lag an edge by a
    /// runloop turn, while the activation edge must carry the state `refreshStateFromKeychain()`
    /// just derived (P5 item 10's ordering). Fernlet's app lock was the second such fact until
    /// P9-3-A's fix (2026-09-22) retired it from the policy: it reaches no radio and no gate leg.
    ///
    /// - Parameters:
    ///   - scenePhase: The phase at this edge — the handler's `newPhase`, or the environment value.
    ///   - protectedDataAvailable: Whether iOS data protection permits protected reads now.
    ///   - duressSessionActive: `FernletLockService.isDuressSessionActive`, read at the edge.
    ///   - now: The instant the gate's re-entry pass is judged against.
    /// - Returns: The verdict, also kept in ``proximityRunVerdict``.
    @discardableResult
    func applyProximityRunPolicy(
        scenePhase: ScenePhase,
        protectedDataAvailable: Bool,
        duressSessionActive: Bool,
        now: Date = Date()
    ) -> ProximityRunPolicy.Verdict {
        let facts = ProximityEdgeFacts(
            scenePhase: scenePhase, protectedDataAvailable: protectedDataAvailable,
            duressSessionActive: duressSessionActive
        )
        proximityEdgeFacts = facts
        // P8 item 6: the scene's foreground fact, decided ONCE by
        // `FernletApp.routedGateForeground(for:)` and read here through the policy rather than a
        // second `ScenePhase` compare. A continued task is spent by the person coming back, and the
        // host is the only thing that knows one is in hand. It is fed AFTER the facts are retained
        // so its own `setMeshContinuation` re-run judges this edge, not the previous one; the run
        // below then diffs an identical verdict and touches no radio — the same deliberate doubling
        // `setAllowNearbyPresence` and `ContentView`'s observer of the same value already have.
        meshContinuationHost.appForegroundDidChange(ProximityRunPolicy.isForeground(scenePhase))
        // A decoy closes the household's gate before its radio stops.
        applyHouseholdGate()
        return runProximityPolicy(facts, now: now)
    }

    /// A VIEW edge (P7 item 3): `ContentView`'s tab change, lock-state change, the presence opt-in
    /// and the age record moving, and its launch wiring. The duress fact is read fresh at the edge;
    /// the scene facts are the ones the last scene edge retained — a tab or lock change happens with
    /// no scene transition in flight — or, before the first scene edge, the most restrictive scene.
    ///
    /// The lock-state edge survives P9-3-A's fix even though the app lock is no longer an input,
    /// for two reasons: a duress UNLOCK moves `FernletLockService.state` and `isDuressSessionActive`
    /// together, so it is the view's duress feed (a belt: `FernletApp`'s duress observer feeds the
    /// same fact), and every pass reconciles a listener whose radio no longer matches its verdict
    /// (`ProximityRunTransition.listenerNeedsReconciling`). It is NOT a gate re-entry pass:
    /// `MeshNetworkManager.applyRoutedAccessGate(_:now:)` returns early for an unchanged gate, and a
    /// lock change moves no gate leg (corrected by the item's blind verify).
    ///
    /// - Parameters:
    ///   - duressSessionActive: `FernletLockService.isDuressSessionActive`, read at the edge.
    ///   - now: The instant the gate's re-entry pass is judged against.
    /// - Returns: The verdict, also kept in ``proximityRunVerdict``.
    @discardableResult
    func applyProximityRunPolicy(
        duressSessionActive: Bool, now: Date = Date()
    ) -> ProximityRunPolicy.Verdict {
        let scene = proximityEdgeFacts ?? .beforeFirstEdge(duressSessionActive: duressSessionActive)
        let facts = ProximityEdgeFacts(
            scenePhase: scene.scenePhase, protectedDataAvailable: scene.protectedDataAvailable,
            duressSessionActive: duressSessionActive
        )
        proximityEdgeFacts = facts
        // The age record moving reaches the household's gate on this same edge, and a meeting with a coach.
        applyHouseholdGate()
        if ProximityRunPolicy.belowMinimumAge(ageAssurance.record) { coachMeeting?.stop() }
        return runProximityPolicy(facts, now: now)
    }

    /// Friends nearby's "Look again": another five-minute search after one gave up — a real edge back
    /// into the search, since the given-up fact lowered the Friends row (state map `discovery-radio#0`).
    func lookForNearbyFriendsAgain() {
        nearbySearchGaveUp = false
        nearbyGiveUpAnswered = meshNetworkManager.sessionSearchGaveUp
        reapplyProximityRunPolicy()
    }

    /// Tells the run policy whether first-run setup (or the wait for it to be decided) is up; false
    /// only once the app itself shows. Re-runs the policy on a change.
    func setOnboardingInProgress(_ inProgress: Bool) {
        guard inProgress != onboardingInProgress else { return }
        onboardingInProgress = inProgress
        _ = reapplyProximityRunPolicy()
    }

    /// A STORE edge (P7 item 3): the two nearby opt-out setters and the wipe bracket. Everything
    /// retained is reused; the store's own facts are read live inside the core.
    ///
    /// - Parameter now: The instant the gate's re-entry pass is judged against.
    /// - Returns: The verdict, also kept in ``proximityRunVerdict``.
    @discardableResult
    func reapplyProximityRunPolicy(now: Date = Date()) -> ProximityRunPolicy.Verdict {
        let facts = proximityEdgeFacts ?? .beforeFirstEdge(duressSessionActive: duressSessionActive)
        return runProximityPolicy(facts, now: now)
    }

    /// THE core (P7 items 2–3): the one place the app assembles a `ProximityRunPolicy.Input`, the
    /// ONLY writer of `MeshNetworkManager.applyRoutedAccessGate(_:now:)` outside ProximityKit
    /// (`MeshRoutedLockedDeviceTests` W8 brace-matches this body), and the one caller of the seams'
    /// executor. Gate first, radios second: on activation the re-entry pass restores and drains
    /// before discovery is re-armed; on a hard stop the gate closes before the session is torn down.
    ///
    /// The store owns the tab mirror (``selectedTab``), the age record, the wipe bracket, the two
    /// nearby opt-ins, the manager's two session predicates and the session-photo review's discovery
    /// block (``sessionPhotoReviewCoordinator``, whose edge ContentView forwards); the edge owns the
    /// other three facts.
    /// `continuation` is ``meshContinuationState``'s feed since P8 item 6 — the policy is FED, never
    /// driven: nothing in this body registers, submits or completes a task, and nothing outside
    /// ``MeshContinuationTaskHost`` writes the claim. The host is deliberately not called from
    /// inside this body, because ``setMeshContinuation(state:lastAudit:)`` re-runs this funnel and a
    /// re-entrant pass would leave the outer one diffing against a `previous` the inner one had
    /// already replaced.
    ///
    /// **Sampled twice: the radio half reads the world the gate's pass left** (session photos U3,
    /// fix round 1, U3-L-U3-R1). The gate's three legs are this edge's own facts, which its pass
    /// cannot move — but the pass CAN move what the radio half reads: a rising leg re-reads a photo
    /// index deferred at a locked launch and offers its held photos, and the re-entry projects late
    /// routed photos as awaiting, either of which makes an ended session's review outstanding and so
    /// raises `sessionPhotoReviewBlocksDiscovery`. Decided over the first sample, that edge started
    /// the very search the review blocks (`startJoin`, or `resumeSearch` over a held mesh, which
    /// revives the ended session). So the gate is written from a first sample, and the verdict the
    /// radios are driven by (and kept) is decided over a second one taken after its pass; the two
    /// verdicts' gates are equal, because the gate reads none of what the pass can move.
    private func runProximityPolicy(_ facts: ProximityEdgeFacts, now: Date) -> ProximityRunPolicy.Verdict {
        settleNearbySearchGaveUp()
        func sampledInput() -> ProximityRunPolicy.Input {
            ProximityRunPolicy.Input(
                scenePhase: facts.scenePhase,
                selectedTab: selectedTab,
                duressSessionActive: facts.duressSessionActive,
                protectedDataAvailable: facts.protectedDataAvailable,
                belowMinimumAge: ProximityRunPolicy.belowMinimumAge(ageAssurance.record),
                deleteAllInProgress: deleteAllInProgress,
                continuation: meshContinuationState.feed,
                session: ProximitySessionPresence.folding(
                    isInSession: meshNetworkManager.isInSession,
                    hasCommittedPeer: meshNetworkManager.hasCommittedPeer
                ),
                allowNearbyPresence: settings.allowNearbyPresence,
                allowNearbyRecipeShares: settings.allowNearbyRecipeShares && !onboardingInProgress,
                sessionPhotoReviewBlocksDiscovery: sessionPhotoReviewCoordinator.blocksDiscovery,
                allowConnectByTapping: settings.allowConnectByTapping && !onboardingInProgress,
                lowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
                homeIsFrontmost: homeIsFrontmost,
                friendsNearbyIsFrontmost: friendsNearbyIsFrontmost,
                tapHangoutPending: tapToConnect.isHangoutPending,
                // Ended sessions are owed nothing: a search that gave up, or a session past its
                // ceiling, must not be revived by a foreground return.
                searchOwedAfterBackgroundHold: meshSearchHeldInBackground && meshNetworkManager.isSessionLive,
                nearbySearchGaveUp: nearbySearchGaveUp,
                openShareSheets: Set(nearbyShareSheets.values),
                householdHasPartners: householdCatchUp?.hasSomebodyToFind ?? false,
                cookingScreenIsUp: !cookingScreens.isEmpty,
                householdIsStopped: householdCatchUp?.isStopped ?? false
            )
        }
        let gate = ProximityRunPolicy.verdict(for: sampledInput()).routedAccessGate
        meshNetworkManager.applyRoutedAccessGate(gate, now: now)
        let radioInput = sampledInput()
        let verdict = ProximityRunPolicy.verdict(for: radioInput)
        let previous = proximityRunVerdict
        proximityRunVerdict = verdict
        let meshFacts = ProximityRunTransition.MeshFacts(
            isSearching: meshNetworkManager.isSearching,
            isInSession: meshNetworkManager.isInSession,
            hasCommittedPeer: meshNetworkManager.hasCommittedPeer,
            presenceListening: presenceManager.isListening,
            recipeShareListening: recipeShareManager.isListening,
            tapRendezvousListening: tapToConnect.isListening,
            handOffOwesFreshSearch: tapToConnect.owesFreshSearch(in: meshNetworkManager),
            householdListening: householdCatchUp?.radio.isListening
        )
        // World Friends P1: the join doors admit kept friends and the people a tap matched, no one else.
        meshNetworkManager.admissibleStrangerSigningKeys = tapToConnect.meshDoorKeys(friends: trustedProximityPeers)
        // ProximityKit 0.2.0: and only they can complete the dial proof that precedes the hello, so
        // nobody else is ever sent this phone's long-term key.
        meshNetworkManager.dialProofPeerKeyAgreementKeys = tapToConnect.meshDialProofKeys(friends: trustedProximityPeers)
        // ProximityKit 0.2.1: a blocked member of the mesh this phone holds is refused at the channel
        // introduction too, not only by the trust policy one layer up (state map `friend-record#1`).
        meshNetworkManager.barredSigningPublicKeys = blockedProximitySigningKeys
        let actions = ProximityRunTransition.actions(from: previous, to: verdict, mesh: meshFacts)
        // Before the radios: a start can re-run this funnel, and one hand-off starts its search once.
        if actions.contains(.startJoin) { tapToConnect.freshSearchStarted() }
        executeProximityRunActions(actions)
        // P7 item 4: the poller follows liveness, after the seams have had their say — a hard stop
        // that just tore the session down finds it dead here and stands the timer down at once.
        syncSessionPoller()
        // The Nearby check page reads this run back; it decides nothing.
        nearbyCheck.record(
            input: radioInput, setupInProgress: onboardingInProgress,
            tapListeningBefore: meshFacts.tapRendezvousListening, tapListeningAfter: tapToConnect.isListening, at: now
        )
        return verdict
    }

    /// Keeps ``nearbySearchGaveUp`` true to the radios before the policy reads it (state map
    /// `discovery-radio#0`). Any tab but Friends clears it — the next Friends visit is a fresh search, as
    /// it always was. On Friends it is raised by:
    /// - ProximityKit's own answer (`sessionSearchGaveUp`, 0.2.1): the five minutes ran out, through the
    ///   tab's timeout or the manager's give-up clock, and the person has not answered it yet;
    /// - a search the last verdict wanted up that is down now with no hangout held for another reason —
    ///   today an ended hangout left while Friends is showing — so the page never says "Looking…" over
    ///   dark radios and Look again has an edge to start from.
    private func settleNearbySearchGaveUp() {
        let packageGaveUp = meshNetworkManager.sessionSearchGaveUp
        if !packageGaveUp { nearbyGiveUpAnswered = false }
        guard selectedTab == .social else {
            if packageGaveUp { nearbyGiveUpAnswered = true }
            nearbySearchGaveUp = false
            return
        }
        guard !nearbySearchGaveUp, !meshNetworkManager.isSearching else { return }
        if packageGaveUp, !nearbyGiveUpAnswered {
            nearbySearchGaveUp = true
            return
        }
        guard proximityRunVerdict?.discovery == .foregroundOnly, !meshNetworkManager.isInSession else { return }
        nearbySearchGaveUp = true
    }

    /// Toggle sharing a fuzzy wellbeing vibe + avatar with kept friends in person (Phase 4). Turning it
    /// off drops the cached states received from others too — nothing kept about a signal we no longer share.
    func setAllowNearbyFriendState(_ value: Bool) {
        settings.allowNearbyFriendState = value
        if !value { friendStateCache.clearAll() }
        snapshotSaveCoordinator.schedule()
    }

    /// Caches a friend's shared fuzzy state (dropped when we've opted out), sanitizing the appearance.
    func receiveFriendState(fingerprint: String, payload: FriendStatePayload) {
        guard settings.allowNearbyFriendState, let fuzzy = payload.fuzzyState else { return }
        friendStateCache.record(fingerprint: fingerprint, fuzzyState: fuzzy, appearance: payload.sanitizedAppearance)
    }

    /// A friend's cached fuzzy state + appearance if still fresh (≤30 days), for the friend list.
    func cachedFriendState(fingerprint: String) -> CachedFriendState? {
        friendStateCache.state(for: fingerprint)
    }

    // MARK: - Closeness + close friends (Phase 5)

    /// Re-assigns the 4 close slots at most once per day (hysteresis lives in the slot assignment).
    func recomputeCloseFriendsIfNeeded() {
        guard closenessLedger.needsDailyEvaluation else { return }
        let active = proximityTrustVault.trustedPeers.filter { $0.blockedAt == nil && $0.revokedAt == nil }
        closenessLedger.evaluateSlots(
            eligibleFingerprints: active.map(\.fingerprint),
            firstAcceptedAt: Dictionary(active.map { ($0.fingerprint, $0.firstAcceptedAt) }, uniquingKeysWith: { a, _ in a }))
    }

    /// Whether a friend currently holds one of the 4 close-friend slots.
    func isCloseFriend(fingerprint: String) -> Bool { closenessLedger.isClose(fingerprint: fingerprint) }

    // MARK: - Received hearts (presentation-only surfacing)

    /// Golden warmth for the Home health bar from hearts received in the last 24h — a display
    /// overlay only, decaying linearly. Hearts NEVER feed `score`/`FernletScoring` (spec §10:
    /// friend activity must not enter persisted health scoring).
    var heartGlow: Double { heartLedger.activeGlow() }

    /// The received heart whose warm Home bubble should show (undismissed, still within 24h).
    var pendingHeartBubble: ReceivedHeartRecord? { heartLedger.pendingBubbleHeart }

    func dismissHeartBubble(id: UUID) {
        heartLedger.dismissBubble(id: id)
    }

    func replaceConnectionSessionLogs(_ logs: [ConnectionSessionLog]) {
        connectionSessionLogs = Array(logs.sorted { $0.startedAt > $1.startedAt }.prefix(50))
        snapshotSaveCoordinator.schedule()
    }

    func trustedProximityPeer(signingPublicKey: Data) -> ProximityTrustedPeerRecord? {
        proximityTrustVault.peer(signingPublicKey: signingPublicKey)
    }

    func trustedProximityPeer(displayName: String) -> ProximityTrustedPeerRecord? {
        proximityTrustVault.peer(displayName: displayName)
    }

    func trustProximityPeer(_ peer: ProximityCoordinator.PeerIdentity, mode: ProximityMode) {
        proximityTrustVault.trust(peer, mode: mode)
    }

    /// Phase 2 friend minting (Docs/Proximity-Mesh-Redesign-2026-07-10.md): writes vault records
    /// for the session-roster entries the user chose to keep at session end. One-sided and
    /// local-only — no wire message is sent and the peer never learns whether they were kept.
    /// Display names are peer-supplied wire input; sanitize before they are persisted
    /// (control/zero-width/bidi scalars out, length-capped), per the heart-manager precedent.
    /// The vault's `onChange` (wired to `snapshotSaveCoordinator.schedule()`) persists the mint.
    func keepProximityFriends(from candidates: [MeshSessionRosterEntry], keptFingerprints: Set<String>) {
        // First-kept-friend presence prompt (Phase 4a): captured BEFORE minting — the prompt
        // fires only on the 0 → 1 transition of unrevoked-unblocked friends.
        let hadEligibleFriendBefore = proximityTrustVault.trustedPeers.contains {
            $0.revokedAt == nil && $0.blockedAt == nil
        }
        var mintedAny = false
        for entry in candidates where keptFingerprints.contains(entry.fingerprint) {
            guard !entry.signingPublicKey.isEmpty, !entry.keyAgreementPublicKey.isEmpty else { continue }
            // Re-check the vault at finalize time: eligibility was computed at presentation, and
            // trust() revives (clears blockedAt/revokedAt) — a peer blocked mid-prompt must stay
            // blocked. Blocked ONLY: block() sets both timestamps, so this covers blocked-mid-prompt,
            // while a revoked-only ("Removed") record passing through trust() and being revived IS
            // the desired in-person re-friend path (Phase-2 friend lifecycle semantics).
            guard !proximityTrustVault.isBlockedProximitySigningKey(entry.signingPublicKey) else { continue }
            // ≤12 friends (spec §10): re-friending / reviving an existing record is always allowed, but a
            // brand-new friend is declined once you're at the cap — existing friends are never auto-dropped.
            // Blocked records were already skipped above, so a non-nil `existing` here is an active OR a
            // revoked ("Removed") record we're reviving — both must pass the cap. Only a genuinely NEW
            // fingerprint (`existing == nil`) is capped; testing active-only wrongly blocked reviving a
            // previously-removed friend once 12 active friends existed.
            let existing = proximityTrustVault.peer(signingPublicKey: entry.signingPublicKey)
            if existing == nil,
               proximityTrustVault.trustedPeers.filter({ $0.blockedAt == nil && $0.revokedAt == nil }).count >= CloseSlotAssignment.maxFriends {
                continue
            }
            var name = ItemNameModeration.sanitizedName(entry.displayName)
            if name.isEmpty { name = "A friend" }
            let peer = ProximityCoordinator.PeerIdentity(
                id: UUID(),
                displayName: name,
                signingPublicKey: entry.signingPublicKey,
                keyAgreementPublicKey: entry.keyAgreementPublicKey,
                fingerprint: entry.fingerprint,
                rangingMode: .none,
                firstSeenAt: Date()
            )
            trustProximityPeer(peer, mode: .friend)
            mintedAny = true
        }
        guard mintedAny else { return }
        // The presence roster derives from the vault — pick up the new friend immediately
        // (no-op while the presence radio isn't running).
        presenceManager.refreshRoster()
        refreshShareNameDisclosure()   // SEC-L29: the friend tags follow the vault too
        // ONE-TIME enable prompt at the first kept friend (owner decision: presence defaults
        // off, prompted once). `hasPromptedForPresence` flips the moment the prompt is
        // requested, so it can never fire twice — even if the alert is dismissed by a
        // navigation swap before the user answers.
        if !hadEligibleFriendBefore,
           !settings.hasPromptedForPresence,
           !settings.allowNearbyPresence {
            settings.hasPromptedForPresence = true
            presenceEnablePromptRequested = true
            snapshotSaveCoordinator.schedule()
        }
    }

    /// Drops every device-local trace of a removed friend — their cached fuzzy vibe + appearance and
    /// their closeness interaction history — so a blocked/revoked/reported friend leaves nothing behind
    /// (the privacy invariant the cache `remove` methods were written for). Idempotent; no-op if absent.
    private func forgetProximityFriendCaches(signingPublicKey: Data) {
        let fingerprint = IdentityService.fingerprint(of: signingPublicKey)
        friendStateCache.remove(fingerprint: fingerprint)
        closenessLedger.remove(fingerprint: fingerprint)
    }

    func revokeTrustedProximityPeer(signingPublicKey: Data) {
        proximityTrustVault.revoke(signingPublicKey: signingPublicKey)
        forgetProximityFriendCaches(signingPublicKey: signingPublicKey)
        presenceManager.refreshRoster()
        refreshShareNameDisclosure()   // SEC-L29: the friend tags follow the vault too
    }

    func isRevokedProximitySigningKey(_ publicKey: Data) -> Bool {
        proximityTrustVault.isRevokedProximitySigningKey(publicKey)
    }

    func isBlockedProximitySigningKey(_ publicKey: Data) -> Bool {
        proximityTrustVault.isBlockedProximitySigningKey(publicKey)
    }

    func isBlockedFingerprint(_ fingerprint: String) -> Bool {
        proximityTrustVault.isBlockedFingerprint(fingerprint)
    }

    /// "They stay until someone else in the hangout agrees" after a block or report of a member of a
    /// hangout of three or more (state-map finding friend-record#1), until Leave or Stay answers it.
    /// Observable and memory-only: it names a mesh that no launch restores.
    var hangoutBlockNotice: HangoutBlockNotice?

    func blockProximityPeer(signingPublicKey: Data) {
        blockProximityPeer(signingPublicKey: signingPublicKey, shownName: nil)
    }

    /// Blocks the person whose key this is, and drops any recipe or workout of theirs that waits for review.
    /// `shownName` is kept for someone this phone has no name for.
    func blockProximityPeer(signingPublicKey: Data, shownName: String?) {
        proximityTrustVault.block(signingPublicKey: signingPublicKey, shownName: shownName)
        recipeShareManager.dismissShares(fromFingerprint: IdentityService.fingerprint(of: signingPublicKey))
        forgetProximityFriendCaches(signingPublicKey: signingPublicKey)
        // Pairwise-DH tags mean a blocked friend's tag disappears from our broadcast (and their
        // ads stop matching) at the next roster rebuild — do that rebuild NOW.
        presenceManager.refreshRoster()
        refreshShareNameDisclosure()   // SEC-L29: the friend tags follow the vault too
        snapshotSaveCoordinator.schedule()
        askHangoutToRemoveBlockedPerson(signingPublicKey: signingPublicKey)
        meshFeatures.photos.dropFromFriendOffer(signingPublicKey: signingPublicKey)
        // Someone you live with is blocked in the household too, on all of their devices (step 2c).
        householdPeerBlockChanged(signingPublicKey: signingPublicKey)
    }

    func unblockProximityPeer(signingPublicKey: Data) {
        proximityTrustVault.unblock(signingPublicKey: signingPublicKey)
        presenceManager.refreshRoster()
        refreshShareNameDisclosure()   // SEC-L29: the friend tags follow the vault too
        snapshotSaveCoordinator.schedule()
        // The household follows: unblocked there once none of their devices is blocked here.
        householdPeerBlockChanged(signingPublicKey: signingPublicKey)
    }

    func isTrustedProximityPeer(signingPublicKey: Data) -> Bool {
        proximityTrustVault.isTrustedProximityPeer(signingPublicKey: signingPublicKey)
    }

    // MARK: - Content moderation (report + block + on-device log)

    /// Reports a peer (from the friend list or in-session roster) for objectionable content: blocks the
    /// peer and records the report locally.
    func reportProximityPeer(signingPublicKey: Data, reason: ReportReason) {
        proximityTrustVault.report(signingPublicKey: signingPublicKey, reason: reason.rawValue, blockAlso: true)
        forgetProximityFriendCaches(signingPublicKey: signingPublicKey)
        presenceManager.refreshRoster()
        refreshShareNameDisclosure()   // SEC-L29: the friend tags follow the vault too
        snapshotSaveCoordinator.schedule()
        askHangoutToRemoveBlockedPerson(signingPublicKey: signingPublicKey)
        meshFeatures.photos.dropFromFriendOffer(signingPublicKey: signingPublicKey)
        // A report blocks: in the household too ("Reporting Sam blocks them, in Maple Street too").
        householdPeerBlockChanged(signingPublicKey: signingPublicKey)
    }

    /// Withdraws this device's report of a person (Friends & Blocks' "Withdraw report"). The report
    /// only: a block stays, so nothing here touches the roster or the name disclosure the block set.
    func withdrawProximityPeerReport(signingPublicKey: Data) {
        proximityTrustVault.withdrawReport(signingPublicKey: signingPublicKey)
        snapshotSaveCoordinator.schedule()
        // The block stays, so the household's does too; asked all the same, so the two never drift apart.
        householdPeerBlockChanged(signingPublicKey: signingPublicKey)
    }

    /// True when this device has locally reported this artwork — the shop hides it from the grid + buy path.
    func isClothingItemLocallyReported(_ item: CustomizationItem) -> Bool {
        moderationLedger.isLocallyReported(
            contentHash: ModerationContentHash.of(item),
            reporterFingerprint: meshNetworkManager.localFingerprint)
    }

    /// Reports a shared shop item: records a local report keyed to the artwork's content hash + the
    /// seller's transport-verified signing key, hides the item locally, and — when the seller resolves to
    /// a known key — blocks them. The key is taken from the catalog (captured at receipt, so it works for
    /// a committed-but-not-kept seller), falling back to the vault; without a real key the report can't
    /// escalate to a cross-device designer ban, so we prefer the catalog's verified key.
    func reportClothingItem(_ item: CustomizationItem, sellerFingerprint: String?,
                            sellerSigningPublicKey: Data?, reason: ReportReason) {
        let sellerKey = sellerSigningPublicKey.flatMap { $0.isEmpty ? nil : $0 }
            ?? sellerFingerprint.flatMap { proximityTrustVault.peer(fingerprint: $0)?.signingPublicKey }
            ?? Data()
        moderationLedger.recordLocalReport(
            reporterSigningPublicKey: meshNetworkManager.localSigningPublicKey,
            reporterFingerprint: meshNetworkManager.localFingerprint,
            subjectSigningPublicKey: sellerKey,
            itemID: item.id,
            contentHash: ModerationContentHash.of(item),
            reason: reason.rawValue)
        if !sellerKey.isEmpty {
            proximityTrustVault.report(signingPublicKey: sellerKey, reason: reason.rawValue, blockAlso: true)
            forgetProximityFriendCaches(signingPublicKey: sellerKey)
            presenceManager.refreshRoster()
            refreshShareNameDisclosure()   // SEC-L29: the friend tags follow the vault too
        }
        reconcileModerationBans()
        snapshotSaveCoordinator.schedule()
    }

    /// Whether this device's own shop is currently banned for repeatedly-reported content.
    var isStoreBanned: Bool { moderationBanStore.isSelfBanned }

    /// Re-evaluates escalation from the local report ledger in both directions: applies any
    /// warranted self/peer ban, and lifts an active one whose reporters have positively withdrawn
    /// enough of its evidence (a relayed `retract`). Runs after every local report and every
    /// verified relay batch — the batch is where a reporter's withdrawal arrives.
    func reconcileModerationBans() {
        moderationBanStore.reconcile(
            rows: moderationLedger.rows,
            localSigningKey: meshNetworkManager.localSigningPublicKey)
    }

    /// R3: most peer-supplied moderation rows accepted from ONE relay batch. Defense in depth at the
    /// store seam — a chatty verified peer must not be able to grow the device-local ledger without
    /// bound. Pinned to the WIRE cap rather than a second hand-picked number so the two can never
    /// drift: a batch larger than one payload's worth cannot legitimately exist, so this now never
    /// truncates in practice, which is the point. The bound that actually holds against a sustained
    /// flood is `ModerationLedger.maxRowsPerReporter` + its max-min-fair `bounded` eviction, which
    /// drains a loud reporter before a quiet one (or this device's own rows) loses anything.
    static let maxForeignModerationRowsPerBatch = ModerationReportPayload.maxReports

    /// Stores peers' verified moderation reports (from the one-hop relay) and re-evaluates bans.
    /// Oversized batches are truncated at this seam (R3).
    func ingestModerationRows(_ rows: [ModerationLedgerEntry]) {
        if rows.count > Self.maxForeignModerationRowsPerBatch {
            FernletAuditLog.log("moderation.foreignRows.batchTruncated", context: [
                "received": String(rows.count),
                "cap": String(Self.maxForeignModerationRowsPerBatch)
            ])
        }
        moderationLedger.ingestForeign(Array(rows.prefix(Self.maxForeignModerationRowsPerBatch)))
        reconcileModerationBans()
    }

    /// True when a shop item should be hidden on this device: locally reported, or enough distinct
    /// verified reporters (across the one-hop ledger) have flagged the same artwork.
    func isClothingItemHidden(_ item: CustomizationItem, sellerFingerprint: String?) -> Bool {
        if isClothingItemLocallyReported(item) { return true }
        let hash = ModerationContentHash.of(item)
        return ModerationEconomy.distinctReporters(ofContentHash: hash, in: moderationLedger.rows, now: Date())
            >= ClothingModerationLimits.itemUnlistableReporters
    }

    /// True when a nearby seller's whole shop is locally peer-banned (repeatedly-reported designer).
    func isProximitySellerBanned(fingerprint: String?) -> Bool {
        guard let fingerprint else { return false }
        return moderationBanStore.isPeerBanned(fingerprint: fingerprint)
    }

    func recordTrainerAudit(_ event: TrainerAuditEvent) {
        proximityTrustVault.recordTrainerAudit(event)
    }

    func setHomeWidgets(_ widgets: [HomeWidget]) {
        diary.setHomeWidgets(widgets)
    }

    func setQuickLogItems(_ items: [FernletShortcut]) {
        diary.setQuickLogItems(items)
    }

    /// G4 — the ambient-read gate. Launch and observed Health changes request the broad daily
    /// context, so this subtraction prevents hidden cycle/intimacy samples from being read on a
    /// path no visible feature drives.
    func allowedHealthCapabilities(from capabilities: Set<HealthCapability>) -> Set<HealthCapability> {
        var allowed = capabilities
        if !isIntimacyTrackingVisible { allowed.remove(.intimateLogging) }
        if !isPeriodTrackingVisible { allowed.remove(.cycleTracking) }
        // Scoped: cycle/intimacy are Private Hub data, so an unlock taken out on the progress-photo
        // strip or the App-lock settings page does NOT re-open these HealthKit reads.
        if !lockState.isUnlocked(for: .privateHub) {
            allowed.remove(.cycleTracking)
            // Previously only `.cycleTracking` was dropped on lock, so intimacy event counts were
            // read out of HealthKit and rendered while the app was locked — the lock is supposed to
            // cover intimate data at least as tightly as cycle data.
            allowed.remove(.intimateLogging)
        }
        return allowed
    }

    // NOTE (deviation): `visibleHealthCapabilities` STAYS IN THE FACADE. `HealthCapability` is an
    // app-target type (defined in HealthKitService.swift), not a portable DomainModel type — the
    // classification's "HealthCapability type, not HealthKit" note was incorrect. Its body forwards
    // to `diary.isIntimateLoggingAllowed`, preserving identical behavior.
    /// Which capabilities Settings > Health offers a row for. MUST honor the visibility gates as well
    /// as the age check: each row's "Update data" action passes its capability STRAIGHT to
    /// `loadDailyHealthContext`, bypassing `allowedHealthCapabilities` entirely — so a listed Cycle row
    /// doesn't merely ignore the gate, it undoes it, re-reading HealthKit and re-populating the exact
    /// `healthContext.cycle` that hiding just scrubbed (and prompting for cycle authorization on a
    /// feature the user just switched off).
    var visibleHealthCapabilities: [HealthCapability] {
        HealthCapability.allCases.filter { capability in
            switch capability {
            case .intimateLogging: isIntimacyTrackingVisible
            case .cycleTracking: isPeriodTrackingVisible
            default: true
            }
        }
    }

    @discardableResult func addMeal(from description: String, type: MealType? = nil) -> Meal {
        addMeal(from: description, type: type, date: todayKey)
    }

    @discardableResult func addMeal(from description: String, type: MealType? = nil, date: String) -> Meal {
        assert(!date.isEmpty, "meal date required")
        let parsed = mealResolutionService.enrichingFallbackMicronutrients(MealParser.parse(description, fallbackType: type), description: description)
        diary.appendMeal(parsed, date: date)
        return parsed
    }

    /// Catalog-grounded micronutrient fallback for manually-parsed meals. Delegates to
    /// `MealResolutionService`; kept as a wrapper for the existing call sites + test.
    func fallbackMicronutrients(for description: String) -> Micronutrients {
        mealResolutionService.fallbackMicronutrients(for: description)
    }

    /// Logs the curated food behind an F2 micronutrient nudge's "add it" affordance. Resolves the
    /// source's PINNED catalog `FoodItem` (id first, normalized-name fallback second) and logs one
    /// serving of it — so the logged meal carries the actual macros AND the nudged micronutrient.
    /// This is the whole point of pinning an id: free-text logging of the display name re-parses it
    /// with fabricated macros and binds an arbitrary branded row that often carries none of the
    /// nudged nutrient, which would then suppress the nudge without moving the gap. Returns the
    /// logged meal, or `nil` when the pinned food cannot be resolved against the bundled catalog
    /// (a regeneration/packaging fault — the curated table is unit-pinned so this should not happen).
    ///
    /// The `nil` is a failure signal, so the result is NOT discardable (R7): a caller that ignores
    /// it dismisses the nudge as if the food had been logged.
    func logNutrientSuggestionFood(_ source: CuratedFoodSource, date: String? = nil) -> Meal? {
        guard let foodItem = CuratedNutrientSources.shared.resolve(source, in: foodCatalog) else { return nil }
        return diary.logNutrientSuggestionFoodItem(foodItem, date: date)
    }

    @discardableResult func addResolvedMeal(from description: String, type: MealType? = nil, date: String? = nil) async -> Meal {
        let meals = await addResolvedMeals(from: description, type: type, date: date)
        guard let first = meals.first else {
            return addMeal(from: description, type: type, date: date ?? todayKey)
        }
        return first
    }

    /// Convenience: resolve and immediately commit. Used by non-interactive callers (recipe retry
    /// queue, programmatic logging). The interactive quick-log flow calls `resolveMeals` then either
    /// `commitResolution` or routes low-confidence results through a pre-log review first.
    ///
    /// **KNOWN GAP, examined 2026-08-23 and deliberately not closed here — it is architectural.**
    /// This path commits WITHOUT consulting `MealResolution.needsReview`, so a background retry can
    /// replace a logged meal with a resolution the interactive flow would have paused for review.
    /// Its caller was ``retryOldestMeal()``, which since 2026-11-30 resolves and commits on its own
    /// (to keep the meal's photo, slot and time), so this pair has no live callers; the gap is the
    /// same in that retry. It re-resolves a fabricated keyword-fallback meal, and neither available
    /// behaviour is right without a new surface:
    ///
    /// * committing anyway (today) changes a logged meal with nothing on screen saying so;
    /// * declining to commit is WORSE, not better — the thing it would preserve is
    ///   `MealParser.parse`'s invented macros, which have no catalog grounding at all, in favour of a
    ///   catalog-grounded resolution that is merely not confident.
    ///
    /// The real fix is a review surface for background re-estimation ("these logs were re-estimated,
    /// check them"), which is a product decision, not a refactor. Recorded rather than guessed at.
    /// Note also that `addResolvedMeal` (singular) above has no callers either.
    @discardableResult func addResolvedMeals(from description: String, type: MealType? = nil, date: String? = nil) async -> [Meal] {
        let targetDate = date ?? todayKey
        let resolution = await resolveMeals(from: description, type: type, date: targetDate)
        return commitResolution(resolution, date: targetDate)
    }

    /// Runs the quick-log resolution cascade WITHOUT writing anything to the diary, returning the
    /// resolved meals plus a confidence. Separating resolve from commit lets the UI review a
    /// low-confidence / fabricated result before it counts toward the day's totals.
    func resolveMeals(from description: String, type: MealType? = nil, date: String? = nil) async -> MealResolution {
        await mealResolutionService.resolveMeals(from: description, type: type, date: date)
    }

    /// The saved recipe all of `description` names in full (F15's whole-text rule), or nil: what
    /// Log meal's "Your recipe" row offers, and what Save would read from the same words.
    func namedRecipePick(for description: String) -> SavedRecipeMatch.Pick? {
        mealResolutionService.namedRecipePick(for: description)
    }

    /// The unsaved resolution for a recipe picked from Log meal's "Your recipe" row; nil when the
    /// recipe cannot be built. Committed or reviewed like any typed meal. `amount` is the one chosen under
    /// the row; nil is the count that was typed.
    func recipeResolution(
        for pick: SavedRecipeMatch.Pick, type: MealType? = nil, amount: LoggedAmount? = nil
    ) -> MealResolution? {
        mealResolutionService.recipeResolution(for: pick, type: type, amount: amount)
    }

    /// Commits a resolved meal set to the diary: mints the recipes the person confirmed in the pre-log
    /// review (`createdRecipes`, which only the review fills), appends each meal, and queues a background
    /// AI retry for fabricated fallback meals. A resolution's OFFERED recipes (`suggestedRecipe`,
    /// `offeredRecipes`) are never minted here, so an auto-commit or a background retry adds no recipe.
    @discardableResult func commitResolution(_ resolution: MealResolution, date: String? = nil) -> [Meal] {
        // Day-rollover safety: if the app has stayed resident across local midnight, advance the store's
        // notion of "today" BEFORE resolving the default date, so a meal committed just after midnight
        // files on the new day rather than yesterday. Only when the caller relies on "today" (`date == nil`);
        // an explicit date is honored as-is. No-op unless the day actually rolled over.
        if date == nil { refreshCurrentDayIfNeeded() }
        let targetDate = date ?? todayKey
        assert(!targetDate.isEmpty, "meal date required")
        // A minted recipe's lines carry the resolver's units ("4 each" of a banana), which only this
        // round's portion readers convert; saved as their grams (the editor's rule) so a paired device
        // on an older build does not total the recipe at zero (fix round 1, finding u2-C-U2-3).
        let mintedFoods = resolution.createdRecipes.isEmpty ? [] : foodCatalog.items(forRecipes: resolution.createdRecipes)
        // `insertRecipe` schedules the save itself, so a resolution with created recipes but no meals keeps them.
        if !resolution.createdRecipes.isEmpty { takeHouseholdWords() }
        for newRecipe in resolution.createdRecipes {
            diary.insertRecipe(adoptingHouseholdFoods(in: newRecipe.savingHouseholdAsGrams(using: mintedFoods)))
        }
        noteBookAct(.created(resolution.createdRecipes.map(\.id)))
        resolution.meals.forEach { diary.appendMeal($0, date: targetDate) }
        if resolution.isFallback {
            resolution.meals.forEach { queueMealRetry($0, dayKey: targetDate) }
        }
        return resolution.meals
    }

    /// Re-logs a past meal on `date` (today when nil), dropping the source note and stamping it
    /// "Repeated". `mealType` files it in a specific slot (the log sheet's choice, or the by-time
    /// "Auto" rule a typed log follows); `nil` keeps the slot the passed-in meal already carries.
    @discardableResult func copyMeal(_ meal: Meal, mealType: MealType? = nil, date: String? = nil) -> Meal {
        diary.copyMeal(meal, mealType: mealType, date: date)
    }

    /// Removes one of today's meals: from the day, from the recent meals (so it is not offered again in
    /// Recent, nor counted among the usuals), from its place's kept names and the AI retry queue, with
    /// its photo when no other of today's meals points at it.
    func deleteMeal(_ meal: Meal) {
        aiRetryQueueService.clearForSourceID(meal.id)
        // A deleted meal (the toast's Undo above all) leaves no name with the place it was logged at.
        forgetMealLoggedHere(meal.id)
        householdMealGone(meal.id)
        batchSnapshotPersistence {
            if let photoID = meal.photoID {
                let stillReferenced = day.meals.contains { $0.id != meal.id && $0.photoID == photoID }
                if !stillReferenced {
                    mealPhotoStore.delete(id: photoID)
                }
            }
            day.meals.removeAll { $0.id == meal.id }
            diary.forgetRecentMeal(id: meal.id)
        }
    }

    /// Removes a meal from the day it was logged to: the meal-logged toast's Undo.
    ///
    /// Today goes through ``deleteMeal(_:)`` unchanged. Any other day (a cook that began before
    /// midnight logs to the day it began, and a toast can outlive midnight) round-trips through the
    /// repository the way ``retryOldestMeal()`` removes a past day's meal, with the same sealed-photo
    /// rule as today: the photo goes when no other meal on that day still points at it. Either way the
    /// meal leaves the recent meals too, but only once it is off its day.
    ///
    /// - Returns: Whether the removal was written. Today's always is. A past day's repository write can
    ///   fail (R7), and the toast must not say "removed" over a meal that is still there, so the result
    ///   is not discardable.
    func deleteMeal(_ meal: Meal, loggedTo dayKey: String) -> Bool {
        guard dayKey != todayKey else {
            deleteMeal(meal)
            return true
        }
        var photoStillReferenced = false
        var removed = false
        batchSnapshotPersistence {
            removed = diary.mutateDay(date: dayKey) { pastDay in
                pastDay.meals.removeAll { $0.id == meal.id }
                photoStillReferenced = pastDay.meals.contains { $0.photoID != nil && $0.photoID == meal.photoID }
            }
            diary.rescoreSavedDay(for: dayKey)
        }
        guard removed else {
            FernletAuditLog.log("meal.undo.pastDayRemoveFailed")
            return false
        }
        diary.forgetRecentMeal(id: meal.id)
        aiRetryQueueService.clearForSourceID(meal.id)
        forgetMealLoggedHere(meal.id)
        householdMealGone(meal.id)
        if let photoID = meal.photoID, !photoStillReferenced {
            mealPhotoStore.delete(id: photoID)
        }
        return true
    }

    // NOTE (deviation): updateMealCorrection + its two static helpers STAY IN THE FACADE because they
    // use the app-target `MealBuilder`. (Classification had MealBuilder as portable/FoodCatalog; it is
    // not — its carve is future work.) The protein threshold itself is `Macros.goodProteinThreshold`.

    /// Applies the Adjust-meal sheet's edits to the logged meal (the diary row on `date`, today when
    /// nil, and its `recentMeals` twin), recomputing totals from the corrected snapshots. Journal's
    /// Edit day adjusts a past day's meals; one moved to another slot there is filed at that slot's
    /// time (``PastDayMealFiling``).
    ///
    /// `componentSnapshots` distinguishes nil from empty: nil means the caller edited raw macros
    /// with no component information (existing snapshots are kept untouched); an EMPTY array is
    /// an explicit clear — the user removed every matched item (FOOD-05) — and must stick.
    ///
    /// `amount` is the whole-dish amount Adjust changed or kept (nil for a typed meal, which has none).
    func updateMealCorrection(
        mealID: UUID,
        name: String,
        mealType: MealType,
        macros: Macros,
        componentSnapshots: [MealComponentSnapshot]? = nil,
        amount: MealAmountCorrection? = nil,
        date: String? = nil
    ) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let correction = MealCorrection(
            trimmedName: trimmedName, mealType: mealType, amount: amount,
            nutrition: Self.correctedNutrition(macros: macros, componentSnapshots: componentSnapshots))
        let targetDate = date ?? todayKey
        let isOtherDay = targetDate != todayKey
        batchSnapshotPersistence {
            // R7: today's write cannot fail (`mutateDay` mutates the live day), but the seam is
            // shared with past-day writes that can — so the verdict is named, not dropped.
            let written = diary.mutateDay(date: targetDate) { targetDay in
                guard let index = targetDay.meals.firstIndex(where: { $0.id == mealID }) else { return }
                if isOtherDay, targetDay.meals[index].mealType != mealType,
                   let stamp = PastDayMealFiling.loggedAt(for: mealType, onDayKey: targetDate) {
                    targetDay.meals[index].loggedAt = stamp
                }
                Self.applyMealCorrection(to: &targetDay.meals[index], correction)
            }
            if !written {
                FernletAuditLog.log("food.mealCorrection.saveFailed", context: ["date": targetDate])
            }
            if let index = recentMeals.firstIndex(where: { $0.id == mealID }) {
                Self.applyMealCorrection(to: &recentMeals[index], correction)
            }
            diary.rescoreSavedDay(for: targetDate)
        }
        if amount != nil { householdMealAdjusted(mealID, on: targetDate) }
    }

    /// A correction's new totals. `micronutrients` is nil when the meal has no components to add up.
    private typealias CorrectedNutrition = (
        macros: Macros, micronutrients: Micronutrients?, componentSnapshots: [MealComponentSnapshot]?
    )

    /// Everything one Adjust meal save changes, so the day's meal and its Recent copy get the same.
    private struct MealCorrection {
        let trimmedName: String
        let mealType: MealType
        let amount: MealAmountCorrection?
        let nutrition: CorrectedNutrition
    }

    private static func correctedNutrition(
        macros: Macros,
        componentSnapshots: [MealComponentSnapshot]?
    ) -> CorrectedNutrition {
        // nil = no component information (keep whatever the meal already has); an EMPTY array is
        // an explicit remove-all clear and flows through so `applyMealCorrection` empties the
        // meal's snapshots. Collapsing empty into nil here silently resurrected removed items.
        guard let componentSnapshots else { return (macros, nil, nil) }
        guard componentSnapshots.isEmpty == false else {
            return (macros, Micronutrients(), componentSnapshots)
        }
        let totals = MealBuilder.totals(for: componentSnapshots)
        return (
            totals.macros.macros,
            totals.micronutrients,
            componentSnapshots
        )
    }

    private static func applyMealCorrection(to meal: inout Meal, _ correction: MealCorrection) {
        let nutrition = correction.nutrition
        // A meal with no components has the vitamins and minerals of its amount, or its own while its macros
        // are its own; retyped macros of a typed meal leave none behind them. (Every save cleared them until
        // 2026-12-03, a rename included.)
        meal.micronutrientSnapshot = nutrition.micronutrients ?? correction.amount?.micronutrients
            ?? (nutrition.macros.hasSameGrams(as: meal.macros) ? meal.micronutrientSnapshot : Micronutrients())
        meal.name = correction.trimmedName.isEmpty ? meal.name : correction.trimmedName
        meal.mealType = correction.mealType
        meal.macros = nutrition.macros
        meal.macroSnapshot = nutrition.macros
        meal.calorieSnapshot = nutrition.macros.calories
        meal.quality = nutrition.macros.protein >= Macros.goodProteinThreshold ? .good : .ok
        if let componentSnapshots = nutrition.componentSnapshots { meal.componentSnapshots = componentSnapshots }
        if let amount = correction.amount { meal.loggedAmount = amount.logged }
        // The amount alone is not a correction of what the meal was: "From your recipe" and its note stay.
        if correction.amount?.isOnlyChange == true { return }
        if let componentSnapshots = nutrition.componentSnapshots {
            let componentText = componentSnapshots
                .prefix(3)
                .map { "\($0.quantity.formatted(.number.precision(.fractionLength(0...1)))) \($0.unit) \($0.name)" }
                .joined(separator: ", ")
            meal.note = componentText.isEmpty
                ? "Corrected manually after quick logging."
                : "Corrected components: \(componentText)."
        } else {
            meal.note = "Corrected manually after quick logging."
        }
        meal.confidence = MealConfidence.corrected.token
        meal.isAIFallback = false
    }

    /// Links a sealed meal photo to the meal with `mealID` on `date` (today when nil).
    ///
    /// - Returns: Whether the link was written; a past day's write can fail (R7).
    @discardableResult func attachMealPhoto(mealID: UUID, photoID: UUID, date: String? = nil) -> Bool {
        diary.attachMealPhoto(mealID: mealID, photoID: photoID, date: date)
    }

    func mealPhotoData(for id: UUID) -> Data? {
        mealPhotoStore.imageData(for: id)
    }

    /// Whether a sealed meal-photo file exists on this device for `id` (existence only — no decrypt).
    /// Lets a renderer tell "the bytes never synced here" (no file → on your other device) from "the
    /// file is here but couldn't be opened" (corrupt / undecryptable → a gentle unavailable state).
    func mealPhotoHasSealedFile(for id: UUID) -> Bool {
        mealPhotoStore.hasSealedData(forID: id)
    }

    #if canImport(UIKit)
    func saveMealPhoto(_ image: UIImage) -> UUID? {
        guard let data = image.jpegData(compressionQuality: 0.82) else { return nil }
        return mealPhotoStore.save(data)
    }

    /// Byte-path meal-photo save mirroring `saveRecipePhoto(data:)` / `addProgressPhoto(data:)`: seals
    /// the picked JPEG `Data` straight through the store's bounded ImageIO downscale (one normalize at
    /// q0.8) instead of the `UIImage` overload's redundant full-resolution `jpegData(0.82)` pre-encode.
    /// This is the double-JPEG-encode fix (§2.5) for the library-pick path — the ~190 MB / generation-
    /// loss landmine on the iPhone-11 floor that F1 makes photo→recipe fire far more often. Fail-closed
    /// (nil on non-image bytes or no key). Returns the new photo id.
    func saveMealPhoto(data: Data) -> UUID? {
        mealPhotoStore.save(data)
    }
    #endif

    // MARK: - Progress photos (#11 — the Move-tab timeline)

    /// The progress-photo timeline, newest first. Reads the sealed store on demand (the Move tab caches
    /// the result in view state and refreshes after a mutation, like `loadDays`), so there is no observed
    /// copy of these body-photo records held in app state.
    ///
    /// In a duress decoy, the decoy's own photos (``decoyProgressPhotos``), in memory only.
    ///
    /// **The decoy's photo half.** Progress photos are sealed under `PrivateMediaKeyStore`'s OWN key,
    /// not the lock's content key, so the keyless decoy does not hide them by construction the way it
    /// hides journal and Worry Box rows — and a duress unlock entered on the photo strip's own gate
    /// satisfies `.progressPhotos`. Gating HERE, at the read seam that answers "what photos exist",
    /// is what makes the empty Fernlet actually empty of body photos; a check in the timeline view
    /// would be a display hint that the detail sheet, the widget, or the next surface could miss.
    /// Read-only and in-memory: not one byte is deleted or re-sealed, so the real passcode brings the
    /// whole strip straight back.
    func progressPhotoRecords() -> [ProgressPhotoRecord] {
        guard !duressSessionActive else { return decoyProgressPhotos.records }
        return progressPhotoStore.records()
    }

    /// The sealed bytes for one progress photo — the decrypt seam, so it carries the same duress gate
    /// as `progressPhotoRecords()` rather than trusting every caller to have filtered first.
    func progressPhotoData(for id: UUID) -> Data? {
        guard !duressSessionActive else { return decoyProgressPhotos.imageData(for: id) }
        return progressPhotoStore.imageData(for: id)
    }

    func updateProgressPhotoCaption(id: UUID, caption: String?) {
        guard !duressSessionActive else { return decoyProgressPhotos.updateCaption(id: id, caption: caption) }
        progressPhotoStore.updateCaption(id: id, caption: caption)
    }

    /// Edits a progress photo's capture date (the manual editor in the detail view). Backs onto the same
    /// fail-closed sealed-index rewrite as the caption edit.
    func updateProgressPhotoCapturedAt(id: UUID, date: Date) {
        guard !duressSessionActive else { return decoyProgressPhotos.updateCapturedAt(id: id, date: date) }
        progressPhotoStore.updateCapturedAt(id: id, date: date)
    }

    /// Library-pick entry point: seals the picked JPEG `Data` straight through the store's bounded ImageIO
    /// downscale (the ONLY decode), skipping the full-resolution-bitmap round trip that `UIImage.jpegData`
    /// forces. A 48 MP pick would otherwise materialise a ~190 MB bitmap and risk jetsam on the iPhone-11
    /// floor. `capturedAt` carries the photo's real (best-effort recovered) date so imports aren't pinned
    /// to "now". Returns the stored record, or nil when the bytes can't be sealed (fail-closed).
    ///
    /// In a duress decoy the photo joins the decoy's own strip in memory and nothing reaches disk
    /// (state-map gap 3, owner's pick 2026-11-30).
    func addProgressPhoto(data: Data, capturedAt: Date) -> ProgressPhotoRecord? {
        guard !duressSessionActive else { return decoyProgressPhotos.add(data, capturedAt: capturedAt) }
        return progressPhotoStore.add(data, capturedAt: capturedAt)
    }

    /// Whether a refused progress-photo save was the unreadable-timeline refusal (state-map risk
    /// `progress-photo-index#1`): this iPhone holds a media key but can't open the timeline index, so
    /// every add refuses until the person starts a new timeline. Never in a decoy, whose photos live in
    /// memory and never touch the timeline.
    func progressPhotoTimelineIsUnreadable() -> Bool {
        guard !duressSessionActive else { return false }
        return progressPhotoStore.timelineIsUnreadable()
    }

    /// "Start a new timeline" (owner's pick 2026-12-01): sets the unreadable timeline aside in the
    /// own-photo quarantine — nothing is deleted; Delete everything removes it — so adds work again.
    /// Inert in a decoy, which must change nothing on disk.
    /// - Returns: whether the old timeline is now set aside.
    func startNewProgressPhotoTimeline() -> Bool {
        guard !duressSessionActive else { return false }
        return progressPhotoStore.startNewTimelineOverUnreadableIndex()
    }

    /// Deletes one progress photo. Inert during a duress session for the decoy's reversibility
    /// invariant: the strip renders empty there, so any delete reaching this far is somebody acting
    /// on photos they cannot see — and the decoy must destroy nothing.
    func deleteProgressPhoto(id: UUID) {
        guard !duressSessionActive else { return decoyProgressPhotos.delete(id: id) }
        progressPhotoStore.delete(id: id)
    }

    #if canImport(UIKit)
    /// Seals a new progress photo taken now. Returns the stored record (nil if the image couldn't be
    /// encoded/sealed). JPEG-encodes at source quality; the store downscales + re-encodes on the way in.
    func addProgressPhoto(_ image: UIImage, caption: String? = nil) -> ProgressPhotoRecord? {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
        // The decoy keeps its shot in memory only, as the data path above does.
        guard !duressSessionActive else {
            return decoyProgressPhotos.add(data, caption: caption, capturedAt: Date())
        }
        return progressPhotoStore.add(data, caption: caption, capturedAt: Date())
    }
    #endif

    #if DEBUG
    /// DEBUG-only seam for the demo/appearance seed: seals a progress photo with an EXPLICIT capture
    /// date so the seeded timeline shows a real spread rather than three photos stamped "now". Not on
    /// the shipping path — the app always captures at the current moment.
    func seedProgressPhoto(_ data: Data, caption: String?, capturedAt: Date) -> ProgressPhotoRecord? {
        progressPhotoStore.add(data, caption: caption, capturedAt: capturedAt)
    }
    #endif

    // NOTE (deviation): logRecipe STAYS IN THE FACADE — it builds the meal via app-target
    // `MealBuilder`, then writes it through the diary's pure `appendMeal`.
    /// Logs `amount` of a book recipe, one serving when nil. The meal's nutrition is worked out here,
    /// once, and stays frozen; `amount` is what it remembers it was.
    @discardableResult func logRecipe(
        _ recipe: RecipeDefinition, mealType: MealType? = nil, date: String? = nil, amount: LoggedAmount? = nil
    ) -> Meal? {
        let targetDate = date ?? todayKey
        assert(!targetDate.isEmpty, "recipe meal date required")
        guard var meal = MealBuilder.mealFromRecipe(
            recipe,
            mealType: mealType ?? MealParser.classifyMealType(recipe.name),
            foodItems: foods(of: recipe),
            servings: amount?.servings ?? 1
        ) else { return nil }
        if let amount { meal.loggedAmount = amount }
        if let id = householdTableKeeping.takeMealID() { meal.id = id }
        batchSnapshotPersistence {
            // R7: today's branch always succeeds; a PAST-day repository write can fail, and a
            // dropped meal must not be invisible.
            if !diary.mutateDay(date: targetDate, { $0.meals.append(meal) }) {
                FernletAuditLog.log("diary.pastDayWriteFailed",
                                    context: ["op": "logRecipe", "dayKey": targetDate])
            }
            diary.rescoreSavedDay(for: targetDate)
            recentMeals.insert(meal, at: 0)
            recentMeals = Array(recentMeals.prefix(50))
        }
        return meal
    }

    /// Logs `amount` of a saved or web recipe, one serving when nil.
    @discardableResult func logSavedRecipe(
        _ recipe: RecipeDefinition, mealType: MealType? = nil, date: String? = nil, amount: LoggedAmount? = nil
    ) -> Meal {
        diary.logSavedRecipe(recipe, mealType: mealType, date: date, amount: amount, id: householdTableKeeping.takeMealID() ?? UUID())
    }

    /// Logs `amount` of a saved web product, one serving when nil.
    @discardableResult func logWebImportedFoodProduct(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, amount: LoggedAmount? = nil
    ) -> Meal {
        diary.logWebImportedFoodProduct(foodItem, mealType: mealType, date: date, amount: amount)
    }

    /// Logs `amount` of a food picked from search, one serving when nil.
    @discardableResult func logCatalogFoodItem(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, amount: LoggedAmount? = nil
    ) -> Meal {
        diary.logCatalogFoodItem(foodItem, mealType: mealType, date: date, amount: amount)
    }

    @discardableResult func logBarcodeScannedFoodItem(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, servings: Double = 1, amount: LoggedAmount? = nil
    ) -> Meal {
        diary.logBarcodeScannedFoodItem(foodItem, mealType: mealType, date: date, servings: servings, amount: amount)
    }

    @discardableResult func logLabelScannedFoodItem(
        _ foodItem: FoodItem, mealType: MealType? = nil, date: String? = nil, servings: Double = 1, amount: LoggedAmount? = nil
    ) -> Meal {
        diary.logLabelScannedFoodItem(foodItem, mealType: mealType, date: date, servings: servings, amount: amount)
    }

    func addSavedRecipe(_ recipe: RecipeDefinition) {
        takeHouseholdWords()
        // A web re-import replaces any prior recipe from the same source URL under a NEW id (see
        // SavedRecipeService.add). The sealed photo is keyed by the recipe id and the photo store
        // lives HERE, not in StoreCore — so delete the superseded rows' photos before they become
        // unreachable, or every re-import strands one (auto-fetched default pictures would make
        // that routine, not rare). "Same source" must be the SAME normalized match the service's
        // supersede uses, or a row deleted there keeps its photo here.
        if let sourceURLString = recipe.webImport?.sourceURLString, !sourceURLString.isEmpty {
            for superseded in savedRecipeService.savedRecipes
            where superseded.id != recipe.id
                && RecipeSourceURLMatcher.urlsMatch(superseded.webImport?.sourceURLString ?? "", sourceURLString) {
                recipePhotoStore.delete(id: superseded.id)
            }
        }
        savedRecipeService.add(recipe)
        syncRecipeFoods()
        noteBookAct(.cameIn(recipe.id))
    }

    /// The saved recipe already imported from `url`, matched under `RecipeSourceURLMatcher`
    /// normalization (case-insensitive scheme/host, fragment ignored, query significant), or `nil`.
    ///
    /// The zero-network duplicate check (owner decision 2026-08-09): both import paths — the
    /// foreground paste-a-URL sheet and the share-extension queue drain — consult this BEFORE
    /// fetching, and on a hit they surface/keep the existing recipe with no network at all.
    /// Refreshing an already-saved recipe is the explicit "Re-import from source" affordance
    /// (``reimportSavedRecipeFromSource(_:)``), never an implicit repeat import.
    func savedRecipe(matchingSourceURL url: URL) -> RecipeDefinition? {
        savedRecipeService.recipe(matchingSourceURL: url.absoluteString)
    }

    /// R2: the per-record retry cap for the share-extension import queue, named rather than a bare
    /// literal at the comparison — a record that fails this many times is dropped, not retried forever.
    private static let sharedRecipeImportMaxAttempts = 3

    /// Why a deferred recipe link should wait for tomorrow instead of spending one of its tries, or nil
    /// when the failure is the page's (or the iPhone's for good) and the try is spent.
    ///
    /// State-machine map 2026-12-01, `shared-recipe-queue#0` (owner's pick): only a spent budget used to
    /// wait, so a model still getting ready, Apple Intelligence off, or Fernlet's AI switch off spent a
    /// try on every open and dropped the link after three — though the person had been told it would be
    /// tried tomorrow. All four now wait. An iPhone that can never run the model, a language the model
    /// lacks, a page too long to read, a timeout and a model error still spend a try. With the switch
    /// off the importer never asks the model and reports `noRecipeFound`, so that pair is the switch's
    /// signal. The reason is an audit token, never display copy. Pure, so it is pinned without a fetch.
    nonisolated static func sharedRecipeWaitReason(for error: Error, aiSwitchedOff: Bool) -> String? {
        switch error {
        case RecipeWebImportError.aiBudgetExhausted: "aiBudgetExhausted"
        case RecipeWebImportError.modelNotReady: "modelNotReady"
        case RecipeWebImportError.appleIntelligenceOff: "appleIntelligenceOff"
        case RecipeWebImportError.noRecipeFound where aiSwitchedOff: "aiSwitchOff"
        default: nil
        }
    }

    /// R7: names a share-extension queue rewrite that did not land. Not recoverable inside the
    /// drain — the record simply survives, so the next foreground drain re-imports the recipe (a
    /// duplicate) or re-runs a page that should have self-destructed. The log line is what makes
    /// that duplicate diagnosable rather than mysterious.
    private func noteSharedRecipeQueueRewrite(_ didWrite: Bool, operation: String) {
        guard !didWrite else { return }
        FernletAuditLog.log("recipe.shareExtensionImport.queueRewriteFailed", context: ["operation": operation])
    }

    /// Queues a pasted recipe link that could not be imported because today's AI budget is spent,
    /// so the foreground drain (``processSharedRecipeImportQueue()``) tries it tomorrow, the same way
    /// it retries a shared link. This is what makes the "I'll try this recipe again tomorrow" notice
    /// true for a paste.
    ///
    /// - Returns: whether the link is queued. False means the caller must not promise a retry.
    func deferPastedRecipeImportUntilTomorrow(_ url: URL) -> Bool {
        let queued = sharedRecipeImportQueue.enqueueBudgetDeferred(url, now: Date(), dayKey: todayKey)
        FernletAuditLog.log("recipe.pastedImport.deferred", context: [
            "host": url.host() ?? "unknown",
            "queued": queued ? "true" : "false"
        ])
        return queued
    }

    func processSharedRecipeImportQueue() async {
        guard !isProcessingSharedRecipeImportQueue else { return }
        isProcessingSharedRecipeImportQueue = true
        defer { isProcessingSharedRecipeImportQueue = false }

        let queue = sharedRecipeImportQueue
        let maxAge: TimeInterval = 7 * 24 * 3600
        for record in queue.records() {
            // R3 self-heal, checked BEFORE `URL(string:)` so a giant string is never parsed: the
            // extension rejects an oversize URL at enqueue, but a file poisoned by a pre-fix build —
            // or by an app/extension version skew during an update — still has to converge. Dropped
            // on the FIRST drain rather than retried.
            guard record.urlString.utf8.count <= SharedRecipeImportQueue.maxURLByteCount else {
                noteSharedRecipeQueueRewrite(queue.remove(record), operation: "removeOversizedURL")
                continue
            }
            guard let url = record.url else {
                noteSharedRecipeQueueRewrite(queue.remove(record), operation: "removeUnparseable")
                continue
            }
            if record.attemptCount >= Self.sharedRecipeImportMaxAttempts
                || Date().timeIntervalSince(record.queuedAt) > maxAge {
                noteSharedRecipeQueueRewrite(queue.remove(record), operation: "removeExpired")
                continue
            }
            // Zero-network duplicate skip (owner decision 2026-08-09): a queued URL that matches an
            // already-saved recipe is treated as SUCCESS — removed from the queue with no fetch and
            // no retry bookkeeping. Re-sharing a page you already imported should not re-download
            // it; refreshing is the detail page's explicit "Re-import from source" affordance.
            if savedRecipe(matchingSourceURL: url) != nil {
                noteSharedRecipeQueueRewrite(queue.remove(record), operation: "removeDuplicate")
                continue
            }
            // Already deferred for budget TODAY: the daily AI budget won't refresh until midnight, so
            // re-fetching this (non-JSON-LD) page's HTML on every foreground is pure waste — skip it until
            // the day-key changes. A JSON-LD page imports with no gate and is never stamped, so it still
            // retries and succeeds. (The first budget miss of the day still had to attempt the fetch, since
            // a JSON-LD-capable page can't be distinguished before fetching.)
            if record.budgetDeferredDayKey == todayKey {
                continue
            }

            // Durability: the attempt is spent BEFORE the risky work, not in the `catch`. A record
            // whose page kills the app (a watchdog kill on a pathological page) or hangs the fetch
            // forever never reaches the catch, so it used to be retried on every launch — the same
            // failure, forever, with the queue never converging. The transient budget arm below
            // refunds it, keeping "a budget miss is not the page's fault" true.
            noteSharedRecipeQueueRewrite(
                queue.markAttemptStarted(record), operation: "markAttemptStarted"
            )
            do {
                // Ambient drain: userInvoked=false, so the `.sleepy` band falls back and the daily
                // budget is reserved for the user's own taps. A JSON-LD page still imports here without
                // AI (that path runs before any gate check), so a resting device only defers pages that
                // genuinely need the model.
                let importedRecipe = try await RecipeWebImporter.importRecipe(from: url, catalog: foodCatalog, aiEnabled: settings.aiStatus != .off, userInvoked: false, gate: aiGate, translation: recipeTranslation)
                addSavedRecipe(RecipeDefinition(importedRecipe: importedRecipe))
                noteSharedRecipeQueueRewrite(queue.remove(record), operation: "removeImported")
            } catch {
                handleSharedRecipeImportFailure(error, record: record, url: url, queue: queue)
            }
        }
    }

    /// Records a deferred link's failed import: a wait for tomorrow (no try spent) when AI cannot run
    /// today (``sharedRecipeWaitReason(for:aiSwitchedOff:)``), else a spent try with the error's
    /// sentence.
    private func handleSharedRecipeImportFailure(
        _ error: Error, record: SharedRecipeImportRecord, url: URL, queue: SharedRecipeImportQueue
    ) {
        if let reason = Self.sharedRecipeWaitReason(for: error, aiSwitchedOff: settings.aiStatus == .off) {
            // AI cannot run TODAY (a spent budget, a model still getting ready, Apple Intelligence
            // or Fernlet's own AI switch off) — NOT the page's fault. Don't burn an attempt or
            // remove the record; just stamp it deferred-for-today so the rest of today's
            // foreground drains skip re-fetching it. Tomorrow's key differs → it retries.
            // `refundingStartedAttempt` gives back the attempt the drain spent before importing —
            // without it, three opens in that state would silently delete a link the person was
            // told would be tried tomorrow. The drain's 7-day limit still drops it.
            noteSharedRecipeQueueRewrite(
                queue.markBudgetDeferred(record, dayKey: todayKey, refundingStartedAttempt: true),
                operation: "markBudgetDeferred"
            )
            FernletAuditLog.log("recipe.shareExtensionImport.deferred", context: [
                "host": url.host() ?? "unknown",
                "reason": reason
            ])
            return
        }
        let description = (error as? LocalizedError)?.errorDescription
            ?? String(localized: "recipeImport.error.fallback",
                      defaultValue: "Could not import that recipe.",
                      comment: "Shown when importing a recipe fails and the thrown error carries no description of its own. One key, two call sites — the inline notice on the import screen and the note recorded against a queued share — because the sentence and the situation are the same.")
        noteSharedRecipeQueueRewrite(
            queue.noteFailure(record, errorDescription: description), operation: "noteFailure"
        )
        FernletAuditLog.log("recipe.shareExtensionImport.failed", context: [
            "host": url.host() ?? "unknown",
            "errorType": "\(type(of: error))"
        ])
    }

    /// Writes a saved recipe over its row. Not an act by itself: its callers say which one it was, if any (a note
    /// and a suppressed web picture are none).
    func updateSavedRecipe(_ recipe: RecipeDefinition) {
        savedRecipeService.update(recipe)
        syncRecipeFoods()
    }

    /// Merges ONLY the notes field into the CURRENT saved row — the notes sheet's Done path.
    /// Writing the sheet's whole at-open snapshot back would revert any store update that landed
    /// while the sheet was up (a web-image suppression stamp, a CloudKit-refreshed row); merging
    /// the one edited field into the live row cannot. No-op when the recipe was deleted meanwhile.
    func updateSavedRecipeNotes(_ notes: String, forRecipeID recipeID: UUID) {
        guard var live = savedRecipeService.savedRecipes.first(where: { $0.id == recipeID }) else { return }
        live.notes = notes
        updateSavedRecipe(live)
    }

    /// Deletes a saved recipe. One that is in the household goes for everyone: the screen says so first.
    func deleteSavedRecipe(_ recipe: RecipeDefinition) {
        takeHouseholdWords()
        savedRecipeService.delete(recipe)
        syncRecipeFoods()
        noteBookAct(.deleted(recipe.id, rewritten: []))
        // The recipe's own photo is keyed by the recipe id, so it's cleaned up here rather than stranded.
        recipePhotoStore.delete(id: recipe.id)
        // Prune the device-local web-image attempt bookkeeping too — a deleted recipe's id must
        // not linger in the sidecar forever.
        RecipeWebImageAttemptMemory.clearAttempt(for: recipe.id, defaults: webImageAttemptDefaults)
        RecipeWebImageAttemptMemory.notePhoto(recipe.id, isPicked: nil, defaults: webImageAttemptDefaults)
    }

    func addWorkout(_ workout: Workout) {
        addWorkout(workout, date: todayKey)
    }

    /// Logs a workout on `date`, then — for a workout Fernlet itself logged, not a Health import —
    /// offers Health access the first time ever (``offerWorkoutHealthAccessOnFirstUse()``) and
    /// writes the workout to Health through the gated save once that offer has resolved.
    ///
    /// The log happens first and unconditionally: an unanswered, declined or failed ask never
    /// blocks or loses the workout; it only decides whether the Health copy is written.
    func addWorkout(_ workout: Workout, date: String) {
        assert(!date.isEmpty, "workout date required")
        diary.appendWorkout(workout, date: date)
        // w4: logging by hand the lift today's plan had turned into a strength check counts as "not now".
        if date == todayKey {
            WorkoutCalibrationDeferral.noteHandLogged(workout, plan: currentGuidedWorkoutPlan, in: calibrationDeferralDefaults)
        }
        startInjuryEasingForLoggedWorkout(on: date)
        // Place buildings (2026-12-01): a workout logged at a kept gym or workout space refines its building.
        if date == todayKey { noteWorldWorkoutsAtPlaces() }
        // The watch's offer on arriving goes once a workout is logged (watch plan step 10b, pick P).
        if date == todayKey { watchArrivalMayHaveChanged() }
        guard workout.healthKitUUID == nil else { return }
        writeNewWorkoutToHealth(workout, date: date)
    }

    // MARK: - First-workout Health offer

    /// Wires the first-workout Health offer over the app's gateway and its single preferences store.
    /// Its durable "resolved" fact lives in this store's device-local sensitive-surface suite, so a
    /// test that isolates the suite isolates the offer with it and "delete everything" clears it.
    func installWorkoutHealthAccessOffer(service: any HealthKitServicing, preferencesStore: StoragePreferencesStore) {
        workoutHealthAccessOffer = WorkoutHealthAccessOffer(
            service: service,
            preferencesStore: preferencesStore,
            markerDefaults: sensitiveVisibilityDefaults
        )
    }

    /// Makes the one contextual workout ask if it is still available — the first workout logged or
    /// started — and returns the task every save must await; a later call gets the same task back.
    /// On a grant the workout observer starts at once, so Apple Watch workouts import without a relaunch.
    ///
    /// - Returns: The running (or finished) offer, or nil when there is none to wait for. A caller
    ///   with nothing to save (a guided run just starting) may drop it: the handle carries no failure.
    func offerWorkoutHealthAccessOnFirstUse() -> Task<Void, Never>? {
        if let workoutHealthAccessOfferTask { return workoutHealthAccessOfferTask }
        guard let offer = workoutHealthAccessOffer, offer.claimFirstUse() else { return nil }
        let task = Task { [weak self] in
            guard await offer.present() == .granted else { return }
            await self?.refreshWorkoutsFromHealth()
        }
        workoutHealthAccessOfferTask = task
        return task
    }

    /// Records that this install must never auto-ask about workout Health — the user turned Fernlet's
    /// Health (or workout sharing) off in Settings. Written straight to the suite, so it holds even
    /// before the offer is wired.
    func recordWorkoutHealthOfferResolvedBySettings() {
        WorkoutHealthAccessOffer.markResolved(in: sensitiveVisibilityDefaults)
        // Workouts stop going to Apple Health, so none waits to be saved there (watch plan step 9, E).
        stopWorkoutHealthRetries()
    }

    /// "Delete everything": the install returns to a fresh start, so the one ask becomes available
    /// again — safely, because the offer only presents when HealthKit would actually show a sheet (a
    /// user who answered before the wipe is not silently switched back on).
    private func clearWorkoutHealthOfferResolution() {
        WorkoutHealthAccessOffer.clearResolution(in: sensitiveVisibilityDefaults)
        workoutHealthAccessOfferTask = nil
    }

    func planWorkout(_ plannedWorkout: PlannedWorkout, date: String) {
        diary.planWorkout(plannedWorkout, date: date)
        plannedWorkoutsChanged(on: date)
    }

    /// Today's planned workouts changed: the Apple Watch's first page may offer another one
    /// (`FernletStore+Watch.swift`). Nothing for another day's.
    private func plannedWorkoutsChanged(on date: String) {
        guard date == todayKey else { return }
        offerTodaysPlanToWatch()
    }

    func copiedForwardWorkoutSplit(before date: String) -> WorkoutSplit? {
        diary.copiedForwardWorkoutSplit(before: date)
    }

    func previousWeekPlannedWorkout(for date: String) -> PlannedWorkout? {
        diary.previousWeekPlannedWorkout(for: date)
    }

    func deletePlannedWorkout(_ plannedWorkout: PlannedWorkout, date: String) {
        diary.deletePlannedWorkout(plannedWorkout, date: date)
        plannedWorkoutsChanged(on: date)
    }

    // MARK: - Planned recipes (F3 weekly shopping-list planner)

    func planRecipe(_ recipeID: UUID, date: String) {
        diary.planRecipe(recipeID, date: date, householdRecipeName: householdNameForPlan(recipeID))
    }

    func unplanRecipe(_ recipeID: UUID, date: String) {
        diary.unplanRecipe(recipeID, date: date)
    }

    func completePlannedWorkout(_ plannedWorkout: PlannedWorkout, date: String) {
        assert(!date.isEmpty, "planned workout date required")
        var workout = plannedWorkout.completedWorkout
        if let targetDate = FernletDate.date(fromDayKey: date),
           let completedAt = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: targetDate) {
            workout.completedAt = completedAt
            workout.loggedAt = completedAt
        }
        addWorkout(workout, date: date)
        coachBook.noteDone(plannedWorkout)
        diary.removePlannedWorkout(plannedWorkout, date: date)
        plannedWorkoutsChanged(on: date)
    }

    /// Removes a logged workout and reverses the bookkeeping its completion set up, so an accidental
    /// "Complete" is fully recoverable. Returns `false` (no change) when the id isn't on `date`, or the
    /// row is a genuine Apple Health *import* (`isHealthImported` — a sample owned by another app or a
    /// manual Health entry). Imports are refused: removing only our mirror would orphan the Health sample
    /// and the next refresh would resurrect it; the UI offers those rows a "manage in Health" affordance
    /// instead of Remove.
    ///
    /// A Fernlet-*authored* row IS removable — Fernlet owns that Health sample, so removal also deletes the
    /// Health copy (async, honestly reported; the local row is removed regardless — local intent wins). A
    /// not-yet-stamped row (its Health save may still be in flight) is removable too. For every removable
    /// row it also:
    /// - clears the guided completion (session id + progression) when the row was guided-logged from a
    ///   generated session and the committed plan is still resolvable, so the Start card / "Mark done"
    ///   honestly re-offer it (a planned workout's run, `Workout.isPlanRun`, never touched either);
    /// - restores the planned row a completion consumed (best-effort; the original planned id is
    ///   preserved so weekly copy-forward identity survives);
    /// - records a tombstone + fires a targeted Health delete by `fernlet.workoutID`, so an app-authored
    ///   sample that lands (or already landed) can't come back as a new untagged row (see the tombstone
    ///   note below).
    func removeWorkout(id: UUID, date: String) -> Bool {
        assert(!date.isEmpty, "workout date required")
        guard let workout = diary.loadDay(for: date).workouts.first(where: { $0.id == id }) else { return false }
        // A genuine Health import is read-only here; refuse so we never orphan / resurrect it.
        guard !workout.isHealthImported else { return false }

        // Reverse the guided completion while the committed plan + the row's name are still resolvable.
        // A plan's run shares no completion with the generated plan, even under the same name.
        if workout.loggedFromGuidedSession == true && !workout.isPlanRun {
            reverseGuidedCompletion(for: workout, date: date)
        }

        // R7: the day write is the act this method reports on. A failed write (a past-day
        // repository failure) must not go on to tombstone the row and report a delete that never
        // happened — the caller's alert says so instead, and the row is still there to retry on.
        guard diary.removeWorkout(id: id, date: date) else {
            FernletAuditLog.log("workout.remove.failed", context: ["date": date])
            return false
        }

        forgetHeartRateMarks(of: workout, date: date)

        // Put back the planned row this completion consumed. Idempotent: `planWorkout` replaces by id,
        // and a repeat remove finds no row (so no double-restore on double-remove).
        if let plannedID = workout.plannedWorkoutID {
            diary.planWorkout(Self.reconstructPlannedWorkout(from: workout, plannedID: plannedID), date: date)
            plannedWorkoutsChanged(on: date)
        }

        // A World walk's saved line goes with its workout (World build; nothing to do for any other row).
        // Never in a decoy, which hides every saved line and deletes nothing it hides.
        if !duressSessionActive { removeWorkoutLines([id]) }

        // Tombstone synchronously (survives relaunch; the observer anchor persists immediately while the
        // snapshot save is debounced), then delete the app-authored Health sample by `fernlet.workoutID`.
        // Fired even for a not-yet-stamped row: if a save is still in flight the delete no-ops now and the
        // tombstone catches the sample when it lands (reconcile deletes + skips it).
        workoutTombstones.insert(id)
        // A deleted workout no longer waits for Apple Health (watch plan step 9, E).
        workoutHealthRetries.remove(id)
        Task { [weak self] in
            await self?.healthSyncCoordinator.removeWorkoutFromHealth(fernletWorkoutID: id)
        }
        return true
    }

    /// Replaces a logged workout in place (used by the edit sheet, which exposes name/intensity/duration/
    /// notes and each lift's sets — the corrected `exerciseResults` and their lines arrive on `workout`
    /// and are stored as given). Provenance and timestamps the edit UI can't reach are re-asserted
    /// from the stored row so a partial edit can't drop them. Genuine Health *imports* are refused (not
    /// editable — another app owns them). A Fernlet-*authored* row IS editable — its immutable Health
    /// sample is re-synced (delete-old + save-new) so the Health copy never silently diverges from the
    /// edit. Returns `false` when the id isn't on `date` or the row is a Health import.
    func updateWorkout(_ workout: Workout, date: String) -> Bool {
        assert(!date.isEmpty, "workout date required")
        guard let existing = diary.loadDay(for: date).workouts.first(where: { $0.id == workout.id }) else { return false }
        guard !existing.isHealthImported else { return false }
        var updated = workout
        updated.plannedWorkoutID = existing.plannedWorkoutID
        updated.loggedFromGuidedSession = existing.loggedFromGuidedSession
        updated.plannedExercises = existing.plannedExercises
        updated.completedAt = existing.completedAt
        updated.loggedAt = existing.loggedAt
        // The heart-rate marks are this device's, not the editor's: exactly the stored ones, whatever it sent.
        updated = updated.markingHeartRate(hotLifts: Set(existing.hotLiftNames), aboveTarget: existing.cardioAboveTarget == true)
        // A guided row's NAME is the relaunch reconciliation key (`loggedGuidedWorkoutNamesToday`) — pin it
        // so a rename can't un-key the guided card into a post-relaunch double-log, or stop a removal
        // reversal from matching. The edit sheet also disables the name field for guided rows; this is the
        // fail-closed backstop.
        if existing.loggedFromGuidedSession == true {
            updated.name = existing.name
        }

        updated.healthKitUUID = existing.healthKitUUID
        updated.healthKitAuthored = existing.healthKitAuthored
        // How cardio felt is not in the Health copy, so an answer alone replaces nothing there.
        var answered = existing
        answered.cardioFeel = updated.cardioFeel
        guard existing.isHealthAuthored, updated != answered else {
            // A row with no Health copy, or one whose first save is still under way: that write goes round
            // again with this edit in it.
            let replaced = diary.updateWorkout(updated, date: date)
            if replaced, updated != answered, workoutHealthWrites.isRunning(updated.id) {
                workoutHealthWrites.noteChange(updated.id)
            }
            return replaced
        }

        // Fernlet owns the Health sample. HKWorkouts are immutable, so reflect the edit by delete-old +
        // save-new. Clear the row's HK provenance for the re-sync window so the delete's own deleted-object
        // echo can't match — and therefore can't remove — the just-edited row; the re-save re-stamps a fresh
        // healthKitUUID + authored flag.
        updated.healthKitUUID = nil
        updated.healthKitAuthored = nil
        guard diary.updateWorkout(updated, date: date) else { return false }
        rewriteWorkoutInHealth(updated.id, date: date, replacing: existing.healthKitUUID)
        return true
    }

    /// Reverses `completeGuidedRunnerSession`'s bookkeeping for a removed guided-logged workout. Only
    /// meaningful for today's committed plan — the session ids and the exact progression names live
    /// there. A relaunch (fresh plan/ids) or an other-day removal has nothing to reverse against, so we
    /// leave progression untouched rather than guess (the row's removal alone un-sees its name).
    ///
    /// Two guided sessions can share a `suggestion.name` ("Push"). We clear every same-name session id
    /// (harmless: while any same-name row remains, name reconciliation still marks the session logged, so
    /// no double-log window opens until the last same-name row is gone) but decrement progression by
    /// exactly one session's worth per removal — one removed row undoes one completion.
    private func reverseGuidedCompletion(for workout: Workout, date: String) {
        guard date == todayKey, let plan = currentGuidedWorkoutPlan else { return }
        let matching = plan.sessions.filter { $0.suggestion.name == workout.name }
        guard let first = matching.first else { return }
        for session in matching { guidedCompletedSessionIDs.remove(session.id) }
        diary.decrementCompletedExercises(first.catalogExerciseNames)
    }

    /// Best-effort reverse of `PlannedWorkout.completedWorkout`, rebuilding the planned row a completion
    /// consumed. The `Workout` carries these exactly: plannedWorkoutID (→ preserved planned id),
    /// name, mode, activityType, exercises, muscleGroups, duration, distance/energy/effort targets.
    /// A guided run of the plan rewrote `exercises` with what was done; its `plannedExercises` keeps
    /// the plan's own lines, and those come back instead. (A timed cardio plan's `duration` is still
    /// the minutes the run held, not the plan's: that one field is not kept.)
    /// Lossy fields it can't carry are approximated: `split` collapses through `WorkoutType`
    /// (push/pull/upper all read back as `.upper`, legs/lower → `.lower`, etc.), `source` is recovered
    /// from the boilerplate completion note (else `.user`), `createdAt` is taken from the completion
    /// time, and the plan's own free-text notes are gone when the plan had exercises.
    ///
    /// Notes-vs-exercises origin is genuinely undetectable post-hoc: `PlannedWorkout.completedWorkout`
    /// folds a notes-only plan's text into `workout.exercises` (`exercises.isEmpty ? notes : exercises`),
    /// and the completed row carries no marker of which field it came from — so a restored notes-only plan
    /// reads its text back in `exercises`, not `notes`. Left as-is rather than guessed at.
    static func reconstructPlannedWorkout(from workout: Workout, plannedID: UUID) -> PlannedWorkout {
        let source: WorkoutPlanSource =
            WorkoutPlanSource.allCases.first { $0.completionNote == workout.notes } ?? .user
        return PlannedWorkout(
            id: plannedID,
            name: workout.name,
            split: Self.plannedSplit(for: workout.type),
            source: source,
            mode: workout.mode,
            activityType: workout.activityType,
            exercises: workout.plannedExercises ?? workout.exercises,
            muscleGroups: workout.muscleGroups,
            notes: "",
            duration: workout.duration,
            targetDistanceMiles: workout.distanceMiles,
            targetEnergyKcal: workout.activeEnergyKcal,
            targetEffort: workout.effort,
            createdAt: workout.completedAt
        )
    }

    /// Reverse of `WorkoutSplit.workoutType`, picking a representative split for each category. The
    /// forward map is many-to-one, so the finer split (push vs pull vs upper) can't be recovered.
    private static func plannedSplit(for type: WorkoutType) -> WorkoutSplit {
        switch type {
        case .upper, .armsBack, .mixed: return .upper
        case .lower: return .lower
        case .fullBody: return .fullBody
        case .cardio, .run, .hike: return .cardio
        }
    }

    /// Pulls Apple Health's workouts in, then tries the waiting saves again: this runs when Health access
    /// may just have changed (Settings closed, the first-workout ask answered).
    func refreshWorkoutsFromHealth() async {
        await healthSyncCoordinator.refreshWorkoutsFromHealth()
        await retryWorkoutHealthSaves()
    }

    /// Asks Apple Health about workout types added since this person last answered (the workout
    /// effort ratings, rowing distance). Call only with the app in front: it can show the system sheet.
    func requestNewWorkoutReadsIfNeeded() async {
        await healthSyncCoordinator.requestNewWorkoutReadsIfNeeded()
    }

    func backfillWorkoutsFromHealthIfNeeded(defaults: UserDefaults = .standard) async {
        await healthSyncCoordinator.backfillWorkoutsFromHealthIfNeeded(defaults: defaults)
    }

    /// Lifetime steps from Apple Health since `start`, for the silly stats — nil when the daily
    /// activity capability is not on, or the read fails.
    ///
    /// Read on demand and held only in memory by ``SillyStatsService``: a Health value never
    /// reaches synced state. The window is capped at `FernletDate.maxDayKeySpan` days (R3) and
    /// bucketed by year, so the read is a handful of statistics whatever the history's length.
    func lifetimeHealthSteps(since start: Date, now: Date = .now) async -> Int? {
        guard let healthKitService, healthKitService.isCapabilityRequestedAndEnabled(.activityContext) else { return nil }
        let calendar = Calendar.current
        let earliest = calendar.date(byAdding: .day, value: -FernletDate.maxDayKeySpan, to: now) ?? now
        let anchor = calendar.startOfDay(for: min(max(start, earliest), now))
        let statistics: [HKStatistics]
        do {
            statistics = try await healthKitService.statistics(
                for: HKQuantityType(.stepCount), options: .cumulativeSum, interval: DateComponents(year: 1), anchor: anchor)
        } catch {
            // R7: named, not swallowed. The step stats fall back to the step counts this device
            // already kept per day; nothing else reads this total.
            FernletAuditLog.log("sillyStats.stepsReadFailed", context: ["error": String(describing: type(of: error))])
            return nil
        }
        let total = statistics.reduce(0.0) { $0 + ($1.sumQuantity()?.doubleValue(for: .count()) ?? 0) }
        guard total.isFinite, total >= 0 else { return nil }
        return Int(min(total, 1_000_000_000))
    }

    func stopHealthKitWorkoutObservation() {
        healthSyncCoordinator.stopWorkoutObservation()
    }

    /// Attaches a HealthKit gateway to a store that was built without one.
    ///
    /// **The cold-background-wake hazard this closes (P10 item 4, decision D-10.4.1).**
    /// `FernletStoreAccess` caches one store for the whole process and `load()` returns it whatever
    /// arguments the caller passes. The SCENE loader passes the app's real, long-lived
    /// `HealthKitService`; every background caller — the App Intents, and now the companion refresh
    /// on a fifteen-minute cadence — passes `nil`. So whichever of them builds the store first wins
    /// for the life of the process, and a background wake that wins leaves the foreground on a
    /// store whose workout sync silently falls back to a gateway of its own rather than the app's.
    /// The fix belongs here rather than in the handler: the handler must not name a HealthKit
    /// spelling at all (§16.4's wall), and a fix in `FernletStoreAccess` covers the App Intents
    /// that have had this defect since long before the refresh amplified it.
    ///
    /// **Why it can REFUSE.** Attaching is only honest before the workout sync has been built: once
    /// built, that sync holds its gateway for good and may already have started an observation
    /// query on it, so swapping the store's answer while the live sync keeps the old one would be a
    /// half-attach that nothing could see. A refusal is returned rather than swallowed so the
    /// caller can say so.
    ///
    /// - Parameter service: The gateway to attach.
    /// - Returns: Whether it was attached. `false` means the store already had one, or had already
    ///   built its workout sync without one.
    @discardableResult
    func attachHealthKitServiceIfMissing(_ service: any HealthKitServicing) -> Bool {
        healthSyncCoordinator.attachHealthKitServiceIfMissing(service)
    }

    /// Adds a journal entry to today. Sugar over ``addJournal(text:tag:date:)`` — see it for the
    /// bookkeeping, which is identical because today IS just the `date == todayKey` case.
    func addJournal(text: String, tag: FeelingTag) {
        addJournal(text: text, tag: tag, date: todayKey)
    }

    /// One-tap mood check-in: a tag-only journal entry (empty text, just a `FeelingTag`). It flows
    /// through every existing "last entry's tag" consumer — the daily score's mood reading, the
    /// moodTrend derived signal, the Home ambient thought, and the calendar tint — with no
    /// special-casing, and a later real journal simply appends after it (last entry wins, exactly
    /// the existing same-day semantics). The one rule that tells it apart is the score's journal
    /// credit: a day of check-ins only earns `FernletScoring.checkInOnlyScore`, half the credit
    /// above not journaling (owner, 2026-09-24), and a written entry that day earns the full credit.
    ///
    /// Changing your mind updates the check-in IN PLACE when today's latest entry is one we can
    /// POSITIVELY identify as a tag-only check-in via its synced `isQuickMood` marker. We never infer
    /// "tag-only" from empty text alone: a sealed journal entry synced from another device (or an
    /// unhydrated local seal) also has empty text, so inferring would (a) silently retag a real
    /// entry cross-device, and (b) while locked — where no such entry can be identified — append a
    /// fresh row on every tap, inflating milestone counts. The marker is available on every device and
    /// regardless of lock state, so re-tapping always updates in place instead of duplicating.
    /// Empty-text entries are never sealed (see `JournalSealingCoordinator.seal`), so a check-in
    /// works even while the private lock is closed.
    func logQuickMood(_ tag: FeelingTag) {
        // The decoy persists nothing (state-map gap 1): its check-in lives in the decoy journal.
        guard !duressSessionActive else { return logDecoyQuickMood(tag) }
        if let last = day.journals.last, last.isQuickMood, last.text.isEmpty {
            watchLink.noteCheckIn(last.id, at: Date())
            guard last.tag != tag else { return }
            var updated = last
            updated.tag = tag
            batchSnapshotPersistence {
                if let index = day.journals.lastIndex(where: { $0.id == last.id }) {
                    day.journals[index] = updated
                }
                if let index = previousJournals.firstIndex(where: { $0.id == last.id }) {
                    previousJournals[index] = updated
                }
            }
        } else {
            // The same append + seal + previousJournals bookkeeping as `addJournal`, so it goes through
            // the same core. The only thing the core adds is the Core Memory capture, whose
            // `MemoryNote.emotionOnly(for:)` returns nil below 20 characters — a tag-only check-in has
            // empty text, so it can never mint a memory (or ask for a summary). Sealing is likewise a
            // no-op for empty text, which is what lets a check-in work while the private lock is closed.
            appendJournalEntry(JournalEntry(text: "", tag: tag, isQuickMood: true), date: todayKey)
        }
    }

    func setSleep(hours: Double?, quality: SleepQuality, note: String) {
        diary.setSleep(hours: hours, quality: quality, note: note)
    }

    /// Merges a HealthKit daily context (and any HealthKit-derived sleep) into today.
    /// Delegates to `HealthSyncCoordinator`, then records today's HealthKit residue on this device
    /// (the synced save strips it — see `captureTodayHealthKitResidue()`).
    func updateHealthContext(_ context: HealthDailyContext) {
        healthSyncCoordinator.updateHealthContext(context)
        captureTodayHealthKitResidue()
    }

    func addBottle() {
        diary.addBottle()
    }

    func removeBottle() {
        diary.removeBottle()
    }

    /// Commits the transactional Water sheet's drafted count for today in one write (2026-08-21
    /// redesign, artboard 2c). Clamped 0…30 at the diary boundary; rides the same
    /// `mutateDay`/save-coordinator path as `addBottle`, so the widget mirror and milestone
    /// catch-up follow from the flush exactly as per-tap writes did.
    func setTodayBottleCount(_ count: Int) {
        diary.setBottleCount(count, date: todayKey)
    }

    func toggleHygiene(_ item: HygieneItem) {
        diary.toggleHygiene(item)
    }

    func togglePersonalCareTask(_ task: PersonalCareTask) {
        diary.togglePersonalCareTask(task)
    }

    /// How many times `task` was done today: a counter's taps, else 0 or 1.
    func personalCareCount(_ task: PersonalCareTask) -> Int {
        diary.personalCareCount(task)
    }

    func setPersonalCareCount(_ task: PersonalCareTask, count: Int) {
        diary.setPersonalCareCount(task, count: count)
    }

    func setPersonalCareTask(_ task: PersonalCareTask, completed: Bool) {
        diary.setPersonalCareTask(task, completed: completed)
    }

    func addPersonalCareTask(label: String, group: String, dailyTarget: Int? = nil) {
        diary.addPersonalCareTask(label: label, group: group, dailyTarget: dailyTarget)
    }

    func removePersonalCareTask(_ task: PersonalCareTask) {
        diary.removePersonalCareTask(task)
    }

    // MARK: - Past-date access

    func loadDays() -> [String: FernletDay] {
        diary.loadDays()
    }

    func loadDay(for dateKey: String) -> FernletDay {
        diary.loadDay(for: dateKey)
    }

    /// The day for `dateKey` with its sealed journal text opened where the journal is open. In a
    /// duress decoy the journals are the decoy's own (``journalMasked(_:)``) and nothing is opened.
    func loadDayWithDecryptedJournals(for dateKey: String) -> FernletDay {
        guard !duressSessionActive else { return journalMasked(loadDay(for: dateKey)) }
        return journalSealingCoordinator.hydratingDecryptedJournals(into: loadDay(for: dateKey), dateKey: dateKey)
    }

    /// Whether the given day (by `yyyy-MM-dd` key) is flagged sick.
    func isSick(on dateKey: String) -> Bool {
        diary.isSick(on: dateKey)
    }

    /// Sets or clears the sickness flag for a specific day and persists the change.
    ///
    /// For TODAY it also rebuilds the derived signals at once: the unwell flag forces readiness to
    /// `"needs rest"` (spec §6a), and Home's line and the Move tab key off that token. Waiting for
    /// the debounced save's rebuild would leave the "I'm unwell today" tap answered by a second of
    /// "room to push".
    func setSick(_ value: Bool, on dateKey: String) {
        diary.setSick(value, on: dateKey)
        if dateKey == todayKey {
            rebuildDerivedSignals()
        }
    }

    /// Whether the "Today's intent" home prompt has been dismissed for the current day.
    var isTodayIntentDismissed: Bool { diary.isTodayIntentDismissed }

    /// Dismisses the "Today's intent" prompt for today and persists the change.
    func dismissTodayIntent() {
        diary.dismissTodayIntent()
    }

    /// Whether the preventive-care micronutrient nudge for a nutrient is active (i.e. not within its
    /// 2-week post-dismissal cooldown).
    func isNutrientBubbleActive(for key: String) -> Bool {
        diary.isNutrientBubbleActive(for: key)
    }

    /// Dismisses the micronutrient nudge for a nutrient, suppressing it for two weeks.
    func dismissNutrientBubble(_ key: String) {
        diary.dismissNutrientBubble(key)
    }

    /// Whether today's single ambient gentle offer (breathing / worry box / short walk) may still show.
    var isGentleOfferAvailableToday: Bool { diary.isGentleOfferAvailable() }

    /// Consumes today's gentle offer (dismissed or accepted) until the start of the next local day.
    func dismissGentleOffer() {
        diary.dismissGentleOfferForToday()
    }

    // MARK: - Sealed CloudKit backup (see SealedBackupCoordinator)

    /// Error surfaced when period-data sealing/restore is attempted while locked.
    /// Aliased here so existing `FernletStore.SealedBackupWiringError` references resolve.
    typealias SealedBackupWiringError = SealedBackupCoordinator.SealedBackupWiringError

    /// Where the Private tab's content key comes from for the sealed backups — set by `ContentView` to
    /// `lockService.contentKey(for: .privateHub)`, so it answers the hub key in BOTH passcode modes,
    /// on every Private section, and nil whenever the tab is closed (period-data design 2026-09-30,
    /// §9.10 "Key", review R2-F1).
    ///
    /// It replaced the journal section's key. That one was nil on the Cycle section (the journal is
    /// deactivated there), so the Cycle settle's intimacy restore and period/intimacy re-uploads ran
    /// with no key and deferred as `.locked` on every unlock — a live bug for intimacy before this.
    /// Nil (unwired: tests, previews) means no key, which fails closed.
    @ObservationIgnored var hubContentKeyProvider: (() -> SymmetricKey?)?

    /// The sealed funnel for private memories (G9-3, "Keep private"): the Core memories a person moved
    /// into the Private tab's sealed store. Made on first use over the shared sealed store; tests point
    /// it at an in-memory one. Reached only through `FernletStore+PrivateMemories.swift`.
    @ObservationIgnored lazy var privateMemoryVault = PrivateMemoryVault()

    /// The persisted "ambient restores wait for the device owner" bit — see ``SealedBackupRestoreHold``.
    /// Internal-settable ONLY so tests can point it at an isolated defaults suite.
    @ObservationIgnored var sealedBackupRestoreHold = SealedBackupRestoreHold(defaults: .standard)

    /// The Sealed backup v2 bookkeeping — restore markers, accepted heads, observed foreign heads (see
    /// ``SealedBackupBookkeeping``). Each marker's one-time seed is ``sealedBackupMarkerSeed(_:)``: its
    /// payload's legacy divergence latch, unless the owner hold still keeps that payload's pre-reset
    /// copy. Internal-settable ONLY so tests can point it at an isolated suite (and a fixed seed).
    @ObservationIgnored lazy var sealedBackupBookkeeping = SealedBackupBookkeeping(
        defaults: .standard,
        legacyLatch: { [unowned self] payload in self.sealedBackupMarkerSeed(payload) }
    )

    /// What `payload`'s v2 restore marker is seeded with, once (design 2026-09-30 §4.3): unresolved
    /// while the app-lock reset's owner hold still keeps that payload's pre-reset iCloud copy — held,
    /// or released and not yet pulled back — else its legacy divergence latch.
    ///
    /// The hold's copy is the one thing a seeded-resolved marker would strand (review B3 fix round 1).
    /// An install upgrading with a released hold whose earlier empty-store-only restore was refused
    /// (entries written since the reset set the latch) would seed resolved, so the restore that would
    /// pull the pre-reset copy back and settle the hold never runs — and the hold then keeps every
    /// export of that payload waiting, forever, while Privacy & Data promises a restore. Seeded
    /// unresolved, the next ambient restore (the owner's release, when still held) merges the copy in
    /// and settles the hold, and the union is exported.
    func sealedBackupMarkerSeed(_ payload: SealedBackupPayloadType) -> Bool {
        guard !sealedBackupRestoreHold.keepsPreResetCopy(of: payload) else { return false }
        return sealedBackupLegacyLatch(payload)
    }

    /// The legacy divergence latch that seeds `payload`'s v2 restore marker once (design 2026-09-30,
    /// §4.3): the cycle narratives' for period; the attached intimacy funnel's for the intimate logs
    /// (false while none is attached — ``seedSealedBackupBookkeepingOnce()`` never seeds then); the
    /// sealed journal store's for the journal (backfilled from its keyless row count).
    func sealedBackupLegacyLatch(_ payload: SealedBackupPayloadType) -> Bool {
        switch payload {
        case .periodData: return MenstrualNarrativeRepository().hasEverStoredNarrative
        case .intimacyLogs: return sealedBackupCoordinator.intimacyDivergenceLatch ?? false
        case .journalNarratives: return sealedBackupCoordinator.journalDivergenceLatch
        // No legacy latch: the passport's marker seeds unresolved, like a fresh install's (round 7).
        case .worldPassport: return false
        case .sensitiveNotes: return false
        }
    }

    /// Hands the Sealed backup the app's ONE intimacy funnel (`ContentView`'s) — its visibility gate
    /// and the mutation hook that marks the intimate-log upload owed after every write any surface
    /// makes are installed on it (design 2026-09-30, §4.4). Called by the launch wiring BEFORE the
    /// bookkeeping is seeded, so the intimate-log marker's one-time seed reads this funnel's latch.
    ///
    /// - Parameter store: The app's intimacy funnel.
    func attachIntimacyLogStore(_ store: IntimacyLogStore) {
        sealedBackupCoordinator.attachIntimacyLogStore(store)
    }

    /// Where the Sealed backup gates read the storage preferences — set by `ContentView` to the app's
    /// in-memory `StoragePreferencesStore.preferences` (design 2026-09-30 §4.2 G4: never a keychain
    /// read per check). Nil (tests, previews) reads the persisted preferences.
    @ObservationIgnored var sealedBackupPreferencesProvider: (() -> StoragePreferences)?

    /// The per-payload sealed-store mutation epochs — the ONE "did it move" witness every store
    /// instance's hook moves (design 2026-09-30 §4.4, R2-F8). In memory; one store per process.
    @ObservationIgnored private var sealedBackupMutationEpochs: [SealedBackupPayloadType: Int] = [:]

    /// The Sealed backup v2 engine's status per payload (observable; Privacy & Data reads it). In
    /// memory: after a relaunch the rows are derived from persisted state (§10.1).
    private(set) var sealedBackupV2Status: [SealedBackupPayloadType: SealedBackupV2Status] = [:]

    /// What the period backup has to tell Privacy & Data (period design §10.6): the engine's status
    /// this process, else — after a relaunch — the persisted observation of another iPhone's set
    /// (design 2026-09-30 §10.1, R2-F13b). Nothing while a duress session runs or period tracking is
    /// hidden.
    var periodBackupExportState: PeriodBackupExportState {
        guard !duressSessionActive, isPeriodTrackingVisible else { return .clear }
        // The user's choice is waiting for the next Private visit (§4.6): nothing to offer again.
        guard sealedBackupEngine.intents[.periodData] == nil else { return .clear }
        return PeriodBackupExportState.derive(
            status: sealedBackupV2Status[.periodData],
            rolledBackStamp: sealedBackupEngine.rolledBackStamps[.periodData],
            observed: { sealedBackupBookkeeping.observedHead(.periodData, installTag: SealedBackupWriterTag.current()) }
        )
    }

    /// Whether the period slot in iCloud was last observed as another iPhone's (the persisted
    /// observation, install-bound) — turning this iPhone's switch off then keeps it (R2-F3), and
    /// Privacy & Data's confirmation says so.
    var periodBackupSlotIsAnotherIPhones: Bool {
        sealedBackupBookkeeping.observedHead(.periodData, installTag: SealedBackupWriterTag.current()) != nil
    }

    /// What the intimate-log backup has to tell Privacy & Data (design 2026-09-30, §10.1): the
    /// engine's status this process, else — after a relaunch — what persists (an unresolved restore,
    /// another iPhone's set, an owed upload). NOTHING while intimacy tracking is hidden for any reason
    /// (the setting, under 16, a duress session) — no held, paused, waiting or catch-up row names
    /// intimacy then (BV17, R2-F16c) — and nothing while the owner hold keeps its pre-reset copy (the
    /// shared owner line speaks for every kind).
    var intimacyBackupRowState: SealedBackupV2RowState {
        guard !duressSessionActive, isIntimacyTrackingVisible else { return .none }
        let prefs = sealedBackupPreferences
        let tag = SealedBackupWriterTag.current()
        return SealedBackupV2RowState.derive(
            status: sealedBackupV2Status[.intimacyLogs],
            intentPending: sealedBackupEngine.intents[.intimacyLogs] != nil,
            rolledBackStamp: sealedBackupEngine.rolledBackStamps[.intimacyLogs],
            persisted: SealedBackupV2RowState.Persisted(
                syncAndBackupOn: prefs.iCloudSyncEnabled && prefs.sealedBackupIntimacyEnabled,
                keptForOwner: sealedBackupRestoreHold.keepsPreResetCopy(of: .intimacyLogs),
                restoreResolved: sealedBackupBookkeeping.restoreResolvedIsSet(.intimacyLogs),
                observed: sealedBackupBookkeeping.observedHead(.intimacyLogs, installTag: tag),
                dirty: sealedBackupIntimacyReuploadDeferred
            )
        )
    }

    /// Whether the intimate-log slot in iCloud was last observed as another iPhone's (the persisted
    /// observation, install-bound) — turning this iPhone's switch off then keeps it (R2-F3), and
    /// Privacy & Data's confirmation says so.
    var intimacyBackupSlotIsAnotherIPhones: Bool {
        sealedBackupBookkeeping.observedHead(.intimacyLogs, installTag: SealedBackupWriterTag.current()) != nil
    }

    /// What the journal backup has to tell Privacy & Data (design 2026-09-30, §10.1, unit B3): the
    /// engine's status this process, else — after a relaunch — what persists (an unresolved restore,
    /// another iPhone's set, an owed upload). NOTHING during a duress session (§7.6: no journal held,
    /// paused, waiting or catch-up row, and no backup action) and nothing while the owner hold keeps its
    /// pre-reset copy (the shared owner line speaks for every kind). The journal has no hide switch.
    var journalBackupRowState: SealedBackupV2RowState {
        guard !duressSessionActive else { return .none }
        let prefs = sealedBackupPreferences
        let tag = SealedBackupWriterTag.current()
        return SealedBackupV2RowState.derive(
            status: sealedBackupV2Status[.journalNarratives],
            intentPending: sealedBackupEngine.intents[.journalNarratives] != nil,
            rolledBackStamp: sealedBackupEngine.rolledBackStamps[.journalNarratives],
            persisted: SealedBackupV2RowState.Persisted(
                syncAndBackupOn: prefs.iCloudSyncEnabled && prefs.sealedBackupJournalEnabled,
                keptForOwner: sealedBackupRestoreHold.keepsPreResetCopy(of: .journalNarratives),
                restoreResolved: sealedBackupBookkeeping.restoreResolvedIsSet(.journalNarratives),
                observed: sealedBackupBookkeeping.observedHead(.journalNarratives, installTag: tag),
                dirty: sealedBackupJournalReuploadDeferred
            )
        )
    }

    /// Whether the journal slot in iCloud was last observed as another iPhone's (the persisted
    /// observation, install-bound) — turning this iPhone's switch off then keeps it (R2-F3), and
    /// Privacy & Data's confirmation says so.
    var journalBackupSlotIsAnotherIPhones: Bool {
        sealedBackupBookkeeping.observedHead(.journalNarratives, installTag: SealedBackupWriterTag.current()) != nil
    }

    /// The restore-status sentence Privacy & Data shows for `payload`: for a v2 payload whose engine
    /// is waiting on something the existing sentences already name — the backup key from iCloud
    /// Keychain, a set that will not authenticate, a set or rows a newer build wrote — that status;
    /// otherwise the last restore outcome. Nothing for period while a duress session runs or period
    /// tracking is hidden (the surface's rows never name it then), and nothing for the intimate logs
    /// or the journal at all: their own rows speak (``intimacyBackupRowState``,
    /// ``journalBackupRowState``).
    func sealedBackupAttentionOutcome(_ payload: SealedBackupPayloadType) -> SealedBackupRestoreOutcome? {
        if payload == .periodData, duressSessionActive || !isPeriodTrackingVisible { return nil }
        // The intimate-log and journal backups speak through their own rows, which name every restore
        // and export state with the choice that answers it — and never while hidden or in duress.
        if payload == .intimacyLogs || payload == .journalNarratives || payload == .worldPassport { return nil }
        switch sealedBackupV2Status[payload] {
        case .waitingForBackupKey?: return .deferredKeyNotSynced
        case .headDamaged?: return .notRecognized
        // Its own sentence since the restore can end there too (review B3 fix round 1): "update
        // Fernlet", never "couldn't reach … tap Retry", which a Retry can never clear.
        case .needsNewerFernlet?: return .needsNewerFernlet
        // The cycle card names it (`PeriodBackupExportState.tooLarge`); "couldn't reach … tap Retry"
        // was untrue, and no Retry can shrink the history (state-map risk `period-backup-export-state#0`).
        case .tooLarge?: return nil
        default: return sealedBackupRestoreStatus[payload]
        }
    }

    /// Every sealed-store mutation hook (design 2026-09-30 §4.4): moves `payload`'s mutation epoch and
    /// records its upload as owed — the existing persisted re-upload flag, which the next hub settle
    /// discharges behind the engine's gates. No keychain read: the flag is set whether the backup is
    /// on or off (the export and Privacy & Data check the switch, R2-F14), never during "Delete
    /// everything" (R2-F10: its leg 2 has just cleared every flag, and a leg-3 row delete must not set
    /// one again), and it NEVER touches an enabled switch (owner rule).
    func markSealedBackupDirty(_ payload: SealedBackupPayloadType) {
        sealedBackupMutationEpochs[payload, default: 0] &+= 1
        guard !deleteAllInProgress, !isSealedBackupReuploadOwed(payload) else { return }
        recordSealedBackupReuploadDeferred(true, payloadType: payload)
    }

    /// `payload`'s mutation epoch (see ``markSealedBackupDirty(_:)``).
    func sealedBackupMutationEpoch(_ payload: SealedBackupPayloadType) -> Int {
        sealedBackupMutationEpochs[payload, default: 0]
    }

    /// Seeds every v2 payload's restore marker once (the first launch of this build, or the first
    /// after an uninstall) from ``sealedBackupMarkerSeed(_:)`` — its legacy latch, or unresolved while
    /// the owner hold keeps its pre-reset copy — and marks the upload owed for each one seeded while
    /// its backup is on — so every install exports one complete v2 set at its first Private visit,
    /// through E2 (design 2026-09-30 §4.3, R1-BR-11). A present marker is never re-seeded. Called once
    /// by `ContentView`'s launch wiring, before any settle.
    func seedSealedBackupBookkeepingOnce() {
        let prefs = sealedBackupPreferences
        // The intimate-log seed reads the attached funnel's latch; with none attached it would read
        // "never stored" and a later restore could merge a stale copy back in behind the user's
        // deletes, so nothing is seeded until the funnel is here (the launch wiring attaches it first).
        let seedable = SealedBackupBookkeeping.v2Payloads.filter {
            $0 != .intimacyLogs || sealedBackupCoordinator.intimacyDivergenceLatch != nil
        }
        for payload in seedable where sealedBackupBookkeeping.seedRestoreMarkerIfAbsent(payload) {
            if prefs.isSealedBackupEnabled(for: payload) { markSealedBackupDirty(payload) }
        }
    }

    /// The Sealed backup v2 engine this store owns (through its coordinator) — every v2 pass runs on
    /// its one serial worker. Internal so the wipe tests can watch its quiesce.
    var sealedBackupEngine: SealedBackupV2Engine { sealedBackupCoordinator.engine }

    /// The first Private section of a hub session appeared — any section, Worry Box included (design
    /// 2026-09-30 §4.5): every v2 payload settles now (the hub key is the same on every section).
    /// `ContentView` calls it after its 300 ms settle wait, with the tab selected and the hub open.
    func requestSealedBackupHubSettle() {
        sealedBackupCoordinator.engine.request(SealedBackupBookkeeping.v2Payloads, trigger: .hubSettle)
    }

    /// The hub closed: the engine's once-per-session spacing resets (§4.5). The engine is NOT
    /// stopped — a commit decrypts nothing and finishes; a restore or prepare fails its next gate.
    func sealedBackupHubSessionEnded() {
        sealedBackupCoordinator.engine.hubSessionEnded()
    }

    /// "Stop syncing and delete iCloud data": iCloud sync is already off in memory, so every v2 gate
    /// fails from here; this waits until no pass is still uploading, so the cloud delete that follows
    /// can never be followed by a set landing after it (review finding on 8f808232).
    func stopSealedBackupsBeforeCloudDelete() async {
        await sealedBackupCoordinator.engine.quiesce()
    }

    /// The app-lock reset funnel (period-data design 2026-09-30, §9.21), fired by
    /// `FernletLockService.onResetCompleted` after `reset()` destroyed every key and purged the rows:
    /// the Sealed backup work epoch moves FIRST (a suspended v2 restore fails its gate and writes
    /// nothing; a prepare fails at its next chunk; a commit already past its first save finishes
    /// uploading the pre-reset ciphertext it sealed, with no bookkeeping — design 2026-09-30 §4.7);
    /// then the backup bookkeeping that spoke for the destroyed key is cleared (`clearBookkeeping` —
    /// the three divergence latches — and every v2 marker reopened, accepted head and observation
    /// forgotten, with every pending explicit choice, review B1-C-B1-3), and ambient restores are held
    /// for the device owner (Q14), so the cleared latches
    /// cannot turn the next hub settle into an automatic restore. The re-uploads that would replace a
    /// pre-reset copy are held too — for the payload backups that are on right now, the only ones that
    /// can have a copy in iCloud (review N-1).
    ///
    /// Both legacy cycle-import halves are set to done here (design unit 4). Never called by a duress
    /// response.
    ///
    /// - Parameters:
    ///   - preferences: The storage preferences at the reset; nil (production) reads the live ones.
    ///     Injectable for tests only.
    ///   - clearBookkeeping: Clears the three divergence latches.
    func handleAppLockResetCompleted(preferences: StoragePreferences? = nil, clearBookkeeping: () -> Void) {
        sealedBackupWorkEpoch &+= 1
        sealedBackupRestoreHold.hold(keepingCopiesFrom: preferences ?? sealedBackupPreferences)
        clearBookkeeping()
        sealedBackupBookkeeping.clearForKeyLoss()
        sealedBackupKeyLossForgotPendingChoices()
        recordSealedBackupV2StatusesCleared()
        // The reset purged every sealed row; a pending legacy-import half would re-import Fernlet's
        // own Apple Health copies at the next Private open (§8.4, §9.21).
        cycleLegacyImportLedger.markBothHalvesDone()
        // World build round 6: Where you've been's device side, the homes and hotel and the places to eat go
        // at once, as the reset screens say ("This also deletes the places you've been.").
        deleteWorldPlacesForLockReset()
        FernletAuditLog.log("sealedBackup.restoreHeldForOwner", context: ["site": "appLockReset"])
    }

    /// The v2 bookkeeping was cleared because the key it spoke for is gone — the reset funnel, and the
    /// "entries this iPhone can't open" check (`SealedPriorEntryStore.clearBackupBookkeeping`): every
    /// pending explicit choice ("Restore it here", "Replace", "Start a new backup", "Remove them") is
    /// dropped with it (review B1-C-B1-3). A "Replace" left pending across a reset would take the
    /// owner's release's place, skip the restore it waits for, and stay stuck behind the hold.
    func sealedBackupKeyLossForgotPendingChoices() {
        sealedBackupCoordinator.engine.dropPendingChoices()
    }

    /// Drops every v2 status (the reset and the wipe: what they named is gone).
    func recordSealedBackupV2StatusesCleared() {
        guard !sealedBackupV2Status.isEmpty else { return }
        sealedBackupV2Status = [:]
    }

    /// Per-payload status of the most recent sealed-backup restore attempt, surfaced (observably) in
    /// Privacy & Data so a deferred/failed restore is VISIBLE and retryable (WS-4) instead of silently
    /// swallowed. Written by `SealedBackupCoordinator` via the `SealedBackupContext` callback.
    private(set) var sealedBackupRestoreStatus: [SealedBackupPayloadType: SealedBackupRestoreOutcome] = [:]

    /// Whether a cross-device escrow-key conflict was detected and awaits the user's explicit choice
    /// (WS-3). Surfaced (observably) in Privacy & Data; never auto-resolved.
    private(set) var sealedBackupEscrowConflict = false

    /// Whether a sealed PERIOD backup still needs re-uploading under the newly-adopted escrow key because
    /// period tracking was hidden when the key was adopted (G5). Surfaced (observably) in Privacy & Data so
    /// the stale cloud chunk is visible and can be re-uploaded after un-hiding, not silently left mismatched.
    /// PERSISTED in `StoragePreferences` (via `sealedBackupDeferralPersistHook`) so the obligation survives
    /// a relaunch; the initializer here re-publishes the persisted flag at launch.
    private(set) var sealedBackupPeriodReuploadDeferred =
        StoragePreferencesStore.currentPreferences().sealedBackupPeriodReuploadDeferred

    /// Whether the sealed JOURNAL backup still owes an upload — the v2 dirty flag every journal change
    /// sets through `JournalSealingCoordinator`'s hook (design 2026-09-30, §4.4), set too by turning the
    /// backup on and by an escrow adopt. Same persistence and surfacing contract as
    /// ``sealedBackupPeriodReuploadDeferred``; discharged only by a verified commit at a hub settle.
    private(set) var sealedBackupJournalReuploadDeferred =
        StoragePreferencesStore.currentPreferences().sealedBackupJournalReuploadDeferred

    /// Whether the sealed INTIMACY backup still owes an upload. Same contract as the journal flag, plus
    /// the hidden-surface case: while intimacy is hidden the export cannot page the gated store, so the
    /// obligation is recorded and discharged by the un-hide settle.
    private(set) var sealedBackupIntimacyReuploadDeferred =
        StoragePreferencesStore.currentPreferences().sealedBackupIntimacyReuploadDeferred

    /// Seals + uploads (or deletes) the encrypted CloudKit backup for a payload; returns whether it
    /// succeeded. Delegates to `SealedBackupCoordinator`. Delete-all deletes whoever wrote the set
    /// (`deletingAnySlot` true, the default); the user's own switch passes false, so a period slot
    /// this install observed as another iPhone's is kept (design 2026-09-30 §9, R2-F3).
    func setSealedBackupEnabled(_ enabled: Bool, payloadType: SealedBackupPayloadType, deletingAnySlot: Bool = true) async -> Bool {
        await sealedBackupCoordinator.setSealedBackupEnabled(enabled, payloadType: payloadType, deletingAnySlot: deletingAnySlot)
    }

    /// Discharges an owed period re-upload (every cycle-record change marks one): an export pass on the
    /// Sealed backup v2 engine. A no-op while the Private tab is closed.
    func retryDeferredSealedPeriodBackupIfNeeded() async {
        await sealedBackupCoordinator.retryDeferredPeriodReuploadIfNeeded()
    }

    /// The period backup's settle on the v2 engine: restore (while unresolved), then export. Delegates
    /// to ``SealedBackupCoordinator/settlePeriodBackup()``; a no-op without the Private tab's key.
    func settleSealedPeriodBackup() async {
        await sealedBackupCoordinator.settlePeriodBackup()
    }

    /// Privacy & Data's "Restore it here" (§10.6) of the set it showed, `stamp`. Delegates to
    /// ``SealedBackupCoordinator/restorePeriodBackupHere(_:)``.
    func restorePeriodBackupHere(_ stamp: SealedBackupHeadStamp) async {
        await sealedBackupCoordinator.restorePeriodBackupHere(stamp)
    }

    /// Privacy & Data's "Start a new backup" for a period set this iPhone cannot open. Delegates to
    /// ``SealedBackupCoordinator/startNewPeriodBackup()``.
    func startNewPeriodBackup() async {
        await sealedBackupCoordinator.startNewPeriodBackup()
    }

    /// Privacy & Data's intimate-log choices (design 2026-09-30, §4.6, §10.1) —
    /// ``carryOutSealedBackupChoice(_:for:)`` for `.intimacyLogs`.
    ///
    /// - Parameter choice: The confirmed choice.
    func carryOutIntimacyBackupChoice(_ choice: SealedBackupV2RowChoice) async {
        await carryOutSealedBackupChoice(choice, for: .intimacyLogs)
    }

    /// Privacy & Data's journal choices (design 2026-09-30, §4.6, §10.1, unit B3) —
    /// ``carryOutSealedBackupChoice(_:for:)`` for `.journalNarratives`.
    ///
    /// - Parameter choice: The confirmed choice.
    func carryOutJournalBackupChoice(_ choice: SealedBackupV2RowChoice) async {
        await carryOutSealedBackupChoice(choice, for: .journalNarratives)
    }

    /// One v2 payload's Privacy & Data choice (design 2026-09-30, §4.6): an in-memory intent the next
    /// Private visit carries out (now, if the tab is open) — "Restore it here" / "Restore anyway" (a
    /// merge of exactly `stamp`), "Replace" (an export over exactly `stamp`), "Start a new backup" (over
    /// a set this iPhone cannot open), "Remove them" (exactly the shown ids still dead). Each honours
    /// the owner hold and every gate; nothing is decrypted from Settings. Delegates to the
    /// coordinator's generic v2 façades.
    ///
    /// - Parameters:
    ///   - choice: The confirmed choice.
    ///   - payload: A v2 payload (intimate logs, journal).
    func carryOutSealedBackupChoice(_ choice: SealedBackupV2RowChoice, for payload: SealedBackupPayloadType) async {
        switch choice {
        case .restoreHere(let stamp), .restoreAnyway(let stamp):
            await sealedBackupCoordinator.restoreBackupHere(payload, stamp)
        case .replace(let stamp):
            await sealedBackupCoordinator.replaceBackupWithThisIPhone(payload, stamp)
        case .startNew:
            await sealedBackupCoordinator.startNewBackup(payload)
        case .remove(let ids):
            await sealedBackupCoordinator.removeUnopenableEntries(payload, ids: ids)
        }
    }

    /// Releases an app-lock reset's owner hold that keeps no enabled backup's pre-reset copy, called by
    /// Privacy & Data once its fresh device-owner check passed (review U5-backup-v2-C-U5-5): there is
    /// nothing of this install's for the owner to restore, so the "Restore" prompt would only claim a
    /// backup that does not exist — and an unreleased bit would hold the ambient restore of every
    /// backup turned on later, period's first among them, for good. A hold that keeps something stays.
    ///
    /// - Parameter preferences: The storage preferences (which backups are on).
    /// - Returns: Whether a hold was released.
    func releaseSealedBackupRestoreHoldKeepingNothing(preferences: StoragePreferences) -> Bool {
        guard sealedBackupRestoreHold.isHeld,
              !SealedBackupRestoreHold.keepsAnyEnabledCopy(
                  sealedBackupRestoreHold.payloadsKeepingPreResetCopy, preferences: preferences
              ) else { return false }
        sealedBackupRestoreHold.release()
        FernletAuditLog.log("sealedBackup.restoreHoldReleasedKeepingNothing")
        return true
    }

    /// Privacy & Data's "Replace it with this iPhone's history" (§10.6). Delegates to
    /// ``SealedBackupCoordinator/replacePeriodBackupWithThisIPhone(_:)``.
    func replacePeriodBackupWithThisIPhone(_ stamp: SealedBackupHeadStamp) async {
        await sealedBackupCoordinator.replacePeriodBackupWithThisIPhone(stamp)
    }

    /// Privacy & Data's owner-checked "Restore" after an app-lock reset (§5.3, Q14). Delegates to
    /// ``SealedBackupCoordinator/releaseRestoreHoldForOwner()``.
    func releaseSealedBackupRestoreHoldForOwner() async {
        await sealedBackupCoordinator.releaseRestoreHoldForOwner()
    }

    /// The launch pass (and the user's Retry, `userInitiated: true`, which asks the Sealed backup v2
    /// engine for an ambient pass of every payload — a no-op while the Private tab is closed).
    /// Delegates to `SealedBackupCoordinator`, then to `OwnPhotoBackupCoordinator` for the own-photo
    /// escrow route — one launch/adopt seam for both, so the photo route is retried by the same
    /// banner button and the same launch pass as everything else. Both are no-ops unless their own
    /// preference is on.
    ///
    /// `userInitiated` also makes the photo pass a FULL one (every photo's bytes read and hashed);
    /// the ambient launch pass compares id sets only, so launching never decrypts a whole photo
    /// library on the main actor.
    func restoreSealedBackupsIfNeeded(userInitiated: Bool = false) async {
        await sealedBackupCoordinator.restoreSealedBackupsIfNeeded(userInitiated: userInitiated)
        // The photo route runs on its own opt-in and is deliberately NOT gated on `iCloudSyncEnabled`
        // — see `OwnPhotoBackupCoordinator.synchronize`. Gating only the ambient pass gave a
        // sync-off user exactly one upload attempt ever, with no retry from here and none from the
        // banner's Retry button, while the key was device-bound on the strength of it.
        // The pass records its own verdict on this store (`ownPhotoBackupStatus` +
        // `ownPhotoBackupUploadFailed`, which the Privacy & Data banner reads), so there is no
        // decision left for this seam — the value is consumed and deliberately not re-derived here.
        // A user-initiated pass routes through the Phase 2.1 migration wrapper (the banner's Retry
        // is one of the two seams that may heal + latch); the ambient pass stays id-set-only and
        // is never routed through the migrator (owner decision D3: no silent whole-library
        // decrypt) — its only migration role is feeding the foreign-write invalidation, which the
        // coordinator does internally.
        if userInitiated {
            #if DEBUG
            // Phase 3 gate readout: the in-flight mirror is raised BEFORE the await so the readout's
            // Fetch-manifests control disables for the whole pass rather than only after it lands.
            mirrorOwnPhotoBackupDebugState(passInFlight: true)
            #endif
            _ = await ownPhotoBackupCoordinator.synchronizeFullyVerified()
        } else {
            #if DEBUG
            // The ambient pass writes manifests too (it re-commits on a foreign-write invalidation),
            // so the readout's Fetch-manifests guard has to see it. Raising the mirror only at the
            // two user-initiated seams left `ownPhotoBackupPassInFlight` reading false for the whole
            // launch pass — the one a probe is most likely to race.
            mirrorOwnPhotoBackupDebugState(passInFlight: true)
            #endif
            _ = await ownPhotoBackupCoordinator.synchronize()
        }
        // Either shape can move the latch (a full pass by latching, any pass by observing a
        // foreign legacy write), so the observable is re-read rather than inferred.
        refreshSealedPhotoHashMigrationState()
    }

    /// Whether the own-photo escrow backup is on, and its last pass's outcome — observable so the
    /// Privacy & Data banner can surface a deferred/failed photo restore instead of swallowing it
    /// (WS-4). Nil until a pass has run in this session.
    private(set) var ownPhotoBackupStatus: SealedBackupRestoreOutcome?

    /// Whether the last own-photo pass's UPLOAD leg failed — observable for the same WS-4 reason,
    /// and separate from `ownPhotoBackupStatus` because that vocabulary is restore-phrased.
    ///
    /// A device that HAS photos never enters the restore branch, so without this an upload that
    /// reached nothing publishes `.nothingToRestore` (`needsAttention == false`) and the banner
    /// renders nothing at all — for the life of the install.
    private(set) var ownPhotoBackupUploadFailed = false

    /// Whether the last attempt to turn the own-photo backup ON failed — session state, like the
    /// statuses around it (bug confirmation 2026-10-15 §1).
    ///
    /// A failed enable leaves the switch OFF, so the launch pass and the photo pass Retry used to run
    /// both stop at the preference guard. Sharing `ownPhotoBackupUploadFailed` (the ENABLED route's
    /// failure) made the banner promise "We'll keep trying, or tap Retry" over a route that was off,
    /// and the Retry did nothing. With its own flag the banner names the failed enable, and Retry
    /// re-runs the enable the user already consented to (``retrySealedBackups()``).
    private(set) var ownPhotoBackupEnableFailed = false

    /// Records an own-photo backup pass's outcome (``OwnPhotoBackupContext``).
    func recordOwnPhotoBackupOutcome(_ outcome: SealedBackupRestoreOutcome) {
        ownPhotoBackupStatus = outcome
    }

    /// Records whether an attempt to turn the own-photo backup on succeeded. A failed one also drops
    /// the statuses its pass recorded — an upload failure, an unread count, a restore outcome: they
    /// describe a route that is off, and each invited a Retry its own pass could not run, so the
    /// enable-failed line speaks for the route instead.
    private func recordOwnPhotoBackupEnableAttempt(succeeded: Bool) {
        ownPhotoBackupEnableFailed = !succeeded
        guard !succeeded else { return }
        ownPhotoBackupStatus = nil
        recordOwnPhotoBackupUploadFailed(false)
        recordOwnPhotoBackupVerifiedUnreadable(0)
    }

    /// Privacy & Data's Retry (bug confirmation 2026-10-15 §1). After a failed photo-backup enable the
    /// switch is still off, so the photo pass ``restoreSealedBackupsIfNeeded(userInitiated:)`` runs
    /// would stop at its preference guard and the tap would do nothing: Retry runs the payload backups'
    /// retry, then re-runs the enable the user consented to.
    ///
    /// - Returns: the re-run enable's result when one ran — the caller persists the switch on `true`,
    ///   exactly as the toggle does — else nil.
    func retrySealedBackups() async -> Bool? {
        let switchOn = StoragePreferencesStore.currentPreferences().sealedBackupOwnPhotosEnabled
        guard ownPhotoBackupEnableFailed || ownPhotoBackupEnableUnfinished(switchOn: switchOn) else {
            await restoreSealedBackupsIfNeeded(userInitiated: true)
            return nil
        }
        await sealedBackupCoordinator.restoreSealedBackupsIfNeeded(userInitiated: true)
        // A Retry never answers the account question (`own-photo-backup#2`): under a different
        // account the bookkeeping resets and holds, and Privacy & Data asks "Back up" / "Turn off".
        guard !ownPhotoBackupCoordinator.holdsUploadsForAccountSwitch() else {
            ownPhotoBackupEnableFailed = false
            refreshSealedPhotoHashMigrationState()
            return nil
        }
        return await setOwnPhotoBackupEnabled(true)
    }

    /// Whether turning the own-photo backup on never finished: the switch is off, yet this install
    /// committed a corpus to iCloud (the upload ledger, kept until teardown) and no pass is running.
    /// Fernlet was closed mid-enable, or an enable failed after one corpus landed — both leave photos
    /// in iCloud under a switch that reads off. Unlike ``ownPhotoBackupEnableFailed`` it survives a
    /// relaunch, because the ledger does. State-map risk `own-photo-backup#1`; owner pick 2026-11-30:
    /// Privacy & data says so, and Retry finishes the enable the person agreed to
    /// (``retrySealedBackups()``).
    ///
    /// - Parameter switchOn: The photo backup switch as saved.
    func ownPhotoBackupEnableUnfinished(switchOn: Bool) -> Bool {
        !switchOn && !ownPhotoBackupCoordinator.isPassInFlight && ownPhotoBackupCoordinator.hasUploadedAnyCorpus
    }

    /// Records whether the own-photo backup's upload leg failed (``OwnPhotoBackupContext``).
    func recordOwnPhotoBackupUploadFailed(_ failed: Bool) {
        ownPhotoBackupUploadFailed = failed
    }

    /// How many photos the last FULL-verification own-photo pass could not read — observable for
    /// the same WS-4 reason as the two states above, and distinct from both: the manifest still
    /// committed (so `ownPhotoBackupUploadFailed` is rightly false), but these photos may be
    /// missing from the backup or stale in it. Session state, like its siblings — an ambient pass
    /// never overwrites it, because an ambient pass reads almost nothing and has no verdict.
    private(set) var ownPhotoBackupVerifiedUnreadable = 0

    /// Records the last full-verification pass's unreadable-photo count (``OwnPhotoBackupContext``).
    func recordOwnPhotoBackupVerifiedUnreadable(_ count: Int) {
        ownPhotoBackupVerifiedUnreadable = count
    }

    /// Whether the photo backup is holding its uploads because this iPhone is now signed in to a
    /// different iCloud account (state-map risk `own-photo-backup#2`, owner pick 2026-12-01). Read from
    /// the persisted hold at construction and after every photo pass, toggle and teardown, and told of
    /// every change by the coordinator; Privacy & Data asks "Back up your photos to this account?" while
    /// it is true.
    private(set) var ownPhotoBackupHeldForAccount = OwnPhotoAccountBinding().isHeld

    /// Records the account hold (``OwnPhotoBackupContext``).
    func recordOwnPhotoBackupAccountHold(_ held: Bool) {
        ownPhotoBackupHeldForAccount = held
    }

    /// The account-switch prompt's "Back up": the account signed in now is the one to back up to, so
    /// the hold lifts and a full pass runs — restore first, then upload (Retry's photo pass).
    func backUpOwnPhotosToCurrentAccount() async {
        ownPhotoBackupCoordinator.acceptCurrentAccount()
        FernletAuditLog.log("sealedPhoto.accountSwitched.backUp")
        #if DEBUG
        mirrorOwnPhotoBackupDebugState(passInFlight: true)
        #endif
        _ = await ownPhotoBackupCoordinator.synchronizeFullyVerified()
        refreshSealedPhotoHashMigrationState()
    }

    /// The account-switch prompt's "Turn off": drops this phone's photo-backup bookkeeping and the hold
    /// without deleting anything in either iCloud account. The caller saves the switch off.
    func turnOffOwnPhotoBackupAfterAccountSwitch() async {
        await ownPhotoBackupCoordinator.turnOffAfterAccountSwitch()
        recordOwnPhotoBackupUploadFailed(false)
        recordOwnPhotoBackupVerifiedUnreadable(0)
        ownPhotoBackupStatus = nil
        refreshSealedPhotoHashMigrationState()
    }

    /// Whether this device's sealed-photo-backup format check has latched (crypto-standardization
    /// Phase 2.1) — observable so Privacy & Data can render the pending nudge, following the
    /// `ownPhotoSweepComplete` pattern: initialized from the latch at construction and
    /// re-read after every seam that can move it, because the latch says what is true.
    private(set) var sealedPhotoHashMigrationComplete = SealedPhotoBackupMigrationLatch().isComplete

    /// Whether the last user-initiated full pass completed blocked ONLY by another device's
    /// carried-forward legacy entries — nothing wrong on this device, and nothing a Retry here can
    /// fix. Drives the differentiated Privacy & Data copy (no Retry invitation for a state Retry
    /// structurally cannot clear). Session state, like `ownPhotoBackupVerifiedUnreadable` —
    /// deliberately not persisted: one tap re-derives it.
    private(set) var sealedPhotoHashMigrationBlockedByOtherDevice = false

    /// Re-reads the Phase 2.1 latch and the coordinator's session verdict into the two
    /// observables. Called after every seam that can move them: a backup pass (either shape), the
    /// enable/disable toggle, the delete-all teardown (which resets the latch directly — without
    /// this seam the observable would stay true until relaunch), and escrow-key adoption.
    private func refreshSealedPhotoHashMigrationState() {
        sealedPhotoHashMigrationComplete = SealedPhotoBackupMigrationLatch().isComplete
        ownPhotoBackupHeldForAccount = ownPhotoBackupCoordinator.isHoldingUploadsForAccount
        sealedPhotoHashMigrationBlockedByOtherDevice =
            ownPhotoBackupCoordinator.lastFullPassBlockedOnlyByOtherDevices
        #if DEBUG
        mirrorOwnPhotoBackupDebugState(passInFlight: ownPhotoBackupCoordinator.debugPassInFlight)
        #endif
    }

    #if DEBUG
    /// The last FULL-verification pass's per-corpus format verdicts, mirrored off the coordinator
    /// (which is a `private lazy var`) for the Phase 3 gate readout.
    ///
    /// Rendered under an explicit label — **a by-product of a WRITING pass, not the gate.**
    /// `observedMinima` includes the pre-heal open AND the outgoing committed value, so a corpus that
    /// healed this pass legitimately carries a 1 there while its committed manifest reads 2. What the
    /// verdicts DO buy is `examined`: the three-way "never looked / examined-none / examined-with-minima"
    /// fact a live probe structurally cannot produce.
    private(set) var sealedPhotoLastFullPassVerdicts: [SealedPhotoCorpusFormatVerdict]?
    /// Whether an own-photo coordinator pass is in flight. Fetching manifests mid-pass returns a torn
    /// reading in which a corpus about to heal reads `minimum == 1` and renders as "not proven" —
    /// a false gate failure, which is why the readout's Fetch button disables on this.
    private(set) var ownPhotoBackupPassInFlight = false
    /// When the last full-verification pass finished, or nil for "none this process".
    private(set) var ownPhotoBackupLastFullPassCompletedAt: Date?

    /// Mirrors the coordinator's retained DEBUG state onto observed store state.
    private func mirrorOwnPhotoBackupDebugState(passInFlight: Bool) {
        ownPhotoBackupPassInFlight = passInFlight
        ownPhotoBackupLastFullPassCompletedAt = ownPhotoBackupCoordinator.lastFullPassCompletedAt
        sealedPhotoLastFullPassVerdicts = ownPhotoBackupCoordinator.lastFullPassVerdicts
    }
    #endif

    /// Turns the own-photo escrow backup on or off; returns whether it succeeded, so the caller only
    /// persists the preference on success. Delegates to `OwnPhotoBackupCoordinator`.
    ///
    /// Switching it ON can newly satisfy the step-5c binding gate (it is the sanctioned cross-device
    /// route), so the gate is re-evaluated here rather than left until the next launch — the photos
    /// are covered from the moment the first pass commits. Turning it OFF never un-binds: consent to
    /// device-binding is one-way, and a bound row whose backup was removed is still the custody the
    /// user asked for.
    ///
    /// The gate is asked with the pass's COMMIT PROOF, never with the preference. "The switch is on"
    /// is intent; "a manifest reached iCloud" is a route. Binding is irreversible, so it may only
    /// follow the second — see `OwnPhotoEscrowCommitLedger`.
    func setOwnPhotoBackupEnabled(_ enabled: Bool) async -> Bool {
        #if DEBUG
        // The enable flow runs a full-verification pass through the migration wrapper, so the Phase 3
        // readout's in-flight mirror is raised here for the same reason it is raised around Retry.
        if enabled { mirrorOwnPhotoBackupDebugState(passInFlight: true) }
        #endif
        let succeeded = await ownPhotoBackupCoordinator.setEnabled(enabled)
        // An enable that Delete everything stopped is neither a success nor a failure to report:
        // the wipe owns every status from here (state-map gap `own-photo-backup#0`).
        if enabled && deleteAllInProgress {
            FernletAuditLog.log("sealedPhoto.enableStoppedByWipe")
            return false
        }
        if enabled { recordOwnPhotoBackupEnableAttempt(succeeded: succeeded) }
        if succeeded && enabled {
            let outcome = OwnPhotoKeyBinder(
                escrowRouteCommitted: OwnPhotoEscrowCommitLedger().isCommitted
            ).bindIfEligible()
            recordOwnPhotoKeyBindingOutcome(outcome)
        }
        if succeeded && !enabled {
            // The route is gone, so a stale upload-failure banner would be reporting a problem the
            // user has just resolved by removing the thing that had it. The verification count goes
            // with it for the same reason: "tap Retry to verify again" over a backup that no longer
            // exists is a treadmill, not a status.
            recordOwnPhotoBackupUploadFailed(false)
            recordOwnPhotoBackupVerifiedUnreadable(0)
            ownPhotoBackupEnableFailed = false
        }
        // Enabling may have healed and latched (the enable pass runs through the migration
        // wrapper); disabling tears the route down, which resets the latch.
        refreshSealedPhotoHashMigrationState()
        return succeeded
    }

    /// Deletes every own-photo escrow record (all three corpora, bodies + manifests) and clears the
    /// photo generation namespace — the "delete everything" leg for the photo route
    /// (Docs/PrivacyWipeCoverage.md). Returns whether every corpus cleared.
    func deleteOwnPhotoEscrowBackups() async -> Bool {
        #if DEBUG
        // Teardown deletes the manifests a probe would read; the mirror covers it for the same
        // reason it covers the two pass seams.
        mirrorOwnPhotoBackupDebugState(passInFlight: true)
        #endif
        let allCleared = await ownPhotoBackupCoordinator.tearDownForDeleteAll()
        // Teardown resets the hash-migration latch directly (the delete-all funnel calls this
        // without passing through the toggle seam), so the observable must be re-read here or it
        // would stay true until relaunch.
        refreshSealedPhotoHashMigrationState()
        return allCleared
    }

    /// WS-3 user-confirmed conflict resolution: adopt the synced (other-device) escrow key and re-upload
    /// enabled backups. Delegates to `SealedBackupCoordinator`.
    func resolveSealedBackupEscrowConflict() async -> Bool {
        let adopted = await sealedBackupCoordinator.adoptSyncedEscrowAndReupload()
        if adopted {
            // The photo route seals under the same escrow key as the chunked route, so adoption
            // changes which manifest lineage this device opens — the hash-migration latch's
            // observed-minima proof was made against the OLD lineage and no longer holds.
            SealedPhotoBackupMigrationLatch().reset()
            FernletAuditLog.log("sealedPhoto.hashMigration.invalidatedByEscrowAdoption")
            refreshSealedPhotoHashMigrationState()
        }
        return adopted
    }

    /// Fetches/decrypts/writes a single sealed-backup payload into the local stores; returns whether
    /// records were restored. Delegates to `SealedBackupCoordinator`; kept as a wrapper for the
    /// restore tests.
    func restoreSealedBackup(payloadType: SealedBackupPayloadType) async -> Bool {
        await sealedBackupCoordinator.restoreSealedBackup(payloadType: payloadType)
    }

    /// Fetches/decrypts/writes a single sealed-backup payload AND records the rich outcome on the
    /// observable status so the UI can surface a non-silent, retryable result (WS-4). Delegates to
    /// `SealedBackupCoordinator`.
    func restoreSealedBackupOutcome(payloadType: SealedBackupPayloadType) async -> SealedBackupRestoreOutcome {
        await sealedBackupCoordinator.restoreSealedBackupOutcome(payloadType: payloadType)
    }

    /// The period backup's ambient merge restore (§9.10). Delegates to
    /// ``SealedBackupCoordinator/restorePeriodBackup(initiatedByUser:)``.
    func restorePeriodBackup() async -> SealedBackupRestoreOutcome {
        await sealedBackupCoordinator.restorePeriodBackup()
    }

    /// The journal backup's merge restore on its own (design 2026-09-30, §7) — an engine pass of the
    /// restore phase. Delegates to ``SealedBackupCoordinator/restoreJournalBackup(initiatedByUser:)``.
    func restoreJournalBackup() async -> SealedBackupRestoreOutcome {
        await sealedBackupCoordinator.restoreJournalBackup()
    }

    /// The intimate-log backup's merge restore on its own (design 2026-09-30, §8) — an engine pass of
    /// the restore phase. Delegates to ``SealedBackupCoordinator/restoreIntimacyBackup(initiatedByUser:)``.
    func restoreIntimacyBackup() async -> SealedBackupRestoreOutcome {
        await sealedBackupCoordinator.restoreIntimacyBackup()
    }

    /// Decodes a decrypted sealed-backup payload into the local stores, returning records written.
    /// Delegates to `SealedBackupCoordinator`; kept as a wrapper for the restore tests.
    @discardableResult
    func applyRestoredPayload(
        _ plaintext: Data,
        payloadType: SealedBackupPayloadType,
        cycleRecordStore: CycleRecordStore? = nil,
        journalRepository: JournalNarrativeRepository? = nil,
        intimacyStore: IntimacyLogStore? = nil
    ) throws -> Int {
        try sealedBackupCoordinator.applyRestoredPayload(
            plaintext,
            payloadType: payloadType,
            cycleRecordStore: cycleRecordStore,
            journalRepository: journalRepository,
            intimacyStore: intimacyStore
        )
    }

    /// Decodes the decrypted chunks of a sealed-backup payload into the local stores, returning records
    /// written. Delegates to `SealedBackupCoordinator`; kept as a wrapper for the restore tests.
    @discardableResult
    func applyRestoredChunks(
        _ chunks: [Data],
        payloadType: SealedBackupPayloadType,
        cycleRecordStore: CycleRecordStore? = nil,
        journalRepository: JournalNarrativeRepository? = nil,
        intimacyStore: IntimacyLogStore? = nil
    ) throws -> Int {
        try sealedBackupCoordinator.applyRestoredChunks(
            chunks,
            payloadType: payloadType,
            cycleRecordStore: cycleRecordStore,
            journalRepository: journalRepository,
            intimacyStore: intimacyStore
        )
    }

    func scoreBreakdown(for targetDay: FernletDay) -> ScoreBreakdown {
        diary.scoreBreakdown(for: targetDay)
    }

    func score(for targetDay: FernletDay) -> Double {
        diary.score(for: targetDay)
    }

    func dailyHealthScore(for dateKey: String, day targetDay: FernletDay) -> DailyHealthScore {
        diary.dailyHealthScore(for: dateKey, day: targetDay)
    }

    /// Adds a journal entry to `date` — the ONE journal-append path, for today and for past days
    /// alike. ``addJournal(text:tag:)`` and ``logQuickMood(_:)``'s new-entry branch both funnel
    /// through `appendJournalEntry(_:date:)` below.
    func addJournal(text: String, tag: FeelingTag, date: String) {
        appendJournalEntry(JournalEntry(text: text, tag: tag), date: date)
    }

    /// Seals `entry`, writes it into `date`'s journals, and runs the today-only side bookkeeping.
    ///
    /// The whole today-vs-past-date difference lives in `diary.mutateDay`, which is why this is one
    /// function and not two:
    /// - **today** — `mutateDay` mutates the live `day` in place and schedules ONE debounced snapshot
    ///   save, exactly what the old today-only overload's `batchSnapshotPersistence` did (that wrapper
    ///   is literally "run the closure, then `scheduleSnapshotSave()`"). Scheduling before rather than
    ///   after the `previousJournals`/`memories` updates is immaterial: the coordinator debounces and
    ///   calls `buildSnapshot()` at FIRE time, so the save serializes the final state either way.
    /// - **past date** — `mutateDay` routes to `mutatePastDay`, which loads that day's repository row,
    ///   applies the change, and writes it straight back through the `SanitizedDay` privacy barrier.
    ///   No snapshot save is scheduled because past days do not live in the aggregate snapshot at all,
    ///   and the write is synchronous rather than debounced. Collapsing the two paths onto
    ///   `batchSnapshotPersistence` would have written a past-day journal into TODAY's record.
    ///
    /// The `previousJournals` / `memories` bookkeeping is deliberately today-only. Both are
    /// today-scoped views (the "recent entries" strip and the memory pool feeding the companion), so
    /// back-dating an entry must not push it to the front of "recent" or mint a memory as if it had
    /// just been written. `MemoryNote.emotionOnly(for:)` additionally skips anything under 20
    /// characters, so a tag-only mood check-in never mints a memory even though it flows through here.
    private func appendJournalEntry(_ entry: JournalEntry, date: String) {
        assert(!date.isEmpty, "journal date required")
        // The decoy persists nothing (state-map gap 1): no seal, no day row, no memory.
        guard !duressSessionActive else { return appendDecoyJournalEntry(entry, date: date) }
        journalSealingCoordinator.seal(entry, dayKey: date)
        // R7: the narrative is already sealed above. If the past-day row write fails, the sealed
        // text exists with no journal skeleton pointing at it — log rather than lose it silently.
        if !diary.mutateDay(date: date, { $0.journals.append(entry) }) {
            FernletAuditLog.log("diary.pastDayWriteFailed",
                                context: ["op": "journalAppend", "dayKey": date])
        }
        diary.rescoreSavedDay(for: date)
        guard date == todayKey else { return }
        previousJournals.insert(entry, at: 0)
        previousJournals = Array(previousJournals.prefix(30))
        rememberJournalEntry(entry)
        saveTodaysJournalSkeletonNow()
    }

    /// Writes today's day row at once rather than on the one-second debounce, so the sealed words
    /// `appendJournalEntry` just wrote always have the skeleton that points at them (state-map risk
    /// `journal-entry-custody#1`, 2026-12-01). The narrative row is sealed and never exported, so a
    /// process killed inside the debounce used to keep words nothing would ever read back. A past
    /// date needs no flush: `mutatePastDay` writes its row synchronously.
    private func saveTodaysJournalSkeletonNow() {
        guard !snapshotSaveCoordinator.flushPending() else { return }
        FernletAuditLog.log("journal.skeletonSaveFailed")
    }

    /// Core Memory's journal capture — owner decision 2026-09-23: a journal entry is SUMMARIZED into
    /// Core Memory, never copied, and with AI off only its emotion is kept.
    ///
    /// Core Memory rides the aggregate blob, which CloudKit mirrors when sync is on, so this is the
    /// one place journal words could still have reached iCloud. The memory is therefore minted
    /// EMOTION-ONLY, synchronously — the entry's `FeelingTag` token as its category, no text — and
    /// `requestJournalMemorySummary` may later upgrade it with an on-device summary. AI off,
    /// unavailable, over budget, failed, filtered, or the app dying first: the emotion-only memory
    /// is the whole memory.
    ///
    /// G9-3: with "Let Fernlet remember" off nothing is captured, not even the emotion. The 300 cap
    /// drops memories nobody edited first (`MemoryNote.capped`).
    private func rememberJournalEntry(_ entry: JournalEntry) {
        guard settings.memoryExtractionEnabled, let memory = MemoryNote.emotionOnly(for: entry) else { return }
        memories.append(memory)
        memories = MemoryNote.capped(memories)
        requestJournalMemorySummary(memoryID: memory.id, entryText: entry.text)
    }

    /// Asks the summarizer for an on-device summary of the entry just remembered, then hands the
    /// reply to `applyJournalMemorySummary`.
    ///
    /// AI off is filtered here (G1), so with the helper off no payload is ever built and no task is
    /// spawned. The gate the summarizer dispatches through stays the authority for every other
    /// fallback — resting, sleepy (this is ambient memory work), and an incapable device. The entry
    /// text crosses as a typed `JournalSummaryPayload` value, never a store handle (the S3 wall).
    private func requestJournalMemorySummary(memoryID: UUID, entryText: String) {
        guard settings.aiStatus != .off else { return }
        // The memory line is read by the person: written in the app's language, with their term of
        // address for a language that genders words about them (localization plan §5.1).
        let payload = JournalSummaryPayload(
            entryText: entryText,
            promptLanguage: AIPromptLanguage.forApp(addressing: effectiveUserProfile.sex.termOfAddress)
        )
        guard !payload.entryText.isEmpty else { return }
        let gate = aiGate
        let summarizer = journalMemorySummarizer
        journalMemorySummaryTask?.cancel()
        journalMemorySummaryTask = Task { [weak self] in
            // Superseded before it ever ran: don't spend a budgeted call on a reply nobody will keep.
            guard !Task.isCancelled else { return }
            let candidate = await summarizer.summarize(payload, gate: gate)
            guard !Task.isCancelled else { return }
            self?.applyJournalMemorySummary(candidate, memoryID: memoryID, entryText: entryText)
        }
    }

    /// Gives an emotion-only journal memory its summary — only when every condition still holds at
    /// the moment of writing: AI is still on, the reply passes `JournalMemorySummaryPolicy` against
    /// the FULL entry (whatever the summarizer checked), and the memory still exists with no text of
    /// its own. It only ever UPDATES a memory by id, never appends — so a memory the user deleted, or
    /// one a delete-all wiped, cannot come back, and words the user typed in the editor are never
    /// overwritten.
    private func applyJournalMemorySummary(_ candidate: String?, memoryID: UUID, entryText: String) {
        // G9-3: never with "Let Fernlet remember" off, and never over a memory the person edited.
        guard settings.aiStatus != .off, settings.memoryExtractionEnabled, let candidate,
              let summary = JournalMemorySummaryPolicy.accepted(candidate, entryText: entryText),
              let index = memories.firstIndex(where: { $0.id == memoryID }),
              memories[index].text.isEmpty, !memories[index].userEdited
        else { return }
        memories[index].text = summary
        scheduleSnapshotSave()
    }

    func updateJournal(_ entry: JournalEntry, text: String, tag: FeelingTag, date: String) {
        assert(!date.isEmpty, "journal date required")
        // A decoy edit reaches only the decoy's own entries — never a re-seal over the real one.
        guard !duressSessionActive else { return updateDecoyJournal(entry, text: text, tag: tag, date: date) }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var updatedEntry = entry
        updatedEntry.text = trimmed
        updatedEntry.tag = tag
        // Gaining real text turns a tag-only check-in into a genuine journal entry — drop the
        // quick-mood marker so it seals + labels like any written entry (and can't be retagged
        // in place by `logQuickMood`).
        updatedEntry.isQuickMood = false

        if journalSealingCoordinator.isSealed(entry.id) {
            journalSealingCoordinator.updateSealedNarrative(for: entry, text: trimmed, tag: tag, dayKey: date)
        } else {
            // The entry has no sealed narrative — a tag-only mood check-in gaining its first text
            // (empty entries are deliberately never sealed), or an entry whose original seal failed.
            // Seal it fresh so the new text is stripped from the synced blob like any other journal;
            // without this the update would leave plaintext in the (iCloud-synced) days blob.
            journalSealingCoordinator.seal(updatedEntry, dayKey: date)
        }

        batchSnapshotPersistence {
            let written = diary.mutateDay(date: date) { targetDay in
                guard let index = targetDay.journals.firstIndex(where: { $0.id == entry.id }) else { return }
                targetDay.journals[index] = updatedEntry
            }
            if !written {
                FernletAuditLog.log("diary.pastDayWriteFailed",
                                    context: ["op": "journalUpdate", "dayKey": date])
            }
            diary.rescoreSavedDay(for: date)
            if let index = previousJournals.firstIndex(where: { $0.id == entry.id }) {
                previousJournals[index] = updatedEntry
            }
        }
    }

    func deleteJournal(_ entry: JournalEntry, date: String) {
        assert(!date.isEmpty, "journal date required")
        // A decoy delete reaches only the decoy's own entries; the decoy deletes nothing real.
        guard !duressSessionActive else { return deleteDecoyJournal(entry, date: date) }
        journalSealingCoordinator.deleteSealed(id: entry.id)
        batchSnapshotPersistence {
            if !diary.mutateDay(date: date, { $0.journals.removeAll { $0.id == entry.id } }) {
                FernletAuditLog.log("diary.pastDayWriteFailed",
                                    context: ["op": "journalDelete", "dayKey": date])
            }
            diary.rescoreSavedDay(for: date)
            previousJournals.removeAll { $0.id == entry.id }
        }
    }

    func setSleep(hours: Double?, quality: SleepQuality, note: String, date: String) {
        diary.setSleep(hours: hours, quality: quality, note: note, date: date)
    }

    func setBottleCount(_ count: Int, date: String) {
        diary.setBottleCount(count, date: date)
    }

    func setHygiene(_ hygiene: Set<HygieneItem>, date: String) {
        diary.setHygiene(hygiene, date: date)
    }

    func setPersonalCareTaskIDs(_ ids: Set<String>, date: String) {
        diary.setPersonalCareTaskIDs(ids, date: date)
    }

    func replaceGoals(_ newGoals: [FitnessGoal]) {
        diary.replaceGoals(newGoals)
    }

    // MARK: - Workout profile, locations & suggestions

    // Each of these can change what today's committed plan was built for — the limits, the active
    // space, what the space owns — so each ends by bringing the plan up to date (e4,
    // `FernletStore+GuidedPlanLifetime.swift`). Hidden exercises go through the `settings` setter.

    func setWorkoutProfile(_ profile: WorkoutProfile) {
        diary.setWorkoutProfile(profile)
        refreshTodaysGuidedPlanForChanges()
    }

    func upsertWorkoutLocation(_ location: WorkoutLocation, makeActive: Bool = false) {
        diary.upsertWorkoutLocation(location, makeActive: makeActive)
        refreshTodaysGuidedPlanForChanges()
    }

    func deleteWorkoutLocation(_ id: UUID) {
        diary.deleteWorkoutLocation(id)
        householdGymPlacesWereRemoved([id])
        // World build: the space's place on the map goes with it.
        forgetWorkoutSpacePin(id)
        refreshTodaysGuidedPlanForChanges()
    }

    func setActiveWorkoutLocation(_ id: UUID) {
        diary.setActiveWorkoutLocation(id)
        refreshTodaysGuidedPlanForChanges()
    }

    func setWorkoutLocations(_ locations: [WorkoutLocation], activeID: UUID?) {
        let before = Set(settings.workoutLocations.map(\.id))
        diary.setWorkoutLocations(locations, activeID: activeID)
        householdGymPlacesWereRemoved(before.subtracting(settings.workoutLocations.map(\.id)))
        refreshTodaysGuidedPlanForChanges()
    }

    func setSelectedSplit(_ id: String?) {
        diary.setSelectedSplit(id)
    }

    /// Saves Workout setup's session length and stretch switches (`WorkoutSessionOptions`).
    func setWorkoutSessionOptions(_ options: WorkoutSessionOptions) {
        diary.setWorkoutSessionOptions(options)
    }

    /// How consistently the user has trained over the last 4 weeks — a recommendation input.
    func workoutConsistency() -> WorkoutConsistency {
        workoutPlanningService.workoutConsistency()
    }

    /// Splits ranked for this user (goal + activity level + consistency + preferred days).
    func recommendedSplits() -> [TrainingSplit] {
        workoutPlanningService.recommendedSplits()
    }

    /// The user's chosen split, or the top recommendation when on auto.
    func activeWorkoutSplit() -> TrainingSplit {
        workoutPlanningService.activeWorkoutSplit()
    }

    /// Builds today's session(s) from the active split, rotating by weekday so the program is
    /// consistent week to week. Equipment + injuries are applied deterministically by the engine,
    /// and reps/sets reflect logged progression.
    ///
    /// On a rest day (``needsRestToday`` — today marked unwell) the split is not consulted at all:
    /// the plan is ``WorkoutPlanningService/restDayPlan(locationName:limits:)``, one gentle un-guided
    /// movement line the user can take or leave, so neither the preview nor a committed plan can put
    /// strength work in front of someone who said they are unwell.
    ///
    /// `sessionLength` is the plan sheet's one-day length; nil uses Workout setup's. `kind` is the
    /// sheet's "What kind?" (`WorkoutKindChoice`); anything but `.plan` is a one-off the rotation waits for.
    func workoutDayPlan(
        intensity: WorkoutIntensity, context: String, sessionLength: WorkoutSessionLength? = nil,
        kind: WorkoutKindChoice = .plan, location: WorkoutLocation? = nil
    ) -> WorkoutProgram.DayPlan {
        if needsRestToday {
            return WorkoutPlanningService.restDayPlan(locationName: settings.activeWorkoutLocation.name,
                                                      limits: settings.workoutProfile.injuryLimits)
        }
        return workoutPlanningService.workoutDayPlan(intensity: intensity, context: context, sessionLength: sessionLength,
                                                     kind: kind, location: location)
    }

    /// Records that catalog exercises were completed, advancing their week-to-week progression.
    func recordCompletedExercises(_ names: [String]) {
        diary.recordCompletedExercises(names)
    }

    /// Applies a natural-language adjustment to a generated day plan using on-device Foundation
    /// Models, constrained to the equipment/injury-filtered catalog, and says what happened: the
    /// adjusted plan, or why nothing changed (``WorkoutAdjustmentOutcome``).
    func adjustWorkoutDayPlan(_ plan: WorkoutProgram.DayPlan, request: String) async -> WorkoutAdjustmentOutcome {
        await workoutPlanningService.adjustWorkoutDayPlan(plan, request: request)
    }

    /// A session of today's plan edited in the plan editor, through the one finishing pass every
    /// plan goes through (``WorkoutPlanningService/finishedSession(_:previous:)``).
    func finishedGuidedSession(
        _ edited: WorkoutProgram.SessionSuggestion, previous: WorkoutProgram.SessionSuggestion
    ) -> WorkoutProgram.SessionSuggestion {
        workoutPlanningService.finishedSession(edited, previous: previous)
    }

    // MARK: Guided workout — today's plan (kept on this device for the day; never synced)

    /// Today's committed guided-workout plan, shared by the Move-root "Start today's workout" card and
    /// the Suggest sheet. The domain mints a *fresh* `SessionSuggestion.id` on every generation, so a
    /// completed-id set is only meaningful against one plan instance — sharing that instance (not just
    /// the id set) is what lets a session guided to completion from either entry point be excluded from
    /// re-running and "Mark done" in both. Kept on this device until the day ends (e7: `guidedPlanFile`,
    /// never in the synced snapshot), so iOS closing the app loses nothing; a new day discards it. Kept
    /// observable so both surfaces re-render the moment it's committed or replaced.
    ///
    /// This and the four values below are internal, not private, for the plan's lifetime rules in
    /// `FernletStore+GuidedPlanLifetime.swift` (rebuild, restore, wipe). Nothing else writes them.
    var guidedPlanStorage: WorkoutProgram.DayPlan?
    /// The day `guidedPlanStorage` was generated for; a rollover makes the cached plan stale.
    @ObservationIgnored var guidedPlanDayKey: String?
    /// What today's plan was built with and what has happened to it since (``GuidedPlanMemo``): the
    /// rebuild's inputs, the sessions changed by hand or AI, and the "Updated for Home" line.
    /// Observable for that line.
    var guidedPlanMemo = GuidedPlanMemo()
    /// Today's plan file (e7, `GuidedPlanFile.swift`). Nil keeps the plan in memory only, which is
    /// what every store but the launch path's gets (`FernletStore.load` hands in the production
    /// file); a test that wants the file sets one in its own directory.
    @ObservationIgnored var guidedPlanFile: GuidedPlanFile?
    /// Where that file stands: read yet, and whether a write is owed (``GuidedPlanDiskState``).
    @ObservationIgnored var guidedPlanDisk = GuidedPlanDiskState()
    /// The intensity `guidedPlanStorage` was committed with. Recorded so EVERY logging site for the
    /// committed plan (the Move-root card's guided runner, the Suggest sheet's "Mark done", and the
    /// Suggest sheet's own guided runner) logs the intensity the plan was actually *built* with, rather
    /// than re-deriving from readiness at tap time — which drifts across the day, so a plan committed at
    /// `.hard` could be logged as `.moderate`/`.light`. Session-scoped like the plan; reads through as
    /// nil after a rollover.
    @ObservationIgnored var committedGuidedIntensityStorage: WorkoutIntensity?

    /// Sessions already logged today through the guided runner *or* the retroactive "Mark done" path —
    /// both mean "this session's workout is now logged; don't log it again." Cleared when a fresh plan
    /// is committed (a new day). Observable so a completion updates the card and the sheet at once.
    var guidedCompletedSessionIDs: Set<UUID> = []

    /// The committed plan iff it belongs to today; a day rollover reads through as nil.
    var currentGuidedWorkoutPlan: WorkoutProgram.DayPlan? {
        guidedPlanDayKey == todayKey ? guidedPlanStorage : nil
    }

    /// The intensity today's committed plan was built with, iff the plan belongs to today. Every site
    /// that logs a session of the committed plan reads this so the logged intensity matches the plan.
    var committedGuidedIntensity: WorkoutIntensity? {
        guidedPlanDayKey == todayKey ? committedGuidedIntensityStorage : nil
    }

    /// Names of GUIDED-logged workouts already in today's record. The reconciliation seam behind the
    /// guided card: a guided session's workout is logged with its `suggestion.name` AND tagged
    /// `loggedFromGuidedSession`, so a guided session whose name is present here counts as done — even
    /// after a routine relaunch minted the plan with fresh session ids and started
    /// `guidedCompletedSessionIDs` empty. Only tagged rows count: a manual Log-sheet entry or a planned
    /// completion that happens to share a guided session's name ("Legs", "Push") must NOT make the
    /// guided flow claim itself done or refuse a rework. A guided run of a planned workout is tagged
    /// too, but it is matched by its plan's id, never by name (`Workout.isPlanRun`), so it is left
    /// out here. The guided log itself carries the tag, so the relaunch double-log protection still
    /// holds. Observable via `day`.
    var loggedGuidedWorkoutNamesToday: Set<String> {
        Set(day.workouts.filter { $0.loggedFromGuidedSession == true && !$0.isPlanRun }.map(\.name))
    }

    /// Maps the derived intensity-readiness signal to a recommended workout intensity, if present.
    /// Shared by the card (to pick a start intensity) and the Suggest sheet (its readiness note).
    ///
    /// `"needs rest"` (today marked unwell — spec §6a) maps to the gentlest intensity, never to nil:
    /// the Move root commits `recommendedWorkoutIntensity() ?? .moderate`, so nil on a rest day would
    /// build a moderate session. Surfaces that should say "rest" rather than "light" read
    /// ``needsRestToday``.
    func recommendedWorkoutIntensity() -> WorkoutIntensity? {
        guard let r = derivedSignals.first(where: { $0.signalName == "intensityReadiness" }) else { return nil }
        switch r.value {
        case "ready for hard": return .hard
        case "ready for light": return .light
        case "ready for moderate": return .moderate
        case "needs rest": return .light
        default: return nil
        }
    }

    /// Whether today's readiness is `"needs rest"` — spec §6a: marking today unwell always forces it.
    ///
    /// The one switch the rest-day surfaces turn on: Home's ambient line, the Move root card's copy,
    /// the Suggest sheet's light-only chips and rest line, and the gentle rest plan
    /// ``workoutDayPlan(intensity:context:sessionLength:kind:)`` builds instead of the split's session. Read from the
    /// signal rather than from ``isSick(on:)`` so every surface agrees with the Trends row and the AI
    /// context about what today's readiness IS; ``setSick(_:on:)`` rebuilds the signal at once.
    var needsRestToday: Bool {
        derivedSignals.first(where: { $0.signalName == "intensityReadiness" })?.value == "needs rest"
    }

    /// Generates today's plan *without committing it* — for the Move-root card to read availability
    /// (guidable vs rest / cardio-only) before the user commits to anything. Plan *content* is
    /// deterministic, so this yields the same availability the committed plan will have; only the
    /// ephemeral session UUIDs differ, which is why the card must re-resolve against the committed
    /// plan on tap rather than trusting a preview's id.
    func previewTodaysGuidedWorkoutPlan(intensity: WorkoutIntensity) -> WorkoutProgram.DayPlan {
        currentGuidedWorkoutPlan ?? workoutDayPlan(intensity: intensity, context: "")
    }

    /// Commits today's plan (generating it once if today has none yet) and returns it — used when the
    /// user actually starts, from the card or from the Suggest sheet's "Suggest" button. A same-day
    /// call reuses the committed instance so its session IDs and any completions survive; only a new
    /// day (re)generates and clears the completed-session set. `sessionLength` is the Suggest sheet's
    /// one-day length (nil: Workout setup's); like `context`, it shapes only the plan it builds, and
    /// so does `kind`, the sheet's "What kind?" (`WorkoutKindChoice`), remembered with today's plan only.
    ///
    /// The committed instance is first brought up to date (e4): a plan kept from before the app was
    /// closed is read back, and sessions not yet started are rebuilt when the space, the limits or
    /// the hidden exercises changed since it was built — so the plan handed back is never one for
    /// another space.
    @discardableResult
    func commitTodaysGuidedWorkoutPlan(
        intensity: WorkoutIntensity, context: String = "", sessionLength: WorkoutSessionLength? = nil,
        kind: WorkoutKindChoice = .plan
    ) -> WorkoutProgram.DayPlan {
        restoreTodaysGuidedPlanIfNeeded()
        refreshTodaysGuidedPlanForChanges()
        if let plan = currentGuidedWorkoutPlan { return plan }
        let plan = workoutDayPlan(intensity: intensity, context: context, sessionLength: sessionLength, kind: kind)
        guidedPlanStorage = plan
        guidedPlanDayKey = todayKey
        committedGuidedIntensityStorage = intensity
        guidedCompletedSessionIDs = []
        // A freshly generated plan is not yet approved — the user reviews it in the Suggest sheet and
        // taps "Approve workout" (or starts it) to surface the Move-root card.
        guidedPlanApprovedDayKey = nil
        noteGuidedPlanBuilt(context: context, sessionLength: sessionLength, kind: kind)
        persistTodaysGuidedPlan()
        return plan
    }

    /// Whether today's committed plan can still be reworked back into the configurator. True only while
    /// NOTHING of it has been logged — none of its sessions in the in-memory completed set, nor (after a
    /// relaunch) as a matching workout already in today's day record. Once anything is logged the plan
    /// is pinned, because reworking it would orphan a logged session's place in the plan. Checked per
    /// session, so a planned workout's run (whose session is not one of the plan's) never pins it.
    var canReworkTodaysGuidedPlan: Bool {
        guard let plan = currentGuidedWorkoutPlan else { return false }
        let logged = loggedGuidedWorkoutNamesToday
        return !plan.sessions.contains {
            guidedCompletedSessionIDs.contains($0.id) || logged.contains($0.suggestion.name)
        }
    }

    /// Clears today's committed guided plan so the Suggest sheet falls back to its configurator
    /// (intensity chips, context, and the "Equipment & limits" entry). Refuses — returns false, changes
    /// nothing — once any session has been completed or logged, so a rework can never orphan an
    /// already-counted session. This restores pre-refactor reachability: a plan committed by an
    /// exploratory tap is no longer an irreversible same-day pin.
    func reworkTodaysGuidedPlan() -> Bool {
        guard canReworkTodaysGuidedPlan else { return false }
        guidedPlanStorage = nil
        guidedPlanDayKey = nil
        committedGuidedIntensityStorage = nil
        guidedCompletedSessionIDs = []
        guidedPlanApprovedDayKey = nil
        guidedPlanMemo = GuidedPlanMemo()
        persistTodaysGuidedPlan()
        return true
    }

    /// Replaces today's committed plan in place with an AI-adjusted version (an adjustment keeps each
    /// `SessionSuggestion.id`, so completions stay valid — do NOT clear them here). Guarded twice:
    /// (1) the plan must still belong to today, so an adjustment resolving *after* a day rollover can't
    /// resurrect yesterday's plan as today's; and (2) the currently committed plan must still be the
    /// SAME plan the adjustment started from, identified by `baseSessionIDs` — the base plan's
    /// session-id set, which an adjustment preserves but a rework-and-recommit replaces with fresh ids.
    /// Without (2) an adjustment kicked off against P1 could clobber a P2 the user reworked-and-committed
    /// while it was in flight (wrong content, wrong ids, wrong intensity).
    func replaceGuidedWorkoutPlan(_ plan: WorkoutProgram.DayPlan, replacing baseSessionIDs: Set<UUID>) {
        guard guidedPlanDayKey == todayKey else { return }
        guard let current = guidedPlanStorage,
              Set(current.sessions.map(\.id)) == baseSessionIDs else { return }
        // A session that keeps its id and comes back changed is the person's own adjustment now.
        noteGuidedSessionsChanged(from: current, to: plan)
        guidedPlanStorage = plan
        persistTodaysGuidedPlan()
    }

    /// Logs a session of the committed guided plan as done from the guided RUNNER — the Move-root card's
    /// runner or the Suggest sheet's in-flow runner. The completion belongs to the day (and the
    /// intensity) the plan was COMMITTED with, not "today": a rest between sets can cross local midnight
    /// while the runner sheet is open, and filing under the rolled-over day would (a) land the workout on
    /// the wrong day at a re-derived `.moderate`, and (b) leave the weekday-aliased next-day session
    /// reading `.allComplete` all day. So it anchors to `guidedPlanDayKey`/`committedGuidedIntensityStorage`
    /// (read directly, NOT through the today-gated `committedGuidedIntensity`), tags the row so name
    /// reconciliation only matches the guided flow's own logs, advances progression, and records the
    /// completion. The retroactive "Mark done" path stays today-anchored (it's only reachable while the
    /// plan is today's) and logs inline.
    func completeGuidedRunnerSession(_ session: WorkoutProgram.SessionSuggestion) {
        let dayKey = guidedPlanDayKey ?? todayKey
        let intensity = committedGuidedIntensityStorage ?? .moderate
        var workout = session.workout(intensity: intensity, loggedFromGuidedSession: true)
        // When the completion lands on an earlier day than today (a midnight-crossing rest), anchor its
        // timestamps to that day (noon) too, so they match the day bucket it's filed under — the same
        // back-dating `completePlannedWorkout` uses for a past-dated completion.
        if dayKey != todayKey,
           let targetDate = FernletDate.date(fromDayKey: dayKey),
           let completedAt = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: targetDate) {
            workout.completedAt = completedAt
            workout.loggedAt = completedAt
        }
        addWorkout(workout, date: dayKey)
        recordCompletedExercises(session.catalogExerciseNames)
        markGuidedSessionCompleted(session.id)
    }

    /// Records that a session's workout was logged today (guided runner or "Mark done"), excluding it
    /// from any further guided run or logging in either surface.
    func markGuidedSessionCompleted(_ id: UUID) {
        guidedCompletedSessionIDs.insert(id)
        persistTodaysGuidedPlan()
    }

    // MARK: Guided workout — approval gate (the Move-root "Today's workout" card)

    /// The day today's committed plan was APPROVED for. Distinct from "committed": tapping Suggest
    /// commits a plan so the sheet can show/edit/run it, but the Move-root "Today's workout" card only
    /// appears once the user explicitly approves it (or starts it) — so a plan the user generated to
    /// look at, then closed, doesn't silently become "today's workout". Observable so the card shows
    /// the moment approval lands; a rollover reads through as unapproved.
    var guidedPlanApprovedDayKey: String?

    /// Whether today's committed plan has been approved (or started) — the card's visibility gate.
    var isTodaysGuidedPlanApproved: Bool {
        guidedPlanApprovedDayKey == todayKey && currentGuidedWorkoutPlan != nil
    }

    /// Approve today's committed plan so the Move-root card surfaces it. Committing first (if needed)
    /// is the caller's job; this only flips the approval gate.
    func approveTodaysGuidedPlan() {
        guard currentGuidedWorkoutPlan != nil else { return }
        guidedPlanApprovedDayKey = todayKey
        persistTodaysGuidedPlan()
    }

    /// Replace one session of today's committed plan with an edited version from the in-app editor,
    /// preserving its `SessionSuggestion.id` so completions/dedup stay valid. Allowed only while nothing
    /// of the plan is logged (same guard as rework) — editing after a session started would orphan a
    /// logged place in the plan. Returns false (changing nothing) otherwise.
    func updateGuidedSession(_ updated: WorkoutProgram.SessionSuggestion) -> Bool {
        guard var plan = currentGuidedWorkoutPlan, canReworkTodaysGuidedPlan,
              let index = plan.sessions.firstIndex(where: { $0.id == updated.id }) else { return false }
        plan.sessions[index] = updated
        guidedPlanStorage = plan
        guidedPlanMemo.editedSessionIDs.insert(updated.id)
        persistTodaysGuidedPlan()
        return true
    }

    // MARK: Guided workout — the active run (mirrored to the app group for the Live Activity buttons)

    /// The in-progress guided run, or nil when none is active. Mirrored into the app-group container
    /// (`guidedRunStateStore`) so the interactive Live Activity buttons ("Done set" / "Skip rest")
    /// can advance it from the Lock Screen — even after the app is suspended or terminated. Observable
    /// so the guided sheet and card reflect every transition, whether it came from the in-app buttons
    /// or the Lock Screen. Session-scoped; never part of the synced blob.
    ///
    /// Every assignment — an in-app move, a Lock Screen intent's reconcile, a finish, an abandon, the
    /// wipe — re-arms the run's haptic, sound and background cues, so they always describe the run as
    /// it is now and stop the moment it ends (`GuidedRunCues.swift`).
    private(set) var guidedRunState: GuidedWorkoutRunState? = nil {
        didSet {
            // A run the watch carries is cued, and its heart rate read, there; this iPhone records no route for it.
            let carriedHere = isGuidedRunOnWatch ? nil : guidedRunState
            guidedRunCues.runChanged(to: carriedHere)
            guidedZones.runChanged(to: carriedHere)
            guidedRestAlerts.runChanged(to: carriedHere)
            guidedOutdoor.runChanged(to: carriedHere)
            // Another run, a finished one, or none: what the card showed of the last one's distance is forgotten.
            if oldValue?.sessionID != guidedRunState?.sessionID || guidedRunState?.isDone == true { guidedOutdoorCard.sent(nil) }
            if oldValue?.sessionID != guidedRunState?.sessionID || oldValue?.isDone != guidedRunState?.isDone { guidedPlanChangedForHouseholdGym() }
        }
    }
    /// The guided runner's cue director: rest-end and hold-end haptics and sounds in the app, and the
    /// pending cue notification for a phone in the background. Internal and settable so the runner
    /// sheet can report its taps and a test can inject a recording director.
    ///
    /// The background cue's body describes the user ("when you're ready"), so it is scheduled with
    /// the effective profile's term of address, read at each schedule so a Sex answer changed
    /// mid-run reaches the next cue.
    ///
    /// At a rest's end it asks ``guidedRestAlerts`` whether a workout session keeps the app running, and
    /// then posts the card's alert through ``postGuidedRestEnd(_:_:)`` (roadmap N118).
    @ObservationIgnored lazy var guidedRunCues: GuidedRunCueDirector = GuidedRunCueDirector(
        scheduleBackground: { [weak self] cues, sound in
            // The store owns this director, so it outlives every schedule; the fallback is unreachable
            // and reads as an unanswered profile would.
            let address = self?.effectiveUserProfile.sex.termOfAddress ?? .masculine
            await NotificationService.replaceWorkoutCues(cues, soundFileName: sound, addressing: address)
        },
        restAlertCovers: { [weak self] in self?.guidedRestAlerts.isCovering ?? false },
        postRestEnd: { [weak self] run, card in self?.postGuidedRestEnd(run, card) }
    )
    /// The iPhone's one workout session for a guided workout, in the HealthKit gateway: the zone director
    /// reads heart rate from it and the rest alert keeps the app running with it, each under its own claim.
    /// Nothing touches HealthKit until one of them starts it.
    @ObservationIgnored lazy var guidedWorkoutSession = HealthKitLiveHeartRateSource()
    /// Keeps Fernlet running through a guided workout so the workout card can alert at a rest's end
    /// (`GuidedRestAlerts.swift`, roadmap N118). Internal and settable so a test can inject a fake session.
    @ObservationIgnored lazy var guidedRestAlerts: GuidedRestAlertDirector = GuidedRestAlertDirector(
        source: guidedWorkoutSession,
        sharingAllowed: { [weak self] in self?.isWorkoutHealthSharingEnabled ?? false },
        coverChanged: { [weak self] in self?.guidedRunCues.restEndCoverChanged() }
    )
    /// A guided workout's heart rate (`GuidedZones.swift`): the live session on a cardio segment or a lift, the
    /// reading the runner card draws on cardio, the opt-in zone nudge, and the Live Activity's reading. Internal and
    /// settable so a test can inject a director over a fake heart-rate source.
    @ObservationIgnored lazy var guidedZones: GuidedZoneDirector = GuidedZoneDirector(
        source: guidedWorkoutSession,
        sharingAllowed: { [weak self] in self?.isWorkoutHealthSharingEnabled ?? false },
        zones: { [weak self] in self?.heartRateZones() },
        recordEvidence: { [weak self] in self?.keepHeartRateEvidence($0) },
        isDecoy: { [weak self] in self?.duressSessionActive ?? false },
        noteHotLifts: { [weak self] lifts in self?.editGuidedRun { $0.noteHotLifts(lifts) } },
        publish: { [weak self] in self?.publishGuidedZone() }
    )
    /// A guided run outdoors (`GuidedOutdoorRun.swift`): its claim on location, its line and its metres. Internal and
    /// settable so a test can inject a director over its own clock.
    @ObservationIgnored lazy var guidedOutdoor = GuidedOutdoorDirector(
        recorder: guidedOutdoorRecorder, seams: guidedOutdoorSeams())
    /// Paces the workout card's distance and climb outdoors (`GuidedOutdoorCard.swift`). In memory only. Internal and
    /// settable so a test can inject one over its own clock.
    @ObservationIgnored var guidedOutdoorCard = GuidedOutdoorCardPacer()
    /// The finish screen's higher-maximum card (`FernletStore+MaxHeartRate.swift`). In memory only.
    var maxHeartRateNotice: MaxHeartRateNotice?
    /// A cardio workout the Apple Watch carried, newly logged, whose higher maximum Move still has to look for
    /// (watch plan step 9, D): the look raises it together with Move's card, so it waits for Move. In memory only: a
    /// relaunch before then leaves the evidence kept and raises nothing.
    var watchRunForMaxCheck: GuidedWorkoutRunState?
    /// On THIS store's app-group root. `resetAll` clears this file and `GuidedWorkoutRunStoreTests`
    /// reads it, so the process-wide container was a live cross-suite race, not a latent one.
    @ObservationIgnored private lazy var guidedRunStateStore =
        GuidedWorkoutRunStateStore(directory: appGroupDirectory)
    /// The line to the Apple Watch (`FernletStore+Watch.swift`).
    @ObservationIgnored lazy var watchLink = WatchPhoneLink(directory: appGroupDirectory)
    /// Cuts the piece of the map the Apple Watch asks for (`FernletStore+WatchMap.swift`), made at the first ask.
    @ObservationIgnored private(set) lazy var watchMap: WatchMapAnswerer = {
        watchMapStarted = true
        return WatchMapAnswerer()
    }()
    @ObservationIgnored private(set) var watchMapStarted = false
    /// Cuts the topographic ground that goes beside the piece (`FernletStore+WatchTopo.swift`), made at the first ask that may
    /// be answered; a test may put its own here.
    @ObservationIgnored lazy var watchTopo: WatchTopoAnswerer = {
        watchTopoStarted = true
        return WatchTopoAnswerer()
    }() {
        didSet { watchTopoStarted = true }
    }
    @ObservationIgnored private(set) var watchTopoStarted = false
    /// The Apple Watch's workout session, mirrored here, and its latest heart rate (in memory only): kept only for a run
    /// the watch carries, by the rule the watch reads by (``watchReadsHeartRate(defaults:)``).
    @ObservationIgnored lazy var watchHeartRate = MirroredLiveHeartRateSource(allowed: { [weak self] in
        guard let self else { return false }
        return self.isGuidedRunOnWatch && self.watchReadsHeartRate()
    })
    /// Serializes Live Activity update/end calls so two rapid transitions can't land out of order.
    @ObservationIgnored private var activitySyncTask: Task<Void, Never>?
    /// The planned workout whose Start opened the runner, until the runner's own Start begins its run
    /// (`PlannedWorkoutRun.swift`). One at a time; session-scoped, never persisted — from the run's start
    /// the run state carries the plan's id itself.
    @ObservationIgnored var pendingPlannedRun: PlannedRunLink?

    private static func roleRaw(_ role: SlotRole) -> String {
        switch role {
        case .main: "main"
        case .accessory: "accessory"
        case .core: "core"
        }
    }

    private static func role(fromRaw raw: String) -> SlotRole {
        switch raw {
        case "main": .main
        case "core": .core
        default: .accessory
        }
    }

    /// Chain a Live Activity op after the previous one so update/end calls stay ordered on screen.
    private func syncActivity(_ op: @escaping @Sendable () async -> Void) {
        let previous = activitySyncTask
        activitySyncTask = Task { await previous?.value; await op() }
    }

    /// Shows the live run `state` on the workout card, chained like every other update, with what only memory holds
    /// laid over it: guided cardio's heart-rate cue and, outdoors, the distance and climb
    /// (``takeGuidedOutdoorNumbers(for:)``), both read now. `requestingIfNone` first asks for the card again when none
    /// is on screen, and `alert` makes the card alert as the update lands (a rest's end).
    func syncGuidedCard(_ state: GuidedWorkoutRunState, requestingIfNone: Bool = false,
                        alert: AlertConfiguration? = nil) {
        let zone = guidedZones.zone(for: state)
        let outdoor = takeGuidedOutdoorNumbers(for: state)
        syncActivity {
            if requestingIfNone { await WorkoutLiveActivityController.startIfNoneOnScreen(state) }
            await GuidedWorkoutActivityBridge.sync(to: state, zone: zone, outdoor: outdoor, alert: alert)
        }
    }

    /// Reconstruct a `SessionSuggestion` from the active run so the guided sheet can RESUME it after a
    /// cold launch, when the committed plan (in-memory, session-scoped) is gone. Carries the run's own
    /// `sessionID` (so the sheet's `run` match holds) and its baked per-exercise rests (as overrides).
    func guidedSessionForResume() -> WorkoutProgram.SessionSuggestion? {
        guard let s = guidedRunState, !s.isDone else { return nil }
        let prescribed = s.exercises.map {
            PrescribedExercise(
                id: $0.id, name: $0.name, sets: $0.sets, reps: $0.reps,
                role: Self.role(fromRaw: $0.roleRaw), fromCatalog: $0.fromCatalog,
                restSecondsOverride: $0.restSeconds,
                block: SessionBlock(rawValue: $0.block) ?? .lifting,
                holdSeconds: $0.holdSeconds,
                side: $0.sideRaw.flatMap(ExerciseSide.init(rawValue:)),
                segment: GuidedRunTimedLog.cardioSegment(of: $0),
                superset: $0.superset, supersetSwitchSeconds: $0.switchSeconds, dropSet: GuidedRunLoadLog.dropSet(of: $0)
            )
        }
        return WorkoutProgram.SessionSuggestion(
            id: s.sessionID, title: s.title, timeLabel: "",
            kind: SessionKind(rawValue: s.sessionKindRaw) ?? .fullBody,
            exercises: prescribed,
            suggestion: WorkoutSuggestion(name: s.title, exercises: s.suggestionExercisesText, notes: s.suggestionNotes)
        )
    }

    /// The unfinished run that starting `session` would displace — i.e. a live run belonging to a
    /// DIFFERENT session. Nil when there is no run, when the run IS this session (that's a resume, and
    /// the sheet renders it instead of the Ready screen), or when it has already finished. The Ready
    /// screen asks this before starting so it can confirm rather than discard someone's sets.
    func activeGuidedRunBlockingStart(of session: WorkoutProgram.SessionSuggestion) -> GuidedWorkoutRunState? {
        guard let state = guidedRunState, !state.isDone, state.sessionID != session.id else { return nil }
        return state
    }

    /// Begin guiding a session set-by-set. Builds the run from the plan's committed day/intensity,
    /// baking each exercise's rest (per-exercise override, else the research-based default), mirrors it
    /// to the app group, and requests the Live Activity. A pure cardio/mobility session (no set-based
    /// exercises) is a no-op — the guidable filter keeps those off this path.
    ///
    /// Fails closed on a live run for a different session: after a relaunch the committed plan is gone,
    /// so a user can walk past the Resume card into the configurator and mint a fresh session, and this
    /// would otherwise overwrite the in-progress run — state, app-group mirror and Live Activity — with
    /// no prompt. `replacingActiveRun` is the caller's word that the user was asked and said yes.
    /// `unfueled` is a "no" to the Ready screen's optional food question (G12), which the finished
    /// run's results carry. `outdoor` is the Ready screen's answer about outdoors, nil for indoors or not asked; it is
    /// ignored for a session that can't be done outdoors. Returns whether the run actually started.
    func startGuidedRun(
        _ session: WorkoutProgram.SessionSuggestion, replacingActiveRun: Bool = false, unfueled: Bool = false,
        outdoor: GuidedOutdoorActivity? = nil
    ) -> Bool {
        guard replacingActiveRun || activeGuidedRunBlockingStart(of: session) == nil else { return false }
        // A run the watch carries is not replaced from here.
        guard !isGuidedRunOnWatch || guidedRunState?.isDone == true else { return false }
        guard var state = newGuidedRun(for: session, unfueled: unfueled) else { return false }
        chooseGuidedOutdoor(outdoor, for: session, on: &state)
        // Stamps the session's start, for the logged duration: the run carries it, so it survives a relaunch.
        state.begin(now: Date())
        guidedRunState = state
        keepGuidedRunHere(session.id)
        // World build: a space's first guided workout pins where it is, if the person said yes.
        pinWorkoutSpaceAtGuidedStart()
        // Spoken cues name the first step once, here at Start (never on a resume).
        guidedRunCues.started(state)
        mirrorGuidedRunState(state)
        WorkoutLiveActivityController.start(state)
        // Starting a guided workout (and its Live Activity) is a first workout too: make the one
        // Health ask now, while the user is still holding the phone, not when the run finishes. The
        // finish's save awaits the same task. Nothing to save yet, so the handle is dropped.
        _ = offerWorkoutHealthAccessOnFirstUse()
        return true
    }

    /// `session` as a run that has not begun: what Start begins here, and what the watch is given. Nil when it
    /// has no step to guide. `link` is a planned workout's, for a run made without the Ready screen's (the watch's).
    /// `location` is the space it is for when that isn't the one in use (the watch's suggestion on arriving).
    func newGuidedRun(
        for session: WorkoutProgram.SessionSuggestion, unfueled: Bool, link: PlannedRunLink? = nil, location: WorkoutLocation? = nil
    ) -> GuidedWorkoutRunState? {
        // A planned workout's run files under its plan's day and carries the plan's id and its lines as
        // written (`PlannedWorkoutRun.swift`); nil for the app's own sessions.
        let plan = link ?? plannedRunLink(for: session)
        let dayKey = plan?.dayKey ?? guidedPlanDayKey ?? todayKey
        let intensity = plan?.intensity ?? committedGuidedIntensityStorage ?? recommendedWorkoutIntensity() ?? .moderate
        var exercises = guidedRunExercises(for: session, at: location)
        guard !exercises.isEmpty else { return nil }
        plan?.annotate(&exercises)

        var state = GuidedWorkoutRunState(
            sessionID: session.id,
            committedDayKey: dayKey,
            intensityRaw: intensity.rawValue,
            title: session.suggestion.name,
            suggestionExercisesText: session.suggestion.exercises,
            suggestionNotes: session.suggestion.notes,
            sessionKindRaw: session.kind.rawValue,
            exercises: exercises
        )
        state.plannedWorkoutID = plan?.plannedWorkoutID
        // G12: the Ready screen's optional "no" to "Eaten in the last few hours?", for the results.
        state.unfueled = unfueled ? true : nil
        // The form the background rest-over alert is worded in when a Lock Screen tap cold-launches the
        // app before this profile is loaded (state-map risk `guided-workout-run#0`).
        state.addressRaw = GuidedRunCuePlan.addressToken(for: effectiveUserProfile.sex.termOfAddress)
        return state
    }

    /// The run's steps for `session`: each exercise's rest baked in (per-exercise override, else the rest
    /// the person usually takes (``WorkoutUsualRests``; never in a superset, which rests after its round),
    /// else the research-based default), its load plan, its place in a superset and its drop set,
    /// and — for a counted lift — last time's numbers, so the
    /// Live Activity can show them with no app state. One history rollup covers the whole run, the
    /// same data the runner's "Last time" pill reads, and none at all when no step shows them. A timed
    /// cardio or mobility line is walked as its countdown segments or stretches
    /// (`WorkoutTimedSessions.expand(_:feasible:)`), the stretches drawn from what this space and
    /// these limits allow, minus the ones the person hid.
    func guidedRunExercises(
        for session: WorkoutProgram.SessionSuggestion, at location: WorkoutLocation? = nil
    ) -> [GuidedWorkoutRunState.Exercise] {
        guard !session.exercises.isEmpty else { return [] }
        let goal = settings.selectedGoal
        // The planner's own pool, so a hidden stretch stays hidden here too (e6).
        let stretches = WorkoutTimedSessions.needsStretches(session.exercises)
            ? WorkoutProgram.suggestablePool(in: WorkoutExerciseCatalog.allExercises,
                                             location: location ?? trainingSettings.activeWorkoutLocation, profile: settings.workoutProfile,
                                             preferences: settings.workoutExercisePreferences)
            : []
        let steps = WorkoutTimedSessions.expand(session.exercises, feasible: stretches)
        let lastTimes = steps.contains(where: { GuidedRunLoadLog.showsLastTime($0) })
            ? GuidedRunLoadLog.lastTimes(from: exerciseHistoryEntries())
            : [:]
        let usualRests = usualRests()
        let lastReps = lastTimes.isEmpty ? [:] : previousLastReps()
        // A superset rests as its plan says, so the run takes as long as the plan card says.
        let grouped = Set(WorkoutSupersets.groups(in: steps).flatMap(\.members).map { steps[$0].id })
        return steps.map { pe in
            let lastTime = GuidedRunLoadLog.showsLastTime(pe)
                ? lastTimes[WorkoutExerciseCatalog.normalizedName(pe.name)] : nil
            var step = GuidedWorkoutRunState.Exercise(
                id: pe.id,
                name: pe.name,
                sets: pe.sets,
                reps: pe.reps,
                roleRaw: Self.roleRaw(pe.role),
                fromCatalog: pe.fromCatalog,
                restSeconds: pe.restSecondsOverride
                    ?? WorkoutRestGuidance.restSeconds(forExerciseNamed: pe.name, role: pe.role, goal: goal),
                holdSeconds: pe.holdSeconds,
                blockRaw: pe.block.rawValue,
                sideRaw: pe.side?.rawValue,
                tracking: GuidedRunLoadLog.tracking(for: pe),
                // The drawn name, baked in for the Live Activity and the Lock Screen intents, which
                // cannot reach the domain lookup. `name` above stays the frozen one the log reads.
                displayName: pe.displayName,
                lastTime: lastTime,
                leadInSeconds: pe.segment?.followsOn == true ? 0 : nil,
                segment: GuidedRunTimedLog.runSegment(pe.segment)
            )
            // The gear line and "20 lb each", baked in for the same reason as the name.
            step.gearName = ExerciseGear.name(forExercise: pe.name, weighedWith: pe.guidance?.equipment)
            step.perHand = ExerciseGear.isPerHand(pe.name, weighedWith: pe.guidance?.equipment) ? true : nil
            GuidedRunLoadLog.carrySupersetAndDrop(of: pe, onto: &step, isGrouped: grouped.contains(pe.id))
            if !grouped.contains(pe.id) { usualRests.apply(to: &step, for: pe, goal: goal) }
            if lastTime != nil { step.previousSets = lastReps[WorkoutExerciseCatalog.normalizedName(pe.name)] }
            return step
        }
    }

    /// Mark the current set done from the in-app sheet (mirrors the Live Activity "Done set" button):
    /// advance the runner, mirror it, and reflect it onto the activity — finishing (and logging) when
    /// the last set of the last exercise is done.
    func guidedMarkSetDone() {
        guard var state = guidedRunState, state.phase == .working else { return }
        if askWatch(GuidedWorkoutRunState.RequestToken.setDone) { return }
        state.markSetDone(now: Date())
        applyGuidedTransition(state)
    }

    /// End the current rest early from the in-app sheet (mirrors the Live Activity "Skip rest" button).
    func guidedSkipRest() {
        guard var state = guidedRunState, state.phase == .resting else { return }
        if askWatch(GuidedWorkoutRunState.RequestToken.skipRest) { return }
        state.skipRest(now: Date())
        applyGuidedTransition(state)
    }

    /// Move the current rest's end by `seconds` from the in-app sheet — the runner's "−15 s" / "+15 s",
    /// the same adjustment as the Live Activity's buttons (``GuidedWorkoutRunState/adjustRest(by:now:)``).
    /// Mirrored and reflected like any transition; setting the run re-arms the rest-end cue and its
    /// background notification for the new end. Returns whether the rest moved (false at a limit or
    /// outside a rest), so the sheet can say so.
    func guidedAdjustRest(by seconds: Int) -> Bool {
        guard var state = guidedRunState, state.phase == .resting, state.adjustRest(by: seconds, now: Date()) else {
            return false
        }
        if askWatch(GuidedWorkoutRunState.RequestToken.adjustRest, seconds: seconds) { return true }
        applyGuidedTransition(state)
        return true
    }

    /// Moves the live run by `move` and handles the result as any in-app transition: mirrored, and shown
    /// on the activity. For a move that needs nothing else from the store (`GuidedRunPause.swift`).
    func moveGuidedRun(_ move: (inout GuidedWorkoutRunState) -> Void) {
        guard var state = guidedRunState, !state.isDone else { return }
        move(&state)
        applyGuidedTransition(state)
    }

    /// Skip the rest of the warm-up or the cool-down from the in-app sheet — the runner's quiet
    /// "Skip warm-up" / "Skip cool-down". Skipping the cool-down finishes and logs the session.
    func guidedSkipBlock() {
        guard var state = guidedRunState, state.canSkipBlock else { return }
        state.skipBlock(now: Date())
        applyGuidedTransition(state)
    }

    /// Skip the last lift and finish from the in-app sheet — the runner's "Skip and finish", once the
    /// person has confirmed. The lift is logged as skipped and the session is logged through the same
    /// finish as the last "Finish workout" set: the group file cleared, the activity ended.
    func guidedSkipAndFinish() {
        guard var state = guidedRunState, state.canSkipAndFinish else { return }
        state.skipAndFinish(now: Date())
        applyGuidedTransition(state)
    }

    /// Skip the current lift's remaining warm-up sets from the in-app sheet — the runner's quiet "Skip
    /// warm-up sets" — straight to its first working set. The skipped sets leave no line in the log.
    func guidedSkipWarmUpSets() {
        guard var state = guidedRunState, state.canSkipWarmUpSets else { return }
        state.skipWarmUpSets(now: Date())
        applyGuidedTransition(state)
    }

    /// Put the current strength check off from the in-app sheet — the runner's "Not now" (w4): the
    /// check may be offered again in two weeks (``WorkoutCalibrationDeferral``), and the run moves past
    /// the check's remaining steps to what follows it, finishing (and logging) when nothing does.
    func guidedPutOffStrengthCheck() {
        guard var state = guidedRunState, state.canPutOffStrengthCheck else { return }
        WorkoutCalibrationDeferral.putOff(in: calibrationDeferralDefaults)
        state.putOffStrengthCheck(now: Date())
        applyGuidedTransition(state)
    }

    /// Mirrors a guided-run transition to the app-group file, naming a failed write (R7).
    ///
    /// Recovery is the next event: the following transition rewrites the file and the foreground
    /// reconcile re-reads it. What must not happen is silence — while the file is stale the Live
    /// Activity's buttons drive a run it no longer describes.
    private func mirrorGuidedRunState(_ state: GuidedWorkoutRunState) {
        if !guidedRunStateStore.write(state) {
            FernletAuditLog.log("widget.runstate.write.failed", context: ["file": "guided"])
        }
    }

    /// Clears the guided run's app-group file, naming a failure (R7): a surviving file is re-adopted
    /// by the next `reconcileGuidedRunFromAppGroup`, which is how a finished run comes back.
    private func clearGuidedRunStateFile() {
        if !guidedRunStateStore.clear() {
            FernletAuditLog.log("widget.runstate.clear.failed", context: ["file": "guided"])
        }
    }

    /// Shared handling after an in-app transition: mirror to the group + reflect onto the activity;
    /// on a natural finish, log the workout (deduped) and end the activity; keep the done state in
    /// memory so the sheet can show its "nicely done" screen.
    private func applyGuidedTransition(_ state: GuidedWorkoutRunState) {
        // Only the watch moves a run it carries.
        guard !isGuidedRunOnWatch else { return }
        guidedRunState = state
        if state.isDone {
            // Clear the group file first so a foreground reconcile racing this can't re-log the finish.
            clearGuidedRunStateFile()
            if state.completedNaturally { finishGuidedRunLogging(state) }
            syncActivity { await GuidedWorkoutActivityBridge.end() }
        } else {
            mirrorGuidedRunState(state)
            syncGuidedCard(state)
        }
    }

    /// Re-publishes the live run with guided cardio's current heart-rate cue — the zone director's call
    /// when the reading moved enough to show (`GuidedZoneDirector`). Chained like every other update, so
    /// it never lands out of order with a set or a rest. No-op without a live run.
    private func publishGuidedZone() {
        guard let state = guidedRunState, !state.isDone else { return }
        syncGuidedCard(state)
    }

    /// Posts a rest's end to the workout card — the cue director's call when its timer reaches the end
    /// on time (roadmap N118): the card says the rest is over, and alerts when `card` asks for it, in the
    /// banner's own words for the effective profile. Chained like every other update. No-op unless this
    /// iPhone still carries `run` and it is still resting.
    private func postGuidedRestEnd(_ run: GuidedWorkoutRunState, _ card: GuidedRestEndCard) {
        guard let state = guidedRunState, state.sessionID == run.sessionID, state.isResting,
              !isGuidedRunOnWatch else { return }
        let alert = GuidedRestAlertPlan.alert(for: card, addressing: effectiveUserProfile.sex.termOfAddress)
        syncGuidedCard(state, alert: alert)
    }

    /// Whether Fernlet may share workouts with Apple Health right now — the master and workout switches,
    /// read live. The gate guided cardio's live heart-rate session needs (`GuidedZones.swift`).
    var isWorkoutHealthSharingEnabled: Bool {
        healthKitService?.isWriteSharingEnabled(for: .workoutLogging) == true
    }

    /// The person's heart-rate zones: their own maximum heart rate when they gave one in Workout setup
    /// (``WorkoutZonePreferences/maxHeartRate(in:)``), else their age as this device has it (typed, with
    /// any Apple Health date of birth laid over it), raised by what hard cardio has shown on this device
    /// (``LearnedMaxHeartRate``; the finish screen raises it and says so, `FernletStore+MaxHeartRate.swift`);
    /// and, when Health supplied one today, their resting heart rate.
    func heartRateZones() -> HeartRateZones {
        HeartRateZones(
            age: effectiveUserProfile.age, restingHeartRate: day.healthContext?.body?.restingHeartRateBPM,
            ownMaximum: WorkoutZonePreferences.maxHeartRate(),
            learnedMaximum: deviceHealthResidueStore.learnedMaxHeartRate.learned
        )
    }

    /// Asks Apple Health to let Fernlet read heart rate — only from the person turning on "Heart rate
    /// during workouts" in Workout setup, and only while workout sharing is on.
    func requestLiveHeartRateAccess() async {
        await guidedZones.requestReadAccess()
    }

    /// Applies an in-app load-tracking edit (a weight pick, edited reps, an effort tap, an override
    /// reason, a skip mark) or a swap, add or remove (`GuidedRunChanges.swift`) to the live run and
    /// mirrors it, so a finish from the Lock Screen still logs it. It never finishes the run, so the Live Activity is re-synced only when what it shows moved — a
    /// weight pick changes its load line; a missed max attempt drops the attempts after it. No-op once
    /// the run is done.
    func editGuidedRun(_ edit: (inout GuidedWorkoutRunState) -> Void) {
        guard var state = guidedRunState, !state.isDone, !state.isCarriedByWatch else { return }
        let shown = state.contentState
        edit(&state)
        guidedRunState = state
        mirrorGuidedRunState(state)
        if state.contentState != shown { syncGuidedCard(state) }
    }

    /// Abandon the active run (the sheet's "End without logging"): nothing is logged. Clears the group
    /// file and ends the activity.
    func abandonGuidedRun() {
        guard guidedRunState != nil else { return }
        if guidedRunState?.isDone == false, askWatch(GuidedWorkoutRunState.RequestToken.abandon) { return }
        guidedRunState = nil
        clearGuidedRunStateFile()
        syncActivity { await GuidedWorkoutActivityBridge.end() }
    }

    /// Shows the run as the watch sent it, judged first (`FernletStore+Watch.swift`). The file follows, so a
    /// relaunch shows it too; a finished one is cleared from it before it is logged. One ended without logging
    /// leaves the screen.
    func showWatchRun(_ run: GuidedWorkoutRunState) {
        guidedRunState = run.isDone && !run.completedNaturally ? nil : run
        if run.isDone { clearGuidedRunStateFile() } else { mirrorGuidedRunState(run) }
    }

    /// "Continue on iPhone": `taken`, the last copy of the watch's run under the grant this iPhone just took
    /// (``WatchDesk/takeBack(_:)``), becomes this iPhone's run, cued, mirrored and on the Lock Screen as any run started
    /// here. It is touched now, so the rule for a run left behind counts from the take-back, not from the watch's last
    /// change.
    func carryOnFromWatch(_ taken: GuidedWorkoutRunState, now: Date = Date()) {
        guard !taken.isCarriedByWatch, !taken.isDone, taken.sessionID == guidedRunState?.sessionID else { return }
        var run = taken
        run.updatedAt = now
        guidedRunState = run
        mirrorGuidedRunState(run)
        WorkoutLiveActivityController.start(run)
    }

    /// Logs a run that finished on the watch, under its own session id; outdoors with the distance, climb and parts the
    /// watch measured (`outdoors`, step 10).
    func logWatchRun(_ run: GuidedWorkoutRunState, outdoors: GuidedOutdoorSummary? = nil) {
        guard run.isCarriedByWatch, run.isFinishedNaturally else { return }
        finishGuidedRunLogging(run, watchSummary: outdoors)
    }

    /// Clear a finished run once the user closes the done screen (the activity was already ended on
    /// finish).
    func clearGuidedRun() {
        guidedRunState = nil
        clearGuidedRunStateFile()
    }

    /// Reconcile the in-memory run with the app-group file — call on foreground and at launch so a
    /// finish or advance made entirely from the Live Activity is picked up. A natural finish is logged
    /// (deduped) and cleared; a live active run (including one whose rest crossed local midnight) is
    /// adopted so the sheet/card resume it; a run the process merely outlived (untouched for hours) is
    /// retired. When there is no run at all, any activity still on screen is retired.
    func reconcileGuidedRunFromAppGroup() {
        // Today's plan first (e7): read back once per launch, so a finish reconciled below marks its
        // session in the restored plan; on later calls it writes again what a locked phone refused.
        restoreTodaysGuidedPlanIfNeeded()
        // ...and brought up to date with a space or limit another device changed meanwhile (e4).
        refreshTodaysGuidedPlanForChanges()
        // A heart-rate session HealthKit kept alive across a crash is ended here, once per launch.
        guidedZones.retireRecoveredSessionIfNeeded()
        guard let fileState = guidedRunStateStore.read() else {
            keepOrRetireGuidedActivityWithoutFile()
            return
        }
        if fileState.isDone {
            // Clear the file BEFORE logging so a crash mid-log can't re-log the finish on the next
            // launch (mirrors the in-app finish path; a lost log beats a duplicate).
            clearGuidedRunStateFile()
            guidedRunState = fileState.completedNaturally ? fileState : nil
            if fileState.completedNaturally { finishGuidedRunLogging(fileState) }
            syncActivity { await GuidedWorkoutActivityBridge.end() }
            return
        }
        // Active run. Retire only one untouched for hours (abandoned — the process outlived it); a
        // recently-touched run, even one resting across midnight, is adopted so it stays resumable.
        // One the watch carries may go on out of reach for as long as it likes.
        if !fileState.isCarriedByWatch, Date().timeIntervalSince(fileState.updatedAt) > GuidedWorkoutRunState.abandonedAfter {
            // Setting the run to nil also drops what an outdoor one had recorded, its sealed copy included.
            guidedRunState = nil
            clearGuidedRunStateFile()
            syncActivity { await GuidedWorkoutActivityBridge.end() }
            return
        }
        guidedRunState = fileState
    }

    /// Reconcile's branch for a run file that cannot be read.
    ///
    /// A live run this process still holds keeps its Live Activity (state-map risk
    /// `guided-workout-run#2`): the file went missing under it — a write at Start that failed, a read
    /// that failed for a moment — not the run. So the file is written again from memory, the card is
    /// updated, and it is requested again if none is on screen (later moves only ever update one).
    /// With no live run in memory, any activity still on screen is an orphan (an in-app finish whose
    /// immediate end() didn't land, or one from a prior build) and is retired; no-op when nothing is
    /// live.
    private func keepOrRetireGuidedActivityWithoutFile() {
        guard let live = guidedRunState, !live.isDone else {
            // No run to go on with, so no line of one either: an earlier launch's sealed copy goes.
            guidedOutdoor.drop()
            // A debug launch's canned card has no run behind it and is left up to be photographed.
            guard !LiveActivityDemoHarness.keepsCannedCards else { return }
            syncActivity { await GuidedWorkoutActivityBridge.end() }
            return
        }
        mirrorGuidedRunState(live)
        syncGuidedCard(live, requestingIfNone: true)
    }

    /// Log a finished guided run from its run state (works even after a cold launch, when the domain
    /// plan is gone). Anchors the logged workout to the day/intensity the plan was committed with — a
    /// rest can cross local midnight — tags it as a guided log, advances progression, and records the
    /// completion. Deduped by session id so a finish seen by both the sheet and a reconcile logs once.
    /// The row carries the session's duration and ends at the run's own finish, which is what its
    /// Apple Health copy is written from.
    ///
    /// A planned workout's run whose planned row was removed mid-run logs here too, as a plain guided
    /// run with no plan id, but it stays that plan's run (`Workout.isPlanRun`, by the plan's lines
    /// it keeps): no name backstop against the generated plan, and no step up its rep ladder. Its
    /// durable backstop is its id instead: the row is filed under the run's session id, which
    /// `logPlannedRun` finds when the finish is seen again.
    private func finishGuidedRunLogging(_ state: GuidedWorkoutRunState, watchSummary: GuidedOutdoorSummary? = nil) {
        // Outdoors, the log below takes the run's line; a finish already logged leaves none behind. The watch's own
        // finish has no line here, and one being recorded then is another run's.
        defer { if !state.isCarriedByWatch { guidedOutdoor.drop() } }
        guard !guidedCompletedSessionIDs.contains(state.sessionID) else { return }
        // A run that ends with its strength check's test set skipped counts as "Not now" (w4).
        WorkoutCalibrationDeferral.noteFinished(state, in: calibrationDeferralDefaults)
        // A planned workout's run completes its planned row, as "log it" does (`PlannedWorkoutRun.swift`).
        if logPlannedRun(state, watchSummary: watchSummary) { return }
        let dayKey = state.committedDayKey
        let isPlanRun = state.plannedWorkoutID != nil
        // A run the watch carried may be sent again: its row keeps the session's id, so the day itself says.
        let keepsItsID = isPlanRun || state.isCarriedByWatch
        if state.isCarriedByWatch, isWatchRunLogged(state) { return }
        // Durable same-day backstop: after a relaunch the in-memory completed set is empty, but a
        // guided log already in today's record (tagged with this name) means it's done — don't re-log.
        if !keepsItsID && dayKey == todayKey && loggedGuidedWorkoutNamesToday.contains(state.title) { return }
        let intensity = WorkoutIntensity(rawValue: state.intensityRaw) ?? .moderate
        let kind = SessionKind(rawValue: state.sessionKindRaw) ?? .fullBody
        let mode: WorkoutMode = (kind == .strength || kind == .fullBody) ? .strengthTraining : .activity
        let type: WorkoutType = (kind == .cardio) ? .cardio : .fullBody
        // Tracked lifts log what happened — the weight picked and any edited reps — as text and as
        // structured results; a run with nothing tracked logs its plan text as before.
        let loadLog = GuidedRunLoadLog.log(for: state)
        // The session's length from the run's own start and finish, in the minutes a hand-logged
        // workout keeps (`GuidedRunDuration`); nil for a run persisted before it recorded a start.
        let timing = GuidedRunDuration.minutes(of: state)
        var workout = Workout(
            // A plan's run is filed under its own session id, which `logPlannedRun` checks so a finish
            // seen again after a rework or a relaunch emptied the completed set logs nothing more.
            id: keepsItsID ? state.sessionID : UUID(),
            name: state.title, type: type, mode: mode,
            activityType: GuidedRunTimedLog.activityType(
                for: state, sport: settings.workoutProfile.sport, region: Locale.current.region?.identifier
            ),
            exercises: loadLog?.text ?? state.suggestionExercisesText,
            rpe: nil, notes: GuidedRunDuration.notes(state.suggestionNotes, capped: timing?.capped == true),
            // A timed cardio or mobility run logs the minutes actually held; every other run logs its
            // wall-clock minutes from start to finish (capped).
            duration: GuidedRunTimedLog.heldMinutes(for: state) ?? timing?.minutes,
            loggedFromGuidedSession: true, intensity: intensity,
            exerciseResults: loadLog.flatMap { $0.results.isEmpty ? nil : $0.results },
            cardioPartResults: GuidedRunTimedLog.cardioParts(of: state)
        )
        if isPlanRun { workout.plannedExercises = state.plannedExercisesText ?? state.suggestionExercisesText }
        // The run's own finish when it falls on the day the workout is filed under, so a Lock Screen
        // finish logged at a later reconcile still ends when it did, and the row and its Health copy
        // span the real session. A finish on another day keeps the noon back-dating below.
        if let finishedAt = state.finishedAt, FernletDate.dayKey(for: finishedAt) == dayKey {
            workout.completedAt = finishedAt
            workout.loggedAt = finishedAt
            workout.pauses = GuidedRunDuration.pauses(of: state)
        } else if dayKey != todayKey,
           let targetDate = FernletDate.date(fromDayKey: dayKey),
           let completedAt = Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: targetDate) {
            workout.completedAt = completedAt
            workout.loggedAt = completedAt
        }
        let outdoors = takeGuidedOutdoor(for: state, watchSummary: watchSummary)
        workout = markingHeartRate(measuringOutdoors(workout, from: state, outdoors: outdoors), from: state)
        addWorkout(workout, date: dayKey)
        keepHeartRateMarks(of: workout, date: dayKey)
        keepGuidedOutdoor(outdoors, of: workout, from: state)
        // Only the lifting block progresses: stretches, the light activation work and the cool-down
        // are never counted (the same rule as `SessionSuggestion.catalogExerciseNames`). A plan's run
        // never counts, as `logPlannedRun` does not.
        if !isPlanRun {
            recordCompletedExercises(state.exercises
                // A lift swapped out after only its warm-up sets was never done.
                .filter { $0.fromCatalog && $0.block == GuidedWorkoutRunState.BlockToken.lifting && !$0.isRampSet }
                .map(\.name))
        }
        markGuidedSessionCompleted(state.sessionID)
    }

    // MARK: Cooking mode — the active run (mirrored to the app group for the Live Activity + Siri)

    /// The in-progress cooking session, or nil when none is active. Mirrored into the app-group
    /// container (`cookingRunStateStore`) so the interactive Live Activity "Next" button — and the Siri
    /// "next step" / "repeat step" intents — can advance the recipe walker from the Lock Screen, even
    /// after the app is suspended or terminated. Observable so the cooking walker and the Food-root
    /// resume card reflect every transition, whether it came from the in-app buttons or the Live
    /// Activity. Session-scoped; never part of the synced blob. Directly mirrors `guidedRunState`.
    ///
    /// Every assignment re-files the step timer's background notification (``cookingTimerCue``), so a
    /// timer started in the app, from Siri or the Lock Screen still says when it ends while the phone
    /// is locked, and the notification goes the moment the step moves, the cook ends or is wiped.
    private(set) var cookingRunState: CookingRunState? = nil {
        didSet { cookingTimerCue.runChanged(to: cookingRunState) }
    }
    /// The step timer's background notification (state-map `cooking-run#2`, owner 2026-12-01): one
    /// pending "Timer's up" for the running step timer. Its body describes the user ("when you're
    /// ready"), so it is filed with the effective profile's term of address, which only the store has.
    @ObservationIgnored lazy var cookingTimerCue = CookingTimerCueScheduler(schedule: { [weak self] fireAt, sound in
        // The store owns the scheduler, so it outlives every schedule; the fallback is unreachable.
        let address = self?.effectiveUserProfile.sex.termOfAddress ?? .masculine
        await NotificationService.replaceCookingTimerCue(endingAt: fireAt, soundFileName: sound, addressing: address)
    })
    // On the shared `appGroupDirectory` seam with its guided twin and the widget queue. Production
    // leaves it nil (the real app-group container); isolating it per test stops a parallel suite's
    // `deleteAllData`/cooking-wipe from racing the file this store is reading.
    @ObservationIgnored private lazy var cookingRunStateStore =
        CookingRunStateStore(directory: appGroupDirectory)
    /// Observer token for `.cookingRunAdvancedByIntent` — registered once in `activateWidgetBridge`. A
    /// cooking App Intent (Live Activity / Siri) runs in this process but mutates only the app-group file;
    /// this brings the in-memory walker into step the moment the file is written, so an in-app "Next"
    /// can't land on stale state and clobber the intent's advance while the app is foregrounded.
    @ObservationIgnored private var cookingIntentObserver: NSObjectProtocol?
    /// Observer token for `.guidedWorkoutRunAdvancedByIntent` — the guided twin of
    /// ``cookingIntentObserver``, registered once in `activateWidgetBridge`. A guided-workout App
    /// Intent ("Done set" / "Skip rest") mutates only the app-group file; this reconciles the in-app run
    /// the moment it lands, so an in-app tap cannot write a stale run over the intent's set.
    @ObservationIgnored private var guidedIntentObserver: NSObjectProtocol?

    /// Begin cooking a recipe step-by-step. Builds the run from the recipe's ordered steps, anchors it
    /// to the day the cook began (a long session can cross local midnight), mirrors it to the app group,
    /// and requests the Live Activity. Replaces any cooking run already in progress (ending only the
    /// cooking activity — a live WORKOUT activity is a different type and is left untouched). A recipe
    /// with no steps is a no-op (the mise-only flow never enters the walker). Returns the run started.
    ///
    /// Discardable by design (R7): `nil` means the recipe has no steps — a property of the recipe the
    /// caller already knows (the walker entry point is gated on it), not a failure to report.
    @discardableResult
    func startCookingRun(_ recipe: RecipeDefinition, startDayKey: String? = nil, cookedServings: Int? = nil) -> CookingRunState? {
        // Making order, part by part (the dressing's steps, then the salad's), each step carrying its
        // part's name for the walker and the Live Activity. A one-part recipe walks exactly as before.
        let domainSteps = cookingSteps(for: recipe)
        guard !domainSteps.isEmpty else { return nil }
        let steps = domainSteps.map {
            CookingRunState.Step(text: $0.step.text, durationSeconds: $0.step.durationSeconds, partName: $0.partName)
        }
        var state = CookingRunState(
            recipeID: recipe.id,
            recipeName: recipe.name,
            startedDayKey: startDayKey ?? todayKey,
            steps: steps
        )
        // Where the household has a shared table, this cook's dish may go on it (step 3b); nothing is noted anywhere else.
        if let dish = beginHouseholdDish(recipe, cookedServings: cookedServings) {
            state.dishMealID = dish
            state.cookedServings = cookedServings
        }
        cookingRunState = state
        mirrorCookingRunState(state)
        CookingLiveActivityController.start(state)
        return state
    }

    /// `recipe`'s steps in making order, the sub-recipes it uses first, each section named (recipes as
    /// building blocks, design §5): what cooking mode walks and the recipe page lists.
    func cookingSteps(for recipe: RecipeDefinition) -> [RecipeCookingStep] {
        let all = recipesForNesting(of: recipe)
        return recipe.cookingSteps(graph: RecipeNestingGraph(recipes: all), recipesByID: recipesByIDForNesting(all),
                                   servingsLabel: Self.subRecipeServingsLabel)
    }

    /// `recipe`'s step sections for the recipe page: see `cookingSteps(for:)`.
    func stepSections(for recipe: RecipeDefinition) -> [ResolvedRecipeComponent] {
        let all = recipesForNesting(of: recipe)
        return recipe.stepSections(graph: RecipeNestingGraph(recipes: all), recipesByID: recipesByIDForNesting(all),
                                   servingsLabel: Self.subRecipeServingsLabel)
    }

    private func recipesByIDForNesting(_ all: [RecipeDefinition]) -> [UUID: RecipeDefinition] {
        Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// "Dragonfruit sauce · 2 of 4 servings": how much of a sub-recipe its section makes.
    private static func subRecipeServingsLabel(name: String, used: Double, of servings: Int) -> String {
        let amount = RecipeQuantityDisplay.display(used)
        return String(localized: "\(name) · \(amount) of \(servings) servings",
                      comment: "Title of a sub-recipe's steps inside the recipe that uses it, and in cooking mode: its name, then how many of its servings this recipe uses, e.g. 'Dragonfruit sauce · 2 of 4 servings'")
    }

    /// Skips the rest of the current part from the in-app walker: "Already made? Skip" on a sub-recipe
    /// made before the recipe that uses it.
    func cookingSkipPart() {
        guard var state = cookingRunState, !state.isFinished else { return }
        state.skipPart()
        applyCookingTransition(state)
    }

    /// Advance to the next step (or finish) from the in-app walker — mirrors the Live Activity "Next"
    /// button and the "next step" Siri intent.
    func cookingAdvanceStep() {
        guard var state = cookingRunState, !state.isFinished else { return }
        state.advance()
        applyCookingTransition(state)
    }

    /// Step back one step from the in-app walker (clamped at step 0).
    func cookingGoBack() {
        guard var state = cookingRunState, !state.isFinished else { return }
        state.goBack()
        applyCookingTransition(state)
    }

    /// Start (or restart, via the "repeat step" intent / in-app "Start timer") the current step's
    /// passive timer, mirroring the window into the app group so the Live Activity renders the countdown.
    func cookingStartTimer() {
        guard var state = cookingRunState, !state.isFinished else { return }
        state.startTimer(now: Date())
        applyCookingTransition(state)
    }

    /// Clear the current step's timer (in-app "Reset timer") — the Live Activity drops the countdown.
    func cookingClearTimer() {
        guard var state = cookingRunState, !state.isFinished else { return }
        state.clearTimer()
        applyCookingTransition(state)
    }

    /// Mirrors a cooking-run transition to the app-group file, naming a failed write (R7) — the
    /// cooking twin of `mirrorGuidedRunState(_:)`, with the same next-event recovery.
    func mirrorCookingRunState(_ state: CookingRunState) {
        if !cookingRunStateStore.write(state) {
            FernletAuditLog.log("widget.runstate.write.failed", context: ["file": "cooking"])
        }
    }

    /// Clears the cooking run's app-group file, naming a failure (R7): a surviving file is re-adopted
    /// by the next `reconcileCookingRunFromAppGroup`.
    func clearCookingRunStateFile() {
        if !cookingRunStateStore.clear() {
            FernletAuditLog.log("widget.runstate.clear.failed", context: ["file": "cooking"])
        }
    }

    /// Shared handling after an in-app cooking transition: mirror to the group + reflect onto the
    /// activity. A finish is written too (marked finished) and the activity ended: the file now keeps
    /// the "Log this meal" offer until the cook logs it or says Not now (`endCookingRun`), so an app
    /// killed on the finish screen still offers it on Food (state-map `cooking-run#0`). There is no
    /// automatic meal log — logging is the cook's explicit choice.
    private func applyCookingTransition(_ state: CookingRunState) {
        cookingRunState = state
        householdTableKeeping.runWasSeen(state)
        if state.isFinished {
            mirrorCookingRunState(state)
            syncActivity { await CookingActivityBridge.end() }
        } else {
            mirrorCookingRunState(state)
            syncActivity { await CookingActivityBridge.sync(to: state) }
        }
    }

    /// Ends the cooking run only when it is `recipeID`'s, or when there is none in memory (which still
    /// clears an orphan file or activity). Cooking mode's Close, Not now and Log this meal call this:
    /// a recipe opened in cooking mode while ANOTHER recipe's cook is live must leave that cook, its
    /// Live Activity and its place in the steps alone (state-map `cooking-run#1`).
    ///
    /// - Returns: Whether the run was ended (false: it belongs to another recipe and was kept).
    @discardableResult
    func endCookingRun(ifFor recipeID: UUID) -> Bool {
        if let run = cookingRunState, run.recipeID != recipeID { return false }
        endCookingRun()
        return true
    }

    /// The finished cook whose "Log this meal" offer is still open, for the Food tab's card: a cook
    /// finished from the Lock Screen or Siri while Fernlet was closed never reached the in-app finish
    /// screen (state-map `cooking-run#0`, owner 2026-12-01). Nil when there is no finished run, when
    /// its recipe is gone (nothing to log), or once the run is abandoned
    /// (``CookingRunState/isAbandoned(at:)``: ``CookingRunState/abandonedAfter`` since the finish; the
    /// reconcile then retires it).
    var finishedCookingRunAwaitingLog: CookingRunState? {
        guard let run = cookingRunState, run.isFinished, recipeForActiveCookingRun() != nil,
              !run.isAbandoned(at: Date()) else { return nil }
        return run
    }

    /// End the active cooking run (the walker's Close, a completed-and-logged session, or the resume
    /// card's Discard). Clears the group file and ends the cooking activity. Idempotent.
    func endCookingRun() {
        guard cookingRunState != nil else {
            // No in-memory run, but a group file (or orphan activity) may linger after a cold path.
            clearCookingRunStateFile()
            syncActivity { await CookingActivityBridge.end() }
            return
        }
        cookingRunState = nil
        householdTableKeeping.runEnded()
        clearCookingRunStateFile()
        syncActivity { await CookingActivityBridge.end() }
    }

    /// Reconcile the in-memory cooking run with the app-group file — call on foreground and at launch so
    /// a step advance made entirely from the Live Activity / Siri is picked up, and so a resume card can
    /// appear after a cold launch. A run the process merely outlived (untouched for hours, finished or
    /// not) is retired; a finished run is adopted with its file KEPT, so the walker's finish screen or
    /// the Food tab's "You finished cooking" card can offer the log (cooking never auto-logs); a
    /// recently-touched active run is adopted so the walker/card resume it. No file at all → retire any
    /// orphan activity. Mirrors `reconcileGuidedRunFromAppGroup`.
    func reconcileCookingRunFromAppGroup() {
        guard let written = cookingRunStateStore.read() else {
            syncActivity { await CookingActivityBridge.end() }
            return
        }
        // What a decoy finds under way goes on no household's table later (step 3b).
        let fileState = withoutADishInADecoy(written)
        householdTableKeeping.runWasSeen(fileState)
        // Abandonment first, for finished runs too: `isAbandoned` counts from the last write or, when
        // later, a step timer's end (a run waiting on an overnight chill is not abandoned, bcde2506); a
        // finished run has no timer, so its "Log this meal" offer lasts `abandonedAfter` from the finish.
        if fileState.isAbandoned(at: Date()) {
            cookingRunState = nil
            // A dish that still has to go on the household's table is all the file is kept for now.
            if !householdTableKeeping.isOwedADish(of: fileState, now: Date()) { clearCookingRunStateFile() }
            syncActivity { await CookingActivityBridge.end() }
            return
        }
        if fileState.isFinished {
            // ADOPT the finished state (don't nil it) — exactly as the guided path keeps a completed run
            // so the sheet can show its done screen. A Finish tapped from the Live Activity / Siri while
            // the walker is foregrounded must land the cook on the finish/log screen (via
            // `syncStageWithRun`), not `dismiss()` it: nil-ing here strands the meal-type/log step and,
            // with it, the run's authoritative `startedDayKey` (a wrong day after a midnight rollover).
            // The FILE is kept too (state-map `cooking-run#0`): the intent that finished the cook may
            // have launched this process in the background, which the system can end before the cook
            // ever opens Fernlet, and clearing here lost the offer. It is retired when the cook logs
            // or says Not now (`endCookingRun`), when a new cook starts, or after `abandonedAfter`.
            cookingRunState = fileState
            syncActivity { await CookingActivityBridge.end() }
            return
        }
        cookingRunState = fileState
    }

    /// The RecipeDefinition an active cooking run refers to, resolved across the manual recipe book and
    /// the saved/web recipes so the Food-root resume card can re-open cooking mode. Nil when the recipe
    /// was deleted while the run outlived it — the card then only offers Discard.
    func recipeForActiveCookingRun() -> RecipeDefinition? {
        guard let id = cookingRunState?.recipeID else { return nil }
        return recipes.first { $0.id == id } ?? savedRecipes.first { $0.id == id } ?? recipeShown(id)?.recipe
    }

    /// Whether the active cooking run's recipe is a saved/web recipe (logs via `logSavedRecipe`) rather
    /// than a manual one (logs via `logRecipe`). Nil when there is no run or its recipe is gone.
    func activeCookingRunIsSavedRecipe() -> Bool? {
        guard let id = cookingRunState?.recipeID else { return nil }
        if recipes.contains(where: { $0.id == id }) { return false }
        if savedRecipes.contains(where: { $0.id == id }) { return true }
        return recipeShown(id).map { $0.recipe.isWebImport }
    }

    /// Marks onboarding finished without writing anything else (`DiaryStore.markOnboardingFinished`).
    func markOnboardingFinished() {
        diary.markOnboardingFinished()
    }

    func completeOnboarding(profile: UserNutritionProfile, preferences: UserNutritionPreferences, goal: GoalType) {
        diary.completeOnboarding(profile: profile, preferences: preferences, goal: goal)
        // Onboarding is the fresh-install visibility determination point (the migration marker is
        // stamped inside `DiaryStore.completeOnboarding`). Record it in the device-local sidecar too,
        // so a later mixed-version key-drop re-asserts this state instead of re-running the pin.
        recordSensitiveVisibilityResolution()
    }

    // Each save also remembers what its rows teach this device (`rememberRecipeSave`) — at the save,
    // so an editor the person cancels teaches nothing.
    // `startsShared` is the editor's switch, in a household (step 2d); `nil` follows the household's setting.
    @discardableResult func addRecipe(name: String, servings: Int, notes: String = "", ingredients inputIngredients: [ManualRecipeIngredientInput], steps: [RecipeStep]? = nil, startsShared: Bool? = nil, isTheirWords: Bool = false) -> RecipeDefinition {
        let inputIngredients = adoptingHouseholdFoods(inputIngredients)
        rememberRecipeSave(inputIngredients)
        ensureRecipeFoods(for: inputIngredients)
        let saved = notingCorrectedFoods {
            markingTheirWords(isTheirWords, diary.addRecipe(name: name, servings: servings, notes: notes, ingredients: inputIngredients, steps: steps))
        }
        syncRecipeFoods()
        noteBookAct(.created([saved.id], shares: startsShared))
        return saved
    }

    /// `recipe` as it was just added, marked as somebody else's words when it is the person's own version of their recipe
    /// (household step 2d), before anything of it goes up.
    private func markingTheirWords(_ isTheirs: Bool, _ recipe: RecipeDefinition) -> RecipeDefinition {
        guard isTheirs, !recipe.isPeerSupplied else { return recipe }
        var marked = recipe
        marked.markFromAHousehold()
        diary.rewriteRecipes([marked])
        return marked
    }

    // `steps` is REQUIRED (no default) — see the note on `DiaryStore.updateRecipe`: the stored steps are
    // overwritten unconditionally, so a defaulted-nil would silently erase them.
    // Answers with the id the recipe has in the book: one only the household had is put back first, under another id where
    // its own was deleted.
    @discardableResult func updateRecipe(_ recipe: RecipeDefinition, name: String, servings: Int, notes: String = "", ingredients inputIngredients: [ManualRecipeIngredientInput], steps: [RecipeStep]?) -> UUID {
        takeHouseholdWords()
        let recipe = puttingBackBeforeAnEdit(recipe)
        let inputIngredients = adoptingHouseholdFoods(inputIngredients)
        rememberRecipeSave(inputIngredients)
        ensureRecipeFoods(for: inputIngredients)
        notingCorrectedFoods {
            diary.updateRecipe(recipe, name: name, servings: servings, notes: notes, ingredients: inputIngredients, steps: steps)
        }
        syncRecipeFoods()
        noteBookAct(.saved(recipe.id))
        return recipe.id
    }

    /// Multipart twins of the two above (a dressing made first, then the salad): see
    /// `DiaryStore.addRecipe(name:servings:notes:parts:)`.
    @discardableResult func addRecipe(name: String, servings: Int, notes: String = "", parts: [RecipeComponentInput], startsShared: Bool? = nil, isTheirWords: Bool = false) -> RecipeDefinition {
        let parts = adoptingHouseholdFoods(parts)
        rememberRecipeSave(parts.flatMap(\.ingredients))
        ensureRecipeFoods(for: parts.flatMap(\.ingredients))
        let saved = notingCorrectedFoods {
            markingTheirWords(isTheirWords, diary.addRecipe(name: name, servings: servings, notes: notes, parts: parts))
        }
        syncRecipeFoods()
        noteBookAct(.created([saved.id], shares: startsShared))
        return saved
    }

    @discardableResult func updateRecipe(_ recipe: RecipeDefinition, name: String, servings: Int, notes: String = "", parts: [RecipeComponentInput]) -> UUID {
        takeHouseholdWords()
        let recipe = puttingBackBeforeAnEdit(recipe)
        let parts = adoptingHouseholdFoods(parts)
        rememberRecipeSave(parts.flatMap(\.ingredients))
        ensureRecipeFoods(for: parts.flatMap(\.ingredients))
        notingCorrectedFoods { diary.updateRecipe(recipe, name: name, servings: servings, notes: notes, parts: parts) }
        syncRecipeFoods()
        noteBookAct(.saved(recipe.id))
        return recipe.id
    }

    // MARK: - Recipes as building blocks (Docs/Recipes-As-Building-Blocks-Design-2026-11-15.md)

    /// Brings every recipe food up to date with the recipe book and the saved recipes: run after every
    /// recipe change here and after every sync, so an edit made on another device (an older build
    /// refreshes nothing) is caught up too. See `RecipeFoodSync.synced(foodItems:recipes:referenceFoods:)`.
    func syncRecipeFoods() {
        diary.syncRecipeFoods(alsoConsidering: savedRecipeService.savedRecipes)
    }

    /// Turns multipart recipes into separate recipes (pick P07a), then brings recipe foods up to date:
    /// run at launch and after every sync, when an update first meets this device's multipart recipes
    /// or another device's arrive. Not on a save, so a recipe saved in parts is converted at the next
    /// launch or sync, never under the editor that saved it.
    func migrateRecipePartsAndSync() {
        if diary.migrateRecipeParts() > 0 {
            webImageAttemptDefaults.set(true, forKey: Self.recipePartsMigratedNoteKey)
        }
        syncRecipeFoods()
    }

    /// Device-local: the recipe book still owes "Your recipe parts are now their own recipes."
    private static let recipePartsMigratedNoteKey = "recipeBook.partsMigratedNotePending"

    /// Device-local latch: this device has read the steps of the recipes saved before step tags.
    static let recipeStepTagsReadKey = "recipeBook.stepTagsRead.v1"

    /// Reads the steps of every saved recipe once per device (step tags, 2026-11-30): the recipe book's
    /// and the saved web recipes', each through `RecipeStepTagsMigration` (which fills only the tags a
    /// step lacks), saving only the recipes whose steps changed, each by its normal route (the snapshot
    /// save, the saved recipe's own row), `updatedAt` untouched. Logged meals are never touched.
    /// `reading` is the step reader; a test may pass another.
    func readRecipeStepTagsOnce(reading: ([RecipeStep]) -> [RecipeStep] = RecipeStepReader.filled) {
        guard !webImageAttemptDefaults.bool(forKey: Self.recipeStepTagsReadKey) else { return }
        let book = RecipeStepTagsMigration.migrated(recipes, reading: reading)
        if !book.changed.isEmpty {
            diary.rewriteRecipes(book.changed)
        }
        let saved = RecipeStepTagsMigration.migrated(savedRecipeService.savedRecipes, reading: reading)
        for recipe in saved.changed {
            savedRecipeService.update(recipe)
        }
        webImageAttemptDefaults.set(true, forKey: Self.recipeStepTagsReadKey)
        FernletAuditLog.log("recipe.stepTags.read", context: [
            "book": String(book.changed.count), "saved": String(saved.changed.count)
        ])
    }

    /// Whether the recipe book shows the one-time note about converted parts (pick P07a).
    var showsRecipePartsMigratedNote: Bool {
        webImageAttemptDefaults.bool(forKey: Self.recipePartsMigratedNoteKey)
    }

    /// Dismisses that note for good on this device.
    func dismissRecipePartsMigratedNote() {
        webImageAttemptDefaults.removeObject(forKey: Self.recipePartsMigratedNoteKey)
    }

    /// Makes sure the rows a save is about to resolve that were picked as recipes find their recipe
    /// foods, so a picked recipe never becomes a custom ingredient of the same name.
    private func ensureRecipeFoods(for rows: [ManualRecipeIngredientInput]) {
        let picked = rows.compactMap(\.selectedFoodItemId)
        guard !picked.isEmpty else { return }
        diary.ensureRecipeFoods(for: picked, alsoConsidering: savedRecipeService.savedRecipes)
    }

    /// The recipes in the book that use `recipe` as an ingredient: the "Used in" line on save and the
    /// delete confirmation (owner picks P05a, P06a).
    func recipesUsing(_ recipe: RecipeDefinition) -> [RecipeDefinition] {
        diary.recipesUsing(recipe.id)
    }

    /// Every recipe the editor may look up by id: the book and the saved recipes.
    var allRecipesForNesting: [RecipeDefinition] { recipes + savedRecipeService.savedRecipes }

    /// The saved recipes the recipe editor may offer as an ingredient of `editing` (nil for a recipe not
    /// saved yet): every recipe except `editing` itself and those that would loop or nest past three
    /// levels (owner picks P03a, P10a).
    func recipeIngredientChoices(editing: UUID?) -> [RecipeDefinition] {
        let all = allRecipesForNesting
        let graph = RecipeNestingGraph(recipes: all)
        return RecipeIngredientChoices.usable(from: all.filter { $0.id != editing }, editing: editing, graph: graph)
    }

    /// Makes `recipe`'s recipe food now, so an editor row picked as that recipe resolves its numbers
    /// before the save; returns it, or nil when the recipe's own lines do not resolve. A recipe food the
    /// person then leaves unused is removed by the next `syncRecipeFoods()`.
    func prepareRecipeFood(for recipe: RecipeDefinition) -> FoodItem? {
        diary.ensureRecipeFoods(for: [recipe.id], alsoConsidering: savedRecipeService.savedRecipes)
        return foodCatalog.items(ids: [recipe.id]).first
    }

    /// The foods the recipe editor's `rows` are bound to: the catalog's, plus, for a row picked as a
    /// saved recipe whose recipe food is not stored just now, that food made on the spot and not
    /// stored. A recipe food is kept only while a saved recipe uses its recipe, so the one
    /// ``prepareRecipeFood(for:)`` made for a row not saved yet is dropped by any ``syncRecipeFoods()``
    /// that runs under the open editor (an iCloud change, a scanner page pushed over the editor, "Make
    /// a recipe for it"); read through here, the row keeps its numbers and Save stays available, and
    /// the save makes the food again (`ensureRecipeFoods`).
    func recipeEditorFoods(for rows: [ManualRecipeIngredientInput]) -> [FoodItem] {
        let ids = Array(Set(rows.compactMap(\.selectedFoodItemId)))
        let found = foodCatalog.items(ids: ids)
        guard found.count < ids.count else { return found }
        return found + diary.unstoredRecipeFoods(for: ids, alsoConsidering: savedRecipeService.savedRecipes)
    }

    /// Why ``prepareRecipeFood(for:)`` returned nil for `recipe`: the reason a recipe pick shows
    /// instead of doing nothing (`RecipeFoodRefusalAlert`).
    func recipeFoodGap(for recipe: RecipeDefinition) -> RecipeFoodGap? {
        RecipeFood.gap(in: recipe, foodItems: foods(of: recipe))
    }

    /// Saves a recipe's "Makes" amount (owner pick P02a), in whichever half of the book holds it: a book
    /// recipe through `DiaryStore.setRecipeMakes`, a saved or web one merged into its live row (the amount
    /// sheet asks what a web recipe weighs too; owner, 2026-12-03).
    func setRecipeMakes(_ makes: RecipeYield?, forRecipeID recipeID: UUID) {
        takeHouseholdWords()
        guard let held = allRecipesForNesting.first(where: { $0.id == recipeID }), held.makes != makes?.validated else { return }
        if var live = savedRecipeService.savedRecipes.first(where: { $0.id == recipeID }) {
            live.makes = makes?.validated
            updateSavedRecipe(live)
        } else {
            diary.setRecipeMakes(makes, forRecipeID: recipeID)
        }
        noteBookAct(.saved(recipeID))
    }

    /// What a saved recipe's rows teach this device, remembered by every recipe save above: the
    /// person's own "grams in one" its rows were counted in (F4b, `RecipePortionGramsMemory`), and the
    /// foods they picked lower in the list for words they typed (F9b, ``RecipeSearchPick``), kept as
    /// recipe picks in the correction memory so the next recipe search for those words puts them first.
    private func rememberRecipeSave(_ inputs: [ManualRecipeIngredientInput]) {
        RecipePortionGramsMemory.remember(from: inputs, defaults: recipePortionGramsDefaults)
        rememberFoodSearchCorrections(RecipeSearchPick.corrections(from: inputs))
    }

    /// The person's own "grams in one" for `foodItemID`, newest first — what the recipe editor offers
    /// under "Your size" (F4b, `RecipePortionGramsMemory`).
    func rememberedPortionGrams(for foodItemID: UUID) -> [RecipeHouseholdMeasure] {
        RecipePortionGramsMemory.measures(for: foodItemID, defaults: recipePortionGramsDefaults)
    }

    // MARK: - F4 ingredient substitution (fork on explicit save; decision §11.4)

    /// The numbered catalog candidate pool a substitution is chosen from — the same seam the meal
    /// resolver uses (`FoodCatalog.candidates`), seeded here with the name of the ingredient being
    /// replaced. Numbered so the model can pick BY NUMBER and code binds; never a source of quantities.
    /// Ranked for a recipe line (`.ingredientIdentity`, ingredient-search round F5): rows that ARE an
    /// ingredient lead each sub-phrase, where the meal resolver's own pool keeps the standard order.
    func substitutionCandidates(forIngredientNamed name: String, limit: Int = 12) -> [FoodSelectionCandidate] {
        foodCatalog.candidates(for: name, limit: limit, ranking: .ingredientIdentity)
    }

    /// On-device AI substitution suggestions (standard tier, USER-INVOKED), routed through the shipped
    /// `aiGate`. The model proposes substitute food NAMES from world knowledge; each is rebound here
    /// through the local catalog (`foodCatalog.candidates(for:)`) — CODE supplies the real `FoodItem` +
    /// its macros, the model never does. A proposal that is `replaced` itself is dropped. Returns `nil` when AI didn't run (off / resting / incapable) or
    /// no proposed name resolved — the sheet then shows only its always-present manual catalog-search
    /// list (the deterministic path). `foodCatalog` is thread-safe (`@unchecked Sendable`), so the
    /// resolver is safe to invoke off the main actor from inside the model stage.
    func aiSubstitutionSuggestions(
        recipeName: String,
        ingredientName: String,
        replacing replaced: FoodItem
    ) async -> [IngredientSubstitutionSuggestion]? {
        let payload = IngredientSubstitutionPayload(
            recipeName: recipeName,
            ingredientToReplace: ingredientName,
            promptLanguage: AIPromptLanguage.forApp()
        )
        let catalog = foodCatalog
        return (try? await FoundationIngredientSubstitutionModel.suggest(
            payload,
            replacing: replaced,
            gate: aiGate,
            resolve: { catalog.candidates(for: $0, limit: 3, ranking: .ingredientIdentity) }
        )) ?? nil
    }

    /// What the model is told of a swap in `recipe`: its name and the ingredient's. Words somebody else in a household wrote
    /// (theirs, a copy or a version of one) are theirs to have chosen, and a name can hold an instruction: of such a recipe
    /// only an ingredient out of Fernlet's own catalog goes, by the catalog's name. Nil asks nothing, and the
    /// catalog's own list is there as always. The ingredient goes in plain words (`PlainFoodName`): "egg" and
    /// not "Egg, whole, raw", which the model refuses.
    static func substitutionNames(in recipe: RecipeDefinition, replacing food: FoodItem) -> (recipe: String, ingredient: String)? {
        let ingredient = PlainFoodName.plain(food)
        guard recipe.isFromAHousehold else { return (recipe.name, ingredient) }
        return food.source.isBundledReference ? ("not given", ingredient) : nil
    }

    /// Persists an F4 substitution FORK for a BLOB (manual) recipe — the source lives in `diary.recipes`,
    /// so the fork does too. The source recipe is untouched; the fork carries `parentRecipeID`. Called
    /// only on explicit user save from the substitution preview.
    func addForkedRecipe(_ recipe: RecipeDefinition) {
        takeHouseholdWords()
        // A swap made in somebody else's recipe (step 2d): the foods only the household supplies become the person's own,
        // and the words stay marked as somebody else's.
        var recipe = adoptingHouseholdFoods(in: recipe)
        // As it was when the swap was opened, though it may be gone since. A recipe a friend sent keeps its own mark.
        if let parent = recipe.parentRecipeID.flatMap({ household.recipes.resolved($0) ?? recipeShown($0) }),
           parent.place == .household ? parent.isPeerSupplied : parent.recipe.isFromAHousehold { recipe.markFromAHousehold() }
        diary.insertRecipe(recipe)
        noteBookAct(.created([recipe.id]))
    }

    /// Persists an F4 substitution FORK for a SAVED (Core Data / `SavedRecipeRecord`) recipe, so the fork
    /// lands in the same store as its source. Only reachable for a structured saved recipe (web imports
    /// have no structured ingredients to swap, so the swap affordance never appears for them).
    ///
    /// NOTE (forward plumbing, currently unexercised — review 2026-07-25 #5): every writer into
    /// `savedRecipeService` today produces a web-import (`webImport != nil`), and Swap is gated on
    /// `RecipeScaling.isScalable`, which requires `webImport == nil`. So no saved recipe is swappable yet
    /// and this path never runs in production. It stays as ready plumbing for the first structured
    /// (payloadData) saved-recipe feature; that feature is the one to add saved-fork persistence coverage.
    func addForkedSavedRecipe(_ recipe: RecipeDefinition) {
        takeHouseholdWords()
        savedRecipeService.add(recipe)
        noteBookAct(.created([recipe.id]))
    }

    /// Saves a food typed or scanned in an editor. One typed under the name of a food the person has rewrites that
    /// food (`CustomIngredientUpsert`): an act on every shared recipe that uses it. `start` says whether a new one starts in
    /// the household: an ingredient typed into a recipe or a meal does not, unless the caller says it was scanned or added
    /// by hand as a food of its own.
    func saveCustomIngredient(_ ingredient: ManualRecipeIngredientInput, start: HouseholdFoodStart = .justMine) -> FoodItem? {
        notingNewFood(start) { notingCorrectedFoods { diary.saveCustomIngredient(ingredient) } }
    }

    /// A saved web product for `query` that is still fresh at `now` (roadmap G1); nil sends the caller
    /// to a new lookup, whose save refreshes the old row in place.
    func cachedWebImportedFoodProduct(for query: String, now: Date = Date()) -> FoodItem? {
        diary.cachedWebImportedFoodProduct(for: query, now: now)
    }

    // MARK: - Local correction memory (research §26 fix 1.10)

    /// Remembers the corrections a SAVED "Adjust meal" made — one per component the user replaced,
    /// pairing the text they searched with the food they chose — and republishes the alias snapshot so
    /// the next search for that text answers with their own choice first.
    ///
    /// Also the one funnel for recipe picks (F9b, origin `.recipePick`): a saved recipe's rows
    /// (`rememberRecipeSave(_:)`) and the swap sheet's "Save as new recipe". The memory applies the
    /// precedence — an ordinary pick never overwrites a correction.
    ///
    /// Called from a Save, never from the pick itself: a correction the user cancels out of must not
    /// teach the app anything. Device-local and never synced (see ``FoodSearchCorrectionMemory``).
    func rememberFoodSearchCorrections(_ corrections: [FoodSearchCorrection]) {
        guard !corrections.isEmpty else { return }
        FoodSearchCorrectionMemory.remember(corrections, defaults: foodSearchCorrectionDefaults)
        publishFoodSearchCorrectionAliases()
    }

    /// Pushes the persisted memory into `foodCatalog` — corrections as its search aliases, recipe picks
    /// as its recipe picks (F9b) — at launch, after every write, and after a forget (where it publishes
    /// EMPTY maps, so nothing forgotten keeps answering searches in the live process until relaunch).
    func publishFoodSearchCorrectionAliases() {
        foodCatalog.setSearchAliases(FoodSearchCorrectionMemory.aliases(defaults: foodSearchCorrectionDefaults))
        foodCatalog.setRecipeSearchPicks(FoodSearchCorrectionMemory.recipePicks(defaults: foodSearchCorrectionDefaults))
    }

    /// Forgets every remembered search correction and recipe pick (F9b) — and NOTHING else.
    ///
    /// The user-facing escape hatch for a surface that is otherwise invisible and permanent: a
    /// correction or pick is learned from one tap, is never listed anywhere, and has no per-entry
    /// undo, so "delete everything" was the only way to unlearn a mistake. Settings routes here
    /// through `DestructiveConfirmation` like every other data-destroying control.
    ///
    /// - Returns: how many searches were forgotten, of both origins, so the caller can say so rather
    ///   than claiming an outcome it did not check.
    @discardableResult func forgetAllFoodSearchCorrections() -> Int {
        let forgotten = FoodSearchCorrectionMemory.count(defaults: foodSearchCorrectionDefaults)
        FoodSearchCorrectionMemory.clearAll(defaults: foodSearchCorrectionDefaults)
        publishFoodSearchCorrectionAliases()
        FernletAuditLog.log("food.searchCorrections.forgotten", context: ["count": "\(forgotten)"])
        return forgotten
    }

    /// How many searches this device currently remembers an answer for — corrections and recipe picks
    /// (F9b) together — which drives the Settings row's count and lets it hide itself when there is
    /// nothing to forget.
    var foodSearchCorrectionCount: Int {
        FoodSearchCorrectionMemory.count(defaults: foodSearchCorrectionDefaults)
    }

    /// Saves a product read from a web page, as a food of the person's own. `start` says whether a new one starts in the
    /// household.
    @discardableResult func saveWebImportedFoodProduct(_ product: ImportedFoodProduct, start: HouseholdFoodStart = .shared()) -> FoodItem {
        let normalizedQuery = product.lookupQuery.map(FoodItemSearch.normalized)
        let queryTags = normalizedQuery.map { ["web-query:\($0)"] } ?? []
        var foodItem = FoodItem(
            name: product.name.trimmingCharacters(in: .whitespacesAndNewlines),
            brandSource: product.brand ?? product.sourceURL.host(),
            servingSize: 1,
            servingUnit: RecipeUnit.serving.rawValue,
            macros: product.macros,
            micronutrients: product.micronutrients,
            category: "web product",
            source: .aiResolved,
            dataType: .branded,
            sourceURL: product.sourceURL,
            servingDescription: product.servingSize,
            lastVerified: Date(),
            tags: (["web-import", product.sourceURL.host()].compactMap { $0 } + queryTags).sorted()
        )
        // Looked up again under its name: the row is refreshed in place, so what points at it goes on doing so.
        let normalizedName = FoodItemSearch.normalized(foodItem.name)
        // Not a copy a recipe took of somebody else's: that recipe keeps its numbers.
        if let held = foodItems.first(where: {
            $0.source == .aiResolved && !$0.isHouseholdCopy && FoodItemSearch.normalized($0.name) == normalizedName
        }) {
            foodItem.id = held.id
        }
        notingNewFood(start) {
            notingCorrectedFoods { diary.storeFoods([foodItem]) }
            return foodItem
        }
        return foodItem
    }

    /// Deletes a recipe of the book. One that is in the household goes for everyone: the screen says so first.
    func deleteRecipe(_ recipe: RecipeDefinition) {
        takeHouseholdWords()
        let users = recipesUsing(recipe).map(\.id)
        diary.deleteRecipe(recipe)
        syncRecipeFoods()
        noteBookAct(.deleted(recipe.id, rewritten: users))
        RecipeWebImageAttemptMemory.notePhoto(recipe.id, isPicked: nil, defaults: webImageAttemptDefaults)
        // The recipe's own photo is keyed by the recipe id, so it's cleaned up here rather than stranded.
        recipePhotoStore.delete(id: recipe.id)
    }

    // MARK: - Recipe photos (#1 — the user's OWN photo of a recipe, keyed by the recipe id)

    func recipePhotoData(for recipeID: UUID) -> Data? {
        recipePhotoStore.imageData(for: recipeID)
    }

    /// Deletes the recipe's sealed photo AND suppresses the recipe's web image (synced): deleting
    /// the picture is the user's stated intent about this recipe's picture, so a web-derived
    /// default must never resurrect behind it — on this device or, via the synced row, any other
    /// (a no-op for recipes with no `webImport`).
    func deleteRecipePhoto(for recipeID: UUID) {
        recipePhotoStore.delete(id: recipeID)
        RecipeWebImageAttemptMemory.notePhoto(recipeID, isPicked: nil, defaults: webImageAttemptDefaults)
        markRecipeWebImageSuppressed(recipeID)
        noteBookAct(.photo(recipeID))
    }

    #if canImport(UIKit)
    /// Seals the user's own photo for a recipe. Keyed by
    /// the recipe id so there's no separate id to thread through `RecipeDefinition`.
    func saveRecipePhoto(_ image: UIImage, for recipeID: UUID) -> Bool {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return false }
        return saveRecipePhoto(data: data, for: recipeID)
    }
    #endif

    /// Library-pick entry point mirroring `addProgressPhoto(data:)`: seals the picked JPEG `Data` straight
    /// through the store's bounded ImageIO downscale, so a full-resolution library pick isn't decoded into
    /// a giant bitmap just to be re-encoded. Fail-closed (false on non-image bytes or no key).
    func saveRecipePhoto(data: Data, for recipeID: UUID) -> Bool {
        guard recipePhotoStore.save(data, forID: recipeID) else { return false }
        RecipeWebImageAttemptMemory.notePhoto(recipeID, isPicked: true, defaults: webImageAttemptDefaults)
        noteBookAct(.photo(recipeID))
        return true
    }

    /// Seals a picture nobody here took or picked: one fetched from the recipe's page, or the one that came with a
    /// recipe from a friend or the household. Not an act, and it never goes to a household (step 2d, rule 5).
    func keepFetchedRecipePhoto(data: Data, for recipeID: UUID) -> Bool {
        guard recipePhotoStore.save(data, forID: recipeID) else { return false }
        RecipeWebImageAttemptMemory.notePhoto(recipeID, isPicked: false, defaults: webImageAttemptDefaults)
        return true
    }

    /// The photo of a recipe that the person took or picked on this device; `nil` for a fetched one, or none.
    func pickedRecipePhoto(for recipe: RecipeDefinition) -> Data? {
        guard RecipeWebImageAttemptMemory.photoIsPicked(recipe.id, defaults: webImageAttemptDefaults) else { return nil }
        return recipePhotoData(for: recipe.id)
    }

    /// Downloads a web-imported recipe's page picture and seals it as the recipe's default photo —
    /// one automatic attempt PER DEVICE (owner decision 2026-08-09, reversing the 2026-07-16 "no
    /// external image fetch" tester decision), with suppression synced: the photo bytes are
    /// device-local, so each device gets its own single attempt (``RecipeWebImageAttemptMemory``),
    /// while the user's intent that no web picture may ever be fetched
    /// (`RecipeWebImport.webImageSuppressed`) rides the synced row and wins everywhere.
    ///
    /// Called only from USER-PRESENT paths: the foreground paste-a-URL import, the first open of a
    /// recipe's detail page, and the post-"Re-import from source" refresh — never from the
    /// share-extension background queue drain. Entry gates: the recipe must carry an
    /// `imageURLString`, must not be suppressed (checked on the LIVE row, not just the caller's
    /// copy), must not have spent this device's one attempt, must not already be downloading (the
    /// paste-import task and the detail's first-open task can overlap), and must have no photo yet
    /// (the user's own picked photo always wins — finding one suppresses, synced). After the
    /// download the same conditions are RE-CHECKED before anything is written: the await suspends
    /// up to 15 s while the UI stays live, so the user may have picked a photo, deleted the recipe,
    /// or deleted its photo mid-download — their state always beats the late bytes. Cooperative
    /// cancellation (the detail's `.task` dies when the view pops) is the user navigating, not a
    /// failed fetch, so it does NOT consume the attempt; a genuine failure does. Downloaded bytes
    /// go through ``saveRecipePhoto(data:for:)`` — the sealed store's normalize pipeline (bounded
    /// downscale + JPEG re-encode, which strips EXIF). A failed image can never fail an import.
    /// - Returns: The sealed, stored photo bytes when the fetch landed, else `nil`. Discardable by
    ///   design (R7): every caller is fire-and-forget decoration — a missing image is a recipe
    ///   without a picture, and the attempt ledger (not the caller) owns the retry decision.
    @discardableResult
    func fetchRecipeWebImageIfNeeded(for recipe: RecipeDefinition) async -> Data? {
        guard let webImport = recipe.webImport,
              webImport.webImageSuppressed != true,
              let urlString = webImport.imageURLString,
              let url = URL(string: urlString) else { return nil }
        // Gate on CURRENT state, not just the caller's copy: the passed value can predate a
        // suppression stamped by another path, and two user-present paths can hold the same
        // not-yet-attempted copy (the in-flight set makes the overlap a single download).
        guard let live = savedRecipeService.savedRecipes.first(where: { $0.id == recipe.id }),
              live.webImport?.webImageSuppressed != true,
              !RecipeWebImageAttemptMemory.hasAttempted(recipe.id, defaults: webImageAttemptDefaults),
              !webImageFetchesInFlight.contains(recipe.id) else { return nil }
        guard recipePhotoData(for: recipe.id) == nil else {
            // The user already picked their own photo — never fetch behind it, and suppress
            // (synced) so the web image never resurrects if that photo is later deleted.
            markRecipeWebImageSuppressed(recipe.id)
            return nil
        }
        webImageFetchesInFlight.insert(recipe.id)
        defer { webImageFetchesInFlight.remove(recipe.id) }
        let downloaded = try? await RecipeWebImporter.downloadImage(from: url)
        if downloaded == nil, Task.isCancelled {
            // Cooperative cancellation — popping the detail mid-download — is navigation, not a
            // failed fetch: leave the attempt un-spent so the next open retries.
            return nil
        }
        RecipeWebImageAttemptMemory.recordAttempt(recipe.id, defaults: webImageAttemptDefaults)
        // Post-await re-validation: `FernletStore` is MainActor, so deletes, photo picks, and
        // suppressions interleave exactly at the download suspension. Re-check every condition the
        // entry checked — a recipe deleted mid-download must not get an orphaned sealed photo, and
        // a photo the user picked mid-download must never be overwritten.
        guard let downloaded,
              let current = savedRecipeService.savedRecipes.first(where: { $0.id == recipe.id }),
              current.webImport?.webImageSuppressed != true,
              recipePhotoData(for: recipe.id) == nil else { return nil }
        // R7: a failed seal means there is no photo to hand back — say so rather than re-reading the
        // store and returning whatever happens to be there.
        guard keepFetchedRecipePhoto(data: downloaded, for: recipe.id) else { return nil }
        return recipePhotoData(for: recipe.id)
    }

    /// Persists `webImageSuppressed = true` on the SAVED recipe with `recipeID`, via the
    /// saved-recipe update path (so the intent rides the per-row payload blob and syncs). Reads the
    /// service's CURRENT row rather than any caller-held copy, so a concurrent edit is never
    /// clobbered. No-op for unknown ids, recipes without a `webImport`, and already-suppressed rows.
    private func markRecipeWebImageSuppressed(_ recipeID: UUID) {
        guard var current = savedRecipeService.savedRecipes.first(where: { $0.id == recipeID }),
              var webImport = current.webImport,
              webImport.webImageSuppressed != true else { return }
        webImport.webImageSuppressed = true
        current.webImport = webImport
        updateSavedRecipe(current)
    }

    /// Re-runs the web importer for a saved recipe's source page and replaces the definition IN
    /// PLACE — the explicit, user-invoked refresh that the zero-network duplicate skip
    /// (``savedRecipe(matchingSourceURL:)``) points repeat imports at.
    ///
    /// The refreshed row **keeps the recipe's id**, which is the whole preservation story: the
    /// sealed photo is keyed by that id, so reusing it carries the photo across with no
    /// delete/migrate dance, and the same-id route through ``updateSavedRecipe(_:)`` never runs
    /// the supersede path (which deletes superseded rows' photos). The user's notes,
    /// `createdAt`, fork provenance, and `webImageSuppressed` state are carried too — see
    /// `RecipeDefinition.init(reimported:preserving:)` for the exact merge. A thrown import
    /// (bad URL, network failure, no recipe on the page) mutates NOTHING: the merge+update runs
    /// only after the fetch succeeds.
    /// - Returns: The refreshed definition now in the saved-recipe store, or `nil` when the
    ///   recipe was deleted while the fetch was in flight (nothing was persisted).
    func reimportSavedRecipeFromSource(_ recipe: RecipeDefinition) async throws -> RecipeDefinition? {
        guard let sourceURL = recipe.webImport?.sourceURL, sourceURL.isSafariPresentable else {
            throw RecipeWebImportError.invalidURL
        }
        let imported = try await RecipeWebImporter.importRecipe(
            from: sourceURL,
            catalog: foodCatalog,
            aiEnabled: settings.aiStatus != .off,
            userInvoked: true,
            gate: aiGate,
            translation: recipeTranslation
        )
        return applyReimportedRecipe(imported, to: recipe)
    }

    /// The no-network half of ``reimportSavedRecipeFromSource(_:)``, split out so tests can
    /// exercise the replace-and-preserve contract without a live fetch: merges the fresh import
    /// over the CURRENT saved row — re-resolved by id at write time, the same live-row rule as
    /// `markRecipeWebImageSuppressed(_:)`, so notes edited or suppression stamped during the
    /// multi-second fetch are preserved rather than reverted by the caller's stale snapshot — and
    /// persists it through the saved-recipe update path. The explicit re-import also re-arms THIS
    /// device's one automatic web-image attempt (the synced suppression, if any, still wins), so a
    /// transiently failed picture download is recoverable through the documented refresh
    /// affordance.
    /// - Returns: The refreshed definition, or `nil` when the recipe no longer exists (deleted
    ///   mid-flight) — nothing is persisted then, so the caller must not report success.
    func applyReimportedRecipe(_ imported: ImportedRecipe, to existing: RecipeDefinition) -> RecipeDefinition? {
        takeHouseholdWords()
        guard let live = savedRecipeService.savedRecipes.first(where: { $0.id == existing.id }) else {
            return nil
        }
        let refreshed = RecipeDefinition(reimported: imported, preserving: live)
        updateSavedRecipe(refreshed)
        RecipeWebImageAttemptMemory.clearAttempt(for: existing.id, defaults: webImageAttemptDefaults)
        noteBookAct(.saved(existing.id))
        return refreshed
    }

    // NOTE (deviation): macroTotals/micronutrientTotals(for:) STAY IN THE FACADE — app-target
    // `MealBuilder`.
    func macroTotals(for recipe: RecipeDefinition) -> MacroTotals {
        MealBuilder.macroTotals(for: recipe, foodItems: foods(of: recipe))
    }

    /// The recipe's own lines that add no nutrition, which leave its totals low (owner decision
    /// 2026-11-15; an amount that cannot be weighed since 2026-12-02; `RecipeNutritionGaps`).
    func linesWithoutNutrition(in recipe: RecipeDefinition) -> Int {
        // A sub-recipe's own empty lines count too (recipes as building blocks, design §3), read against
        // the foods those lines point at: the built-in rows are not among the person's own foods.
        let all = recipesForNesting(of: recipe)
        let graph = RecipeNestingGraph(recipes: all)
        let used = graph.descendants(of: recipe.id)
        let nested = used.isEmpty ? 0 : RecipeNutritionGaps.subRecipeGaps(
            in: recipe, graph: graph, recipesByID: recipesByIDForNesting(all),
            foodItems: foodCatalog.items(forRecipes: all.filter { used.contains($0.id) })
        ).reduce(0) { $0 + $1.lines }
        return nested + RecipeNutritionGaps.linesWithoutNutrition(in: recipe, foodItems: foods(of: recipe))
    }

    /// `recipe` as the hash-covered shares (Files, Shortcuts, Messages) send it: its sub-recipes' steps
    /// as labelled leading parts, so every reader sees them. The sub-recipes themselves go beside it
    /// (``recipeExchangePacket(for:includesNotes:)``; recipes as building blocks, design §9).
    func sharingDefinition(for recipe: RecipeDefinition) -> RecipeDefinition {
        let all = allRecipesForNesting
        return recipe.flattenedForSharing(graph: RecipeNestingGraph(recipes: all), recipesByID: recipesByIDForNesting(all))
    }

    /// How many steps a share of `recipe` would carry with its steps included (its own plus every
    /// sub-recipe's, as ``sharingDefinition(for:)`` flattens them), when that is more than any share
    /// can carry (`SharedRecipeLimits.maxSteps`; the wire refuses more). Nil within the limit. The
    /// Share screen refuses such a recipe up front and names the limit (release review 2026-11-18, F3).
    func shareStepOverflow(for recipe: RecipeDefinition) -> Int? {
        let count = sharingDefinition(for: recipe).steps?.count ?? 0
        return count > SharedRecipeLimits.maxSteps ? count : nil
    }

    func micronutrientTotals(for recipe: RecipeDefinition) -> Micronutrients {
        MealBuilder.micronutrientTotals(for: recipe, foodItems: foods(of: recipe))
    }

    func proximityRecipeSharePayload(for recipe: RecipeDefinition) -> ProximityRecipeSharePayload {
        // The recipes it uses travel with it (recipes as building blocks, pick P09a).
        let all = allRecipesForNesting
        let used = RecipeNestingGraph(recipes: all).descendants(of: recipe.id)
        let foods = foodCatalog.items(forRecipes: [recipe] + all.filter { used.contains($0.id) })
        var payload = RecipeShareCodec.proximityPayload(for: recipe, foodItems: foods, recipes: all)
        #if canImport(UIKit)
        // Attach the recipe's picture (the user's own pick or the web-derived default) as a
        // downscaled, size-capped JPEG so the receiving device gets it over the mesh and never
        // fetches the web for it. Decrypt + downscale happen HERE in the app target — ProximityKit
        // must never see the sealed store (S3 wall). No picture, or one that won't fit the wire
        // cap, simply ships without an image.
        if let photoData = recipePhotoData(for: recipe.id) {
            payload.imageJPEGData = RecipeShareCodec.wireImageJPEG(fromPhotoData: photoData)
        }
        #endif
        return payload
    }

    /// R3/R5 bounds for recipe payloads that arrive from OUTSIDE the app — pasted clipboard text and
    /// mesh shares. Each imported ingredient becomes a `foodItems` row inside the synced snapshot, so
    /// the count is the growth cap; the servings/quantity bounds keep a hostile payload from turning
    /// every later macro computation into a nonsense (or non-finite) number.
    enum RecipeImportLimits {
        /// Most ingredients one imported recipe may carry (extras are refused / dropped): the wire
        /// cap itself, which the editor (`RecipeLimits`), the decoders, the exchange validator and the
        /// web importer all hold, so a recipe Fernlet lets anyone build or send is one it imports whole.
        /// It was a second constant, 60, until 2026-10-16: a recipe of 61 to 100 ingredients was
        /// refused by paste, a nearby `.local` share, a Messages card and a Shortcuts file, and a
        /// nearby `.saved` share kept only its first 60 lines.
        static let maxIngredients = SharedRecipeLimits.maxIngredients
        /// Most servings one imported recipe may claim.
        static let maxServings = 100
        /// Largest per-ingredient quantity accepted from a share.
        static let maxQuantity: Double = 10_000
    }

    /// What accepting a proximity recipe share did — surfaced by the review sheet so the user
    /// learns whether a new recipe landed or their existing copy was kept.
    enum ProximityRecipeImportOutcome: Equatable {
        /// The share was imported as a new recipe with the given display name.
        case imported(name: String)
        /// The shared source page was already in the recipe book: the user's existing recipe —
        /// photo, notes, and all — was kept untouched (the owner's duplicate decision, matching
        /// the paste-import and queue-drain paths), and only the social signal was recorded.
        case alreadySaved(name: String)

        /// The display name of the recipe the outcome refers to, whichever case carries it.
        var name: String {
            switch self {
            case .imported(let name), .alreadySaved(let name): name
            }
        }
    }

    /// What the `.saved` arm of a proximity share produced: either the user's existing recipe was
    /// kept (the owner's duplicate decision) or a new one was added.
    private enum SavedProximityImport {
        /// The shared source page was already in the book; the local recipe was left untouched.
        case keptExisting(name: String)
        /// A new recipe was built from the payload and added to the book.
        case added(RecipeDefinition)
    }

    @discardableResult func importProximityRecipeShare(_ payload: ProximityRecipeSharePayload,
                                                       fromFingerprint fingerprint: String? = nil) throws -> ProximityRecipeImportOutcome {
        guard payload.format == "fernlet.proximity.recipe", payload.version == 1 else {
            throw RecipeImportError.unsupportedFormat
        }

        let importedName: String
        let importedRecipeID: UUID
        switch payload.recipe.kind {
        case .local:
            let imported = try importLocalProximityRecipe(payload.recipe.local)
            importedName = imported.name
            importedRecipeID = imported.id
        case .saved:
            switch try importSavedProximityRecipe(payload.recipe.saved) {
            case .keptExisting(let name):
                // The closeness signal still records: the friend did share, the user did accept.
                if let fingerprint { closenessLedger.recordShareAccepted(fingerprint: fingerprint) }
                return .alreadySaved(name: name)
            case .added(let recipe):
                importedName = recipe.name
                importedRecipeID = recipe.id
            }
        }
        // The picture rides the mesh so the receiver does NO web fetch: seal the sender's
        // downscaled JPEG into this device's own private recipe-photo store, keyed by the freshly
        // created recipe. Bytes above the wire cap are dropped before a single pixel is decoded
        // (a hostile peer doesn't get to pick our decode cost); the sealed store's normalize
        // pipeline bounds and re-encodes whatever is accepted. Best-effort — a bad image never
        // fails the recipe import, but a seal that fails is logged rather than vanishing.
        if let imageData = payload.imageJPEGData,
           imageData.count <= ProximityRecipeSharePayload.maxImageBytes,
           recipePhotoData(for: importedRecipeID) == nil,
           !keepFetchedRecipePhoto(data: imageData, for: importedRecipeID) {
            FernletAuditLog.log("recipe.proximityShare.imageSealFailed")
        }
        // Accepting a friend's shared recipe feeds the closeness "share accepted" signal (day-capped).
        if let fingerprint { closenessLedger.recordShareAccepted(fingerprint: fingerprint) }
        return .imported(name: importedName)
    }

    /// The `.local` arm of a proximity share: re-encodes the payload and routes it through the
    /// shared `importRecipe(from:)` validation (caps + numeric sanity live there).
    private func importLocalProximityRecipe(_ localPayload: SharedRecipePayload?) throws -> RecipeDefinition {
        guard let localPayload else { throw RecipeImportError.invalidPayload }
        let data = try JSONEncoder().encode(localPayload)
        guard let text = String(data: data, encoding: .utf8) else { throw RecipeImportError.invalidPayload }
        return try importRecipe(from: text)
    }

    /// The `.saved` (web-import) arm of a proximity share: validates the peer-supplied payload,
    /// keeps an existing recipe for the same source page, otherwise builds and adds the recipe.
    private func importSavedProximityRecipe(_ savedPayload: SharedSavedRecipePayload?) throws -> SavedProximityImport {
        guard let savedPayload else { throw RecipeImportError.invalidPayload }
        let trimmedName = savedPayload.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw RecipeImportError.emptyRecipe }
        // R5: every number below is peer-controlled, and "clamp at or above zero" is NOT the whole
        // contract — an `Int.max` macro traps the moment `Macros.calories` adds it, and a 1e300
        // micronutrient traps in the day-detail row that renders it. So: servings and ingredient
        // COUNT capped, macros clamped into [0, maxMacroGrams], micronutrients sanitized. The
        // primary defence is `SharedSavedRecipePayload.init(from:)`, which rejects an out-of-range
        // payload at the wire; these clamps are belt-and-braces for a payload built in-process.
        let sanitizedSourceURLString = Self.sanitizedSharedSourceURLString(savedPayload.sourceURLString)
        // The owner's duplicate decision (2026-08-09) applies to the mesh path exactly as it
        // does to the paste-import and queue-drain paths: a share whose source page is already
        // in the book KEEPS the user's existing recipe. Without this, addSavedRecipe's
        // supersede would permanently delete the user's own sealed photo and replace their
        // edited notes with the sender's copy — an accept tap must never be destructive.
        if !sanitizedSourceURLString.isEmpty,
           let existing = savedRecipeService.recipe(matchingSourceURL: sanitizedSourceURLString) {
            return .keptExisting(name: existing.name)
        }
        let now = Date()
        let recipe = RecipeDefinition(
            name: trimmedName,
            servings: min(max(savedPayload.servings, 1), RecipeImportLimits.maxServings),
            ingredients: [],
            notes: savedPayload.summary.trimmingCharacters(in: .whitespacesAndNewlines),
            source: MealLogSource.webImport,
            createdAt: now,
            updatedAt: now,
            webImport: RecipeWebImport(
                sourceURLString: sanitizedSourceURLString,
                // R3: a peer's ingredient list is unbounded input riding into the synced snapshot.
                ingredientLines: Array(savedPayload.ingredients.prefix(RecipeImportLimits.maxIngredients)),
                macros: Macros(
                    protein: min(max(savedPayload.protein, 0), SharedRecipeLimits.maxMacroGrams),
                    carbs: min(max(savedPayload.carbs, 0), SharedRecipeLimits.maxMacroGrams),
                    fat: min(max(savedPayload.fat, 0), SharedRecipeLimits.maxMacroGrams),
                    // The serving's alcohol, when the sender's recipe has some (absent from older
                    // peers): clamped like the three grams, counted in calories, shown nowhere.
                    alcohol: min(max(savedPayload.alcohol ?? 0, 0), SharedRecipeLimits.maxMacroGrams),
                    // And the fibre its carbohydrate holds, by the same rule.
                    fiber: min(max(savedPayload.fiber ?? 0, 0), SharedRecipeLimits.maxMacroGrams)
                ),
                micronutrients: savedPayload.micronutrients.sanitizedForImport(),
                // A mesh-received recipe must never web-fetch: the wire carries no image URL
                // (imageURLString stays nil) AND the fetch is pre-suppressed, so even a
                // future field addition can't quietly turn receivers into fetchers.
                imageURLString: nil,
                webImageSuppressed: true,
                // ...and the same rule for the SOURCE LINK: a peer-chosen host must not be
                // contacted on detail-appear by the connection pre-warm. An explicit tap on the
                // link is the consent point (Docs/No-Tracking-Wall.md §4b).
                sourceIsPeerSupplied: true
            ),
            // F5: preserve ordered cooking steps a peer sent (nil on older peers that carry none).
            steps: Self.sanitizedSharedSteps(savedPayload.steps)
        )
        addSavedRecipe(recipe)
        return .added(recipe)
    }

    /// Sanitizes a shared source link in place rather than rejecting the whole recipe (matching how
    /// the name/summary are trimmed). A peer can send any string here — a file:///, javascript:,
    /// tel:, or schemeless value would later crash the in-app Safari sheet
    /// (SFSafariViewController only accepts http/https). Anything that isn't a real web link is
    /// blanked to "no source"; an empty/absent string was always allowed and stays allowed.
    private static func sanitizedSharedSourceURLString(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              url.isSafariPresentable else { return "" }
        return trimmed
    }

    /// Normalizes cooking steps arriving over a share/mesh wire (F5) via the shared domain sanitizer:
    /// trims text, drops blank steps, clamps a non-positive duration to nil, and yields nil when nothing
    /// survives — so a peer that sent no (or only empty) steps produces a stepless recipe, not an empty `[]`.
    /// Then fills each tag a step arrived without (method, time, heat; 2026-11-30) from its words
    /// (`RecipeStepReader.filled`): an older peer sends none, and a tag the sender set is kept.
    static func sanitizedSharedSteps(_ steps: [RecipeStep]?) -> [RecipeStep]? {
        RecipeStepSanitizer.sanitized(steps).map(RecipeStepReader.filled)
    }

    @discardableResult func importRecipe(
        from text: String,
        id importedRecipeID: UUID? = nil
    ) throws -> RecipeDefinition {
        let payload = try RecipeShareCodec.decodePayload(from: text)
        let trimmedName = payload.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, payload.servings > 0, !payload.ingredients.isEmpty else {
            throw RecipeImportError.emptyRecipe
        }
        // R3/R5: the text is pasted clipboard content or a mesh `.local` payload — unbounded and
        // unvalidated. Refuse an oversized payload at the entry point (each ingredient becomes a
        // `foodItems` row riding the synced snapshot), and refuse a non-finite quantity, which
        // `max(_:0.01)` would otherwise pass straight through into every serving computation.
        guard payload.ingredients.count <= RecipeImportLimits.maxIngredients,
              payload.servings <= RecipeImportLimits.maxServings,
              payload.ingredients.allSatisfy({ $0.quantity.isFinite }) else {
            throw RecipeImportError.invalidPayload
        }
        // A recipe already here under this id stays as it is, so nothing it uses is saved beside it.
        if let held = recipes.first(where: { $0.id == importedRecipeID }) { return held }

        let now = Date()
        // Sub-recipes first, deepest first (recipes as building blocks, pick P09a): each becomes a
        // recipe of its own, or reuses the same recipe already here, so the lines naming it bind.
        var subRecipeIDs: [UUID] = []
        var created: [UUID] = []
        takeHouseholdWords()
        for sub in payload.subRecipes ?? [] {
            if let existing = matchingRecipe(for: sub) {
                subRecipeIDs.append(existing.id)
                continue
            }
            let recipe = importedRecipe(from: sub, id: UUID(), subRecipeIDs: subRecipeIDs, now: now)
            diary.insertRecipe(recipe)
            subRecipeIDs.append(recipe.id)
            created.append(recipe.id)
        }
        let imported = importedRecipe(from: payload, id: importedRecipeID ?? UUID(), subRecipeIDs: subRecipeIDs, now: now)
        diary.insertRecipe(imported)
        // The recipe foods its sub-recipe lines need. A multipart share stays in parts until the next
        // launch or sync converts it (`migrateRecipePartsAndSync`), like a recipe saved in parts.
        syncRecipeFoods()
        noteBookAct(.created(created))
        noteBookAct(.cameIn(imported.id))
        return imported
    }

    /// One shared recipe as this device stores it: each ingredient minted as an imported food, except a
    /// line naming a sub-recipe (``SharedRecipeIngredient/subRecipeIndex``), which uses that recipe by
    /// the serving. The sub-recipes' labelled step parts are dropped: their steps now come from the
    /// sub-recipes themselves.
    private func importedRecipe(
        from payload: SharedRecipePayload, id: UUID, subRecipeIDs: [UUID], now: Date
    ) -> RecipeDefinition {
        var foods: [FoodItem] = []
        let recipeIngredients = payload.ingredients.map { ingredient in
            let quantity = min(max(ingredient.quantity, 0.01), RecipeImportLimits.maxQuantity)
            if let index = ingredient.subRecipeIndex, subRecipeIDs.indices.contains(index) {
                return RecipeIngredient(foodItemId: subRecipeIDs[index], quantity: quantity, unit: RecipeUnit.serving.rawValue)
            }
            let trimmedIngredientName = ingredient.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let unit = ingredient.unit.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? RecipeUnit.serving.rawValue : ingredient.unit
            let foodItem = FoodItem(
                name: trimmedIngredientName.isEmpty ? "Imported ingredient" : trimmedIngredientName,
                brandSource: "Imported recipe",
                servingSize: quantity,
                servingUnit: unit,
                // The line's alcohol and fibre ride with its three grams (absent from older senders and
                // from every line without any), so the imported recipe counts the sender's calories.
                macros: Macros(protein: max(ingredient.protein, 0),
                               carbs: max(ingredient.carbs, 0),
                               fat: max(ingredient.fat, 0),
                               alcohol: max(ingredient.alcohol ?? 0, 0),
                               fiber: max(ingredient.fiber ?? 0, 0)),
                micronutrients: Micronutrients(),
                category: "recipe ingredient",
                source: .manual,
                lastVerified: now,
                tags: ["recipe", "imported"],
                // The sender's fractional grams (paste text, mesh `.local`), already checked at
                // decode to round to exactly the whole-gram fields above. Absent from older senders.
                preciseMacros: ingredient.preciseMacros
            )
            foods.append(foodItem)
            return RecipeIngredient(foodItemId: foodItem.id, quantity: quantity, unit: unit)
        }
        diary.storeFoods(foods)
        // F5 steps (sanitized, nil when a peer sent none) and, for a multipart share, its parts
        // rebuilt from the partition with the flattening labels removed — one rule for every path.
        var layout = RecipeComponentImport.layout(for: payload, ingredientIDs: recipeIngredients.map(\.id))
        if let subs = payload.subRecipes, !subs.isEmpty {
            layout = Self.droppingSubRecipeParts(
                layout, named: Set(subs.map { RecipeComponentNaming.normalized($0.name, position: 0) }))
        }
        // Step tags (2026-11-30): the exchange packet and older senders carry none, so each tag a step
        // lacks is read from its words; one the sender set is kept. Ids are kept, so parts still match.
        layout.steps = layout.steps.map(RecipeStepReader.filled)
        return RecipeDefinition(
            id: id,
            name: payload.name.trimmingCharacters(in: .whitespacesAndNewlines),
            servings: payload.servings,
            ingredients: recipeIngredients,
            notes: payload.notes.trimmingCharacters(in: .whitespacesAndNewlines),
            source: RecipeDefinition.peerSuppliedSource,
            createdAt: now,
            updatedAt: now,
            steps: layout.steps,
            components: layout.components
        )
    }

    /// `layout` without the leading steps-only parts a sender wrote for its sub-recipes (named after
    /// them), which a receiver that imports the sub-recipes reads from those recipes instead.
    static func droppingSubRecipeParts(_ layout: RecipeComponentImport.Layout, named names: Set<String>) -> RecipeComponentImport.Layout {
        guard let components = layout.components else { return layout }
        let dropped = components.filter { $0.ingredientIDs.isEmpty && names.contains($0.name) }
        guard !dropped.isEmpty else { return layout }
        let droppedSteps = Set(dropped.flatMap(\.stepIDs))
        let kept = components.filter { part in !dropped.contains { $0.id == part.id } }
        let steps = (layout.steps ?? []).filter { !droppedSteps.contains($0.id) }
        var result = layout
        result.steps = steps.isEmpty ? nil : steps
        result.components = kept.count >= RecipeComponentLimits.minComponents ? kept : nil
        return result
    }

    /// A recipe already here that is the same as a shared sub-recipe: the same name, servings and
    /// ingredient lines (names, amounts and units). Reused instead of making a second copy (P09a).
    private func matchingRecipe(for payload: SharedRecipePayload) -> RecipeDefinition? {
        let name = FoodItemSearch.normalized(payload.name)
        let wanted = payload.ingredients.map { "\(FoodItemSearch.normalized($0.name))|\($0.quantity)|\($0.unit)" }
        return recipes.first { recipe in
            guard FoodItemSearch.normalized(recipe.name) == name, recipe.servings == payload.servings,
                  recipe.ingredients.count == wanted.count else { return false }
            let foods = foods(of: recipe)
            let lines = recipe.ingredients.map { line in
                let foodName = foods.first { $0.id == line.foodItemId }?.name ?? ""
                return "\(FoodItemSearch.normalized(foodName))|\(line.quantity)|\(line.unit)"
            }
            return lines == wanted
        }
    }

    func addTexture(_ body: String, tags: Set<TextureTag>) {
        diary.addTexture(body, tags: tags)
    }

    // A decoy shows no memories, and can't change or delete what it hides (FernletStore+DecoyLeftovers).

    func deleteMemory(_ memory: MemoryNote) {
        guard !duressSessionActive else { return }
        diary.deleteMemory(memory)
    }

    func updateMemory(_ memory: MemoryNote, category: String, text: String) {
        guard !duressSessionActive else { return }
        diary.updateMemory(memory, category: category, text: text)
    }

    /// G9-3 memory controls — forwards to `DiaryStore`, each audit-logged there by count only. Forget
    /// and Delete all also reach the private memories, but only while Private is open (and never in a
    /// decoy): see `FernletStore+PrivateMemories.swift`.
    ///
    /// - Returns: How many memories were forgotten, Core and private together.
    @discardableResult
    func forgetMemories(ids: Set<UUID>) -> Int {
        guard !duressSessionActive else { return 0 }
        return diary.forgetMemories(ids: ids) + forgetPrivateMemories(ids: ids)
    }

    /// Deletes every Core memory and, while Private is open, every private memory.
    ///
    /// - Returns: How many memories were deleted, Core and private together.
    @discardableResult
    func deleteAllMemories() -> Int {
        guard !duressSessionActive else { return 0 }
        return diary.deleteAllMemories() + deleteAllPrivateMemories()
    }

    func forgetPatterns() {
        guard !duressSessionActive else { return }
        diary.forgetPatterns()
    }

    /// "Let Fernlet remember". In a duress decoy it moves only the decoy's own switch: off deletes the
    /// patterns, and the memories too when asked.
    func setMemoryExtraction(enabled: Bool, deleteExisting: Bool) {
        guard !duressSessionActive else { return decoySwitches.remembers = enabled }
        diary.setMemoryExtraction(enabled: enabled, deleteExisting: deleteExisting)
    }

    /// Queues a meal-analysis retry; its note is a companion line, resolved for the user's term of
    /// address (the effective body profile's Sex).
    func queueMealRetry(_ meal: Meal, dayKey: String? = nil) {
        aiRetryQueueService.queueMealRetry(meal, dayKey: dayKey, addressing: effectiveUserProfile.sex.termOfAddress)
    }

    func clearRetryItem(_ id: UUID) {
        aiRetryQueueService.clear(id: id)
    }

    /// Whether a meal retry could reach the on-device model right now: the person's AI switch, this
    /// iPhone's Apple Intelligence, and today's budget, read through the gate WITHOUT charging a call.
    /// A retry that cannot reach the model only re-runs the same non-AI cascade and lands on the same
    /// rough guess (state-machine map 2026-11-30, `meal-ai-retry#1`), so the Food page's card hides and
    /// ``retryOldestMeal()`` does nothing while this is false. The queued meals stay queued (14-day
    /// limit) and come back the moment a retry could use AI (owner's pick, 2026-11-30).
    var mealRetryCanUseAI: Bool {
        aiGate.canDispatch(tier: .standard, userInvoked: true)
    }

    /// The count the Food page's retry card shows: the pending meal retries while a retry could use AI
    /// (``mealRetryCanUseAI``), else 0 so the card hides.
    var offeredMealRetryCount: Int {
        mealRetryCanUseAI ? pendingRetryCount : 0
    }

    /// Re-estimates the oldest meal logged on a rough guess (the Food page's "Retry oldest").
    ///
    /// State-machine map 2026-11-30, `meal-ai-retry#0`: the retry used to delete the meal (and with it
    /// the sealed photo on today's path, orphaning it on a past day's) and re-log `meal.name` with no
    /// meal type, so the meal came back without its photo, possibly in another slot, at the retry's
    /// time. Now the meal is re-resolved in its own slot, and only a better answer replaces it: the
    /// new rows keep the photo, the slot and the time it was logged (``retriedResolution(_:keeping:)``),
    /// and the photo is never deleted. The replaced guess leaves the recent meals with its day, so one
    /// log is offered once in Recent and counts once toward the usuals (owner, 2026-12-03). A retry that
    /// comes back with the same rough guess leaves the meal exactly as it was and drops the record: the
    /// model ran and had nothing better, so asking again would only churn. Nothing happens at all while
    /// a retry could not reach the model (``mealRetryCanUseAI``).
    ///
    /// Consumes only meal-payload records. Records of any other payloadType are left in the queue
    /// untouched — the sourceId-miss clear below must never fire for a non-meal record, or the first
    /// workout/recipe/daily-summary retry ever enqueued would be silently destroyed. Fallback meals can
    /// be queued for any date (back-filled logging), and the record carries the day it belongs to, so
    /// the meal is resolved and re-committed on that day.
    ///
    /// Still commits without a review (see ``addResolvedMeals(from:type:date:)``'s known gap).
    func retryOldestMeal() async {
        guard let record = aiRetryQueueService.oldestMealRetry else { return }
        guard mealRetryCanUseAI else { return }
        let dayKey = record.dayKey ?? todayKey
        guard let meal = loggedMeal(id: record.sourceId, on: dayKey) else {
            aiRetryQueueService.clear(id: record.id)
            return
        }
        let resolution = await resolveMeals(from: meal.name, type: meal.mealType, date: dayKey)
        guard Self.retryImproves(on: resolution) else {
            FernletAuditLog.log("meal.retry.stillRoughGuess", context: ["dayKey": dayKey])
            aiRetryQueueService.clearForSourceID(meal.id)
            return
        }
        // The resolution awaited the model: a meal edited or removed meanwhile keeps what the person
        // did.
        guard loggedMeal(id: meal.id, on: dayKey) == meal else { return }
        // R7: the past-day write can fail. If the rough guess is not actually removed, adding the
        // resolved meal below would leave BOTH rows on that day — so a failed removal aborts the retry
        // (the record stays queued) instead of duplicating the meal.
        var removed = false
        batchSnapshotPersistence {
            removed = diary.mutateDay(date: dayKey) { $0.meals.removeAll { $0.id == meal.id } }
            diary.rescoreSavedDay(for: dayKey)
        }
        guard removed else {
            FernletAuditLog.log("meal.retry.removeFailed", context: ["dayKey": dayKey])
            return
        }
        // The new rows take its place in the recent meals too: left there, one log would count as two.
        diary.forgetRecentMeal(id: meal.id)
        aiRetryQueueService.clearForSourceID(meal.id)
        commitResolution(Self.retriedResolution(resolution, keeping: meal), date: dayKey)
    }

    /// The meal with `id` as logged on `dayKey` (today's in-memory day, or a past day's stored row).
    private func loggedMeal(id: UUID, on dayKey: String) -> Meal? {
        let meals = dayKey == todayKey ? day.meals : loadDay(for: dayKey).meals
        return meals.first { $0.id == id }
    }

    /// Whether a retry's resolution is worth replacing the logged rough guess with: it must have meals,
    /// and must not be the keyword fallback again.
    nonisolated static func retryImproves(on resolution: MealResolution) -> Bool {
        !resolution.isFallback && !resolution.meals.isEmpty
    }

    /// The retry's resolution with every new row keeping what the person gave the original: its photo,
    /// its slot and the time it was logged. Pure, so the carry-over is pinned without a model.
    nonisolated static func retriedResolution(_ resolution: MealResolution, keeping original: Meal) -> MealResolution {
        var kept = resolution
        kept.meals = resolution.meals.map { resolved in
            var meal = resolved
            meal.photoID = original.photoID
            meal.mealType = original.mealType
            meal.loggedAt = original.loggedAt
            return meal
        }
        return kept
    }

    /// Seams for the stores `FernletStore` does not own but "delete everything" must still reach. Same
    /// shape as `worryBoxResetHook`. Wired in `ContentView`.
    ///
    /// `periodDataDeleteHook` / `intimacyDataDeleteHook` purge the sealed rows WITHOUT decrypting them,
    /// so they work while the app is locked. `healthKitSampleDeleteHook` deletes only the HealthKit
    /// samples Fernlet itself authored — no app can delete another app's samples.
    /// Each returns whether it actually cleared. `Bool` rather than `Void` because these are the most
    /// sensitive rows in the app and the confirm dialog promises they are gone — a hook that swallowed
    /// its own failure would let a wipe that left the journal behind report success.
    @ObservationIgnored var periodDataDeleteHook: (() -> Bool)?
    /// Stops the period store's background writers (the held legacy cycle import and a fill-on-read
    /// that began before the wipe) in the funnel's first leg — `PeriodTrackerStore.cancelBackgroundWriters()`,
    /// wired in `ContentView` (period-data design 2026-09-30, §8.4). Nil in an unwired test store,
    /// where there is no period store to stop.
    @ObservationIgnored var periodWritersStopHook: (() -> Void)?
    /// The two legacy cycle-import markers (period-data design 2026-09-30, §8.2–§8.4). "Delete
    /// everything" and the app-lock reset funnel set BOTH to done: a pending sample half would
    /// otherwise re-import, at the next Private open, the Apple Health copies the user chose to keep.
    /// Internal-settable ONLY so tests can point it at an isolated defaults suite.
    @ObservationIgnored var cycleLegacyImportLedger = CycleLegacyImportLedger(defaults: .standard)
    @ObservationIgnored var intimacyDataDeleteHook: (() -> Bool)?
    @ObservationIgnored var journalDataDeleteHook: (() -> Bool)?
    /// Returns whether the HealthKit delete cleared — and HOW it fell short when it didn't, for the same
    /// reason as the sealed hooks: `deleteAllAuthoredSamples` can hit an unexpected error that leaves
    /// authored samples behind, and a hook that swallowed that would let a wipe the dialog called
    /// complete keep them. `.accessRevoked` is distinct from `.failed` because it is not retryable —
    /// once share access is revoked only the Health app can remove Fernlet's samples, so the funnel
    /// names that path instead of inviting a retry that can only fail.
    @ObservationIgnored var healthKitSampleDeleteHook: (() async -> AuthoredSampleDeleteOutcome)?
    /// Deletes the day-blob copy sitting in the user's private CloudKit zone WITHOUT a live sync session
    /// — the "Stop syncing, keep cloud data" case, where sync is off so the per-row deletes below can't
    /// reach the server by propagating over a session. Returns whether it cleared. Wired in `ContentView`
    /// (the store does not own a CloudKit service). Invoked only when `cloudCopyKept` is set.
    @ObservationIgnored var cloudCopyDeleteHook: (() async -> Bool)?
    /// Asks iCloud which sealed backups it holds, by their commit records' existence
    /// (`CloudKitDataService.sealedBackupPresence()`), so wipe leg 2 deletes what is THERE and not only
    /// what this install's switches name (bug confirmation 2026-10-15 §2): the switches are device-only,
    /// so a new iPhone's start off and the old phone's backups survived its "delete everything". Wired in
    /// `ContentView`. Nil (an unwired test store) finds nothing, and so does a probe that throws — the
    /// switches still drive their legs, and with no iCloud account there is no private database to hold
    /// a backup.
    @ObservationIgnored var sealedBackupPresenceHook: (@MainActor () async throws -> SealedBackupPresence)?
    /// Deletes the LEGACY direct-CloudKit records — the record types written by builds that talked to
    /// CloudKit themselves rather than through `NSPersistentCloudKitContainer`.
    ///
    /// Its own hook, and unconditional, because neither existing cloud leg reaches them.
    /// `cloudCopyDeleteHook` above is gated on "stop syncing, keep the copy", and a LIVE sync deletes
    /// the server copy only by PROPAGATING the local row deletes — which the mirror can do only for
    /// the `CD_`-prefixed types it wrote. A legacy record has no local row behind it, so on the
    /// commonest configuration of all (sync on) meal, journal, workout, hygiene, hydration and sleep
    /// records from an old install survived "delete everything" with nothing left able to name them.
    ///
    /// Reported with `== false` like `sealedStoreRebuildHook`, not the row hooks' `!= true`: a nil
    /// hook is an unwired TEST store, and every test that drives the real funnel would otherwise
    /// report an incomplete wipe. Production wiring is pinned by the `ContentView` seam scan in
    /// `PrivacyWipeCoverageTests`.
    @ObservationIgnored var legacyCloudRecordDeleteHook: (() async -> Bool)?
    /// Purges the pending-narrative buffer — cycle notes written while the app was LOCKED, sealed under a
    /// device key and parked in a file until the next unlock can file them.
    ///
    /// This is its own hook rather than part of `periodDataDeleteHook` because it is a different store
    /// with a different key: the narrative repositories drop Core Data rows, and the buffer is a file
    /// that no amount of row-deleting reaches. `FernletLockService.reset()` used to purge it, and this
    /// funnel deliberately does not call `reset()` (the app lock survives a wipe by product decision) —
    /// so without this, replacing `reset()` with the row hooks SILENTLY DROPPED the buffer purge, and a
    /// note written while locked would be re-inserted into the emptied store on the next unlock.
    @ObservationIgnored var pendingNarrativeBufferPurgeHook: (() -> Bool)?
    /// Destroys and re-creates the sealed `FernletPrivate` store FILE after the row hooks above have
    /// emptied it — the physical half of the crypto-erasure baseline (Option B,
    /// e6a3b48:Docs/Plan-Security-Hardening-OpusTrack-2026-08-10.md §6).
    ///
    /// Row-delete is not erasure: SQLite frees the pages, the history prune clears the shadow
    /// tables, and neither checkpoints the WAL or vacuums the freelist — so the just-deleted
    /// ciphertext can linger in `-wal` frames and freed pages until they are reused. This hook
    /// removes the file that residue lives in (and the `_SUPPORT` external-blob directory beside
    /// it). Like the row hooks it is KEYLESS — no decrypt, no re-wrap — so it runs while the app is
    /// locked, which is the primary delete path.
    ///
    /// Honest limits, because the confirm dialog's promises have to be true: in THIS funnel the
    /// app-lock content key survives by design, so the claim is "no live ciphertext, and any
    /// physical residue is class-key-protected and key-bound" — NOT "crypto-erased". The fully
    /// honest erase is `FernletLockService.reset()` (Settings → Reset app lock, and the duress WIPE
    /// built on the same seam), which destroys the key as well.
    ///
    /// Reported with `== false`, not the row hooks' `!= true`: a nil hook here means an unwired
    /// TEST store, and unlike the row hooks the wipe is not incomplete without it — the rows are
    /// already gone, this is the residue layer on top. Production wiring is enforced separately, by
    /// the `ContentView` seam scan in `PrivacyWipeCoverageTests`.
    @ObservationIgnored var sealedStoreRebuildHook: (() -> Bool)?
    /// The MAIN (synced) store's counterpart to `sealedStoreRebuildHook`: removes the deleted-row
    /// residue from the Core Data file after `repository.purgeAllPersistedData()` has emptied it.
    ///
    /// Deliberately NOT the same mechanism, and the difference is a correctness argument rather than
    /// a preference. The sealed store is local-only, so destroying its file loses nothing. This store
    /// is mirrored by `NSPersistentCloudKitContainer`, whose export queue is persistent history
    /// INSIDE that file — at the moment the wipe finishes, the deletes it just made may not have
    /// reached the server yet. Destroying the file would discard that queue, strand the server copy
    /// with nothing left able to address it, and let the fresh empty store import it all back. So the
    /// wired implementation checkpoints and vacuums instead (`PersistenceController
    /// .compactStoreAfterWipe()`), which preserves the queue and the mirror metadata.
    ///
    /// `== false` like the sealed hook, and for the same reason: a nil hook is an unwired test store,
    /// and the rows are already gone — this is the residue layer on top. Honest limits are the sealed
    /// hook's: logical residue only, never a claim about physical flash blocks.
    @ObservationIgnored var mainStoreRebuildHook: (() async -> Bool)?
    /// Deletes the household from this phone and writes down what the iCloud account still owes
    /// (``HouseholdWipe``). Returns whether everything on this phone is gone. A hook so that a test's
    /// wipe never reaches the simulator's real store or keychain.
    @ObservationIgnored var householdWipeHook: (() async -> Bool)?
    /// Writes down whose account still holds the household, BEFORE the household open here is closed: closing it deletes
    /// the file that says so (``HouseholdWipe/begin(silently:)``).
    @ObservationIgnored var householdWipeBeginsHook: (() -> HouseholdWipeNote)?
    /// What ``householdWipeBeginsHook`` found, for ``householdWipeHook``; only while a wipe runs.
    @ObservationIgnored var householdWipeNote: HouseholdWipeNote?
    /// Returns storage preferences to first-launch defaults. A hook because the preferences store is
    /// app-scoped, not owned by `FernletStore`.
    ///
    /// `keepSealedBackupFlags` is passed when a sealed-backup deletion FAILED. Those flags are what
    /// `hasSealedBackup` consults to decide there is a backup worth deleting, so clearing them after a
    /// failure would make the failure permanent: the retry the alert invites would find the flags false,
    /// skip the payload, and leave the backup in iCloud with nothing left to point at it.
    ///
    /// `keepCloudCopyFlag` plays the same role for `cloudCopyKept`: passed when the kept-cloud-copy delete
    /// failed, so a retry still knows there is a copy in iCloud to remove.
    ///
    /// Returns whether the reset ran — `Bool` like the other hooks, so an unwired funnel reports
    /// "your storage settings" instead of silently leaving the preferences (Health grants, backup
    /// flags) as they were.
    @ObservationIgnored var storagePreferencesResetHook: ((_ keepSealedBackupFlags: Bool, _ keepCloudCopyFlag: Bool) -> Bool)?

    /// Fired immediately after `deleteAllData` rotates this device's proximity identity, so anything
    /// bound to the OLD identity key can be reconciled.
    ///
    /// Exists for one binding today, and it is a data-loss one: the duress recovery blob is sealed
    /// with this device's long-term key-agreement key mixed into the derivation, and the custodian
    /// opens it with the live one. "Delete everything" deliberately KEEPS the app lock (and with it
    /// the enrollment rows and the content key), so without this the phone would go on offering — and
    /// firing — `DuressMode.recoveryLock` over a blob that can never be opened again. Wired in
    /// `ContentView` to `DuressRecoveryCoordinator.reconcileEnrollmentWithLocalIdentity()`.
    ///
    /// Returns nothing and reports no incomplete store: a missed reconcile costs a stale enrollment
    /// the launch-time reconcile will catch, never a byte of the user's data.
    @ObservationIgnored var identityRotatedHook: (() -> Void)?

    /// Persists a per-payload re-upload deferral into `StoragePreferences` so the obligation survives
    /// relaunch. A hook (like `storagePreferencesResetHook`) because the preferences store is
    /// app-scoped: writing through a second `StoragePreferencesStore` instance would leave the app's
    /// observable copy stale, and its next `update` would clobber the flag. Unwired (tests) the deferral
    /// stays session-only, as before.
    @ObservationIgnored var sealedBackupDeferralPersistHook: ((Bool, SealedBackupPayloadType) -> Void)?

    /// Clears the persisted "a retired payload's copy may still be in iCloud" marker once the
    /// retirement sweep has deleted that copy (`StoragePreferences.sealedBackupSensitiveNotesEnabled`
    /// for the retired `.sensitiveNotes`). A hook for the same reason as
    /// `sealedBackupDeferralPersistHook`: the preferences store is app-scoped. Unwired (tests), the
    /// marker simply stays set and the next pass re-runs an idempotent delete.
    @ObservationIgnored var retiredSealedBackupClearedHook: ((SealedBackupPayloadType) -> Void)?

    /// The Sealed backups wipe leg 2 deletes: each payload this install's switches say may have a copy
    /// up there, and each payload iCloud was found to hold whatever the switches say (bug confirmation
    /// 2026-10-15 §2). A pure function of its two inputs.
    static func sealedBackupPayloadsToDelete(
        preferences: StoragePreferences,
        found: SealedBackupPresence
    ) -> [SealedBackupPayloadType] {
        SealedBackupPayloadType.allCases.filter { hasSealedBackup($0, preferences) || found.payloads.contains($0) }
    }

    /// Wipe leg 2's probe through ``sealedBackupPresenceHook``: what iCloud holds, or nothing found when
    /// the hook is unwired or the probe throws (audited, never fatal — the switches still drive their
    /// legs).
    private func sealedBackupsFoundInICloud() async -> SealedBackupPresence {
        guard let probe = sealedBackupPresenceHook else { return SealedBackupPresence() }
        do {
            return try await probe()
        } catch {
            FernletAuditLog.log("deleteAll.sealedBackupProbeFailed", context: ["errorType": "\(type(of: error))"])
            return SealedBackupPresence()
        }
    }

    /// Whether a sealed backup of this payload may be uploaded — i.e. whether "delete everything" has
    /// anything to remove. Lives here rather than on `StoragePreferences` because that type is Layer 0
    /// and cannot see `SealedBackupPayloadType`, which is defined above it in `CloudKitSync`.
    ///
    /// Deliberately does NOT require `iCloudSyncEnabled`. That seems like the obvious guard and it is
    /// wrong: `stopSyncingKeepCloudData()` is a first-class user flow that turns sync off while KEEPING
    /// the server copy, so "sync is off" says nothing about whether a backup is sitting in iCloud. Gating
    /// on it would skip the delete for exactly the user who most needs it, and the dialog would promise
    /// a deletion that never ran.
    private static func hasSealedBackup(_ payloadType: SealedBackupPayloadType, _ preferences: StoragePreferences) -> Bool {
        // Retired: the flag now means "a copy may still be up there" until the launch sweep deletes it.
        guard payloadType != .sensitiveNotes else { return preferences.sealedBackupSensitiveNotesEnabled }
        // The one payload-to-switch helper (design 2026-09-30 §4.4, R2-F14).
        return preferences.isSealedBackupEnabled(for: payloadType)
    }

    /// What a wipe actually managed to remove.
    ///
    /// Every layer of the delete is best-effort by design — a Core Data save can fail, a HealthKit
    /// type may be unauthorized, a coordinated file write can lose to another process — and the
    /// confirm dialog promises permanence. So a failure has to reach the user instead of being
    /// swallowed; "delete everything" quietly half-working is the failure mode this whole change
    /// exists to end.
    struct DeleteAllOutcome: Equatable {
        /// Human-readable names of the stores that did not confirm deletion, for the failure alert.
        var incompleteStores: [String] = []
        var isComplete: Bool { incompleteStores.isEmpty }

        /// Names `store` once, however many of its legs failed.
        mutating func noteIncomplete(_ store: String) {
            if !incompleteStores.contains(store) { incompleteStores.append(store) }
        }
    }

    /// The single "delete everything" funnel. Both Settings entry points route here, so there is one
    /// definition of what deletion means rather than two partial ones that disagree.
    ///
    /// Deliberately NOT deleted (and disclosed in the confirm dialog, because a delete that quietly
    /// keeps things is worse than one that says so):
    /// - the moderation self-ban — a safety mechanism; letting a wipe undo a block would make "delete
    ///   my data" an abuse vector. Its co-located PEER bans are cleared (leg 11): a ban on someone
    ///   else is data about another person, addressed to the identity this funnel rotates away.
    /// - the shared-photo wall (`PrivateMediaStore` via `meshNetworkManager`) — BOTH the photos friends
    ///   sent you and the ones you shared with them (a photo you shared is cached under your own
    ///   fingerprint, so it is not "someone else's gift" — it is still kept). By product decision the wall
    ///   is curated one photo at a time (`MeshSessionPhotos.deletePhoto`, which purges the sealed bytes);
    ///   there is deliberately NO "delete all photos", so this funnel must not add a bulk purge here.
    ///   What the wall holds is only what the person CHOSE (2026-09-30).
    /// - the session photos nobody has chosen yet — a different corpus, `PendingSessionPhotos/`, sealed
    ///   under its own device-bound key — which stay waiting for their choice like the wall (owner,
    ///   2026-12-01, Q1). That hangout's keep-as-friend offer DOES go (leg 4d): this wipe empties the
    ///   friends list, and the offer would write to it.
    /// - the app lock itself — a wipe empties the protected data, it does not drop your protection.
    ///
    /// The ORDER is the correctness argument, not housekeeping. A wipe races three background writers
    /// that will happily rebuild what it deletes, so the writers are stopped BEFORE anything is removed
    /// and the pending-save cancel is repeated at the END — `resetAll()` schedules a fresh save of its
    /// own on the way past.
    ///
    /// - Parameters:
    ///   - deleteHealthSamples: Whether the samples Fernlet wrote to Apple Health go too.
    ///   - afterSilentWipe: True only from the duress purge hook, whose crypto-erase has already destroyed
    ///     the keys of the photos this would otherwise leave waiting. A Delete Everything asked for by hand
    ///     is the same real delete in a decoy as outside one, so a decoy alone never sets it.
    /// - Returns: What could not be removed.
    func deleteAllData(includingHealthKitSamples deleteHealthSamples: Bool, afterSilentWipe: Bool = false) async -> DeleteAllOutcome {
        var outcome = DeleteAllOutcome()

        // 0. The live chat transcript, through the manager's ONE clear funnel so the transcript
        // generation moves with it — and the routed projection switched OFF for the whole funnel.
        // Both halves are the P6 item 4 fix-review finding P2-1: leg 7b used to call
        // `sessionMessages.clear()` directly, which bypassed the generation bump, and the routed
        // ciphertext is not destroyed until leg 11 — so every suspension point between them was a
        // window in which a rising access edge re-projected the just-wiped messages into a
        // transcript that is still live, in the same mesh, at the same generation. `defer`, so no
        // exit leaves the projection off for the rest of the process.
        meshNetworkManager.beginPrivacyWipe()
        defer { meshNetworkManager.endPrivacyWipe() }
        // P7 items 2–3: the run policy's `deleteAllInProgress` fact is exactly this bracket, and
        // raising it re-runs the policy, which answers `stop` for EVERY radio — the session is torn
        // down, the search and both listeners stand down — here at leg 0, before any leg below
        // (PrivacyWipeCoverage row "Every proximity radio"). Lowering it re-runs the policy over
        // whatever the wipe left; the opt-ins reset with the settings. Memory-only.
        // P8 item 6: the continuation half of leg 7b. The task in hand is completed and any
        // pending request withdrawn BEFORE the bracket rises — `MeshContinuationDriver.reset()`
        // deliberately does not clear a pending completion, because a wipe does not excuse the app
        // from completing a task it is still holding — and the claim resets to silence, so the
        // Friends card says nothing about a background session on an emptied device.
        meshContinuationHost.proximityHardStopWillBegin()
        deleteAllInProgress = true
        reapplyProximityRunPolicy()
        defer {
            deleteAllInProgress = false
            reapplyProximityRunPolicy()
        }

        // 1. Stop the writers first (see `stopWritersForWipe`), then wait for the Sealed backup v2
        // worker to stop: a pass suspended in a CloudKit call resumes into a failed gate and lands no
        // row, chunk, head or bookkeeping — and nothing it started can race the cloud deletes below
        // (design 2026-09-30, §4.7, R1-BR-1).
        stopWritersForWipe()
        // 1b. The household, before anything that waits on the network: what the iCloud account still
        // owes is written down first and outlives the wipe (it is carried out by itself, not waited for
        // here), and the phone's part goes. Nothing of it runs meanwhile: the household's gate
        // is closed (`deleteAllInProgress`), and the proximity bracket is up. A household open here stops first and
        // its open store is emptied (step 2c), so nothing of it writes behind `HouseholdWipe.run`.
        householdWipeNote = householdWipeBeginsHook?()
        defer { householdWipeNote = nil }
        let householdClosed = await closeHouseholdForWipe()
        if await householdWipeHook?() == false || !householdClosed {
            outcome.incompleteStores.append("leftover traces in your local records")
        }
        await sealedBackupCoordinator.engine.quiesceForWipe()
        // The own-photo route's passes stop the same way (state-map gap `own-photo-backup#0`): a
        // pass mid-commit would otherwise land its manifest after leg 2's delete, and a restore
        // would write photos back after leg 4 emptied the stores.
        await ownPhotoBackupCoordinator.stopPassesForWipe()

        // 2. Sealed iCloud backups + the kept cloud copy, BEFORE the preference reset that would gate
        // them off (see `deleteSealedCloudBackups`).
        let preferences = StoragePreferencesStore.currentPreferences()
        let backupFailures = await deleteSealedCloudBackups(preferences: preferences, into: &outcome)
        let sealedBackupDeleteFailed = backupFailures.sealedFailed
        let cloudCopyDeleteFailed = backupFailures.cloudCopyFailed

        // 3. Sealed rows + the locked-note buffer (see `deleteSealedRows`).
        deleteSealedRows(into: &outcome)

        await deleteHealthSamplesIfRequested(deleteHealthSamples, into: &outcome)

        // 4. Photo bytes before the days that reference them (see `deletePhotoCorpora`).
        deletePhotoCorpora(afterSilentWipe: afterSilentWipe, into: &outcome)

        // 5-7b. The share-extension inbox, the plaintext export dump, and the session-scoped social
        // surfaces (see `clearInboxesAndExports`).
        clearInboxesAndExports(into: &outcome)

        // `resetAll()` reports any per-row store whose CloudKit delete failed (designs / recipes / coins
        // left on disk to re-sync) plus the Worry Box purge. Those used to be discarded, so a failed
        // delete there looked complete.
        outcome.incompleteStores.append(contentsOf: resetAll())

        // 8. The authoritative per-row day store + the blob + the legacy JSON file. Without this, every
        // past day survives on disk, reloads on next launch, and re-uploads to iCloud — which is
        // exactly what "Reset everything" did before.
        //
        // Tier-two memories live in the repository's device-local sidecar (never the blob, since the
        // 2026-09-23 owner decision), and this same purge removes the file. Do not add a separate
        // "write an empty list" step here: that would leave a file behind instead of removing it.
        if !repository.purgeAllPersistedData() {
            outcome.incompleteStores.append("your day history")
        }

        // 9. Re-cancel: `resetAll` scheduled a debounced save on its way past (via
        // `batchSnapshotPersistence`), which would fire one second from now and re-create today's row
        // and the blob. Nothing between the purge and here suspends, so no save can slip in.
        snapshotSaveCoordinator.cancelPending()

        // 10. The widget's app-group files and the device-local AI ledgers, LAST — after the cancel
        // (see `clearDeviceLocalLedgers`).
        await clearDeviceLocalLedgers(into: &outcome)

        // 11. Proximity identity, the away-hearts dead drop, and the orphaned at-rest keys
        // (see `rotateProximityIdentityAndPurgeDeadDrop`).
        await rotateProximityIdentityAndPurgeDeadDrop(into: &outcome)

        // 12. The MAIN store's file residue. Step 8 deleted the rows; SQLite only marks their pages
        // free, and in WAL mode the database file still holds the PRE-delete page images until a
        // checkpoint. The main-store counterpart of `sealedStoreRebuildHook` — see its doc for why
        // it checkpoints and vacuums rather than destroying the file the CloudKit mirror's export
        // queue lives in.
        //
        // BEFORE the preference reset, and that ordering is load-bearing: the reset returns
        // `localBackupExcludedFromiOSBackup` to its default, which the app observes and answers with
        // a container reload of its own. Reloading the same controller twice at once would swap the
        // container out from under itself, so the funnel does its reload while no preference has
        // changed yet and lets the app's reload follow. (The compaction also refuses outright if a
        // reload is somehow already in flight, rather than racing it.)
        if await mainStoreRebuildHook?() == false {
            outcome.incompleteStores.append("leftover traces in your local records")
        }
        // A third cancel: the leg above is the only step after the purge that SUSPENDS, and the
        // container swap it performs publishes a remote-change notification that reloads the store
        // — which can schedule a debounced save. Anything that slipped through writes the emptied
        // snapshot (an empty day row, no user content), and this stops the next one.
        snapshotSaveCoordinator.cancelPending()

        if storagePreferencesResetHook?(sealedBackupDeleteFailed, cloudCopyDeleteFailed) != true {
            outcome.incompleteStores.append("your storage settings")
        }

        // A single store can be named by two independent legs — the sealed cycle rows and the
        // locked-entry buffer both purge "your cycle history" — so collapse to first-seen (order
        // preserved) before the failure alert formats them, or it would read "…and your cycle history
        // and your cycle history". `isComplete` (empty vs not) is unaffected by the dedupe.
        var seenStores = Set<String>()
        outcome.incompleteStores = outcome.incompleteStores.filter { seenStores.insert($0).inserted }

        FernletAuditLog.log("settings.deleteAll.completed", context: [
            "healthSamples": deleteHealthSamples ? "deleted" : "kept",
            "complete": outcome.isComplete ? "true" : "false"
        ])
        return outcome
    }

    /// Wipe leg 1: stop every background writer that could rebuild what the wipe removes.
    ///
    /// A debounced save fires one second from now and a HealthKit workout notification can arrive at
    /// any moment; either one lands mid-wipe and re-creates day rows from samples that still exist.
    /// `stopHealthKitWorkoutObservation` matters most when the user chose to KEEP their Health
    /// samples — that is precisely when the observer still has data to re-import.
    private func stopWritersForWipe() {
        // First, before any writer below is cancelled or any backup deleted: every Sealed backup v2
        // pass fails its next gate — no decrypt, merge, chunk, head or bookkeeping after this — and a
        // commit already uploading stops before its next save (design 2026-09-30, §4.7). The funnel
        // then awaits the engine's quiesce before its cloud leg.
        sealedBackupWorkEpoch &+= 1
        snapshotSaveCoordinator.cancelPending()
        stopHealthKitWorkoutObservation()
        // The Private tab's settle request (its 300 ms wait before it asks the engine) is cancelled so
        // it never asks after the wipe began (review U5-backup-v2-C-U5-3 / L-U5-R4). Every backup pass —
        // period, intimate logs, journal, the un-hide settles included — runs on the Sealed backup v2
        // engine, which the epoch above stops and the funnel quiesces.
        privateSectionBackupSettleTask?.cancel()
        // The period store's own writers: the held legacy cycle import and a fill-on-read begun before
        // the wipe would otherwise write records back into the emptied store (period-data design
        // 2026-09-30, §8.4). The hook cancels the import task and moves the store's writer epoch.
        periodWritersStopHook?()
        // The journal → Core Memory summary upgrade. It only ever updates an existing memory by id,
        // so it cannot resurrect a wiped one; cancelled anyway so no model call outlives the wipe.
        journalMemorySummaryTask?.cancel()
    }

    /// Wipe leg 2: the sealed iCloud backups, the own-photo escrow backup, every re-upload deferral,
    /// the rollback generation mark, and the "stop syncing, keep cloud data" copy.
    ///
    /// - Returns: whether the sealed-backup deletes and the kept-cloud-copy delete failed — the two
    ///   flags `storagePreferencesResetHook` needs at the end of the funnel.
    private func deleteSealedCloudBackups(
        preferences: StoragePreferences,
        into outcome: inout DeleteAllOutcome
    ) async -> (sealedFailed: Bool, cloudCopyFailed: Bool) {
        // What iCloud holds, whatever this install's switches say (bug confirmation 2026-10-15 §2).
        let found = await sealedBackupsFoundInICloud()
        // Sealed iCloud backups, BEFORE the preference reset that would gate them off. Turning the
        // pref off only stops the restore while it stays off; the CKRecords survive and re-appear the
        // moment the user re-enables the backup — a wipe the user's own journal outlives. Disabling
        // deletes the chunk set for real, and needs no escrow key, so it works while locked.
        //
        // Only backups the user actually ENABLED, or that iCloud was FOUND to hold, are touched.
        // `setSealedBackupEnabled(false,…)` returns false when there is no provisioned identity — the
        // common case for someone who never used proximity — so attempting it unconditionally would
        // report a failure to delete a backup that was never uploaded, on the one dialog whose whole
        // value is that its promises are true.
        var sealedBackupDeleteFailed = false
        for payloadType in Self.sealedBackupPayloadsToDelete(preferences: preferences, found: found) {
            if await !setSealedBackupEnabled(false, payloadType: payloadType) {
                sealedBackupDeleteFailed = true
                if !outcome.incompleteStores.contains("your encrypted iCloud backup") {
                    outcome.incompleteStores.append("your encrypted iCloud backup")
                }
            }
        }
        // 2a. The own-photo escrow backup (Phase 5, step 5b) — a SEPARATE record namespace from the
        // chunked payloads above, deliberately: it is not a `SealedBackupPayloadType`, so the
        // `allCases` loop cannot reach it and it needs its own leg here. Like that loop this runs
        // BEFORE the preference reset that would gate it off, and before the local photo stores are
        // emptied further down — the records are addressed by corpus name, but the ENABLE flag is
        // what tells this funnel there is anything in iCloud to delete. Deletion is by record name,
        // so it needs no escrow key and works while the app is locked. The upload ledger is asked too
        // (bug confirmation 2026-10-15 §1): a FAILED enable can commit one corpus before another's
        // upload fails, leaving records in iCloud while the switch reads off.
        if preferences.sealedBackupOwnPhotosEnabled || ownPhotoBackupCoordinator.hasUploadedAnyCorpus
            || !found.photoCorpora.isEmpty {
            if await !deleteOwnPhotoEscrowBackups() {
                sealedBackupDeleteFailed = true
                if !outcome.incompleteStores.contains("your encrypted iCloud backup") {
                    outcome.incompleteStores.append("your encrypted iCloud backup")
                }
            }
        }

        // Every re-upload deferral points at a backup this wipe just deleted — and the local data
        // behind it is about to go too, so the promised re-upload can never happen again either way.
        // Clear them all (observable + persisted) with the backups. Driven off `allCases` so a payload
        // added later cannot leave a stale obligation pointing at a deleted backup.
        for payloadType in SealedBackupPayloadType.allCases {
            recordSealedBackupReuploadDeferred(false, payloadType: payloadType)
        }

        // The rollback high-water mark dies with the backups it describes. Keeping it would strand
        // the user: after a wipe the next backup mints generation 1, which is BELOW the pre-wipe
        // mark, so the restore guard would reject the user's own new backup as a rollback attack.
        // Safe to clear precisely because the records it protected are gone in the same breath.
        var generationStore = SealedBackupGenerationStore()
        generationStore.reset()
        // The v2 observed foreign heads name sets this leg just deleted. The markers and accepted heads
        // are KEPT (design 2026-09-30 §9, R2-F11): a set that survived a failed delete is then this
        // install's own to the next export, which overwrites it and finishes the wipe.
        sealedBackupBookkeeping.clearObservedHeadsForWipe()
        // The iCloud account the v2 bookkeeping belongs to (`own-photo-backup#2`): the next pass records
        // the account it finds, with nothing to reset.
        sealedBackupBookkeeping.clearAccountTagForWipe()
        recordSealedBackupV2StatusesCleared()

        // 2b. The "Stop syncing, keep cloud data" copy. Sync is OFF, so the per-row deletes below can't
        // reach the server by propagating over a live session — but a full copy of the day blob is still
        // sitting in the user's private CloudKit zone, ready to sync straight back the moment they turn
        // iCloud on. Delete it directly (`deleteAllCloudKitData` opens its own connection and needs no
        // live session). Gated on `cloudCopyKept` so it never runs — and the dialog never claims it — for
        // a user who never kept a copy. A LIVE sync (`iCloudSyncEnabled`) needs nothing here: its server
        // copy goes when the local deletes below propagate over the still-open session.
        var cloudCopyDeleteFailed = false
        if !preferences.iCloudSyncEnabled && preferences.cloudCopyKept {
            if await cloudCopyDeleteHook?() != true {
                cloudCopyDeleteFailed = true
                outcome.incompleteStores.append("your iCloud copy")
            }
        }
        // 2c. The LEGACY direct-CloudKit records, UNCONDITIONALLY — the one cloud leg that must not
        // be gated on a preference. The branch above covers "sync off, copy kept"; a LIVE sync
        // covers itself by propagating the local row deletes. Neither reaches a record type the
        // mirror never wrote: `NSPersistentCloudKitContainer` only knows its `CD_`-prefixed types,
        // so the bare-named meal / journal / workout / hygiene / hydration / sleep records left by
        // builds that talked to CloudKit directly have no local row to propagate a delete from, and
        // survived on the commonest configuration of all. Named under the same label as the branch
        // above so a double failure reads as one line after the dedupe. A missing iCloud account is
        // reported as a clean sweep by the service, not as a failure the user cannot act on.
        if await legacyCloudRecordDeleteHook?() == false {
            outcome.incompleteStores.append("your iCloud copy")
        }
        return (sealedBackupDeleteFailed, cloudCopyDeleteFailed)
    }

    /// Wipe leg 3: the sealed rows (cycle history, intimate logs, journals) and the locked-entry buffer.
    ///
    /// Both cycle legs are named "your cycle history", the dialog's own words (§9.11, review round 1
    /// L-U4-2): since the cutover the sealed rows and the buffer hold whole entries — every clinical
    /// field with the note — not notes alone.
    private func deleteSealedRows(into outcome: inout DeleteAllOutcome) {
        // Sealed rows: the most sensitive data and the only rows with no second chance. Each hook
        // drops rows WITHOUT decrypting, so this works while the app is locked and while a surface is
        // hidden — deleting data must not require the ability to read it.
        //
        // `!= true` (not `== false`): a NIL hook — an unwired run — must count as a failure, not a skip.
        // `== false` treated nil as success, so an unwired funnel would silently miss the app's most
        // sensitive rows and still report a complete wipe. Only an explicit `true` clears the store.
        // Both legacy-import halves are set to DONE before the cycle rows go (§8.4): a pending sample
        // half would re-import, at the next Private open, the Apple Health copies the user chose to
        // keep while deleting their Fernlet data. A write of two markers, never a clear.
        cycleLegacyImportLedger.markBothHalvesDone()
        if periodDataDeleteHook?() != true { outcome.incompleteStores.append("your cycle history") }
        if intimacyDataDeleteHook?() != true { outcome.incompleteStores.append("your intimate logs") }
        if journalDataDeleteHook?() != true { outcome.incompleteStores.append("your journal entries") }
        // Worry Box rows are purged (and reported) inside `resetAll()` below — its ONE invocation per
        // wipe, kept there so a standalone "Reset everything" purges them too.

        // The buffer of notes written while LOCKED. Not covered by the row hooks above — it is a file
        // under a separate device key — and its next drain re-inserts every payload into the store we
        // just emptied, so skipping it turns "delete everything" into "delete until the next unlock".
        if pendingNarrativeBufferPurgeHook?() != true { outcome.incompleteStores.append("your cycle history") }
    }

    /// Wipe leg 3b: the HealthKit samples Fernlet itself authored, when the user asked for them too.
    private func deleteHealthSamplesIfRequested(_ deleteHealthSamples: Bool,
                                                into outcome: inout DeleteAllOutcome) async {
        if deleteHealthSamples {
            switch await healthKitSampleDeleteHook?() {
            case .complete:
                break
            case .accessRevoked:
                // Samples Fernlet wrote are still in Health and Fernlet can no longer reach them: the
                // user revoked its share access after writing. Reporting this as complete would be the
                // silent failure this funnel exists to end, and the bare label below would invite a
                // retry that can only fail — name the one path that works instead.
                outcome.incompleteStores.append("your Apple Health entries (Fernlet's Health access is turned off — remove them in the Health app)")
            case .failed, nil:
                // `nil` (an unwired hook) counts as failure, same as the sealed hooks above.
                outcome.incompleteStores.append("your Apple Health entries")
            }
        }
    }

    /// Wipe leg 4: the three sealed own-photo corpora (meal, progress, recipe) — each `deleteAll()`
    /// also clears that corpus's `LegacyQuarantine/` folder (W-19) — the friend offer of a hangout
    /// nobody has answered (4d, whose photos stay unless this follows the silent wipe), the solo camera's
    /// photos (4e) and the road trips' photos (4f).
    private func deletePhotoCorpora(afterSilentWipe: Bool, into outcome: inout DeleteAllOutcome) {
        // Photo bytes before the days that reference them: ownership lives in `Meal.photoID`, so once
        // the days are gone nothing knows these files exist and they can never be reached again.
        if !mealPhotoStore.deleteAll() {
            outcome.incompleteStores.append("meal photos")
        }
        // 4b. The gym progress-photo timeline (#11) — the user's own body photos, a log like meals, so a
        // full wipe includes them. Its dated index is self-contained (not referenced from day records),
        // but the same reasoning applies: clear the store wholesale so nothing is stranded on disk.
        if !progressPhotoStore.deleteAll() {
            outcome.incompleteStores.append("progress photos")
        }
        // 4c. Recipe photos (#1), keyed by recipe id. The saved recipes themselves are cleared by the
        // repository purge below; their photos live in a separate sealed store that the purge can't reach.
        if !recipePhotoStore.deleteAll() {
            outcome.incompleteStores.append("recipe photos")
        }
        // 4d. A hangout nobody has answered yet. Its photos stay waiting, as the wall stays (owner,
        // 2026-12-01, Q1), and so does the key row they are sealed under; its keep-as-friend offer goes,
        // because this wipe also empties the friends list it would write to. Except after the duress
        // silent wipe, which has just destroyed that key: there the whole corpus goes. Runs inside the
        // `beginPrivacyWipe()` bracket, so no routed projection can hold a photo while it runs, and
        // clears the live roster, so a hard-stop leave that ends later promotes nobody.
        if afterSilentWipe {
            if !meshFeatures.photos.purgeHeldSessionPhotosForSilentWipe() {
                outcome.incompleteStores.append("session photos you hadn't chosen yet")
            }
        } else if !meshFeatures.photos.eraseAllButHeldPhotosForDeleteAll() {
            outcome.noteIncomplete("your nearby-friends identity")
        }
        // 4e. Photos from the disposable camera used on your own (World build): the sealed,
        // device-only solo corpus and its film count, keyless. Its key row survives like the
        // pending row (an emptied store's key protects nothing).
        if !purgeSoloCameraForDeleteAll() {
            outcome.incompleteStores.append("photos from the camera on your own")
        }
        // 4f. Road trip photos (World-RoadTrip-Spec PR 3): the sealed trip roll — this iPhone's trip photos and the
        // ones friends handed over at catch-ups, with every hidden flag — keyless. Their places are map history and
        // go with the vault in `resetAll`. Shares the solo row, which survives like it (an emptied store's key
        // protects nothing).
        if !purgeRoadTripPhotosForDeleteAll() {
            outcome.incompleteStores.append("photos from road trips")
        }
    }

    /// Wipe legs 5-7b: the share-extension inbox, the plaintext export dump, and the session-scoped
    /// social surfaces (friends' clothing catalogs, temp messages, the presence radio).
    private func clearInboxesAndExports(into outcome: inout DeleteAllOutcome) {
        // The share-extension inbox, which is drained on the next foreground. A recipe shared into
        // Fernlet before the wipe would otherwise import itself back into the emptied store — and the
        // extension can refill this file while the app is backgrounded, so the drain has to find it
        // empty rather than the app remembering not to drain.
        // The same for shares waiting for their recipe review (2026-11-30): a page, caption or photo
        // shared before the wipe must not open a review, or save a recipe, after it. Both halves are
        // attempted, and either failing is reported under the one name the person is shown.
        let queueCleared = sharedRecipeImportQueue.clear()
        let reviewsCleared = sharedRecipeInbox.clear()
        if !(queueCleared && reviewsCleared) {
            outcome.incompleteStores.append("shared recipe inbox")
        }
        // A Messages card only puts its validated packet in this separate App Group inbox until the
        // containing app presents its review. Leaving either queue behind would resurrect a recipe
        // or workout plan after the canonical store has been wiped.
        if !clearMessagesImportInboxes() {
            outcome.incompleteStores.append("Messages import inbox")
        }

        // 6. The plaintext "export my data" dump. `writeDataExportFile()` writes the user's whole
        // decrypted dataset — day logs, meals, journal, recipes, wardrobe, friends — UNENCRYPTED to a
        // tmp/ file for the share sheet, and nothing else in this funnel reaches it. iOS only reclaims
        // tmp/ under storage pressure, so a user who exported and then deleted everything could be left
        // with a full plaintext copy on disk after a dialog that said it was gone.
        if !purgeDataExports() {
            outcome.incompleteStores.append("your exported data file")
        }

        // 7. Friends' clothing catalogs browsable for an hour after a session. Memory-only, but it is
        // their social data visibly surviving a wipe in the running session.
        meshFeatures.clothingShop.clearAll()

        // 7b. The presence radio — and since P7 item 3 every proximity radio: the session, the
        // search and both listeners — stood down at leg 0, through `reapplyProximityRunPolicy()`
        // under the raised `deleteAllInProgress` fact. Nothing is called here any more; the direct
        // `presenceManager.stop()` this line held (PrivacyWipeCoverage gap, 2026-07-25) is the
        // policy's answer now, executed by `ProximityRunSeams.swift`. The temp-message transcript
        // used to be cleared on this line too; it moved to leg 0 in the P6 item 4 fix review,
        // because `sessionMessages.clear()` is not the manager's clear FUNNEL and therefore did not
        // bump `transcriptGeneration` — see `beginPrivacyWipe()`.
    }

    private func clearMessagesImportInboxes() -> Bool {
        // The un-consumed deep-link request first: it is a pointer INTO the queues cleared below,
        // so leaving it behind would have the next launch present a review for a deleted record.
        FernletMessagesRecipeImportRequest.clearPendingRequest()
        // A coach link tapped and not opened yet. In memory, but it would open after the wipe.
        CoachLinkRequest.shared.clearPendingRequest()
        // A `.fernletrecipe` / `.fernletplan` opened but not yet reviewed, and the iMessage app's
        // outgoing attachment for an item too long for a card (2026-11-30).
        let filesCleared = ExchangeFileOpenRequest.clearPendingRequest()
        let outgoingCleared = FernletMessagesRecipeInboxCoordinator.clearOutgoingAttachment(
            messagesDirectory: messagesCatalogDirectory)
        let directory = messagesCatalogDirectory?.appendingPathComponent("Inbox", isDirectory: true)
        let inboxesCleared = FernletMessagesRecipeInboxCoordinator(directory: directory).clear()
        return inboxesCleared && filesCleared && outgoingCleared
    }

    /// Wipe leg 10: the widget's app-group files and the device-local AI ledgers (call quota + audit
    /// log). Runs after the funnel's second `cancelPending`, so no debounced save can rewrite them.
    private func clearDeviceLocalLedgers(into outcome: inout DeleteAllOutcome) async {
        // The widget's app-group files, LAST — after the cancel, so the debounced save's
        // `publishWidgetSnapshot` can't write the file back moments later. Until this runs the user's
        // score, water and macros keep rendering on the Home and Lock Screen.
        // Cleared whether or not THIS launch wired the bridge, like the Messages catalog below (state map
        // `widget-companion#0`): the file is whatever a previous launch published, and a duress wipe fired
        // at the lock screen can run before `activateWidgetBridge()` has. A transient mirror over the same
        // path, never installed: installing one here would hand a cold background wake reloads its diff
        // never saw (`publishedWidgetSnapshot()`).
        let widgetSnapshotMirror = self.widgetSnapshotMirror ?? WidgetSnapshotMirror(directory: appGroupDirectory)
        if !widgetSnapshotMirror.clear() {
            outcome.incompleteStores.append("widget data")
        }
        // The Messages catalog carries recipe and planned-workout metadata in the same App Group.
        // Cleared whether or not THIS launch activated the publisher: the file on disk is whatever a
        // previous launch published, and a duress wipe fired at the lock screen can run before
        // `activateMessagesCatalog()` has — which used to leave the catalog readable by the Messages
        // extension after a wipe that reported itself complete.
        let messagesCatalogPublisher = self.messagesCatalogPublisher
            ?? FernletMessagesCatalogPublisher(directory: messagesCatalogDirectory)
        if !messagesCatalogPublisher.clear() {
            outcome.incompleteStores.append("Messages catalog")
        }
        // The pending widget-action queue (a "+1 cup" tapped from the widget/Siri before the wipe)
        // drains on the next foreground and re-creates a day record. `clear()` now reports a failed
        // empty-write, so a surviving row can't leave the dialog claiming a complete wipe. Names
        // "widget data" like the mirror above; the dedupe below collapses the pair to one line.
        if !pendingWidgetActionQueue.clear() {
            outcome.incompleteStores.append("widget data")
        }

        // The device-local AI daily-call counter (`AICallQuotaStore`) is a per-device ledger like the
        // widget mirror above — never synced, never in the snapshot. A wipe zeroes it so a post-wipe
        // fresh start isn't left in a stale `.sleepy`/`.resting` band from before the reset. `reset()`
        // has no failure signal (a plain UserDefaults removal), so it reports no incomplete store.
        aiCallQuotaStore.reset()

        // The device-local WeatherKit call budget (a day and a count, no location or conditions)
        // and the in-memory conditions snapshot it bought. Usage history like the AI counter above,
        // with the same plain-removal shape and no failure signal.
        WeatherKitService.shared.clearRequestHistory()

        // The record of which Apple Health prompts have ever been shown — including `cycleTracking`
        // and `intimateLogging`. A plaintext `UserDefaults` array until 2026-08-20, cleared by
        // nothing, so a wiped phone still held a claim about the user's body; it is a device-only
        // keychain row now. Unlike the plain quota reset above this HAS a failure signal (a keychain
        // delete that did not take), and a surviving row is exactly the case the "everything
        // deleted" dialog must not paper over.
        if !HealthCapabilityRequestLedger.clear() {
            outcome.incompleteStores.append("your Apple Health permission history")
        }
        // Companion petting state (`fernlet.companionPets.*`): how many times the companion was
        // petted in the current window, when that window opened, when the settled period ends —
        // device-local timestamps of when the user was last here. `clearPersistentState` existed and
        // its only caller was a `#if DEBUG` UI-test seam, so in RELEASE nothing cleared it. Plain
        // `UserDefaults` removals, so no failure signal and no incomplete store.
        PetInteractionGovernor.clearPersistentState()
        // The silly stats' companion pacing (`fernlet.sillyStats.*`): which stat was last mentioned,
        // when, and the number it said — some of them Health-derived. Plain `UserDefaults` removals,
        // like the petting state above; the in-memory tally goes with them.
        SillyStatsCompanionPacer.clearPersistentState()
        // The stamp book (`fernlet.sillyStats.stamps`, `…stampBookStartDay`): which stats have
        // appeared and on what day — a dated trail of the diary this wipe destroys, and partly
        // Health-derived, so device-local. Cleared like the milestone ledger; plain removals.
        SillyStampStore.clearPersistentState()
        sillyStats.clear()

        // The device-local AI audit log (Ladder §7.2) — a per-device ledger of AI-call metadata, never
        // synced/snapshot/exported. Clear the persisted file directly (guaranteed even if the actor sink
        // was never wired) AND the in-memory session entries. Unlike the plain UserDefaults quota reset
        // above, a file removal HAS a real failure signal (like the widget-queue clear); a failed
        // removal would leave the log on disk behind a dialog claiming a complete wipe, so report it as
        // an incomplete store. NOT the BYOK keychain leg, which lands with BYOK later.
        if !aiAuditLogStore.clear() {
            outcome.incompleteStores.append("AI activity log")
        }
        await AIAuditLog.shared.clear()
    }

    /// Wipe leg 11: rotate the proximity identity, purge the away-hearts dead drop (remote BEFORE
    /// local, since only this device can name those records), and drop the orphaned at-rest keys.
    private func rotateProximityIdentityAndPurgeDeadDrop(into outcome: inout DeleteAllOutcome) async {
        // Proximity identity + sealed-content device keys (bitchat adoptions Increment 1,
        // Docs/PrivacyWipeCoverage.md). `IdentityService.wipe()` had ZERO call sites before this, so
        // the Ed25519/X25519 identity — which even survives an app reinstall via the keychain —
        // outlived "Delete everything", leaving a post-wipe "fresh start" recognizable to every
        // friend's trust vault. Wiping deliberately breaks every trust relationship (friends
        // re-friend in person; same semantics as bitchat's panic wipe) and takes the backup-escrow
        // rows under the same keychain service with it — their sealed backups were already deleted
        // in step 2, so the keys are orphans. All four live IdentityService caches are wiped so RAM
        // matches the keychain until relaunch. The recipe radio's friend tags derive under the
        // presence manager's instance (`recipeNameDisclosureInputs()`), so its wipe covers them too.
        do {
            try meshNetworkManager.wipeIdentityForDeleteAll()
            // The session photos' two at-rest key caches (the wall's and the pending corpus's), dropped
            // so a post-wipe write can't use an orphaned key: immediately after the mesh's identity wipe,
            // so a throwing identity wipe skips them and a throwing presence or recipe-share wipe does not.
            meshFeatures.photos.invalidateEncryptionKeyCaches()
            try presenceManager.wipeIdentityForDeleteAll()
        } catch {
            outcome.incompleteStores.append("your nearby-friends identity")
        }
        // Each on its own: they also drop the recipes and workouts waiting for review, which a failure
        // in another wipe must not keep.
        do {
            try recipeShareManager.wipeIdentityForDeleteAll()
        } catch {
            outcome.noteIncomplete("your nearby-friends identity")
        }
        do {
            try wipeHouseholdRadioIdentity()
        } catch {
            outcome.noteIncomplete("your nearby-friends identity")
        }
        // The identity this wipe just rotated is the SENDER key a duress recovery blob is sealed
        // under (`FernletLockService` keeps `com.fernlet.lock` through a delete-all by design, so the
        // enrollment outlives the key that makes it openable). Unreconciled, the lock would keep
        // `DuressMode.recoveryLock` armed over a blob no device on earth can open — firing it would
        // destroy every local unlock key for a ceremony that can only fail. Fired whether or not the
        // wipe above threw: a partial identity wipe rotates the key just as thoroughly.
        identityRotatedHook?()
        // Local moderation peer-ban records (keychain `com.fernlet.moderation`, `peerBan:`
        // accounts): 30-day bans keyed to OTHER designers' identity fingerprints. The rotation
        // above just promised a brand-new identity, and these rows are data about other people
        // addressed to the dead one — the ledger evidence that could re-mint them was already
        // cleared in `resetAll()`. The SELF-ban row in the same service deliberately survives
        // (2026-07-17: a wipe must not be a ban-evasion tool); the clear removes ONLY peer rows.
        if !moderationBanStore.clearPeerBansForDeleteAll() {
            outcome.incompleteStores.append("nearby designer bans")
        }
        // Away-hearts dead-drop (Increment 3). The REMOTE purge has to run BEFORE the local wipe:
        // the sealed records this device uploaded to the CloudKit public database are addressable
        // only by the record names held in the outbox, and recipients cannot delete a sender's
        // records — so wiping first would strand them there permanently, with nothing left in the
        // app able to name them. The local wipe below still runs on failure (privacy wins over a
        // retry we can no longer offer), which is precisely why a failure has to be REPORTED: after
        // this point the remote copies are unaddressable, and the dialog promises they are gone.
        // Flagged as in-flight so the foreground retry seam — whose listener chain can fire during a
        // multi-second wipe — does not start a second, competing purge over the same records.
        isPurgingHeartDropRecords = true
        let deadDropPurged = await heartDropService.purgeDeadDrop()
        isPurgingHeartDropRecords = false
        if !deadDropPurged {
            // Latched, because the local wipe below destroys the record names those copies are
            // addressed by and only a record's creator may delete it from the public database: after
            // this point nothing — not this process, not a reinstall — can ever retry. That is
            // precisely why it must not be forgotten. The failure alert invites the user to try
            // again, and a second wipe finds an empty outbox, so without this latch the retry would
            // come back reporting a CLEAN, complete deletion over records this device knowingly left
            // on a public database.
            //
            // Why latch rather than repair: repair needs the record names to survive the wipe, and
            // nothing at this layer can keep only those — the outbox entries that hold them also
            // hold each recipient's signing key and the sealed heart itself, so retaining the outbox
            // would leave a durable trace of who the user sends hearts to across the wipe they just
            // asked for. Privacy wins; the honesty debt is paid here instead. (A minimal
            // record-names-only retention seam in ProximityKit would let us have both.)
            //
            // Process-local on purpose: persisting it would re-create an on-disk trace of a feature
            // the user just erased, and since it can never legitimately become false again that
            // trace would be permanent.
            strandedDeadDropRecordsFromWipe = true
        }
        if strandedDeadDropRecordsFromWipe {
            outcome.incompleteStores.append("hearts parked in iCloud")
        }
        // Then the local state: prekeys (keychain), peer bundle cache, outbox, durable dedup, and
        // the service's own identity cache (the 4th live instance).
        heartDropService.wipeForDeleteAll()
        // The sealed mesh-session context (P3 item 2, plan §8.1/§17.3): the file AND the keychain
        // row that seals it, on THIS store's scope. Both halves together, always — ciphertext whose
        // key survives is unreadable noise, and a key whose file survives is a promise to decrypt
        // it. The identity rotation above already broke every trust relationship the roster inside
        // that file names, so keeping it would leave signed membership records addressed to a
        // fingerprint this device no longer has.
        if !MeshSessionStore.wipeForDeleteAll(scope: meshSessionStorage) {
            outcome.incompleteStores.append("your nearby-friends session state")
        }
        // The sealed routed-content store (P5 item 3, plan §11/§19.5): the index, its `.corrupt`
        // quarantine sibling, every sealed chunk payload file AND the keychain row that seals them,
        // on THIS store's scope. Same both-halves-together rule as the line above. Ordered here on
        // purpose: the identity rotation at the head of this leg has already broken every trust
        // relationship the stored destination fingerprints name, so a delivery map naming who this
        // user was sending what to must not outlive it.
        if !MeshRoutedStore.wipeForDeleteAll(scope: meshRoutedStorage) {
            outcome.incompleteStores.append("your nearby-friends delivery state")
        }
        // No `heartsAwayPurgePending` reset needed: it derives from the outbox this just emptied, so
        // the Settings "it'll keep trying" notice cannot outlive the wipe that made retrying
        // impossible — which is the honest reading, since nothing addressable is left.
        // Orphaned at-rest keys: the journal/worry device keys, whose sealed rows died with the
        // repository purge. They regenerate lazily on next use; keychain not-found counts as done,
        // so they carry no incomplete-store signal.
        KeychainItem.delete(for: .deviceJournalKey, service: KeychainItem.journalService)
        KeychainItem.delete(for: .deviceWorryKey, service: KeychainItem.journalService)
        // NEITHER private-media content key (service `com.fernlet.private-media`) is deleted, and
        // neither must be re-added here.
        //   • `…contentKey` (friend wall) backs `meshFeatures.photos`' `photoCacheStore`, which holds
        //     the friend photo wall this funnel keeps by design (see the survivors list above).
        //     Deleting it would not orphan a key, it would shred the wall: the next `mediaKey()`
        //     finds no row, mints a fresh random one, and every retained photo decrypts to garbage —
        //     permanently, with no failure signal anywhere.
        //   • `…ownContentKey` (the Phase-5 own-photos key) backs the meal/recipe/progress stores,
        //     whose FILES this funnel does delete just above. The row is kept anyway (owner
        //     decision): the stores are empty, so the key protects nothing and discloses nothing,
        //     while deleting it would re-introduce the same stale-cache hazard for anything captured
        //     between the wipe and relaunch.
        //   • `…pendingContentKey` (2026-09-30) backs the pending session-photo corpus, which leg 4d
        //     removes whole. Kept for the own-photo row's reason; the duress WIPE is what
        //     crypto-erases it, with the rest of the `com.fernlet.private-media` service.
        // A key whose stores were just emptied protects nothing extra, so keeping it discloses
        // nothing. The cache invalidations below stay: they are still correct hygiene for the
        // emptied stores (next read re-fetches the surviving row).
        mealPhotoStore.invalidateEncryptionKeyCache()
        progressPhotoStore.invalidateEncryptionKeyCache()
        recipePhotoStore.invalidateEncryptionKeyCache()
    }

    /// Returns the human-readable names of any per-row store whose persisted delete failed, so the
    /// "delete everything" funnel can fold them into its failure alert. Empty on a clean reset.
    ///
    /// R7: the list is failure information, so it is NOT discardable — a standalone "Reset
    /// everything" caller must surface or audit-log whatever failed to delete.
    func resetAll() -> [String] {
        var incompleteStores: [String] = []
        batchSnapshotPersistence {
            diary.resetDiary()
            connectionSessionLogs = []
        }
        // `resetDiary()` cleared `settings.customExercises` in the blob, but `WorkoutExerciseCatalog`
        // is a PROCESS-GLOBAL registry — without this re-publish, exercises imported from a coach plan
        // stay live in the picker, the safety filter, and the planning engine until the app is
        // relaunched, which is exactly the "deleted but still there" state this funnel exists to
        // prevent. Registration replaces, so this empties it.
        syncCustomExerciseCatalog()
        if !savedRecipeService.reset() { incompleteStores.append("your saved recipes") }
        // The pre-Core-Data `SavedRecipes.json` file (Application Support/Fernlet): plaintext recipe
        // names, ingredients, notes, macros and source URLs on any install predating the Core Data
        // migration. The migration latch deliberately survives the wipe (deliberate-exceptions
        // table), so nothing ever re-reads this file — but until now nothing deleted it either. A
        // missing file counts as success; a failed removal names the surviving copy under the same
        // label as the per-row reset above, and the funnel's dedupe collapses the pair to one line.
        if !LegacySavedRecipeJSONRepository().deleteFile() { incompleteStores.append("your saved recipes") }
        if !customItemService.reset() { incompleteStores.append("your custom items") }
        // Clears all earn/spend rows and appends a reset-boundary marker. The next `reconcileCoinLedger()`
        // re-mints `earn` rows ONLY for active days at or after the reset boundary day — days before the
        // reset stay voided and are never re-minted, so another device can't undo a reset by
        // deterministically re-minting pre-reset earns. Activity logged on or after the reset day still
        // earns normally (the reset zeroes the past, it doesn't disable earning going forward).
        if !coinLedgerService.reset() { incompleteStores.append("your coins") }
        // The milestone ledger is a DATED METADATA TRAIL of the content this funnel destroys: one
        // row per counted event — a journal entry happened on this day, a worry was let go on that
        // one — in Core Data and, mirrored, in the user's CloudKit private database. The rows carry
        // no content, but "we deleted your journal and kept the dates you journaled" is not a wipe,
        // so the trail goes with the data it describes (reversing the pre-2026-08-20 product call
        // that it outlives a reset). The row delete lives on the concrete CloudKit conformer
        // (`MilestoneLedgerRepositoring` carries none, and StoreCore has no CloudKitSync edge), so
        // the funnel narrows the service's store here — the same `as?` narrowing the async loader
        // uses for `CoreDataFernletRepository`. A narrowing that fails reports the store rather than
        // emptying memory and calling the wipe complete. Milestone COIN awards live in the coin
        // ledger and were voided just above; `MilestoneEconomy.missingAwards` honors that reset
        // boundary, so nothing re-mints them.
        let milestoneRows = milestoneLedgerService.persistedStore as? MilestoneLedgerRepository
        if !milestoneLedgerService.reset(deletingRowsWith: { milestoneRows?.deleteAll() ?? false }) {
            incompleteStores.append("your milestone history")
        }
        aiRetryQueueService.reset()
        if !clearReceivedItemRecordsForWipe() { incompleteStores.append("your exchange import history") }
        proximityTrustVault.apply(peers: [], audit: [])
        // The stress sidecar caches HealthKit-derived baselines on-device; "reset everything"
        // must not leave clinical derivatives behind. `!= true` like the sealed hooks below: a nil
        // (unwired) context and a failed delete are both a baseline the wipe did not remove.
        if stressScoringContext?.scrubStressLocalState() != true {
            incompleteStores.append("your body-signals baseline")
        }
        // This device's HealthKit residue cache (steps, sleep, heart-rate readings and Apple Health
        // workouts per day — device-local since no synced write may carry them). Same class as the
        // stress sidecar above: HealthKit-derived values must not outlive the reset. The cache stops
        // serving them at once even when the file removal fails, which is reported.
        guidedZones.forgetCurrentPart()
        if !deviceHealthResidueStore.clearAll() { incompleteStores.append("your cached Apple Health readings") }
        // The AI day summaries an older build kept in their own device-only file (retired 2026-12-12).
        // The launch pass removes it; this covers a phone on which that failed.
        if retiredDaySummaryFile?.remove() == false { incompleteStores.append("your day summaries") }
        // The World map's sealed location history (fog cells, its locked-phone buffer, the saved walk
        // lines, the workout-space pins, Where you've been's log and device side, and the solo photos'
        // places, one folder) and both of its device keys, plus its device-only settings. World build only.
        // A walk recording now is a live writer: stopped before its vault goes, so nothing is sealed or logged after.
        dropWorldWalk()
        // The downloaded maps and the answer to them first: clearing the passport must not ask for them again.
        if !worldMaps.forgetEverything() { incompleteStores.append("your downloaded maps") }
        if !worldFog.clearAll() { incompleteStores.append("your map history") }
        // Tier-2's in-memory travel snapshot (cities by day key) goes with the vault it was read from.
        tierTwoTravel.publish(.none)
        forgetWorldPlacesCarsAndBackgroundMapping()
        WorldMapPreferences.clearAll()
        // Advanced period tracking's device-only switch (World build, `b3-period-settings`): how the
        // person tracks their cycle, so it goes with everything else.
        CyclePreferences.clearAll()
        // The companion-feelings settings and three run markers (G3, 2026-11-13).
        clearSettingsAndRunMarkersForWipe()
        // Worry Box notes are the app's most sensitive free-text data and a no-lock user has no
        // other bulk-wipe path — purge the sealed rows + the device-local let-go count. `!= true`
        // like the funnel's sealed hooks: a nil (unwired) hook or a failed row delete must surface,
        // because the delete dialog promises "Worry Box notes" by name.
        if worryBoxResetHook?() != true { incompleteStores.append("your Worry Box notes") }
        // Private memories (G9-3, "Keep private"): sealed rows, keyless and ungated, so a locked phone
        // and a no-lock phone lose them too. The store rebuild below also takes them; this leg is the
        // one that reports a failure by name.
        if !deleteAllPrivateMemoriesForWipe() { incompleteStores.append("your private memories") }
        // Received-heart records (friend names, fingerprints, glow, rate-limit keys) outlive the
        // trust-vault wipe otherwise; clear the device-local sidecar too.
        heartLedger.clearAll()
        // Moderation reports (who reported whom, and the reported artwork hashes) are device-local
        // social data — clear them on "Reset everything" like the heart ledger.
        moderationLedger.clearAll()
        // Friends' cached fuzzy state + appearance is device-local social data — clear it too.
        friendStateCache.clearAll()
        // Closeness signal (in-person interaction counts + close-slot assignment) — device-local; clear it.
        closenessLedger.clearAll()
        // Per-GTIN last-used serving counts (feedback #13) are a device-local `UserDefaults` sidecar like
        // the ledgers above — clear them so a remembered "2 servings" for a scanned product doesn't
        // outlive a wipe. `deleteAllData` reaches this via its `resetAll()` call, so both wipe paths cover
        // it. A plain `UserDefaults` removal has no failure signal, so it reports no incomplete store.
        BarcodeServingMemory.clearAll()
        MealUsualsHiddenMemory.clearAll()
        // The Log-activity "Recent" chips (`fernlet.recentActivityTypes`): the last five workout
        // types picked, rendered to whoever holds the phone next. Same class of device-local
        // `UserDefaults` sidecar as the serving memory above; a plain removal has no failure signal.
        RecentActivityTypeMemory.clearAll()
        // The person's own maximum heart rate (Workout setup's "My max heart rate",
        // `fernlet.workoutCues.maxHeartRate`): a fact about their body, unlike the heart-rate switches
        // beside it, which are kept. Same plain `UserDefaults` removal, no failure signal.
        WorkoutZonePreferences.clearMaxHeartRate()
        // "Not now" on a strength check (`fernlet.workoutCalibration.askAgainFrom`): when a check may
        // be offered again — a trace of what the person did on a day, so it goes with the history it
        // was about. Same plain `UserDefaults` removal, no failure signal.
        WorkoutCalibrationDeferral.clear(in: calibrationDeferralDefaults)
        // The weight steps picked in the workout runner (`fernlet.workoutWeightSteps`): they name the
        // gear the person trains with. Same plain `UserDefaults` removal, no failure signal.
        GuidedWeightStep.clearAll()
        // Which recipes this device already spent its one automatic web-image download on — the
        // same class of device-local `UserDefaults` sidecar; clear it with the others so the
        // bookkeeping doesn't outlive the recipes it described.
        RecipeWebImageAttemptMemory.clearAll(defaults: webImageAttemptDefaults)
        // The local correction memory (research §26 fix 1.10): the searches this person typed and the
        // foods they chose for them — food-name/consumption data, and a legible record of what someone
        // holding the phone next would see promoted to rank 1. Same class of device-local `UserDefaults`
        // sidecar as the three above, and cleared with them. The second line is not housekeeping: the
        // live `FoodCatalog` holds its own in-memory copy of this map (`setSearchAliases`), so without
        // republishing the emptied snapshot the wipe would leave every corrected query still answering
        // with the user's remembered pick until the app is relaunched — the "deleted but still there"
        // state this funnel exists to prevent. No failure signal on a plain defaults removal.
        FoodSearchCorrectionMemory.clearAll(defaults: foodSearchCorrectionDefaults)
        foodCatalog.setSearchAliases([:])
        // The same memory holds the recipe picks (F9b), which the catalog keeps as a second snapshot.
        foodCatalog.setRecipeSearchPicks([:])
        // The recipe editor's "grams in one" memory (F4b): the sizes this person gave for foods in place
        // of a USDA typical size — food and consumption data, the same class of device-local
        // `UserDefaults` sidecar as the correction memory above. Saved recipe lines carry their own grams,
        // so clearing it changes no recipe, only which sizes the editor offers. No failure signal.
        RecipePortionGramsMemory.clearAll(defaults: recipePortionGramsDefaults)
        // The workout tombstone ring (`fernlet.workout.tombstones`): up to 200 ids of removed
        // workouts whose app-authored Health delete may never have confirmed. After this funnel
        // there are no local rows left for a tombstone to guard, and a survivor would make the
        // workout observer DELETE a still-existing app-authored Health sample on the next
        // re-enable — even against an explicit "keep my Health samples" answer. Correct for both
        // wipe choices: the delete path already removed the samples, the keep path wants re-import,
        // not deletion. No failure signal.
        workoutTombstones.clearAll()
        // The workouts waiting for Apple Health (`fernlet.workout.healthRetries`, watch plan step 9, E): ids and
        // day keys of workouts this wipe deletes. A survivor would only be dropped at the next try, but a wipe
        // leaves no trace of the log. No failure signal.
        workoutHealthRetries.clearAll()
        // Group activities (hosted/joined rosters + join tokens) — device-local social data, never synced;
        // clear the sidecar too (the manager owns it, mirroring the clothing-shop clearAll seam).
        meshFeatures.activities.clearAll()
        // The guided runner's in-flight run and today's workout plan, each with its file.
        incompleteStores += clearGuidedWorkoutStateForWipe()
        // The cooking runner is the SAME class of live writer: an in-flight cook is mirrored to its own
        // app-group file that a foreground/launch `reconcileCookingRunFromAppGroup` re-reads and adopts
        // (resurrecting a "Cooking in progress" resume card on a supposedly-wiped device — and leaving the
        // recipe name + current step text on the Lock Screen). Cooking never auto-logs, so there is no
        // re-log hazard, but the file + Live Activity must still be stopped unconditionally at the wipe.
        cookingRunState = nil
        if !cookingRunStateStore.clear() { incompleteStores.append("widget data") }
        syncActivity { await CookingActivityBridge.end() }
        // The device-local facts and the settings backup (split out for the 60-line rule, R4).
        incompleteStores += clearDeviceFactsAndSettingsBackupForWipe()
        // LAST, and after every sealed-row delete in BOTH wipe legs — the funnel's `periodData`/
        // `intimacyData`/`journalData` hooks upstream and `worryBoxResetHook` just above. Deleting
        // rows frees SQLite pages; it does not erase them, so the ciphertext can sit in `-wal`
        // frames and the freelist until reused. This destroys and re-creates the sealed store file
        // itself, taking that residue (and the `_SUPPORT` external-blob directory) with it.
        //
        // Row-delete first, rebuild second, deliberately: a rebuild that fails still leaves the
        // rows gone, whereas rebuilding first would hand a failing purge an intact store to leave
        // rows in. Keyless, like the row deletes — it must work while the app is locked.
        //
        // Placed in `resetAll()` rather than in `deleteAllData` so it runs ONCE per wipe and covers
        // the standalone "Reset everything" too (same reasoning as `worryBoxResetHook`).
        if sealedStoreRebuildHook?() == false { incompleteStores.append("your sealed store") }
        return incompleteStores
    }

    /// The device-facts leg of ``resetAll()``, split out of it for the 60-line rule (R4) when the
    /// settings backup joined it (owner bug 2026-12-01). Registered as a wipe leg in
    /// `PrivacyWipeCoverageTests`, so its body is scanned like `resetAll`'s own.
    ///
    /// - Returns: The frozen store names of anything it could not clear.
    private func clearDeviceFactsAndSettingsBackupForWipe() -> [String] {
        var incompleteStores: [String] = []
        // Device-local sensitive-surface visibility resolution — reset to "unresolved" so a fresh start
        // has nothing chosen (resetDiary already restored the settings gate to its defaults).
        clearSensitiveVisibilityResolution()
        // The same suite's first-workout Health-offer fact: a fresh start may be asked once more —
        // and only if HealthKit would really show a sheet, so an answer given before the wipe is
        // never silently turned back into sharing. A plain defaults removal; no failure signal.
        clearWorkoutHealthOfferResolution()
        // The age determination is device-local and re-derivable from the Apple Account, so a wipe drops
        // it too rather than leaving a wiped device still holding a verdict about its user. Both gates
        // return to fail-closed until the user verifies again.
        ageAssurance.clear()
        // Last of `resetAll`'s `UserDefaults` legs: the settings backup still holds what they cleared, so
        // it is replaced by a copy of the cleared domain (`SettingsDefaultsKeeper`, owner bug 2026-12-01).
        if let keeper = SettingsDefaultsKeeper.standard, !keeper.replaceBackupAfterWipe() {
            incompleteStores.append("leftover traces in your local records")
        }
        return incompleteStores
    }

    /// The device-only records of what came in from somebody else: the exchange files' replay ledger, the
    /// coach links' inbox (plans waiting for a decision, receipts, whose links are off), the paired coaches
    /// with their keys, and their videos and copies. All are tried; true when none is left.
    private func clearReceivedItemRecordsForWipe() -> Bool {
        var isClear = true
        do {
            try ExchangeImportLedger.shared.reset()
        } catch {
            isClear = false
        }
        do {
            try coachLinkInbox.reset()
        } catch {
            isClear = false
        }
        do {
            try coachBook.reset()
        } catch {
            isClear = false
        }
        do {
            try coachFiles.reset()
        } catch {
            isClear = false
        }
        return isClear
    }

    /// The settings-and-markers leg of ``resetAll()`` (G3, 2026-11-13), split out of it for the
    /// 60-line rule (R4). Registered as a wipe leg in `PrivacyWipeCoverageTests`, so its body is
    /// scanned like `resetAll`'s own. Plain `UserDefaults` removals: no failure signal.
    private func clearSettingsAndRunMarkersForWipe() {
        // Whether an unknown barcode is looked up with no tap: a consent answer, asked afresh after a wipe.
        BarcodeAutoLookupChoice.clearAll()
        // The companion-feelings settings (owner 2026-11-13: Delete everything "really means
        // everything"): the appetite-cues switch and the sleep window go back to their defaults.
        CompanionEmotionPreferences.clearAll()
        // Game feel item 1: the "Sprout talks in panels" switch and the day's record of which panels it
        // has already opened with a line. Nothing about what was logged.
        WorldPlateVoice.clearAll()
        // G8: the gentle reminders' record — breathing and grounding finish dates and which cards
        // showed or were put off when.
        AmbientReminderMemory.clearAll()
        // The daily check-in's repeat history (2026-12-11): which line went to which day, and a line can say
        // what the logs looked like.
        DailyCheckInPlanner.clearHistory()
        // And the check-ins already scheduled (owner, 2026-12-11): their words were picked from the logs the
        // wipe deletes. The pending requests are the setting itself, so the check-in is off until turned on again.
        NotificationService.cancelDailyCheckIn()
        // Game feel item 10 (2026-12-02): the coin count last shown, so the next one counts up.
        CoinArrivalMemory.clearAll()
        // Instagram / TikTok post reading (2026-11-30): each site's daily tally of posts asked for
        // and the end of a rest after a refusal. Nothing about which posts.
        RecipePostTally.clearAll()
        // Three traces of use nobody decided should survive (the former "Open gaps"): the
        // past-day scores' last-run day, and the past-day journal scrub's latch and retry
        // counter. Post-wipe both jobs simply run once more over an empty store.
        LaunchPreparationService.clearDayScoreRunMarker()
        pastDayJournalScrubDefaults.removeObject(forKey: Self.pastDayJournalScrubFlagKey)
        pastDayJournalScrubDefaults.removeObject(forKey: Self.pastDayJournalScrubAttemptsKey)
        // The recovery code's one-time offer flag (G9-2): a trace that a sealed backup was turned on
        // here. Post-wipe the offer may show once more, and only when no code exists.
        RecoveryCodePresenter.clearOfferedFlag(in: .standard)
        // The recipe book's pending "Your recipe parts are now their own recipes" note: the recipes it
        // speaks of are gone with the wipe.
        webImageAttemptDefaults.removeObject(forKey: Self.recipePartsMigratedNoteKey)
        // The step-tags read latch (2026-11-30): the recipes it read are gone with the wipe; a later
        // read finds an empty book, and recipes saved afterwards get their tags on their own route.
        webImageAttemptDefaults.removeObject(forKey: Self.recipeStepTagsReadKey)
        // The recipe book's filter (game-feel item 5, 2026-12-02): what it shows, how it sorts and which
        // groups are folded, remembered on this iPhone (`@AppStorage` in `RecipeBookSheet`). A trace of
        // how the book was used; a wiped install opens the book as new, All by type, nothing folded.
        webImageAttemptDefaults.removeObject(forKey: "recipeBook.show")
        webImageAttemptDefaults.removeObject(forKey: "recipeBook.sort")
        webImageAttemptDefaults.removeObject(forKey: "recipeBook.foldedGroups")
        // The closet's sort and folded groups (game-feel item 4, 2026-12-02), remembered on this iPhone
        // (`@AppStorage` in `WardrobeView`). A trace of how the closet was used; a wiped install opens it as new.
        webImageAttemptDefaults.removeObject(forKey: "fernlet.closet.sort")
        webImageAttemptDefaults.removeObject(forKey: "fernlet.closet.folded")
        // "Remove from this iPhone" on the full packaged-food list (2026-12-12): a choice, cleared so a wiped
        // install gets the list at its next launch as a new one does.
        brandedCatalogLoader.forgetRemoval()
    }

    /// The guided-workout leg of ``resetAll()``, split out of it for the 60-line rule (R4) when
    /// today's plan joined the in-flight run here (e7, 2026-11-10). Registered as a wipe leg in
    /// `PrivacyWipeCoverageTests`, so its body is scanned like `resetAll`'s own. Returns the names of
    /// what could not be deleted.
    private func clearGuidedWorkoutStateForWipe() -> [String] {
        var incomplete: [String] = []
        // The guided-workout runner mirrors an in-flight run to an app-group file that a
        // foreground/launch `reconcileGuidedRunFromAppGroup` re-reads — and a naturally-finished run
        // re-LOGS a workout back into the store (`finishGuidedRunLogging` → `addWorkout`; the dedup
        // guards are empty on a just-wiped store, and with sync on the resurrected day re-uploads to
        // iCloud). It is a live writer like the widget queue, so a wipe must stop it. Clear the file
        // UNCONDITIONALLY: a Live-Activity finish can leave the run only in the file with
        // `guidedRunState` already nil, so `abandonGuidedRun`'s non-nil guard is too weak here.
        guidedRunState = nil
        // An outdoor run's line so far, whether or not this launch ever adopted the run; the map's own wipe
        // (`worldFog.clearAll()`) takes the saved and waiting lines with the rest of its vault.
        guidedOutdoor.drop()
        maxHeartRateNotice = nil
        watchRunForMaxCheck = nil
        // R7: a file that survives the wipe is re-adopted by the next reconcile — the very
        // resurrection this leg exists to prevent — so name it with the other app-group files.
        if !guidedRunStateStore.clear() { incomplete.append("widget data") }
        // The watch erases what it holds when it hears of the new pairing this starts.
        if !watchLink.wipe() { incomplete.append("widget data") }
        if watchMapStarted { watchMap.forget() }
        forgetWatchTopo()
        syncActivity { await GuidedWorkoutActivityBridge.end() }
        // Today's workout plan (e7): the sessions, "Anything else?" as it was typed, and the limits
        // the plan was built around. Memory first, so the session stops showing it whatever the disk
        // says; then its device-only file, which the next launch would otherwise read back.
        forgetTodaysGuidedPlanForWipe()
        if guidedPlanFile?.clear() == false { incomplete.append("today's workout plan") }
        return incomplete
    }

    /// Whether the mood and energy trends were worked out on the other side of a decoy's edge, so they
    /// are the wrong journal's: hidden until the rebuild the edge scheduled.
    private var journalSignalsAreStale: Bool { signalsAreDecoy != duressSessionActive }
    /// The derived signals that come from the journal.
    private static let journalSignalNames: Set<String> = ["moodTrend", "energyTrend"]

    /// The days the launch's own rebuild reads, noting which side of a decoy they are from.
    private func signalRebuildDays() -> [String: FernletDay] {
        signalsAreDecoy = duressSessionActive
        return visibleDays()
    }

    /// Rebuilds the trends for the side of the decoy now on screen — after the unlock has drawn, never
    /// inside it: a duress unlock must take no longer than a real one.
    private func scheduleDecoySignalRebuild() {
        Task { [weak self] in
            await Task.yield()
            self?.rebuildDerivedSignals()
            self?.watchDecoyMayHaveEnded()
        }
    }

    private func rebuildDerivedSignals() {
        signalsAreDecoy = duressSessionActive
        derivedSignalsService.rebuild(allDays: visibleDays(), todayKey: todayKey, isSickToday: isSick(on: todayKey))
        // The exercise score's day call reads the two days before today; they are re-read whenever
        // the readiness line is, so a sync or an edit that changed them reaches today's score.
        diary.invalidateExerciseDayCall()
    }

    /// Whether resting today counts toward the day (an earned rest day with no session logged, and
    /// not an unwell day). Move shows one plain line then, with no number
    /// (`MoveRestDayCopy.earnedRestLine`).
    var restingTodayCounts: Bool { diary.restingTodayCounts }

    /// Post-save hook: rebuild derived signals (existing behavior) plus a TODAY-ONLY milestone
    /// catch-up so a milestone award lands the moment the triggering log persists (journal saved,
    /// meal logged, water target met…). Today-only keeps the per-save cost O(today's entries); the
    /// full-history reconcile runs at the coin-ledger trigger points (launch/foreground/sync/buy).
    private func handleAfterSnapshotSave(didPersist: Bool) {
        rebuildDerivedSignals()
        reconcileMilestones(days: [todayKey: day])
        // A silly stat that just appeared earns its stamp now, not at the next launch (debounced,
        // and inert once every stat has its stamp).
        sillyStats.scheduleRetally(store: self)
        guard didPersist else { return }
        // Whatever the watch logged is on disk with the rest of today, so it can hear of it again.
        watchLink.hasUnsaved = false
        // Mirror the benign widget snapshot on the same flush path every mutation funnels through
        // (SnapshotSaveCoordinator.schedule()/flushPending() → performSnapshotSave → here).
        publishWidgetSnapshot()
        publishMessagesCatalog()
    }

    // MARK: - Widget bridge (FernletWidgets extension)

    /// Called once from ContentView at store-ready: wires the mirror, drains any actions the
    /// widget queued while the app was closed, and publishes the initial snapshot.
    func activateWidgetBridge() {
        ensureWidgetSnapshotMirror()
        // Reconcile the cooking walker and the guided run the instant an in-process App Intent (Live
        // Activity "Next" / "Done set" / "Skip rest", or Siri) writes the advanced run, instead of only on
        // the next scenePhase `.active`. Each is registered once.
        if cookingIntentObserver == nil {
            cookingIntentObserver = NotificationCenter.default.addObserver(
                forName: .cookingRunAdvancedByIntent, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reconcileCookingRunFromAppGroup() }
            }
        }
        // A Lock Screen button's update of the workout card asks this store for the distance and climb outdoors.
        lendGuidedCardNumbers()
        if guidedIntentObserver == nil {
            guidedIntentObserver = NotificationCenter.default.addObserver(
                forName: .guidedWorkoutRunAdvancedByIntent, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reconcileGuidedRunFromAppGroup() }
            }
        }
        // From here this store's cue director re-arms the background cue for every Lock Screen move,
        // so the launch-time armer (state-map risk `guided-workout-run#0`) stands down.
        GuidedRunIntentCueArmer.shared.storeTookOver()
        processPendingWidgetActions()
    }

    /// Wires the privacy-filtered Messages picker catalog after the loaded app becomes ready.
    /// Future publications arrive only through the durable-save branch above.
    func activateMessagesCatalog() {
        if messagesCatalogPublisher == nil {
            messagesCatalogPublisher = FernletMessagesCatalogPublisher(directory: messagesCatalogDirectory)
        }
        publishMessagesCatalog()
    }

    /// Advances the store to the current wall-clock day when the app has crossed local midnight while
    /// resident. `FernletStore` is built once at launch and its `todayKey` is otherwise pinned forever
    /// (see `processPendingWidgetActions`), so a meal/edit made after midnight on a still-resident app
    /// would file under the launch day — showing during the session but vanishing from "Today" after the
    /// next cold launch re-keys. This re-keys the diary IN PLACE instead: it flushes the outgoing day
    /// under its OWN (old) key first (so nothing logged just before the rollover is lost), swaps the
    /// in-memory `day` to the new day's persisted content, then refreshes the derived signals, coin
    /// ledger, and widget mirror for the new day. No-op (returns false) when still on the same day.
    ///
    /// Called on foreground (`scenePhase == .active`) and defensively at the start of the interactive
    /// meal-commit path so a meal typed just after midnight is filed on the correct new day.
    ///
    /// Discardable by design (R7): the `Bool` reports whether the day ADVANCED, not whether the work
    /// succeeded — "still the same day" is the overwhelmingly common answer and nothing to act on.
    /// The failure that could occur inside (the diary declining the re-key) is audited there.
    @discardableResult
    func refreshCurrentDayIfNeeded(now: Date = Date()) -> Bool {
        let currentDayKey = FernletDate.dayKey(for: now)
        guard currentDayKey != todayKey else { return false }
        // Persist the outgoing in-memory state (day + recentMeals + …) under the OLD key BEFORE it
        // advances, so a log made just before this rollover isn't lost. `flushPending` is a no-op when no
        // save is pending (the outgoing day's row is then already durable). `currentSnapshot()` reads
        // `todayKey`, which is still the old key here, so the flush is correctly keyed to the old day.
        snapshotSaveCoordinator.flushPending()
        // R7: `false` means the diary was already on this key — impossible behind the guard above,
        // and if it ever happened the derived rebuilds below would be re-keying to a day the diary
        // never moved to. Named rather than assumed.
        if !diary.advanceCurrentDay(to: currentDayKey) {
            FernletAuditLog.log("day.rollover.diaryDeclined", context: ["day": currentDayKey])
        }
        // Yesterday's dishes are yesterday's on the household's table too, and yesterday's drinks and walks the plants' and pets'.
        householdTable?.householdChanged()
        householdRuntime?.pets?.householdChanged()
        // Re-derive the new day's signals/score and refresh the coin ledger + widget mirror for it.
        rebuildDerivedSignals()
        reconcileCoinLedger()
        publishWidgetSnapshot()
        return true
    }

    /// Drains the widget's pending-action queue (mirrors `processSharedRecipeImportQueue`'s two
    /// call sites: launch .task + scenePhase .active). Rows are claimed atomically (removed under
    /// one file coordination) so a row can never apply twice; each is applied via the canonical
    /// dated water mutation against the row's OWN dateKey, so a tap after midnight with the app
    /// closed still lands on the day it happened (day-rollover safety).
    func processPendingWidgetActions() {
        guard !isProcessingPendingWidgetActions else { return }
        isProcessingPendingWidgetActions = true
        defer { isProcessingPendingWidgetActions = false }

        // The CURRENT wall-clock day, not the launch-pinned `todayKey`: the store is built once at
        // launch and never rebuilt on foreground, so a `+1 water` tap made after midnight on a
        // still-resident app carries the real new-day key. Filtering against the stale launch day
        // would drop that row AFTER `claimAll()` already removed it — a silently lost tap.
        let currentDayKey = FernletDate.dayKey(for: Date())
        var increments: [String: Int] = [:]
        var seenIDs = Set<UUID>()
        for action in pendingWidgetActionQueue.claimAll() {
            guard seenIDs.insert(action.id).inserted,                     // idempotent by row id
                  action.action == PendingWidgetAction.waterPlusOne,      // only known actions
                  FernletDate.date(fromDayKey: action.dateKey) != nil,    // well-formed day key
                  action.dateKey <= currentDayKey                         // never create future days
            else { continue }
            increments[action.dateKey, default: 0] += 1
        }
        for (dateKey, count) in increments.sorted(by: { $0.key < $1.key }) {
            let current = diary.loadDay(for: dateKey).bottleCount
            diary.setBottleCount(current + count, date: dateKey)
        }
        // Always republish (even with zero actions): keeps the widget's dateKey/state fresh on
        // every foreground, catching day rollovers that happened while the app was backgrounded.
        publishWidgetSnapshot()
    }

    /// Wires the widget mirror if it is not wired yet, and hands it back.
    ///
    /// Extracted from `activateWidgetBridge()` by P10 item 4 so the companion background refresh
    /// has a way to reach the mirror on a COLD background wake, where no scene ever ran and
    /// `activateWidgetBridge()` therefore never did. Nothing else changes: the mirror is still
    /// built exactly once, over `appGroupDirectory`, and `publishWidgetSnapshot()` still no-ops
    /// without one — a unit test that injects no mirror stays silent, which
    /// `WidgetBridgeTests.storeWithoutMirrorStaysSilent()` pins.
    ///
    /// - Returns: The store's one mirror.
    @discardableResult
    func ensureWidgetSnapshotMirror() -> WidgetSnapshotMirror {
        if let widgetSnapshotMirror { return widgetSnapshotMirror }
        let mirror = WidgetSnapshotMirror(directory: appGroupDirectory)
        widgetSnapshotMirror = mirror
        return mirror
    }

    /// The benign snapshot the widget would render right now. PRIVACY: score/water/macros plus the
    /// companion's state, name and look (the worn Creation Studio pieces included, none in a decoy;
    /// `FernletStore+CompanionLook.swift`), its widget-safe emotion timeline, when a friend's gold hearts
    /// fade and the stamp book's tokens and days only (both empty in a decoy;
    /// `FernletStore+WidgetExtras.swift`), and the day's protein, carbs and fat targets the map widget's
    /// bars are drawn against (`FernletStore+WidgetMap.swift`).
    ///
    /// Lifted out of `publishWidgetSnapshot()` unchanged — same fields, same order, same `Date()`
    /// stamp — so the background refresh can DIFF a snapshot before deciding whether publishing it
    /// is worth a timeline reload. Building one is pure: it reads the live day, the settings and
    /// the derived signals, and touches no gateway, no network and no disk (the emotion timeline
    /// adds the heart ledger's in-memory mirror and the device-local companion-feelings settings).
    ///
    /// - Returns: The snapshot.
    func currentWidgetSnapshot() -> WidgetSnapshot {
        let macros = macroTotals
        // One clock for the hearts, so the ends and the bands per heart count always agree.
        let heartsAt = Date()
        // The live pair: gold hearts lift what the widget shows, as they lift the World Home
        // (`FernletStore+GoldHearts.swift`); the saved day score never sees the boost.
        return WidgetSnapshot(
            companionStateRaw: liveCompanionState.rawValue,
            score: liveCareScore,
            bottleCount: day.bottleCount,
            hydrationTarget: settings.hydrationTarget,
            macroSummary: WidgetSnapshot.MacroSummary(
                protein: Double(macros.protein),
                carbs: Double(macros.carbs),
                fat: Double(macros.fat)
            ),
            dateKey: todayKey,
            computedAt: Date(),
            companionEmotionTimeline: widgetEmotionTimeline(
                band: liveCompanionState(goldHearts: widgetGoldHeartEnds(at: heartsAt).count),
                bandChanges: goldHeartBandChanges(at: heartsAt)),
            companionName: widgetCompanionName,
            companionLook: widgetCompanionLook,
            goldHeartEnds: widgetGoldHeartEnds(at: heartsAt),
            stamps: widgetStamps(),
            macroTargets: widgetMacroTargets(),
            bandsByGoldHearts: widgetBandsByGoldHearts(at: heartsAt)
        )
    }

    /// The companion's name for the widget: trimmed, and nil when the person never gave it one.
    private var widgetCompanionName: String? {
        let name = settings.companionName.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// The snapshot the widget is rendering right now, read back off the app-group file — or `nil`
    /// when nothing has ever been published (or the file was wiped).
    ///
    /// **It must not install the mirror, which is why it is not `ensureWidgetSnapshotMirror().currentSnapshot()`.**
    /// On a cold background wake there is no mirror, and that is load-bearing:
    /// ``refreshCurrentDayIfNeeded(now:)`` publishes through ``publishWidgetSnapshot()``, which
    /// no-ops without one, so every timeline reload such a wake causes is decided by the refresh
    /// handler's diff and by nothing else. Installing the mirror early — to read one value — would
    /// hand the day roll an unconditional reload the diff never sees. So a mirror that already
    /// exists answers, and otherwise a transient file store READS the same path and is thrown away.
    ///
    /// - Returns: The published snapshot, or `nil`.
    func publishedWidgetSnapshot() -> WidgetSnapshot? {
        if let widgetSnapshotMirror { return widgetSnapshotMirror.currentSnapshot() }
        return WidgetSnapshotFileStore(directory: appGroupDirectory).read()
    }

    /// Whether the published snapshot is for the CURRENT wall-clock day.
    ///
    /// The wall clock rather than ``todayKey``, deliberately: a process resident since yesterday
    /// still carries yesterday's `todayKey` until the roll runs, and comparing the file against
    /// that would answer "same day" at the one moment the question matters. This is the same clock
    /// ``refreshCurrentDayIfNeeded(now:)`` defaults to, kept in one place so two callers cannot
    /// disagree about what day it is.
    ///
    /// `false` when nothing has been published at all — there is then no day to be current, and the
    /// caller that asks (decision D-10.4.8's queue skip) wants a publish in exactly that case.
    var publishedWidgetSnapshotIsForCurrentDay: Bool {
        publishedWidgetSnapshot()?.dateKey == FernletDate.dayKey(for: Date())
    }

    /// Whether the widget's pending-action queue still holds rows nothing has drained.
    ///
    /// Read (never claimed) — `records()` is the queue's non-destructive door, so asking does not
    /// consume a row. P10 item 4's background refresh asks before it publishes anything: a queued
    /// "+1 water" has already been applied OPTIMISTICALLY to the mirrored snapshot file by the
    /// widget's own App Intent, and republishing the app's lower count before
    /// `processPendingWidgetActions()` has folded the row in would make the widget's water count go
    /// backwards in front of the person. §17.2 limits the handler to its seven steps, so it may not
    /// drain the queue itself; it skips the publish instead and leaves the optimistic state
    /// standing until the next foreground.
    var hasUndrainedWidgetActions: Bool {
        !pendingWidgetActionQueue.records().isEmpty
    }

    /// Writes the benign snapshot to the app-group container + reloads widget timelines. No-op
    /// until `activateWidgetBridge()` has wired the mirror. PRIVACY: score/water/macros only.
    ///
    /// Unconditional, and deliberately still so: every caller of this is a persisted save, a day
    /// roll or a queue drain, each of which is a change by construction. The diffing alternative is
    /// `WidgetSnapshotMirror.publishIfContentChanged(_:)`, which only the background refresh uses.
    func publishWidgetSnapshot() {
        // The watch's faces show what the widgets do (watch plan step 11), with or without a widget here.
        guard let widgetSnapshotMirror else { return sendListToWatch() }
        let snapshot = currentWidgetSnapshot()
        widgetSnapshotMirror.publish(snapshot)
        sendListToWatch(showing: snapshot)
    }

    /// Publishes bounded packet metadata for the Messages extension. A failed App Group write is
    /// non-authoritative: the canonical repository remains intact and the prior catalog stays.
    func publishMessagesCatalog() {
        guard let messagesCatalogPublisher else { return }
        guard !messagesCatalogPublisher.publish(from: self) else { return }
        FernletAuditLog.log("messagesCatalog.publish.unavailable", context: [:])
    }

    /// Roadmap G1, F10: a branded catalog load that FAILED (offline, not downloaded yet) is tried again
    /// on a later foreground activation, at most once per `BrandedCatalogResourceLoader.retryInterval`,
    /// instead of waiting for the next cold launch. A no-op once the catalog is attached.
    func retryBrandedCatalogIfNeeded() {
        let catalog = foodCatalog
        Task { [brandedCatalogLoader] in await brandedCatalogLoader.retryIfNeeded(into: catalog) }
    }

    func deferredPostLaunchTasks() {
        let deferredDayKey = todayKey
        derivedSignalsService.scheduleDeferredRebuild(
            allDaysProvider: { [weak self] in self?.signalRebuildDays() ?? [:] },
            isSickTodayProvider: { [weak self] in self?.isSick(on: deferredDayKey) ?? false },
            todayKey: deferredDayKey
        )
        // Catches the async-load path (whose private init reconciled against a possibly-cold cache) and
        // any day that became active since launch. Idempotent, so a second pass is cheap and safe.
        reconcileCoinLedger()
        // Best-effort: bring up the full branded food catalog (an asset pack Apple hosts) and attach it to
        // the live catalog for barcode + search. Non-blocking and failure-tolerant — the base catalog serves
        // until (and if) this attaches; a missing pack just leaves us on base coverage.
        let catalog = foodCatalog
        Task { [brandedCatalogLoader] in await brandedCatalogLoader.loadBrandedCatalog(into: catalog) }
        migrateAndBindOwnPhotoKey()
        // Perf review 2026-10-31: the June catalog move left 38 MB of decoded-JSON caches nothing reads.
        Task.detached(priority: .utility) { OrphanedCacheSweep.run() }
    }

    /// Security-hardening Phase 5 (5a-3): re-seal every own photo from the pre-split shared media
    /// key onto the own-photos key, eagerly, once per launch until it is proven complete.
    ///
    /// Eager on purpose. A lazy, read-triggered migration would leave every photo the user never
    /// reopens sealed under the backup-restorable key indefinitely — and "own photos stop being
    /// readable off this device" is the whole point of the split, so the corpus has to be swept,
    /// not sampled. The read-path dual-open fallback covers only the window until this finishes.
    ///
    /// Off the main path in two senses: it runs from `deferredPostLaunchTasks` (after the UI is
    /// up), and on a detached utility task so the file I/O never touches the main actor. The
    /// migrator builds its OWN key providers inside that task — `PrivateMediaKeyProviding` is not
    /// `Sendable`, so the store's providers must not travel with it — and only `URL` values cross
    /// the boundary. Fully idempotent and cheap after completion: the latch short-circuits it, and
    /// even without the latch a migrated corpus costs one GCM open per file.
    ///
    /// Step 5c hangs the binding evaluation off the same task, in this order and no other: the
    /// re-seal pass must report completion BEFORE the gate is even consulted, because the latch it
    /// sets is the proof that no own file is still readable only under the pre-split key. The gate
    /// then refuses unless the user also has a cross-device route (escrow backup on, or recorded
    /// consent), so a launch never silently trades away their phone-swap recovery.
    ///
    /// Crypto-standardization Phase 2.3 appends the media FORMAT pass to the same task, LAST —
    /// the ordering contract: the format migrator defers own-root candidates while the key latch
    /// is unset, so running it after the key pass is what lets it convert on the same launch. It
    /// sweeps the same two roots the census aggregator reads (`photoDocumentsDirectory` and
    /// `proximitySupportRoot`), so migrator and census cover identical paths by construction.
    /// The binding outcome is recorded BEFORE the format pass, unmoved from its shipped timing:
    /// the Privacy & Data custody state must not wait behind the format sweep on the converting
    /// launch — the format pass never reads binding state, and its only ordering need is
    /// key-pass-then-format-pass, which holds either way.
    private func migrateAndBindOwnPhotoKey() {
        let documentsDirectory = photoDocumentsDirectory
        // Same property `CryptoFormatCensus.Inputs.production(for:)` reads (via the adapter's
        // `proximitySupportDirectory`); only `URL`s cross the isolation boundary — the migrators
        // build their own non-Sendable key providers inside the task.
        let proximityDirectory = proximitySupportRoot
        // The COMMIT PROOF, not the preference. A launch that bound on the stored flag alone would
        // re-decide, on every boot, that a switch someone once flipped is a cross-device route —
        // including for a user whose every upload has failed since. Read on the main actor and
        // carried in as a Bool, because only `Sendable` values may cross into the detached task.
        let escrowRouteCommitted = OwnPhotoEscrowCommitLedger().isCommitted
        Task.detached(priority: .utility) { [weak self] in
            // The ONE own-photo sweep since the crypto standardization round retired
            // `OwnPhotoKeyMigrator` (owner decision, 2026-08-29). This used to run second, after the
            // key pass, under an ordering contract that no longer has two sides — and the binding
            // gate now reads THIS latch, so the bind has to follow it rather than precede it. The
            // returned Bool is the latch state, not the tally; the pass's own
            // `privateMedia.formatMigrationPass` audit line names every bucket.
            let sweepLatched = MediaAtRestFormatMigrator.standard(
                documentsDirectory: documentsDirectory,
                proximitySupportDirectory: proximityDirectory
            ).run()
            // Refuse WITHOUT touching the keychain when the sweep did not latch: `bindIfEligible`
            // would return the same case, and asking it to would spend a `SecItemCopyMatching` to
            // learn what the Bool in hand already says.
            let outcome = sweepLatched
                ? OwnPhotoKeyBinder(escrowRouteCommitted: escrowRouteCommitted).bindIfEligible()
                : OwnPhotoKeyBindingOutcome.refusedMigrationIncomplete
            await self?.recordOwnPhotoKeyBindingOutcome(outcome)
            let mediaLatched = sweepLatched
            #if DEBUG
            // Phase 3 gate readout: the launch pass's verdict is retained (DEBUG only, nothing
            // shipping gates on it) so a `latch == false` on this device is never rendered as a bare
            // false. `run(maxPasses:)` returns the latch state rather than the tally, so this is a
            // three-way legibility signal — "a pass ran at <t> and did not latch" — and the full
            // residue tally is bought separately with `performPass()` from the readout.
            await self?.recordMediaAtRestLaunchPass(latched: mediaLatched)
            #else
            _ = mediaLatched
            #endif
        }
    }

    #if DEBUG
    /// Records the launch media pass's outcome for the Phase 3 gate readout.
    ///
    /// The launch call site discarded its return value, and its own comment said Phase 3 "reads the
    /// latch plus the census on a real device, never this launch's return value" — which is exactly
    /// the assumption the gate audit found insufficient, because a LATCHED device then produces no
    /// residue evidence at all (`FormatMigrator.run(maxPasses:)` opens `if latch.isComplete { return
    /// true }`). Nothing shipping gates on this.
    private func recordMediaAtRestLaunchPass(latched: Bool) {
        mediaAtRestLaunchPassLatched = latched
        mediaAtRestLaunchPassCompletedAt = Date()
    }

    /// What the launch media pass's `run()` returned, or nil when none has finished this process.
    private(set) var mediaAtRestLaunchPassLatched: Bool?
    /// When the launch media pass finished.
    private(set) var mediaAtRestLaunchPassCompletedAt: Date?

    /// The Phase 3 gate readout's process-scoped, non-persisted session (see
    /// ``Phase3ReadoutSession``). Lives here rather than on the view because a sitting spans a
    /// Settings sheet DISMISSAL, and a reading taken before the dismissal must survive it.
    @ObservationIgnored let phase3ReadoutSession = Phase3ReadoutSession()

    /// Whether a readout-funded media pass is running (the control's in-flight guard; the migrator
    /// has none of its own).
    private(set) var mediaAtRestPassInFlight = false

    /// Funds one media at-rest pass and retains its witness.
    ///
    /// `performPass()` returns the full tally — including `unopenableUnprefixed`, the plan's own
    /// residue evidence — and NEVER touches the latch (`markComplete()` is reached only from
    /// `FormatMigrator.run(maxPasses:)` after a clean pass). That is the whole point: gate part (a)
    /// IS the latch, and ordinary states (a device locking mid-pass, a wall root whose key row was
    /// never minted) leave a cleared latch cleared, so a reset here would trade a held proof for one
    /// with no in-sitting recovery.
    ///
    /// It deliberately does NOT follow up with `run(maxPasses:)` on an unlatched device. That loop
    /// SETS the latch on its first clean pass, and the media latch is gate part (a): a latch this
    /// page minted from the foreground would read next launch exactly like one a shipped pass
    /// earned, with the only record of the difference living in process memory a relaunch destroys —
    /// and both pieces of copy the owner confirms say the control does not touch the latch. The next
    /// launch's own pass latches it, which is the reading the gate is entitled to.
    ///
    /// The census is invalidated afterwards for the reason the keyed sealed-column path already
    /// gives: U and K must describe one filesystem state, and the latch bit beside them must be one
    /// read after anything that could have moved it.
    func fundMediaAtRestWitness() async {
        guard !mediaAtRestPassInFlight else { return }
        mediaAtRestPassInFlight = true
        phase3ReadoutSession.setMediaPassInFlight(true)
        let capturedEpoch = phase3ReadoutSession.epoch
        let documentsDirectory = photoDocumentsDirectory
        let proximityDirectory = proximitySupportRoot
        let witness = await Task.detached(priority: .utility) {
            Self.takeMediaAtRestWitness(documentsDirectory: documentsDirectory,
                                        proximityDirectory: proximityDirectory)
        }.value
        if phase3ReadoutSession.recordMediaWitness(witness, epoch: capturedEpoch) {
            phase3ReadoutSession.invalidateCensus()
        }
        phase3ReadoutSession.setMediaPassInFlight(false)
        mediaAtRestPassInFlight = false
    }

    /// The detached half of ``fundMediaAtRestWitness()``: only `URL`s cross the isolation boundary,
    /// and the migrator builds its own non-`Sendable` key providers inside the task (the 2.3 shape).
    private nonisolated static func takeMediaAtRestWitness(
        documentsDirectory: URL,
        proximityDirectory: URL
    ) -> MediaPassWitness {
        let migrator = MediaAtRestFormatMigrator.standard(
            documentsDirectory: documentsDirectory,
            proximitySupportDirectory: proximityDirectory
        )
        let latchBefore = migrator.latch.isComplete
        let result = migrator.performPass()
        return MediaPassWitness(
            stamp: Phase3Stamp(label: "media at-rest pass"),
            result: result,
            latchBefore: latchBefore,
            latchAfter: migrator.latch.isComplete
        )
    }

    /// Drops every Phase 3 readout reading held OUTSIDE ``phase3ReadoutSession``, then clears the
    /// session — the single point every wipe and the duress engage both go through.
    ///
    /// The launch media pass is the retained value that reaches a VERDICT, and it lives on the
    /// store rather than the session because the sitting spans a sheet dismissal. Clearing only the
    /// session would therefore leave a pre-wipe pass standing while the wipe supplied a census zero
    /// over the emptied corpus for free — manufacturing exactly the "gate discharged" reading
    /// `DeleteEverythingFlow` clears the session to prevent.
    func clearPhase3Evidence() {
        mediaAtRestLaunchPassLatched = nil
        mediaAtRestLaunchPassCompletedAt = nil
        phase3ReadoutSession.clear()
    }
    #endif

    /// Whether the user's own-photo key is bound to this device — read from the keychain row itself,
    /// then held as observable state so Privacy & Data can reflect it without polling.
    ///
    /// Initialized at construction (one `SecItemCopyMatching`) rather than defaulted to false, so a
    /// device that is already bound never renders the "lock them to this device" offer for the
    /// instant before the launch pass runs.
    private(set) var ownPhotoKeyDeviceBound = OwnPhotoKeyBinder.isOwnPhotoKeyDeviceBound()

    /// Whether the media at-rest sweep has walked and classified every own-photo location — the half
    /// of the binding gate the user cannot influence. Observable so the settings screen can say
    /// "still preparing" instead of offering a button that would refuse.
    ///
    /// Was `ownPhotoKeyMigrationComplete` over `OwnPhotoMigrationLatch` until that pass was retired
    /// (crypto standardization round, owner decision 2026-08-29); renamed rather than repointed
    /// quietly, because "migration complete" is not what the surviving latch attests. See
    /// `OwnPhotoKeyBinder` for the full history and for what the replacement does not preserve.
    private(set) var ownPhotoSweepComplete = MediaAtRestFormatMigrationLatch().isComplete

    /// Folds a binding evaluation back into the observable custody state.
    ///
    /// Both flags are re-read from their sources rather than inferred from `outcome`: the outcome
    /// says what this evaluation did, the keychain and the latch say what is true.
    private func recordOwnPhotoKeyBindingOutcome(_ outcome: OwnPhotoKeyBindingOutcome) {
        ownPhotoSweepComplete = MediaAtRestFormatMigrationLatch().isComplete
        ownPhotoKeyDeviceBound = OwnPhotoKeyBinder.isOwnPhotoKeyDeviceBound()
        switch outcome {
        case .bound:
            FernletAuditLog.log("privateMedia.ownKeyDeviceBound")
        case .rebindFailed(let status):
            FernletAuditLog.log("privateMedia.ownKeyBindFailed", context: ["status": String(status)])
        case .refusedMigrationIncomplete, .refusedNoRecoveryRoute, .deferredKeyUnavailable:
            break
        }
    }

    /// Re-evaluates the own-photo key binding gate — the seam for events that can newly satisfy it
    /// (the escrow photo backup being switched on, a completed migration).
    ///
    /// A no-op unless both halves hold, and it never *widens* custody: an already-bound row stays
    /// bound, and there is deliberately no un-bind path (see `OwnPhotoDeviceBindingConsent`).
    func bindOwnPhotoKeyIfEligible() -> OwnPhotoKeyBindingOutcome {
        let outcome = OwnPhotoKeyBinder(
            escrowRouteCommitted: OwnPhotoEscrowCommitLedger().isCommitted
        ).bindIfEligible()
        recordOwnPhotoKeyBindingOutcome(outcome)
        return outcome
    }

    /// The user-initiated "lock my photos to this device" ceremony: records explicit consent that
    /// own photos will not restore to a new phone without the escrow backup, then binds.
    ///
    /// Irreversible by design, which is why its only caller puts a WS-5 destructive confirmation in
    /// front of it. Consent is recorded even if the bind then defers on a transient keychain
    /// failure — the user's decision is durable; re-asking would be the wrong remedy.
    func lockOwnPhotosToThisDevice() -> OwnPhotoKeyBindingOutcome {
        FernletAuditLog.log("privateMedia.ownKeyBindingConsentRecorded")
        let outcome = OwnPhotoKeyBinder(
            escrowRouteCommitted: OwnPhotoEscrowCommitLedger().isCommitted
        ).recordConsentAndBind()
        recordOwnPhotoKeyBindingOutcome(outcome)
        return outcome
    }

    @discardableResult func flushPendingSnapshotSave() -> Bool {
        let snapshotSaved = snapshotSaveCoordinator.flushPending()
        // Custom items persist on a separate debounce (their own per-row store). Flush it in lockstep so
        // a newly-designed item can't be lost when its equip reference (in the snapshot) is force-saved
        // on background but the item row's yield-debounced write hasn't run yet.
        customItemService.flushPendingSave()
        // Saved recipes share the same per-row, yield-debounced write — flush them too so a just-saved
        // recipe survives backgrounding.
        savedRecipeService.flushPendingSave()
        // The coin ledger is likewise a separate per-row store with a yield-debounced write; flush any
        // pending earn/spend rows so a just-credited day or a buy can't be lost on background.
        coinLedgerService.flushPendingSave()
        // Same for the milestone ledger — a just-counted care event (or a breathing/worry live hook)
        // must survive backgrounding.
        milestoneLedgerService.flushPendingSave()
        return snapshotSaved
    }

    /// Most loads one reload makes (R2): a change that arrives while one is running is loaded too, and
    /// a burst that outlasts this many is picked up by the next notification.
    private static let maxReloadRounds = 3

    /// Loads what the repository now holds and applies it: a change came from outside.
    ///
    /// Nothing the person does meanwhile is lost. A waiting save is made first (the repository lays it
    /// over what arrived, ``CoreDataFernletRepository/adoptServedSnapshot()``), and if something is
    /// logged while the load runs, that is saved too and the load taken again before anything is
    /// replaced. A change that arrives during a reload is loaded by it, not dropped.
    private func reloadFromRepository() async {
        guard !isReloadingFromRepository else {
            reloadAskedForAgain = true
            return
        }
        isReloadingFromRepository = true
        defer { isReloadingFromRepository = false }
        for _ in 0..<Self.maxReloadRounds {
            reloadAskedForAgain = false
            await reloadOnce()
            guard reloadAskedForAgain else { return }
        }
    }

    private func reloadOnce() async {
        savePendingBeforeReload()
        let snapshot: FernletSnapshot
        if let coreDataRepository = repository as? CoreDataFernletRepository {
            let loaded = await coreDataRepository.loadSnapshotAsync(todayKey: todayKey)
            // A transient Core Data / CloudKit fetch failure — or a nil/undecodable payload — makes
            // loadSnapshotAsync return the EMPTY read-only-recovery fallback. Applying that here would
            // overwrite the live in-memory diary with nothing: every tab would repaint bare parchment
            // and stay blank until the next successful remote-change reload restored it — the
            // intermittent "page blanks out, then loads" symptom. Keep the data we already hold; the
            // repository stays read-only (writes are skipped) until it recovers, and the next
            // successful reload applies real data. `isReloadingFromRepository` is reset by the defer.
            if coreDataRepository.isInReadOnlyRecovery { return }
            // Something was logged while that loaded: it is only in memory, and applying what was
            // loaded before it would drop it. Save it, and load again without giving way.
            if snapshotSaveCoordinator.hasPendingSave {
                guard savePendingBeforeReload() else { return }
                snapshot = coreDataRepository.loadSnapshot(todayKey: todayKey)
                if coreDataRepository.isInReadOnlyRecovery { return }
            } else {
                snapshot = loaded
            }
            coreDataRepository.adoptServedSnapshot()
        } else {
            snapshot = repository.loadSnapshot(todayKey: todayKey)
        }
        apply(snapshot)
    }

    /// Makes the waiting save, if there is one. A save that fails stays owed: it is scheduled again, and
    /// the caller must not replace what it would have written.
    @discardableResult private func savePendingBeforeReload() -> Bool {
        guard snapshotSaveCoordinator.flushPending() else {
            snapshotSaveCoordinator.schedule()
            return false
        }
        return true
    }

    /// Looks for a change from outside now (the app came to the front): a day, a recipe or a setting the
    /// other device sent while this one was away is loaded without waiting for its notification.
    func reloadIfStoreChangedOutside() {
        (repository as? CoreDataFernletRepository)?.checkForOutsideChange()
    }

    private func apply(_ snapshot: FernletSnapshot) {
        let learnFromBefore = settings.tierTwoLearnFrom
        diary.applyDiarySlice(snapshot)
        purgeTierTwoIfLearnFromMoved(from: learnFromBefore)
        // A remote (CloudKit) blob may have been re-encoded by a pre-gate peer that dropped the visibility
        // keys — reconcile immediately, before any read or the derived-signals rebuild below, so a mixed-
        // version sync can't re-open a hidden period/intimacy surface.
        reconcileSensitiveSurfaceVisibility()
        syncCustomExerciseCatalog()
        // A place the other device added or removed may be the one that uses the household's home gym here.
        refreshHouseholdGymBoard()
        connectionSessionLogs = snapshot.connectionSessionLogs
        aiRetryQueueService.apply(snapshot.retryQueue)
        proximityTrustVault.apply(peers: snapshot.trustedProximityPeers, audit: snapshot.trainerAuditEvents)
        connectionInspector.attachStore(self)
        journalSealingCoordinator.refreshAfterSnapshotApply()
        rebuildDerivedSignals()
        // A remote CloudKit change may have brought in rows from another device for any of the per-row
        // stores (coin ledger, custom items, saved recipes) — none are part of the snapshot blob. Refresh
        // each in-memory collection so this device tracks the other's additions; because the stores are
        // append/upsert-only, the next local mutation can't then clobber what just synced in.
        coinLedgerService.reloadFromStore()
        milestoneLedgerService.reloadFromStore()
        customItemService.reloadFromStore()
        savedRecipeService.reloadFromStore()
        // Recipe foods follow whatever recipes the sync brought in (recipes as building blocks), and a
        // multipart recipe from an older device becomes separate recipes.
        migrateRecipePartsAndSync()
        followDeletedFoods()
        householdBookWasSynced()
        // Credit any newly active synced day (and reconcile milestones over the synced-in history).
        // Idempotent — re-running never double-grants.
        reconcileCoinLedger()
    }

    /// G9-3: a remote change brought a newer Tier-2 learn-from date ("Forget patterns" on another
    /// device). This device purges its own pattern store and schedules a save, whose refresh rebuilds
    /// it from that date only. The apply merge already kept the newer of the two dates.
    private func purgeTierTwoIfLearnFromMoved(from before: String?) {
        guard let after = settings.tierTwoLearnFrom, after != before else { return }
        let purged = repository.purgeTierTwoMemories()
        FernletAuditLog.log("memory.forgetPatterns.remote", context: ["purged": purged ? "true" : "false"])
        scheduleSnapshotSave()
    }

    private func currentSnapshot() -> SanitizedSnapshot {
        // forStorage always strips sealed journal text, sensitive health fields
        // (cycle/intimacy/periodPhase) and any old AI day summary so they never reach the synced blob, and returns a
        // SanitizedSnapshot — the only type saveSnapshot accepts. The sealing state is passed in as
        // pure data (the sealed-id set); the strip lives in the nonisolated FernletPersistence module.
        FernletSnapshot.forStorage(
            todayKey: todayKey,
            day: day,
            settings: settings,
            recentMeals: recentMeals,
            previousJournals: previousJournals,
            memories: memories,
            goals: goals,
            workshop: workshop,
            foodItems: foodItems,
            recipes: recipes,
            dailyScores: dailyScores,
            retryQueue: aiRetryQueueService.retryQueue,
            connectionSessionLogs: connectionSessionLogs,
            trustedProximityPeers: proximityTrustVault.trustedPeers,
            trainerAuditEvents: proximityTrustVault.auditEvents,
            sealedJournalIDs: journalSealingCoordinator.sealedJournalIDs
        )
    }

    /// `dailyScores` as they are persisted: the cycle-phase label, the HealthKit scoring contexts and
    /// any old AI day summary removed (`FernletSnapshot.storedDailyScores`). `DailyHealthScore.periodPhase` is
    /// cycle-derived metadata keyed by date, so — exactly like `healthContext.cycle` — it must never
    /// reach the CloudKit-synced blob. The label stays only on the in-memory record (device-only
    /// audit); it is scrubbed here before every persist, so a period-data wipe leaves no synced
    /// residue.
    /// (Internal rather than private only so a regression test can assert the strip.)
    var storedDailyScores: [DailyHealthScore] {
        FernletSnapshot.storedDailyScores(dailyScores)
    }

    private func batchSnapshotPersistence<T>(_ updates: () throws -> T) rethrows -> T {
        let result = try updates()
        snapshotSaveCoordinator.schedule()
        return result
    }


    func markLaunchScreenDismissed() { diary.markLaunchScreenDismissed() }

    /// The bundled food catalog is now a read-only SQLite store opened lazily by `FoodCatalog`, so
    /// there is no heavyweight seed to await at launch. Kept as no-ops for the existing launch/UI
    /// call sites (the 24 MB JSON parse + 13k-struct hydration they used to drive is gone).
    func loadBundledFoodItemsForLaunch() async {
        await diary.loadBundledFoodItemsForLaunch()
        // Step tags first, so parts converted next carry them and recipe foods follow both.
        readRecipeStepTagsOnce()
        // Launch is when an update first meets this device's multipart recipes and stale recipe foods.
        migrateRecipePartsAndSync()
    }

    func ensureBundledFoodItemsSeeded() { diary.ensureBundledFoodItemsSeeded() }
}

// MARK: - Sealed Journal Management (Phase S2) — see JournalSealingCoordinator

extension FernletStore: JournalSealingContext {
    /// Activates the journal under the Private tab's content key — opened by a passcode or, with no
    /// passcode, by the tap. There is no device-key activation any more: while the tab is closed the
    /// journal is closed too, and the device key is only the WRITE fallback (period-data design
    /// 2026-09-30, §9.17).
    func activateSealedJournals(contentKey: SymmetricKey) {
        journalSealingCoordinator.activateSealedJournals(contentKey: contentKey)
        scrubLeakedPastDayJournalsIfNeeded()
    }
    func deactivateSealedJournals() { journalSealingCoordinator.deactivateSealedJournals() }

    /// Whether `dateKey` has a written journal entry this iPhone holds, for Home's looking-back card
    /// (``lookBackPage(now:)``). Asked without a key: the day's unsealed entry ids against the sealed
    /// store's keyless ones, so no words are opened (CAP-2) and an entry whose words never reached this
    /// iPhone does not count. A one-tap mood check-in is not a page.
    func hasWrittenJournalPage(on dateKey: String) -> Bool {
        let written = Set(loadDay(for: dateKey).journals.filter { !$0.isQuickMood }.map(\.id))
        return journalSealingCoordinator.holdsSealedEntry(among: written, dayKey: dateKey)
    }

    /// A sealed journal row was written, re-sealed or deleted (`JournalSealingContext`): the journal
    /// Sealed backup's mutation epoch moves and its upload is owed, so the next hub settle re-exports
    /// it (design 2026-09-30, §4.4). No keychain read; never the enabled switch.
    func sealedJournalStoreDidChange() {
        markSealedBackupDirty(.journalNarratives)
    }

    /// WI-1 one-time scrub: seal + blank historical past-day journal plaintext that leaked into the days
    /// blob before the past-day strip (`DiaryStore.mutatePastDay`) existed. The snapshot sanitizer and
    /// `migrateExistingJournalsToSealedStore` only cover today + `previousJournals`, so days that aged out
    /// of that window keep their plaintext forever. Runs the full-repository scan at most once per device
    /// (gated by a run-once preference); called right after journal activation, when a content/device key
    /// is live. Re-persists only the days the coordinator actually changed.
    ///
    /// WI1-1 robustness: the run-once version flag is advanced **only** on a clean pass (every leaked day
    /// sealed). If a day's seal fails, its plaintext is preserved (no data loss, matching `seal()`), the
    /// flag is left unset so a later launch retries exactly that day — and a bounded attempts counter caps
    /// the retries so a *permanently* failing entry can't make the scan run on every launch forever. Once
    /// the cap is hit the flag is set anyway (give up); going-forward edits to such a day are still covered
    /// by the per-write strip (`mutatePastDay`).
    func scrubLeakedPastDayJournalsIfNeeded() {
        let defaults = pastDayJournalScrubDefaults
        guard defaults.integer(forKey: Self.pastDayJournalScrubFlagKey) < Self.pastDayJournalScrubVersion
        else { return }
        let outcome = journalSealingCoordinator.scrubbedLeakedPastDayJournals(in: repository.loadAllDays())
        // R7: a failed re-persist leaves that day's plaintext journal in the (synced) blob. Counting
        // the failures is what keeps the run-once flag from being advanced over a leak that is still
        // there — a discarded result would mark the scrub clean and it would NEVER re-run.
        var persistFailures = 0
        for (dayKey, day) in outcome.changedDays {
            let persisted = repository.updateDay(
                SanitizedDay.sanitizing(day, sealedJournalIDs: journalSealingCoordinator.sealedJournalIDs),
                for: dayKey, todayKey: todayKey
            )
            if !persisted { persistFailures += 1 }
        }
        if persistFailures > 0 {
            FernletAuditLog.log("journal.pastDayScrub.persistFailed", context: [
                "days": String(persistFailures)
            ])
        }

        // No journal key was active, so the scan could not actually run. Do NOT advance the run-once flag —
        // a no-op pass must not be mistaken for a genuine clean pass and permanently disable the scrub (#3).
        guard outcome.keyActive else { return }

        guard outcome.unsealedFailureCount + persistFailures > 0 else {
            // Clean pass: every leaked past-day journal is sealed. Mark complete; the bulk scan never re-runs.
            defaults.set(Self.pastDayJournalScrubVersion, forKey: Self.pastDayJournalScrubFlagKey)
            defaults.removeObject(forKey: Self.pastDayJournalScrubAttemptsKey)
            return
        }

        // At least one day's seal failed. Don't advance the run-once flag — a later LAUNCH re-runs the scan
        // and retries exactly those still-plaintext days (already-sealed days are skipped, their blob text
        // is now empty). The retry budget counts LAUNCHES, not activations: this method also fires on every
        // lock/unlock transition, so a per-session guard prevents a few activations in one session from
        // exhausting the budget and giving up prematurely (#2).
        guard !pastDayScrubBudgetConsumedThisSession else { return }
        pastDayScrubBudgetConsumedThisSession = true

        let attempts = defaults.integer(forKey: Self.pastDayJournalScrubAttemptsKey) + 1
        if attempts >= Self.pastDayJournalScrubMaxAttempts {
            defaults.set(Self.pastDayJournalScrubVersion, forKey: Self.pastDayJournalScrubFlagKey)
            defaults.removeObject(forKey: Self.pastDayJournalScrubAttemptsKey)
            // Security-relevant: plaintext is being deliberately left unsealed (after the bounded retry
            // cap), so record it on the audit trail the rest of the privacy subsystem is grep-able
            // through — not just stdout.
            FernletAuditLog.log("journal.pastDayScrub.gaveUp", context: [
                "attempts": String(attempts),
                "unsealed": String(outcome.unsealedFailureCount),
                "persistFailed": String(persistFailures)
            ])
        } else {
            defaults.set(attempts, forKey: Self.pastDayJournalScrubAttemptsKey)
        }
    }

    /// Re-arms the one-time past-day scrub after a per-entry seal/re-seal failure (`JournalSealingContext`):
    /// clears the run-once flag and the persisted retry budget so the next activation/launch re-scans ALL
    /// days — including aged-out ones outside the in-memory `previousJournals` window that the per-activation
    /// migrate never visits — and re-seals + strips the leaked plaintext instead of leaving it in the synced
    /// blob forever (F1). The per-session in-memory guard is left as-is: the budget the re-armed scan
    /// consumes is still counted per launch.
    func requestPastDayJournalRescrub() {
        let defaults = pastDayJournalScrubDefaults
        defaults.removeObject(forKey: Self.pastDayJournalScrubFlagKey)
        // Clearing the persisted attempts counter grants a FRESH bounded-retry budget on each newly-detected
        // leak — deliberately prioritizing closing a plaintext leak over bounding rescans. Consequence: on a
        // chronically-failing narrative store (every seal throws), each live seal failure re-arms and resets
        // the budget, so the WI1-1 give-up cap may not be reached. Note the session guard
        // (`pastDayScrubBudgetConsumedThisSession`) only caps the give-up COUNTER at one increment per session;
        // the scan itself (loadAllDays + per-day seal/strip + updateDay) still re-runs on every activation
        // while the run-once flag is unset — cheap in practice (loadAllDays is served from the warm cache and
        // already-sealed days carry empty text). Accepted trade: a persistent plaintext leak should keep being
        // retried rather than be permanently abandoned (#2).
        defaults.removeObject(forKey: Self.pastDayJournalScrubAttemptsKey)
    }

    /// Test seam: clears the in-memory per-session scrub-budget guard so a test can simulate a FRESH app
    /// launch (the per-launch retry budget only advances once per session). Production never calls this.
    func resetPastDayScrubSessionBudgetForTesting() {
        pastDayScrubBudgetConsumedThisSession = false
    }
}

extension FernletStore {
    /// Mutates the day for the given date key (forwards to DiaryStore, which owns the day +
    /// repository round-trip). Kept as a facade member so existing call sites resolve.
    func mutateDay(date: String, _ change: (inout FernletDay) -> Void) -> Bool {
        diary.mutateDay(date: date, change)
    }
}

extension FernletStore: WorkoutSyncContext {
    func workoutExists(id: UUID) -> Bool {
        diary.workoutExists(id: id)
    }

    func workoutExists(healthKitUUID: UUID) -> Bool {
        diary.workoutExists(healthKitUUID: healthKitUUID)
    }

    /// An id whose Apple Health workout is being replaced is left off: the deletion that follows would take the
    /// row with it (`WorkoutHealthWrites`).
    func setWorkoutHealthKitUUID(workoutID: UUID, hkUUID: UUID, date: String) {
        guard !workoutHealthWrites.isRetired(hkUUID) else { return }
        diary.setWorkoutHealthKitUUID(workoutID: workoutID, hkUUID: hkUUID, date: date)
        // Apple Health has it: it no longer waits there (watch plan step 9, E).
        workoutHealthRetries.remove(workoutID)
    }

    /// NOTE J: routes to the PURE diary append, NOT facade `addWorkout`, so a workout imported FROM
    /// HealthKit (already carrying a `healthKitUUID`) is recorded without re-triggering the HK save
    /// loop. The former `addWorkout` path only avoided the loop via its `healthKitUUID != nil` guard;
    /// calling the pure append directly preserves that semantics without depending on the guard.
    func upsertWorkout(_ workout: Workout, date: String) {
        diary.appendWorkout(workout, date: date)
        // An Apple Health import is device-local: record today's (a past day's is recorded by the
        // diary's past-day write).
        if date == todayKey { captureTodayHealthKitResidue() }
    }

    func isWorkoutTombstoned(fernletWorkoutID id: UUID) -> Bool {
        workoutTombstones.contains(id)
    }

    func clearWorkoutTombstone(fernletWorkoutID id: UUID) {
        workoutTombstones.remove(id)
    }

    /// Removes the local row mirroring a Health sample the user deleted in the Health app (observer
    /// deleted-objects path). Matched across days by `healthKitUUID`. Deliberately does NOT restore a
    /// planned row or touch guided/progression bookkeeping — a Health-side deletion is an external event,
    /// not an undo of a completion, so we honour the deletion without re-offering the plan.
    func removeWorkoutByHealthKitUUID(_ hkUUID: UUID) {
        for (dateKey, dayValue) in diary.loadDays() {
            if let row = dayValue.workouts.first(where: { $0.healthKitUUID == hkUUID }) {
                // R7: a failed day write leaves a row mirroring a Health sample the user deleted.
                // Nothing to retry from here (the observer event is spent), so name it.
                if !diary.removeWorkout(id: row.id, date: dateKey) {
                    FernletAuditLog.log("workout.removeByHealthKitUUID.failed", context: ["date": dateKey])
                }
                // An imported row lives in the device cache: drop it there too (past days are
                // handled by the diary's past-day write).
                if dateKey == todayKey { captureTodayHealthKitResidue() }
                return
            }
        }
    }

    /// The weight the energy fallback divides by, only when the body profile was really entered or
    /// imported: the profile's built-in default is nobody's weight.
    var knownBodyWeightKilograms: Double? {
        diary.bodyProfileIsKnown ? effectiveUserProfile.weightKilograms : nil
    }

    /// Writes an imported workout's measured level onto its row. The row is device-local: today's is
    /// re-captured into the residue cache here, a past day's is written there by the diary. A change
    /// schedules a snapshot save, which is also what rebuilds the readiness line that reads the level.
    func setImportedWorkoutLevel(
        _ measured: MeasuredHealthWorkoutLevel?, healthKitUUID: UUID, date: String, keepingEffortLevel: Bool
    ) -> Bool {
        let changed = diary.setImportedWorkoutLevel(
            measured, healthKitUUID: healthKitUUID, dateKey: date, keepingEffortLevel: keepingEffortLevel)
        guard changed else { return false }
        if date == todayKey { captureTodayHealthKitResidue() }
        scheduleSnapshotSave()
        return true
    }
}

extension FernletStore {
    static func load(
        date: Date = .now,
        repository: FernletRepository? = nil,
        savedRecipeRepository: SavedRecipeRepository? = nil,
        persistenceController: PersistenceController? = nil,
        healthKitService: (any HealthKitServicing)? = nil,
        deviceHealthResidueStore: (any DeviceHealthResidueStoring)? = nil,
        statusUpdate: @MainActor @escaping (String) -> Void = { _ in }
    ) async throws -> FernletStore {
        let loadSignpostID = StartupTiming.begin("FernletStore.load")
        defer { StartupTiming.end("FernletStore.load", signpostID: loadSignpostID) }

        let key = FernletDate.dayKey(for: date)
        assert(!key.isEmpty, "today key required")

        statusUpdate("Opening your records...")
        await Task.yield()

        let sharedPersistenceController: PersistenceController?
        if repository == nil {
            let controller = persistenceController ?? PersistenceController.shared
            guard !controller.didFailToLoad else {
                throw PersistenceStoreLoadError.primaryStoreUnavailable
            }
            sharedPersistenceController = controller
        } else {
            sharedPersistenceController = nil
        }

        let activeRepository = StartupTiming.timed("CoreDataFernletRepository.init") {
            repository ?? CoreDataFernletRepository(controller: sharedPersistenceController)
        }
        let savedRecipeService = StartupTiming.timed("SavedRecipeService.init") {
            SavedRecipeService(repository: savedRecipeRepository ?? SavedRecipeRepository())
        }
        let customItemService = StartupTiming.timed("CustomItemService.init") {
            CustomItemService(repository: CustomItemRepository())
        }
        let coinLedgerService = StartupTiming.timed("CoinLedgerService.init") {
            CoinLedgerService(repository: CoinLedgerRepository())
        }
        let milestoneLedgerService = StartupTiming.timed("MilestoneLedgerService.init") {
            MilestoneLedgerService(repository: MilestoneLedgerRepository())
        }

        statusUpdate("Reading recent days...")
        let snapshot: FernletSnapshot
        if let coreDataRepository = activeRepository as? CoreDataFernletRepository {
            snapshot = await coreDataRepository.loadSnapshotAsync(todayKey: key)
        } else {
            snapshot = StartupTiming.timed("FernletRepository.loadSnapshot") {
                activeRepository.loadSnapshot(todayKey: key)
            }
        }

        statusUpdate("Loading saved recipes...")
        await savedRecipeService.loadAsync()
        await customItemService.loadAsync()
        await coinLedgerService.loadAsync()
        await milestoneLedgerService.loadAsync()

        let store = FernletStore(
            snapshot: snapshot,
            todayKey: key,
            repository: activeRepository,
            savedRecipeService: savedRecipeService,
            customItemService: customItemService,
            coinLedgerService: coinLedgerService,
            milestoneLedgerService: milestoneLedgerService,
            healthKitService: healthKitService,
            // The launch path's HealthKit readings live in the ONE production file, the same
            // instance the HealthKit opt-out cleaner empties. Nil means that, here only.
            deviceHealthResidueStore: deviceHealthResidueStore ?? FileDeviceHealthResidueStore.production
        )
        // Today's workout plan file (e7): the production one on the real launch path only. A load
        // handed its own repository or controller is a test's, and keeps the plan in memory.
        // The same for the folder older builds kept AI day summaries in, which only a real launch removes.
        if repository == nil, persistenceController == nil {
            store.openProductionFiles()
        }
        return store
    }
}

extension FernletStore {
    /// The files a real launch has beside its stores. Which place uses a household's home gym here (step 3d) comes first: today's
    /// plan is restored after it. That reads nothing where there is no household.
    private func openProductionFiles() {
        openHouseholdGym(at: .standard)
        (guidedPlanFile, retiredDaySummaryFile) = (GuidedPlanFile.production, RetiredDaySummaryFile.production)
    }
}

extension FernletStore: ProximityTrustPolicy {
    /// Keeps a coordinator's audit in the vault as Fernlet's persisted row, converted by
    /// `FernletConnections`' one conversion (`TrainerAuditEvent.init(_:)`); the rows the app builds
    /// itself go through ``recordTrainerAudit(_:)``.
    func recordSessionAudit(_ audit: ProximitySessionAudit) {
        proximityTrustVault.recordTrainerAudit(TrainerAuditEvent(audit))
    }
}

extension FernletStore: WorkoutPlanningContext {}

extension FernletStore: MealResolutionContext {}

/// The own-photo escrow route's callback seam. The single member
/// (`recordOwnPhotoBackupOutcome(_:)`) lives beside the sealed-backup status writers above, so both
/// routes publish their non-silent status through the same store.
extension FernletStore: OwnPhotoBackupContext {}

extension FernletStore: SealedBackupContext {
    /// The Private tab's content key for every sealed backup payload, from ``hubContentKeyProvider``
    /// — never the journal section's key (design §9.10, review R2-F1). Nil while the tab is closed.
    var sealedBackupContentKey: SymmetricKey? { hubContentKeyProvider?() }
    /// Whether ambient restores wait for the device owner (``SealedBackupRestoreHold``).
    var sealedBackupRestoreAwaitsOwner: Bool { sealedBackupRestoreHold.isHeld }
    /// Whether the owner hold keeps `payloadType`'s pre-reset iCloud copy, so its re-uploads wait.
    func sealedBackupKeepsPreResetCopy(of payloadType: SealedBackupPayloadType) -> Bool {
        sealedBackupRestoreHold.keepsPreResetCopy(of: payloadType)
    }
    /// A disable reconcile deleted `payloadType`'s chunk set: nothing pre-reset is left to keep.
    func recordSealedBackupCloudCopyDeleted(_ payloadType: SealedBackupPayloadType) {
        sealedBackupRestoreHold.forgetPreResetCopy(of: payloadType)
    }
    /// `payloadType`'s restore landed for good: nothing pre-reset is left to keep from a re-upload.
    func recordSealedBackupPreResetCopySettled(_ payloadType: SealedBackupPayloadType) {
        sealedBackupRestoreHold.forgetPreResetCopy(of: payloadType)
    }
    /// The device owner's release of the ambient-restore hold (``SealedBackupRestoreHold/release()``).
    func releaseSealedBackupRestoreHold() {
        sealedBackupRestoreHold.release()
    }
    /// Records the v2 engine's status for `payloadType` (observable; nil drops it).
    func recordSealedBackupV2Status(_ status: SealedBackupV2Status?, payloadType: SealedBackupPayloadType) {
        guard sealedBackupV2Status[payloadType] != status else { return }
        sealedBackupV2Status[payloadType] = status
    }
    /// Whether `payload`'s upload is owed (its in-memory mirror of the persisted re-upload flag).
    func isSealedBackupReuploadOwed(_ payload: SealedBackupPayloadType) -> Bool {
        switch payload {
        case .periodData: return sealedBackupPeriodReuploadDeferred
        case .journalNarratives: return sealedBackupJournalReuploadDeferred
        case .intimacyLogs: return sealedBackupIntimacyReuploadDeferred
        case .worldPassport: return sealedBackupCoordinator.passportReuploadDeferred
        case .sensitiveNotes: return false
        }
    }
    /// The storage preferences the Sealed backup gates read: the app's in-memory copy when wired.
    var sealedBackupPreferences: StoragePreferences {
        sealedBackupPreferencesProvider?() ?? StoragePreferencesStore.currentPreferences()
    }
    /// The payloads whose pre-reset iCloud copy the owner hold keeps right now (Privacy & Data's
    /// status line reads this snapshot on appear and after a switch changes).
    var sealedBackupPayloadsKeptForOwner: Set<SealedBackupPayloadType> {
        sealedBackupRestoreHold.payloadsKeepingPreResetCopy
    }
    func recordRetiredSealedBackupDeleted(_ payloadType: SealedBackupPayloadType) {
        retiredSealedBackupClearedHook?(payloadType)
    }
    func loadAllDaysFromRepository() -> [String: FernletDay] {
        diary.loadAllDaysFromRepository()
    }
    func recordSealedBackupRestoreOutcome(_ outcome: SealedBackupRestoreOutcome, payloadType: SealedBackupPayloadType) {
        sealedBackupRestoreStatus[payloadType] = outcome
    }
    func recordSealedBackupEscrowConflict(_ inConflict: Bool) {
        sealedBackupEscrowConflict = inConflict
    }
    func recordSealedBackupReuploadDeferred(_ deferred: Bool, payloadType: SealedBackupPayloadType) {
        switch payloadType {
        case .periodData: sealedBackupPeriodReuploadDeferred = deferred
        case .journalNarratives: sealedBackupJournalReuploadDeferred = deferred
        case .intimacyLogs: sealedBackupIntimacyReuploadDeferred = deferred
        case .worldPassport: sealedBackupCoordinator.passportReuploadDeferred = deferred
        // The retired payload never seals, so it can never owe a re-upload.
        case .sensitiveNotes: return
        }
        sealedBackupDeferralPersistHook?(deferred, payloadType)
    }

    /// What the days reference for the journal backup (`SealedBackupContext`): the ids every persisted
    /// day that decodes holds, plus the in-memory today and `previousJournals` (a write not saved yet),
    /// and the days whose stored row would not decode. The journal backup exports the sealed rows among
    /// those ids and every sealed row on those days, so an orphan row on a readable day is never
    /// exported (design 2026-09-30, §7.1). Keyless.
    ///
    /// NIL — never a partial set — when the day store's read cannot account for every row
    /// (`FernletRepository.loadAllDaysWithUnreadable()`: read-only recovery, a failed day-row fetch, a
    /// row with no date key). A partial set would make every entry on an unread day an orphan, and the
    /// export would publish that truncated set over the full backup exactly when the day store is
    /// broken (review B3 fix round 1). A day row that merely will not decode names its day instead
    /// (fix round 2): nothing heals it, so failing over it would stop the journal backup for good.
    var sealedBackupJournalReferences: SealedBackupJournalReferences? {
        let stored = repository.loadAllDaysWithUnreadable()
        // The adapter audits the refused snapshot (`sealedBackup.v2.journalDaysUnreadable`).
        guard stored.accountsForEveryRow else { return nil }
        var ids = Set(day.journals.map(\.id)).union(previousJournals.map(\.id))
        for storedDay in stored.days.values {  // R2: bounded by the stored days.
            ids.formUnion(storedDay.journals.map(\.id))
        }
        return SealedBackupJournalReferences(ids: ids, unreadableDayKeys: stored.unreadableDayKeys)
    }

    /// The journal ids the days already hold — the in-memory today and every stored day — read to
    /// decide which restored entries still need a skeleton. A read that came back short only makes a
    /// day look like it lacks one (an unneeded but harmless write, re-checked inside the write), never
    /// the other way round, so the plain read serves here.
    private var journalIDsTheDaysHold: Set<UUID> {
        var ids = Set(day.journals.map(\.id))
        for stored in diary.loadAllDaysFromRepository().values {  // R2: bounded by the stored days.
            ids.formUnion(stored.journals.map(\.id))
        }
        return ids
    }

    /// Rebuilds day-blob journal skeletons for restored journal entries (P3 journal
    /// self-sufficiency; design 2026-09-30, §7.4). See `SealedBackupContext.reinstateJournalEntries(from:)`
    /// for why this exists.
    ///
    /// The skeleton is written with **empty text and no emotions** on purpose. Both are sealed columns;
    /// writing the decrypted values into the day blob would put journal content back into the very
    /// (iCloud-mirrored) blob the sealing exists to keep it out of. What the blob is allowed to hold —
    /// and all the UI needs to render the entry — is the id, tag, and date; the text and emotion chips
    /// are then hydrated by id from the sealed store, exactly as they are after every lock/unlock cycle
    /// (`JournalSealingCoordinator.refreshSealedJournals` / `hydratingDecryptedJournals`).
    ///
    /// Existing ids are never touched, so a restore that races a partially-present day cannot duplicate
    /// or overwrite an entry. Entries are kept in date order to match how the diary renders them.
    ///
    /// Only a day that LACKS one of its skeletons is written (review B3 fix round 1). The merge names
    /// every entry carrying a backup entry's content — unchanged ones too, so a retry after a failed
    /// skeleton write rebuilds what is missing — and a past-day write re-stamps and re-saves the day
    /// row (with iCloud sync on, re-uploads it); rewriting every day of a two-year journal on each merge
    /// would hang the main actor and could put this iPhone's stale copy of a day over the other
    /// iPhone's newer one. An idempotent re-merge writes no day.
    ///
    /// - Returns: False when any day write failed (each failure is audited): the restore then stays
    ///   unresolved and the next session's idempotent merge re-adds the missing skeletons (R1-BR-6).
    func reinstateJournalEntries(from skeletons: [JournalNarrativeSkeleton]) -> Bool {
        guard !skeletons.isEmpty else { return true }
        let held = journalIDsTheDaysHold
        let missing = skeletons.filter { !held.contains($0.id) }
        var allWritten = true
        for (dayKey, rows) in Dictionary(grouping: missing, by: \.dayKey) {
            let written = diary.mutateDay(date: dayKey) { day in
                var known = Set(day.journals.map(\.id))
                for row in rows where !known.contains(row.id) {
                    day.journals.append(
                        JournalEntry(id: row.id, text: "", tag: row.tag, date: row.entryDate, emotions: [])
                    )
                    known.insert(row.id)
                }
                day.journals.sort { $0.date < $1.date }
            }
            // R7: a failed past-day write leaves restored narratives with no skeleton to render
            // through; the restore still proceeds for the other days, but the gap is recorded — and
            // reported, so the restore stays unresolved and is retried.
            if !written {
                allWritten = false
                FernletAuditLog.log("diary.pastDayWriteFailed",
                                    context: ["op": "reinstateJournals", "dayKey": dayKey])
            }
        }
        if !missing.isEmpty { scheduleSnapshotSave() }
        // Hydrate the text back in by id (today + the previousJournals window) — even when no skeleton
        // was missing: a replaced dead row's words still need showing. Older days hydrate lazily on read
        // via `loadDayWithDecryptedJournals`, so nothing is lost for them either.
        journalSealingCoordinator.refreshAfterSnapshotApply()
        return allWritten
    }
}

extension FernletStore: HealthSyncContext {
    func scheduleSnapshotSave() { snapshotSaveCoordinator.schedule() }
}
