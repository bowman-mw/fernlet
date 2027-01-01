//
//  UITestSupport.swift
//  Fernlet
//
//  DEBUG-only launch hooks used by the UX *appearance* UI tests (FernletUITests/
//  ScreenAppearance*). They let a test put the app into a deterministic, populated
//  state and jump straight to any screen so its layout can be checked and a labeled
//  screenshot captured.
//
//  The entire surface is wrapped in `#if DEBUG`; in release builds every flag is a
//  hard-coded no-op, so none of this — including `seedDemoContent()` — ships. This
//  mirrors the existing `-completeOnboarding` / `FERNLET_UI_TEST_*` conventions
//  consumed in FernletApp.swift, ContentView.swift and PrivacyDataSettingsView.swift.
//

import Foundation
import UIKit
import FernletDomainModel
import FernletSocial
import ProximityKit

/// Central reader for the UX-appearance-test launch flags.
///
/// Keep all new `FERNLET_UI_TEST_*` reads here so the app source has a single, auditable seam.
/// DEBUG-only: in release builds every flag is a hard-coded no-op, so none of the hooks (or the
/// demo seed they enable) ships. Consumed by `FernletApp`, `ContentView`, and `HomeView`.
enum UITestSupport {
    #if DEBUG
    private static var env: [String: String] { ProcessInfo.processInfo.environment }

    /// `FERNLET_UI_TEST_SEED_DEMO=1` — populate today's diary with representative
    /// meals/water/sleep/journal/workout/hygiene/memories so every tab renders real
    /// cards (not empty states) and the companion reads as thriving.
    static var shouldSeedDemoContent: Bool { env["FERNLET_UI_TEST_SEED_DEMO"] == "1" }

    /// `FERNLET_UI_TEST_BYPASS_PRIVATE_LOCK=1` — render the Private hub's
    /// Journal/Cycle screens without configuring an app passcode. This only
    /// disables the *gate overlay* for appearance review; it does not unseal real
    /// private data (sealed cycle/intimacy content stays encrypted).
    static var bypassPrivateLockGate: Bool { env["FERNLET_UI_TEST_BYPASS_PRIVATE_LOCK"] == "1" }

    /// `FERNLET_UI_TEST_RESET_APP_LOCK=1` — run `FernletLockService.reset()` at launch, before any
    /// wiring, so the no-passcode Private tab's UI tests start from a known key state on a simulator
    /// other suites share (the keychain outlives the app). It destroys this simulator's app-lock keys
    /// and sealed rows, which is the point. Consumed by `UITestPrivateHubSeed`.
    static var resetsAppLockAtLaunch: Bool { env["FERNLET_UI_TEST_RESET_APP_LOCK"] == "1" }

    /// `FERNLET_UI_TEST_SEED_UNOPENABLE_ENTRY=1` — after that reset, seal one cycle note under a
    /// throwaway key that is forgotten at once, so the Private tab meets the "Some entries can't be
    /// opened here" card (period-data design §4.9). Only with the reset flag. Consumed by
    /// `UITestPrivateHubSeed`.
    static var seedsUnopenableEntry: Bool { env["FERNLET_UI_TEST_SEED_UNOPENABLE_ENTRY"] == "1" }

    /// `FERNLET_UI_TEST_HIDE_PERIOD=1` — seed the demo persona with the period surface explicitly
    /// hidden, so the appearance gallery can review the merged Cycle page's intimacy-only
    /// rendering. Consumed by `FernletStore.seedDemoContent` on every seeded launch.
    static var hidePeriodSurface: Bool { env["FERNLET_UI_TEST_HIDE_PERIOD"] == "1" }

    /// `FERNLET_UI_TEST_HIDE_INTIMACY=1` — seed the demo persona with the intimacy surface
    /// explicitly hidden, for the Cycle page's period-only rendering. Consumed by
    /// `FernletStore.seedDemoContent` on every seeded launch.
    static var hideIntimacySurface: Bool { env["FERNLET_UI_TEST_HIDE_INTIMACY"] == "1" }

    /// `FERNLET_UI_TEST_COACH_EXCHANGE=1` — seed the demo persona with the manual coach exchange
    /// switched on, so the appearance gallery and the trainer-share suite can reach the
    /// copy-for-an-AI and paste-a-plan cards.
    ///
    /// A hook rather than a UI tap because the toggle lives in Settings while the surface it reveals
    /// lives on the Move tab: driving Settings first would make every coach-screen test depend on
    /// the settings screen's layout. Consumed by `FernletStore.seedDemoContent` on every seeded
    /// launch, so a relaunch without it puts the gate back.
    static var enableCoachExchange: Bool { env["FERNLET_UI_TEST_COACH_EXCHANGE"] == "1" }

    /// `FERNLET_UI_TEST_WEB_LOOKUP=1` — seed the demo persona with AI on and web nutrition lookup
    /// allowed (asked for and consented), so Log meal's Import helper (`b3-meal`'s Recent / Import / By
    /// hand row, shown always since form answer 43) opens without asking first. Consumed by
    /// `FernletStore.seedDemoContent`; applied only when set, so other suites keep the lane closed.
    static var enableWebNutritionLookup: Bool { env["FERNLET_UI_TEST_WEB_LOOKUP"] == "1" }

    /// `FERNLET_UI_TEST_HEALTH_SHARING_OFF=1` — turn Fernlet's master Health switch and its Cycle
    /// tracking switch off at launch (the shipped defaults), so a test that needs cycle sharing OFF
    /// gets it on any simulator. The preferences keychain outlives the app, and two Settings suites
    /// seed "Share with Health" ON; without this the period log suite had to read the sheet under
    /// test to learn the state, and skipped when that sheet regressed. Consumed by `ContentView`'s
    /// launch wiring. Writes only the two switches; it asks Apple Health for nothing.
    static var pinsHealthSharingOff: Bool { env["FERNLET_UI_TEST_HEALTH_SHARING_OFF"] == "1" }

    /// `FERNLET_UI_TEST_CLEAR_GUIDED_PLAN=1` — start with no guided plan for today. The plan file
    /// outlives the app, so a suite that committed today's plan left the Move root's card on it for
    /// every later launch that day; a test of the card's empty state sets this instead of depending
    /// on running first. Consumed by `ContentView`'s launch wiring.
    static var clearsTodaysGuidedPlan: Bool { env["FERNLET_UI_TEST_CLEAR_GUIDED_PLAN"] == "1" }

    /// `FERNLET_UI_TEST_OPEN_SHEET=<FernletSheet.id>` — present a sheet directly on
    /// launch (e.g. "workout", "settings", "trends"). Generalizes the older
    /// `FERNLET_UI_TEST_OPEN_SETTINGS=1` hook, which is still honored for back-compat.
    static var initialSheet: FernletSheet? {
        if env["FERNLET_UI_TEST_OPEN_SETTINGS"] == "1" { return .settings }
        guard let id = env["FERNLET_UI_TEST_OPEN_SHEET"] else { return nil }
        return FernletSheet(uiTestID: id)
    }

    /// `FERNLET_UI_TEST_OPEN_HOWTO=<catalog exercise name>` — with `FERNLET_UI_TEST_OPEN_SHEET=workoutSuggestion`,
    /// the suggestion sheet opens that exercise's how-to sheet over itself (`exerciseHowToUITestPresenter`),
    /// so the demonstration tile can be screenshotted without tapping through a plan.
    static var initialHowToExercise: String? { env["FERNLET_UI_TEST_OPEN_HOWTO"] }

    /// `FERNLET_UI_TEST_OPEN_CUSTOMIZE=1` — open the companion customization sheet on Home launch.
    /// The sheet is only reachable by a long-press on the hero companion, which XCUITest can't
    /// synthesize; this hook lets the item-creation flow (slot picker → Wardrobe → studio) be driven.
    static var shouldOpenCustomize: Bool { env["FERNLET_UI_TEST_OPEN_CUSTOMIZE"] == "1" }

    /// `FERNLET_UI_TEST_FORCE_CAPTURE=1` — construct the app's `CaptureProtectionState` with its
    /// capture override forced true, so the Tier-2 capture cover renders over every protected
    /// surface. The only automation path to the cover: real capture (`UIScreen.isCaptured`) and
    /// real screenshots cannot be driven from XCUITest (verified 2026-08-11 — `app.screenshot()`
    /// posts no `userDidTakeScreenshotNotification`). Consumed by `FernletApp`. Friction-feature
    /// hook only; forcing the cover grants nothing and unseals nothing.
    static var forceCaptureCover: Bool { env["FERNLET_UI_TEST_FORCE_CAPTURE"] == "1" }

    /// `FERNLET_UI_TEST_OPEN_JOURNAL_EDITOR=1` — auto-present `JournalEntryEditorSheet` from the
    /// hub's `JournalView` with a synthetic entry. The editor is only reachable by tapping an
    /// existing entry, which the capture-protection UI test cannot do while the forced Tier-2
    /// cover (`FERNLET_UI_TEST_FORCE_CAPTURE`) blocks hits on the hub beneath it. Consumed by
    /// `JournalView`.
    static var shouldOpenJournalEditor: Bool { env["FERNLET_UI_TEST_OPEN_JOURNAL_EDITOR"] == "1" }

    /// `FERNLET_UI_TEST_OPEN_DAY_EDIT=1` — auto-present `DayEditSheet` for today from the hub's
    /// `JournalView`. The sheet is only reachable by pushing `DayDetailView` from the journal
    /// calendar and tapping "Edit day", both blocked by the forced Tier-2 cover during the
    /// capture-protection UI tests. Consumed by `JournalView` (DEBUG-only presenter).
    static var shouldOpenDayEditSheet: Bool { env["FERNLET_UI_TEST_OPEN_DAY_EDIT"] == "1" }

    /// `FERNLET_UI_TEST_PRIVATE_SECTION=journal|cycle|worryBox|places` — open the Private panel on that page
    /// (World screenshots of Batch 2's Private tabs; the picker is otherwise only reachable by a tap).
    /// Consumed by `PrivateHubView`. An unknown or hidden page leaves the selection alone.
    static var initialPrivateHubSection: PrivateHubSection? {
        switch env["FERNLET_UI_TEST_PRIVATE_SECTION"] {
        case "journal": .journal
        case "cycle": .cycle
        case "worryBox": .worryBox
        case "places": .places
        default: nil
        }
    }

    /// `FERNLET_UI_TEST_PRIVATE_DAY=1` — push today's day page from the Private page that opens
    /// (Journal's day, or Cycle's day), for the World screenshots of `b2-journal-day` and
    /// `b2-cycle-day`. Consumed by `JournalView` and `CycleTrackerView`.
    static var opensPrivateDayPage: Bool { env["FERNLET_UI_TEST_PRIVATE_DAY"] == "1" }

    /// `FERNLET_UI_TEST_SEED_PIN=1` — after the app-lock reset (only with
    /// `FERNLET_UI_TEST_RESET_APP_LOCK=1`), configure a throwaway 6-digit test PIN, so the NEXT launch
    /// (without the reset) meets the passcode pad on the Private panel (World screenshot of
    /// `b2-private-pin`). Consumed by `UITestPrivateHubSeed`; the PIN lives there.
    static var seedsTestPIN: Bool { env["FERNLET_UI_TEST_SEED_PIN"] == "1" }

    /// `FERNLET_UI_TEST_LOOK_BACK=1` — with the demo seed, write one journal page a year ago and start the
    /// gentle reminders' record afresh, so Home's looking-back card is due. Consumed by `ContentView`.
    static var seedsLookBackPage: Bool { env["FERNLET_UI_TEST_LOOK_BACK"] == "1" }

    /// `FERNLET_UI_TEST_TODAY_PAGE=trends|bodySignals` — push that page in the World Today panel once
    /// it opens (with `FERNLET_UI_TEST_WORLD_PANEL=today`), for the screenshots of `b2-trends` and
    /// `b2-stress`. Consumed by `HomeView`.
    static var initialTodayPage: String? { env["FERNLET_UI_TEST_TODAY_PAGE"] }

    /// `FERNLET_UI_TEST_SEED_STUDIO_CANVAS=1` — open the Creation Studio's editor with a pre-painted
    /// canvas. XCUITest can't drive the custom zoomable canvas's paint gesture, and "Next" stays disabled
    /// while the canvas is blank, so without this the naming / shop-listing confirmation step (and its
    /// moderation alert) is unreachable from a UI test.
    static var shouldSeedStudioCanvas: Bool { env["FERNLET_UI_TEST_SEED_STUDIO_CANVAS"] == "1" }

    /// `FERNLET_UI_TEST_WORLD_MAP_HARNESS=1` — render the World map seam on its own
    /// (`WorldMapHarnessView`: fixture fog and a fixture trail, no store load, no location), for the
    /// World app plan's step 1a screenshots. Consumed by `FernletApp`.
    static var shouldOpenWorldMapHarness: Bool { env["FERNLET_UI_TEST_WORLD_MAP_HARNESS"] == "1" }

    /// `FERNLET_UI_TEST_FULL_SHORE=<path>` — the full shore pack's file on the Mac, standing in for the Apple-hosted
    /// pack a simulator can never be sent (`WorldShorePackFile.appSource()`). Without it a UI test draws the basic
    /// pack in the app, as a phone does before the pack arrives. A path with no file there yet is a pack that comes
    /// later: put the file there and bring the app to the front again.
    static var fullShorePath: String? { env["FERNLET_UI_TEST_FULL_SHORE"] }

    /// `FERNLET_UI_TEST_WORLD_GALLERY=rows|push|push2|controls|sheet|legacySheet|toolbarSheet|keyboard|focus`
    /// — render the World foundation gallery (`WorldFoundationGallery`) at that scene in place of the
    /// whole app: every framed primitive, no store load. Consumed by `FernletApp`.
    static var worldFoundationGallery: String? { env["FERNLET_UI_TEST_WORLD_GALLERY"] }

    /// `FERNLET_UI_TEST_FOOD_SCREEN=meal|macros|review|adjust|serving|recent|targets|chooser|veil|camera|cameraBarcode|cameraLabel|cameraOff|remember|remembered|labelScan|productReview|mealPhoto|rememberDrink|productReviewDrink|recipeLabelScan`
    /// — open that Food screen over the Food panel with fixtures (`FoodLaneScreen`): the World build's
    /// screenshots of sheets a simulator cannot reach by tapping. Consumed by `FoodView`.
    static var foodLaneScreen: String? { env["FERNLET_UI_TEST_FOOD_SCREEN"] }

    /// `FERNLET_UI_TEST_WORLD_MAP_PLAIN=1` — the harness draws the plain (offline) base map instead of
    /// Apple's.
    static var worldMapHarnessPlain: Bool { env["FERNLET_UI_TEST_WORLD_MAP_PLAIN"] == "1" }

    /// `FERNLET_UI_TEST_WORLD_MAP_PHASE=dawn|day|dusk|night` — the harness's fixed time of day (the
    /// live clock when absent or unreadable).
    /// `FERNLET_UI_TEST_WORLD_PANEL=today|food|move|log|friends|personal|settings` — open that World
    /// panel once the launch finishes (World app screenshots; a panel is only reachable by a tap).
    /// Consumed by `ContentView`'s launch hand-over, beside ``initialSheet``.
    static var initialWorldPanel: WorldPanel? {
        env["FERNLET_UI_TEST_WORLD_PANEL"].flatMap(WorldPanel.init(rawValue:))
    }

    static var worldMapHarnessPhase: CompanionDayPhase? {
        switch env["FERNLET_UI_TEST_WORLD_MAP_PHASE"] {
        case "dawn": .dawn
        case "day": .day
        case "dusk": .dusk
        case "night": .night
        default: nil
        }
    }

    /// `FERNLET_UI_TEST_WORLD_HOME=<comma list>` — put the World Home into the states the approved
    /// Batch 1 designs draw, for screenshots: `offline`, `loading`, `approx` (the map's notices, display
    /// only), `rain`, `snow` (the weather layer), `sick` (marks today unwell on the demo seed; any list without it, such as `well`,
    /// clears it), `space`
    /// (the first saved workout space stands in for a pinned one), `pin` (its marker near the
    /// companion), `friend` (a nearby friend, "Sam"), `solo` / `session` (the quick start with the
    /// camera of your own, now on by default, or as if in a session with Sam and Rae; display only),
    /// `qs` (opens the quick-start card), `walk` (starts Walk together), `hold` (the companion's line
    /// stays up instead of fading after six seconds), `closeup` (opens the companion up close), `label`
    /// (the blue button's action word shows and stays), `intro` (the map intro may show under the test
    /// harness, which otherwise holds it back), `hint` (the one-time "Tap me to say hi!" may show), `run`
    /// (a saved run route starts here, display only), `photo` (three solo photos stand in beside the
    /// companion as a photo marker, display only, and only where a photo taken there would keep its place),
    /// `namesOffline` (Private's Places page gets no place
    /// names back, as offline), and round 6's places scenes (`homes`, `hotel`, `greeting`, `asleep`, `places`,
    /// `restaurant`, `refused`, `where`, `tagSheet`, `homeSheet`, `gymSheet`, `photoSheet`, `customize`, `customizeGym`; ``WorldPlacesTestScenes``, display
    /// only), and the road trip's (`roadTrip`, `roadTripPassenger`; ``RoadTripTestScenes``, written to the vault like
    /// a real trip). Consumed by `WorldMapHome`, `WorldMapCompanion`,
    /// `WorldLocationIntroPresenter`, the blue button's label and `FernletStore+WorldPlaces`;
    /// `FERNLET_UI_TEST_WORLD_MAP_PHASE` fixes its time of day too.
    static var worldHomeScenes: Set<String> {
        Set((env["FERNLET_UI_TEST_WORLD_HOME"] ?? "").split(separator: ",").map(String.init))
    }

    /// `FERNLET_MESH_CONTINUATION=refused|expired|endedBySystem` — seed `FernletStore`'s
    /// background-continuation projection at launch, so the Friends tab renders P8 item 7's card.
    ///
    /// The value is a `MeshContinuationCardKind` rawValue and the claim seeded is that kind's own
    /// `presentingState` / `presentingAudit` — the presentation table's inverse, so the hook can
    /// never ask for a cell the table does not present, and an unrecognized value seeds nothing.
    /// It is the only route to the card in a test: `BGTaskScheduler` refuses a continued-processing
    /// request on a Simulator outright (error 1), and a claim only ever moves from a backgrounded
    /// scene. Consumed by `ContentView`'s launch wiring.
    ///
    /// The name joins the `FERNLET_MESH` hook family for TH1's wall; it is not part of
    /// `MeshRejectionMatrixHarness`'s Lane C set, and nothing in that harness reads it.
    static var seededMeshContinuationCard: MeshContinuationCardKind? {
        guard let token = env["FERNLET_MESH_CONTINUATION"] else { return nil }
        return MeshContinuationCardKind(rawValue: token)
    }

    /// `-uitestSeedHeldSessionPhotos <n>` (session photos U3) — how many generated photos to hold as
    /// an ENDED session's awaiting review at launch, so `SessionPhotoReviewFirstUITests` can prove
    /// the review is the first thing shown. Clamped to 1...10 (the film's own quota); nil when the
    /// argument is absent or not a number.
    static var seededHeldSessionPhotoCount: Int? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-uitestSeedHeldSessionPhotos"), flag + 1 < arguments.count,
              let count = Int(arguments[flag + 1]) else { return nil }
        return min(max(count, 1), 10)
    }

    /// `FERNLET_UI_TEST_GOAL=<goal token>` (e.g. `bodybuilding`) — choose that goal AFTER the demo seed
    /// resets it to Wellness, so a screenshot run can show a goal's own surfaces (Bodybuilding's day
    /// calendar). A token no goal reads as is ignored. Consumed by `FernletStore.seedDemoContent`.
    static var uiTestGoal: GoalType? {
        env["FERNLET_UI_TEST_GOAL"].flatMap(GoalType.init(persistedToken:))
    }

    /// `FERNLET_UI_TEST_BB_SCENARIO=suggest` — with the Bodybuilding goal hook, seed six hard weeks in a
    /// row and no deload, so the day calendar's deload suggestion shows; any other value (or none) seeds
    /// the usual five weeks with one deload week. Consumed by `FernletStore.seedBodybuildingDemoWeeks`.
    /// `paged` opens the Day calendar one month and one week back (the paging shots).
    static var bodybuildingScenario: String? { env["FERNLET_UI_TEST_BB_SCENARIO"] }

    /// `FERNLET_UI_TEST_MOVE_PAGE=bb-month|bb-week|bb-signals|bb-day` — push that Day calendar page when the
    /// Move panel opens (with `FERNLET_UI_TEST_WORLD_PANEL=move`). Consumed by `MoveView`.
    static var initialMovePage: String? { env["FERNLET_UI_TEST_MOVE_PAGE"] }

    /// `FERNLET_UI_TEST_HOUSEHOLD=<scene>` — the household (step 2c). A page fixture
    /// (`HouseholdTestScenes.names`: `nohh`, `page`, `o_keys` …) is staged as the household's model, drawn by Settings ›
    /// Household (with `FERNLET_UI_TEST_OPEN_SHEET=settings`, which then opens on it); `join` stages nothing and turns
    /// joining on, so two phones can found, join and add by code, and `join-close` turns catching up in person on too; a code screen (`HouseholdCodeTestScenes.names`:
    /// `c1a` … `f_many`) is drawn on its own with no store load. Consumed by `FernletStore.stageHouseholdTestScene()`,
    /// `HouseholdTestScenes.joiningIsOn`, `SettingsSheet` and `FernletApp`.
    static var householdScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD"] }

    /// `FERNLET_UI_TEST_HOUSEHOLD_JOIN=<scene>` — one joining screen (`menu1` … `ipadadd`) drawn over a stand-in for
    /// the map, presented as the real one is, with no store load (`HouseholdJoinTestSceneHost`). Consumed by
    /// `FernletApp`.
    static var householdJoinScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_JOIN"] }

    /// `FERNLET_UI_TEST_HOUSEHOLD_PAGE=<scene>` — with `FERNLET_UI_TEST_OPEN_SHEET=settings`, Settings opens on
    /// Household and draws that page fixture with its sub-page, sheet or prompt open (`HouseholdPageTestScenes`).
    /// Consumed by `SettingsSheet` and `HouseholdPageHost`.
    static var householdPageScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_PAGE"] }

    /// `FERNLET_UI_TEST_HOUSEHOLD_RECIPES=<scene>` — one recipe screen in a household (step 2d; `HouseholdRecipeTestScenes.names`:
    /// `book1`, `rae`, `ver1` …), the app's own screen on a store in memory with the drawing's recipes. Consumed by
    /// `FernletApp`.
    static var householdRecipeScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_RECIPES"] }

    /// `FERNLET_UI_TEST_COACH_LINKS=<scene>`: one coach link page on a store in memory (`CoachLinkTestScene.names`:
    /// `broken`, `decide`, `saved` …). Consumed by `FernletApp`.
    static var coachLinkScene: String? { env["FERNLET_UI_TEST_COACH_LINKS"] }

    /// `FERNLET_UI_TEST_COACH_MEET=<scene>`: one page of meeting a coach near by, or of a saved coach, on a store in memory
    /// (`CoachMeetTestScene.names`: `list`, `compare`, `coach` …). Consumed by `FernletApp`; it also switches the feature on.
    nonisolated
    static var coachMeetScene: String? { ProcessInfo.processInfo.environment["FERNLET_UI_TEST_COACH_MEET"] }

    /// `FERNLET_UI_TEST_COACH_EXERCISE=<scene>`: a coach's exercise page, its swap or its day, on a store in memory
    /// (`CoachExerciseTestScene.names`: `video`, `swap`, `day` …). Consumed by `FernletApp`; it needs `-coachMeetingOn` too.
    static var coachExerciseScene: String? { env["FERNLET_UI_TEST_COACH_EXERCISE"] }

    /// `FERNLET_UI_TEST_HOUSEHOLD_FOODS=<scene>` — one products and foods screen in a household (step 2e;
    /// `HouseholdFoodTestScenes.names`: `f_shelf`, `f_rae`, `f_scan2` …), the app's own screen on a store in memory with the
    /// drawing's foods. Consumed by `FernletApp`.
    static var householdFoodScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_FOODS"] }

    /// `FERNLET_UI_TEST_HOUSEHOLD_GROCERIES=<scene>` — one groceries screen in a household (step 3c;
    /// `HouseholdGroceryTestScenes.names`: `g_list`, `g_pick`, `g_carry` …), the app's own screen on a store in memory with the
    /// drawing's lists. Consumed by `FernletApp`.
    static var householdGroceryScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_GROCERIES"] }
    /// `FERNLET_UI_TEST_HOUSEHOLD_TABLE=<scene>` — one screen of the household's shared table (step 3b;
    /// `HouseholdTableTestScenes.names`: `t_p1`, `t_h2`, `t_c1` …), the app's own screen on a store in memory with the drawing's
    /// dishes. Consumed by `FernletApp`.
    static var householdTableScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_TABLE"] }
    /// `FERNLET_UI_TEST_HOUSEHOLD_FRIDGE=<scene>` — one screen of the household's fridge (step 4d;
    /// `HouseholdFridgeTestScenes.names`: `fr_f1`, `fr_e1`, `fr_u1` …), the app's own screen on a store in memory with the drawing's
    /// tubs. Consumed by `FernletApp`.
    static var householdFridgeScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_FRIDGE"] }
    /// `FERNLET_UI_TEST_HOUSEHOLD_GYM=<scene>` — one screen of the home gym in a household (step 3d;
    /// `HouseholdGymTestScenes.names`: `h1`, `h6`, `h10` …), the app's own screen on a store in memory with the drawing's places.
    /// Consumed by `FernletApp`.
    static var householdGymScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_GYM"] }
    /// `FERNLET_UI_TEST_HOUSEHOLD_HOUSE=<scene>` — one screen of the household's house (step 4a; `HouseholdHouseTestScenes.names`:
    /// `house_a2`, `house_d2` …), the house's own screens on the drawing's room. Consumed by `FernletApp`.
    static var householdHouseScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_HOUSE"] }
    /// `FERNLET_UI_TEST_HOUSEHOLD_PETS=<scene>` — one screen of the household's plants and pets (step 4b;
    /// `HouseholdPetsTestScenes.names`: `pets_p1`, `pets_q1` …), Plants or Pets on the drawing's room. Consumed by `FernletApp`.
    static var householdPetsScene: String? { env["FERNLET_UI_TEST_HOUSEHOLD_PETS"] }
    /// `FERNLET_UI_TEST_OFFLINE_MAPS=<scene>` — one state of Settings › Home map › Offline maps (watch plan step 10c, build step 10;
    /// `OfflineMapsTestScenes.names`: `auto`, `fetching`, `failed` …), the app's own page for a fixed model. Consumed by `FernletApp`.
    static var offlineMapsScene: String? { env["FERNLET_UI_TEST_OFFLINE_MAPS"] }

    /// Holds ``seededHeldSessionPhotoCount`` generated JPEGs through the session photos' own capture door
    /// with no session live — so each is held AWAITING in the sealed pending corpus exactly as a
    /// real ended session's photo is, never on the wall — unless a review is already outstanding
    /// (a relaunch in the same test must not pile more on). Consumed by `ContentView`'s launch
    /// sequence before the review's first evaluation.
    ///
    /// - Parameter photos: The store's session photos (its mesh features' `photos`).
    static func seedHeldSessionPhotosIfRequested(on photos: MeshSessionPhotos) {
        guard let count = seededHeldSessionPhotoCount, !photos.hasOutstandingPhotoReview else { return }
        let colors: [UIColor] = [.systemTeal, .systemOrange, .systemPink, .systemIndigo, .systemGreen]
        let side = CGSize(width: 240, height: 240)
        // R2: bounded by the clamped count.
        for index in 0..<count {
            let color = colors[index % colors.count]
            let image = UIGraphicsImageRenderer(size: side).image { context in
                color.setFill()
                context.fill(CGRect(origin: .zero, size: side))
            }
            guard let data = image.jpegData(compressionQuality: 0.8) else { continue }
            photos.addPhoto(data)
        }
    }

    /// True when a test harness owns this process: an XCTest runner is attached (the unit-test
    /// host app), or the app was launched by a UI test (`XCTestSessionIdentifier`, the
    /// `-completeOnboarding`/`-resetOnboarding` arguments, or any `FERNLET_UI_TEST_*` hook or
    /// ProximityKit `PROXIMITYKIT_UI_TEST_*` hook, the mesh manager's canned-mesh flags).
    ///
    /// Consumed by `FernletApp` to suppress the one-time backup-exclusion launch gate
    /// (`BackupExclusionLaunchGate`): an unanswered launch alert would deadlock every UI test,
    /// and a unit-test host running the gate would mutate the REAL storage-preferences keychain
    /// blob and prior-use marker on the test simulator. Release builds hard-code `false`, so the
    /// gate always runs for real users.
    static var isTestHarnessActive: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return env["XCTestConfigurationFilePath"] != nil
            || env["XCTestSessionIdentifier"] != nil
            || arguments.contains("-completeOnboarding")
            || arguments.contains("-resetOnboarding")
            || arguments.contains("-uitestSeedHeldSessionPhotos")
            || env.keys.contains { $0.hasPrefix("FERNLET_UI_TEST_") || $0.hasPrefix("PROXIMITYKIT_UI_TEST_") }
    }
    #else
    static var shouldSeedDemoContent: Bool { false }
    static var bypassPrivateLockGate: Bool { false }
    static var resetsAppLockAtLaunch: Bool { false }
    static var seedsUnopenableEntry: Bool { false }
    static var hidePeriodSurface: Bool { false }
    static var hideIntimacySurface: Bool { false }
    static var enableCoachExchange: Bool { false }
    static var enableWebNutritionLookup: Bool { false }
    static var pinsHealthSharingOff: Bool { false }
    static var clearsTodaysGuidedPlan: Bool { false }
    static var initialSheet: FernletSheet? { nil }
    static var forceCaptureCover: Bool { false }
    static var shouldOpenJournalEditor: Bool { false }
    static var shouldOpenDayEditSheet: Bool { false }
    static var initialPrivateHubSection: PrivateHubSection? { nil }
    static var opensPrivateDayPage: Bool { false }
    static var seedsTestPIN: Bool { false }
    static var seedsLookBackPage: Bool { false }
    static var initialTodayPage: String? { nil }
    static var initialHowToExercise: String? { nil }
    static var shouldOpenCustomize: Bool { false }
    static var shouldSeedStudioCanvas: Bool { false }
    static var shouldOpenWorldMapHarness: Bool { false }
    static var worldFoundationGallery: String? { nil }
    static var foodLaneScreen: String? { nil }
    static var worldMapHarnessPlain: Bool { false }
    static var fullShorePath: String? { nil }
    static var worldMapHarnessPhase: CompanionDayPhase? { nil }
    static var worldHomeScenes: Set<String> { [] }
    static var initialWorldPanel: WorldPanel? { nil }
    static var seededMeshContinuationCard: MeshContinuationCardKind? { nil }
    static var seededHeldSessionPhotoCount: Int? { nil }
    static var uiTestGoal: GoalType? { nil }
    static var bodybuildingScenario: String? { nil }
    static var initialMovePage: String? { nil }
    static var householdScene: String? { nil }
    static var householdJoinScene: String? { nil }
    static var householdPageScene: String? { nil }
    static var householdRecipeScene: String? { nil }
    static var coachLinkScene: String? { nil }
    static var coachMeetScene: String? { nil }
    static var coachExerciseScene: String? { nil }
    static var householdFoodScene: String? { nil }
    static var householdGroceryScene: String? { nil }
    static var householdTableScene: String? { nil }
    static var householdFridgeScene: String? { nil }
    static var householdGymScene: String? { nil }
    static var householdHouseScene: String? { nil }
    static var householdPetsScene: String? { nil }
    static var offlineMapsScene: String? { nil }
    static func seedHeldSessionPhotosIfRequested(on photos: MeshSessionPhotos) {}
    static var isTestHarnessActive: Bool { false }
    #endif
}

#if DEBUG
extension FernletSheet {
    /// Maps a `FERNLET_UI_TEST_OPEN_SHEET` id back to a sheet case. The two
    /// recipe-editor cases carry a synthetic fixture so the editor renders without
    /// needing a real saved recipe.
    init?(uiTestID id: String) {
        switch id {
        case "meal":              self = .meal
        case "recipe":            self = .recipe
        case "water":             self = .water
        case "sleep":             self = .sleep
        case "journal":           self = .journal
        case "workout":           self = .workout
        case "workoutSuggestion": self = .workoutSuggestion
        case "goals":             self = .goals
        case "hygiene":           self = .hygiene
        case "settings":          self = .settings
        case "recipeBook":        self = .recipeBook
        case "trends":            self = .trends
        case "milestones":        self = .milestones
        case "sillyStats":        self = .sillyStats
        case "stressExplainer":   self = .stressExplainer
        case "firstAid":          self = .firstAid(nil)
        case "firstAid.breathing": self = .firstAid(.breathing)
        case "firstAid.grounding": self = .firstAid(.grounding)
        case "firstAid.worryBox":  self = .firstAid(.worryBox)
        case "logPeriod":         self = .logPeriod(targetDate: nil, editingRecord: nil)
        case "logIntimacy":       self = .logIntimacy
        case "editRecipe":        self = .editRecipe(Self.uiTestRecipeFixture())
        case "editSavedRecipe":   self = .editSavedRecipe(Self.uiTestRecipeFixture())
        default:                  return nil
        }
    }

    /// A minimal, deterministic recipe used only to render the recipe-editor sheets in
    /// appearance tests.
    private static func uiTestRecipeFixture() -> RecipeDefinition {
        RecipeDefinition(
            name: "Demo recipe",
            servings: 2,
            ingredients: [],
            notes: "Seeded for UX appearance tests.",
            source: "manual",
            createdAt: Date(),
            updatedAt: Date()
        )
    }
}
#endif
