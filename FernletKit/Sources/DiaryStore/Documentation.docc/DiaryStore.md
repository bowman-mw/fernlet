# ``DiaryStore``

The portable diary slice of Fernlet's central store — the pure diary state and pure diary
mutations carved out of the app's `FernletStore` facade into their own SPM module.

## Overview

`DiaryStore` (the module) exists so that the heart of Fernlet — what the user logged today and
on every past day, and how those logs score — can compile against portable layers only. It
declares the ``DiaryStore/DiaryStore`` class and one small value beside it, ``DayScoringInputs``
(below). The class is a `@MainActor` `@Observable`
store owning the diary state (`day`, `settings`, `recentMeals`, `previousJournals`, `memories`,
`goals`, `workshop`, `foodItems`, `recipes`, `dailyScores`, `companionThought`) plus the pure
diary methods — per-day scoring, meal/recipe/workout/planned-recipe logging, sleep/hydration/
personal-care edits, settings toggles, sickness and dismissal flags, onboarding commit, and the
repository-backed past-day reads and writes. The app-side `FernletStore` facade owns a
`DiaryStore` instance, forwards every diary member to it, and keeps the app-only collaborators
(coordinators, proximity, snapshot machinery, HealthKit, the period bridge) on its own side.

In the FernletKit dependency graph (see `FernletKit/Package.swift`, the "Layer 8" target entry)
this module depends only on portable layers: `StoreCore`, `FernletPersistence`,
`LocalPersistence`, `FernletScoring`, `FernletDomainModel`, `FernletFoundation`, and
`FoodCatalog`. It deliberately has **no** edge to any `Private*` sealed store, `CloudKitSync`,
`AIProviders`, `HealthKitGateway`, `ProximityKit`, or `PeriodContextBridge`. Relative to the S3
privacy wall, `DiaryStore` is therefore neither a sealed store nor a walled consumer — it sits
on the portable side, and sealed data reaches it only in stripped or gated form. Two mechanisms
carry that stance in code: every past-day write funnels through the private `mutatePastDay`,
which passes the day through `SanitizedDay` so sealed journal text and every HealthKit-derived
value can never enter the (potentially iCloud-synced) repository blob or a synced row; and the
sensitive gates (`isAdultVerified`, the period/stress scoring adjustments, the sealed-journal id
set) are injected closures whose defaults fail closed — refusal, `.none`, `0`, and empty,
respectively.

HealthKit readings stay on the device that read them (owner decision 2026-09-23 — HealthKit
information is not stored in iCloud). Because the strip removes them from every row, the facade
attaches this device's HealthKit residue cache with `attachHealthKitResidueStore(_:)` (a
`DeviceHealthResidueStoring` from `FernletPersistence`; the file-backed conformer lives in the app
target), and every day this store hands out — the in-memory `day` at attach, on `applyDiarySlice`
and on `advanceCurrentDay`, and `loadDay`/`loadDays`/`loadAllDaysFromRepository` — has that
residue overlaid. The full-history reads also include the days that exist here only because of what
HealthKit reported (their stripped rows are empty, so none is written), which keeps coin accrual,
trends and the sealed-backup fresh-install gate seeing what they saw before. `mutatePastDay` edits
the overlaid day (so the strip still recognizes HealthKit's sleep hours against the context's
marker, and an Apple Health workout import or deletion on a past day is a residue change) and
records the edited day's residue back into the cache before the strip. With no cache attached the
strip still applies — the values are simply not given back.

The body profile follows the same rule (2026-09-23, the follow-up to the day strip): a HealthKit
import of age, sex, height and weight no longer overwrites `settings.userProfile`, which syncs.
`recordHealthImportedBodyProfile(_:)` keeps it in the same device cache and publishes it as the
observable `healthImportedBodyProfile`; `effectiveUserProfile` lays it over the typed profile and
`effectiveSettings` carries that into whole-settings computations — `nutritionTargets` reads it, and
so does the facade's period-visibility default, which stays observation-tracked because the import is
a stored property here. `resetDiary()` drops it and `reloadHealthImportedBodyProfile()` re-reads it
after the HealthKit opt-out emptied the cache.

Day summaries stay on the device that wrote them too (owner decision 2026-10-15): the persisted score
history never carries `daySummaryText` (`FernletSnapshot.storedDailyScores` strips it). The facade
attaches this device's day-summary store with `attachDaySummaryStore(_:)` (a `DeviceDaySummaryStoring`
from `FernletPersistence`; the file-backed conformer lives in the app target), and `dailyScores` has its
summaries overlaid at attach and on `applyDiarySlice` — the store's when it reads, else what the session
already shows, so a locked device does not blank them. `storeDaySummary(_:for:)` and
`invalidateDaySummary(for:)` record into the store. The first attach on a device keeps the summaries an
older build left in the loaded rows (once, through the store's capture marker), and a loaded row that
still carries one schedules a save, so the persisted copy is rewritten without it. The facade's wipe
empties the store.

Construction is two-phase. The facade builds the store with `init` (which filters USDA rows out
of the snapshot's food items and seeds the injected `FoodCatalog`'s user-item index), then calls
`rewireHooks(scheduleSnapshotSave:periodAdjustment:stressModifier:sealedJournalIDs:)` to swap
the placeholder closures for live ones that weakly capture the facade — avoiding an init-order
cycle. A `hooksRewired` flag backs an assert so a constructor that copies the build-then-rewire
pattern but forgets the rewire trips loudly in debug instead of silently dropping every save.

Persistence follows one invariant: this store never writes the snapshot itself. Every mutation
ends in `scheduleSnapshotSave()` (directly or via the `batchSnapshotPersistence` wrapper), which
invokes the facade's debounced `SnapshotSaveCoordinator`. "Today" is the in-memory `day` keyed
by `todayKey`; all other dates round-trip through the injected `FernletRepository`
(`CoreDataFernletRepository` or `LocalFernletRepository`, chosen by the user's storage
preference) via the single write seam `mutateDay(date:_:)`. A process resident across local
midnight rolls over with `advanceCurrentDay(to:)` — the caller must flush the outgoing day's
pending save first, because the rollover only re-keys and reloads.

Concurrency is uniform: the whole target compiles with `defaultIsolation(MainActor.self)`, and
the class is `@Observable`, so observation tracking lives here — the facade marks its own
forwarding property `@ObservationIgnored` and lets SwiftUI views observe this store's state
directly.

**One builder for the scoring inputs** (owner's pick 2026-12-01). `scoringInputs(for:journals:)`
gathers everything `FernletScoring.computeBreakdown` reads for a day into a ``DayScoringInputs``,
and `scoreBreakdown(for:journals:)` scores it. Home's live score (the facade's `score`), every saved
day's score (`dailyHealthScore(for:day:)`, `storeDaySummary(_:for:)`, `invalidateDaySummary(for:)`)
and the background recompute behind the widget all come through it, so they cannot drift apart
again: before this, Home passed the micronutrient gaps and the saved day did not. The gaps arrive
through one more facade hook, `attachScoringNutrientGaps(_:)` (default: none). The builder also
decides the three things the richer sleep score needs: the rating is nil for a sleep log HealthKit
sync created on its own (`FernletDay.sleepLogIsHealthKitShell`), the hours on the log go along for
a night Apple Health has no hours for, and the hours band follows `effectiveUserProfile`'s age
(``DayScoringInputs/sleepHoursBand(forAge:)``; only the band's two numbers go on to
`FernletScoring`). A new scoring input is added in the builder and nowhere else. Each freshly
computed `DailyHealthScore` is stamped with `FernletScoring.formulaVersion`; a stored row is
returned as it was saved.

**The food and exercise readings** (owner's picks 2026-12-01, formula 3) are built the same way.

- *Food* (`DayFoodReading.swift`): ``DayScoringInputs/foodReading(meals:proteinTarget:fibreTarget:energyTarget:)``
  turns the day's meals into ratios and counts, and only those go on to `FernletScoring`. A part is
  unknown when fewer than half the day's meals carry its data. Protein and energy need meals whose
  macros are more than a guess from the name (``DayScoringInputs/carriesDetailedNutrition(_:)``);
  fibre needs the figure on such meals; the food groups need a food with a group stamp
  (`MealComponentSnapshot.foodGroup`, stamped when the meal is logged, from `FoodCatalog`'s
  `PlainFoodGroupMap`). A day typed by name therefore passes an empty reading and scores as it did.
  The energy part reads `scoringEnergyTarget`: the Food tab's calorie target, or estimated
  maintenance under the Weight Management goal, and nil (off) until `bodyProfileIsKnown`: the
  profile was saved once from the editor (`FernletSettings.bodyProfileSaved`, set by
  `markBodyProfileSaved()`), differs from the made-up defaults, or came from Apple Health on this
  device. Past days are measured against today's targets, as Journal's past-day rings are.
- *Exercise* (`DayExerciseReading.swift`): `exerciseDayCall(for:)` asks
  `DerivedSignalFactory.exerciseDayCall(from:dayKey:isSick:)` what the day called for, reading the
  day and the two calendar days before it with the day's own sessions left out, so a session never
  changes what its day called for. A light call is an *earned rest* only when it comes from training
  (two hard sessions or a heavy load) or from resting heart rate and HRV, never from low energy
  alone. A week marked as a deload week never calls for more than light
  (``DayScoringInputs/dayCall(_:inDeloadWeek:)``). ``DayScoringInputs/exerciseSessions(for:goal:)``
  passes each session's level and minutes. An Apple Health import has no level, and nor does a level
  nobody set under a goal that reads it (a strength session logged by hand with no RPE, a planned
  workout), so those score as before. A session saved with no minutes takes the time its own lines
  add up to (`WorkoutSessionTime.estimatedMinutes(ofLogged:goal:)`) when that is a full session,
  and otherwise has no minutes; the estimate is never stored or drawn.
  The two days before today are remembered between reads (Home scores on every draw) and dropped by
  `invalidateExerciseDayCall()`, which the facade calls whenever it rebuilds the derived signals, by
  a past-day edit and by the day rolling over. `restingTodayCounts` (an earned rest day, no session
  logged, not unwell) is what Move's one plain line reads.

## Topics

### The diary store

- ``DiaryStore/DiaryStore``
- ``DayScoringInputs``
