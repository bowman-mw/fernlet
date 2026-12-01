# Richer food, exercise and sleep scores — plan (2026-12-01)

**Status: a plan for the owner to pick from. Nothing here is built, and no scoring code changes
until the picks are in.** Picks page: <https://claude.ai/artifact/MEL5hYk6Jzh4UUbFyWcSvX> (one card per
decision below; card ids are in brackets, like `[SC-food]`).

The spec describes richer food, exercise and sleep scores than the app ships
(`Docs/FernletSpecificationV3.md` L257-258 and L360-362). On Decision Desk II the owner wrote
"Unsure. I do like the old spec" and picked "Plan the richer scoring". This is that plan. It was
checked against `origin/main` f68dd3cc.

What the spec says:

- **Food** (L360): "Food uses macros, variety, healthiness, sufficiency, and micronutrient
  coverage. Overshooting macros does not punish."
- **Exercise** (L361): "Exercise gives a baseline floor for any movement and adjusts intensity
  match by goal and recovery context."
- **Sleep** (L257-258, L362): "With stages: weighted total of sleep duration, deep ratio, REM
  ratio, and awakening penalty. Without stages: fallback to total sleep hours divided by age
  target."

## What ships today

All in `FernletKit/Sources/FernletScoring/Scoring.swift`. Each part is a number from 0 to 1.

| Part | Today's formula | Lines |
| --- | --- | --- |
| Food | Meals logged only: 1 meal 0.40, 2 meals 0.75, 3 or more 0.90. A small micronutrient nudge on top (−0.05 to +0.03). Macros, variety and what the food was play no part. | :435-437, :525-534 |
| Exercise | 0.90 if a workout was logged, 0.45 if not. An active day adds a bonus from steps, active energy or exercise minutes (up to +0.10 with a workout, +0.25 without). Intensity, length, goal and recovery play no part. | :295-316 |
| Sleep | The person's own rating (great 1.0, good 0.8, ok 0.6, poor 0.35, no rating 0.6). When Apple Health has hours: 70% rating + 30% a duration factor (7–9 h ideal). ±0.03 each for deep and REM share. Time awake and age play no part. | :244-289 |

The six parts (journal, food, exercise, sleep, water, care) are then blended by the goal's weights
(`GoalWeights.forGoal`, :95-118). Food is 18–30% of the day, exercise 8–30%, sleep 18–32%,
depending on the goal.

### Three things the survey found (they matter whatever is picked)

1. **Home and the saved day use slightly different inputs.** The live score on Home passes the
   micronutrient gaps (`FernletStore.swift:1303`). The score saved for a past day does not
   (`DiaryStore.swift:285-310`), so the micronutrient nudge is always zero on saved days. The same
   day can read a point or so differently on Home and in Journal. `[SC-same-inputs]`
2. **Hours typed by hand never reach the sleep score.** Both call sites pass only Apple Health's
   hours (`body?.sleepHours`). A person who types "8 h" and rates the night "ok" scores 0.60, the
   same as typing nothing. `[SC-typed-hours]`
3. **A well-tracked night with no rating is capped low.** With no rating the base is 0.6, so a
   watch-tracked 8 h night with good stages scores 0.78 at most. The tracked data is mostly wasted.
   (Fixed by either richer sleep option below.)

## What a richer score can read (all already on the phone)

| Wanted by the spec | What Fernlet has | Gaps |
| --- | --- | --- |
| Macros | Every meal carries protein, carbs, fat and alcohol grams (`Macros`). The Food rings already have a protein target and a fibre target (`NutritionTargetCalculator`, which follows the goal). | A meal typed by name only has keyword-guessed macros (`MealParser`). |
| Variety | Meals built from the catalog carry their foods (`componentSnapshots`, each with a `foodItemId`). The catalog knows each food's USDA food group. | The meal does not store the food group, and a meal typed by name has no foods at all. |
| Healthiness | Fibre is in the micronutrient snapshot. Fruit and vegetables can be told from the food group. | There is no processing level (NOVA or similar) anywhere in the bundled USDA data. Not proposed. |
| Sufficiency | Meals logged. A calorie target also exists in code. | Spec L81, L350 and L1227 rule out calorie targets, so this plan never scores calories (see `[SC-food-enough]`). |
| Micronutrients | Already built: `MicronutrientGapAnalyzer`, 11 nutrients, the capped nudge. | None. Unchanged in every option. |
| Sleep stages, awake time | Apple Health gives hours, deep, core and REM minutes and **minutes awake** (`SleepStagesData.awakeMinutes`, read today and unused). | The number of wake-ups, bedtime and wake time are not stored. "Awakening penalty" can only mean minutes awake. |
| Age target | Age is in the typed body profile (default 30) and, on the phone only, from Apple Health's birth date (`DeviceHealthBodyProfile`). | No sleep-goal setting. Not needed. |
| Intensity | Each logged workout has light / moderate / hard (from the effort or RPE slider), minutes, and for strength the sets done. | A workout imported from Apple Health is always stamped "moderate". Its real intensity is unknown. |
| Recovery context | The readiness line on Move ("ready for light / moderate / hard", `DerivedSignalFactory.intensityReadiness`) already weighs the last 3 days' training load, hard sessions, energy, and resting heart rate and HRV when a watch supplies them. The bodybuilding goal has deload weeks (`BodybuildingDeloadRule`). | Readiness does not say *why* it chose "light" (after training, or just low energy). The build would pass the reason along. |
| Goal | `settings.selectedGoal`, eight goals. | A planned workout has no intensity of its own. |

None of this is behind the S3 wall. See "The S3 wall" below.

## Rules every option keeps

- **Gentle care over optimisation.** No streaks, no targets shown, no new numbers on screen. The
  app shows one care score and the hearts today, never a per-part number, and that stays.
- **Overshooting never punishes.** Every new part is one-sided: more protein, more food groups,
  more sleep inside the band, or a harder session than the day called for never lowers anything.
- **Missing data never punishes.** A part Fernlet cannot read (a meal typed by name, a night with
  no watch) adds nothing and takes nothing, the same rule the micronutrient nudge already follows.
- **Calories and body data are never scored and never shown.** The protein and fibre figures used
  are the ones the Food rings already draw. Age only picks a sleep band and is never displayed.
- **Sick days are untouched.** Exercise still drops to zero weight and moves 50% to sleep, 30% to
  water, 20% to care (`ScoringValueTypes.swift:48-57`), and the water target still rises 20%.
- **Journaling is untouched.** Any written entry scores the same, whatever the day was like.
- **The goal weight table is untouched** (closed 2026-11-12; the spec table matches the code).
- **The bands are untouched**: Thriving from 0.75, Okay from 0.50, Tired from 0.25, Resting below.
- **Gold hearts, the period softening and the body-signals nudge are untouched.**

## Food `[SC-food]`

The parts, each from 0 to 1:

- **Protein**: the day's protein ÷ 80% of the protein ring's target, capped at 1. A ring that is
  four-fifths full is a full mark, and going over changes nothing. The target already follows the
  goal (strength, sports prep and bodybuilding ask for more), so this is how the goal shapes food.
- **Variety**: distinct food groups in the day's catalog foods ÷ 4, capped at 1. Six plain groups:
  vegetables, fruit, grains, protein foods, dairy and alternatives, beans and nuts.
- **Plants and fibre**: the average of "fibre ÷ 80% of the fibre target, capped at 1" and "a
  vegetable or a fruit was in the day (1 or 0)". If fibre is unknown, the second alone.
- **Enough**: meals logged, as today.
- **Micronutrients**: the existing nudge, unchanged.

A part is *unknown* when fewer than half the day's meals carry the data it needs.

### Option A — adds only (recommended) · size M

Today's meal score stays as the floor. Each known part adds a little:

`food = today's meal score + 0.04 × protein + 0.03 × variety + 0.03 × plants`, capped at 1.

No day can score lower than it does now. The cost of that promise is reach: three meals already
earn 0.90, so the richer parts move food by at most 0.10, which is two to three points of the whole
day. It changes what the score means more than it changes the number.

### Option B — rebalanced · size M to L

Meals earn up to 0.75 (1 meal 0.25, 2 meals 0.60, 3 or more 0.75). The parts earn the other 0.25
(protein 0.10, variety 0.08, plants 0.07). An unknown part counts as 0.6, so a day typed by name
scores exactly what it does today.

The richer parts matter more, and a day with detailed but thin meals can score lower than today
(0.90 → 0.80 in the table). That is the catch: logging in detail can cost points that typing a
name would have kept. Every food number the tests pin changes.

### Option C — keep the simple score · size S (spec text only)

Amend spec L360 to describe meals-logged plus the micronutrient nudge.

| Example day | Today | A adds only | B rebalanced |
| --- | --- | --- | --- |
| 3 meals, typed by name only | 0.90 | 0.90 | 0.90 |
| 3 catalog meals: protein ring full, 4 food groups, plenty of plants | 0.90 | 1.00 | 1.00 |
| 3 catalog meals: low protein, 1 food group, no plants | 0.90 | 0.92 | 0.80 |
| 2 meals, both strong | 0.75 | 0.84 | 0.83 |
| 2 meals, typed by name only | 0.75 | 0.75 | 0.75 |
| 1 meal, strong | 0.40 | 0.45 | 0.39 |
| 1 meal, typed by name only | 0.40 | 0.40 | 0.40 |

### Two smaller food calls

- **"Enough food" `[SC-food-enough]`.** Recommended: meals logged is the only "enough" signal, and
  calories never enter the score. The alternative (a one-sided "ate at least about 70% of the
  energy target" part) would make the care score depend on a calorie target, which the spec rules
  out three times and which sits badly with the weight-management deficit. Size L, not recommended.
- **How variety is read `[SC-food-variety]`.** Recommended: food groups, stamped on each food when
  the meal is logged (a small additive field on `MealComponentSnapshot`, a frozen English token).
  Older meals and typed-by-name meals have no stamp and add nothing. Cheaper alternative (size S):
  count distinct meal names over three days, which reads "chicken salad" and "chicken caesar" as
  variety. Or leave variety out.

## Exercise `[SC-exercise]`

"What the day called for" is the readiness line Move already shows (light, moderate or hard). In
a bodybuilding deload week it is never more than light. A **rest day** here means the day called
for light *because of training* (two hard sessions or a heavy load in the last three days), or
because the watch's resting heart rate and HRV say recover.

### Option A — rest counts, and fitting the day is a full score (recommended) · size M

Today's exercise score stays as the floor. Two rules on top:

1. **Rest counts.** No workout on a rest day scores 0.85, or 0.95 with a walk-level day (the first
   activity tier: 6,000 steps, 15 exercise minutes or 250 active kcal). Today that day scores 0.45
   to 0.70.
2. **Fitting the day is a full score.** A logged session at the level the day called for scores
   1.0. Today it is 0.90 unless the day was also active.

Going harder than the day called for scores as today, never less. A workout whose intensity is
unknown (imported from Apple Health) scores as today. The goal enters through readiness and the
deload weeks; the weight table is not touched.

This is the option that most changes how a day feels. For a strength goal, exercise is 28% of the
day, so a rest day after training moves from 74 (Okay) to 88 (Thriving) in the whole-day table
below. That is the point of it: resting on purpose stops looking like a missed day.

### Option B — a full goal-by-level table · size L

Everything in A, plus: what a "full day" is depends on the goal family (training goals need the
called-for level; general goals accept any session or a very active day; the recovery goal accepts
any gentle movement), session length counts (under 15 minutes reads as movement, not a session),
and a session lighter than a training goal called for scores 0.80. No floor, so some days score
lower than today. It also wants real intensity for Apple Health workouts, which means new Health
reads. More moving parts, more to explain, and it leans on intensity data that is often a guess.

### Option C — keep the simple score · size S (spec text only)

Amend spec L361 to describe workout-logged plus the activity bonus.

| Example day | Today | A | B |
| --- | --- | --- | --- |
| Session at the level the day called for | 0.90 | 1.00 | 1.00 |
| Same, plus an active day | 1.00 | 1.00 | 1.00 |
| Hard session on a day that called for light | 0.90 | 0.90 | 0.90 |
| Light session on a day that called for hard (training goal) | 0.90 | 0.90 | 0.80 |
| 8-minute logged session | 0.90 | 0.90 | 0.60 |
| Rest day after two hard sessions, quiet day | 0.45 | 0.85 | 0.85 |
| Rest day after two hard sessions, went for a walk | 0.60 | 0.95 | 0.95 |
| No session, nothing calling for rest, quiet day | 0.45 | 0.45 | 0.45 |
| No session, 10,000 steps (general goal) | 0.70 | 0.70 | 0.85 |
| Recovery goal, a walk-level day, no session | 0.60 | 0.60 | 0.90 |

### One smaller exercise call: when does rest count? `[SC-exercise-rest]`

- **Recommended: earned rest only**, as defined above: rest after work.
- **Also when energy is low.** Readiness also says "light" after bad sleep with no training at
  all. Counting that as a rest day is kinder on a rough day, but a person who rarely moves and
  sleeps badly would score 0.85 for exercise most days, and the part would stop meaning movement.
- **The day after any workout.** Simplest to explain, ignores how hard the session was.

## Sleep `[SC-sleep]`

The **tracked score** the spec describes, built from what Apple Health gives:

- **Hours against the age band.** Inside the band 1.0. Short: hours ÷ the band's lower edge, never
  under 0.3 (6 h against 7 is 0.86). Up to an hour over 0.9, beyond that 0.75, as today. Bands
  (the usual public-health ones): 14–17 years 8–10 h, 18–64 years 7–9 h, 65 and over 7–8 h.
- **With stages:** 70% hours + 15% deep (deep share ÷ 13%, capped at 1) + 15% REM (REM share ÷
  20%, capped at 1).
- **Time awake:** the first 45 minutes cost nothing. Beyond that, up to −0.05, reached at 1 h 45.
- **Without stages:** the hours part alone.

### Option A — how it felt comes first (recommended) · size M

- No rating, tracked night: the tracked score alone (today a flat 0.6 base).
- Rating and hours (tracked or typed): 60% the rating + 40% the tracked score (today 70/30 against
  hours only).
- A night rated good or great never takes the awake deduction. The person's word wins.
- Rating only: as today.
- Never lower than today's score for the same night.

### Option B — the spec, word for word · size M

When Apple Health has the night, the tracked score decides and the rating is ignored. The rating
counts only when nothing was tracked. A night the person rated "poor" can score 1.00, and a night
rated "great" can score below it. The app's current comment calls the rating "the user's felt
experience" and keeps it primary on purpose; this reverses that.

### Option C — keep the simple score · size S (spec text only)

Amend spec L257-258 and L362 to describe rating + 70/30 hours + the small stage nudges.

| Example night | Today | A felt first | B spec |
| --- | --- | --- | --- |
| Watch tracked 8 h with good stages, no rating | 0.78 | 1.00 | 1.00 |
| Phone tracked 8 h (no stages), no rating | 0.72 | 1.00 | 1.00 |
| Rated good, 7.5 h, good stages | 0.92 | 0.92 | 1.00 |
| Rated great, 6.2 h, 70 min awake | 1.00 | 1.00 | 0.90 |
| Rated poor, but 8 h with good stages | 0.60 | 0.61 | 1.00 |
| Rated ok, 5.5 h, 90 min awake | 0.61 | 0.66 | 0.74 |
| No rating, 5.5 h, 90 min awake | 0.61 | 0.74 | 0.74 |
| Rated ok, typed 8 h by hand (hours ignored today) | 0.60 | 0.76 | 1.00 |
| Rated good, nothing tracked or typed | 0.80 | 0.80 | 0.80 |

### Two smaller sleep calls

- **Time awake `[SC-sleep-awake]`.** Recommended: the small capped deduction above, waived on a
  night rated good or great and on a sick day. Alternative: no deduction at all, because broken
  nights are mostly not a choice (a baby, shift work, insomnia). Under option A the deduction can
  only shrink a lift, never push a night below today's score, so the recommended form is safe;
  dropping it is also a fair call.
- **Age band `[SC-sleep-age]`.** Recommended: use the band for the person's age (Apple Health's
  birth date on the phone, else the typed age), and 7–9 h when the age is unknown. Only teenagers
  and people 65 and over see any difference from today. Alternative: 7–9 h for everyone.

## Whole days

Journal written, 6 of 8 water, 3 of 5 care. "Proposed" is option A for all three parts.

| Day | Today | Proposed |
| --- | --- | --- |
| Strength goal: rest day after two hard sessions, 3 strong catalog meals, rated good | 74 Okay | 88 Thriving |
| Wellness goal: the same day | 77 Thriving | 87 Thriving |
| Wellness: watch tracked 8 h, no rating; 3 meals by name; a walk | 80 Thriving | 84 Thriving |
| Wellness: 1 meal by name, no session, rated poor, nothing tracked | 56 Okay | 56 Okay |
| Wellness: everything strong (session fits, 3 strong meals, rated good 7.5 h) | 88 Thriving | 92 Thriving |

The numbers in every table come from one small calculator that mirrors `Scoring.swift` and the
formulas above. The build turns each row into a test (see "Tests").

## Past days `[SC-past]`

How saved days work today: a day's score is saved once (by the overnight summary pass, for days
with a meal or a workout) and then kept. It is rescored only when that day's meals or workouts are
edited (`DiaryStore.invalidateDaySummary`). Nothing on a saved day says which formula made it. The
website says "The day you've already saved never changes." Saved days are read by Journal's past
days, both exports (the overall score only), the bodybuilding calendar, and the period bridge.

- **Recommended: keep saved days as they are.** The new formulas apply from the day they ship. A
  past day that is edited later is rescored with the current formula, as edits already do. Each
  saved day gains a small formula number so the two kinds can be told apart. Size S.
- **Rescore every saved day once.** History would read as if the new formulas had always applied.
  It cannot be done faithfully: a past day's Apple Health readings exist only on the phone that
  read them, and readiness "as of that day" would have to be rebuilt. Exported scores would
  change. Size L.
- **Rescore the last 14 days only.** A middle path with the same faithfulness problem on a
  smaller scale. Size M.

**The period bridge needs care under every option.** It compares each cycle phase's average sleep,
exercise and food *part* scores with the person's own all-phase average, and a difference of 0.06
is enough to call a phase harder (`PeriodPhaseTrendEngine.swift:127`). A formula change in the
middle of its history would look like a change in the person. The fix has a precedent: when
journaling was flattened on 2026-09-23, the old reading was kept as an unweighted `mood` entry for
the bridge. Here the saved day keeps the *old-formula* sleep, exercise and food readings as
unweighted entries, and the bridge goes on reading those. Under the "adds only" options the old
formula is computed anyway, as the floor, so this costs nothing extra.

## Bands and Sprout's feeling `[SC-bands]`

The band thresholds do not move. Sprout's feeling reads the drawn band (gold hearts included) and
the widget draws the same band, so both follow automatically; the feeling rules themselves do not
change.

With the "adds only" options, days can only move up, so slightly more days will read Thriving,
mostly rest days after training and well-tracked nights with no rating. Recommended: leave the
thresholds alone and look at real days before deciding anything (next section). The alternative,
raising Thriving to compensate, would lower days that did not change.

## Rollout `[SC-rollout]`

- **Recommended: build behind a switch, then look at your own days.** A debug-only screen scores
  your last 30 days both ways, side by side, with the band for each. You turn the new formulas on
  after seeing it. Size S on top of the build.
- **Ship straight away**, trusting the tables above.

## The two fixes that stand on their own

- **Home and the saved day read the same inputs `[SC-same-inputs]`.** Recommended: one place
  builds the scoring inputs, used by both, with the micronutrient nudge included (Home's rule).
  A saved day then matches what Home showed when the day closed. Size S.
- **Typed sleep hours count `[SC-typed-hours]`.** Recommended: yes, used when Apple Health has no
  hours for the night. Under sleep option A typed hours can only lift a night. If sleep stays
  simple (option C), typed hours would enter today's 70/30 blend and a short typed night could
  lower a score that today ignores the hours; in that case leave them out. Size S.

## Does the app say why? `[SC-explain]`

No screen shows a per-part score today, and none is proposed. The one case that could puzzle
someone is a rest day reading Thriving with no workout. Recommended: one plain line on Move on such
a day, with no number, for example "Rest counts today." The exact words would come to the owner
first, in English and both Spanish copies. Alternative: no new copy.

## Build order `[SC-order]`

Recommended: groundwork, then sleep, then exercise, then food, one PR each, all behind the switch.

1. **Groundwork** (S to M): one input builder for Home and saved days; small value types for the
   new inputs; the formula number and the old-formula readings on the saved day; the side-by-side
   debug screen.
2. **Sleep** (M): all the data is already read. Smallest and the clearest win.
3. **Exercise** (M): readiness passes its reason along; deload weeks are read; the Move line if
   picked.
4. **Food** (M, the largest of the three): the food-group stamp at logging time, the group map
   from USDA's 25 groups to the six plain ones, protein and fibre against the rings.

All three recommended options together are size L. Sleep alone is a sound first step if only one
is wanted.

## How the build keeps the walls

### Tests that pin today's numbers

- `HealthKitScoringTests` pins the sleep and exercise numbers (about 13, mostly exact equality).
- `FernletTests.swift:57-82` needs seven distinct scores across the eight goals for one fixed day.
- `SproutStateMapFixesTests:197-211` needs one added meal to change a past day's score.
- `PeriodAwareScoringTests`, `StressEngineTests` and `JournalScoringParityTests` pin "the same
  call without the new argument gives the same bytes".
- `FDADailyValuesTests:101-108` pins the micronutrient caps. `GoldHeartAndStatusTests:47-52` pins
  the 0.75 band edge.
- `HealthKitCloudBoundaryTests:54-71` pins the exact field list of a saved day, so the formula
  number must be classified there (kept, not stripped).

The module's own rule is that every refinement defaults to "no change", so a call with only the
original inputs gives the original score byte for byte. The "adds only" options keep that rule:
each new input is optional, and with none supplied the result is today's. Every test above stays
green untouched, and today's formulas stay pinned as the floor. The rebalanced food option and
the full exercise table break the rule and need those tests rewritten.

New tests: every row of the tables in this document as a table-driven case; "never below today's
score" over a grid of inputs for each "adds only" option; "more never lowers" for protein, food
groups and a harder session; "unknown adds nothing"; sick-day and period identity; the bridge
reads the old-formula readings.

### The S3 wall

`FernletScoring` depends only on `FernletFoundation` and `FernletDomainModel`, and the walled
`AIProviders` module imports it, so nothing sealed may appear in it. Nothing here changes that:

- The new inputs are plain values built by the caller (`DiaryStore`): protein and fibre grams and
  targets, a food-group count, sleep minutes, a sleep band, and "what the day called for" as a
  small enum. No new import in the scoring module, and no catalog lookup at scoring time.
- No sealed store is read. Meals, workouts, the sleep log and settings are plain synced data;
  Apple Health readings and the Health-derived age are device-local, not sealed.
- Not used, on purpose: cycle phase (the existing `PeriodScoringAdjustment` stays the only path,
  and the exercise "day call" takes no cycle input), journal text, and the sealed body tally's
  free-meal tags.
- Checks: `Scripts/spm-wall-check.sh` and `Scripts/spm-wall-selftest.sh` after any `Package.swift`
  or walled-module change (none is expected).

### Other walls

- **Power of 10.** `computeBreakdown` already takes 21 parameters. The new inputs arrive as three
  small value types (food, sleep, exercise readings), each with a "no change" default, and each
  new function stays under 60 lines with `guard` at entry (the file's guard density is below the
  repo average, so new functions must not pull it down).
- **Localization.** The food-group stamp and the day-call enum are frozen English tokens. Any new
  line of copy goes through the catalogs in English, Spanish (Spain) and Spanish (Mexico).
- **CloudKit.** Saved days live inside the snapshot payload (`FernletSnapshot.dailyScores`, one
  bytes field), so the formula number should be an additive Codable key with no schema deploy and
  no change to `Docs/CloudKit-Expected-Schema.json`. The build confirms the same for the
  food-group stamp on meals before relying on it.
- **Readiness reuses the sleep score.** `recoveryReadinessScore` calls `sleepScore`, and the
  derived-signal values are compared by other gates. Readiness keeps calling today's sleep
  formula, so the Move line does not shift when sleep scoring does.
- **Widget and background refresh.** The widget draws the band the app publishes and has no
  formula of its own, so it follows the new score with no widget change. The background recompute
  must use the same input builder as Home (groundwork step 1).

### Words to update with the build

- Spec L257-258 and L360-362: rewritten to the picked options, shown to the owner first (the spec
  is owner-held). If any part stays simple, its line is amended to the simple formula instead.
- `FernletScoring.md` (the module landing page) and the doc comments in `Scoring.swift`.
- `Docs/Companion-Emotions-Scoping-2026-09-23.md:21-46` and
  `Docs/AI-Feature-Expansion-2026-07-23.md:36` quote today's arithmetic.
- Website and policy: nothing states a formula. `Site/support/index.html:69` ("That day scores
  lower") and `Site/companion/index.html:120` ("The day you've already saved never changes") stay
  true under the recommended picks.

## Not in this plan

- A processing-level ("how processed") food score. The data does not exist in the bundled foods.
- Any calorie-based score, target or display.
- Changing the goal weights, the bands, the sick-day split, journaling, water or care.
- Real intensity for Apple Health workouts (only exercise option B wants it).
- Spec lines L358-364 also say "Journal gives a 0.5 floor", which no longer matches the app
  (0.55 with no entry, 1.0 with one). That belongs to the spec-edit round, not here.
