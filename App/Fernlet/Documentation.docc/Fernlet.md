# ``Fernlet``

The iOS app layer of Fernlet — the composition root that wires the FernletKit modules into a privacy-first, "tamagotchi-of-yourself" health and self-care app.

## Overview

**This is the World build (branch `world-ui`, never main).** Since the owner's call of 2026-10-25 it carries Fernlet's real identity, so a run from Xcode installs over the TestFlight app as an update and opens the owner's existing data: bundle IDs `MBO.Fernlet` (plus `.FernletWidgets`, `.ShareExtension`, `.MessagesExtension`), app group `group.MBO.Fernlet`, iCloud container `iCloud.MBO.Fernlet`, the `fernlet://` URL scheme, the exported recipe and workout-plan file types, the name "Fernlet" and the shipping icon. The CloudKit environment is left to the signing, as on main: a TestFlight or App Store build uses Production and a run from Xcode uses Development (the `Production` pin of 2026-10-25 came out when the build readied for main). The keychain needs no setting: with no keychain access group, every item lives in the app's default group (team ID plus bundle ID), which this build shares with the TestFlight app. `WorldIdentityBoundaryTests` pins all of this, so a later change can't quietly bring back step 0's separate "Fernlet World" identity (`57b5392b`).

The `Fernlet` app target is deliberately thin on policy and heavy on wiring: almost every domain rule lives in the local `FernletKit` package (`FernletDomainModel`, `FernletScoring`, `DiaryStore`, `StoreCore`, the `Private*` sealed stores, `FernletConnections` and `FernletSocial`, and the walled `AIProviders` / `CloudKitSync` modules, among others) or, for the peer-to-peer mechanism, in `ProximityKit`, a package of its own from its own repository since ProximityKit plan step A1.3, pinned at exactly 0.1.1, and this target is where all of those modules are composed into a running app. It is the one layer allowed to see both sides of the SPM "S3 wall": the walled AI and iCloud-sync modules must never import the sealed `Private*` stores, so any flow that touches both — a snapshot save, a delete-everything funnel, an AI call over health context — is stitched together here, without ever handing sealed plaintext across the wall.

``FernletApp`` is the `@main` entry point and launch state machine. It owns the app-lifetime singletons a cold launch needs before any view exists — the keychain-backed `FernletLockService`, the `StoragePreferencesStore`, and ``FernletStoreLoader``, which first ends any proximity Live Activity a killed earlier process stranded (``ProximityLiveActivityReaper``, the app's since ProximityKit plan step A0.6), then loads the store off the first frame and drives the preparing/ready/failed launch phases. Scene-phase changes relock the app and flush pending saves; storage-preference changes reload persistence and re-apply the sealed store's and the local day blob's backup exclusion. The ready phase also runs the one-shot ``BackupExclusionLaunchGate`` (security-hardening Phase 6): fresh installs — detected as carrying NONE of the three prior-use signals (the device-local ``FernletPriorUseMarker``, legacy onboarding evidence, and the presence of the reinstall-surviving preferences keychain blob) — silently default to backup-excluded, while existing installs with no recorded choice get a one-time honest trade-off alert whose answer is recorded in `StoragePreferences.backupExclusionChoiceMade` and never asked again. The gate classifies over the live keychain blob and defers (retrying on each foreground activation) when the keychain is unreadable, so a prewarmed pre-first-unlock launch can neither re-prompt a decided user nor clobber their real preferences. Which face the ready phase shows — the app, onboarding, or a launch screen asking for an unlock — is ``OnboardingLaunchGate``'s: either completion witness (the `UserDefaults` bit, or the loaded store's `settings.hasCompletedOnboarding`) shows the app, because a process started before the first unlock reads `UserDefaults` as empty (owner's bug 2026-11-20); nothing finished on a still-locked phone waits for the unlock; and a decision made from a real read holds for the process. ``SettingsDefaultsKeeper`` guards the rest of `UserDefaults` from the same empty read (owner's bug 2026-12-01: a locked background wake's first write replaced every setting with its default): a marker key it writes reads missing in a view that could not be read, so the few writers that run before the store loads skip their write, and before every store load, at the unlock edge and at every activation it puts back any key its backup file holds that the view lacks. The backup is refreshed at every background edge and replaced with the cleared domain by Delete everything. The app's default file protection is "until first unlock" (`Fernlet.entitlements`), so an ordinary locked wake reads the real settings; every file holding personal data sets `.complete` itself.

``FernletStore`` is the central `@MainActor` `@Observable` facade every screen reads and mutates. The portable diary slice lives in `DiaryStore`; the facade owns everything app-only — per-row ledger services, the proximity subsystem, the coordinators (`SnapshotSaveCoordinator`, ``JournalSealingCoordinator``, ``SealedBackupCoordinator``, ``HealthSyncCoordinator``), the sealed photo stores, and the AI gate/quota/audit plumbing. Mutations persist through a debounced snapshot save against the active `FernletRepository` — Core Data + CloudKit or local JSON, selected by `StoragePreferences`. Sensitive data never enters that snapshot: journal, cycle, and intimacy text is sealed into the encrypted narrative stores, and device-local sidecars (AI quota, hearts, moderation, age assurance, sensitive-surface visibility) deliberately never sync.

``ContentView`` is the post-onboarding root shell. **In the World build** its Home page is the live map (``WorldMapHome``: Apple's muted map behind the map seam, the fog, the status plate ``WorldStatusPlate``, the photo prints ``WorldPhotoPrints``, each opening its own photo in the Album's carousel, and Home's companion drawn in pixels, ``WorldMapCompanion``), the wooden item bar (``WorldItemBar``) sits over the map only, Food, Move, Friends and Private are full-screen panels in the approved frame (``WorldPanelFrame``), and Today, Log and Settings open as panels over everything (``WorldPanel``); every panel opens and closes with the app's own short cross-fade (``WorldPanelCrossfade``, since an app built with the iOS 27 SDK no longer gets the system's tab fade); the tab still drives every gate. What follows describes the container it keeps: the five-tab container (Home, Food, Move, Friends, Private) — a plain `TabView` with the system bar hidden per page, switched only by taps on the app's own floating bar, deliberately not a horizontal pager, which used to take any drag an inner scroller declined and flip the tab mid-gesture — the single-active-sheet modal router, and the runtime wiring hub that injects the sensitive-surface visibility gates, scoring contexts, delete-everything hooks, widget bridge, and proximity listener lifecycles.

On the World map the blue quick-start button (``WorldQuickStart``, its card ``WorldQuickStartCardView``) offers what the person does where they stand: today's plan at a pinned workout space, a saved walk or run again, Walk or run together (the walk bar, ``WorldWalkBar``, with End and a note that has Undo; logged as a walk or a run from the GPS pace, ``WorldWalkRecorder``, which Move's ``EditWorkoutSheet`` can switch), the gentle choices on a resting day, and the disposable camera in a session or during a walk or workout (``WorldDisposableCamera``, the one presenter). At one of the person's homes (Refinements group 12, `ref-home-blue` draft 2) the card is titled with the home's name: Suggest today's workout only with a workout space set up there, Around the block again (the latest loop from the door, a saved walk or run starting and ending within 150 m of a home, ``WorldLoopRule``, picked out of the lines "Save new routes" already sealed, never a record of its own), Cook something and Walk or run together; at a hotel, Suggest a room workout with no equipment and the walk (`FernletStore+WorldHomeCard`). On arriving at a restaurant or a gym (the hotel check-in's drive-end lookup, or the stop lookup while the map is open; owner's picks of 2026-11-27) it offers Log a meal and Find the menu, or today's plan when one is due, else Log a workout and Suggest a workout, with no place name anywhere; the offer is held in memory only under "Remember places I eat out" or "Remember places I stop at", and goes 120 m away, on a new drive, once used, or on a wipe (``WorldArrivalOffer``, ``WorldArrivalRules``, `FernletStore+WorldArrivalOffer`). A meal logged from a drive-end restaurant's offer counts at that place to eat, which keeps only Apple's reference, the person's own point and the meal's name, as any place to eat does (``WorldArrivalMealPlace``), and a gym that stands at one of the person's spaces shows that space's card from as far as the offer reaches (owner, 2026-12-02). It never badges, buzzes or notifies, and a decoy offers only the walk, which leaves nothing behind. In a household with its house on here (household step 4a) the household's home draws the bigger house and is a button (``WorldHomeMarkerView``): its card says "Home. Come in?" and "Go in" opens the house (``HouseholdHouseHost``); with two homes the person is asked once which is the household's, a mark on this device only (`HouseholdHouse.json`, ``HouseholdHouseHome``). Its Plants and Pets tiles (step 4b) open the house's plants and the household's pets (``HouseholdPlantsHost``, ``HouseholdPetsHost``); this device's switch "Show when they've had a walk" and the names reported here are its own (`HouseholdPets.json`, ``HouseholdPetsRecord``). With pets, the card of Walk or run together asks "Coming along?" (``WorldWalkPetsCardChips``), the walk bar says "With Biscuit", the walk's note asks "Did someone come along?" when nobody was ticked (``WorldWalkPetsAsk``), and the names ride on the logged workout, changing no distance, score or coins; the walk line goes up only once the note's Undo has passed, or on Move's Save of a walk of today (`FernletStore+HouseholdPetWalks`). No chips anywhere in a decoy. Walks together (household step 4c) rides the same card: with somebody else in the household or a hangout going, "Let people join" follows Walk or run together (this device's switch, off at first, `HouseholdWalks.json`, ``HouseholdWalksRecord``); a walk started with it on is offered to housemates whose iPhone is close by over the catch-up radio (a `walk` row) and to friends linked directly in the hangout (``WorldWalkTogether``, `FernletStore+HouseholdWalks`). A walk close by puts "Mike is on a walk" and "Join Mike's walk" on the person's own card, never a notification; joining starts their own walk "With Mike", or on a walk adds Mike to it ("Walk with Mike"), and the walker's phone plays today's soft sound once per person, seven at most, with "Rae came too!" on the bar for 30 seconds, then "With Rae" (``WorldWalkTogetherLine``, `FernletStore+HouseholdWalkOffers`). The names ride on the workout's own `walkedWith`, apart from the pets', changing no distance, score or coins, and show in Move as "With Rae" (``HouseholdWalkedWithCaption``). Nothing of it in a decoy, the age pause, or without a household. The map names its state in one plate (``WorldMapNotice``: first day, loading, offline, approximate), its tiles report through ``WorldTileStatus``, rain and snow fall over it (``WorldWeatherLayer``), the companion's line follows ``WorldMapLine``, pinned spaces stand on it as markers (``WorldMapMarker``) and a friend the presence radio hears stands beside the companion by first name only. The map follows the companion until the person pans it (a pinch or a zoom keeps following, W-10), and the following is a glide, not a step per reading (``WorldFollowGlide``, 2026-11-01): between readings Sprout is carried on along a car's or a bike's course and eases onto each new reading, or walks from one to the next on foot, and the camera moves with it one display frame at a time (Reduce Motion, a panel over the map and the first reading jump); a pan or a finger on the map holds only the camera, and Sprout glides on (2026-11-30). On foot Sprout hops along its way (``WorldFootHops``, owner 2026-11-30): with Motion read, a small hop on every other step at the step counter's cadence, each carrying the person's own distance, a new reading's drift taken up by one more such hop; without it, one leap onto each reading; Back to Sprout (``WorldRecenterButton``) brings it back, and it follows again by itself after ten seconds untouched, when Sprout walks off the visible map, or when a panel closes. Its layers are placed from the whole view's viewport through MapKit's own projection, never the margin-inset `visibleMapRect` (``AppleMapGeometry``, W-12). The map's location runs while Fernlet is open, under any panel or sheet, and stops when the app leaves the foreground (W-09); places are looked up only where the person has stopped (``WorldStopWatch``, W-13). With location off there is no map: ``WorldOffMapHome``, the open scene. The owner's refinements (2026-10-24): tapping the companion opened it up close (retired in round 7: a tap or a hold on Sprout now opens Sprout's passport, ``WorldPassportPresenter``, and Sprout is petted on page 1's photo with the map's pacing, changing no score, ``WorldCompanionPet``); a wood "Today ›" tab hangs under the status plate (``WorldTodayTab``); and when the blue button's action changes to the camera, a workout or a run, the word slides out beside it for 30 seconds, every time (``WorldQuickStartLabel``, ``WorldQuickStartLabelRule``). Since the phone test (2026-10-25) the pixel companion wears the whole wardrobe (the four body shapes, the flower, glasses in their colour, the sleep cap, the side items) and the Creation Studio's pieces in a 24 × 24 item frame round its body (``WorldItemBox``: one square of the Studio's canvas is one sprite pixel; older and received pieces shrink to fit, the wire format unchanged), drawn by one painter the widgets copy word for word; every World picture of it (the map, the passport's page 1, the Today card, Customize, the Studio) reads one helper, ``WorldCompanionNow``, with the live state, and Customize sleeps after bedtime with "Hold to peek" (``CustomizePreviewSection``). A decoy wears no pieces. Since Refinements group 17 (2026-10-26) every face fits its body shape: the painter's twin holds one rule (`WorldCompanionFaceLayout`, with the body's per-pixel colour on `WorldCompanionBody`) that puts Pear's face a row lower and Puddle's a row higher, keeps each face, its blush and the tear one bare pixel inside the outline, and keeps Pear's and Puddle's highlight off the outline; Circle and Soft draw as approved, and the widgets' feeling faces use the same rule. The twin's grid also records which piece painted each cell (`WorldCompanionPiece`), so the widgets' one-colour rendering follows the approved thin-outline rule (phone test W-11, `WorldCompanionGrid.takesOneColour`: the face, the glasses and the flower's centre cut out, and a 1-pixel cut line wherever a worn piece meets the body or a piece ranked under it, never next to the face), and a widget's feeling bubble steps aside for a worn piece in its corner (Refinements group 16, `WorldCompanionMotifPlacement`: to the top-left corner, mirrored, or behind the companion when both corners are taken); `WorldCompanionOneColourTests` diffs both against the reference painter's `Tests/TestData/World-Companion-OneColour-Grids.txt`.

It also mirrors the lock's duress flag (security-hardening Phase 7): `FernletLockService.isDuressSessionActive` is copied into `FernletStore.duressSessionActive` from the launch task, the lock-state observer, and a dedicated observer on the flag itself — the last of these because the duress branches of `changeCredential`/`setBiometricEnabled` fire while the user is already on an unlocked screen, so they never produce a lock-state transition. The store's `isPeriodTrackingVisible` / `isIntimacyTrackingVisible` AND in `!duressSessionActive`, which makes the decoy ride the *existing* hide machinery rather than a per-view `if`: the visibility value flips, the `.onChange` scrub drops resident cycle state and the bridge's derived trends, `PrivateHubSection` hides the sections, and `allowedHealthCapabilities` closes the ambient HealthKit reads (covering `HomeView`'s second `HealthKitService` and the ungated cycle-outlook card). The flag is in-memory only and writes no preference — that is what keeps the decoy fully reversible when the real passcode clears it. `ContentView` is also where `duressPurgeHook` is wired to `deleteAllData(includingHealthKitSamples: true)`, the durable half of the duress wipe.

The store gate covers one corpus the keyless decoy cannot hide by itself: **progress photos**. Body photos are sealed under `PrivateMediaStore`'s own key rather than the lock's content key, and a duress unlock entered on the photo strip's own gate satisfies `.progressPhotos` like any other — so `FernletStore.progressPhotoRecords()` and `progressPhotoData(for:)` AND in `!duressSessionActive` at the READ seam, where every surface goes through, and the mutating helpers go inert so a decoy still destroys nothing. The strip and its detail page keep what they read, so each is tagged with the session it was read in (``ProgressPhotoSnapshot``) and shows nothing in the other. What the real journal leaves outside Private (memories, mood trends, journal counts, the export) reads through `FernletStore+DecoyLeftovers.swift`, and away hearts wait for the decoy to end (`HeartDropService`'s `isPaused`). `ContentView` also wires `FernletStore.identityRotatedHook` (and runs the same reconcile at launch) to `DuressRecoveryCoordinator.reconcileEnrollmentWithLocalIdentity()`: "Delete everything" regenerates this device's proximity identity while deliberately keeping the app lock, and the duress recovery blob is sealed with the OLD identity key mixed into its derivation, so an unreconciled phone would keep `DuressMode.recoveryLock` armed over a blob nobody can open.

``DuressRecoveryCoordinator`` is the app-side half of the third duress response, `DuressMode.recoveryLock` — the one that destroys this phone's unlock keys but keeps the sealed corpus, recoverable in person from the user's own second device. It lives here rather than in `FernletLock` because it needs BOTH sides of a wall: the lock owns the recovery blob and the re-establish entry point, while the ceremony needs ProximityKit's signed `fernlet://verify` QR and `IdentityService`'s X25519 seal/open — and `FernletLock` must gain no ProximityKit dependency edge. The app target already imports both, so the two halves meet through a closure: the lock releases the content key into `IdentityService.seal(_:to:format:)` and persists what comes back, never handing the key across a return. One type plays both roles (any install can be somebody's custodian): the custodian DISPLAYS a QR and answers sealed challenges, and the primary SCANS, because the scanner is the side with something to lose — at enrollment it is about to seal its content key to the scanned device, and at recovery it is about to install whatever that device hands back. Four things authorize a recovery, in order: the blob opens only for the genuine custodian; the reply is sealed to the SAME key-agreement key that authenticated the blob, never a separately claimed one; the reply is SIGNED by the enrolled custodian, because `IdentityService.seal` gives confidentiality and not sender authentication (without it anyone could seal a "destroy" instruction to a public key and have it obeyed); and the lock refuses a returned key whose digest is not the one its blob seals. Transport-free by construction — every step returns the bytes to send and consumes the bytes that arrived — so the mesh wiring and sheets compose it, and the whole ceremony is unit-testable by running two coordinators against each other. There is no cloud recovery route of any kind, deliberately: recovery is in-person mesh + QR only, so this adds no outbound destination. Its audit lines log under the NEUTRAL `mesh.verifyQR.*` family the friend ceremony already uses, never a `duressRecovery.*` one: event names reach the unified log with `.auto` privacy and survive a sysdiagnose, and "this device enrolled a recovery custodian" is a near-synonym for "this device has a duress code" — which is why `configureDuress` and `enrollRecoveryCustodian` emit nothing at all.

``DuressPINSetupView`` is where that response is chosen, under Settings → App lock. The page it is pushed from is already `.appLockSettings`-gated, and a duress code can never satisfy that gate (`FernletLockService` refuses to grant `.appLockSettings` on the duress path, so reaching a gated page really does prove the real passcode) — but a page left open is held by whoever picks the phone up, so its entry sheet opens on the real passcode, checked through a counted `.appLockSettings` unlock, and `configureDuress(pin:mode:current:)` re-checks it on the same counted door (DPA-76: the "must be different from your passcode" refusal had been a free passcode oracle). Two further layers make that structural rather than assumed: every duress mutator on the service refuses outright while a duress session is in force, and `DuressSetupAvailability` fails closed on the same flag, so a session that somehow reached this screen would see exactly what a phone with no duress code sees. Two of its three options destroy something and one of those is irreversible, so the copy on that screen is treated as reviewable surface: each response states what it does to the user's data in plain words, the destructive pair carry a second explicit confirmation, and the service's own rejections (a duress code equal to the passcode; the recovery lock chosen with no enrolled device) are surfaced verbatim instead of restated, so the screen and the lock can never disagree. Its gating rules live in the view-free `DuressSetupAvailability` so they are unit-testable. ``DuressRecoveryEnrollmentSheet`` and ``DuressRecoveryReturnSheet`` drive the coordinator's two ceremonies from either side, on both phones; their transport is a QR relay rather than the friend mesh, because the coordinator is transport-free and carrying it over the radio would mean new `PayloadType` cases for a ceremony that only ever happens with both phones in the user's own hands. The relay adds no trust of its own — the small hops carry public nonces and public keys only, and a relay that substitutes its own key produces a response the real scanner rejects.

### App Shell & Core State

Beyond the entry points above, the shell's second-stage launch pipeline runs in ``LaunchPreparationService`` behind the companion launch screen — guided-run and cooking reconciliation, photowall seeding, and the companion thought (``CompanionThoughtPrompt`` puts the signals into plain sentences and names the companion); past days' missing scores are saved in the background once it goes, by plain arithmetic. The Journal day review's line is ``DayReviewLine``: short plain sentences worked out each time they are shown, with no AI and nothing stored (owner, 2026-12-12), and ``RetiredDaySummaryFile`` deletes the AI summaries older builds left on the phone. System integration flows through narrow persisted seams: App Intents and Shortcuts ride the widget's app-group action queue (``PendingWidgetActionQueue``) for background water logging or the expiring ``PendingIntentSheet`` token for foreground opens, ``FernletNotificationDelegate`` hands sheet requests across launch via a pending flag, and ``WidgetSnapshotMirror``'s two `NSFileCoordinator`-guarded JSON files are deliberate byte-format twins of the widget-side copies so the extension never links the FernletKit umbrella. The large map widget's picture (round 6b, owner's Q36) is a third file: ``WorldWidgetMapWriter`` draws the map around the person with their marked places and saved trails (``WorldWidgetMapCanvas``), and from the same light snapshot a one-colour drawing of it for the tinted and clear Home Screens (``WorldWidgetMonoCanvas``, ``WorldWidgetMonoInk``: streets, parks and water faint, the ring as hex outlines, trails and outline markers at the full tint, no names), only while they have added that widget and the World Home's map is in front, and ``WorldWidgetMapFile`` writes it with complete file protection, never into a backup; every wipe, "Delete map history" and a decoy's start delete it through `WorldFogKeeper`. AI plumbing stays wall-respecting — ``FernletAIComposition`` alone names the concrete `SystemLanguageModel` capability provider, and the device-local, never-synced ``UserDefaultsAICallQuotaStore`` and ``FileAIAuditLogStore`` back the sleepy/resting quota overlay and the "what left my device" audit ledger. Settings' AI "Today" row reads ``AIStatusPresentation``, which puts a device's reason it cannot run the on-device model ahead of that overlay, whose counter never moves on such a device. ``HealthSyncCoordinator`` owns HealthKit ingestion behind the `HealthSyncContext` seam (marking the sleep hours it writes as HealthKit's, so the storage strip can keep them out of iCloud). HealthKit information is never stored in iCloud (owner decision 2026-09-23): the strip removes every HealthKit reading from the synced rows and blob, and ``FileDeviceHealthResidueStore`` — device-local, backup-excluded, bounded, one production instance — keeps this device's copy, recorded at the ingestion points by `FernletStore+HealthKitResidue.swift` and overlaid back by `DiaryStore` (``InMemoryDeviceHealthResidueStore`` is the hermetic default of the synchronous initializer). The same cache holds this device's HealthKit body-profile import (`FernletStore+HealthBodyProfile.swift`): age, sex, height and weight from Health no longer overwrite the synced `settings.userProfile` but are laid over the typed profile as `effectiveUserProfile` — targets, the profile screen and the period-visibility default read it — and a profile-screen edit writes only the fields the user changed. ``CoreDataHealthKitCacheCleaner`` provides the fail-closed opt-out — it scrubs whatever an older build left in the per-row day records and the aggregate synced blob and empties that cache — and, in capture mode, the one-time launch scrub of rows written before the strip existed. The day review's line is worked out by ``DayReviewLine`` each time it is shown (owner decision 2026-12-12), so nothing about it is stored or synced; the launch pass and "Delete everything" both remove the file in which older builds kept their AI-written day summaries (``RetiredDaySummaryFile``). The Home dashboard (``HomeView``, ``AmbientCardsView``, ``GentleOfferEngine``) renders the companion-centered daily view with quiet, at-most-once-a-day nudges that disappear rather than nag, and ``UITestSupport`` gives the UX-appearance UI-test suite deterministic DEBUG-only launch hooks that never ship in release builds. Re-tapping the tab already on screen follows the iOS pair: ``ContentView`` bumps that tab's re-select token, and each tab page with a navigation stack routes it through ``TabReselectModifier`` — with a page pushed it clears its path in one write, popping every level back to the tab's main page; at the main page it scrolls to the top (``TabReselectAction``, never both on one tap). A pushed page that holds typed input (the embedded recipe editor, the recipe import, the barcode "New to Fernlet" form, the Activities host form) reports it through ``TabReselectDraftModifier`` into the tab's ``TabDraftRegistry``, and the pop then waits on the shared discard alert — the sheet presentations' `fernletDraftGuard` contract, carried to the tab button. Food and Friends push their root pages as ``FoodRoute`` and ``FriendsRoute`` path values for that reason (the Friends album pops the friend shop itself when its window lapses); Home pushes nothing on its own stack and only scrolls.

### Food & Nutrition

The entire eating surface. ``FoodView`` is the tab root (today's meals by type, macro totals vs. targets, cooking-resume card, recipe previews) and ``MealSheet`` is the quick-log front door reachable from any tab. A typed description runs ``MealResolutionService``'s tiered cascade — on-device AI dish decomposition (``FoundationDishDecompositionModel``, re-grounded in the food catalog by ``MealDecompositionResolver``), candidate-constrained AI selection, the deterministic ``DishTemplateLexicon``, a deterministic plan, and a keyword fallback — with ``MealBuilder`` assembling catalog-bound meals and a calorie plausibility gate downgrading implausible results to the pre-log ``MealReviewSheet``, so no low-confidence guess ever commits silently. No recipe commits silently either: a recipe the resolver builds for a multi-ingredient dish is only offered in that review (``MealReviewRecipeOffer``) and minted when the person keeps it, and the meal itself is logged as the foods it matched. ``FoodCaptureRouter`` unifies camera capture, auto-detecting barcode → nutrition label → meal photo and routing into the live scanner (``BarcodeScanView``), the OCR label sheet, the per-GTIN serving-count confirm step, and Vision-based photo identification that always pauses at review. The catalog side ships a build-time-generated USDA SQLite database plus a ~364k-product branded database Apple hosts as an asset pack (``BrandedCatalogResourceLoader``, ``AppleHostedFoodPack``), and the opt-in, egress-audited web importer (``FoodProductWebImporter``). A barcode that misses every local catalog can, behind the same web-nutrition-lookup consent, be looked up on Open Food Facts, with no tap once the person has agreed to that (``OpenFoodFactsLookupCard`` → ``OpenFoodFactsClient``, the one fixed-host client the no-tracking wall pins): the result only prefills ``BarcodeNotFoundView`` so its plausibility gate reviews it, and a kept product becomes a `.openFoodFacts` user food carrying the ODbL attribution wherever its source is shown. Search also learns: when the correction sheet's Replace path is SAVED, `FoodSearchCorrectionMemory` remembers the text that was searched and the food that was chosen — a device-local, wipe-covered sidecar (never synced between devices, though it rides an encrypted device backup) republished into `FoodCatalog`, so the same search answers with the user's own pick first (research §26 fix 1.10). It is a retrieval signal only; the bind-confidence floors that route a quick-log to review never see it. Recipes teach the same memory (ingredient-search round F9b): a food picked from below the top of the recipe editor's or the swap sheet's list, for words the person typed out (in the swap sheet, a row that says them — its list pools rows for each word, and a stand-in from those teaches nothing), is remembered when the recipe is saved (``RecipeSearchPick``) and answers only the recipe searches — never quick-log or the resolver — and never overwrites a correction. Recipes round out the group: editors and a read-only detail view (a recipe can be split into parts, like a dressing made first and then the salad: ``RecipePartsEditor`` over the pure ``RecipePartsDraft`` builder, with ``RecipePartsLayout`` and ``RecipePartHeader`` grouping the detail, mise en place and the proximity review sheet by part), sharing through one Share screen (``ProximityRecipeShareSheet``: a nearby Fernlet over the mesh via ``RecipeShareCodec``; "Send in Messages", which composes the same Fernlet card the iMessage app inserts through ``RecipeMessageComposer`` and the extension's shared `FernletMessagesCard`; and "Share as text", readable text from ``RecipeShareText`` with no Fernlet data in it, handed to the system share sheet by ``RecipeShareTextItemSource``, all laid out by ``RecipeShareElsewhereCard`` and governed by one "Include notes" switch — ``RecipeShareCodec`` still reads the paste text older builds shared, and the Import recipe screen's caption and its `RecipeImportError.missingPayload` message say that text shared now is for reading and name the routes that do import), AI-assisted ingredient substitution that forks rather than mutates, the grocery planner, and the cooking mode whose shared run state survives app kills and drives an interactive Live Activity (``CookingModeView``, ``CookingLiveActivityController``). Meal photos are sealed in the private media store and rendered honestly via ``MealPhotoPresence``/``RecentBites``; everything renders macros-first, with calories only behind an explicit opt-in.

A recipe can also arrive from outside, and in parts. Something shared to Fernlet opens ``SharedRecipeReviewSheet``, which reads it (``SharedRecipeReader``: a page, a caption, up to 20 pictures read on the phone, showing "Reading picture 3 of 9") into the same pre-filled, unsaved ``RecipeSheet`` that pasted recipe text opens. A share spread over several pictures, or text with part headings ("For the sauce:") pasted into Import recipe, opens the parts flow instead (``RecipePartsReviewFlow``): the parts screen (``RecipePartsScreen``) lists each part with its picture, name, counts, an "Its own recipe" switch and each proposed link to the part it uses (the rule links, and, when the on-device model is on, its helper matches for lines the rules left unlinked, always marked to check), offers the pictures with no recipe text as the recipe's photo, and Continue then opens one editor per planned recipe, sub-recipes first and the dish last, each titled "Recipe 1 of 3", with the dish's rows already bound to the recipes saved a moment before (``LinkedRecipeSave``, `FernletStore.recipeSeed(for:in:)`). A sub-recipe's editor opens with a proposed Makes, marked to check, in the unit its own ingredients are written in ("250 ml" for an oil made from 250 ml of oil), and a row bound to a recipe that states its Makes reads in that unit when collapsed ("30 ml", not "0.12 serving"; `RecipeMakesText.madeAmount(forServings:of:)`). Every decision of that flow lives in the SwiftUI-free ``RecipePartsReviewModel`` (what each part shows as the plan stands, which editor is next, that cancelling an editor with nothing saved returns to the parts screen after the editor's own "Discard your changes?", while cancelling once a recipe is saved asks ONE question, "Stop here?", over the still-open editor (keep what is saved, remove it, or go back to the recipe with nothing typed lost; ``RecipePartsStopHereAlert``, `RecipeSheet`'s `onCancelRequested`), and that the person's picked photo wins over a shared page's own picture); nothing is saved except by an editor's Save, and the share leaves the inbox only when the whole review ends. The review opens only when nothing is presented over the tabs (``SharedRecipeReviewGate``, 2026-12-01): while cooking mode, a workout or a camera is up, the share waits in its inbox and the root re-checks every 2 s, at most two hours, then opens it once that view closes.

How a share's review ends was rebuilt on 2026-12-03, after old shares came back one after another at a launch. A review ends at the person's decision (Cancel on any page, the editor's Save, Cancel or Discard, a swipe, a flow's end), not when the sheet's closing animation is over: at that moment the root writes what was saved to disk and then removes the share (``SharedRecipeReviewQueue``, `ContentView.endSharedRecipeReview`), so a share that was decided is gone even when Fernlet is closed a moment later; the sheet's close stays as a fallback that ends a review nothing else ended and asks for the next. No other root sheet takes an open review's place: a widget link, a notification tap, Siri, a nearby recipe share and the connection inspector wait until it has closed, and a sheet taken down with its item still set leaves the share where it is. A share held behind a root sheet opens when that sheet closes, and nothing opens while the app is in the background. A share opens by itself only once, the first time: a review that was left open when Fernlet was closed keeps its share, which then waits behind the Food page's one "shared recipes waiting" row (``SharedRecipesWaitingRow``, owner pick 2026-12-03: Review opens the newest, the x removes them all after one question) and never opens by itself again. Opened from there, a share of several recipes does not offer the ones already saved (``SharedRecipeResume``, from the share's `AppServices/SharedRecipeReviewNote`). Ending the review stops the reading (the readers check for cancellation between pictures and after each wait, and a reading that comes back cancelled is dropped), and a share whose reading never came back twice opens on the page that asks for the recipe's text or a screenshot instead of being read a third time.

### Movement & Workouts

The Move tab end to end: ``MoveView`` hosts a week-strip workout calendar over per-day plan/log drill-ins, manual logging (full ``WorkoutSheet``, quick-exercise fast path, plan-ahead ``WorkoutPlanSheet``), and the deterministic suggestion engine ``WorkoutPlanningService`` — split recommendation and day plans that advance from the last logged split day, filtered by equipment and injuries, with an optional on-device-AI natural-language adjustment that degrades to the unchanged plan. On a rest day — readiness `"needs rest"`, which marking today unwell on Home forces (spec §6a) — `FernletStore.needsRestToday` turns the whole suggestion surface gentle: the split is not consulted (``WorkoutPlanningService`` hands back its one-line un-guided rest plan), the Suggest sheet offers only the Light chip and says rest instead of an intensity, and the root card's copy (``MoveRestDayCopy``) never pushes. On a travel day (World-Airports-Spec §13; `FernletStore+WorldTravelDay`, the rule in ``WorldTravelDayRule``: a flight's date, and the next day after one in the air between midnight and 5 am in either airport's time) the card's suitcase and line say so, the plan is the fixed Travel-day reset (FernletScoring's `WorkoutPlanner.travelDayPlan`, "Lift instead, lighter" swapping in the light plan), a session on the day is flagged and forgiven, and a planned session not done is left out of the week (``TravelDayWeekProgress``); only a per-day yes/no reaches the planner, kept as day keys in the map's vault. Tier-2 memory (since 2026-11-15) hears of the fortnight's travel days too, through a snapshot the store publishes (`TierTwoTravelHolder`): a `travel_days` note, and the goal gap leaving a travel day with no workout out of its workout rate like a rest day; a travel day's city name (city only, no airport codes, times or coordinates) may enter Tier-2 memory, only while the AI runs on device. A committed day plan flows into the guided runner (``GuidedWorkoutSheet``) — which walks a lifting session block by block: the warm-up stretch flow as timed steps it counts down (after a short get-into-position lead-in) and moves on from by itself, the light activation work, the lifting sets, any cardio, then the cool-down's long holds, with "Skip warm-up" / "Skip cool-down" (the latter still logs); a cardio line it can time runs as countdown segments — an interval's hard and easy parts each with its pace in words and its round, moving on by themselves — and a Mobility day's flow or the rest day's optional gentle stretch as a timed stretch session, logged as cardio or flexibility with the time actually held (``GuidedRunTimedLog``, ``GuidedSegmentWords``; the rest day's stretch is a quiet extra on the Suggest sheet, never today's workout) — and prescribes each lift's weight: ``WorkoutLoadContextBuilder`` reads each lift's logged sessions (the runner's structured results and hand-logged lines, never a guided row's plan text), recent sleep and protein and the last calibration, the domain's load pass turns them into a weight range, a plateau response or a monthly calibration, the 48-hour guard reads yesterday's hard sets (``WorkoutRecentTrainingBuilder``) to move to a split day that spares them or lighten the lifts that repeat them, and the runner's load panel (``GuidedLoadPanel``) preselects the suggested weight so finishing untouched logs "completed as prescribed" and, on a barbell lift, folds away a "Plates" list of each side's plates (``GuidedPlatesDisclosure``) — a heavy main lift's warm-up sets run first as "Warm-up set 1 of 3", skippable together and logged as ramp-ups no estimate reads (``GuidedWarmUpWords``; the synced "Warm-up sets before heavy lifts" switch in Workout setup) — while Edit reps, the optional Easy · Good · Tough tap and the once-in-a-while override question record what differed (``GuidedRunLoadLog`` turns it into `Workout.exerciseResults` and the logged text) — and cues the moments a person cannot watch for (a rest's end, a hold's start and end, a logged set, a new block, the finish) with a haptic and, if switched on, a quiet chime (``GuidedRunCueDirector`` over FernletUI's `FernletFeedback`, with the rules in ``GuidedRunCuePlan`` and the device-local Workout haptics / Workout sounds switches in ``WorkoutCuePreferences``), says those moments aloud when the person turns on Spoken cues (off by default; the words in ``GuidedRunSpokenCue`` — the next exercise and side, a lift's suggested weight and last time, an interval's pace and round, "Rest's over.", the hold's start and end, "Workout done." — spoken only while the app is in front through FernletUI's `FernletSpeaker`, which plays over music without pausing or ducking it and follows the ring/silent switch on every route, headphones included, and goes through the VoiceOver announcer instead while VoiceOver runs, adding only what the runner's own VoiceOver lines do not already say), carrying the rest's or hold's end to a phone in the background as a local notification when notifications are already allowed (armed from the run file by ``GuidedRunIntentCueArmer``, registered at launch, when a Lock Screen tap cold-launches the app before the store loads, worded in the term of address the run saved at its start), and keeping the screen awake while a run is live (Cooking's `keepsScreenAwake`) — whose run state lives on ``FernletStore`` mirrored into the app group so the Lock Screen Live Activity buttons (``WorkoutLiveActivityController``, which — like its cooking counterpart — requests its activity through the shared ``LiveActivityStarter``) advance the same run and move its rest by 15 seconds either way (the runner's own "−15 s" / "+15 s" chips do the same, never under five seconds left or past ten minutes, re-arming the rest-end cue and notification), beside the set's weight, range and last time's numbers, which the Live Activity shows and never edits, and ``GuidedWorkoutAvailability``/``GuidedWorkoutCardState`` reconcile "already logged" across relaunches. A logged lift's sets stay correctable afterwards: the Edit sheet (``EditWorkoutSheet``) opens each structured result — and, on a row logged by hand, each line that reads as sets × reps — in the shared set editor (``ExerciseSetsEditor``), and ``WorkoutSetEditing`` writes a correction back as the record and its readable line together, so the load engine's next prescription reads the corrected set; an Apple Health import stays read-only. The Log sheet's "Log set by set" switch uses the same editor to enter a lift one set at a time (its own reps and weight per set, a typed name allowed), saving the same structured record a guided run saves beside its line; free-text entry is unchanged. Wherever a set's weight is typed — that editor in both sheets, and the runner's Edit reps — saving asks once, and never blocks, when the lift's heaviest set is more than 1.5 times last time's weight or its other sets ("500 lb? Last time was 50." with "Keep 500" and "Fix it"; ``SetWeightCheck``, never twice for the same lift and value). In the runner each finished set keeps the weight it was done at (`GuidedWorkoutRunState.Tracking.doneWeights`, recorded by the Done transition, the Lock Screen's included): changing the weight moves only the sets still to do, the log spells the sets out ("(did 8 @ 100, 8 @ 100, 8 @ 110)"), and the Edit reps sheet opens on that record and still wins over it. A lift with no history starts its picker at the lightest load the location owns. A strength check carries "Not now" (``GuidedStrengthCheckNotNow``): the run moves past the check to the lift's usual working sets, so it is still trained that day, and ``WorkoutCalibrationDeferral`` keeps, on this device only, the moment two weeks on from which a check may be offered again — written too when a run finishes with its test set skipped or when the lift today's plan had turned into a check is logged by hand, read by the planner (``WorkoutLoadContextBuilder``) so a plan built meanwhile holds the normal sets, and cleared by "Delete everything". On an assisted machine (assisted pull-up, assisted dip) the weight is help: the picker's buttons are named "Less help" and "More help". Durable context comes from ``WorkoutSetupSheet`` (split, frequency, experience and, for trained lifters, the opt-in true-max calibration, injuries — a None · Mild · Severe picker per body area beside the free-text note, ``WorkoutInjurySection`` — and the session length with the warm-up and cool-down switches, ``WorkoutSessionSection``, which the Suggest sheet's "How long?" menu can change for one day; its "What kind?" menu, beside it, swaps the plan's next day for a kind of session picked for today only, which the rotation waits for — `WorkoutKindChoice`; its "Pool swim", and a swimmer's pool day in the plan, draw as ``PoolSwimCard``, a card to read at the pool whose "Log this swim" opens the log prefilled as a Pool Swim, with Workout setup's pool length from ``PoolLengthField``) and ``WorkoutLocationSetupView`` with its granular equipment checklist rendered from hand-drawn SVG glyphs (``EquipmentIconLibrary``); ``GoalPresetCards`` surfaces the paired nutrition+training consequences of each goal. ``WorkoutTombstoneStore`` is the small persisted ring that stops a removed workout's in-flight Apple Health copy from resurrecting as an unremovable import. ``WorkoutHealthAccessOffer`` makes onboarding's "Asked the first time you log a workout…" true (2026-09-23): the first workout logged or started (`FernletStore.addWorkout` — every logging route, planned completions and guided finishes included — and `startGuidedRun`, which also starts the Live Activity) asks once for workout access, mirroring Settings' "Give access" (master + workout switches, the prompt, the ledger), and puts the switches back on a decline. It asks at most once per install, never a user who switched Health or workout sharing off in Settings, and never when HealthKit would show no sheet (so an earlier answer is never silently turned back into sharing); the workout is always logged, and every save awaits the ask so it reaches Health only if allowed. Not wired under a test harness. ``ProgressPhotoSection`` gives a sealed, lock-gated, snapshot-redacted body-photo timeline, and ``TrainerExportView`` — reached from the Move tab's header "Share" pill, which replaced "Suggest" (that moved into ``WorkoutPlanSheet``, gated to a new plan for today because the suggestion flow is today-scoped) — builds the fail-closed allowlisted trainer/nutritionist bundle: sensitive categories strictly opt-in, sealed data with no representation in the DTO at all. Behind `settings.coachExchangeEnabled` that screen is also the manual **coach exchange**: ``CoachExportPromptBuilder`` puts the windowed bundle plus a schema preamble on the clipboard, and a plan pasted back through ``CoachPlanPasteSheet`` — that JSON, or one written in ordinary text — is read by ``CoachPlanImporter``, its exercise names matched to the person's own list (``CoachPlanQuestionsCard`` asks about the ones it can't place), its cardio read as activities, and gated by ``CoachPlanReviewView`` — safety-checked against the user's avoid lists, per-exercise strikes, collision choice — before it becomes dated coach-tagged `PlannedWorkout` rows — or, via ``ResolvedCoachPlanEdit``, before it rewrites or removes workouts already on the calendar, targeted by the row ids the export echoes and shown as a before/after summary (an edit can never reach a logged workout, a missing one, or a past day). The plan is unsigned by construction on this path, so the review screen IS the security boundary; the eventual Coach app changes the transport under it, not the gate.

A **coach link** (a plan or a recipe inside an address, FernletCoachLink) is opened by ``CoachLinkReceiver``, behind ``CoachLinksFeature``, which is off in every shipping build; off, and in a decoy, the link isn't read. ``CoachLinkDecision`` asks about each flagged exercise, each day already taken and each workout both sides changed; ``CoachLinkPlanSettler`` carries the answers out on the plan; and ``CoachLinkSaver`` puts it through the same review and import as a pasted plan, writes the receipt last, and can take it all back. ``CoachLinkInbox`` is the device-only file of waiting plans, receipts and switched-off coaches. Fernlet never makes a link. Whose a link is, its signature says: `CoachLinkReceiver.recognised(_:in:)` compares it with the keys in ``CoachBook``, and only a link of a paired coach's that is addressed to this person saves by itself. A link with a coach's new receiving key opens ``CoachLinkNewKeyPage`` instead, and ``CoachLinkNewKey`` saves the key once the six digits the coach tells the person are typed.

**Meeting a coach** near by is behind ``CoachMeetingFeature``, which is off in every shipping build. ``CoachMeetingRadio`` is what the app needs of a radio: a list, a dial, and events in a fixed order. ``ProximityCoachRadio`` is the real one, a guest of the session the coach's device hosts; ``CoachRadioTrail`` turns what can be watched of it into those events, so that a dropped connection is always told before the next one, also when nobody saw the drop. Tests and test scenes use a double with the real coach's rules on the other end.

``CoachMeeting`` is the one object behind the pages. ``CoachMeeting/make(store:radio:now:tickEvery:background:)`` gives none while the feature is off, in a decoy or during a wipe, and a decoy, a wipe or the end of the time iOS gives in the background stops the one there is. It holds one ``CoachMeetingAttempt`` at a time, which feeds the shared rules of the pairing and the hand-over and does what they say; ``CoachMeetingFacts`` turns their stages and the radio's end into a ``CoachMeetingPage``; and ``CoachMeetingArrivals`` keeps what came, as ``CoachMeetingItem`` rows, while the meeting lasts. ``CoachMeetingFiles`` does what the rules want of a file: a video that a plan of this coach names and a clip that a kept copy names go to ``CoachFileVault``, one step after the other and away from the main actor, and a check-in goes out of memory with ``CoachMeeting/giveCheckIn(_:id:)``. The name a device lists itself under only chooses which saved keys are tried. A device that says it is a coach the phone has under another key raises a ``CoachMeetingQuestion``: the new pairing is taken out of the book into memory (``CoachHeldPairing``) until the person says yes, and anything else leaves the coach they have as before.

``CoachMeetView`` draws those pages over the whole screen: it makes the meeting as it opens and ends it as it closes. ``CoachMeetQuestion`` is the next thing that came and needs an answer; it opens the sheet of a coach link, and a sheet that was only closed decides nothing. ``CoachesPage`` is a saved coach's page, or the list of two or more, and ``CoachSettingsRows`` the way in from Settings. `FernletStore.mayShowCoaches` stands before all of them, their rows and what the search of Settings finds: off or in a decoy they don't exist, and the book isn't asked. The passcode's lock closes the private hub and leaves coaches alone. A coach's name goes through ``CoachMeetName`` before it stands in a sentence of Fernlet's.

A **paired coach** is a ``CoachRecord`` in ``CoachBook``, behind ``CoachMeetingFeature``, which is off in every shipping build too: one device-only file, and in ``CoachKeychain`` one synced key for each coach, whose item says nothing about them. A coach is known by key and id, never by name. What they hand over in person is a text link's document without its address; ``CoachLinkReceiver/take(_:kind:id:from:store:isDecoy:)`` puts it through the same decision and saver, under the name this phone has for the coach, and a plan with questions waits in the inbox with its document.

What a coach hands over **as a file** is in ``CoachFiles``: their videos of exercises, and copies of sessions with the clips of the person. ``CoachFileVault`` keeps each file sealed on this phone, a piece at a time, so a transfer goes on where it stopped, also after the app was closed. It is in no iCloud record and no backup. ``CoachPage`` counts the videos, which are watched on the pages of their exercises, and leads to ``CoachCopiesPage`` while there is a copy; ``CoachCopyPage`` plays its clips and shows what to work on and what was measured, each amount in the unit it was written down in. `FernletStore.removeCoach(_:)` takes the coach's files with them, and leaves plans and recipes.

Its pages stand over the root like a shared recipe's review. ``FernletApp`` puts a tapped link in ``CoachLinkRequest`` before any other router looks at it, and `ContentView` opens it once the launch is done and no other sheet or full-screen view is up; while one is up, every other pending sheet waits for it in turn. ``CoachLinkPresenter`` holds what is on screen: one sheet whose content changes as the person goes on (``CoachLinkRefusalView``, ``CoachLinkAgainView``, ``CoachLinkReceivingOffView``, ``CoachLinkPlanReviewView``, ``CoachLinkRecipeReviewView``, ``CoachLinkDecideView``), then one full page (``CoachLinkPlanPage``, ``CoachLinkRecipePage``) with "What you chose" and Undo. A swipe saves nothing, and a lock or a decoy closes everything. The pages name a coach only where something vouches for one; a stranger's name is shown once, in quotes. ``CoachLinkWaitingSlot`` draws the plans put aside at the top of the Move page. ``CoachLinkReceivingRow`` is the switch for one coach, on that coach's page.

Supersets and drop sets in the guided runner (owner's picks, 2026-12-23): the run state keeps each lift's sets together and only its cursor walks by group (`GuidedWorkoutRunState+Supersets.swift`), so the log and an older saved run read as before. A superset goes round by round: a switch with its seconds counting on the next lift's card (``GuidedSwitchCard``), the first lift's rest between rounds, and at least a minute after the last. A drop is a step of its own straight after its set (``GuidedDropCard``: its weight, its reps, "Done drop", "Skip drop"). Both lifts are asked "How was the last rep?" in the rest after the superset, and a superset is one stop on the trail and one exercise in the count. The watch reads the same run, so its screens show the same order.

A guided workout outdoors that this iPhone measures shows its distance and climb on the workout's Live Activity (hike Live Activity step 6, 2027-01-01; `GuidedOutdoorCard.swift`). The numbers are the runner's own distance and the recorder's settled climb, read from memory at every update of the card (`FernletStore.guidedOutdoorNumbers(for:)`) and never written to the run's app-group file, to UserDefaults or to disk; a Lock Screen button's update asks the store for them too. ``GuidedOutdoorCardRule`` says what the card carries and when a new reading alone may redraw it (a shown text changed, at most once every 15 seconds, the walk card's rule), and ``GuidedOutdoorCardPacer`` remembers what was last shown. The numbers go at once when the trace does: a decoy opening or closing, the run given up, delete everything.

Guided cardio carries a heart-rate zone cue (comparison report idea 9, roadmap step 4b): each timed cardio part aims for a zone from the domain's `HeartRateZones` (zone 2 for easy and steady, zone 4 for an interval's hard part; the person's own maximum from Workout setup's "My max heart rate" when set (120–220 bpm, device-local, cleared by Delete everything), else Tanaka's from the age this device has; Karvonen on Apple Health's resting heart rate when there is one). With Workout setup's "Heart rate during workouts" on — the switch that asks Apple Health to let Fernlet read heart rate — and workout sharing allowed, ``GuidedZoneDirector`` starts an iPhone workout session on a cardio part (`HealthKitLiveHeartRateSource` behind the ``LiveHeartRateSource`` seam, heart rate only, its workout discarded so the run's own log stays Health's one workout) and the runner card, the Lock Screen and the expanded Dynamic Island show "118 bpm · aim 110–125" with a calm word (``GuidedZoneReadout``). Without a fresh reading — no switch, no sensor, or nothing for 20 seconds — the cue is the talk test and no number is shown (``GuidedZonePlan``). The opt-in "Zone nudges" (``WorkoutZonePreferences``) add one light tap when the heart rate has drifted out of range for 30 seconds (``GuidedZoneNudgeTracker``). The same session runs on while lifting, where nothing is shown, spoken or published: ``GuidedRunHeartRate`` follows whether the heart rate stays high (the domain's `LiftHeartRateEasing`), and the second time it does, the run offers an easier next set once, in a rest (``GuidedEasingCard``), never in a decoy. What the log keeps of it, the lifts marked `hrHot` and a cardio workout marked `cardioAboveTarget`, stays in this device's health cache (`GuidedRunHeartRateLog.swift`) and only ever holds the next session back. The readings are held in memory only and never logged; a part that held a rate above the person's maximum for 15 seconds leaves one summary in this device's health cache (`LearnedMaxHeartRate`), which raises nothing by itself: the finish screen does (``FernletStore/noteMaxHeartRate(after:now:defaults:)``), in the same step as the card that says so (``GuidedMaxHeartRateCard``), and a maximum the person typed only gets a suggestion. The finish screen then asks one optional question (``GuidedFinishCards``): how cardio alone felt, or how hard any other workout was, 1 to 10. A lift rests as long as the person usually does once three of its last four guided workouts agree (``WorkoutUsualRests``); a rest they or a coach set always wins.

The workout card alerts at a rest's end (roadmap N118): with "Heart rate during workouts" on and workout sharing allowed, ``GuidedRestAlertDirector`` holds the gateway session's keep-awake claim for the length of a guided workout this iPhone carries (never one the Apple Watch carries), which keeps Fernlet running with the phone locked; the claim reads and saves nothing. ``GuidedRunCueDirector``'s own timer, re-armed on every change of the run (so "Start next set" and −15 s / +15 s move it), then posts the alerting Live Activity update at the rest's end, in the banner's own two lines, and the card's title reads "Rest's over" (`ContentState.restIsOver`, optional). The rest-end notification waits four seconds behind as a backstop and is withdrawn once the card has alerted, so the person never gets both; without the session (switch or sharing off, Live Activities off, refused or failed) the notification is the cue, as before.

Today's committed plan has a lifetime of its own (the owner's fixes e4 and e7, 2026-11-10; `FernletStore+GuidedPlanLifetime.swift`). **It follows the space and the limits:** every change to the active space (or what it owns), the limits or the hidden exercises is compared with what the plan was built for (``GuidedPlanBasis``), and the sessions not yet started are built again with the plan's own intensity, "Anything else?" and chosen length (``GuidedPlanMemo``); a session already logged, or running in the guided runner, is left exactly as it is, and the plan pane says "Updated for Home." — with a second sentence when the rebuild replaced the person's own edits or AI adjustment (``GuidedPlanNotice``, ``GuidedPlanNoticeCopy``). So the blue button at another space starts a plan for that space, and the plan pane's context line names the space the plan was built for. The plan editor's own Save, which writes its "Don't suggest" marks with the edit, rebuilds nothing. **It survives iOS closing the app:** the plan, its edits, its approval and its completions are written to ``GuidedPlanFile`` (a ``GuidedPlanRecord``) on every change and read back once per launch, before the guided run is reconciled. The file is this device's alone: its own Application Support folder outside the app group, excluded from backups, complete file protection, never part of the synced snapshot, one day's plan only (a record for another day is deleted when read), and erased by "Delete everything". It is deliberately not sealed under the app lock's content key: the limits and notes it is built from live in the settings, outside the sealed stores, and the Move card must draw it before any private section opens.

Every session of that plan leaves through one finishing pass (the owner's fix s1, 2026-11-10; `WorkoutPlanFinisher` in FernletDomainModel), whichever way it changed: "Adjust with AI" and the plan editor's Save both hand their result to ``WorkoutPlanningService``, which builds the pass's context from the committed plan's own inputs (its intensity, "Anything else?" and chosen length) so the session is eased, trimmed, fitted and noted by the rules it was built with. "Adjust with AI" answers a ``WorkoutAdjustmentOutcome`` (fix s2): when nothing changed — AI off, the model could not answer, the reply asked for nothing new, or it would have left too few lifts — the request stays in the field (``WorkoutAdjustField``), the reason is drawn under it in the pane's notice style and announced through `FernletAnnouncer`. The model call sits behind the service's settable `WorkoutAdjuster` seam, so the whole flow is tested with made-up replies.

A planned workout for today — planned ahead in ``WorkoutPlanSheet``, or put on the calendar by a coach's plan through ``CoachPlanImporter`` — offers "Start" on its row and runs in the same guided runner, as written (``PlannedWorkoutRun``, comparison report idea 17): its lines are read by ``ExerciseLineParser`` into sets × reps, timed holds, timed cardio and mobility, or a step marked done that shows the line; no warm-up or cool-down is added and nothing is filtered (a coach's plan passed its review at import). A weight the line names is preselected as written, and only a catalog lift whose line names none gets the load engine's suggestion. ``PlannedRunLink`` carries the lines as written to the Ready screen and the runner, and the run state carries the plan's id, so a finish — even after a relaunch — logs the run's structured results and completes the planned row exactly as "log it" does.

The progress-photo timeline keeps capture working with no lock at all, so for a user who skipped the onboarding lock step it carries a one-time ``ProgressPhotoLockNudgeCard`` — "Set up lock" (granting `.progressPhotos` and nothing else) or "Not now" — driven by ``DeferredLockSetupNudge``, the first-use prompt `OnboardingDefaults.lockSetupDeferredKey` always promised. ``ProgressPhotoSectionContent`` decides the section's content in one place, so that card rides above the capture control and can never replace it.

Exercise preferences (2026-10-20): in the plan editor (``GuidedWorkoutEditorSheet``) each lift can be swapped from ``ExerciseSwapSheet`` — up to four stand-ins the planner itself would allow at this location with these limits, or any exercise by search — after which its card offers "Always use this instead"; "Don't suggest" marks an exercise for the planner to leave out (``GuidedEditorPreferences`` holds both until Save). Workout setup's "Your exercises" (``WorkoutExercisePreferencesEntry``, ``WorkoutExercisePreferencesSheet``) lists the hidden exercises with "Show again", the saved swaps with "Remove", and the user's own exercises with "Add an exercise": ``CustomExerciseFormSheet`` asks for every field a catalog row carries, so the safety filter and slot eligibility judge a hand-made exercise like a bundled one, and it joins the planner, the AI adjuster's pool and the log sheet's picker. Custom exercises share `settings.customExercises` and its 500 cap with the coach-plan import (`FernletStore+ExercisePreferences.swift`); deleting one never touches a logged workout.

Weights on hand (2026-10-20): the location editor's equipment step ends with "Weights I have" (``WorkoutWeightInventorySection``) for a space with dumbbells, kettlebells or a barbell — dumbbell presets and pairs, kettlebell sizes, a bar with plate pairs, custom weights, in the user's unit. With them set, the planner prescribes only loads the space can make and adds reps before a jump that is too big or missing; the runner's −/+ moves by the loads' common step.

Exercise animations (workout pack build step 3, 2026-12-21): the how-to sheet's demonstration tile plays the owner's approved animations from the workout pack's **baked frames**, and no script runs in the app. The player, painter and tile live in the `FernletExerciseArt` module, shared with the Coach app. The approved motion engine (`WorkoutPack/Engine/movements.js` and `motion-engine.js`) runs on the Mac when the pack is built (`Scripts/workout-pack/convert`); the app bundles the pack as the `Workouts` folder. `ExerciseAnimationMotion` reads one exercise's `Motions-v1/exercise-NNN.json` (checked against the manifest's size and SHA-256 by `WorkoutPackContents.motionData`), decodes every frame into the same `ExerciseAnimationPose` the engine's bridge returned, and plays a progress by blending the two baked frames around it in a straight line, never across a cut, renormalizing direction vectors. `ExerciseAnimationRenderer` frames the camera over the motion's 49 baked framing poses (`t = i / 48`, as the engine's `frameCamera`) and hands the pose to the unchanged Swift painter. A motion the manifest does not vouch for, or one that does not decode, is refused alone (one `exercise.animation.motion.refused` audit line) and its tile stays on the still; the stills are the pack's `Stills-v1/{female,male}` PNGs. `WorkoutPackFormatTests` holds the playback to the engine (run from the repository's JavaScript in the tests) within the bake's 0.5-unit tolerance for all 218, `ExerciseAnimationRendererEquivalenceTests` holds the painter and camera to the reference `renderer.js` byte for byte on the played poses, and `ExerciseAnimationNoNetworkTests` keeps any script runtime out of shipping Swift.

The downloadable workout pack (build step 4, 2026-12-21): the same files are also an Apple-hosted Background Assets pack that iOS fetches with the install (`WorkoutPack/README.md`). ``AppleHostedWorkoutPack`` finds the folder iOS unpacked, and ``FernletApp`` offers it to `WorkoutPack.served` first thing at launch, before anything reads the catalog. `WorkoutPack` then serves the newest valid copy whole, the download or the bundled one, for the whole run; an update that arrives meanwhile waits for the next launch. ``WorkoutPackRequest`` asks for the newest pack when the app comes to the front (2026-12-22), because iOS drops the background download when Background App Refresh is off. A test harness offers and asks for none, so tests run on the bundled copy.

### Silly Stats

Deliberately useless lifetime numbers — cookies per day (on ``SillyFoodCounter``'s cookie table, where an Oreo is half a cookie and anything homemade is a whole one), the weight lifted in grand pianos, the walk to the Moon, the stair machine's Eiffel Towers, sleep in koala days, and how far from home the map has been uncovered (``SillyFurthestFromHome``, worked out in memory from the sealed map and homes, never kept) — in the Stamp book (``StampBookPage``, design `b2-milestones` draft 2: Milestones, the keepsake shelf and the silly stamps and stats on one page, pushed from the Today panel or presented by ``MilestonesView`` and ``SillyStatsView``) and a Home card (``SillyStatsHomeCard``), and in the companion's thought bubble every two or three days. ``SillyStatsTallier`` folds the diary, Apple Health's lifetime steps (`FernletStore.lifetimeHealthSteps(since:now:)`) and the device-local pat count into a ``SillyStatsTally``; ``SillyStatsEngine`` decides what is revealed (0.1% of the very long trips, the first whole unit for the slow stats, anything logged for the rest) and picks each comparison from a ``SillyUnit`` ladder; ``SillyStatsCopy`` writes the words with inflected nouns; ``SillyStatsCompanionPacer`` paces the mentions in device-local defaults; and ``SillyStatsService`` holds it all in memory, because some of it comes from Apple Health and a Health value never reaches synced state. Nothing here is a goal: no rates to beat, streaks, badges, coins or comparisons with friends, and nothing reads calories, body weight, cycle or intimate data, or journal text.

Each stat earns a stamp the first time it appears (Home redesign round, 2026-10-22). ``SillyStampRules`` decides when, from the engine's own reveal: a stamp earned since the stamp book began on this device raises a ``SillyStampBanner`` at the top of the app and a line in the companion's bubble, never a notification, while the book's first check files everything already showing under the day ``SillyStatsTallier/firstRevealDays(_:calendar:)`` replays it to. Stamps only ever add up: one per stat, kept when a stat hides again, never earned twice, and none for streaks, body weight or calories. ``SillyStampStore`` keeps the book (``SillyStampEntry`` rows, append-only and keyed by the frozen stat token, after the milestone ledger) in device-local defaults, because a stamp can be a Health-derived fact; ``SillyStampBookCard`` shows it at the top of the stats page; ``SillyStampCopy`` holds the original names (the Crumb Goblin, the Small Step) and the companion's lines.

### Proximity, Social & Companion Customization

The in-person social layer plus the companion economy that feeds it. The Friends tab (``FriendsView``) is a shared photo album when idle and swaps into ``DisposableCameraView`` — a wind-to-arm "disposable camera" whose viewfinder morphs out of the Dynamic Island — once the mesh commits a session; session end runs a model-state-driven review that keeps or deletes the session's held photos and mints one-sided friends against the trust vault. **The photo review is the first thing shown** (session photos U3, 2026-09-30): ``SessionPhotoReviewCoordinator``, owned by ``FernletStore``, presents it app-wide through ``SessionPhotoReviewOverlayPresenter`` — its own `UIWindow` one level above the main window, so it is above every tab, sheet and alert without dismissing any — as ``SessionPhotoReviewScreen``, whenever the pure ``SessionPhotoReviewGate`` says so: photos outstanding, the session over, the manager's decrypt seam open and reconciled, the scene active and launched, and nothing it must yield to (a duress decoy, a delete-all, First Aid or the stress explainer — owner question Q8 — the camera's own Develop review while the camera is mounted, or an answer still in flight). It never answers on its own: "Not now" hides it until the next background-to-active edge or the ``PendingPhotoReviewCard`` on the Friends album, and every hide that is not an answer leaves the sealed pending index byte-identical. Its answer copies kept photos to the wall, exports to Photos only afterwards and only over what landed, answers that session's keep-as-friend candidates once (a prompt already up is withdrawn unanswered), and stays up with an inline failure rather than looping. While photos wait — and while an answer or a leave it started is running — it blocks discovery through the run policy's `sessionPhotoReviewBlocksDiscovery` input, so no second session forms and a given-up held mesh (which it leaves at present) is never resumed; the resume offer card is withheld meanwhile. The store's funnel decides the radios over a sample taken after the routed gate's pass, because an unlock's pass can itself make the review outstanding. No answer is ever stranded: a failed Photos export's alert is waited for only while the review showing it is up (``PhotoSaveFailureAcknowledgement``, opened and closed with each review; the camera's lives on the coordinator), and only the overlay's own answer disables its buttons. ``SessionPhotoReviewTriggers`` is ContentView's modifier that feeds it the scene, the scene phase, the launch and the root sheet. A session that ended with no photos asks "Keep as friends?" through ``KeepFriendsPromptHost``, ContentView's root modifier (owner, 2026-10-24: wherever the person is, Home included, once per session end), never over a root presentation or a full-screen cover and never in a decoy. Around the live session sit the ceremony and safety surfaces: QR identity verification (``VerifyQRDisplaySheet``), the one shared gatekeeper confirmation ``JoinPromptSheet`` behind both mesh admission requests and Group Activity join requests, session-scoped vanishing chat (``SessionChatPanel``, 13+ gated), Group Activities hosting and joining (``ActivitiesView``), the Friends & Blocks roster with block/report/remove and both live-presence and dead-drop "away" hearts (``FriendListView``, ``AwayHeartsCopy``), and the App-Store-compliance safety-reporting flow. ``ConnectionInspector`` records per-session proximity diagnostics, and `ProximityHostAdapter` is the one seam bridging `ProximityKit`'s host abstraction onto ``FernletStore``, stating too the platform facts ProximityKit leaves to its host (plan step A0.6): the device's own name as the name an unnamed device goes by, a fresh `NIRangingSession` for each connection, and the proximity root, `Application Support/Fernlet` in production. The companion economy runs from the ``CreationStudioView`` pixel editor (over ``ZoomablePixelCanvas``, which owns every touch that starts on it, laid out by ``CreationStudioLayout`` so the drawing screen does not scroll; unlisted-first saves, name moderation) through ``WardrobeView`` into the post-session ``FriendShopView`` window, with ``ClothingShareCodec`` sanitizing the catalog wire format in both directions and ``ItemTextureRenderer`` as the single rasterization path; a refused listing (flagged name, shop cap, store ban) surfaces the shared ``ShopAlert`` cases from both the studio and the wardrobe, worded per ``ShopAlertContext``. ``CompanionView`` is the app-wide vector-drawn creature; its emotions (owner decision 2026-09-24) are presentation-only and deliberately never persisted — Home derives one through `FernletStore+CompanionEmotion.swift` and the pure `CompanionEmotionEngine`, ``CompanionExpression`` resolves it (with the state and the settled pose) into eyes, mouth, blush and brows, ``CompanionEmotionMotif`` adds one small vector motif, the old stress/calm accents are now the `frazzled`/`calm` emotions, ``CompanionFeelingsSettingsCard`` holds the device-local cue switch and bedtime (``CompanionEmotionPreferences``), and the widget snapshot carries a widget-safe emotion timeline; ``PetInteractionGovernor`` paces tap-to-pet anti-compulsively, and ``MilestonesView`` shows append-only, grow-only care counts whose coin gifts fund the shop. Behind the surfaces, the radios' decisions are VALUES rather than view code: ``ProximityRunPolicy`` maps the app's lifecycle facts to what each radio must do, ``ProximityRunTransition`` turns two verdicts into an ordered action list, ``ProximitySessionPoller`` decides the one session timer, and — network migration P8 item 4 — ``MeshContinuationCoordinator`` is that same shape for the background continuation claim: six states × eight events → the next state, the `ProximityContinuationState` the run policy is fed, and the task completion the system is owed **exactly once per entry into `running`** (`completion != nil ⟺ (from == .running && next != .running)`) — which is once per delivered task under the one identifier item 6 registers, and never once per session — with ``MeshContinuationProgress`` ratcheting the monotonic progress fraction iOS requires to keep the task alive and ``MeshContinuationCopy`` holding the task card's two localizable sentences. None of the three new values registers, submits, drives or completes anything: the `BGContinuedProcessingTask` itself, and the manager facts it needs, are later items' work. Item 7 adds the fourth and the only one the person meets: ``MeshContinuationCardPresentation`` turns that claim into the Friends tab's card — a pure table over the state AND the frozen token that named its last move, because `completed` is the terminal after any session end and would otherwise erase a refusal nobody was shown — with ``MeshContinuationCardKind`` as its frozen token and ``MeshContinuationCard`` as the copy (three headlines; a present-tense sentence while that session is still on screen, folding to one shared past-tense sentence once it has ended), read off `FernletStore`'s observed `meshContinuationState` / `meshContinuationLastAudit` projection (which item 6 will set — through `MeshContinuationCardPresentation.projectedAudit(previous:outcome:)`, the rule that keeps an ending alive across the claim's own session end rather than letting the `completed` token erase it — and which nothing persists). ``MeshContinuationSlotDecision`` is the precedence over the Friends tab's one banner slot, which P7's ``SessionResumeCopy`` card shares: the live claim outranks it, the ended one yields to it. Item 5 then gives that claim its driver and its two edges: ``MeshContinuationDriver`` holds the claim and, on exactly the moves item 4's table makes, speaks ProximityKit's new `beginBackgroundContinuation()` / `endBackgroundContinuation()` pair — the first shipping raiser the mesh session machine's background and foreground events ever had, and therefore the first time `continuingInBackground` is a state the product can be in. That state is a **deliberate disagreement** with the routed access gate: a mesh carried on in the background custodies routed ciphertext and judges no heart, while the gate's own foreground leg is pushed separately by the run policy from `ScenePhase`, so neither leg reads the other and only both together open the heart stage. The driver holds no timer and no task handle — an ending of nothing raises nothing, an unclaimed delivery is adopted, ended at once and presents nothing. The `begin` raise needs **both** a task in hand and a dark scene: a continued-processing task is delivered while the app is normally still on screen, so raising at the delivery would close the heart stage while the person is using Fernlet, and the driver therefore raises at the delivery only when the scene is already dark and otherwise on `sceneDidGoDark()`, with `end` fired only for a delivery that raised one. Item 6 is the wiring that finally makes the claim move on its own: ``MeshContinuationTaskHost`` owns the driver and the `BGContinuedProcessingTask` — registering `MBO.Fernlet.mesh-continuation.<meshID>` when a mesh starts, submitting with `.fail` on the entry into `requested`, installing the expiration handler, and completing the task exactly once through the probe's idiom — while speaking to `BackgroundTasks` only through ``BackgroundContinuationScheduling`` and ``ContinuationTaskHandle``, because `BGTaskScheduler` refuses a continued-processing submission on a Simulator and the five acts would otherwise have no tier-1 coverage at all. It lives in its own file rather than inside the driver so the driver stays provably free of the framework, the scheduler, the store and the clock. It **keeps the tunnel** — no radio verb, no teardown, no gate — and reaches the radios the one way P8 allows: `FernletStore.setMeshContinuation(state:lastAudit:)` assigns the projection and re-runs the policy, which is the store's sixth own edge and the line that finally makes `runProximityPolicy`'s `continuation:` a fact rather than a literal. Its progress bar rides ``ProximitySessionPoller``'s existing tick, never a second clock — and so does the news that a session ended in the BACKGROUND, because a dark scene's body is not re-evaluated and the view's mesh observer may never fire. It holds the one decided-once foreground fact so the driver's raise can wait for the scene, and every refusal it meets — a registration the system refused, a ninth identifier, a missing identifier, the per-session submission cap — MOVES the claim to `refused` rather than returning silently, because a claim resting on `requested` shows the person no card while the truth is that the session lasts only while Fernlet is on screen.

**Location on the map** (World build step 5c, owner's option A, 2026-10-24): the map intro (``WorldLocationIntro``, `b1-loc-intro`) shows once before iOS asks (``WorldLocationIntroPresenter``), and iOS's prompt starts on Precise. Settings has a Home map page (``HomeMapSettingsView``: location and the opt-in background mapping, uncovering, saving routes, the routes and pins stored, and the deletes). Private's fourth tab, Places (``WorldPlacesPage``), is "Where you've been", sealed under the hub key: the stops the map notes (``WorldPlacesKeeper``: a place lookup on the device at the moment of a stop, ``WorldPlaceLooking``, kept only for food and drink, gyms, parks, beaches and campgrounds, never medical, legal or therapy places; low-power visits matched against places already known; walks and runs) and Places you return to, a visit count each. Runs on a saved route record and save their line like walks (``WorldWalkRecorder``). A solo photo keeps where it was taken unless a refused place is there, and shown photos with a place sit on the map (``WorldPhotoMarkerView``, ``WorldPhotoPlaceFeed``). The first time Home appears, the companion says "Tap me to say hi!" once (``WorldCompanionHint``, ``WorldHintRing``).

**Sprout on every panel** (Game feel item 1, approved 2026-12-02): the companion stands on each panel's title plate beside the ✕ (``WorldPlateSprout``, drawn by ``WorldPlateSprite`` at the map's size) and on the title line of the everyday logging sheets (``WorldSheetSprout``, through FernletUI's sheet header). It reacts to what happens on the panel (``WorldPlateReaction``: it eats when a meal lands, stretches when Move opens, dozes on the Sleep sheet, writes while the journal is typed in, sips water and hops for other saves) with faces painted over the app's painter (``WorldPlatePainter``, ``WorldPlateFace``), and says one short line in the map's bubble under the plate (``WorldPlateLines``; when it speaks is ``WorldPlateVoice``). The plate notices most moments by watching the day (``WorldPlateDaySnapshot``); a screen reports the rest with ``WorldPlateMoments/post(_:)``. A touch anywhere fades the line (``WorldPlateTouchWatch``). Private pages get Sprout with no line; First aid, the lock and the other serious sheets get none.

**The disposable camera on your own** (World build, owner 2026-10-24): opened with no session it shoots into ``SoloCameraRoll`` — ten photos a local day (``SoloCameraRules``), each sealed at once into the device-only `SoloCameraPhotoStore` (PrivateMediaStore) and held until the companion falls asleep — and the Friends album shows them through ``SoloAlbumModel``: a "Tonight" tile while photos are held, then "Just you" sets among the hangouts, opened in ``SoloPhotoFeedView`` over the same album post parts (``AlbumPostPager``) the hangouts use. A decoy session keeps and shows none of it.

**The Album** (World Review Batch 4, `b4-mem-*`, owner 2026-10-24): the Friends tab is named Album (its item-bar slot still answers to "Friends" for Voice Control; every token — `WorldPanel.friends`, `FernletTab.social`, `screen.friends` — is unchanged) and its page is only the album, the same in a session. The friend controls moved out: Home's blue button leads with "Start a hangout with Sam" (owner's form answer 33: the person sees a session as a hangout, and every word says so — the green button's card, Hangout info, End hangout? — while types and identifiers keep the session's names) when the presence radio hears a kept friend, and ends every usual card with "Friends nearby"; both open ``FriendsNearbyPage``, a page of the Album's own stack that starts no radio of its own (discovery runs only where `ProximityRunPolicy` lets it, in the foreground), where each nearby phone is a ``NearbyPersonCard`` drawn as the approved card for who it is (``FriendsNearbyKind``: a friend, someone in an open hangout, or a phone that isn't a friend's; read only from what discovery already exposes). Friends nearby is for people who are already friends: someone new is met only by tapping phones on Home (World Friends spec §1.1, 2026-10-31), so "Make a friend" (`b4-mem-blue-new`) is retired and nothing on Home or the blue button says someone new is nearby. A closed hangout advertises nothing about itself, so friends in one show exactly as friends each nearby: one marker each, no line saying they're together, no join row; only an open hangout shows "Join Sam's hangout". Privacy & Data's first switch, "Connect by tapping phones" (`FernletSettings.allowConnectByTapping`, on by default), turns the tap off; Nearby friends and codes still work without it. A hangout started there closes the Album back to Home, where ``WorldSessionButton`` holds it; for the hour after it, the same corner is ``WorldShopButton`` (Friend shops). The Keep as friends? sheet can say "met by tapping phones" under a name (`KeepFriendsPromptSheet`'s `metByTapping`). Friends & Blocks is pushed from Settings' new Friends group.

### Cycle, Journal & Private Data

The sealed/private surface: everything the app promises stays encrypted, device-local, or behind the app lock. **A passcode is optional** (period-data design 2026-09-30, the owner's option B): one hub content key exists per install either way, and without a passcode the Private tab still opens only by a deliberate tap on an unlock screen with exactly one button — friction, not security. ``PrivateHubOpenCoordinator`` is the app's side of that button: it opens the device-custody key, and before any fresh key is minted it checks for entries no key on this iPhone can open (a new iPhone from a device backup, an erased one), names them on a card, and removes exactly those only on the user's "Remove them and open Private". The launch wiring hands the sealed backups the Private tab's own key (never the journal section's, which was nil on the Cycle section in both modes) and routes an app-lock reset into ``FernletStore``'s reset funnel, which moves the Sealed backup work epoch (a suspended v2 pass fails its next gate), clears the backup bookkeeping (the three divergence latches, and every v2 payload's restore marker, accepted head and observed foreign head, with every pending Privacy & Data backup choice made over them) and holds ambient restores — and every re-upload of a backup that was on at the reset, so its pre-reset cloud copy stays as it was — for the device owner (``SealedBackupRestoreHold``) until Privacy & Data's owner-checked "Restore" releases it; each backup's uploads then stay held until its own restore has landed (every restore is a merge, so it always can, whatever this iPhone wrote since the reset), and a hold that keeps no enabled backup's copy is released as soon as the owner enters Privacy & Data. **Every Sealed backup — period, intimate logs and journal — runs on the Sealed backup v2 engine** (``SealedBackupV2Engine``; journal and intimacy Sealed backup v2 design 2026-09-30, building on period design unit 5): ONE engine, owned by ``SealedBackupCoordinator`` and so by ``FernletStore``, runs every pass of every v2 payload on one serial worker, each payload reached through a small adapter over its own gated store (``SealedBackupV2Adapter``; period: ``CycleRecordBackupAdapter``; intimate logs, since unit B2: ``IntimacyBackupAdapter``, over the app's ONE intimacy funnel — `ContentView`'s, handed over at launch wiring before the bookkeeping is seeded, so every write any surface makes marks the upload owed through the funnel's mutation hook, and the intimate-log marker seeds once from that funnel's latch; every decrypt of an intimacy backup chunk runs inside the funnel's own gate, so hidden, under 16 or in duress the engine fetches, decrypts and writes nothing, and Privacy & Data's ``SealedBackupV2StatusRows`` — derived by ``SealedBackupV2RowState`` — name nothing; journal, since unit B3: ``JournalBackupAdapter`` over the sealed journal store — its snapshot is the sealed entries some day still references, so an orphan row is never exported; a day row that will not decode names its day and every sealed entry on that day is kept (nothing heals such a row, so it never stops the backup), and only while the day store cannot account for every row (read-only recovery, a failed fetch, a row with no date key: `FernletRepository.loadAllDaysWithUnreadable()`) does the snapshot fail with nothing written instead of calling every entry on an unread day an orphan; each chunk is read under the hub key OR the journal device key read without minting (``SealedDeviceKeyRead``), so an entry written from Home and not folded yet is backed up as it is; its restore merge keeps every entry that opens here and adds a backup entry whose words differ beside it as its own entry — recognising the other iPhone's copy of an entry it already holds (the same words and creation stamp), so "Restore it here" on both iPhones settles at both versions — then rebuilds the day skeletons, writing only a day that lacks one and staying unresolved when a write fails; `JournalSealingCoordinator`'s writes mark the upload owed through `JournalSealingContext.sealedJournalStoreDidChange()`; its seam is shut only by a duress session, during which Privacy & Data shows no journal row). A pass checks its gates first and **again after every await and immediately before every decrypt and local write**: not wiping and the work epoch unchanged, no duress session, the surface visible, the Private tab's hub key live, iCloud sync and that backup on (the in-memory preferences; a switch being turned off counts as off), and the sealed store attached. The restore is an id-keyed MERGE that runs while this install's restore is unresolved (a persisted marker in ``SealedBackupBookkeeping`` that never resolves because sync or the backup is off, seeded once from its legacy latch — unresolved instead while the owner hold still keeps that backup's pre-reset copy) and never while an app-lock reset waits for the owner — the Retry included. With no escrow key the restore still reads whether a set exists (nothing is opened): none means nothing to wait for, so the restore resolves and the export may mint the first key; a set waits for the synced key; a set that authenticates but that only a newer Fernlet can read (its envelope, or a record such as an unknown feeling tag) is named as needing a newer Fernlet — not retried in this process, never called damaged; and Privacy & Data offers the confirmed "Start a new backup" for a restore that can never open its set, and "Restore it here" or "Replace" for one refused as older than a set this iPhone has seen. The export runs only behind restore-first (E1), a writer-first compare-and-swap against the set in iCloud (E2: this install's own set — its writer tag, or for a v1 set its AAD-bound signing key — up to the highest generation this install recorded, its accepted SET (generation and salt, never a writer and number alone), or exactly the set the user chose to replace; an own set numbered above anything this install recorded — an iPhone put back from an older device backup of itself — reopens the restore, which merges it before anything is exported; "Start a new backup" writes only over a set this iPhone cannot open; anything else is held and named "saved from another iPhone", with "Restore it here" and "Replace", and persisted as an observation), every chunk decrypted and sealed IN MEMORY before the first save (E3), and a commit that records its in-flight generation, writes the suffix chunks under names scoped to their own set (`…chunk.<i>.<set>`, ``SealedBackupV2Envelope``) and then the head — the one commit point — inside a background-task assertion, then verifies the head and every suffix chunk of its set and prunes only the sets at or below the head it read (never the set the current head names), so a concurrent export's chunks survive while its head lands. An interrupted export therefore never damages the previous backup, and two iPhones can never interleave chunks. The generation is computed above everything this install has seen and recorded only on a verified commit. "Delete everything", the app-lock reset, turning a backup off and "Stop syncing and delete iCloud data" all stop the worker before they touch the cloud or the stores — the commit re-checks before EVERY save that no wipe or reset ran and that sync and the backup are still on, and the turn-off and the cloud delete wait for it — so no set is ever written after its cloud copy was deleted, and a CloudKit call such a stop cancels records no failure. A hub session settles every v2 payload once, on whichever Private section opens first (Worry Box included), with a 15-minute backoff after a failure; explicit choices in Privacy & Data are in-memory intents the next hub settle carries out. Every cycle-record, intimate-log and journal change moves the host's mutation epoch and marks the upload owed through its funnel's or the sealing coordinator's hook. The Privacy & Data delete-all sheet says, while any Sealed backup is on, that Sealed backups in iCloud are deleted for every iPhone that uses them. ``PrivateHubView`` (wrapped in the app-lock gate) pages between the Journal, the merged Cycle page, and Worry Box, with the Cycle page conditional on the store's derived visibility — it exists while either the period or the intimacy half is visible, each half gates itself independently inside ``CycleTrackerView``, and the clamped selection can never land on a hidden page. The journal and cycle pages draw their month grids from one shared ``MonthCalendarCard`` — canonical day keys, paging chevrons, weekday row — and fill it with their own per-feature cells; the cycle calendar layers period flow tints and a distinct intimacy marker in one grid, and day taps open the combined ``CycleDayDetailView``. **Every cycle entry is saved in Fernlet, whatever the Health switches say** (the cutover, design unit 4; owner report 2026-09-29): each is ONE sealed `CycleRecord` — clinical fields, note and symptoms together — sealed at once while the Private tab is open, or held in the pending buffer until it next opens (nothing is dropped), and only THEN copied to Apple Health, while the user's cycle sharing is on. ``LogPeriodSheet`` therefore never refuses for sharing: it says up front, while sharing is off, that the entry saves privately and is not copied; it maps the store's outcome to one honest sentence pinned above its Save bar (held until Private opens, the Health copy failed, an edit removed Fernlet's older Health copy); and an edit updates the record in place under the same id. ``CycleTrackerView`` runs drain → legacy import → load after every unlock (the import moves the pre-cutover sealed notes and Fernlet's own Health samples into records, idempotently, and names any note this iPhone cannot open on a card), reads Apple Health only while the cycle capability is on, and no longer asks for Health access itself (owner question Q4). ``CycleDayDetailView`` shows "Your entry" (Fernlet's records), Fernlet's own Health copies with no record here — with "Keep in Fernlet" and "Delete from Apple Health" when that is all the day holds — and other apps' samples read-only by source; its Delete removes Fernlet's rows first and says so when Apple Health still holds a copy. "Delete everything" stops the import's writers in its first leg and marks both import halves done, and its confirmation names the whole "cycle history" (every field, not only the notes), which for a user who never shared with Apple Health is the only copy. Free-text narratives are sealed into the `Private*` stores under the hub content key while the Private tab is open (by passcode or by tap) or a device-bound Keychain fallback while it is closed, every fallback row folded under the hub key the next time the tab opens — ``JournalSealingCoordinator`` enforces that plaintext never reaches the synced snapshot blob, and ``WorryBoxService`` is its deliberately simpler, never-synced sibling. Core Memory rides that same blob, so a journal entry never lands there as words (owner decision 2026-09-23): `FernletStore` mints an emotion-only memory — the entry's feeling token, no text — and may then upgrade it with an on-device summary through ``JournalMemorySummarizing`` (production: ``OnDeviceJournalMemorySummarizer``), re-checked against the full entry before it is written; the Settings Core memory page builds the emotion-only sentence at render time. ``SealedBackupCrypto``, ``SealedBackupService``, and ``SealedBackupCoordinator`` add the opt-in AES-GCM sealed CloudKit backup with escrow-key reconciliation and fail-closed, merge-only restores. The escrow key every backup is sealed under is ``SealedBackupEscrowKey``'s, kept in iCloud Keychain beside the device identity's rows at content-addressed accounts: ProximityKit's identity carries it as its provisioning participant, and every identity the app builds goes through one factory, `IdentityService.fernletApp(keychainService:)` (``FernletStore``'s `makeProximityIdentity()` answers it for the proximity managers), so whichever identity provisions first adopts the escrow already present, promotes a pre-migration build's synced key-agreement key into its escrow slot before the mint overwrites that row, or leaves the escrow to be minted, device-only, when a backup is first enabled. The app reaches it through the identity: the escrow public key, the sealed-backup key derivations and candidates, the sealing mint, the open path's load, the launch reconcile and the conflict adoption. Its payloads are period, journal and intimacy data; the fourth, `sensitiveNotes` — the Tier-2 behavioral memories — is RETIRED (owner decision 2026-09-23: "Tier 2 sensitive notes shouldn't be backed up to iCloud at all"): it has no switch, is never sealed or restored, and the launch pass deletes any copy an earlier build left in iCloud, quietly and idempotently. The coordinator's host seam no longer exposes Tier-2 at all; those records live only in the device-local, backup-excluded `TierTwoMemoryStore`. ``FirstAidView`` offers slow breathing, grounding, the Worry Box, and a crisis-support row whose number comes from ``CrisisResources``, keyed on the device's **region** rather than its language — a German speaker in the US must still see 988, and an American in Spain must see 024 — and read at render time, not cached, so someone who travels or changes their region setting sees the line that works where they are now. Every listed line was verified against the operator's own publication and is staffed around the clock, and every line but Mexico's is free by its operator's own word, so each line's sentence promises only what its operator publishes (Mexico's Línea de la Vida page does not say "free", so its sentence does not); an unlisted region deliberately gets supportive copy and **no button at all**, because a dialable-looking number that does not connect in that country is the worst thing this screen could do to someone in crisis. (This page described a *static 988 row* until 2026-08-20, which stopped being true when the region table landed — putting 988 back in the view would ship a dead call to every user outside the US and Canada.) ``StressService`` computes the opt-in body-signals estimate into a device-local sidecar it scrubs the moment consent lapses. ``AgeAssuranceStore`` walls intimacy tracking (16+) and mesh chat (13+) behind DeclaredAgeRange verdicts, stored device-locally and failing closed on anything undetermined.

### Onboarding, Settings & Shared UI

The app's front door and its conscience: first-run onboarding, the Settings hub with its privacy and data controls, and the reusable sheets those surfaces share. ``OnboardingCoordinatorModel`` drives the eight-step, strictly-forward flow, (never over a finished setup: `complete()` writes nothing when the store already says finished, and over an existing passcode the flow skips its lock step and offers "Continue to Fernlet", which writes only the completion bit), accumulating every choice as draft state and committing it to ``FernletStore`` in a single `complete()` call — except the lock step (recorded immediately) and the storage step, which probes the iCloud account through ``ExistingCloudDataDetecting`` so a returning user is steered toward "Restore from iCloud". The personal-details step runs the one unprompted age-range request, and for a user the 16+ intimacy gate admits it is followed by ``OnboardingIntimacyChoiceScreen`` — keep intimacy tracking (the default) or turn it off — as a second page of that same step rather than a ninth one (and swapped in, not presented, because it appears the moment the system age sheet returns), so under-16 and undetermined users never see it and their setting is never written. The goal step has a second page as well (level, interests and constraints, reached by the goal cards' Continue), so those three are never passed unseen under the cards; the flow opens on Sprout's hello, then "Make Sprout yours". The answer is draft state like the rest and lands through `FernletStore.setIntimacyTrackingVisible(_:)`, the setter the Settings toggle drives, so it is the Settings setting and a hide, never a delete. ``SettingsSheet`` is a searchable hub navigating over ``SettingsRoute`` with ``SettingsSearchIndex`` as its hand-written catalog; since the 2026-08-21 redesign (SETT-14/29) it is four groups — Your day, Data & sources, Privacy & data, Friends & private — (since `b4-mem-settings-friends` five: Your day, Friends, Data & sources, Privacy & data, Private) whose row sub-labels double as the search breadcrumbs, with a DEBUG-only Advanced section holding the Connection log. The friend toggles live on ``NearbyFriendsSettingsView`` (dependency-ordered, one footnote per toggle), the period/intimacy visibility gates on ``PeriodSensitiveSettingsView``, the quick-log tile order in ``QuickLogShortcutsEditor`` (one reorderable list; the stored array is never visibility-filtered), and ``HealthAccessSettingsView`` is the single Health surface — a master switch plus one state-and-action card per capability, so two pages can no longer disagree about whether a kind is shared. A card's switch is also a WRITE gate (2026-09-23): with it, or the master, off, the HealthKit gateway writes nothing to Apple Health, so a feature that asks in context goes through ``HealthAccessGrant``, which opens the kind's switch the way "Give access" does and closes it again on a declined prompt. The period sheet and the Cycle page no longer ask (owner question Q4, default since the cycle cutover): cycle sharing is turned on here only, and `HealthAccessGrant.requestInContext` is kept so reinstating the ask is one call. ``PrivacyDataSettingsView`` is the privacy control room — entered through a fresh Face ID / iPhone passcode check with or without a Fernlet passcode (period-data design Q5) — protection first (the moss-outlined photo-protection card), then backups and export, with the page's only two terracotta actions grouped under Delete at the bottom. When this iPhone signs in to a different iCloud account (state-map risks `persistence-icloud-reload#2` and `own-photo-backup#2`, owner picks 2026-12-01), the page asks rather than moving data between accounts: ``ICloudAccountSwitchSyncNote`` sits under "Sync to iCloud" while the store loaded local-only for the choice ("Sync to this account" / "Keep on this iPhone only"), and ``OwnPhotoAccountSwitchPrompt`` sits under the photo backup's switch while its uploads are held (``OwnPhotoAccountBinding``; "Back up" / "Turn off", which deletes nothing in either account). The Sealed backup v2 passes wait for the same sync choice and then reset — never delete — the bookkeeping kept under the old account. The connective tissue is the nothing-destructive-happens-silently invariant: every data-destroying action routes through ``DestructiveConfirmation``; delete-everything itself presents ``DeleteEverythingSheet`` — a typed-gate sheet whose confirm word is a localized matching input (``DeleteConfirmationWord``: the UI compares the localized word, the CloudKit service keeps its frozen English token) and whose this-deletes / kept-on-purpose lists must stay reconciled with the wipe funnel that ``DeleteAllDataConfirmation`` records; ``DeletingEverythingOverlay`` blocks interaction for the duration of a wipe. Both Settings entry points drive that wipe through their own instance of the shared ``DeleteEverythingFlow`` — one copy of the busy/success/failure state and its outcome alerts, deliberately per-screen so each screen's overlay, button disabling, and dismissal guards key off the wipe it actually started. The Debug tab carries two DEBUG-only cryptographic surfaces, kept side by side rather than folded together because their promises differ: ``CryptoFormatCensus`` counts stored blobs by their format MARKER BYTES only — nothing decrypts, nothing fetches a key, nothing is written or persisted — while the ``Phase3GateReadoutView`` pushed beside it folds six gate rows over the three completion latches that remain (media at-rest, own-photo key, sealed-photo backup), can fetch and decrypt the three sealed-photo iCloud manifests on request, and can fund a media at-rest conversion pass through `performPass()` (which never touches that surface's latch, because the latch IS the gate). Three of its six rows — sealed columns, app-lock content-key wrap, heart-drop sidecars — are census-only since Phase 3 deleted the legacy readers they gated: they license no deletion any more and instead report how many stored rows this build can no longer open. The page moves NO latch in either direction; the fifth control that used to clear the sealed-column latch to arm a keyed pass went with `ColumnCrypto`'s legacy read rung, along with the migrator that pass would have run, so nothing here can write a bit a later launch would read as one a shipped pass earned. Both are absent from Release by a file-scope `#if DEBUG`, so a Release caller fails to build rather than failing review; the readout persists nothing (``Phase3ReadoutSession`` is in-memory process state, cleared on a duress engage) and refuses to render at all under a duress session. The `Demo` build configuration (App Review only) adds one more front door: Welcome's "Look around with sample data" starts `ReviewDemo` — sample data, a pretend friend and a fixed passcode, with iCloud and Apple Health held off — and Settings' Demo section leaves it through the same delete-everything funnel; every demo file is `#if FERNLET_DEMO`, so normal builds carry none of it and its types are not linked here.

### Downloaded Maps & the Watch's Topographic Map

Detailed maps come from one host, `maps.fernlet.com`, and only after the person chose **Download maps** (``MapsChoice``; the words are ``MapsCopy``). ``MapStoreKeeper`` decides which World regions and land files are wanted (home, a hotel, trips, flights, a drive), and its ``MapStoreTopoKeeper`` does the same for the Apple Watch's topographic squares. The two keepers are the only code that makes a ``MapStoreClient``: it fetches same-size encrypted files through a private-tab session, refuses redirects, and is paced by ``MapStorePace``. The key and the list of files come through Apple (``MapEditionSource``: ``AppleHostedMapEdition``, ``AppleHostedTopoEdition``), never from the host. What arrived is kept by ``MapStoreShelf``, out of backups and never synced. `Docs/No-Tracking-Wall.md` has the host's row and what it does not promise; `NoTrackingBoundaryTests` and `WatchTopoWallTests` hold the code to it.

**The watch's topographic map** (watch plan step 10c) is behind ``WatchTopoFeature``, on in shipping builds since 2027-01-01. Where it is on, the squares are asked for only with Download maps on, the Fernlet watch app on a paired watch and no decoy. When the watch asks for its map, ``WatchTopoAnswerer`` has ``WatchTopoCutter`` cut the ground round the place from the squares on the iPhone and sends it over the watch link; the watch draws it and never asks a host for anything. **Settings › Home map › Offline maps** (``OfflineMapsPage``, words in ``OfflineMapsCopy``) holds the Download maps switch, the trail maps that came by themselves, each place the person added (``OfflinePlace`` in an ``OfflinePlaceBook``: at most 40, on this iPhone only, deleted with the maps) with its size or what its download is doing (``OfflinePlaceStatus``, ``OfflineRun``), the room the maps take, and the deletes. ``OfflinePlaceRules`` holds the sums: which squares a place needs, what each weighs, and what a delete may take without touching a square another place, a home or a trip still needs. In a decoy the page shows the switch alone.

**Add a place** (``OfflineAddPlacePage``, its state in ``OfflineAddPlaceModel``; the owner's three picks, 2027-01-01) is the page's last row: a search field, a pin in the middle of Apple's muted map without Fernlet's fog (``AppleWidePinMap``, on this screen only), and a sheet that says what the place would bring (``OfflineAddStage``). The search goes to Apple Maps through one seam, ``WorldPlaceSearching`` (Apple's side is ``ApplePlaceSearch``), only when the person taps Search, with the words they typed and the area on screen; typing alone sends nothing and the screen never reads location. What a place would bring is read from the edition already on the iPhone, and the map host is asked for nothing until Download. Item 8 of the Apple Maps row in `Docs/No-Tracking-Wall.md` has all of it.

## Topics

### App Shell & Core State

- ``FernletStore``
- ``FernletApp``
- ``ContentView``
- ``FernletStoreLoader``
- ``ProximityLiveActivityReaper``
- ``LaunchPreparationService``
- ``CompanionThoughtPrompt``
- ``BackupExclusionLaunchGate``
- ``FernletPriorUseMarker``
- ``FernletSheet``
- ``FernletTab``
- ``TabReselectAction``
- ``TabReselectModifier``
- ``TabReselectDraftModifier``
- ``TabDraftRegistry``
- ``TabDraftLease``
- ``FernletNotificationDelegate``
- ``PendingIntentSheet``
- ``WidgetSnapshotMirror``
- ``PendingWidgetActionQueue``
- ``WorldWidgetMapWriter``
- ``WorldWidgetMapFile``
- ``WorldWidgetMapCanvas``
- ``WorldWidgetMonoCanvas``
- ``WorldWidgetMonoInk``
- ``MapClearRing``
- ``HealthSyncCoordinator``
- ``HealthAccessGrant``
- ``WorkoutHealthAccessOffer``
- ``WorkoutHealthAccessOutcome``
- ``CoreDataHealthKitCacheCleaner``
- ``FileDeviceHealthResidueStore``
- ``InMemoryDeviceHealthResidueStore``
- ``RetiredDaySummaryFile``
- ``DayReviewLine``
- ``UserDefaultsAICallQuotaStore``
- ``FileAIAuditLogStore``
- ``FernletAIComposition``
- ``AIStatusPresentation``
- ``HomeView``
- ``AmbientCardsView``
- ``LookingBackCard``
- ``LookBackPage``
- ``LookBackWindow``
- ``GentleOfferEngine``
- ``UITestSupport``

### Food & Nutrition

- ``FoodView``
- ``FoodRoute``
- ``MealSheet``
- ``MealResolutionService``
- ``MealBuilder``
- ``MealReviewRecipeOffer``
- ``FoundationDishDecompositionModel``
- ``MealDecompositionResolver``
- ``DishTemplateLexicon``
- ``FoodCaptureRouter``
- ``MealPhotoRecognizer``
- ``MealPhotoBinder``
- ``MealPhotoDraft``
- ``MealPhotoReviewSheet``
- ``MealReviewSheet``
- ``RecipeSheet``
- ``RecipeDetailView``
- ``RecipeBookSheet``
- ``SharedRecipeReviewSheet``
- ``SharedRecipeReviewGate``
- ``SharedRecipeReviewQueue``
- ``SharedRecipeResume``
- ``SharedRecipesWaitingRow``
- ``ProductLookupRun``
- ``SharedRecipeReader``
- ``RecipePartsReviewFlow``
- ``RecipePartsReviewModel``
- ``RecipePartsScreen``
- ``RecipePartCard``
- ``RecipePartsStopHereAlert``
- ``LinkedRecipeSave``
- ``RecipePartsDraft``
- ``RecipePartsEditor``
- ``RecipePartEditorCard``
- ``RecipePartEditorActions``
- ``RecipeIngredientRows``
- ``RecipeStepEditorCard``
- ``RecipeEditorActionLabel``
- ``RecipeEditorInputs``
- ``RecipePartsLayout``
- ``RecipePartHeader``
- ``RecipePartsIngredientList``
- ``RecipePartsStepList``
- ``BarcodeScanView``
- ``BarcodeNotFoundView``
- ``BarcodeServingStepView``
- ``HowMuchSheet``
- ``HowMuchQuestion``
- ``AmountRow``
- ``AmountText``
- ``RecipeAmountSheet``
- ``PlannedMealLogButton``
- ``MealPickAmount``
- ``MealAmountCard``
- ``MealAmountBasis``
- ``MealAmountCorrection``
- ``OpenFoodFactsLookupCard``
- ``OpenFoodFactsClient``
- ``OpenFoodFactsProductParser``
- ``OpenFoodFactsBarcode``
- ``NutritionLabelCameraSheet``
- ``NutritionTargetsEditor``
- ``BrandedCatalogResourceLoader``
- ``AppleHostedFoodPack``
- ``FoodProductWebImporter``
- ``FoodProductWebSearch``
- ``RecipeShareCodec``
- ``RecipeShareText``
- ``RecipeShareTextItemSource``
- ``RecipeMessagesCardOffer``
- ``ShoppingListBuilderView``
- ``WeeklyMealPlannerView``
- ``IngredientSubstitutionSheet``
- ``CookingModeView``
- ``CookingRunOwnership``
- ``CookingTimerCueScheduler``
- ``CookingTimerCuePlan``
- ``CookingLiveActivityController``
- ``RecentBites``
- ``MealPhotoPresence``

### Movement & Workouts

- ``MoveView``
- ``WorkoutSuggestionSheet``
- ``GuidedWorkoutAvailability``
- ``GuidedWorkoutCardState``
- ``MoveRestDayCopy``
- ``GuidedWorkoutSheet``
- ``GuidedWorkoutEditorSheet``
- ``GuidedPlanFile``
- ``GuidedPlanRecord``
- ``GuidedPlanBasis``
- ``GuidedPlanNotice``
- ``GuidedPlanNoticeCopy``
- ``GuidedPlanMemo``
- ``GuidedPlanDiskState``
- ``GuidedLoadPanel``
- ``GuidedRunLoadLog``
- ``GuidedRunCuePlan``
- ``GuidedRunCueDirector``
- ``GuidedRunIntentCueArmer``
- ``GuidedRestEndCard``
- ``GuidedRestAlertPlan``
- ``GuidedRestAlertDirector``
- ``RestAlertSessionSource``
- ``GuidedRunSpokenCue``
- ``GuidedRunTimedLog``
- ``GuidedSegmentWords``
- ``GuidedReadyIntro``
- ``GuidedBlockSkip``
- ``PlannedWorkoutRun``
- ``PlannedRunLink``
- ``GuidedWarmUpWords``
- ``GuidedPlanRow``
- ``GuidedWarmUpPlanRow``
- ``WarmUpSetsToggle``
- ``GuidedPlateText``
- ``GuidedPlatesDisclosure``
- ``WorkoutCuePreferences``
- ``WorkoutZonePreferences``
- ``WorkoutCalibrationDeferral``
- ``GuidedStrengthCheckNotNow``
- ``GuidedZonePlan``
- ``GuidedZoneNudgeTracker``
- ``GuidedZoneDirector``
- ``GuidedRunHeartRate``
- ``GuidedEasing``
- ``GuidedEasingCard``
- ``GuidedFinishCards``
- ``LastRepQuestion``
- ``LastRepCard``
- ``GuidedLastRepCard``
- ``GuidedFinishLastRepCard``
- ``GuidedLastRepLine``
- ``LastRepWords``
- ``CardioLadderHistory``
- ``GuidedMaxHeartRateCard``
- ``GuidedCardioFeelCard``
- ``GuidedEffortCard``
- ``LearnedMaxHeartRateLine``
- ``MaxHeartRateNotice``
- ``WorkoutUsualRests``
- ``GuidedUsualRestLine``
- ``WorkoutHealthWrites``
- ``GuidedZoneReadout``
- ``GuidedHeartRateQuestion``
- ``LiveHeartRateSource``
- ``WorkoutCueSettingsSection``
- ``WorkoutLoadContextBuilder``
- ``WorkoutRecentTrainingBuilder``
- ``WorkoutSetEditing``
- ``ExerciseSetsDraft``
- ``SetWeightCheck``
- ``SetWeightQuestion``
- ``ExerciseSetsEditor``
- ``WorkoutSheet``
- ``WorkoutPlanSheet``
- ``WorkoutSetupSheet``
- ``WorkoutInjurySection``
- ``WorkoutInjuryDraft``
- ``WorkoutSessionSection``
- ``WorkoutExercisePreferencesEntry``
- ``WorkoutExercisePreferencesSheet``
- ``CustomExerciseFormSheet``
- ``ExerciseSwapSheet``
- ``GuidedEditorPreferences``
- ``WorkoutLocationSetupView``
- ``WorkoutWeightInventorySection``
- ``WeightInventoryText``
- ``ActivityPickerSection``
- ``WorkoutPlanningService``
- ``WorkoutPlanningContext``
- ``WorkoutAdjustmentOutcome``
- ``WorkoutAdjustField``
- ``WorkoutLiveActivityController``
- ``LiveActivityStarter``
- ``WalkLiveActivityController``
- ``WalkActivitySink``
- ``SystemWalkActivitySink``
- ``GuidedOutdoorCardRule``
- ``GuidedOutdoorCardPacer``
- ``WorkoutTombstoneStore``
- ``GuidedRunDuration``
- ``WeeklyTotalsView``
- ``WeeklyTrainingSummaryBuilder``
- ``ProgressPhotoSection``
- ``ProgressPhotoSectionContent``
- ``ProgressPhotoLockNudgeCard``
- ``DeferredLockSetupNudge``
- ``ProgressPhotoDetailView``
- ``TrainerExportBundle``
- ``TrainerExportOptions``
- ``TrainerExportWindow``
- ``TrainerExportView``
- ``ExerciseLineParser``
- ``CoachExportPromptBuilder``
- ``CoachPlanImporter``
- ``CoachPlanImportReview``
- ``ResolvedCoachPlanEdit``
- ``CoachPlanImportResult``
- ``CoachPlanCollisionPolicy``
- ``CoachPlanImportFailure``
- ``CoachPlanPasteSheet``
- ``CoachPlanReviewView``
- ``CoachPlanQuestionsCard``
- ``GoalPresetCards``
- ``EquipmentIconLibrary``

### Proximity, Social & Companion Customization

- ``FriendsView``
- ``FriendsRoute``
- ``FriendsNearbyPage``
- ``NearbyPersonCard``
- ``FriendsNearbyKind``
- ``WorldShopButton``
- ``SessionPhotoReviewCoordinator``
- ``SessionPhotoReviewGate``
- ``SessionPhotoReviewHost``
- ``SessionPhotoReviewTriggers``
- ``SessionPhotoReviewPresenting``
- ``SessionPhotoReviewOverlayPresenter``
- ``SessionPhotoReviewScreen``
- ``PendingPhotoReviewCard``
- ``WindowSceneReader``
- ``WindowSceneReportingView``
- ``PhotoSaveFailureAcknowledgement``
- ``DisposableCameraView``
- ``DisposableCameraButtons``
- ``SoloCameraRoll``
- ``SoloCameraRules``
- ``SoloAlbumModel``
- ``SoloPhotoFeedView``
- ``WorldLocationIntro``
- ``WorldLocationIntroPresenter``
- ``HomeMapSettingsView``
- ``WorldPlacesPage``
- ``WorldPlacesKeeper``
- ``WorldPlaceLooking``
- ``WorldPhotoMarkerView``
- ``WorldPhotoPlaceFeed``
- ``WorldCompanionHint``
- ``WorldPlateSprout``
- ``WorldPlateSprite``
- ``WorldSheetSprout``
- ``WorldPlateReaction``
- ``WorldPlatePainter``
- ``WorldPlateLines``
- ``WorldPlateVoice``
- ``WorldPlateMoments``
- ``WorldHintRing``
- ``WorldCompanionNow``
- ``WorldCompanionNight``
- ``WorldItemBox``
- ``CustomizePreviewSection``
- ``CustomizeNightNote``
- ``StudioPixelPreview``
- ``StudioCanvasImage``
- ``AlbumPostPager``
- ``CameraCaptureController``
- ``IslandViewfinderMetrics``
- ``ConnectionInspector``
- ``ProximityRunPolicy``
- ``ProximityRunTransition``
- ``HouseholdCatchUp``
- ``HouseholdCatchUpRadioing``
- ``HouseholdSeat``
- ``CookingScreenClaim``
- ``ProximitySessionPoller``
- ``SessionResumeCopy``
- ``MeshContinuationCoordinator``
- ``MeshContinuationProgress``
- ``MeshContinuationCopy``
- ``MeshContinuationCardPresentation``
- ``MeshContinuationCardKind``
- ``MeshContinuationCard``
- ``MeshContinuationDriver``
- ``MeshContinuationEndReason``
- ``MeshContinuationAdoption``
- ``MeshContinuationSlotDecision``
- ``MeshContinuationTaskHost``
- ``BackgroundContinuationScheduling``
- ``ContinuationTaskHandle``
- ``ContinuationTaskRequest``
- ``SystemContinuationScheduler``
- ``SystemContinuationTaskHandle``
- ``FriendListView``
- ``SendGoodVibesLabel``
- ``AwayHeartsCopy``
- ``ActivitiesView``
- ``JoinPromptSheet``
- ``SessionChatPanel``
- ``VerifyQRDisplaySheet``
- ``ProximityRecipeShareSheet``
- ``ProximityRecipeShareDraft``
- ``RecipeShareElsewhereCard``
- ``ComposedRecipeCard``
- ``RecipeMessageComposer``
- ``FinishedWorkoutShareSheet``
- ``PlannedWorkoutShareSheet``
- ``WorkoutNearbyShareSheet``
- ``ProximityWorkoutShareDraft``
- ``WorkoutShareReviewHost``
- ``RecipeMessagesSendOutcome``
- ``RecipeShareConfirmation``
- ``RecipeShareOutcomeLatch``
- ``RecipeShareConfirmationPanel``
- ``RecipeShareRadioCustody``
- ``RecipeShareRadioHandBack``
- ``ProximityRecipeShareReviewSheet``
- ``ClothingShareCodec``
- ``FriendShopView``
- ``CreationStudioView``
- ``CreationStudioLayout``
- ``WardrobeView``
- ``ShopAlert``
- ``ShopAlertContext``
- ``ZoomablePixelCanvas``
- ``ItemTextureRenderer``
- ``CompanionView``
- ``CompanionExpression``
- ``CompanionEmotionMotif``
- ``CompanionFeelingsSettingsCard``
- ``CompanionEmotionPreferences``
- ``PetInteractionGovernor``
- ``MilestonesView``
- ``StampBookPage``
- ``StampBookKeepsakesCard``
- ``StampBookShelfSlot``
- ``StampBookDisc``
- ``StampBookArt``
- ``StampBookCopy``
- ``StampBookTitle``

### Silly Stats

- ``SillyStatKind``
- ``SillyStatsTally``
- ``SillySignatureDish``
- ``SillyUnit``
- ``SillyComparison``
- ``SillyStatsEngine``
- ``SillyFoodRule``
- ``SillyCookieRule``
- ``SillyFoodCounter``
- ``SillyStatsTallier``
- ``SillyStatText``
- ``SillyStatsCopy``
- ``SillyStatsCompanionPacer``
- ``SillyStatsService``
- ``SillyStatsView``
- ``SillyStatsList``
- ``SillyStatCard``
- ``SillyCookieTableDisclosure``
- ``SillyPizzaPie``
- ``SillyStatsHomeCard``
- ``SillyStampEntry``
- ``SillyStampRules``
- ``SillyStampStore``
- ``SillyStampCopy``
- ``SillyStampBadge``
- ``SillyStampBookCard``
- ``SillyStampCell``
- ``SillyStampBanner``

### Companion Background Refresh

- ``CompanionRefresh``
- ``CompanionRefreshRequest``
- ``CompanionRefreshTaskHandle``
- ``CompanionRefreshScheduling``
- ``SystemCompanionRefreshTaskHandle``
- ``SystemCompanionRefreshScheduler``
- ``CompanionRefreshCoordinator``
- ``CompanionRefreshStep``
- ``CompanionRefreshOutcome``
- ``CompanionRefreshRun``
- ``CompanionRefreshSteps``
- ``CompanionRefreshPipeline``
- ``CompanionRefreshWiring``
- ``WidgetSnapshotPublication``

### Cycle, Journal & Private Data

- ``PrivateHubView``
- ``PrivateHubOpenCoordinator``
- ``SealedPriorEntryStore``
- ``SealedBackupRestoreHold``
- ``SealedBackupV2Engine``
- ``SealedBackupV2Adapter``
- ``CycleRecordBackupAdapter``
- ``IntimacyBackupAdapter``
- ``JournalBackupAdapter``
- ``JournalBackupSeamClosedError``
- ``SealedDeviceKeyRead``
- ``SealedBackupBookkeeping``
- ``OwnPhotoAccountBinding``
- ``SealedBackupAcceptedHead``
- ``SealedBackupHeadStamp``
- ``SealedBackupV2Envelope``
- ``SealedBackupV2EnvelopeHeader``
- ``SealedBackupV2Format``
- ``SealedBackupV2FormatError``
- ``SealedBackupWriterTag``
- ``SealedBackupSetTag``
- ``SealedBackupTrigger``
- ``SealedBackupV2Status``
- ``SealedBackupV2Phases``
- ``SealedBackupV2GateFailure``
- ``SealedBackupV2PassReport``
- ``SealedBackupChunkPage``
- ``SealedBackupMergeResult``
- ``SealedBackupBackgroundTaskAsserting``
- ``SealedBackupUIKitBackgroundTasks``
- ``PeriodBackupExportState``
- ``SealedBackupV2RowState``
- ``SealedBackupV2RowChoice``
- ``SealedBackupV2StatusRows``
- ``SealedBackupV2RowCopy``
- ``JournalSealingCoordinator``
- ``JournalSealingContext``
- ``JournalMemorySummarizing``
- ``OnDeviceJournalMemorySummarizer``
- ``WorryBoxService``
- ``SealedBackupCoordinator``
- ``SealedBackupService``
- ``SealedBackupCrypto``
- ``SealedBackupEscrowKey``
- ``SealedBackupContext``
- ``SealedBackupRestoreOutcome``
- ``StressService``
- ``StressScoringContextProviding``
- ``AgeAssuranceStore``
- ``AgeAssuranceRequest``
- ``AgeGateNotice``
- ``CycleTrackerView``
- ``CycleDayDetailView``
- ``LogPeriodSheet``
- ``LogIntimacySheet``
- ``JournalView``
- ``FirstAidView``
- ``CrisisResources``
- ``CrisisResource``
- ``CrisisSupportCard``

### Onboarding, Settings & Shared UI

- ``OnboardingCoordinatorModel``
- ``OnboardingLaunchGate``
- ``SettingsDefaultsKeeper``
- ``OnboardingExistingSetupScreen``
- ``OnboardingCoordinator``
- ``ExistingCloudDataDetecting``
- ``OnboardingStorageChoiceView``
- ``OnboardingLockSetupView``
- ``OnboardingIntimacyChoiceScreen``
- ``SettingsSheet``
- ``SettingsRoute``
- ``SettingsSearchIndex``
- ``NearbyFriendsSettingsView``
- ``PeriodSensitiveSettingsView``
- ``QuickLogShortcutsEditor``
- ``HealthAccessSettingsView``
- ``PrivacyDataSettingsView``
- ``ICloudAccountSwitchSyncNote``
- ``OwnPhotoAccountSwitchPrompt``
- ``AppLockSettingsView``
- ``DestructiveConfirmation``
- ``DeleteAllDataConfirmation``
- ``DeleteEverythingSheet``
- ``DeleteConfirmationWord``
- ``DeleteEverythingFlow``
- ``DeletingEverythingOverlay``
- ``FernletDataExport``
- ``PrivacyPolicyView``
- ``AcknowledgmentsView``
- ``AppleWeatherAttribution``
- ``PhotoCaptureControl``
- ``MonthCalendarCard``

### Downloaded Maps & the Watch's Topographic Map

- ``MapsChoice``
- ``MapsCopy``
- ``MapStoreKeeper``
- ``MapStoreTopoKeeper``
- ``MapStoreClient``
- ``MapStorePace``
- ``MapStoreShelf``
- ``MapEditionSource``
- ``AppleHostedMapEdition``
- ``AppleHostedTopoEdition``
- ``WatchTopoFeature``
- ``WatchTopoAnswerer``
- ``WatchTopoCutter``
- ``OfflineMapsPage``
- ``OfflineMapsCopy``
- ``OfflinePlace``
- ``OfflinePlaceBook``
- ``OfflinePlaceStatus``
- ``OfflineRun``
- ``OfflinePlaceRules``
- ``OfflineAddPlacePage``
- ``OfflineAddPlaceModel``
- ``OfflineAddStage``
- ``OfflineAddSearch``
- ``WorldPlaceSearching``
- ``WorldPlaceSearchHit``
- ``ApplePlaceSearch``
- ``AppleWidePinMap``
