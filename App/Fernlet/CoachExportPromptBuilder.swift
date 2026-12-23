//
//  CoachExportPromptBuilder.swift
//  Fernlet
//
//  Builds the single block of text the manual coach exchange puts on the clipboard: an instruction
//  preamble that states exactly the JSON an assistant must reply with, followed by the user's
//  curated training data.
//
//  WHY THE PROMPT TRAVELS WITH THE DATA. The round trip only closes if what comes back parses —
//  and `CoachPlanImporter` is deliberately strict, because a plan is a set of physical instructions.
//  Shipping the schema next to the data means the schema can never drift from the decoder: both
//  halves live in this repo, and the CoachPlan `CodingKeys` this file describes are the same ones
//  `CoachPlan` decodes. Change one, change the other in the same commit.
//
//  PRIVACY. This produces PLAINTEXT on the clipboard, destined for whatever app the user pastes
//  into. That is the whole point of the feature and it is the user's choice, but it is a genuine
//  departure from Fernlet's on-device default — so the export screen says so plainly before the
//  copy happens. Nothing here makes a network call; the no-tracking wall is untouched.
//
//  THE EXERCISE NAMES ARE SENT (2026-12-18). Until then the assistant was told nothing of what Fernlet
//  has and asked to define EVERY exercise, so it spent its reply redefining bench presses under other
//  names. The list is names only, grouped by equipment, about 4 KB; it and the ENUM VOCABULARY
//  (muscles, equipment, movement patterns, activities) come from the domain types, so neither can drift
//  from what the import accepts.
//

import Foundation
import FernletDomainModel

/// Assembles the clipboard text for the manual coach handoff.
///
/// Pure and store-free — it takes already-encoded bundle JSON — so the prompt can be tested against
/// a fixture without standing up a ``FernletStore``.
enum CoachExportPromptBuilder {

    /// The full clipboard payload: instructions, the person's exercises, schema, vocabulary, then the data.
    ///
    /// - Parameters:
    ///   - bundleJSON: the encoded ``TrainerExportBundle``, pretty-printed.
    ///   - dayCount: how many days of training the bundle covers, for the summary line.
    ///   - exercises: the person's whole exercise list, bundled and their own.
    static func clipboardText(bundleJSON: String, dayCount: Int, exercises: [ExerciseTarget]) -> String {
        """
        \(instructions)

        \(exerciseSection(exercises))

        \(schemaSection)

        \(vocabularySection)

        ---

        MY TRAINING DATA (\(dayCount) day\(dayCount == 1 ? "" : "s")):

        ```json
        \(bundleJSON)
        ```
        """
    }

    // MARK: - Sections

    /// What the assistant is being asked to do, and the rules the plan has to satisfy.
    ///
    /// Rules 6 to 8 are the load-bearing ones for the round trip: use the listed names as they are,
    /// define only what is really new, and write cardio as an activity rather than as a lift.
    private static let instructions: String =
        """
        You are helping me program my own training. Below is my recent training data from Fernlet, \
        a privacy-first health app. Read it, then reply with ONE JSON code block and nothing else — \
        no explanation before or after it. I paste your reply straight back into the app.

        Rules for the plan:

        1. SAFETY FIRST. Do not prescribe anything that works a muscle in `profile.avoidedMuscles` \
        or uses a movement in `profile.avoidedMovements`, and respect `profile.injuryNotes`. If \
        that makes part of the plan impossible, prescribe less rather than working around the limit. \
        Train around the body areas in `profile.trainAroundAreas`: for work that loads them, choose \
        supported variants (machines, cables, a bench) at lighter weights and higher reps, and leave \
        out barbell, advanced, jumping and throwing work for them.
        2. Only use equipment listed in `trainingSetup.ownedEquipment`. Bodyweight is always available. \
        Where `trainingSetup.weightsOnHand` lists my weights for a location, prescribe only loads they \
        can make there: a dumbbell or kettlebell I own, or the bar plus pairs of my plates.
        3. Aim for about `trainingSetup.trainingDaysPerWeek` training days; use rest days for the rest. \
        Keep each session within `trainingSetup.sessionLength` when it names minutes, allowing about a \
        minute to move between exercises.
        4. Use `exerciseHistory` to pick starting loads and sensible progression — `lastWeight`, \
        `bestWeight`, and `estimatedOneRepMax` are in the unit shown by `weightUnit`. Put load and \
        tempo advice in each exercise's `guidance` field, not in the exercise name. `distanceMiles` \
        is always in miles and treadmill speeds are always in mph, whatever my phone's region. A \
        workout's `rowing` is a row on the rowing machine in meters, with times and the /500 m split \
        in seconds.
        5. The plan must be between 1 and 30 days. Number days from 1.
        6. USE MY EXERCISES BY NAME. Everything under EXERCISES FERNLET ALREADY HAS is ready to use: \
        copy the name exactly as written there, and do NOT put it in `newExercises`. If the exercise you \
        want is on that list under a slightly different name, use the listed name.
        7. CREATING NEW EXERCISES. When something that isn't on the list suits me better, you can create \
        it, the way a coach would. Give it one clear name, use it in the plan, and add one entry to \
        `newExercises` with `"isNew": true`, its muscles, equipment and movement pattern, and three to \
        five short `howTo` steps, since I'll have no animation for it. Only exercises you create \
        go in `newExercises`. Use only the exact token values under VOCABULARY there; anything else is \
        rejected.
        8. CARDIO, SPORTS AND CLASSES ARE ACTIVITIES, NOT EXERCISES. For a run, walk, ride, swim, yoga \
        class or game, write a session with no `exercises`: set `kind` to "cardio", "sport" or \
        "mobility", set `activity` to a value under VOCABULARY, give `durationMinutes` or \
        `distanceMiles` (or both), and put the pace, zones or intervals in `conditioning`. Never define \
        one in `newExercises`. A day can hold a lifting session and an activity session side by side.
        9. CHANGING WHAT I ALREADY HAVE. Days I've already planned appear under \
        `plannedWorkouts` in my data, each with an `id`. To change one of those rather than add a \
        new workout, put an entry in `edits` with that exact `id` — don't invent ids, and don't \
        repeat a workout in `days` that you're also editing. Use `days` for genuinely new workouts \
        and `edits` for ones already on my calendar. An `edits`-only reply is fine if all I need is \
        my existing plan adjusted.
        10. SUPERSETS AND DROP SETS, WHEN THEY SUIT. To pair lifts as a superset (one set of each in turn, \
        then the rest), give the exercises next to each other the same `superset` letter, "A" for the \
        session's first group, "B" for the next; a group holds 2 to \(WorkoutSupersets.maximumMembers) \
        exercises. Good pairs are opposing isolation lifts, such as leg extension with leg curl, biceps curl \
        with triceps pushdown, or hip adduction with hip abduction machine; don't superset main lifts. The \
        first exercise's `restSeconds` is the rest after each round. For a drop set straight after each \
        working set, with no rest, add `dropSet` with `weightPercent` (\(WorkoutDropSet.percentRange.lowerBound) \
        to \(WorkoutDropSet.percentRange.upperBound), 50 is half the weight) and `reps`, or leave `reps` out \
        for to failure. If you write the plan as text instead of JSON, mark a superset with A1 / A2 labels \
        or a "Superset:" heading, and a drop set as "(drop set: 50%, to failure)".
        """

    /// The exact JSON shape to reply with, mirroring ``CoachPlan``'s coding keys.
    ///
    /// Assembled from two data-shaped constants (R4: a schema example is data, not a function body).
    private static let schemaSection: String =
        """
        REPLY WITH EXACTLY THIS SHAPE:

        \(schemaExampleJSON)

        \(schemaFieldNotes)
        """

    /// The fenced JSON example itself — every key here is a ``CoachPlan`` coding key.
    private static let schemaExampleJSON: String =
        """
        ```json
        {
          "format": "\(CoachPlan.formatTag)",
          "schemaVersion": \(CoachPlan.currentSchemaVersion),
          "title": "short plan name",
          "coachDisplayName": "your name",
          "notes": "optional overview of the block",
          "startPolicy": { "kind": "onAccept" },
          "days": [
            {
              "dayIndex": 1,
              "title": "Push",
              "isRestDay": false,
              "sessions": [
                {
                  "title": "Push",
                  "kind": "strength",
                  "notes": "optional session note",
                  "exercises": [
                    {
                      "name": "Incline dumbbell press",
                      "sets": 3,
                      "reps": "8-10",
                      "restSeconds": 120,
                      "guidance": "RPE 7, 2s lowering"
                    },
                    { "name": "Lateral raise", "sets": 3, "reps": "12", "restSeconds": 60, "superset": "A",
                      "dropSet": { "weightPercent": 50 } },
                    { "name": "Triceps pushdown", "sets": 3, "reps": "10-12", "superset": "A" }
                  ]
                }
              ]
            },
            {
              "dayIndex": 2,
              "title": "Easy run",
              "sessions": [
                {
                  "title": "Easy run",
                  "kind": "cardio",
                  "activity": "running",
                  "durationMinutes": 30,
                  "distanceMiles": 3,
                  "effort": 4,
                  "conditioning": "5 min brisk walk, then an easy pace you can talk at"
                }
              ]
            },
            { "dayIndex": 3, "title": "Rest", "isRestDay": true, "sessions": [] }
          ],
          "edits": [
            {
              "targetID": "copy an id from plannedWorkouts in my data, exactly",
              "action": "adjust",
              "title": "optional new name",
              "notes": "optional new note",
              "exercises": [
                { "name": "Incline dumbbell press", "sets": 4, "reps": "6-8", "restSeconds": 150,
                  "guidance": "add 5lb" }
              ]
            }
          ],
          "newExercises": [
            {
              "name": "Towel-grip cable row",
              "isNew": true,
              "primaryMuscles": ["upperBack", "lats"],
              "secondaryMuscles": ["biceps", "forearms"],
              "equipment": "cable",
              "movementPattern": "pull",
              "inputKind": "strength",
              "howTo": ["Loop a towel through the cable handle and hold an end in each hand.",
                        "Sit tall with your knees soft.",
                        "Pull your elbows back past your ribs, then return slowly."]
            }
          ]
        }
        ```
        """

    /// The prose that qualifies the schema: optional fields, the `edits` actions, and the maximums.
    private static let schemaFieldNotes: String =
        """
        Notes on the fields: `reps` is text, so "8-10", "AMRAP", or "30s each side" are all fine. \
        `restSeconds` is optional — leave it out and Fernlet uses its own rest guidance. `superset` and \
        `dropSet` are optional too: leave them out for straight sets. A rest day \
        has `isRestDay: true` and no sessions. `effort` is how hard an activity should feel, 1 to 10. Leave \
        out `newExercises` when you created none.

        In `edits`, `action` is one of \
        \(CoachPlanEditAction.allCases.map(\.rawValue).joined(separator: ", ")). `adjust` keeps every \
        field you leave out — send only `exercises` to change the prescription and keep the name and \
        notes, or `durationMinutes` to lengthen a run. An edit takes the same activity fields as a session. \
        `replace` must list the full new `exercises`, or the new `activity`. `delete` needs only `targetID` and \
        removes that planned workout. Fernlet only changes workouts still ahead of today, and never \
        touches anything already logged. Omit `edits` entirely if you're not changing existing plans.

        Maximums: \(CoachPlanLimits.maxDays) days, \(CoachPlanLimits.maxEdits) edits, \
        \(CoachPlanLimits.maxSessionsPerDay) sessions per day, \
        \(CoachPlanLimits.maxExercisesPerSession) exercises per session, \
        \(CoachPlanLimits.maxSets) sets per exercise, \(CoachPlanLimits.maxNameCharacters) characters for \
        a name or title, \(CoachPlanLimits.maxTextCharacters) for any note, guidance or description.
        """

    /// Every exercise the person has, by its exact name, under the equipment it needs, so the assistant can
    /// match it against what they own. The names are the frozen catalog names the import matches.
    private static func exerciseSection(_ exercises: [ExerciseTarget]) -> String {
        let groups = Equipment.allCases.compactMap { equipment -> String? in
            let names = exercises.filter { $0.equipment == equipment }.map(\.name)
            return names.isEmpty ? nil : "\(equipment.rawValue): \(names.joined(separator: "; "))"
        }
        return """
        EXERCISES FERNLET ALREADY HAS — use these exact names, and don't define them:

        \(groups.joined(separator: "\n\n"))
        """
    }

    /// The enum tokens a definition must use, quoted from the domain model itself so the prompt can
    /// never drift from what ``CoachPlanTokens`` will accept.
    private static let vocabularySection: String =
        """
        VOCABULARY — use these exact values:

        primaryMuscles / secondaryMuscles: \(CoachPlanTokens.muscleVocabulary)
        equipment: \(CoachPlanTokens.equipmentVocabulary)
        movementPattern: \(CoachPlanTokens.movementVocabulary)
        session kind: \(CoachPlanTokens.sessionKindVocabulary)
        activity: \(CoachPlanTokens.activityVocabulary)
        inputKind: strength, treadmill, none
        """
}

// MARK: - Store seam

extension FernletStore {

    /// Builds the clipboard text for the manual coach handoff: the curated export narrowed to the
    /// ``TrainerExportWindow/coachHandoff`` window, wrapped in the instruction preamble.
    ///
    /// Returns nil only if the bundle can't be encoded, which the caller surfaces as an error rather
    /// than silently copying nothing.
    func coachHandoffClipboardText(options: TrainerExportOptions) -> String? {
        let bundle = buildTrainerExport(options: options, window: .coachHandoff)
        guard let data = encodeTrainerExport(bundle),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return CoachExportPromptBuilder.clipboardText(bundleJSON: json, dayCount: bundle.days.count,
                                                      exercises: WorkoutExerciseCatalog.allExercises)
    }
}
