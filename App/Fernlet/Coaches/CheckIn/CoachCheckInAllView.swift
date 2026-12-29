import FernletCoachPairing
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Every workout that goes, set by set.
struct CoachCheckInWorkoutsPage: View {
    let checkIn: CheckIn
    let coach: String
    /// The ids of the workouts another app saved to Apple Health.
    let fromHealth: Set<UUID>

    var body: some View {
        let workouts = checkIn.workouts ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                CoachLinkText(CoachCheckInCopy.whatTheyGet(checkIn, coach: coach))
                CoachLinkCard {
                    ForEach(workouts, id: \.id) { workout in
                        if workout.id != workouts.first?.id { CoachCheckInRule() }
                        CoachCheckInWorkoutView(workout: workout, isFromHealth: fromHealth.contains(workout.id))
                    }
                }
            }
            .padding(18)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: String(localized: "Workouts"))
        .accessibilityIdentifier("coachCheckIn.workouts")
    }
}

/// One workout: its name, its day, and a line for each exercise.
private struct CoachCheckInWorkoutView: View {
    let workout: CheckIn.Workout
    let isFromHealth: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(Text(verbatim: workout.title).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.bark)) \(Text(verbatim: CoachLinkCopy.day(workout.day.date)).font(FernletFramedFont.note).foregroundStyle(WorldPalette.dim))")
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            if isFromHealth {
                Text(verbatim: CoachCheckInCopy.fromHealth).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
            ForEach(Array(workout.exercises.enumerated()), id: \.offset) { _, exercise in
                CoachCheckInPair(name: CoachCheckInSetWords.name(exercise)) {
                    value(exercise.isSkipped ? CoachCheckInCopy.skipped : CoachCheckInSetWords.sets(exercise.sets), isQuiet: exercise.isSkipped)
                }
            }
            if let minutes = workout.minutes {
                CoachCheckInPair(name: CoachCheckInCopy.time) { value(WorldAirportCopy.duration(minutes: minutes), isQuiet: false) }
            }
        }
    }

    private func value(_ text: String, isQuiet: Bool) -> some View {
        Text(verbatim: text).font(FernletFramedFont.body).foregroundStyle(isQuiet ? WorldPalette.dim : WorldPalette.bark).fernletWrappingText()
    }
}

/// A name and what belongs to it at the other end of the line; under each other at accessibility text sizes.
private struct CoachCheckInPair<Value: View>: View {
    let name: String
    var detail: String?
    @ViewBuilder let value: Value
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name).font(FernletFramedFont.body).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                if let detail { Text(verbatim: detail).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: isLarge ? .leading : .trailing, spacing: 2) { value }.multilineTextAlignment(isLarge ? .leading : .trailing)
        }
        .accessibilityElement(children: .combine)
    }
}

/// What a line of a workout says.
@MainActor enum CoachCheckInSetWords {
    /// "Box squat, for goblet squat".
    static func name(_ exercise: CheckIn.Exercise) -> String {
        let name = CoachVideoExercise(stored: exercise.name, coachName: nil).name
        guard let other = exercise.insteadOf else { return name }
        return CoachCheckInCopy.exercise(name, insteadOf: CoachVideoExercise(stored: other, coachName: nil).nameInSentence)
    }

    /// "30 lb for 10, 10, 10". A new weight starts anew: "30 lb for 10; 35 lb for 8, 8".
    static func sets(_ sets: [CheckIn.Exercise.Set]) -> String {
        var groups: [(weight: Amount?, counts: [String])] = []
        for set in sets {
            if let last = groups.last, last.weight == set.weight { groups[groups.count - 1].counts.append(count(set)) } else { groups.append((set.weight, [count(set)])) }
        }
        return groups.map { group in
            let counts = group.counts.filter { !$0.isEmpty }.joined(separator: ", ")
            guard let weight = group.weight?.shown else { return counts }
            return counts.isEmpty ? weight : CoachCheckInCopy.sets(counts, with: weight)
        }
        .filter { !$0.isEmpty }.joined(separator: "; ")
    }

    private static func count(_ set: CheckIn.Exercise.Set) -> String {
        let time = set.seconds.map { $0 >= 60 && $0.isMultiple(of: 60) ? WorldAirportCopy.duration(minutes: $0 / 60) : CoachCheckInCopy.seconds($0) }
        return [set.reps?.formatted(), time, set.distance?.shown].compactMap(\.self).joined(separator: " ")
    }
}

/// Every meal that goes, the newest day first, and which days don't fit.
struct CoachCheckInFoodPage: View {
    let draft: CoachCheckInDraft

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !draft.foodDaysLeftOut.isEmpty {
                    CoachLinkNote(text: CoachCheckInCopy.tooLong(draft.foodDaysLeftOut), fill: CoachLinkPalette.yellow) {
                        CoachMeetIcon(sprite: WorldSprites.bowl, tint: CoachLinkPalette.icon)
                    }
                }
                CoachLinkNote(CoachCheckInCopy.mealsWords)
                ForEach((draft.checkIn.food ?? []).sorted { $0.day > $1.day }, id: \.day) { day in
                    FernletFramedSection(header: Text(verbatim: CoachCheckInCopy.foodDay(day))) {
                        ForEach(Array(day.meals.enumerated()), id: \.offset) { _, meal in row(meal) }
                    }
                }
            }
            .padding(18)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: CoachCheckInCopy.foodLogs)
        .accessibilityIdentifier("coachCheckIn.food")
    }

    private func row(_ meal: CheckIn.FoodDay.Meal) -> some View {
        CoachCheckInPair(name: meal.name, detail: meal.time.map(word)) {
            Text(verbatim: CoachCheckInCopy.calories(meal.calories)).font(FernletFramedFont.bodyBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
            if let protein = meal.protein {
                Text(verbatim: CoachCheckInCopy.protein(protein)).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
            }
        }
        .padding(.vertical, 9)
    }

    private func word(_ time: CheckIn.FoodDay.Meal.Time) -> String {
        switch time {
        case .breakfast: MealType.breakfast.displayName
        case .lunch: MealType.lunch.displayName
        case .dinner: MealType.dinner.displayName
        case .snack: MealType.snack.displayName
        }
    }
}
