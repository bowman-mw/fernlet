# ``FernletScoring``

The deterministic engines that turn a day's logs into Fernlet's gentle 0–1 wellbeing score, plus the abstract period signals, the stress ("body signals") estimator, and the always-available local fallbacks for meals and workouts.

## Overview

FernletScoring is the numeric heart of Fernlet: pure, stateless functions that map a day's
logged signals — journaling, meals, movement, sleep, hydration, personal care — to the
0–1 daily score that drives the companion. The namespace enum ``FernletScoring/FernletScoring``
(it deliberately shares the module's name) exposes `computeBreakdown` as the single scoring
entry point: it blends six 0–1 component scores under a goal-derived `ScoringWeights` vector
(from ``GoalWeights``), then layers on the gentle modifiers — sickness reweighting, the
``PeriodScoringAdjustment`` leniencies, the capped micronutrient nudge, and the capped
``StressEngine`` nudge — and returns a ``ScoreBreakdown`` that `DiaryStore` persists into each
day's `DailyHealthScore`. `state(for:)` finally bands the score into the companion's
presentation state, and ``CompanionEmotionEngine`` layers the companion's momentary feeling on top.

**Sleep: how it felt comes first** (owner's picks, 2026-12-01). When the caller passes a
``SleepScoringReading``, the sleep part is `feltFirstSleepScore(_:sleepHours:stages:reading:isSick:)`:

- The **tracked score** is what Apple Health's hours and stages say, with no rating in it. Hours are
  measured against a ``SleepHoursBand`` (inside the band 1.0; short of it hours ÷ the lower edge,
  never under 0.3; up to an hour over 0.9; beyond that 0.75). With stages it is 70% hours, 15% deep
  (deep share ÷ 13%, capped at 1) and 15% REM (REM share ÷ 20%, capped at 1). Time awake costs nothing
  for the first 45 minutes, then up to 0.05, reached at 1 hour 45. Without stages it is the hours part
  alone.
- No rating: the tracked score alone. A rating and hours: 60% the rating, 40% the tracked score. A
  rating and no hours: today's score.
- A night rated good or great takes no awake deduction, and nothing is deducted on a sick day.
- The hours on the sleep log (typed by hand) count when Apple Health has none for the night.
- It is **never below today's formula** for the same night (`sleepScore(_:sleepHours:stages:)`: the
  rating, 70/30 with Apple Health's hours, ±0.03 each for the deep and REM shares). So no night scores
  lower than it did, and typed hours can only lift one.

The band is two numbers and nothing else. The app picks it from the person's age group (under 18
years 8 to 10 hours, 18 to 64 years 7 to 9, 65 and over 7 to 8, and 7 to 9 when the age is unknown)
in `DiaryStore`, and the age never enters this module. Today's formula stays in the code for three
readers: it is the floor, it is the breakdown's unweighted `legacySleep` reading
(`legacySleepComponentKey`) that the app's period bridge compares across cycle phases, so the bridge
never mixes two scales, and it is what `recoveryReadinessScore` reads, so the Move readiness line
does not shift. `formulaVersion` (now 3) is saved on each day's `DailyHealthScore`; saved days are
kept as they are, never rescored. Pinned by `RicherSleepScoringTests`, every row of the plan's
table included:

| Night | Today's formula | Richer |
|---|---|---|
| Watch tracked 8 h with good stages, no rating | 0.78 | 1.00 |
| Phone tracked 8 h (no stages), no rating | 0.72 | 1.00 |
| Rated good, 7.5 h, good stages | 0.92 | 0.92 |
| Rated great, 6.2 h, 70 min awake | 1.00 | 1.00 |
| Rated poor, but 8 h with good stages | 0.60 | 0.61 |
| Rated ok, 5.5 h, 90 min awake | 0.61 | 0.66 |
| No rating, 5.5 h, 90 min awake | 0.61 | 0.74 |
| Rated ok, typed 8 h by hand | 0.60 | 0.76 |
| Rated good, nothing tracked or typed | 0.80 | 0.80 |

**Food: enough first, then what it was** (owner's picks, 2026-12-01). When the caller passes a
``FoodScoringReading``, the food part is `richerFoodScore(mealCount:reading:)` with the micronutrient
nudge still on top:

- **Enough** earns up to 0.75: whichever is higher of the meals logged (1 meal 0.25, 2 meals 0.60,
  3 or more 0.75) and 0.75 × (the day's energy ÷ 70% of the energy target, capped at 1). Eating less
  never scores below the meals reading, and going over changes nothing. The energy reading is off
  (nil) until the app knows the body profile was entered, and under the Weight Management goal the
  app passes the ratio to maintenance, not to the reduced target.
- **Quality** earns the other 0.25: protein 0.10 (the day's protein ÷ 80% of the protein ring's
  target, capped), variety 0.08 (distinct food groups ÷ 4, capped, over six plain groups) and plants
  and fibre 0.07 (the average of fibre ÷ 80% of the fibre target, capped, and "a vegetable or a
  fruit was in the day"; when one of the two is unknown, the other alone).
- A part the app could not read is nil and counts as 0.6, so a day typed by name scores exactly what
  it did: 0.25 × 0.6 is the 0.15 between the two meal ladders. A day with every part unknown is the
  earlier ladder itself, to the last bit.
- Every part is one-sided: more protein, more food groups, more fibre or more energy never lowers
  the score. A day logged in detail but thin can score below the same day typed by name; the owner
  accepted that.

Only ratios and counts arrive here. The grams, the targets, the body profile and the food catalog
stay in `DiaryStore`, and no calorie figure is drawn anywhere because of this. Pinned by
`RicherFoodScoringTests`, every row of the plan's table included:

| Day | Earlier formula | Richer |
|---|---|---|
| 3 meals, typed by name only | 0.90 | 0.90 |
| 3 catalog meals: protein ring full, 4 food groups, plenty of plants | 0.90 | 1.00 |
| 3 catalog meals: low protein, 1 food group, no plants | 0.90 | 0.80 |
| 2 meals, both strong | 0.75 | 0.83 |
| 2 meals, typed by name only | 0.75 | 0.75 |
| 1 meal, strong | 0.40 | 0.39 |
| 1 meal, typed by name only | 0.40 | 0.40 |

**Exercise: by goal, by what the day called for, and rest counts when earned** (owner's picks,
2026-12-01). When the caller passes an ``ExerciseScoringReading``, the exercise part is
`richerExerciseScore(workoutCount:steps:activeEnergyKilocalories:exerciseMinutes:reading:)`:

- The reading carries an ``ExerciseDayCall`` (earned rest, light, moderate, hard, or nil when
  nothing is known), an ``ExerciseGoalFamily`` and one ``ExerciseSessionReading`` per session. The
  app works the call out from its readiness rules; no cycle phase goes into it.
- **No session.** On an earned rest day 0.85, or 0.95 with a walk-level day. Otherwise the earlier
  score (0.45 plus the activity bonus), except that a very active day is 0.85 for the general goals
  and a walk-level day is 0.90 for the recovery goal.
- **A session under 15 minutes** reads as movement: 0.60, or the day's activity score when higher.
- **A session of 15 minutes or more**, by family. Training goals (strength, sports prep,
  bodybuilding): 1.0 at the level the day called for, 0.90 harder, 0.80 lighter. General goals
  (wellness, exploring, mental health, weight management): 1.0. The recovery goal: 1.0 for a light
  session or for any session on a rest or light day, otherwise 0.90.
- **A session whose level or length is unknown** (an Apple Health import, a log with no minutes)
  scores exactly as the earlier formula did, activity bonus included. So does a training goal's
  session on a day with no call.
- With several sessions the best one counts, so one more session never lowers the day. On a sick
  day exercise still carries no weight.

Pinned by `RicherExerciseScoringTests`, every row of the plan's table included:

| Day | Earlier formula | Richer |
|---|---|---|
| Session at the level the day called for | 0.90 | 1.00 |
| Same, plus an active day | 1.00 | 1.00 |
| Hard session on a day that called for light | 0.90 | 0.90 |
| Light session on a day that called for hard (training goal) | 0.90 | 0.80 |
| 8-minute logged session | 0.90 | 0.60 |
| Rest day after two hard sessions, quiet day | 0.45 | 0.85 |
| Rest day after two hard sessions, went for a walk | 0.60 | 0.95 |
| No session, nothing calling for rest, quiet day | 0.45 | 0.45 |
| No session, 10,000 steps (general goal) | 0.70 | 0.85 |
| Recovery goal, a walk-level day, no session | 0.60 | 0.90 |

The earlier food and exercise formulas stay in the code, as the earlier sleep formula does: each is
its part when no reading is passed, and each rides along as an unweighted entry (`legacyMeal`,
`legacyWorkout`; `legacyMealComponentKey`, `legacyWorkoutComponentKey`) that the app's period bridge
compares across cycle phases, so the bridge never mixes two scales. `formulaVersion` is 3 with all
three richer parts. `RicherScoringInputsTests` pins what the app passes: the day call and its reason,
which sessions have a known level, which meals carry data, the never-entered body profile, Weight
Management against maintenance, and the bridge reading the earlier values.

**Journaling is scored by habit, not by feeling** (owner decision, 2026-09-23). Any written journal
entry earns the same journal component — `journalEntryScore`, the top of the retired tag scale —
whatever its feeling tag, and a day with no entry keeps `noJournalEntryScore` (0.55), so writing about
a hard day can never score below not writing. **A check-in counts half** (owner decision, 2026-09-24):
a day whose only entries are one-tap mood check-ins (`isCheckInOnly(_:)`: every entry marked
`isQuickMood` with no text) earns `checkInOnlyScore`, half the credit above not journaling
(0.55 + 0.45 / 2 = 0.775), so a check-in still beats writing nothing; one written entry that day earns
the full credit. The tag survives only as the breakdown's unweighted `mood` reading
(`journalMoodScore(for:)`, the retired values exactly, check-in or not), which the app's period
bridge reads to learn which cycle phases are personally harder; it never enters the overall score.
Pinned by `JournalScoringParityTests`.

**Companion emotions** (owner decision 2026-09-24) are a presentation LAYER over the state, never
a new state. ``CompanionEmotionEngine`` derives the companion's momentary feeling — happy, sad, tired,
sleepy, asleep, hungry, thirsty, loved, comforted, playful, calm or a little frazzled (the `CompanionEmotion`
tokens live in `FernletDomainModel`) — as a pure function of ``CompanionEmotionInputs`` (today's
band, the latest journal tag, the mood trend, the last meal, the water, a friend's heart, the opt-in
body signals, a recent pet, the person's ``CompanionSleepWindow``) and a caller-supplied instant. The
first rule of ``CompanionEmotionEngine/precedence`` that fires decides:

| # | Rule | Shows | Fires when |
|---|---|---|---|
| 1 | `asleep` | asleep | inside the sleep window, past the 30-minute wind-down |
| 2 | `unwell` | — (the sick face) | today is marked unwell |
| 3 | `bedtime` | sleepy | inside the sleep window (the wind-down) |
| 4 | `held` | comforted | gentle day, and a heart is glowing or the companion was just petted |
| 5 | `hardDay` | sad | today's latest entry is tagged hard |
| 6 | `tiredDay` | tired | today's latest entry is tagged tired |
| 7 | `tense` | frazzled | body signals read tense, band thriving or okay |
| 8 | `petted` | playful | petted in the last few minutes, day not gentle |
| 9 | `hunger` | hungry | cues on, waking hours, band not resting, no meal for a while |
| 10 | `thirst` | thirsty | cues on, waking hours, band not resting, water behind pace |
| 11 | `heart` | loved | a friend's heart is glowing, day not gentle |
| 12 | `brightDay` | happy | today's latest entry is tagged bright or good |
| 13 | `lowBand` | tired | band tired or resting |
| 14 | `calmBody` | calm | body signals read calm, band thriving or okay, day not gentle |
| 15 | `thriving` | happy | band thriving, day not gentle |

*Asleep* (owner decision 2026-10-21) begins ``CompanionSleepWindow/windDownMinutes`` (30) after
bedtime and lasts until the wake time. It sits above even the unwell flag because an asleep companion
shows nothing of the day: renders draw it in a neutral night colour with no state word or care bar
(`CompanionEmotion.hidesTheDay`), and it is the one emotion the Lock Screen may draw.

A *gentle day* (``CompanionEmotionInputs/isGentleDay``) — tagged hard or tired, or no entry yet and a
mood trend that needs gentleness — never yields a happy-looking emotion; sad only ever mirrors a day
the person tagged hard, never a low score or a missing log. Hunger and thirst come from LOGGING gaps,
so they are bounded to waking hours minus a quiet evening, silent when unwell or resting, and switched
off by the person's cue setting. ``CompanionEmotionEngine/timeline(for:dayContaining:calendar:)``
turns the same rules into a time-stable, whole-second timeline for the widget (one WidgetKit entry per
moment, each moment scoped to its own local day), built from ``CompanionEmotionInputs/widgetSafe``
inputs so the body-signal, heart and petting emotions never leave the app. Nothing here is persisted
or synced; the emotion never reaches the friend wire, an export, or `DailyHealthScore`. Pinned by
`CompanionEmotionEngineTests`. The band the feeling reads is the DRAWN one (owner's pick 2026-12-01): a
friend's gold heart lifts it while it lasts, so
``CompanionEmotionEngine/timeline(for:dayContaining:bandChanges:calendar:)`` follows each
``CompanionBandChange`` — a heart fading drops the band, and the feeling with it, at that instant
(`SproutStateMapFixesTests`).

The module's governing invariant is **identity-preserving determinism**: every optional
refinement (HealthKit sleep stages and activity, nutrient gaps, period adjustment, stress
modifier, the sleep, food and exercise readings) defaults to an identity value, so a call supplying only the original inputs
reproduces the original scores byte-for-byte, and every additive nudge is clamped so no single
modifier can dominate the weighted sum. There is no I/O, no clock reads inside the math, no
persistence, and no crypto here — callers assemble the inputs and persist the outputs
(`DailyHealthScore`, the device-local stress sidecar). Everything is a nonisolated static or a
`Sendable` value type: the target opts out of `defaultIsolation(MainActor.self)` in
`FernletKit/Package.swift`, so the engines are callable from any isolation context.

**Position in the graph and the S3 wall.** FernletScoring is a Layer-1 target depending only on
`FernletFoundation` and `FernletDomainModel`. It sits *below* the S3 privacy wall and is
imported on both sides of it: by the walled `AIProviders` target and the protected-side
`PeriodContextBridge`, as well as by `LocalPersistence`, `StoreCore`, `DiaryStore`, and
`FoodCatalog`. Because a walled consumer can import this module, **nothing sealed may ever
appear here** — which is exactly why the period types in this module are abstract.
``PeriodPhaseSignal``, ``PeriodSignalStrength``, and ``PeriodScoringAdjustment`` form the
sanctioned egress *vocabulary* for cycle data: they carry coarse enums only (never a date,
count, or confidence), the raw→abstract conversion from the sealed `CyclePhase` lives up in
`PeriodContextBridge` where the sealed store is visible, and `.none` is a strict identity. For
the same reason ``StressEngine`` deliberately accepts no cycle/period inputs at all — a
stress engine that consumed cycle phase would open a second egress path for menstrual data —
and instead tolerates luteal-phase HRV noise as estimation error its gentle copy absorbs.

The stress subsystem is a self-contained pipeline within the module: the caller (the app-side
stress service, fed by the HealthKit gateway) assembles a window of ``StressDaySample``s;
``StressEngine`` builds personal `MetricBaseline`s, combines per-metric z-scores, smooths them
with a heavy EWMA, and classifies the result into ``StressState`` — with a cold-start floor
(no output below 7 valid HRV days), a sustained-deviation requirement for `.needsCare`, and
confounder annotations (``StressAnnotation``) that cap rather than alarm. ``StressProvider``
is the seam future cross-vendor providers will plug into (nothing conforms yet). The output
``StressAssessment`` feeds back into scoring only as the tightly clamped modifier.

Finally, the module carries the deterministic local fallbacks that keep Fernlet fully
functional with AI off, resting, or failed: ``MealParser`` (keyword-heuristic meal estimation,
the bottom rung of the meal-analysis ladder), ``WorkoutPlanner`` (starter fitness goals and an
energy-matched session), ``WorkoutSuggestionLibrary`` (hand-written suggestion templates), and
``FernletVoice`` (the companion's consistent, gentle copy for every AI-degraded moment).
The behavior is pinned by `FernletTests` — notably `PeriodAwareScoringTests`,
`StressEngineTests`, `HealthKitScoringTests`, `RicherSleepScoringTests`, `RicherFoodScoringTests`,
`RicherExerciseScoringTests` and `RicherScoringInputsTests`.

**Localization** (Spanish round step 2, 2026-10-20). The module owns a `Localizable.xcstrings`, and
every lookup passes `bundle: .module`. ``FernletVoice``'s lines are display copy (`fernletVoice.*`).
The workout fallbacks' notes and the starter goals are composed in the device's language
(`workoutFallback.*`), as the planner's own notes are: they are stored on the row or the goal and
drawn as stored, and nothing compares them. A line that describes the user agrees with them
(gendered-address lane, 2026-10-21): ``FernletVoice/message(for:addressing:)`` and
``WorkoutSuggestionLibrary/suggestions(for:intensity:addressing:)`` take the user's term of address,
and the retry banner's "when you are ready" and Balanced Strength Circuit's "feel grounded" resolve
through FernletDomainModel's `AddressedCopy` with a resource built against this module's bundle. The fallback workouts' NAMES are tokens: a taken
suggestion is saved under its frozen `WorkoutFallbackName` (FernletDomainModel, where the draw-time
mapping lives), and screens draw it through `Workout.displayedName`. Their exercise lines are plan
text and stay English. **The travel-day session** (World-Airports-Spec §13.2, 2026-10-31):
`WorkoutPlanner.travelDayPlan(locationName:)` and `suggestion(energy:goal:context:goals:travelDay:)` are
chosen by one yes/no the app works out; "Travel-day reset" is a frozen `WorkoutFallbackName`, its eight
moves are bundled catalog names, and its one reason line comes from `WorkoutFallbackCopy`. No flight,
airport, time or place reaches this module. ``MealParser``'s "Meal" default name and "Estimated locally…" note are stored
meal text the food log draws verbatim, so they stay English until that draw site maps them. No
derived-signal or readiness phrasing lives here (that is `LocalPersistence`'s `DerivedSignalFactory`,
whose values six gates compare). Pinned by `LocalizationBoundaryTests.frozenFallbackWorkoutNames`.

## Topics

### Daily scoring

- ``FernletScoring/FernletScoring``
- ``ScoreBreakdown``
- ``GoalWeights``
- ``SleepScoringReading``
- ``SleepHoursBand``
- ``FoodScoringReading``
- ``ExerciseScoringReading``
- ``ExerciseSessionReading``
- ``ExerciseDayCall``
- ``ExerciseGoalFamily``

### Period-aware adjustment (sanctioned egress vocabulary)

- ``PeriodScoringAdjustment``
- ``PeriodPhaseSignal``
- ``PeriodSignalStrength``

### Stress ("body signals")

- ``StressEngine``
- ``StressDaySample``
- ``StressAssessment``
- ``StressState``
- ``StressAnnotation``
- ``StressConfidence``
- ``StressProvider``

### Companion emotions (presentation only)

- ``CompanionEmotionEngine``
- ``CompanionEmotionInputs``
- ``CompanionEmotionRule``
- ``CompanionEmotionMoment``
- ``CompanionBandChange``
- ``CompanionSleepWindow``
- ``CompanionBodySignal``

### Local fallbacks and companion voice

- ``MealParser``
- ``WorkoutPlanner``
- ``WorkoutSuggestionLibrary``
- ``FernletVoice``
