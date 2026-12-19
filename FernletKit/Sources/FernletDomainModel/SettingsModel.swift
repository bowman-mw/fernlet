// SettingsModel.swift
// Split out of Models.swift (SPM carve-up §5c). App settings serialization aggregate.

import Foundation

/// The whole synced app-settings aggregate: targets, sensitive-surface gates, closet state,
/// proximity consents, and workout configuration.
///
/// A top-level field of the synced snapshot blob, which makes its serialization the module's most
/// defended surface: scalar enums decode freeze-and-park (``EnumDecodeCompat``), enum arrays split
/// into known cases plus parked token side channels, and every top-level key this build does NOT
/// know is parked verbatim in `parkedUnknownKeys` and re-emitted on encode — so an older device can
/// never strip a newer build's settings. The sensitive-visibility keys
/// (`periodTrackingVisible`/`intimacyTrackingVisible` + the `didMigratePeriodVisibility` marker)
/// deliberately run their one-time pin OUTSIDE `init(from:)`, in
/// `reconcilingSensitiveVisibility(deviceLocal:)`, gated on a device-local
/// ``SensitiveVisibilityResolution`` a pre-gate peer can never rewrite. The custom `encode(to:)`
/// mirrors the synthesized shape exactly, plus the parked keys at top level.
public nonisolated struct FernletSettings: Codable {
    public var bottleOz: Int = 24
    public var hydrationTarget: Int = 4
    public var showDeveloperNotes = false
    public var connectionInspectorMode: ConnectionInspectorMode = .live {
        didSet { unknownConnectionInspectorModeToken = nil }
    }
    /// Raw `connectionInspectorMode` token from a NEWER build, parked instead of thrown on (which
    /// would latch this device into decode-failure recovery) and re-encoded so a save here can't
    /// strip it from the synced blob. A build that knows it re-adopts it on decode; an explicit
    /// local mode change clears it (`didSet`) so the last editor wins. Same contract for every
    /// `unknown…Token` scalar side channel below and across the domain models (`EnumDecodeCompat`).
    public var unknownConnectionInspectorModeToken: String? = nil
    public var companionAppearance: CompanionAppearance = .standard
    /// Which owned item is equipped in each slot, keyed by `ItemSlot.rawValue`. A slot absent from the
    /// map (or pointing at a deleted item) renders nothing. The items themselves live in their own
    /// per-row store (`CustomItemService`), not here — only this tiny render-state map stays in settings.
    public var equippedItemIDsBySlot: [String: UUID] = [:]
    /// When each closet piece was last put on, keyed by the item's `UUID.uuidString` or a starter piece's
    /// `"starter.<name>"` key: what the Wardrobe's "Worn lately" sort reads (game feel item 4, 2026-12-02).
    /// Kept here, NOT on `CustomizationItem`, because a listed item travels whole to friends' phones in the
    /// shop catalogue and a worn date there would tell them when it was last worn. Newest-wins per key on a
    /// sync (`DiaryStore.applyDiarySlice`); pruned when an item is deleted.
    public var lastWornAtByItemID: [String: Date] = [:]
    /// This device's anonymous, stable designer id, stamped onto every item the user designs. Generated
    /// lazily on first use (see `DiaryStore.localDesignerID`). Not derived from any identity material.
    public var localDesignerID: UUID? = nil
    /// Every designer id this user has used across their OWN devices — this device's `localDesignerID` plus
    /// any seen in a synced settings blob. `isSelfDesigned` checks membership here rather than equality to
    /// the single, last-writer-wins-synced `localDesignerID`, so an item designed on any of the user's
    /// devices stays "self-made". Union-merged on apply (`DiaryStore.applyDiarySlice`) so it only ever grows
    /// and a remote sync can't clobber an id, which is what fixes the cross-device provenance corruption.
    public var ownedDesignerIDs: Set<UUID> = []
    /// Locally-learned `designerID → display name` map, populated when connecting with friends in person
    /// (Increment 3). Lets the closet resolve "designed by <friend>" without the item ever carrying a name.
    public var knownDesignerNames: [String: String] = [:]
    public var selectedGoal: GoalType = .wellness {
        didSet { unknownSelectedGoalToken = nil }
    }
    /// Unknown `selectedGoal` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownSelectedGoalToken: String? = nil
    /// Per-day sickness flags keyed by `yyyy-MM-dd`. Keyed by date so past-day scoring uses the
    /// flag that was set for *that* day, and "today" naturally resets when the date rolls over.
    public var sickDays: [String: Bool] = [:]
    /// Per-day dismissal of the "Today's intent" home prompt, keyed by `yyyy-MM-dd`.
    public var intentDismissedDays: [String: Bool] = [:]
    /// Per-nutrient cooldown end dates for the preventive-care micronutrient nudge (2-week suppress).
    public var nutrientBubbleDismissedUntil: [String: Date] = [:]
    public var aiStatus: AIStatus = .off {
        didSet { unknownAIStatusToken = nil }
    }
    /// Unknown `aiStatus` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownAIStatusToken: String? = nil
    /// The user may ask to use the web-nutrition lane, but the lane is still closed until an
    /// informed, affirmative consent decision is recorded. Keeping the request and consent
    /// separate prevents a legacy Settings toggle from becoming retroactive consent.
    public var webNutritionLookupEnabled: Bool = false
    public var webNutritionLookupConsent: WebNutritionLookupConsent = .undecided {
        didSet { unknownWebNutritionLookupConsentToken = nil }
    }
    /// Future consent tokens must not turn into permission on an older build. Park and re-emit
    /// them while treating the lane as closed until a build that understands the token can decide.
    public var unknownWebNutritionLookupConsentToken: String? = nil

    /// The sole permit for the packaged-food web lane. This is intentionally fail-closed for an
    /// absent, rejected, revoked, or future-build consent token.
    public var allowsWebNutritionLookup: Bool {
        webNutritionLookupEnabled && webNutritionLookupConsent == .accepted && aiStatus != .off
    }

    /// A first-use prompt is appropriate only before a decision, or after the user explicitly
    /// re-requests the feature in Settings. A decline/revocation stays quiet and local by default.
    public var shouldOfferWebNutritionLookupConsent: Bool {
        guard aiStatus != .off else { return false }
        return webNutritionLookupConsent == .undecided || webNutritionLookupEnabled
    }
    /// Opt-in: weather-aware gentle recovery prompts (requests coarse location only when enabled).
    public var weatherPromptsEnabled: Bool = false
    public var showCalories: Bool = false
    public var hasCompletedOnboarding: Bool = false
    /// Whether the cycle surfaces are visible at all. `nil` means "not chosen", which shows them
    /// whatever `userProfile.sex` says (owner, 2026-12-18; see `isPeriodTrackingVisible`); a non-nil
    /// value is the person's own Settings choice. Hiding is a HARD gate, not cosmetic: while hidden Fernlet
    /// performs no cycle decrypt and no cycle HealthKit read (see `PeriodTrackerStore.isVisible` and
    /// `allowedHealthCapabilities`). Contrast `hidePredictions`/`hideFertileWindow`, which are
    /// cosmetic sub-options that still read the data. Hidden NEVER deletes — the sealed rows survive
    /// and re-appear if un-hidden.
    public var periodTrackingVisible: Bool? = nil
    /// One-time marker for the period-visibility gate: `true` means "a build really DETERMINED the
    /// visibility state this blob carries". It is minted only at a real determination — the one-time
    /// pin/derivation in `reconcilingSensitiveVisibility`, onboarding completion (on a build
    /// that has the gate, "not chosen" is a current answer), or an explicit Settings toggle — and NEVER as
    /// a passive default: the memberwise default is `false`, so the synthesized missing-record database
    /// a fresh install starts from (while it waits for its first CloudKit pull) cannot masquerade as an
    /// already-migrated blob, mark the device "resolved" with pristine values, or write a blob other
    /// devices would trust. A settings blob that predates the gate also decodes this as `false` (key
    /// absent) — the signal that pins `periodTrackingVisible = true` once so an existing cycle-tracking
    /// user keeps the feature on every build, including older ones that still hide it by `sex`. Unlike the widget markers, the
    /// pin is NOT applied in `init(from:)`: a pre-gate peer that re-encodes the synced blob DROPS this key,
    /// which would make the pin re-fire and re-open a deliberately hidden surface. The pin/derivation runs
    /// in `reconcilingSensitiveVisibility`, gated on a device-local marker a pre-gate peer can never
    /// rewrite; this field's decoded value is that reconciliation's determined-vs-undetermined discriminator.
    public var didMigratePeriodVisibility: Bool = false
    /// Whether intimate-activity logging is visible. Default ON so this preserves today's behavior
    /// exactly, and so the flag only deviates from its default in the benign direction (turned OFF) —
    /// a default-OFF flag reading `true` would positively signal "this user tracks intimacy" to
    /// anyone reading the synced blob. Still subordinate to the age check
    /// (`isIntimateLoggingAllowed`, backed by `AgeGate.intimacy` — 16+), which is a separate
    /// concern: age says "may not", this says
    /// "does not want to". Hiding is a hard gate on the same terms as `periodTrackingVisible`.
    public var intimacyTrackingVisible: Bool = true
    public var hidePredictions: Bool = false
    public var hideFertileWindow: Bool = false
    /// Opt-in: let medium/high-confidence cycle-phase trends gently soften scoring (default off; only takes
    /// effect once 3+ cycles are logged). See `PeriodContextBridge` / `adjustedForPeriod`.
    public var periodAwareScoringEnabled: Bool = false
    /// Whether the one-time period-context primer (explaining cycle awareness + the opt-in) has been shown.
    public var periodContextPrimerSeen: Bool = false
    /// Opt-in "Body signals": gently compare HRV/resting-heart-rate with the user's own baseline for a
    /// small wellness reflection + capped score nudge. Default off. Only this flag syncs — the stress
    /// baselines/EWMA state stay in a device-local sidecar (see `StressService`), never in any synced store.
    public var stressAwarenessEnabled: Bool = false
    /// Home's gentle reminders (G8, 2026-11-15): the forgotten-good-things and seasonal-rhythm cards, the
    /// forgotten-favourite meal chips and the forgotten-workout nudge, under one switch in Settings ›
    /// Your day › Reminders. Default ON; a record from before the key decodes ON.
    public var gentleRemindersEnabled: Bool = true
    public var userProfile: UserNutritionProfile = UserNutritionProfile()
    public var nutritionPreferences: UserNutritionPreferences = UserNutritionPreferences()
    /// User-set macro *target* overrides. `nil` means "derive from goal, profile, activity and eating
    /// pattern" (the default and today's only behavior); a non-nil value pins that one target and the
    /// rest of the plan re-solves around it. Only calories, protein and fat are pinnable — carbs is
    /// always the residual (`NutritionTargetCalculator`), so pinning any of these three rebalances carbs
    /// for free and the four numbers agree with the calorie total in the normal case (see the carbs floor
    /// in `NutritionTargetCalculator` for the high-protein/fat exception). These are last-writer-
    /// wins scalars in the synced settings blob, exactly like `showCalories`.
    public var calorieTargetOverride: Int? = nil
    public var proteinTargetOverride: Int? = nil
    public var fatTargetOverride: Int? = nil

    /// True when the user has pinned any macro target — the point past which a goal's nutrition summary
    /// no longer fully describes the plan in effect (the override wins). Computed, not stored.
    public var hasAnyNutritionOverride: Bool {
        calorieTargetOverride != nil || proteinTargetOverride != nil || fatTargetOverride != nil
    }
    /// The Weight Management calorie deficit the user chose, in whole percent below estimated
    /// maintenance. Owner decision 2026-09-24: "do 10% as a baseline, users can change this as
    /// afterwards".
    ///
    /// `nil` means Fernlet's default (``NutritionTargetCalculator/defaultWeightManagementDeficitPercent``,
    /// 10%). Every blob written before the setting existed decodes that way, and choosing the default
    /// again stores `nil` (``setWeightManagementDeficitPercent(_:)``), so a non-nil value means the
    /// user customized it. Read it through ``NutritionTargetCalculator/weightManagementDeficitPercent(for:)``,
    /// which enforces the 0–20% range and 5% step; the 1,200/1,500 kcal and resting-rate floors apply
    /// whatever it says, and a pinned `calorieTargetOverride` outranks it. A last-writer-wins scalar in
    /// the synced settings blob, like the macro overrides: a number the user chose, not Health data.
    public var weightManagementDeficitPercent: Int? = nil

    /// Records the user's deficit choice: normalized into the choosable range and step, and stored as
    /// `nil` when it equals the default, so the default can move with the app while a custom choice stays.
    public mutating func setWeightManagementDeficitPercent(_ percent: Int) {
        let normalized = NutritionTargetCalculator.normalizedWeightManagementDeficitPercent(percent)
        weightManagementDeficitPercent =
            normalized == NutritionTargetCalculator.defaultWeightManagementDeficitPercent ? nil : normalized
    }
    public var quickLogItems: [FernletShortcut] = FernletShortcut.defaultQuickLog
    /// Raw `quickLogItems` tokens this build's `FernletShortcut` doesn't know — shortcuts added by a
    /// NEWER build on another device. Parked here (and re-encoded) instead of thrown on, so a newer
    /// device's settings can't latch this one into decode-failure recovery, and instead of dropped,
    /// so a save on this device can't strip them from the synced blob. A build that knows a parked
    /// token re-adopts it into the typed array on decode (see `splitRawTokens`).
    public var unknownQuickLogTokens: [String] = []
    public var homeWidgets: [HomeWidget] = HomeWidget.defaultWidgets
    /// Unknown `homeWidgets` tokens from newer builds; same contract as `unknownQuickLogTokens`.
    public var unknownHomeWidgetTokens: [String] = []
    /// One-time migration marker for the Milestones/First-aid home widgets. Milestones and First aid used
    /// to be fixed, always-visible home elements; they became configurable `HomeWidget`s. Fresh installs
    /// start `true` (they already get both via `defaultWidgets`). Legacy settings decode this as `false`
    /// (the key is absent), which triggers a one-time append of `.milestones`/`.firstAid` in `init(from:)`
    /// so existing users don't silently lose them, then flips to `true` so it runs at most once.
    public var didMigrateMilestonesFirstAidWidgets: Bool = true
    /// One-time marker for the "Recent bites" meal-photo home widget (#11), mirroring
    /// `didMigrateMilestonesFirstAidWidgets`. Fresh installs start `true` (they already get it via
    /// `defaultWidgets`); a settings blob written before the widget existed decodes this as `false` and
    /// triggers a one-time append of `.mealPhotos` so an existing user sees it, then flips to `true`.
    public var didMigrateMealPhotosWidget: Bool = true
    /// One-time marker for the "Silly stats" home widget, mirroring `didMigrateMealPhotosWidget`:
    /// fresh installs start `true` (they get it via `defaultWidgets`); a blob written before the widget
    /// existed decodes `false`, appends `.sillyStats` once so an existing user sees it, then flips.
    public var didMigrateSillyStatsWidget: Bool = true
    public var personalCareTasks: [PersonalCareTask] = PersonalCareTask.defaultTasks
    public var proximityDisplayName: String = ""
    public var showProximityDebugTools: Bool = false
    public var allowNearbyRecipeShares: Bool = true
    /// Whether a recipe the person shares carries their notes (and, for a recipe they made, its steps'
    /// words), by every route: nearby, Messages and text. Settings › Sharing (World `b3-sharing-settings`;
    /// owner, 2026-10-24: moved off the share sheet). On by default, as the sheet's switch was.
    public var recipeShareIncludesNotes: Bool = true
    /// Whether a recipe shared nearby carries its picture, when it has one (the only route that can).
    /// Settings › Sharing, beside ``recipeShareIncludesNotes``; on by default, as before.
    public var recipeShareIncludesPicture: Bool = true
    /// Whether sharing a finished workout includes the weights lifted: the share sheet's switch, which
    /// stays how the person left it (owner, 2026-12-12). Off until first turned on.
    public var workoutShareIncludesWeights: Bool = false
    /// Opt-in: broadcast/browse clothing shops with nearby friends in person (Increment 3). Default on.
    public var allowNearbyClothingShares: Bool = true
    /// Whether two phones held together on Home connect: Privacy & data's first switch, "Connect by tapping
    /// phones" (World Friends spec §1.6, screen `fr-tap-switch`, approved 2026-10-31). On by default, and a
    /// settings blob written before the switch existed decodes it on. Off, phones coming together on Home do
    /// nothing and no rings show; friends still find each other through Nearby friends (presence), and
    /// codes still work. The radio that listens for the tap reads it through the run policy.
    public var allowConnectByTapping: Bool = true
    /// Whether the recipe radio shows this person's name to everyone nearby (SEC-L29, owner 2026-11-13,
    /// option c): Settings › Nearby friends, "Show my name to everyone". OFF by default, and a settings
    /// blob written before the switch existed decodes it off. Off, kept friends still see the name (their
    /// phones match a rotating friend tag and read it from their own records) and strangers see none.
    public var advertiseNameToEveryoneNearby: Bool = false
    /// Opt-IN: send/receive "good vibes" hearts with trusted friends in person. Unlike recipe/clothing
    /// shares (which only invite on an explicit user send), the heart listener AUTO-connects to discover
    /// reachable friends, so a brief signed-identity exchange happens before a non-friend can be
    /// classified + torn down. Defaulting OFF makes the whole feature consent-gated (privacy-first) and
    /// removes that ambient-exchange window entirely; turning it off stops the heart listener immediately.
    public var allowNearbyHearts: Bool = false
    /// Opt-IN away delivery for hearts (bitchat adoptions Increment 3): when a kept friend isn't
    /// nearby, a heart is sealed end-to-end and left in a CloudKit public-database dead-drop only
    /// that friend can find (rotating pairwise day tags; one-time prekeys when available),
    /// delivered when their Fernlet next checks. Default OFF — this is the only proximity feature
    /// that touches the network, so it gets its own consent, independent of the iCloud *sync*
    /// storage preference.
    public var heartsAwayDelivery: Bool = false
    /// Opt-IN presence layer (mesh redesign Phase 4a): while on — and only with the app open,
    /// unlocked, and on a main tab — Fernlet broadcasts rotating pairwise tags that ONLY a kept
    /// friend can recognize (never a name or a stable identifier), so kept friends see each other
    /// nearby. Default OFF (privacy-first); a one-time enable prompt is offered at the first kept
    /// friend. Turning it off stops the presence radio immediately.
    public var allowNearbyPresence: Bool = false
    /// Opt-IN (Phase 4): share a fuzzy wellbeing vibe (thriving/okay/struggling) + your avatar with
    /// kept friends when you meet in person — never a number, goal, or cycle. Default OFF; separate
    /// from hearts/presence.
    public var allowNearbyFriendState: Bool = false
    /// One-time marker for the "Turn on Nearby Friends?" prompt offered when the user keeps their
    /// FIRST friend. Once true the prompt never fires again (regardless of the answer).
    public var hasPromptedForPresence: Bool = false
    /// `yyyy-MM-dd` of the last day the user changed their shop's listed set. Drives the gentle
    /// once-per-day "you've already updated your shop today" note. Nil until the first listing change.
    public var shopLastPublishedDayKey: String? = nil
    public var companionName: String = ""
    /// One-time marker for the companion's rename to Sprout (owner, 2026-11-01). Fresh installs start
    /// `true`; a blob written before the rename decodes `false`, so a name still saved as onboarding's old
    /// default "Fernlet" becomes "Sprout" once (``CompanionName/renamedOldDefault(_:)``), then this flips and a
    /// name typed afterwards, "Fernlet" included, is never touched.
    public var didMigrateCompanionNameToSprout: Bool = true
    /// The planner's person-level context. Its injury picker (`WorkoutProfile.injuryAreas`) is
    /// encoded at THIS blob's top level (`workoutInjuryAreas` + `unknownWorkoutInjuryAreaTokens`),
    /// not inside the nested profile, so an older build's key parking keeps it through a re-save;
    /// its "No longer an issue" tokens ride beside them as `workoutInjuryEasing`.
    public var workoutProfile: WorkoutProfile = WorkoutProfile()
    /// Where the user trains. Each location's "Weights I have" (``WorkoutLocation/weights``) is
    /// encoded at THIS blob's top level as `workoutLocationWeights` (location id → entry, written only
    /// when some location has weights), not inside the nested locations, so an older build's key
    /// parking keeps it through a re-save.
    public var workoutLocations: [WorkoutLocation] = [WorkoutLocation.fullGym]
    public var activeWorkoutLocationID: UUID? = nil
    /// Times each catalog exercise has been completed from a suggested session — drives week-to-week
    /// progression (reps/sets climb as the exercise is repeated).
    public var workoutProgression: [String: Int] = [:]
    /// Exercises the user has added beyond the bundled catalog — currently only via an imported
    /// coach plan, which must supply each one's muscles, equipment, and movement pattern.
    ///
    /// Mirrored into ``WorkoutExerciseCatalog/registerCustomExercises(_:)`` on load and after every
    /// change; that registry is what the planning engine, safety filter, and picker read. Kept here
    /// (rather than in a sealed store) because an exercise name carries no sensitive meaning, and
    /// living in the synced settings blob means it reaches the user's other devices and is cleared
    /// by a settings wipe like every other preference.
    public var customExercises: [ExerciseTarget] = []
    /// Exercises the planner never suggests and saved alternates it prefers
    /// (``WorkoutExercisePreferences``). Encoded at THIS blob's top level as `workoutHiddenExercises`
    /// and `workoutExerciseAlternates` — each only when it holds something — where an older build's
    /// generic key parking keeps them through a re-save; decoded tolerantly (an unexpected shape or
    /// entry is skipped, never thrown on).
    public var workoutExercisePreferences = WorkoutExercisePreferences()
    /// How long a session may run (``WorkoutSessionLength``): the planner fits each session into it
    /// (``WorkoutSessionBudget``). `.noLimit`, the default, plans exactly as before.
    public var workoutSessionLength: WorkoutSessionLength = .noLimit {
        didSet { unknownWorkoutSessionLengthToken = nil }
    }
    /// Unknown `workoutSessionLength` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownWorkoutSessionLengthToken: String? = nil
    /// How much of the warm-up stretch flow a lifting session walks (``WorkoutWarmUpMode``).
    public var workoutWarmUp: WorkoutWarmUpMode = .full {
        didSet { unknownWorkoutWarmUpToken = nil }
    }
    /// Unknown `workoutWarmUp` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownWorkoutWarmUpToken: String? = nil
    /// Whether a lifting session ends with its cool-down stretches (``WorkoutCoolDownMode``).
    public var workoutCoolDown: WorkoutCoolDownMode = .full {
        didSet { unknownWorkoutCoolDownToken = nil }
    }
    /// Unknown `workoutCoolDown` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownWorkoutCoolDownToken: String? = nil
    /// Opt-in gate for the manual coach exchange — the clipboard export and the paste-a-plan-back
    /// import on the Move tab.
    ///
    /// Off by default and deliberately so: until the Fernlet Coach app ships, importing a plan means
    /// ingesting UNSIGNED JSON from wherever the user pasted it. The review gate is the real
    /// defence, but keeping the surface off by default means the default install has no
    /// unverified-plan ingestion path at all.
    public var coachExchangeEnabled: Bool = false
    /// Optional categories added to the trainer/nutritionist summary from Settings > Move.
    ///
    /// Off by default so the Share sheet keeps exporting the existing core-only summary unless the
    /// user has deliberately widened it in Settings.
    public var trainerExportIncludesGoal: Bool = false
    public var trainerExportIncludesHydration: Bool = false
    public var trainerExportIncludesSleep: Bool = false
    public var trainerExportIncludesSickness: Bool = false
    public var trainerExportIncludesWellbeing: Bool = false
    /// "Warm-up sets before heavy lifts" (Workout setup): `true` / `false` once the lifter has chosen,
    /// nil until then — nil follows their level (on for intermediate and advanced, off for beginners;
    /// ``WorkoutWarmUpSets/isEnabled(preference:experience:)``), so a level change moves an untouched
    /// default with it. Synced, because it shapes the plan every device builds; at the top level, so an
    /// older build parks the key and writes it back (`parkedUnknownKeys`). Absent from a blob until set.
    public var workoutWarmUpSets: Bool? = nil
    /// The lifting focus — Strength, Size or Both (``WorkoutStrengthFocus``, G6, 2026-10-20). `.both`,
    /// the default, plans exactly as before and is not written, so every blob saved before keeps its
    /// shape; a chosen focus is written at the top level (`workoutStrengthFocus`), where an older
    /// build parks the key and writes it back. Decoded tolerantly with a parked side channel.
    public var workoutStrengthFocus: WorkoutStrengthFocus = .both {
        didSet { unknownWorkoutStrengthFocusToken = nil }
    }
    /// Unknown `workoutStrengthFocus` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownWorkoutStrengthFocusToken: String? = nil
    /// The pool the suggested pool swims are written for (``PoolLength``, Workout setup, owner's picks
    /// 2026-12-11). `.yd25`, the default, is not written — a blob saved before has no pool and reads as
    /// a 25-yard one; a chosen length is written at the top level (`workoutPoolLength`), where an older
    /// build parks the key and writes it back. Decoded tolerantly with a parked side channel.
    public var workoutPoolLength: PoolLength = .defaultLength {
        didSet { unknownWorkoutPoolLengthToken = nil }
    }
    /// Unknown `workoutPoolLength` token from a newer build; contract of `unknownConnectionInspectorModeToken`.
    public var unknownWorkoutPoolLengthToken: String? = nil
    /// "Use food logs in workout notes" (Workout setup, G13, 2026-10-20): nil until the person flips it,
    /// which reads as on — the notes then mention logged protein and body weight once the logs are good
    /// enough to read, and the runner may ask about food before a long session (G12). `false` keeps
    /// food out of the workout entirely. Food never cuts a weight or speeds progress either way.
    /// Synced, at the top level, and absent from a blob until chosen (`workoutWarmUpSets`' contract).
    public var workoutFoodAware: Bool? = nil

    /// The switch as the planner reads it: on unless switched off.
    public var workoutUsesFoodLogs: Bool { workoutFoodAware ?? true }

    /// `true` once the person has saved their body profile from the profile editor (2026-12-01).
    /// ``userProfile`` starts at made-up defaults (30 years, 170 lb, 68 in), and a profile still at
    /// those defaults cannot be told from one somebody typed, so the food score's energy reading
    /// stays off until this is set, the profile differs from the defaults, or Apple Health supplied
    /// one on this device. nil until then; never written `false`. Synced, at the top level, and
    /// absent from a blob until set (`workoutFoodAware`'s contract).
    public var bodyProfileSaved: Bool? = nil

    /// Whether ``userProfile`` holds what the person entered and not the made-up defaults: saved
    /// once from the editor (``bodyProfileSaved``), or simply different from the defaults.
    public var bodyProfileWasEntered: Bool {
        bodyProfileSaved == true || !userProfile.holdsTheDefaultValues
    }

    /// The Bodybuilding goal's day calendar: its signals, the view it opens on, the deload weeks and the
    /// deload suggestion's "Not now" (World round 7, 2026-10-29). Kept whatever goal is chosen, so
    /// switching away and back loses nothing. Synced, at the top level, and absent from a blob until it
    /// differs from the default (`workoutStrengthFocus`' contract), so every blob saved before keeps its
    /// shape exactly.
    public var bodybuildingCalendar = BodybuildingCalendarSettings()

    /// "Let Fernlet remember" (G9-3, owner call M2 = A). Off, journal entries leave no Core memory
    /// (neither the emotion-only note nor a summary) and no patterns are worked out from your days:
    /// the device-local Tier-2 store is emptied at the next save. Synced, at the top level, and absent
    /// from a blob while on (the default), so every blob saved before keeps its shape.
    public var memoryExtractionEnabled = true

    /// The first day (`yyyy-MM-dd`) Tier-2 patterns may learn from (G9-3, owner call M3 = A): set to
    /// today by "Forget patterns", so the next save cannot rebuild what was forgotten from older days.
    /// Synced (patterns are rebuilt on each device from the same synced days), and the NEWEST key wins
    /// when a remote blob carries an older one (`DiaryStore` merges it on apply). Absent while nil.
    public var tierTwoLearnFrom: String? = nil

    /// Every top-level settings key this build does NOT know, captured verbatim on decode and written
    /// back verbatim on encode. The GENERIC, systemic counterpart to the per-field `unknown…Token`
    /// side channels above (and the TODO that used to sit in `init(from:)`): when a device on an OLDER
    /// app version decodes a synced blob a NEWER version wrote, `Codable` would silently DROP every key
    /// it lacks, and this device's next save would STRIP those keys from the synced blob — losing the
    /// newer device's settings. That key-drop is exactly what once re-fired the period-visibility
    /// migration. Parking round-trips a newer build's settings losslessly instead.
    ///
    /// Contract:
    /// - Only keys with NO `CodingKeys` case land here. A key this build knows is decoded normally and
    ///   is NEVER parked (`init(from:)` excludes every known key), so when a parked key later becomes
    ///   known the current version's value always wins and a parked entry can never shadow it on encode.
    /// - Semantically INVISIBLE: default empty, excluded from every user-facing behaviour (scoring, UI,
    ///   the sensitive-surface gate). It carries no meaning to this build — only a future build's bytes.
    /// - Written back at the TOP LEVEL by key (`encode(to:)`), NOT inside a nested container: a nested
    ///   wrapper key would itself be an unknown key that an EVEN-OLDER build would drop.
    /// - NOT a `CodingKeys` case, so it is never emitted under its own key and never mistaken for a
    ///   known key when the parking set is computed.
    public var parkedUnknownKeys: [String: JSONValue] = [:]

    /// The three session preferences as the planner reads them (``WorkoutSessionOptions``).
    public var workoutSessionOptions: WorkoutSessionOptions {
        WorkoutSessionOptions(length: workoutSessionLength, warmUp: workoutWarmUp, coolDown: workoutCoolDown)
    }

    /// The location whose equipment drives workout suggestions. Falls back to the first location
    /// (or a full gym) so this is always non-nil.
    public var activeWorkoutLocation: WorkoutLocation {
        workoutLocations.first(where: { $0.id == activeWorkoutLocationID })
            ?? workoutLocations.first
            ?? .fullGym
    }

    nonisolated public init() {}

    /// Upper bound on the day-keyed maps (`sickDays`, `intentDismissedDays`) kept at decode.
    ///
    /// R3: both are append-only — one key per day the user marks sick or dismisses the intent
    /// prompt — and nothing prunes them, so every key rides every synced save forever. 400 days is
    /// well past any window the app reads; older keys are dropped newest-first (`yyyy-MM-dd` sorts
    /// chronologically) at the point the map enters this build.
    public static let maxDayKeyedEntries = 400
    /// Upper bound on user-created workout locations retained at decode (R3).
    public static let maxWorkoutLocations = 20
    /// Upper bound on user-created personal-care tasks retained at decode (R3).
    ///
    /// Deliberately an alias for the domain type's own cap rather than a second number:
    /// ``PersonalCareTask/normalized(_:)`` enforces the same bound on every write, so decode and the
    /// type can never disagree about how long the list may be.
    public static let maxPersonalCareTasks = PersonalCareTask.maxTasks
    /// Upper bound on unknown top-level keys parked from one settings blob (R3).
    ///
    /// The whole known key set is ~60, so hundreds of unknown keys is not a newer build — it is a
    /// corrupt or hostile blob. Exceeding it FAILS the decode loudly rather than dropping keys
    /// silently, because silent dropping is exactly the loss `parkedUnknownKeys` exists to prevent.
    public static let maxParkedUnknownKeys = 256

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Every stored property has a default, so `self` is fully initialized here and the decode
        // can be split into mutating passes by field group (R4). The passes run in wire order.
        try decodeCoreAndEnums(from: container)
        try decodeFlagsAndSensitiveGate(from: container)
        try decodeNutrition(from: container)
        try decodeHomeLayout(from: container)
        try decodeCareAndProximity(from: container)
        try decodeWorkoutAndExport(from: container)
        bodybuildingCalendar = try container.decodeIfPresent(BodybuildingCalendarSettings.self, forKey: .bodybuildingCalendar)
            ?? BodybuildingCalendarSettings()
        memoryExtractionEnabled = try container.decodeIfPresent(Bool.self, forKey: .memoryExtractionEnabled) ?? true
        // R5: only a well-formed day key; a foreign string would compare as "after every day" forever.
        tierTwoLearnFrom = (try container.decodeIfPresent(String.self, forKey: .tierTwoLearnFrom))
            .flatMap { Self.isDayKeyShaped($0) ? $0 : nil }
        try parkUnknownKeys(from: decoder)
    }

    /// Hydration, developer flags, the tolerant scalar enums, closet/designer state, and the
    /// day-keyed maps.
    private mutating func decodeCoreAndEnums(from container: KeyedDecodingContainer<CodingKeys>) throws {
        // R5: a corrupt or foreign blob can carry any Int here, and these feed UI math directly, so
        // clamp to sane ranges at the boundary rather than trusting the editor's invariant.
        bottleOz = Self.clamped(try container.decodeIfPresent(Int.self, forKey: .bottleOz) ?? 24, to: 1...128)
        hydrationTarget = Self.clamped(try container.decodeIfPresent(Int.self, forKey: .hydrationTarget) ?? 4, to: 0...30)
        showDeveloperNotes = try container.decodeIfPresent(Bool.self, forKey: .showDeveloperNotes) ?? false
        // Scalar enum fields decode tolerantly (freeze-on-unknown + parked-token side channel):
        // `decodeIfPresent(EnumType.self) ?? default` only defaults on an ABSENT key — a present
        // raw value from a newer build throws and cascades into decode-failure recovery. See
        // EnumDecodeCompat for the full contract.
        let inspectorSplit = try container.decodeTolerantEnum(
            ConnectionInspectorMode.self, forKey: .connectionInspectorMode,
            parkedTokenKey: .unknownConnectionInspectorModeToken, default: .live)
        connectionInspectorMode = inspectorSplit.value
        unknownConnectionInspectorModeToken = inspectorSplit.parkedToken
        companionAppearance = try container.decodeIfPresent(CompanionAppearance.self, forKey: .companionAppearance) ?? .standard
        equippedItemIDsBySlot = try container.decodeIfPresent([String: UUID].self, forKey: .equippedItemIDsBySlot) ?? [:]
        lastWornAtByItemID = try container.decodeIfPresent([String: Date].self, forKey: .lastWornAtByItemID) ?? [:]
        localDesignerID = try container.decodeIfPresent(UUID.self, forKey: .localDesignerID)
        ownedDesignerIDs = try container.decodeIfPresent(Set<UUID>.self, forKey: .ownedDesignerIDs) ?? []
        knownDesignerNames = try container.decodeIfPresent([String: String].self, forKey: .knownDesignerNames) ?? [:]
        // `GoalType.init(persistedToken:)` also maps the legacy aliases ("Wellness", "Short-term",
        // …) that GoalType's own lenient Decodable init has always accepted.
        let goalSplit = try container.decodeTolerantEnum(
            GoalType.self, forKey: .selectedGoal,
            parkedTokenKey: .unknownSelectedGoalToken, default: .wellness,
            resolve: GoalType.init(persistedToken:))
        selectedGoal = goalSplit.value
        unknownSelectedGoalToken = goalSplit.parkedToken
        // R3: keep only the newest `maxDayKeyedEntries` day keys of each append-only map.
        sickDays = Self.newestDayKeys(try container.decodeIfPresent([String: Bool].self, forKey: .sickDays) ?? [:])
        intentDismissedDays = Self.newestDayKeys(
            try container.decodeIfPresent([String: Bool].self, forKey: .intentDismissedDays) ?? [:])
        nutrientBubbleDismissedUntil = try container.decodeIfPresent([String: Date].self, forKey: .nutrientBubbleDismissedUntil) ?? [:]
        let aiStatusSplit = try container.decodeTolerantEnum(
            AIStatus.self, forKey: .aiStatus,
            parkedTokenKey: .unknownAIStatusToken, default: .off)
        aiStatus = aiStatusSplit.value
        unknownAIStatusToken = aiStatusSplit.parkedToken
    }

    /// The feature flags, the onboarding marker, and the sensitive-surface visibility gate.
    private mutating func decodeFlagsAndSensitiveGate(from container: KeyedDecodingContainer<CodingKeys>) throws {
        webNutritionLookupEnabled = try container.decodeIfPresent(Bool.self, forKey: .webNutritionLookupEnabled) ?? false
        let webConsentSplit = try container.decodeTolerantEnum(
            WebNutritionLookupConsent.self, forKey: .webNutritionLookupConsent,
            parkedTokenKey: .unknownWebNutritionLookupConsentToken, default: .undecided)
        webNutritionLookupConsent = webConsentSplit.value
        unknownWebNutritionLookupConsentToken = webConsentSplit.parkedToken
        weatherPromptsEnabled = try container.decodeIfPresent(Bool.self, forKey: .weatherPromptsEnabled) ?? false
        showCalories = try container.decodeIfPresent(Bool.self, forKey: .showCalories) ?? false
        hasCompletedOnboarding = try container.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) ?? false
        // Decode the visibility gate RAW and deterministically — the one-time pin migration does NOT
        // fire here. Absent `didMigratePeriodVisibility` ⇒ `false`, preserved as the discriminator the
        // device-local reconciliation reads: a build that really determined the visibility state encodes
        // it `true`, so `false`-on-decode means "no determination is represented here" — a pre-gate
        // blob, a pre-gate peer's key-dropping re-encode, or an up-to-date device that has not
        // determined anything yet. Pure decode stays side-effect-free (no keychain/UserDefaults read),
        // so it can't depend on device-local state.
        //
        // Why the pin moved OUT of `init(from:)`: on a mixed-version multi-device sync, a SECOND device on
        // a pre-gate build decodes the synced settings and re-encodes with only the keys it knows —
        // DROPPING `periodTrackingVisible`/`didMigratePeriodVisibility`/`intimacyTrackingVisible`. If the pin
        // ran here, the up-to-date device re-decoding that blob would see the migration key absent and
        // RE-FIRE the pin (nil ⇒ visible-true) — silently re-opening a surface the user deliberately hid,
        // and intimacy would default back to visible. `FernletSettings.reconcilingSensitiveVisibility`
        // applies the pin/derivation gated on a DEVICE-LOCAL marker a pre-gate peer can never rewrite, so a
        // resolved device re-asserts its own values (fail-closed) instead of re-pinning. See
        // `FernletStore.reconcileSensitiveSurfaceVisibility`.
        //
        // GENERIC unknown-top-level-KEY parking is now implemented (see `parkedUnknownKeys` and the
        // capture block at the end of this initializer): a pre-gate build no longer silently drops every
        // key it doesn't know on re-encode. The device-local guard still closes the privacy-critical
        // visibility case specifically (the markers below are KNOWN keys, decoded here and therefore
        // never parkable); generic parking is the systemic backstop for every OTHER future key.
        periodTrackingVisible = try container.decodeIfPresent(Bool.self, forKey: .periodTrackingVisible)
        didMigratePeriodVisibility = try container.decodeIfPresent(Bool.self, forKey: .didMigratePeriodVisibility) ?? false
        intimacyTrackingVisible = try container.decodeIfPresent(Bool.self, forKey: .intimacyTrackingVisible) ?? true
        hidePredictions = try container.decodeIfPresent(Bool.self, forKey: .hidePredictions) ?? false
        hideFertileWindow = try container.decodeIfPresent(Bool.self, forKey: .hideFertileWindow) ?? false
        periodAwareScoringEnabled = try container.decodeIfPresent(Bool.self, forKey: .periodAwareScoringEnabled) ?? false
        periodContextPrimerSeen = try container.decodeIfPresent(Bool.self, forKey: .periodContextPrimerSeen) ?? false
        stressAwarenessEnabled = try container.decodeIfPresent(Bool.self, forKey: .stressAwarenessEnabled) ?? false
        gentleRemindersEnabled = try container.decodeIfPresent(Bool.self, forKey: .gentleRemindersEnabled) ?? true
    }

    /// The nutrition profile, preferences, the three pinned macro-target overrides, and the Weight
    /// Management deficit choice.
    private mutating func decodeNutrition(from container: KeyedDecodingContainer<CodingKeys>) throws {
        // Settings saved without a profile are an older person's, so they keep the earlier starting level.
        userProfile = try container.decodeIfPresent(UserNutritionProfile.self, forKey: .userProfile)
            ?? UserNutritionProfile(activityLevel: UserNutritionProfile.earlierStartingActivityLevel)
        nutritionPreferences = try container.decodeIfPresent(UserNutritionPreferences.self, forKey: .nutritionPreferences) ?? UserNutritionPreferences()
        // Absent key ⇒ nil ⇒ derive (correct for every settings blob written before overrides existed).
        // R5: a present value is only meaningful when positive — the editor can only write positive
        // integers, but a corrupt/foreign blob can carry anything, and a negative or absurd override
        // flows straight into `NutritionTargetCalculator`. Treat an out-of-range one as "derive".
        calorieTargetOverride = Self.positiveOverride(try container.decodeIfPresent(Int.self, forKey: .calorieTargetOverride))
        proteinTargetOverride = Self.positiveOverride(try container.decodeIfPresent(Int.self, forKey: .proteinTargetOverride))
        fatTargetOverride = Self.positiveOverride(try container.decodeIfPresent(Int.self, forKey: .fatTargetOverride))
        // Absent ⇒ nil ⇒ the 10% default (every blob written before the setting existed). R5: a present
        // value is forced into the choosable 0–20% range and 5% step here, at the boundary. A future
        // build that widens the range or refines the step therefore needs a NEW key: this build would
        // save its value back clamped.
        weightManagementDeficitPercent = try container.decodeIfPresent(Int.self, forKey: .weightManagementDeficitPercent)
            .map(NutritionTargetCalculator.normalizedWeightManagementDeficitPercent)
    }

    /// The quick-log shortcuts, home widgets (with their two one-time migrations), and care tasks.
    private mutating func decodeHomeLayout(from container: KeyedDecodingContainer<CodingKeys>) throws {
        // These enum arrays sync across devices, so decode them tolerantly: a strict `[FernletShortcut]`/
        // `[HomeWidget]` decode throws on the first raw value only a NEWER build knows, and that error
        // cascades into decode-failure recovery (empty read-only database) on this device. Known tokens
        // become the typed arrays; unknown ones are parked in the side channels, and previously parked
        // tokens this build now knows are re-adopted (appended — their original positions are gone).
        let quickLogTokens = try container.decodeIfPresent([String].self, forKey: .quickLogItems)
            ?? FernletShortcut.defaultQuickLog.map(\.rawValue)
        let parkedQuickLogTokens = try container.decodeIfPresent([String].self, forKey: .unknownQuickLogTokens) ?? []
        let quickLogSplit = Self.splitRawTokens(quickLogTokens + parkedQuickLogTokens, as: FernletShortcut.self)
        unknownQuickLogTokens = quickLogSplit.unknown
        // Only pad to six slots when nothing is parked: display pads transiently anyway
        // (`visibleQuickLog`), and persisting the pad would let auto-filled defaults permanently claim
        // the slots the parked (newer-build) shortcuts occupy once a newer device re-adopts them.
        quickLogItems = quickLogSplit.unknown.isEmpty
            ? FernletShortcut.normalizedQuickLog(quickLogSplit.known)
            : Array(quickLogSplit.known.prefix(6))
        let homeWidgetTokens = try container.decodeIfPresent([String].self, forKey: .homeWidgets)
            ?? HomeWidget.defaultWidgets.map(\.rawValue)
        let parkedHomeWidgetTokens = try container.decodeIfPresent([String].self, forKey: .unknownHomeWidgetTokens) ?? []
        let homeWidgetSplit = Self.splitRawTokens(homeWidgetTokens + parkedHomeWidgetTokens, as: HomeWidget.self)
        unknownHomeWidgetTokens = homeWidgetSplit.unknown
        var decodedHomeWidgets = homeWidgetSplit.known
        // One-time migration: Milestones + First aid used to be fixed home elements. If this settings blob
        // predates them becoming widgets (marker absent ⇒ false), append whichever aren't already present so
        // existing users keep them on the home feed. Runs at most once; the marker then persists as true.
        didMigrateMilestonesFirstAidWidgets = try container.decodeIfPresent(Bool.self, forKey: .didMigrateMilestonesFirstAidWidgets) ?? false
        if !didMigrateMilestonesFirstAidWidgets {
            for widget in [HomeWidget.firstAid, .milestones] where !decodedHomeWidgets.contains(widget) {
                decodedHomeWidgets.append(widget)
            }
            didMigrateMilestonesFirstAidWidgets = true
        }
        // One-time migration for the "Recent bites" meal-photo widget (#11): a separate marker, because
        // the Milestones/First-aid marker above has already flipped true for existing users, so it can't
        // carry a later widget. Append once if absent so an existing user sees it.
        didMigrateMealPhotosWidget = try container.decodeIfPresent(Bool.self, forKey: .didMigrateMealPhotosWidget) ?? false
        if !didMigrateMealPhotosWidget {
            // Only append to a real widget list. An EMPTY decoded list (e.g. every token unknown, from a
            // newer build) falls back to `defaultWidgets` in `normalized` below — which already includes
            // `.mealPhotos` — so appending here would suppress that fallback and strand the user with ONLY
            // this widget instead of the full default set.
            if !decodedHomeWidgets.isEmpty && !decodedHomeWidgets.contains(.mealPhotos) {
                decodedHomeWidgets.append(.mealPhotos)
            }
            didMigrateMealPhotosWidget = true
        }
        // The same one-time append for the "Silly stats" widget, with the same empty-list guard.
        didMigrateSillyStatsWidget = try container.decodeIfPresent(Bool.self, forKey: .didMigrateSillyStatsWidget) ?? false
        if !didMigrateSillyStatsWidget {
            if !decodedHomeWidgets.isEmpty && !decodedHomeWidgets.contains(.sillyStats) {
                decodedHomeWidgets.append(.sillyStats)
            }
            didMigrateSillyStatsWidget = true
        }
        homeWidgets = HomeWidget.normalized(decodedHomeWidgets)
        let decodedCareTasks = try container.decodeIfPresent([PersonalCareTask].self, forKey: .personalCareTasks) ?? PersonalCareTask.defaultTasks
        // R3: a user-created list with no cap anywhere; bound it where the rows enter this build.
        personalCareTasks = PersonalCareTask.normalized(Array(decodedCareTasks.prefix(Self.maxPersonalCareTasks)))
    }

    /// Proximity consents, the companion name, and the rest of the in-person surface flags.
    private mutating func decodeCareAndProximity(from container: KeyedDecodingContainer<CodingKeys>) throws {
        proximityDisplayName = try container.decodeIfPresent(String.self, forKey: .proximityDisplayName) ?? ""
        showProximityDebugTools = try container.decodeIfPresent(Bool.self, forKey: .showProximityDebugTools) ?? false
        allowNearbyRecipeShares = try container.decodeIfPresent(Bool.self, forKey: .allowNearbyRecipeShares) ?? true
        workoutShareIncludesWeights = try container.decodeIfPresent(Bool.self, forKey: .workoutShareIncludesWeights) ?? false
        recipeShareIncludesNotes = try container.decodeIfPresent(Bool.self, forKey: .recipeShareIncludesNotes) ?? true
        recipeShareIncludesPicture = try container.decodeIfPresent(Bool.self, forKey: .recipeShareIncludesPicture) ?? true
        allowNearbyClothingShares = try container.decodeIfPresent(Bool.self, forKey: .allowNearbyClothingShares) ?? true
        allowConnectByTapping = try container.decodeIfPresent(Bool.self, forKey: .allowConnectByTapping) ?? true
        advertiseNameToEveryoneNearby = try container.decodeIfPresent(Bool.self, forKey: .advertiseNameToEveryoneNearby) ?? false
        allowNearbyHearts = try container.decodeIfPresent(Bool.self, forKey: .allowNearbyHearts) ?? false
        heartsAwayDelivery = try container.decodeIfPresent(Bool.self, forKey: .heartsAwayDelivery) ?? false
        allowNearbyPresence = try container.decodeIfPresent(Bool.self, forKey: .allowNearbyPresence) ?? false
        allowNearbyFriendState = try container.decodeIfPresent(Bool.self, forKey: .allowNearbyFriendState) ?? false
        hasPromptedForPresence = try container.decodeIfPresent(Bool.self, forKey: .hasPromptedForPresence) ?? false
        shopLastPublishedDayKey = try container.decodeIfPresent(String.self, forKey: .shopLastPublishedDayKey)
        let decodedCompanionName = try container.decodeIfPresent(String.self, forKey: .companionName) ?? ""
        let renamedToSprout = try container.decodeIfPresent(Bool.self, forKey: .didMigrateCompanionNameToSprout) ?? false
        companionName = renamedToSprout ? decodedCompanionName : CompanionName.renamedOldDefault(decodedCompanionName)
        didMigrateCompanionNameToSprout = true
    }

    /// Workout configuration (profile, locations, progression, custom exercises) and the trainer
    /// export toggles.
    private mutating func decodeWorkoutAndExport(from container: KeyedDecodingContainer<CodingKeys>) throws {
        workoutProfile = try container.decodeIfPresent(WorkoutProfile.self, forKey: .workoutProfile) ?? WorkoutProfile()
        // The injury picker's areas ride at the top level (see `WorkoutProfile.injuryAreas`).
        workoutProfile.adoptInjuryAreaTokens(
            main: try container.decodeIfPresent([String: String].self, forKey: .workoutInjuryAreas) ?? [:],
            parked: try container.decodeIfPresent([String: String].self, forKey: .unknownWorkoutInjuryAreaTokens) ?? [:]
        )
        // So does the "No longer an issue" switch (`WorkoutProfile.injuryEasingTokens`); absent in
        // every blob written before 2026-11-10.
        workoutProfile.adoptInjuryEasingTokens(
            try container.decodeIfPresent([String: String].self, forKey: .workoutInjuryEasing) ?? [:]
        )
        let decodedLocations = try container.decodeIfPresent([WorkoutLocation].self, forKey: .workoutLocations) ?? [WorkoutLocation.fullGym]
        // R3: user-created list, capped where it enters this build.
        workoutLocations = decodedLocations.isEmpty
            ? [WorkoutLocation.fullGym]
            : Array(decodedLocations.prefix(Self.maxWorkoutLocations))
        // Each location's weights ride at the top level (see `workoutLocations`); read as raw JSON so
        // a shape this build doesn't expect is skipped or kept, never thrown on.
        WorkoutLocation.adoptWeights(
            from: try container.decodeIfPresent(JSONValue.self, forKey: .workoutLocationWeights),
            into: &workoutLocations)
        activeWorkoutLocationID = try container.decodeIfPresent(UUID.self, forKey: .activeWorkoutLocationID)
        workoutProgression = try container.decodeIfPresent([String: Int].self, forKey: .workoutProgression) ?? [:]
        // R3: accumulates across coach-plan imports with no per-import total; the registry applies
        // the same ceiling, so decode and registry can never disagree about what is retained.
        customExercises = Array((try container.decodeIfPresent([ExerciseTarget].self, forKey: .customExercises) ?? [])
            .prefix(WorkoutExerciseCatalog.maxCustomExercises))
        // Read as raw JSON so a shape this build doesn't expect is skipped rather than thrown on.
        workoutExercisePreferences = WorkoutExercisePreferences(
            hidden: WorkoutExercisePreferences.hiddenNames(
                from: try container.decodeIfPresent(JSONValue.self, forKey: .workoutHiddenExercises)),
            alternates: WorkoutExercisePreferences.alternates(
                from: try container.decodeIfPresent(JSONValue.self, forKey: .workoutExerciseAlternates))
        )
        try decodeWorkoutSession(from: container)
        coachExchangeEnabled = try container.decodeIfPresent(Bool.self, forKey: .coachExchangeEnabled) ?? false
        trainerExportIncludesGoal = try container.decodeIfPresent(Bool.self, forKey: .trainerExportIncludesGoal) ?? false
        trainerExportIncludesHydration = try container.decodeIfPresent(Bool.self, forKey: .trainerExportIncludesHydration) ?? false
        trainerExportIncludesSleep = try container.decodeIfPresent(Bool.self, forKey: .trainerExportIncludesSleep) ?? false
        trainerExportIncludesSickness = try container.decodeIfPresent(Bool.self, forKey: .trainerExportIncludesSickness) ?? false
        trainerExportIncludesWellbeing = try container.decodeIfPresent(Bool.self, forKey: .trainerExportIncludesWellbeing) ?? false
        workoutWarmUpSets = try container.decodeIfPresent(Bool.self, forKey: .workoutWarmUpSets)
        let focusSplit = try container.decodeTolerantEnum(
            WorkoutStrengthFocus.self, forKey: .workoutStrengthFocus,
            parkedTokenKey: .unknownWorkoutStrengthFocusToken, default: .both)
        workoutStrengthFocus = focusSplit.value
        unknownWorkoutStrengthFocusToken = focusSplit.parkedToken
        let poolSplit = try container.decodeTolerantEnum(
            PoolLength.self, forKey: .workoutPoolLength,
            parkedTokenKey: .unknownWorkoutPoolLengthToken, default: .defaultLength)
        workoutPoolLength = poolSplit.value
        unknownWorkoutPoolLengthToken = poolSplit.parkedToken
        workoutFoodAware = try container.decodeIfPresent(Bool.self, forKey: .workoutFoodAware)
        bodyProfileSaved = try container.decodeIfPresent(Bool.self, forKey: .bodyProfileSaved)
    }

    /// The session-length budget and the stretch switches: tolerant scalar enums with parked tokens
    /// (``EnumDecodeCompat``). Each value is assigned before its token, because the value's `didSet`
    /// clears the token.
    private mutating func decodeWorkoutSession(from container: KeyedDecodingContainer<CodingKeys>) throws {
        let lengthSplit = try container.decodeTolerantEnum(
            WorkoutSessionLength.self, forKey: .workoutSessionLength,
            parkedTokenKey: .unknownWorkoutSessionLengthToken, default: .noLimit)
        workoutSessionLength = lengthSplit.value
        unknownWorkoutSessionLengthToken = lengthSplit.parkedToken
        let warmUpSplit = try container.decodeTolerantEnum(
            WorkoutWarmUpMode.self, forKey: .workoutWarmUp,
            parkedTokenKey: .unknownWorkoutWarmUpToken, default: .full)
        workoutWarmUp = warmUpSplit.value
        unknownWorkoutWarmUpToken = warmUpSplit.parkedToken
        let coolDownSplit = try container.decodeTolerantEnum(
            WorkoutCoolDownMode.self, forKey: .workoutCoolDown,
            parkedTokenKey: .unknownWorkoutCoolDownToken, default: .full)
        workoutCoolDown = coolDownSplit.value
        unknownWorkoutCoolDownToken = coolDownSplit.parkedToken
    }

    /// Clamps `value` into `range` — the boundary guard for the scalar settings a corrupt or foreign
    /// blob could otherwise push into UI math.
    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// A macro-target override is honoured only when positive and plausible; anything else decodes
    /// as `nil`, i.e. "derive the target".
    private static func positiveOverride(_ value: Int?) -> Int? {
        guard let value, value > 0 else { return nil }
        return min(value, 20_000)
    }

    /// Keeps only the newest ``maxDayKeyedEntries`` entries of a `yyyy-MM-dd`-keyed map (the keys
    /// sort chronologically, so lexicographic order is date order).
    /// Whether `key` has the `yyyy-MM-dd` shape: ten characters, ASCII digits with dashes at 4 and 7.
    public static func isDayKeyShaped(_ key: String) -> Bool {
        let characters = Array(key.utf8)
        guard characters.count == 10 else { return false }
        for (index, byte) in characters.enumerated() {
            let wantsDash = index == 4 || index == 7
            if wantsDash ? byte != UInt8(ascii: "-") : !(UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
                return false
            }
        }
        return true
    }

    private static func newestDayKeys<Value>(_ map: [String: Value]) -> [String: Value] {
        guard map.count > maxDayKeyedEntries else { return map }
        let keep = Set(map.keys.sorted().suffix(maxDayKeyedEntries))
        return map.filter { keep.contains($0.key) }
    }

    /// Captures every top-level key this build does not know, so a re-encode round-trips a newer
    /// build's settings losslessly.
    private mutating func parkUnknownKeys(from decoder: Decoder) throws {
        // Generic unknown-key parking (see `parkedUnknownKeys`): capture every remaining top-level key
        // this build doesn't know, with its raw JSON value, so a re-encode here round-trips a newer
        // build's settings losslessly instead of dropping them. `knownKeys` is every `CodingKeys` case,
        // all decoded above, so a key this build owns is EXCLUDED here and can never be parked — the
        // current version always wins for its own keys. That specifically covers the privacy-critical
        // `didMigratePeriodVisibility` / `periodTrackingVisible` / `intimacyTrackingVisible` markers, so
        // parking can never let a stale copy of them shadow the live gate. The capture is generous but
        // BOUNDED (R3) by `maxParkedUnknownKeys`: a newer build may legitimately add many keys over
        // versions — hundreds is not a newer build — and exceeding the bound throws rather than
        // dropping keys, because a silent drop is the very loss this parking exists to prevent.
        let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))
        let dynamicContainer = try decoder.container(keyedBy: DynamicCodingKey.self)
        var parked: [String: JSONValue] = [:]
        for key in dynamicContainer.allKeys where !knownKeys.contains(key.stringValue) {
            guard parked.count < Self.maxParkedUnknownKeys else {
                throw DecodingError.dataCorrupted(.init(
                    codingPath: dynamicContainer.codingPath,
                    debugDescription: "settings blob carries more than \(Self.maxParkedUnknownKeys) unknown keys"))
            }
            parked[key.stringValue] = try dynamicContainer.decode(JSONValue.self, forKey: key)
        }
        parkedUnknownKeys = parked
    }

    /// The synced wire-format keys for every stored ``FernletSettings`` property.
    ///
    /// `CaseIterable` so the tolerant decoder can compute the known-key set and park every unknown
    /// key into `parkedUnknownKeys` instead of dropping it; renaming a case is a wire-format break.
    private enum CodingKeys: String, CodingKey, CaseIterable {
        // Every STORED property that participates in the synced wire format. `parkedUnknownKeys` is
        // deliberately absent: it is written back at the top level by key (`encode(to:)`), never under a
        // key of its own, and its absence here is also what lets it be excluded from the parked set.
        // `workoutInjuryAreas` / `unknownWorkoutInjuryAreaTokens` are the exception the other way: no
        // stored property of their own, they carry `workoutProfile`'s injury picker at the top level,
        // where an older build's key parking keeps them through a re-save. `workoutInjuryEasing`
        // carries the same profile's "No longer an issue" tokens the same way. `workoutHiddenExercises` /
        // `workoutExerciseAlternates` are the same kind: they carry `workoutExercisePreferences`, and
        // `workoutLocationWeights` carries each `workoutLocations` entry's weights.
        case bottleOz, hydrationTarget, showDeveloperNotes, connectionInspectorMode,
             unknownConnectionInspectorModeToken, companionAppearance, equippedItemIDsBySlot, lastWornAtByItemID,
             localDesignerID, ownedDesignerIDs, knownDesignerNames, selectedGoal,
             unknownSelectedGoalToken, sickDays, intentDismissedDays, nutrientBubbleDismissedUntil,
             aiStatus, unknownAIStatusToken, webNutritionLookupEnabled, webNutritionLookupConsent,
             unknownWebNutritionLookupConsentToken, weatherPromptsEnabled,
             showCalories, hasCompletedOnboarding, periodTrackingVisible, didMigratePeriodVisibility,
             intimacyTrackingVisible, hidePredictions, hideFertileWindow, periodAwareScoringEnabled,
             periodContextPrimerSeen, stressAwarenessEnabled, gentleRemindersEnabled, userProfile, nutritionPreferences,
             calorieTargetOverride, proteinTargetOverride, fatTargetOverride,
             weightManagementDeficitPercent, quickLogItems,
             unknownQuickLogTokens, homeWidgets, unknownHomeWidgetTokens,
             didMigrateMilestonesFirstAidWidgets, didMigrateMealPhotosWidget, didMigrateSillyStatsWidget, personalCareTasks,
             proximityDisplayName, showProximityDebugTools, allowNearbyRecipeShares,
             allowNearbyClothingShares, allowNearbyHearts, heartsAwayDelivery, allowNearbyPresence, allowNearbyFriendState,
             hasPromptedForPresence, shopLastPublishedDayKey, companionName, didMigrateCompanionNameToSprout, workoutProfile,
             workoutInjuryAreas, unknownWorkoutInjuryAreaTokens, workoutInjuryEasing,
             workoutLocations, workoutLocationWeights, activeWorkoutLocationID, workoutProgression,
             customExercises, workoutHiddenExercises, workoutExerciseAlternates,
             workoutSessionLength, unknownWorkoutSessionLengthToken,
             workoutWarmUp, unknownWorkoutWarmUpToken, workoutCoolDown, unknownWorkoutCoolDownToken,
             coachExchangeEnabled, trainerExportIncludesGoal,
             trainerExportIncludesHydration, trainerExportIncludesSleep,
             trainerExportIncludesSickness, trainerExportIncludesWellbeing
        case workoutWarmUpSets
        case workoutStrengthFocus, unknownWorkoutStrengthFocusToken
        case workoutPoolLength, unknownWorkoutPoolLengthToken
        case workoutFoodAware
        case bodyProfileSaved
        case recipeShareIncludesNotes, recipeShareIncludesPicture, workoutShareIncludesWeights
        case bodybuildingCalendar
        case allowConnectByTapping
        case memoryExtractionEnabled, tierTwoLearnFrom
        case advertiseNameToEveryoneNearby
    }

    /// Custom encode (required so `parkedUnknownKeys` can be re-emitted at the top level). It writes the
    /// SAME shape the compiler used to synthesize — non-optionals via `encode`, optionals via
    /// `encodeIfPresent` (so a nil side channel stays absent, matching the legacy blob shape the previous
    /// build decodes) — then writes every parked key back verbatim.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        // Split by the same field groups the decode uses (R4). Key ORDER is preserved exactly, so
        // the emitted JSON is byte-identical to the pre-split encoder.
        try encodeCoreAndEnums(into: &container)
        try encodeFlagsAndSensitiveGate(into: &container)
        try encodeNutritionAndHomeLayout(into: &container)
        try encodeCareAndProximity(into: &container)
        try encodeWorkoutAndExport(into: &container)
        // Written only once it differs from the default, so every blob saved before keeps its shape.
        if bodybuildingCalendar != BodybuildingCalendarSettings() {
            try container.encode(bodybuildingCalendar, forKey: .bodybuildingCalendar)
        }
        // G9-3: written only once they differ from the default, like the calendar above.
        if !memoryExtractionEnabled {
            try container.encode(memoryExtractionEnabled, forKey: .memoryExtractionEnabled)
        }
        try container.encodeIfPresent(tierTwoLearnFrom, forKey: .tierTwoLearnFrom)

        // Re-emit every parked key at the TOP LEVEL (never nested). A parked key can never collide with
        // a known key — decode excludes known keys from `parkedUnknownKeys` — but the `knownKeys` guard
        // makes current-version-wins precedence explicit and defensive. When nothing is parked (every
        // legacy blob) no second container is opened, so the encoded shape gains no parking artifact.
        guard !parkedUnknownKeys.isEmpty else { return }
        let knownKeys = Set(CodingKeys.allCases.map(\.stringValue))
        var dynamicContainer = encoder.container(keyedBy: DynamicCodingKey.self)
        for (key, value) in parkedUnknownKeys where !knownKeys.contains(key) {
            try dynamicContainer.encode(value, forKey: DynamicCodingKey(stringValue: key))
        }
    }

    /// Mirror of `decodeCoreAndEnums(from:)`.
    private func encodeCoreAndEnums(into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        try container.encode(bottleOz, forKey: .bottleOz)
        try container.encode(hydrationTarget, forKey: .hydrationTarget)
        try container.encode(showDeveloperNotes, forKey: .showDeveloperNotes)
        try container.encode(connectionInspectorMode, forKey: .connectionInspectorMode)
        try container.encodeIfPresent(unknownConnectionInspectorModeToken, forKey: .unknownConnectionInspectorModeToken)
        try container.encode(companionAppearance, forKey: .companionAppearance)
        try container.encode(equippedItemIDsBySlot, forKey: .equippedItemIDsBySlot)
        try container.encode(lastWornAtByItemID, forKey: .lastWornAtByItemID)
        try container.encodeIfPresent(localDesignerID, forKey: .localDesignerID)
        try container.encode(ownedDesignerIDs, forKey: .ownedDesignerIDs)
        try container.encode(knownDesignerNames, forKey: .knownDesignerNames)
        try container.encode(selectedGoal, forKey: .selectedGoal)
        try container.encodeIfPresent(unknownSelectedGoalToken, forKey: .unknownSelectedGoalToken)
        try container.encode(sickDays, forKey: .sickDays)
        try container.encode(intentDismissedDays, forKey: .intentDismissedDays)
        try container.encode(nutrientBubbleDismissedUntil, forKey: .nutrientBubbleDismissedUntil)
        try container.encode(aiStatus, forKey: .aiStatus)
        try container.encodeIfPresent(unknownAIStatusToken, forKey: .unknownAIStatusToken)
    }

    /// Mirror of `decodeFlagsAndSensitiveGate(from:)`.
    private func encodeFlagsAndSensitiveGate(into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        try container.encode(webNutritionLookupEnabled, forKey: .webNutritionLookupEnabled)
        try container.encode(webNutritionLookupConsent, forKey: .webNutritionLookupConsent)
        try container.encodeIfPresent(unknownWebNutritionLookupConsentToken, forKey: .unknownWebNutritionLookupConsentToken)
        try container.encode(weatherPromptsEnabled, forKey: .weatherPromptsEnabled)
        try container.encode(showCalories, forKey: .showCalories)
        try container.encode(hasCompletedOnboarding, forKey: .hasCompletedOnboarding)
        try container.encodeIfPresent(periodTrackingVisible, forKey: .periodTrackingVisible)
        try container.encode(didMigratePeriodVisibility, forKey: .didMigratePeriodVisibility)
        try container.encode(intimacyTrackingVisible, forKey: .intimacyTrackingVisible)
        try container.encode(hidePredictions, forKey: .hidePredictions)
        try container.encode(hideFertileWindow, forKey: .hideFertileWindow)
        try container.encode(periodAwareScoringEnabled, forKey: .periodAwareScoringEnabled)
        try container.encode(periodContextPrimerSeen, forKey: .periodContextPrimerSeen)
        try container.encode(stressAwarenessEnabled, forKey: .stressAwarenessEnabled)
        try container.encode(gentleRemindersEnabled, forKey: .gentleRemindersEnabled)
    }

    /// Mirror of `decodeNutrition(from:)` + `decodeHomeLayout(from:)`.
    private func encodeNutritionAndHomeLayout(into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        try container.encode(userProfile, forKey: .userProfile)
        try container.encode(nutritionPreferences, forKey: .nutritionPreferences)
        try container.encodeIfPresent(calorieTargetOverride, forKey: .calorieTargetOverride)
        try container.encodeIfPresent(proteinTargetOverride, forKey: .proteinTargetOverride)
        try container.encodeIfPresent(fatTargetOverride, forKey: .fatTargetOverride)
        try container.encodeIfPresent(weightManagementDeficitPercent, forKey: .weightManagementDeficitPercent)
        try container.encode(quickLogItems, forKey: .quickLogItems)
        try container.encode(unknownQuickLogTokens, forKey: .unknownQuickLogTokens)
        try container.encode(homeWidgets, forKey: .homeWidgets)
        try container.encode(unknownHomeWidgetTokens, forKey: .unknownHomeWidgetTokens)
        try container.encode(didMigrateMilestonesFirstAidWidgets, forKey: .didMigrateMilestonesFirstAidWidgets)
        try container.encode(didMigrateMealPhotosWidget, forKey: .didMigrateMealPhotosWidget)
        try container.encode(didMigrateSillyStatsWidget, forKey: .didMigrateSillyStatsWidget)
        try container.encode(personalCareTasks, forKey: .personalCareTasks)
    }

    /// Mirror of `decodeCareAndProximity(from:)`.
    private func encodeCareAndProximity(into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        try container.encode(proximityDisplayName, forKey: .proximityDisplayName)
        try container.encode(showProximityDebugTools, forKey: .showProximityDebugTools)
        try container.encode(allowNearbyRecipeShares, forKey: .allowNearbyRecipeShares)
        try container.encode(recipeShareIncludesNotes, forKey: .recipeShareIncludesNotes)
        try container.encode(workoutShareIncludesWeights, forKey: .workoutShareIncludesWeights)
        try container.encode(recipeShareIncludesPicture, forKey: .recipeShareIncludesPicture)
        try container.encode(allowNearbyClothingShares, forKey: .allowNearbyClothingShares)
        try container.encode(allowConnectByTapping, forKey: .allowConnectByTapping)
        try container.encode(advertiseNameToEveryoneNearby, forKey: .advertiseNameToEveryoneNearby)
        try container.encode(allowNearbyHearts, forKey: .allowNearbyHearts)
        try container.encode(heartsAwayDelivery, forKey: .heartsAwayDelivery)
        try container.encode(allowNearbyPresence, forKey: .allowNearbyPresence)
        try container.encode(allowNearbyFriendState, forKey: .allowNearbyFriendState)
        try container.encode(hasPromptedForPresence, forKey: .hasPromptedForPresence)
        try container.encodeIfPresent(shopLastPublishedDayKey, forKey: .shopLastPublishedDayKey)
        try container.encode(companionName, forKey: .companionName)
        try container.encode(didMigrateCompanionNameToSprout, forKey: .didMigrateCompanionNameToSprout)
    }

    /// Mirror of `decodeWorkoutAndExport(from:)`.
    private func encodeWorkoutAndExport(into container: inout KeyedEncodingContainer<CodingKeys>) throws {
        try container.encode(workoutProfile, forKey: .workoutProfile)
        // Written only when set, so a blob without picker areas keeps its old shape exactly.
        if !workoutProfile.injuryAreaTokens.isEmpty {
            try container.encode(workoutProfile.injuryAreaTokens, forKey: .workoutInjuryAreas)
        }
        if !workoutProfile.unknownInjuryAreaTokens.isEmpty {
            try container.encode(workoutProfile.unknownInjuryAreaTokens, forKey: .unknownWorkoutInjuryAreaTokens)
        }
        if !workoutProfile.injuryEasingTokens.isEmpty {
            try container.encode(workoutProfile.injuryEasingTokens, forKey: .workoutInjuryEasing)
        }
        try container.encode(workoutLocations, forKey: .workoutLocations)
        // Written only when some location has weights, so a blob without any keeps its old shape.
        let locationWeights = WorkoutLocation.weightsValue(for: workoutLocations)
        if !locationWeights.isEmpty {
            try container.encode(locationWeights, forKey: .workoutLocationWeights)
        }
        try container.encodeIfPresent(activeWorkoutLocationID, forKey: .activeWorkoutLocationID)
        try container.encode(workoutProgression, forKey: .workoutProgression)
        try container.encode(customExercises, forKey: .customExercises)
        // Written only when set, so a blob without preferences keeps its old shape exactly.
        if !workoutExercisePreferences.hidden.isEmpty {
            try container.encode(workoutExercisePreferences.hidden, forKey: .workoutHiddenExercises)
        }
        if !workoutExercisePreferences.alternates.isEmpty {
            try container.encode(workoutExercisePreferences.alternates, forKey: .workoutExerciseAlternates)
        }
        try container.encode(workoutSessionLength, forKey: .workoutSessionLength)
        try container.encodeIfPresent(unknownWorkoutSessionLengthToken, forKey: .unknownWorkoutSessionLengthToken)
        try container.encode(workoutWarmUp, forKey: .workoutWarmUp)
        try container.encodeIfPresent(unknownWorkoutWarmUpToken, forKey: .unknownWorkoutWarmUpToken)
        try container.encode(workoutCoolDown, forKey: .workoutCoolDown)
        try container.encodeIfPresent(unknownWorkoutCoolDownToken, forKey: .unknownWorkoutCoolDownToken)
        try container.encode(coachExchangeEnabled, forKey: .coachExchangeEnabled)
        try container.encode(trainerExportIncludesGoal, forKey: .trainerExportIncludesGoal)
        try container.encode(trainerExportIncludesHydration, forKey: .trainerExportIncludesHydration)
        try container.encode(trainerExportIncludesSleep, forKey: .trainerExportIncludesSleep)
        try container.encode(trainerExportIncludesSickness, forKey: .trainerExportIncludesSickness)
        try container.encode(trainerExportIncludesWellbeing, forKey: .trainerExportIncludesWellbeing)
        // Written only once chosen, so every blob saved before keeps its shape exactly.
        try container.encodeIfPresent(workoutWarmUpSets, forKey: .workoutWarmUpSets)
        // Written only once chosen (or while a newer build's token is parked), for the same reason.
        if workoutStrengthFocus != .both { try container.encode(workoutStrengthFocus, forKey: .workoutStrengthFocus) }
        try container.encodeIfPresent(unknownWorkoutStrengthFocusToken, forKey: .unknownWorkoutStrengthFocusToken)
        if workoutPoolLength != .defaultLength { try container.encode(workoutPoolLength, forKey: .workoutPoolLength) }
        try container.encodeIfPresent(unknownWorkoutPoolLengthToken, forKey: .unknownWorkoutPoolLengthToken)
        try container.encodeIfPresent(workoutFoodAware, forKey: .workoutFoodAware)
        try container.encodeIfPresent(bodyProfileSaved, forKey: .bodyProfileSaved)
    }

    /// The split logic (and its defensive bounds) moved to `EnumDecodeCompat.splitRawTokens` when
    /// the tolerant-decode pattern was generalized to the rest of the domain models; kept here as a
    /// private shim so `init(from:)` reads unchanged.
    private static func splitRawTokens<Case: RawRepresentable>(
        _ tokens: [String],
        as type: Case.Type
    ) -> (known: [Case], unknown: [String]) where Case.RawValue == String {
        EnumDecodeCompat.splitRawTokens(tokens, as: type)
    }
}

/// Device-local record of how THIS device resolved its sensitive-surface (period + intimacy) visibility.
/// Lives in a device-local sidecar (never the synced blob — see `FernletStore`), precisely so a
/// mixed-version peer on a pre-gate build can never rewrite or drop it. `resolved == false` is a
/// genuinely fresh device that has never made a determination; a resolved device carries the last
/// explicit/derived values so it can re-assert them when a peer drops the visibility keys.
public nonisolated struct SensitiveVisibilityResolution: Equatable, Sendable {
    public var resolved: Bool
    /// The last resolved explicit `periodTrackingVisible` override (`nil` == "not chosen", which shows it).
    public var periodTrackingVisible: Bool?
    public var intimacyTrackingVisible: Bool

    public init(resolved: Bool = false, periodTrackingVisible: Bool? = nil, intimacyTrackingVisible: Bool = true) {
        self.resolved = resolved
        self.periodTrackingVisible = periodTrackingVisible
        self.intimacyTrackingVisible = intimacyTrackingVisible
    }
}

public extension FernletSettings {
    /// Applies the one-time period-visibility pin/derivation AND the mixed-version fail-closed guard,
    /// gated on a DEVICE-LOCAL resolution marker instead of the synced `didMigratePeriodVisibility` alone.
    /// Returns the reconciled settings, the resolution to persist device-locally, and whether the settings
    /// themselves changed (so the caller can schedule a snapshot save). Pure — no I/O.
    ///
    /// A resolution is only ever minted from EVIDENCE of a real determination, never from a pristine
    /// default state. A fresh install's synthesized missing-record database is indistinguishable from a
    /// carefully-defaulted real blob at the value level, and marking it "resolved" would poison the
    /// sidecar: when the real account blob finally syncs in, a pre-gate blob would be met with a
    /// re-assert of pristine values instead of the migration pin — an existing cycle-tracking user
    /// restoring a new phone would lose the feature on any older build that still hides it by `sex`, the
    /// failure the pin exists to prevent. Evidence is the marker itself (`didMigratePeriodVisibility ==
    /// true` is only ever written at a real determination — see its declaration) or the pin actually
    /// firing below; explicit local choices mint the resolution at their own seam
    /// (`FernletStore.recordSensitiveVisibilityResolution`).
    ///
    /// - Marker present: a build really determined this state. Trust/adopt its values (a real
    ///   cross-device hide/show reaching a resolved device, or a restored post-gate blob resolving a
    ///   fresh one) and refresh the device-local record.
    /// - Fresh device + marker absent + real prior usage (`hasCompletedOnboarding`): a pre-gate user's
    ///   blob — run the one-time migration: pin an existing cycle user visible, so an older
    ///   build that still follows `sex` can't hide the feature.
    /// - Fresh device + marker absent + no prior usage: an undetermined blank slate (the synthesized
    ///   default database, or a first launch that hasn't finished onboarding). Change nothing and stay
    ///   genuinely unresolved, so a later sync-in still gets the branch it deserves.
    /// - Resolved device + marker ABSENT: a pre-gate peer re-encoded the synced blob and dropped the
    ///   visibility keys. Re-assert this device's resolved values (fail-closed) — do NOT let the pin
    ///   re-fire to visible / intimacy default back to visible. The marker is stamped back (and a save
    ///   requested) ONLY when the re-asserted values really deviate from the pristine defaults:
    ///   re-encoding a reconstruction of `(nil, visible)` under a `true` marker would launder the
    ///   key-dropped blob into one an up-to-date HIDDEN peer trusts into re-opening, while writing it
    ///   adds no information any decoder wouldn't reconstruct from the absent keys anyway.
    ///
    /// Residual (documented honestly): a genuinely FRESH device receiving a key-dropped blob cannot
    /// distinguish it from a genuine pre-gate account (the blob carries no provenance and the device has
    /// no sidecar), so the pin fires visible and its marker-stamped save can propagate visible to
    /// devices that had resolved hidden — unchanged from the original pin design. Two narrow cases on
    /// fresh devices: a pre-gate user who never finished onboarding gets no pin (harmless — nothing was
    /// trackable before onboarding), and completing onboarding BEFORE the first account pull writes a
    /// marker-true derive/visible blob that resolved-hidden peers trust (last-writer-wins settings; far
    /// narrower than the automatic first-save race this design closes). The previously documented
    /// residual — a fresh install pulling a pre-gate blob re-asserting pristine values instead of
    /// pinning — is FIXED by staying unresolved on the blank slate.
    func reconcilingSensitiveVisibility(
        deviceLocal: SensitiveVisibilityResolution
    ) -> (settings: FernletSettings, resolution: SensitiveVisibilityResolution, settingsChanged: Bool) {
        var reconciled = self
        var settingsChanged = false
        var resolution = deviceLocal

        if reconciled.didMigratePeriodVisibility {
            // A real determination (the marker is never a passive default) — trust/adopt its values.
            resolution = SensitiveVisibilityResolution(
                resolved: true,
                periodTrackingVisible: reconciled.periodTrackingVisible,
                intimacyTrackingVisible: reconciled.intimacyTrackingVisible
            )
        } else if !deviceLocal.resolved {
            if reconciled.hasCompletedOnboarding {
                // A real user's blob with no determination ⇒ pre-gate (or a pre-gate re-encode): the
                // one-time pin. An explicit value, if one somehow survived, outranks the pin.
                if reconciled.periodTrackingVisible == nil { reconciled.periodTrackingVisible = true }
                reconciled.didMigratePeriodVisibility = true
                settingsChanged = true
                resolution = SensitiveVisibilityResolution(
                    resolved: true,
                    periodTrackingVisible: reconciled.periodTrackingVisible,
                    intimacyTrackingVisible: reconciled.intimacyTrackingVisible
                )
            }
            // else: blank slate — nothing was ever determined; stay genuinely unresolved.
        } else {
            // Mixed-version key-drop on a resolved device: re-assert this device's values fail-closed.
            reconciled.periodTrackingVisible = deviceLocal.periodTrackingVisible
            reconciled.intimacyTrackingVisible = deviceLocal.intimacyTrackingVisible
            let reassertsPristineDefaults = deviceLocal.periodTrackingVisible == nil
                && deviceLocal.intimacyTrackingVisible
            if !reassertsPristineDefaults {
                // A real deviation is worth re-writing under the marker so it propagates (and so a
                // hidden choice repairs the synced blob). A pristine reconstruction is NOT stamped —
                // see the laundering note above.
                reconciled.didMigratePeriodVisibility = true
                settingsChanged = true
            }
            resolution = SensitiveVisibilityResolution(
                resolved: true,
                periodTrackingVisible: reconciled.periodTrackingVisible,
                intimacyTrackingVisible: reconciled.intimacyTrackingVisible
            )
        }
        return (reconciled, resolution, settingsChanged)
    }
}

/// The local user's last explicit decision about the web-nutrition lane. It is part of settings so
/// a device restored from the synced snapshot cannot silently prompt or egress with an old choice.
public nonisolated enum WebNutritionLookupConsent: String, Codable, Sendable, CaseIterable {
    case undecided
    case accepted
    case declined
    case revoked
}

/// The companion-voiced AI availability state shown in Settings (ready/sleepy/resting/off).
///
/// Synced on ``FernletSettings`` with a parked-token side channel; `.off` disables the AI
/// features entirely.
public nonisolated enum AIStatus: String, Codable, Sendable, CaseIterable, Identifiable {
    case ready
    case sleepy
    case resting
    case off

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .ready: "Ready"
        case .sleepy: "Sleepy"
        case .resting: "Resting"
        case .off: "Off"
        }
    }
}

/// A minimal, lossless representation of an arbitrary JSON value — the raw material `FernletSettings`
/// parks for the top-level keys it doesn't yet understand (`parkedUnknownKeys`). It invents no
/// semantics and round-trips through `Codable` verbatim. Integers are held exactly as `Int64` (not
/// coerced through `Double`, which silently corrupts values above 2^53 and re-emits large ids in
/// e-notation that a strict `Int64` decode on a newer build then throws on); non-integral and
/// out-of-`Int64`-range numbers stay `Double`. Kept in this file alongside the only thing that uses
/// it. Mirrors the spirit of `EnumDecodeCompat`: preserve what you can't interpret, re-emit it
/// untouched, never fabricate meaning for it.
public nonisolated enum JSONValue: Codable, Hashable, Sendable {
    case string(String)
    case integer(Int64)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    /// Maximum nesting depth of a parked value.
    ///
    /// R1/R2: decoding a nested value re-enters this initializer through `Codable` — one stack frame
    /// per level — so the depth must be bounded in code, not left to whatever ceiling the underlying
    /// JSON scanner happens to have. No Fernlet build writes a settings value anywhere near this
    /// deep; a blob that does is corrupt or hostile and is rejected rather than walked.
    public static let maxNestingDepth = 64

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard decoder.codingPath.count <= JSONValue.maxNestingDepth else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Parked settings value nested deeper than \(JSONValue.maxNestingDepth)")
        }
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            // Bool BEFORE the number kinds: a JSON bool must not be swallowed as a number (and a JSON
            // number throws when decoded as Bool, so this order is unambiguous for the stdlib JSON coder).
            self = .bool(value)
        } else if let value = try? container.decode(Int64.self) {
            // Int64 BEFORE Double: an integral value within Int64 range is parked exactly, so a 64-bit
            // id/timestamp above 2^53 round-trips without the precision loss (and without the e-notation
            // re-emit) a Double detour would introduce. Fractional or out-of-range numbers throw the
            // Int64 decode and fall through to Double below.
            self = .integer(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "Unsupported JSON value while parking an unknown settings key")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

/// A `CodingKey` that admits any string key — lets `FernletSettings` enumerate the whole top-level
/// container (to find keys with no `CodingKeys` case) and write parked keys back by name. `init(stringValue:)`
/// is non-failable (it satisfies the failable protocol requirement) so the encode site needs no unwrap.
private nonisolated struct DynamicCodingKey: CodingKey {
    let stringValue: String
    let intValue: Int?
    init(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
    init(intValue: Int) { self.stringValue = String(intValue); self.intValue = intValue }
}
