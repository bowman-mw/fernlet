import FernletCoachLink
import FernletDomainModel
import Foundation

/// The plan and recipe the coach link tests write and read. The two pinned links in
/// ``CoachLinkFormatTests`` were made from these, so a change here changes what they are checked against.
nonisolated enum CoachLinkSamples {
    static let made = Date(timeIntervalSince1970: 1_797_724_800)
    static let coachID = id(0xC0)
    static let videoID = id(0xF1)
    static let coach = CoachLinkCoach(id: coachID, name: "Sam")

    /// A fixed id ending in `number`.
    static func id(_ number: Int) -> UUID {
        let tail = String(number, radix: 16, uppercase: true)
        let padded = String(repeating: "0", count: max(0, 12 - tail.count)) + tail
        return UUID(uuidString: "6F0A9C3E-2B7D-4E1A-9C55-\(padded)") ?? UUID()
    }

    /// A version 2 plan with a pair, a drop set, a backup, a block, a coach's video and the coach's id.
    static let plan = CoachPlan(
        planID: id(1), title: "Winter strength, part 2", coachDisplayName: "Sam", coachID: coachID,
        notes: "Same lifts, a little heavier. Keep the pair moving.", startPolicy: .fixedDate(dayKey: "2026-12-21"),
        days: [
            CoachPlanDay(dayIndex: 1, title: "Lower", sessions: [CoachSession(title: "Lower", exercises: [
                CoachExercise(name: "Goblet squat", catalogID: "Goblet squat", sets: 3, reps: "8-10", restSeconds: 90,
                              superset: "A", switchSeconds: 0, block: "Main work", coachVideoID: videoID),
                CoachExercise(name: "Glute bridge", sets: 3, reps: "15", superset: "A", block: "Main work"),
                CoachExercise(name: "Romanian deadlift", sets: 3, reps: "10", restSeconds: 120, guidance: "RPE 7",
                              backup: CoachBackupExercise(name: "Cable pull-through")),
                CoachExercise(name: "Calf raise", sets: 2, reps: "20", restSeconds: 45,
                              dropSet: WorkoutDropSet(weightPercent: 60, reps: 8)),
                CoachExercise(name: "Dead bug", sets: 2, reps: "8 each side", restSeconds: 30,
                              description: "Press your lower back into the floor."),
            ])]),
            CoachPlanDay(dayIndex: 2, title: "Rest", isRestDay: true),
            CoachPlanDay(dayIndex: 3, title: "Upper", sessions: [CoachSession(title: "Upper", exercises: [
                CoachExercise(name: "Bench press", sets: 3, reps: "8", restSeconds: 120),
                CoachExercise(name: "Dumbbell row", sets: 3, reps: "10", restSeconds: 90),
            ])]),
            CoachPlanDay(dayIndex: 7, title: "Walk", sessions: [CoachSession(
                title: "Walk", kind: "cardio", activity: "walking", durationMinutes: 30, effort: 3)]),
        ])

    /// A recipe in two parts, with steps.
    static let recipe = SharedRecipePayload(
        name: "Lentil soup", servings: 4, notes: "Freeze half. It keeps for three months.",
        ingredients: [
            SharedRecipeIngredient(name: "Red lentils, dry", quantity: 1, unit: "cup", protein: 46, carbs: 121, fat: 4),
            SharedRecipeIngredient(name: "Crushed tomatoes", quantity: 1, unit: "can", protein: 7, carbs: 29, fat: 1),
            SharedRecipeIngredient(name: "Vegetable stock", quantity: 4, unit: "cups", protein: 2, carbs: 12, fat: 0),
            SharedRecipeIngredient(name: "Olive oil", quantity: 1, unit: "tbsp", protein: 0, carbs: 0, fat: 14),
            SharedRecipeIngredient(name: "Jalapeño, chopped", quantity: 0.25, unit: "cup", protein: 0, carbs: 1, fat: 0),
        ],
        steps: [
            RecipeStep(id: id(0x51), text: "Simmer the lentils, tomatoes and stock until the lentils fall apart.",
                       durationSeconds: 1_500),
            RecipeStep(id: id(0x52), text: "Stir the oil and jalapeño together, and spoon it on top."),
        ],
        components: [
            SharedRecipeComponent(name: "Soup", ingredientCount: 3, stepCount: 1),
            SharedRecipeComponent(name: "Chili oil", ingredientCount: 2, stepCount: 1),
        ])

    /// A plan whose exercises carry the coach's weights, each in the unit it was entered in (2026-12-25).
    static let weightedPlan = CoachPlan(
        planID: id(3), title: "Heavier week", coachDisplayName: "Sam", coachID: coachID,
        days: [CoachPlanDay(dayIndex: 1, title: "Push", sessions: [CoachSession(title: "Push", exercises: [
            CoachExercise(name: "Bench press", sets: 3, reps: "8", restSeconds: 120, guidance: "RPE 7",
                          backup: CoachBackupExercise(name: "Push-up"), weight: CoachExerciseWeight(value: 60, unit: .kg)),
            CoachExercise(name: "Dumbbell row", sets: 3, reps: "10", weight: CoachExerciseWeight(value: 45, unit: .lb)),
            CoachExercise(name: "Lateral raise", sets: 2, reps: "12", weight: CoachExerciseWeight(value: 7.25, unit: .kg)),
            CoachExercise(name: "Plank", sets: 2, reps: "30 s"),
        ])])])
    static let weightedLink = CoachLink(id: id(0xA3), made: made, coach: coach, content: .plan(weightedPlan))

    static let planLink = CoachLink(id: id(0xA1), made: made, coach: coach, newVideoCount: 2, content: .plan(plan))
    static let recipeLink = CoachLink(id: id(0xA2), made: made, coach: coach, content: .recipe(recipe))

    /// A plan like ``plan`` whose words, sizes and ids all follow from `seed`, so its links differ throughout.
    static func variedLink(_ seed: Int) -> CoachLink {
        let words = ["slow", "steady", "brace", "breathe", "drive", "pause", "tall", "easy", "knees", "hips", "ribs", "heels"]
        let days = (1...(1 + seed % 4)).map { day in
            CoachPlanDay(dayIndex: day, title: "Day \(day)", sessions: [CoachSession(
                title: "Session \(seed * day)", exercises: (0..<(2 + (seed + day) % 4)).map { place in
                    let pick = seed * 7 + day * 31 + place * 13
                    let cue = (0..<4).map { words[(pick + $0 * (seed % 11 + 1)) % words.count] }.joined(separator: " ")
                    return CoachExercise(name: "Lift \(pick % 97)", sets: 2 + pick % 4, reps: "\(5 + pick % 9)",
                                         restSeconds: pick % 180, guidance: cue, coachVideoID: id(pick * 65_537))
                })])
        }
        let plan = CoachPlan(planID: id(seed * 7_919), title: "Plan \(seed)", coachDisplayName: "", days: days)
        return CoachLink(id: id(seed * 104_729), made: made.addingTimeInterval(Double(seed) * 61), coach: coach,
                         content: .plan(plan))
    }
}
