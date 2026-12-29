import FernletDomainModel
import FernletFoundation
import Foundation

/// One hexagon of a plan's day trail.
struct CoachLinkTrailDay: Identifiable, Equatable {
    /// What the day holds, for its icon.
    enum Kind: Equatable {
        case lift, rest
        case activity(WorkoutActivityType)
    }

    /// Its place in the trail, from 0.
    let id: Int
    /// The number drawn: the plan's day, or the day of the month.
    let number: String
    /// Its icon.
    let kind: Kind
    /// What VoiceOver says of it: "Mon 21, Lower".
    let spoken: String
}

/// Builds a plan's day trail: its first seven days, as the drawings have it, however long the plan is.
@MainActor
enum CoachLinkTrail {
    /// How many days it shows.
    static let length = 7

    /// The trail of a plan, numbered by its own days, or by the calendar once `startDayKey` is known.
    static func days(of plan: CoachPlan, startingOn startDayKey: String? = nil) -> [CoachLinkTrailDay] {
        let last = min(max(plan.days.map(\.dayIndex).max() ?? 0, 1), length)
        return (0..<last).map { offset in
            let session = plan.days.first { $0.dayIndex == offset + 1 }?.sessions.first
            let kind: CoachLinkTrailDay.Kind = session.map { $0.activityTarget.map { .activity($0.activity) } ?? .lift } ?? .rest
            let dayKey = startDayKey.flatMap { FernletStore.dayKey(startingOn: $0, offsetBy: offset) }
            let name = dayKey.map(CoachLinkCopy.shortDay) ?? String(localized: "Day \(offset + 1)")
            return day(offset, number: dayKey.map(CoachLinkCopy.dayNumber) ?? (offset + 1).formatted(), kind: kind,
                       name: name, title: session.map(CoachLinkCopy.name))
        }
    }

    /// The trail of a saved plan: the seven days from `startDayKey`, with what is on the calendar.
    static func days(of saved: [CoachLinkSavedPlan.Day], startingOn startDayKey: String) -> [CoachLinkTrailDay] {
        let byDay = Dictionary(saved.map { ($0.dayKey, $0.workouts) }, uniquingKeysWith: { first, _ in first })
        return (0..<length).compactMap { offset in
            guard let dayKey = FernletStore.dayKey(startingOn: startDayKey, offsetBy: offset) else { return nil }
            let workout = byDay[dayKey]?.first
            return day(offset, number: CoachLinkCopy.dayNumber(dayKey), kind: workout.map(kind) ?? .rest,
                       name: CoachLinkCopy.shortDay(dayKey), title: workout?.displayedName)
        }
    }

    /// A planned workout's icon.
    static func kind(of workout: PlannedWorkout) -> CoachLinkTrailDay.Kind {
        guard workout.mode == .activity, let type = workout.activityType else { return .lift }
        return .activity(type)
    }

    private static func day(_ id: Int, number: String, kind: CoachLinkTrailDay.Kind, name: String, title: String?) -> CoachLinkTrailDay {
        CoachLinkTrailDay(id: id, number: number, kind: kind, spoken: "\(name), \(title ?? String(localized: "Rest"))")
    }
}

/// The plan's workouts still on the calendar, for a plan saved before.
@MainActor
enum CoachLinkKeptPlan {
    /// The days `receipt`'s workouts are on now, wherever the person has put them. Empty once they have all
    /// gone by or been taken out.
    static func days(of receipt: CoachLinkReceipt, in store: FernletStore) -> [CoachLinkSavedPlan.Day] {
        let ids = Set(receipt.rows.map(\.rowID))
        guard !ids.isEmpty else { return [] }
        return store.loadDays().compactMap { dayKey, day in
            let workouts = day.plannedWorkouts.filter { ids.contains($0.id) }
            return workouts.isEmpty ? nil : CoachLinkSavedPlan.Day(dayKey: dayKey, workouts: workouts)
        }.sorted { $0.dayKey < $1.dayKey }
    }
}
