import SwiftUI
import CloudKitSync
import FernletConnections
import FernletFoundation
import FernletLock
import HealthKitGateway
import LocalPersistence
import PrivateStoreCore
import ProximityKit
import UserNotifications
#if canImport(UIKit)
import UIKit
import FernletDomainModel
import FernletUI
#endif

/// The `@main` scene entry point: process-wide service bootstrap plus the launch state machine.
///
/// Owns the app-lifetime singletons a cold launch needs before any view exists — the
/// `FernletLockService` (keychain-backed app lock), the `StoragePreferencesStore`, and the
/// ``FernletStoreLoader`` that loads ``FernletStore`` off the first frame. `init()` runs the
/// must-happen-before-launch wiring: installing ``CoreDataHealthKitCacheCleaner`` into the
/// HealthKit gateway's static seam, setting ``FernletNotificationDelegate`` on the notification
/// center (so a cold-launch tap is delivered), and baking the UIKit nav-bar appearance.
/// Before all of that it installs ProximityKit's audit sink, `FernletAuditBridge`, so no
/// ProximityKit audit line is dropped (ProximityKit plan step A0.2).
///
/// The body swaps between `LaunchScreen` (preparing), onboarding or ``ContentView`` (ready), and
/// `LaunchFailureView` (failed). Scene-phase changes relock the app and flush the pending
/// snapshot save on background, and reconcile guided-workout/cooking runs made from the Live
/// Activity on re-activation. Storage-preference changes reload `PersistenceController` (queueing
/// a follow-up reload when one is already in flight) and re-apply the sealed store's and the
/// local day blob's backup exclusion; a delayed post-startup task activates CloudKit sync so
/// launch never waits on it. The ready phase also runs the one-shot Phase-6
/// `BackupExclusionLaunchGate` (fresh installs default to backup-excluded; existing installs get
/// a one-time honest trade-off alert); a launch whose preferences keychain was unreadable defers
/// the gate and retries it on each foreground activation. DEBUG launch arguments
/// (`-resetOnboarding`, `-completeOnboarding`, `FERNLET_UI_TEST_OPEN_PRIVACY_DATA`) support the
/// UI-test harness.
@main
struct FernletApp: App {
    /// The Home Screen quick action "Take a trip" (World-Airports-Spec §7, ``WorldTripShortcut``).
    @UIApplicationDelegateAdaptor(FernletShortcutAppDelegate.self) private var shortcutDelegate
    @State private var lockService = FernletLockService()
    @State private var storagePreferencesStore = StoragePreferencesStore()
    @State private var healthKitService: HealthKitService
    /// App-lifetime owner of the capture-friction triggers (screenshot pulse + capture cover)
    /// behind `captureProtected(surface:)` on the Private-tab surfaces. Injected below in
    /// `readyContent(store:)` and re-injected per sheet case in `ContentView`, never
    /// self-discovered — the injection IS the test seam, since neither real trigger can be
    /// driven from automation. `FERNLET_UI_TEST_FORCE_CAPTURE=1` forces the Tier-2 cover for the
    /// capture-protection UI tests (DEBUG-only; the flag is a hard-coded no-op in release).
    @State private var captureProtection = CaptureProtectionState(
        captureOverride: UITestSupport.forceCaptureCover ? true : nil
    )
    @State private var loader = FernletStoreLoader()
    @AppStorage(OnboardingDefaults.hasCompletedOnboardingKey) private var hasCompletedOnboarding = false
    /// What the ready scene shows — app, onboarding, or an unlock wait (``OnboardingLaunchGate``).
    /// `nil` until the store is ready and the first edge has decided.
    @State private var onboardingDecision: OnboardingLaunchGate.Decision?
    /// The System/Light/Dark choice, applied to the WHOLE scene — launch screen, onboarding and
    /// main UI alike. Onboarding lives outside `ContentView`, so before this it was the one surface
    /// that followed the phone while every tab and sheet was pinned by ContentView's own modifier:
    /// a dark-mode user got a dark onboarding, then a light app the moment it finished.
    @AppStorage(FernletAppearanceMode.storageKey) private var appearanceMode: FernletAppearanceMode = .system
    @State private var didScheduleStartupCloudSync = false
    /// One-shot guard for the Phase-6 backup-exclusion launch gate — set once the gate actually
    /// RESOLVES (like `didScheduleStartupCloudSync`), so a re-fired `.task` can't re-run the
    /// resolution. Deliberately left false when the gate defers on an unreadable keychain
    /// (pre-first-unlock prewarm / background relaunch): the scene-activation hook retries until
    /// a launch can read the blob and resolve for real.
    @State private var didResolveBackupExclusionDefault = false
    /// One-shot latch for P6 item 7's mesh session-context launch mount, in
    /// `didScheduleStartupCloudSync`'s idiom: the mount hangs off the ready view's `.onAppear`,
    /// which re-fires on every reappearance, and restoring the sealed context is a once-per-process
    /// act. The manager refuses a second attempt on its own (`sessionRestoreAttempts`), so this is
    /// the courtesy half — it keeps the audit trail down to one line per launch.
    @State private var didMountMeshSessionRestore = false
    /// Presents the one-time existing-install backup-exclusion prompt (see
    /// `BackupExclusionLaunchGate`); only ever set when the gate classifies this launch as an
    /// existing install with no recorded choice.
    @State private var backupExclusionPromptPresented = false
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // ProximityKit plan step A0.2: ProximityKit writes its audit lines to the sink its host
        // installs and drops them while none is, so this runs FIRST, before anything below can
        // build a ProximityKit object, and unconditionally, never behind `UITestSupport`: the unit
        // tests are hosted in this app, and their audit captures see ProximityKit's lines only
        // through it.
        ProximityAudit.install(FernletAuditBridge())
        // The design system's faces ship in FernletUI and this is their one registration (Info.plist has no
        // `UIAppFonts`). Before any view, and before the navigation bar's fonts are looked up below.
        FernletFonts.register()
        // The exercise catalog is read once per process, so a downloaded workout pack is offered before
        // anything can read it. Not under a test harness: the planner and safety tests run on the bundled copy.
        if !UITestSupport.isTestHarnessActive { AppleHostedWorkoutPack().offerToCatalog() }
        // App Intents resolve this dependency before any scene exists. Registering it at process
        // startup gives background file exchange the same main-process store access as the UI.
        ExchangeIntentService.registerAppDependency()
        // A Lock Screen "Done set" can cold-launch Fernlet in the background with no scene, so no
        // store: this arms the rest-over alert from the run file until the store takes over
        // (state-map risk `guided-workout-run#0`).
        GuidedRunIntentCueArmer.shared.register()
        #if DEBUG
        // The phase-one Network.framework spike is the only continued-processing registration
        // until physical-device validation approves a production mesh coordinator.
        NetworkMeshFeasibilityProbe.registerBackgroundTask()
        #endif
        // P10 item 3 (plan §17.2): the companion `BGAppRefreshTask`'s ONE registration.
        // `BGTaskScheduler` requires every identifier to be registered before launch finishes, and a
        // SwiftUI `App`'s `init()` is the only hook this app has inside that window — the same
        // reason the DEBUG probe above registers here. Registering does NOT submit: the two
        // submission triggers are the handler's own tail and the `.background` scene edge
        // (`handleScenePhaseChange(_:)`), never a timer.
        CompanionRefreshCoordinator.shared.registerAtLaunch()
        // Install the concrete HealthKit cache cleaner before any HealthKitService is
        // constructed. The gateway module has NO default cleaner (WI-2: defaultCacheClearer
        // is nil, so disableIntegration() fails closed rather than silently skipping the
        // purge); the real cleaner reaches CloudKitSync/LocalPersistence (which the gateway
        // must not depend on) and therefore lives app-side, injected through this static seam.
        HealthKitService.defaultCacheClearer = CoreDataHealthKitCacheCleaner()
        _healthKitService = State(initialValue: HealthKitService())

        // Foreground presentation + tap deep-links for the gentle daily check-in. Must be set
        // before launch finishes so a cold-launch notification tap is delivered; `shared` keeps
        // the strong reference the weak center delegate needs.
        UNUserNotificationCenter.current().delegate = FernletNotificationDelegate.shared
        // Decision 6 (2026-10-20): a check-in an older build scheduled with a sound is re-filed quiet.
        FernletNotificationDelegate.silenceLegacyCheckIn()

        StartupTiming.beginAppLaunch()

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetOnboarding") {
            UserDefaults.standard.removeObject(forKey: OnboardingDefaults.hasCompletedOnboardingKey)
            UserDefaults.standard.removeObject(forKey: OnboardingDefaults.lockSetupDeferredKey)
            OnboardingCompletionMarker.standard.remove()
        }
        if ProcessInfo.processInfo.arguments.contains("-completeOnboarding") {
            UserDefaults.standard.set(true, forKey: OnboardingDefaults.hasCompletedOnboardingKey)
            OnboardingCompletionMarker.standard.write()
        }
        #endif
        // Carry the pre-three-way "Dark mode" Bool into the System/Light/Dark choice before the
        // first `@AppStorage` read below, so an existing user's app opens in the appearance they
        // picked and a fresh install starts on System.
        FernletAppearanceMode.migrateLegacyDarkModePreferenceIfNeeded()

        #if canImport(UIKit)
        UIScrollView.appearance().isDirectionalLockEnabled = true
        // The window ground behind sheets and transitions. Adaptive — the same palette the
        // `Color.parchment` token resolves — because a hard-coded light parchment flashed pale
        // behind every sheet and push while the app was rendering dark.
        UIWindow.appearance().backgroundColor = UIColor { @Sendable trait in
            // Forwards `accessibilityContrast` as well as the style (§4.2): the two UIKit
            // appearance proxies resolve the same palette the SwiftUI tokens do, so leaving the
            // contrast axis off here would make the window ground and the nav title the only two
            // surfaces in the app that ignore Increase Contrast.
            FernletThemePalette.current(for: trait.userInterfaceStyle,
                                        contrast: trait.accessibilityContrast).background
        }
        Self.configureNavigationBarAppearance()
        #endif
    }

    #if canImport(UIKit)
    /// Route pushed/sheet navigation titles through the design-system serif faces so title typography
    /// is consistent app-wide. Transparent background preserves the current look on the many screens
    /// that pair an empty nav title with an in-content `ScreenHeader`.
    private static func configureNavigationBarAppearance() {
        // Mirror Color.bark so nav titles stay legible in dark mode instead of a fixed bark.
        // `@Sendable` keeps the provider off this target's MainActor default isolation — UIKit resolves it
        // on whatever thread needs the color, and the executor check traps there. See FernletTheme.swift.
        let bark = UIColor { @Sendable trait in
            FernletThemePalette.current(for: trait.userInterfaceStyle,
                                        contrast: trait.accessibilityContrast).primaryText
        }
        // Scale the serif faces with Dynamic Type via UIFontMetrics.
        let baseInlineFont = UIFont(name: FernletFontName.dmSerifDisplay, size: 18)
            ?? .systemFont(ofSize: 18, weight: .semibold)
        let inlineFont = UIFontMetrics(forTextStyle: .headline).scaledFont(for: baseInlineFont)
        let baseLargeFont = UIFont(name: FernletFontName.frauncesSemiBold, size: 30)
            ?? .systemFont(ofSize: 30, weight: .bold)
        let largeFont = UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: baseLargeFont)
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.titleTextAttributes = [.font: inlineFont, .foregroundColor: bark]
        appearance.largeTitleTextAttributes = [.font: largeFont, .foregroundColor: bark]
        UINavigationBar.appearance().standardAppearance = appearance
        UINavigationBar.appearance().scrollEdgeAppearance = appearance
        UINavigationBar.appearance().compactAppearance = appearance
    }

    /// Re-apply the nav-bar appearance on a Dynamic Type change and push the fresh, re-scaled
    /// fonts onto already-visible bars. The appearance proxy is baked once at launch (fixed-size
    /// UIFonts), so without this titles stay frozen at the launch-time text size while the rest of
    /// the UI rescales live via `Font.custom(relativeTo:)`. Proxy changes alone only affect bars
    /// created *after* the change, so we also copy the new appearance onto every on-screen bar.
    @MainActor
    private static func refreshNavigationBarAppearanceForContentSizeChange() {
        configureNavigationBarAppearance()
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                for bar in window.navigationBars() {
                    bar.standardAppearance = UINavigationBar.appearance().standardAppearance
                    bar.scrollEdgeAppearance = UINavigationBar.appearance().scrollEdgeAppearance
                    bar.compactAppearance = UINavigationBar.appearance().compactAppearance
                    bar.setNeedsLayout()
                }
            }
        }
    }
    #endif

    /// The live iOS data-protection fact.
    ///
    /// Read **only** where it is a genuine sample — the two scene branches and the launch mount.
    /// `protectedDataWillBecomeUnavailable` is posted *shortly before* lockdown precisely so an app
    /// can finish its reads, so this property still answers `true` inside that handler; reading it
    /// there would make the falling leg unobservable and every later rising leg impossible.
    private var protectedDataAvailableNow: Bool {
        #if canImport(UIKit)
        UIApplication.shared.isProtectedDataAvailable
        #else
        false
        #endif
    }

    /// The routed access gate's foreground fact for one scene phase (P5 item 10, D-10.4; the P5
    /// review's finding 1).
    ///
    /// **Foreground means not backgrounded.** `.active` and `.inactive` both answer `true`:
    /// `.inactive` is Control Center or the notification shade pulled over the app, the app
    /// switcher, a call banner, a system or permission prompt, the app's own Face ID sheet
    /// (`FernletLockGate` treats that bounce as transient too), or iPad Split View — the device is
    /// unlocked, the user is present and the process is live, which is exactly the state this leg
    /// exists to tell apart from a backgrounded (P8: CPT-continued) mesh that must decrypt nothing.
    /// Closing on `.inactive` would run the main-actor re-entry pass on every one of those bounces
    /// and leave a visible-but-inactive iPad Fernlet unable to project all session, for no
    /// plaintext it would not hold a moment later while `.active`. Device lock always traverses
    /// `.inactive → .background`, and data protection has its own leg.
    ///
    /// Since network migration P7 item 2 its ONE caller is `ProximityRunPolicy.isForeground(_:)`:
    /// the six edges in this file hand the raw phase to the store's run-policy funnel and decide
    /// nothing, so they cannot disagree about what foreground means — before the P5 review four of
    /// them compared `== .active` while the scene handler fell only on `.background`, so the stored
    /// gate for one physical state depended on which event pushed last. `!=` rather than a
    /// `switch`: `ScenePhase` is not frozen, and an `@unknown default` under warnings-as-errors
    /// would have to pick a side for a phase that does not exist yet.
    ///
    /// - Parameter phase: The scene phase.
    /// - Returns: `false` for `.background`, `true` otherwise.
    nonisolated static func routedGateForeground(for phase: ScenePhase) -> Bool {
        phase != .background
    }

    /// Whether THIS launch should mount the sealed mesh session context (network migration P6
    /// item 7) — the pure half, in ``routedGateForeground(for:)``'s idiom so the decision is a value
    /// a test states rather than a condition only the scene can reach.
    ///
    /// Two facts and nothing else. `alreadyMounted` is the per-launch latch: the mount hangs off the
    /// ready view's `.onAppear`, which re-fires whenever that view reappears, and the restore is a
    /// once-per-process act. `meshHarnessSeeding` is the Lane C bypass — see
    /// ``meshHarnessIsSeedingMembership``.
    ///
    /// **Protected-data availability is deliberately NOT a term.** A launch before first unlock must
    /// still attempt the restore: the attempt is what produces the `retryAfterUnlock` outcome, and
    /// `retrySessionRestoreIfPending(now:)` — the routed re-entry's job 1, which fires on the
    /// protected-data rise — answers nil until one attempt has been made. Skipping the call on a
    /// locked device would therefore mean never restoring at all on exactly the launches the retry
    /// exists for.
    ///
    /// - Parameters:
    ///   - alreadyMounted: Whether this process has already mounted the restore.
    ///   - meshHarnessSeeding: Whether a DEBUG mesh harness is seeding membership this launch.
    /// - Returns: `true` when the mount should run.
    nonisolated static func shouldRestoreSessionAtLaunch(
        alreadyMounted: Bool, meshHarnessSeeding: Bool
    ) -> Bool {
        !alreadyMounted && !meshHarnessSeeding
    }

    /// Whether a DEBUG mesh harness is seeding this launch's membership state, in which case the
    /// launch restore is bypassed (network migration P6 item 7; runbook Lane C).
    ///
    /// `MeshRejectionMatrixHarness` seeds `currentMesh` from `FERNLET_MESH_MATRIX_*` and arms the
    /// founder/joiner ledger from `FERNLET_MESH_ROLE`, and Lane C re-uses one Simulator across runs
    /// — so a launch-time restore would hand run N the sealed context run N−1 left behind, and the
    /// harness's seeded roster would then be fighting a restored ledger for the same mesh. Every one
    /// of those variables is inert unless `FERNLET_MESH_MATRIX=1`, which is what
    /// ``MeshMatrixDebugOptions/isEnabled`` reads, so that single flag is the whole condition.
    ///
    /// It is a hard-coded `false` in release, where the harness cannot be installed at all.
    ///
    /// Main-actor isolated, unlike ``shouldRestoreSessionAtLaunch(alreadyMounted:meshHarnessSeeding:)``
    /// beside it: `MeshMatrixDebugOptions` is, so this reads the environment on the actor and the
    /// pure decision takes the answer as a plain `Bool`.
    static var meshHarnessIsSeedingMembership: Bool {
        MeshMatrixDebugOptions.isEnabled
    }

    /// Hands one lifecycle edge to the run-policy funnel (network migration P7 item 2; the gate
    /// push it replaced was P5 item 10's).
    ///
    /// `FernletStore.applyProximityRunPolicy(scenePhase:protectedDataAvailable:duressSessionActive:now:)`
    /// is the ONE place the app assembles a `ProximityRunPolicy.Input` and the ONLY writer of
    /// `MeshNetworkManager.applyRoutedAccessGate(_:now:)` outside ProximityKit. This file owns only
    /// the facts the scene knows — the phase, the sampled or literal protected-data fact, and the
    /// lock service's duress fact, read at the edge itself so the activation edge carries the state
    /// `refreshStateFromKeychain()` just derived. It decides nothing: the raw phase goes down, and
    /// `ProximityRunPolicy.isForeground(_:)` is the one place ``routedGateForeground(for:)`` is read.
    ///
    /// - Parameters:
    ///   - store: The loaded store, which owns the funnel and the mesh manager.
    ///   - phase: The scene phase at this edge — the handler's `newPhase`, the environment value
    ///     everywhere else.
    ///   - protectedData: Whether protected data is available — passed **literally** from the two
    ///     notifications, sampled at the scene sites.
    private func pushProximityRunPolicy(_ store: FernletStore, phase: ScenePhase, protectedData: Bool) {
        store.applyProximityRunPolicy(
            scenePhase: phase,
            protectedDataAvailable: protectedData,
            duressSessionActive: lockService.isDuressSessionActive
        )
    }

    /// Mounts the sealed mesh session context, once per launch (network migration P6 item 7).
    ///
    /// Called from the ready view's `.onAppear`, **after** `pushProximityRunPolicy(_:phase:
    /// protectedData:)` in the same closure, and that order is the whole wiring decision: the store is
    /// loaded (so the manager's identity is provisioned), and the gate already carries this launch's
    /// three lock facts, so a `deferred` restore has a gate to be retried against at the next
    /// protected-data rise (`retrySessionRestoreIfPending(now:)`, the routed re-entry's job 1).
    ///
    /// **It arms no radio.** The restore makes the ledger, the roster, the restored key
    /// advertisements and the routed store addressable; whether this device then goes looking for
    /// peers is the run policy's (P7 item 3), through the Friends tab's three-way
    /// (`FriendsDiscoveryEntry`). What it found is presented since P7 item 5 — the Friends surface
    /// reads `MeshNetworkManager.sessionResumePresentation`, the one public fold of the four restore
    /// surfaces (`lastSessionRestoreOutcome`, `offersForegroundResume`, `restoredSessionContext`,
    /// `rejoinBar`) the app cannot see, and `SessionResumeCopy` is its copy.
    ///
    /// - Parameter store: The loaded store, whose mesh manager holds the sealed context.
    private func restoreMeshSessionContextIfNeeded(_ store: FernletStore) {
        guard Self.shouldRestoreSessionAtLaunch(
            alreadyMounted: didMountMeshSessionRestore,
            meshHarnessSeeding: Self.meshHarnessIsSeedingMembership
        ) else { return }
        didMountMeshSessionRestore = true
        store.meshNetworkManager.restoreSessionContextOncePerLaunch(now: Date())
    }

    /// Everything one scene transition owes: the snapshot flush and relock on background, the
    /// keychain re-derivation and store self-heals on activation, and P5 item 10's two foreground
    /// legs of the routed access gate. `.inactive` is deliberately not a leg — see
    /// ``routedGateForeground(for:)``.
    ///
    /// A method rather than an inline closure so `body` stays inside the 60-line rule after item
    /// 10's push; the ordering inside it is load-bearing and unchanged — the gate is pushed on
    /// activation only AFTER `refreshStateFromKeychain()`, so the duress fact it carries is the
    /// current one.
    ///
    /// - Parameter newPhase: The phase the scene just entered.
    private func handleScenePhaseChange(_ newPhase: ScenePhase) {
        if newPhase == .background {
            // The settings backup a later locked wake restores from (`SettingsDefaultsKeeper`).
            // It refuses on its own while the defaults view is not trustworthy.
            if protectedDataAvailableNow, let keeper = SettingsDefaultsKeeper.standard, !keeper.backUp() {
                FernletAuditLog.log("settingsKeeper.backgroundBackupSkipped")
            }
            if case .ready(let store) = loader.phase {
                store.flushPendingSnapshotSave()
                // World W-09 (i): the map's location runs while Fernlet is open and stops here.
                store.worldAppDidEnterBackground()
                // P5 item 10: the foreground falling leg. Custody keeps running on
                // ciphertext; plaintext stops here. Since P7 item 2 the edge hands the raw phase
                // to the run-policy funnel, which decides the gate.
                pushProximityRunPolicy(store, phase: newPhase, protectedData: protectedDataAvailableNow)
                // The coming check-ins follow what was just logged (a no-op when the check-in is off).
                Task { await store.replanDailyCheckInsIfOn() }
            }
            lockService.lock(reason: .background)
            // P10 item 3: submission trigger (b). Outside the `case .ready` guard on purpose — the
            // refresh chain must survive a launch whose store never became ready, and the handler
            // acquires its own store through `FernletStoreAccess` when it runs.
            CompanionRefreshCoordinator.shared.appDidEnterBackground()
        } else if newPhase == .active {
            // iOS drops the exercise pack's background download when Background App Refresh is off, so ask here too.
            if !UITestSupport.isTestHarnessActive { Task { await WorkoutPackRequest.shared.askIfNeeded() } }
            // The full coast and water pack is on demand, and iOS can drop its download too: ask until it is here.
            if case .ready(let store) = loader.phase { Task { await store.worldShorePack.askIfNeeded() } }
            // A launch that could not read the keychain (background relaunch / pre-first-unlock
            // prewarm) failed CLOSED to `.locked`, which is right but sticky: on an
            // UNCONFIGURED device it paints "unlock Fernlet" over a lock that does not exist
            // for the whole process. Activation means protected data is readable, so re-derive
            // the real state here. A no-op while unlocked, and while the state is already right.
            lockService.refreshStateFromKeychain()
            // Settings a locked wake read as empty come back before anything on screen writes one.
            SettingsDefaultsKeeper.settleStandard(protectedDataAvailable: protectedDataAvailableNow, trigger: "sceneActive")
            // Self-heal a sealed store whose rebuild could not re-add it — the dominant
            // cause is the device auto-locking mid-wipe, and writing anything again means
            // unlocking the device, which lands here. Without this the coordinator stays
            // storeless for the whole session and every sealed write fails.
            do {
                try PrivatePersistenceController.shared.reloadStoreIfNeeded()
            } catch {
                // Benign in isolation — the next foreground activation retries — but a
                // chronically storeless session (every sealed write failing) must be visible.
                FernletAuditLog.log("privatePersistence.reloadStoreIfNeeded.failed", context: [
                    "trigger": "sceneActive",
                    "errorType": "\(type(of: error))"
                ])
            }
            // Pick up a guided-workout finish or set/rest advance made from the Live Activity
            // while the app was backgrounded — even if the Move tab isn't the one on screen.
            // Roll the day FIRST (a foreground can cross local midnight without onAppear), so a
            // finish reconciled here anchors/back-dates to the correct day.
            if case .ready(let store) = loader.phase { handleForegroundActivation(store) }
        }
    }

    /// The ready store's half of a foreground activation (`handleScenePhaseChange`).
    private func handleForegroundActivation(_ store: FernletStore) {
        refreshOnboardingDecision(store: store)
        store.refreshCurrentDayIfNeeded()
        // What the other device sent while this one was away (a meal, a web recipe) is loaded now.
        store.reloadIfStoreChangedOutside()
        store.reconcileGuidedRunFromAppGroup()
        // Yesterday's workout is taken off the watch's first page when a new day starts.
        store.offerTodaysPlanToWatch()
        // Workouts Apple Health did not take are tried again (watch plan step 9, E). In front, so unlocked.
        Task { await store.retryWorkoutHealthSaves() }
        // Same for a cooking Next/Finish made from the Live Activity / Siri while
        // backgrounded — reconcile even if the Food tab isn't the one on screen, so an
        // orphan cooking activity is retired and the walker/card stay in step.
        store.reconcileCookingRunFromAppGroup()
        // Phase-6 gate retry: a launch that reached readyContent while the
        // preferences keychain was unreadable (pre-first-unlock prewarm /
        // background relaunch) DEFERRED the backup-exclusion resolution; every
        // foreground activation retries until it resolves. A no-op once
        // `didResolveBackupExclusionDefault` is set.
        resolveBackupExclusionDefaultIfNeeded()
        // State-map risk `persistence-icloud-reload#1` (owner pick 2026-11-30): an iCloud sync switch
        // the stack never reached is tried again on every foreground until a reload lands.
        if PersistenceController.shared.syncSwitchUnfinished(chosen: storagePreferencesStore.preferences) {
            Task { await reloadPersistenceForPreferenceChange() }
        }
        // Roadmap G1, F10: a branded catalog load that failed earlier this launch tries again.
        store.retryBrandedCatalogIfNeeded()
        // P5 item 10: the foreground rising leg, pushed AFTER
        // `refreshStateFromKeychain()` so the duress fact is the current one.
        pushProximityRunPolicy(store, phase: .active, protectedData: protectedDataAvailableNow)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.parchment.ignoresSafeArea()
                content
            }
            .preferredColorScheme(appearanceMode.colorScheme)
            .task {
                guard !shouldOpenPrivacyDataForUITest else { return }
                await loader.startIfNeeded(healthKitService: healthKitService)
            }
            .onOpenURL { url in
                // A coach's link (`fernlet://plan/#…`): kept until the shell can open it.
                if CoachLinkRequest.shared.request(from: url) { return }
                // A widget tap lands on Home or Water; a share opens its recipe review; a `.fernletrecipe` /
                // `.fernletplan` opens the Messages review sheets from its file; anything else is a
                // Messages card.
                if FernletWidgetLinkRouter.open(url) { return }
                if ExchangeFileOpenRequest.request(from: url) { return }
                // The share extension's link: something shared to Fernlet is waiting for its review.
                if SharedRecipeReviewRequest.request(from: url) { return }
                _ = FernletMessagesRecipeImportRequest.request(from: url)
            }
            // The same link as a web address, once iOS hands fernlet.com's plan and recipe pages to the app.
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL { _ = CoachLinkRequest.shared.request(from: url) }
            }
            // Relock on background and on device lock
            .onChange(of: scenePhase) { _, newPhase in handleScenePhaseChange(newPhase) }
            #if canImport(UIKit)
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataWillBecomeUnavailableNotification
                )
            ) { _ in
                lockService.lock(reason: .protectedDataUnavailable)
                // P5 item 10: the notification IS the fact. `isProtectedDataAvailable` still
                // answers `true` here — this is posted before lockdown so an app can finish its
                // reads — so the literal is the only honest value.
                if case .ready(let store) = loader.phase {
                    pushProximityRunPolicy(store, phase: scenePhase, protectedData: false)
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification
                )
            ) { _ in
                // The companion of the `willBecomeUnavailable` lock above, and the earliest moment a
                // launch that booted blind (keychain unreadable → fail-closed `.locked`) can learn what
                // the keychain actually holds. Scene activation retries the same call, but a background
                // relaunch may never become active.
                lockService.refreshStateFromKeychain()
                // FIRST of the writers: a process started before the first unlock may still hold an
                // empty view of `UserDefaults`, and the steps below can write to it.
                SettingsDefaultsKeeper.settleStandard(protectedDataAvailable: true, trigger: "unlock")
                retryLaunchRefusedWhileLocked()
                // The decision a locked launch could not make (or made from an empty defaults read).
                if case .ready(let store) = loader.phase { refreshOnboardingDecision(store: store) }
                // P5 item 10: the unlock edge, literal for the same reason, and the one that fires
                // while the app is BACKGROUNDED — the ciphertext jobs the re-entry owes run there.
                if case .ready(let store) = loader.phase {
                    pushProximityRunPolicy(store, phase: scenePhase, protectedData: true)
                }
            }
            .onChange(of: lockService.isDuressSessionActive) { _, _ in
                // P5 item 10: duress is entered at an already-foreground lock screen and cleared by
                // a real-passcode unlock in the same foreground — it moves at NEITHER a scene nor a
                // protected-data transition, so it needs its own observer or the stored gate would
                // report `duressActive: false` for the whole duress session.
                if case .ready(let store) = loader.phase {
                    pushProximityRunPolicy(store, phase: scenePhase, protectedData: protectedDataAvailableNow)
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIContentSizeCategory.didChangeNotification
                )
            ) { _ in
                Self.refreshNavigationBarAppearanceForContentSizeChange()
            }
            #endif
        }
    }

    /// The scene's main slot: the UI-test privacy-data shortcut when requested, otherwise the
    /// loader-phase switch (launch screen / ready content / failure view).
    @ViewBuilder
    private var content: some View {
        if UITestSupport.shouldOpenWorldMapHarness {
            worldMapHarnessContent
        } else if let scene = UITestSupport.worldFoundationGallery {
            worldFoundationGalleryContent(scene: scene)
        } else if UITestSupport.coachLinkScene != nil || UITestSupport.coachMeetScene != nil || UITestSupport.coachExerciseScene != nil {
            coachLinkSceneContent
        } else if let scene = UITestSupport.householdJoinScene ?? UITestSupport.householdRecipeScene ?? UITestSupport.householdFoodScene ?? UITestSupport.householdGroceryScene
                    ?? UITestSupport.householdTableScene ?? UITestSupport.householdFridgeScene ?? UITestSupport.householdGymScene ?? UITestSupport.householdHouseScene ?? UITestSupport.householdPetsScene
                    ?? UITestSupport.householdScene,
                  householdSceneStandsAlone(scene) {
            householdSceneContent(scene: scene)
        } else if let scene = UITestSupport.offlineMapsScene, offlineMapsSceneStandsAlone(scene) {
            offlineMapsSceneContent(scene: scene)
        } else if shouldOpenPrivacyDataForUITest {
            privacyDataTestContent
        } else {
            switch loader.phase {
            case .preparing:
                LaunchScreen(statusMessage: loader.statusMessage)
                    .transition(.opacity)
            case .ready(let store):
                readyContent(store: store)
                    // Copy that describes the user agrees with the profile's Sex (AddressedCopy),
                    // above onboarding and ContentView alike; onboarding overrides it with the
                    // profile it is editing.
                    .environment(\.fernletTermOfAddress, store.effectiveUserProfile.sex.termOfAddress)
                    .transition(.opacity)
                    // P2 rejection-matrix lane (runbook Lane C). Absent FERNLET_MESH_MATRIX=1 this
                    // does nothing — the mesh manager is not even built — and in release it is a
                    // compiled-out no-op.
                    .task { MeshRejectionMatrixHarness.install(manager: store.meshNetworkManager, store: store) }
                    // P9 item 3's recipe-share lane (runbook Lane C). Absent FERNLET_RECIPE_LANE
                    // this does nothing at all, and in release it is a compiled-out no-op. It
                    // speaks no radio verb: it moves the store facts the run policy reads.
                    .task { RecipeShareLaneHarness.install(store: store) }
                    // World Batch 4's Live Activity screenshots: absent FERNLET_UI_TEST_LIVE_ACTIVITY
                    // this does nothing, and in release it is a compiled-out no-op.
                    .task { LiveActivityDemoHarness.install() }
                    // P5 item 10's launch push. `.onChange(of: scenePhase)` carries no `initial:`,
                    // and on a cold launch the loader reaches `.ready` AFTER the
                    // `.inactive → .active` edge — without this the gate would sit fail-closed for
                    // the whole foreground session and the re-entry would never run.
                    // P6 item 7's launch mount for the sealed session context, in the same closure
                    // and deliberately AFTER the gate push — see
                    // `restoreMeshSessionContextIfNeeded(_:)`.
                    .onAppear {
                        // Before the push: setup (or the wait to learn whether it is done) holds the
                        // opt-out radios, so iOS's local-network question is not asked behind the welcome.
                        store.setOnboardingInProgress(true)
                        pushProximityRunPolicy(store, phase: scenePhase, protectedData: protectedDataAvailableNow)
                        restoreMeshSessionContextIfNeeded(store)
                        // A check-in filed by an older build (or by onboarding) becomes planned days.
                        Task { await store.replanDailyCheckInsIfOn() }
                    }
            case .failed(let error):
                LaunchFailureView(error: error) {
                    Task { await loader.retry(healthKitService: healthKitService) }
                }
                .transition(.opacity)
            }
        }
    }

    /// DEBUG-only: `FERNLET_UI_TEST_WORLD_MAP_HARNESS=1` renders the World map seam on its own
    /// (`WorldMapHarnessView`) with no store load. Empty in Release, where the flag is always false.
    @ViewBuilder
    private var worldMapHarnessContent: some View {
        #if DEBUG
        WorldMapHarnessView()
        #endif
    }

    /// DEBUG-only: one coach link page (`FERNLET_UI_TEST_COACH_LINKS`), or one page of meeting a coach (`FERNLET_UI_TEST_COACH_MEET`).
    @ViewBuilder
    private var coachLinkSceneContent: some View {
        #if DEBUG
        if let scene = UITestSupport.coachMeetScene {
            CoachMeetTestScene(scene: scene)
        } else if let scene = UITestSupport.coachExerciseScene {
            CoachExerciseTestScene(scene: scene)
        } else {
            CoachLinkTestScene(scene: UITestSupport.coachLinkScene ?? "")
        }
        #endif
    }

    /// DEBUG-only: the World foundation gallery at one scene (`FERNLET_UI_TEST_WORLD_GALLERY`).
    @ViewBuilder
    private func worldFoundationGalleryContent(scene: String) -> some View {
        #if DEBUG
        WorldFoundationGallery(scene: scene)
        #endif
    }

    /// DEBUG-only: whether a household test scene is drawn on its own, with no store load: a recipe screen
    /// (`FERNLET_UI_TEST_HOUSEHOLD_RECIPES`), a products and foods screen (`FERNLET_UI_TEST_HOUSEHOLD_FOODS`), a screen of the
    /// home gym (`FERNLET_UI_TEST_HOUSEHOLD_GYM`), one of the house (`FERNLET_UI_TEST_HOUSEHOLD_HOUSE`), one of the shared table (`FERNLET_UI_TEST_HOUSEHOLD_TABLE`) or of the fridge (`FERNLET_UI_TEST_HOUSEHOLD_FRIDGE`), a joining screen (`FERNLET_UI_TEST_HOUSEHOLD_JOIN`) or a code screen (`FERNLET_UI_TEST_HOUSEHOLD=c1a` …). Always false in Release.
    private func householdSceneStandsAlone(_ scene: String) -> Bool {
        #if DEBUG
        HouseholdJoinTestScenes.requested == scene || HouseholdRecipeTestScenes.requested == scene || HouseholdFoodTestScenes.requested == scene
            || HouseholdGroceryTestScenes.requested == scene || HouseholdTableTestScenes.requested == scene || HouseholdFridgeTestScenes.requested == scene
            || HouseholdGymTestScenes.requested == scene
            || HouseholdHouseTestScenes.requested == scene || HouseholdPetsTestScenes.requested == scene
            || HouseholdCodeTestScenes.requested == scene
        #else
        false
        #endif
    }

    /// DEBUG-only: whether `scene` is one of the Offline maps page's test scenes (`FERNLET_UI_TEST_OFFLINE_MAPS`), drawn on its
    /// own with no store load. Always false in Release.
    private func offlineMapsSceneStandsAlone(_ scene: String) -> Bool {
        #if DEBUG
        OfflineMapsTestScenes.requested == scene
        #else
        false
        #endif
    }

    /// DEBUG-only: the Offline maps test scene `offlineMapsSceneStandsAlone(_:)` said is drawn on its own.
    @ViewBuilder
    private func offlineMapsSceneContent(scene: String) -> some View {
        #if DEBUG
        OfflineMapsTestSceneHost(name: scene).worldDesignLanguage()
        #else
        EmptyView()
        #endif
    }

    /// DEBUG-only: the household test scene `householdSceneStandsAlone(_:)` said is drawn on its own.
    @ViewBuilder
    private func householdSceneContent(scene: String) -> some View {
        #if DEBUG
        if HouseholdJoinTestScenes.requested == scene {
            HouseholdJoinTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdRecipeTestScenes.requested == scene {
            HouseholdRecipeTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdFoodTestScenes.requested == scene {
            HouseholdFoodTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdGroceryTestScenes.requested == scene {
            HouseholdGroceryTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdTableTestScenes.requested == scene {
            HouseholdTableTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdFridgeTestScenes.requested == scene {
            HouseholdFridgeTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdGymTestScenes.requested == scene {
            HouseholdGymTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdHouseTestScenes.requested == scene {
            HouseholdHouseTestSceneHost(name: scene).worldDesignLanguage()
        } else if HouseholdPetsTestScenes.requested == scene {
            HouseholdPetsTestSceneHost(name: scene).worldDesignLanguage()
        } else {
            HouseholdCodeTestSceneHost(name: scene).worldDesignLanguage()
        }
        #endif
    }

    /// DEBUG-only: `FERNLET_UI_TEST_OPEN_PRIVACY_DATA=1` renders the Privacy Data settings screen
    /// directly (no store load), so its UI tests never wait on the full launch pipeline.
    private var shouldOpenPrivacyDataForUITest: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["FERNLET_UI_TEST_OPEN_PRIVACY_DATA"] == "1"
        #else
        false
        #endif
    }

    private var privacyDataTestContent: some View {
        // The environments wrap the NavigationStack, not its root view: pushed destinations and
        // presented sheets are hosted by the stack's own chrome, which on iOS 26 evaluates outside
        // the root view's injections — with them inside, pushing Health access fatals with
        // "No Observable object of type StoragePreferencesStore found". Production is unaffected
        // (ContentView injects above the Settings stack); only this standalone harness needed it.
        NavigationStack {
            PrivacyDataSettingsView()
        }
        .environment(lockService)
        .environment(storagePreferencesStore)
        .environment(captureProtection)
    }

    /// The post-load surface (``readyContentSurface(store:)``) plus the iCloud-account watcher, kept
    /// apart so each stays inside the 60-line rule. An iCloud sign-in or sign-out while Fernlet runs:
    /// the stack attached CloudKit — or didn't — from the account present when it loaded, so a user
    /// who chose iCloud before signing in would otherwise wait for the next cold launch to sync.
    private func readyContent(store: FernletStore) -> some View {
        readyContentSurface(store: store)
            .onReceive(NotificationCenter.default.publisher(for: .NSUbiquityIdentityDidChange)) { _ in
                Task { await reloadPersistenceForICloudAccountChange() }
            }
    }

    /// The post-load surface: onboarding until it completes, then ``ContentView``. Also watches
    /// storage-preference changes (reloading persistence / stopping workout observation) and kicks
    /// the delayed startup CloudKit-sync activation.
    @ViewBuilder
    private func readyContentSurface(store: FernletStore) -> some View {
        onboardingOrApp(store: store)
        .onAppear { refreshOnboardingDecision(store: store) }
        .onChange(of: hasCompletedOnboarding) { old, new in
            // A drop from true to false is an explicit start-over (the Review demo's Leave, a DEBUG
            // reset), never a locked read — a locked read never moves the value, it only starts it
            // false — so it alone may take the app back to onboarding.
            refreshOnboardingDecision(store: store, startingOver: old && !new)
        }
        .onChange(of: storagePreferencesStore.preferences) { old, new in
            let storageChanged = old.iCloudSyncEnabled != new.iCloudSyncEnabled
                || old.localBackupExcludedFromiOSBackup != new.localBackupExcludedFromiOSBackup
            // No account tag is recorded here (`persistence-icloud-reload#2`): a false→true change can be
            // a refresh after first unlock (`refreshFromPersistedBlob`), not a choice. Only the choice
            // sites record it — onboarding's storage card, Privacy & Data's switch, the pause note.
            if storageChanged {
                Task { await reloadPersistenceForPreferenceChange() }
            }
            if old.healthKitMasterEnabled && !new.healthKitMasterEnabled {
                store.stopHealthKitWorkoutObservation()
                // The opt-out emptied the device cache; stop laying Health's body profile over the
                // typed one now rather than at the next launch.
                store.reloadHealthImportedBodyProfile()
            }
        }
        .task {
            await activateCloudSyncAfterStartupIfNeeded()
        }
        // Phase-6 default-on backup exclusion. Runs here — after StoragePreferencesStore loaded in
        // `init` and the store is ready — and BEFORE onboarding can complete, which is what makes
        // the fresh-vs-existing classification sound: a genuinely fresh install still shows
        // onboarding at this moment, so it carries neither prior-use signal.
        .task {
            resolveBackupExclusionDefaultIfNeeded()
        }
        .fernletPrompt("Keep Fernlet data out of device backups?", isPresented: $backupExclusionPromptPresented, tone: .serious) {
            FernletPromptButton("Exclude from backups", role: .destructive) {
                BackupExclusionLaunchGate().recordPromptChoice(
                    excludeFromBackups: true,
                    store: storagePreferencesStore,
                    applyExclusionNow: applyLocalBackupExclusionNow
                )
            }
            FernletPromptButton("Keep in backups") {
                BackupExclusionLaunchGate().recordPromptChoice(
                    excludeFromBackups: false,
                    store: storagePreferencesStore,
                    applyExclusionNow: applyLocalBackupExclusionNow
                )
            }
        } message: {
            // The honest trade-off, matching the Privacy & Data exclude confirmation: name exactly
            // what excluding costs (no device-backup restore for the sealed store) and what it
            // doesn't (escrow-backed encrypted iCloud backups restore regardless).
            Text("Fernlet can keep its local data — including your journals, intimate logs, and "
                + "cycle notes — out of iPhone and iCloud device backups. They're encrypted with a "
                + "key that never leaves this device, so a backup can't reveal them; but if you "
                + "exclude them, they won't come back if you restore this device from a backup. "
                + "Anything you've switched on an encrypted iCloud backup for is restored from that "
                + "backup either way. You can change this anytime in Privacy & Data.")
        }
    }

    /// The ready scene's three faces, picked by ``OnboardingLaunchGate``: the app, onboarding, or
    /// the launch screen asking for an unlock while nothing can be told yet. Before the first
    /// decision lands (one frame, from `.onAppear`) it shows the launch screen too, never onboarding.
    @ViewBuilder
    private func onboardingOrApp(store: FernletStore) -> some View {
        switch onboardingDecision {
        case .app?:
            ContentView(store: store, healthKitService: healthKitService)
                .environment(lockService)
                .environment(storagePreferencesStore)
                .environment(captureProtection)
                // The iPhone Duo's screens (N16): `\.duoLayout` for everything inside, the iPhone layout elsewhere.
                .modifier(DuoLayoutReader())
                .onAppear { store.setOnboardingInProgress(false) }
        case .onboarding(let existingSetup)?:
            OnboardingCoordinator(
                store: store,
                detector: OnboardingCloudDataDetectorFactory.makeDetector(),
                existingSetup: existingSetup
            ) {
                hasCompletedOnboarding = true
                onboardingDecision = .app
            }
            .environment(lockService)
            .environment(storagePreferencesStore)
            .onAppear {
                StartupTiming.endAppLaunch()
            }
        case .waitForUnlock?, nil:
            LaunchScreen(statusMessage: onboardingDecision == nil ? loader.statusMessage : Self.waitForUnlockMessage)
        }
    }

    /// The launch screen's line while the phone is still locked and nothing says whether onboarding
    /// finished (``OnboardingLaunchGate/Decision/waitForUnlock``).
    private static var waitForUnlockMessage: String {
        String(localized: "launch.waitForUnlock", defaultValue: "Unlock your iPhone to open Fernlet.",
               comment: "Launch screen line shown when Fernlet was opened before the phone's first unlock after a restart and cannot read its records yet.")
    }

    /// Re-reads both completion witnesses, the lock and data protection, and folds the result into
    /// the decision on screen (``OnboardingLaunchGate``). Runs when the store becomes ready, at the
    /// unlock edge, at every activation and when the completion bit moves.
    ///
    /// - Parameters:
    ///   - store: The loaded store, whose settings are the durable witness.
    ///   - startingOver: An explicit start-over: drop the decision on screen and decide afresh.
    @MainActor
    private func refreshOnboardingDecision(store: FernletStore, startingOver: Bool = false) {
        let protectedData = protectedDataAvailableNow
        // A process that booted blind failed closed to `.locked`; re-derive before asking whether a
        // passcode exists. A no-op while an unlock holds.
        if protectedData { lockService.refreshStateFromKeychain() }
        let marker = OnboardingCompletionMarker.standard
        let evidence = OnboardingLaunchGate.Evidence(
            // A fresh read, not the `@AppStorage` copy, so a domain that has become readable counts.
            defaultsSayFinished: UserDefaults.standard.bool(forKey: OnboardingDefaults.hasCompletedOnboardingKey),
            settingsSayFinished: store.settings.hasCompletedOnboarding,
            protectedDataAvailable: protectedData,
            passcodeConfigured: lockService.isLockConfigured,
            markerSaysFinished: marker.isPresent
        )
        let next = OnboardingLaunchGate.decide(evidence)
        let settled = OnboardingLaunchGate.settle(
            current: startingOver ? nil : onboardingDecision, next: next, evidence: evidence
        )
        onboardingDecision = settled
        // Each witness one said finished while the others read empty is rewritten, so the next cold
        // launch has all three again. Only once the app shows, never mid-onboarding.
        // Never into a view of `UserDefaults` that may be empty: that write would replace every setting.
        if SettingsDefaultsKeeper.standardIsTrustworthy, OnboardingLaunchGate.shouldHealDefaults(evidence, settled: settled) {
            UserDefaults.standard.set(true, forKey: OnboardingDefaults.hasCompletedOnboardingKey)
            FernletAuditLog.log("onboarding.completionBitHealed")
        }
        if OnboardingLaunchGate.shouldHealMarker(evidence, settled: settled) {
            marker.write()
            FernletAuditLog.log("onboarding.markerHealed")
        }
    }

    /// Defers CloudKit-sync activation ~5 s past first render so launch never blocks on iCloud.
    /// One-shot per process (`didScheduleStartupCloudSync`) and re-checks the preference after the
    /// sleep so a user who turned sync off in the window is honored.
    @MainActor
    private func activateCloudSyncAfterStartupIfNeeded() async {
        guard !didScheduleStartupCloudSync else { return }
        didScheduleStartupCloudSync = true

        guard storagePreferencesStore.preferences.iCloudSyncEnabled else { return }
        do {
            try await Task.sleep(for: .seconds(5))
        } catch {
            // `Task.sleep` throws only on cancellation: the scene task was torn down, and a
            // cancelled launch must not go on to activate sync.
            return
        }
        guard storagePreferencesStore.preferences.iCloudSyncEnabled else { return }
        await reloadPersistenceForPreferenceChange()
    }

    /// Re-loads the Core Data stack after the iCloud account changed, when sync is chosen — the same
    /// reload a sync toggle performs, so `Persistence` re-reads the account and attaches (or drops)
    /// CloudKit. With sync off there is nothing to attach, and the account change is only logged.
    /// Under a DIFFERENT account than the store last synced under, the reload's account gate
    /// (`AccountSwitchGate`) loads local-only and Privacy & Data asks which account to use
    /// (state-map risk `persistence-icloud-reload#2`, owner pick 2026-12-01).
    @MainActor
    private func reloadPersistenceForICloudAccountChange() async {
        let current = storagePreferencesStore.preferences
        FernletAuditLog.log("cloudkit.account.changed", context: [
            "signedIn": FileManager.default.ubiquityIdentityToken != nil ? "true" : "false",
            "iCloudSync": current.iCloudSyncEnabled ? "enabled" : "disabled"
        ])
        guard current.iCloudSyncEnabled else { return }
        await reloadPersistenceForPreferenceChange()
    }

    /// A launch the locked phone refused loads its store at the unlock (owner 2026-11-09), in the background too: a
    /// background relaunch never becomes active, and the failure screen's Retry would have waited for a tap. The map's
    /// location a locked launch started (`WorldLockedMapping`) then hands over to the store.
    @MainActor
    private func retryLaunchRefusedWhileLocked() {
        guard FernletStoreLoader.wasRefusedWhileLocked(loader.phase) else { return }
        Task { await loader.retry(healthKitService: healthKitService) }
    }

    /// Runs the Phase-6 backup-exclusion launch gate — once per process once it actually
    /// resolves: fresh installs silently adopt the excluded default, existing installs with no
    /// recorded choice get the one-time honest trade-off alert above. When the gate defers
    /// because the preferences keychain is unreadable (a pre-first-unlock prewarmed or
    /// background-relaunched process), the one-shot flag stays unset and the scene-activation
    /// hook retries on the next foreground. Suppressed entirely under any test harness — an
    /// unanswered launch alert would deadlock every UI test, and a unit-test host would mutate
    /// the real preference blob (`UITestSupport.isTestHarnessActive`; release builds always run).
    @MainActor
    private func resolveBackupExclusionDefaultIfNeeded() {
        guard !didResolveBackupExclusionDefault else { return }
        guard !UITestSupport.isTestHarnessActive else {
            didResolveBackupExclusionDefault = true
            return
        }
        switch BackupExclusionLaunchGate().resolveAtLaunch(
            store: storagePreferencesStore,
            applyExclusionNow: applyLocalBackupExclusionNow
        ) {
        case .resolved(let needsPrompt):
            didResolveBackupExclusionDefault = true
            if needsPrompt {
                backupExclusionPromptPresented = true
            }
        case .deferredKeychainUnreadable:
            // Nothing happened (no classification, no write, no marker latch); the next
            // foreground activation retries via the scenePhase hook.
            break
        }
    }

    /// Immediately flags the stores whose exclusion does not ride the Core Data reload — the
    /// sealed `FernletPrivate` store, the local JSON day blob and the paired coaches' file — so a gate/prompt decision (or a
    /// toggle change) lands on disk in the same moment it is recorded. The synced store follows
    /// via `reloadPersistenceForPreferenceChange`, which re-applies exclusion at store load.
    @MainActor
    private func applyLocalBackupExclusionNow(_ excluded: Bool) {
        PrivatePersistenceController.shared.applyBackupExclusion(excluded: excluded)
        LocalFernletRepository().applyBackupExclusion(excluded: excluded)
        CoachBook.shared.applyBackupExclusion(excluded: excluded)
    }

    /// Reloads the Core Data stack for a storage-preference change (iCloud sync on/off, backup
    /// exclusion), the iCloud-account watcher and the startup sync activation. The controller runs
    /// one reload at a time and this one reads the store's preferences only when its turn comes, so
    /// a reload queued behind Privacy & Data's own never applies a choice the person has since
    /// changed (state-map gap `persistence-icloud-reload#0`; this replaced a parked single slot that
    /// replayed the choice captured when it was parked). A failed reload is audit-logged rather than
    /// crashing the scene.
    @MainActor
    private func reloadPersistenceForPreferenceChange() async {
        // The sealed store is local-only and never reloads, and the local JSON day blob has no
        // reload at all — re-apply both here so a runtime toggle covers them immediately instead of
        // lagging until the next launch.
        applyLocalBackupExclusionNow(storagePreferencesStore.preferences.localBackupExcludedFromiOSBackup)
        let preferencesStore = storagePreferencesStore
        do {
            try await PersistenceController.shared.reloadLatest { preferencesStore.preferences }
        } catch {
            FernletAuditLog.log("persistence.reload.failed", context: [
                "trigger": "appPreferencesChanged",
                "errorType": "\(type(of: error))"
            ])
        }
    }
}

#if canImport(UIKit)
private extension UIView {
    /// R1/R2 bound on the subtree walk below: a UIKit window tree is orders of magnitude smaller,
    /// so exhausting the budget means a pathological (or cyclic) hierarchy — return what was found.
    static let maxNavigationBarTraversal = 4096

    /// Every `UINavigationBar` in this view's subtree — used to push a re-scaled appearance onto
    /// bars that already exist (the appearance proxy only reaches bars created after it changes).
    /// Walks an explicit worklist (R1: no recursion) with a named node budget (R2).
    func navigationBars() -> [UINavigationBar] {
        var found: [UINavigationBar] = []
        var work: [UIView] = subviews
        var budget = Self.maxNavigationBarTraversal
        while let view = work.popLast(), budget > 0 {
            budget -= 1
            if let bar = view as? UINavigationBar {
                found.append(bar)
            }
            work.append(contentsOf: view.subviews)
        }
        return found
    }
}
#endif

/// Full-screen fallback for a failed store load (design `b2-launch-fail`): names the error and offers a retry.
///
/// Rendered only from ``FernletApp``'s `.failed` loader phase; the button re-runs
/// ``FernletStoreLoader/retry()`` so a transient persistence failure never strands the user on a
/// blank screen.
private struct LaunchFailureView: View {
    let error: Error
    let retry: () -> Void

    var body: some View {
        // Design `b2-launch-fail`: the dotted page, the pixel warning, the framed Try again.
        WorldLaunchFailure(message: error.localizedDescription, retry: retry)
    }
}
