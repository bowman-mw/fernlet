import FernletDomainModel
import Foundation

/// Turns a plan and the answers to its questions into the plan to save, before the importer sees it.
///
/// Pure. Every answer is per occurrence, so it can't be the importer's strikes, which take an exercise out
/// everywhere.
nonisolated enum CoachLinkPlanSettler {
    /// The plan to save, and the sessions in it in the order the importer writes them.
    struct Settled: Equatable {
        /// Only the sessions asked for, with the answers carried out.
        var plan: CoachPlan
        /// One slot for each session of ``plan``.
        var slots: [CoachLinkSlot]
    }

    /// `plan` with only `slots`, and `answers` (by ``CoachLinkExerciseQuestion/id``) carried out. A session
    /// left with nothing to do goes, and so does a definition of an exercise nothing uses any more.
    static func settled(_ plan: CoachPlan, slots: Set<CoachLinkSlot>, answers: [String: CoachLinkExerciseAnswer]) -> Settled {
        var kept: [CoachLinkSlot] = []
        var settled = plan
        settled.edits = []
        settled.days = plan.days.sorted { $0.dayIndex < $1.dayIndex }.compactMap { day in
            guard !day.isRestDay else { return nil }
            var copy = day
            copy.sessions = day.sessions.enumerated().compactMap { place, session in
                let slot = CoachLinkSlot(day: day.dayIndex, session: place)
                guard slots.contains(slot) else { return nil }
                var result = session
                result.exercises = exercises(of: session, in: slot, answers: answers)
                guard prescribesSomething(result) else { return nil }
                kept.append(slot)
                return result
            }
            return copy.sessions.isEmpty ? nil : copy
        }
        let used = Set(settled.prescribedExerciseNames.map(CoachPlan.normalizedName))
        settled.newExercises = plan.newExercises.filter { used.contains(CoachPlan.normalizedName($0.name)) }
        return Settled(plan: settled, slots: kept)
    }

    /// The id of the exercise at `position` of `slot`.
    static func spot(_ slot: CoachLinkSlot, _ position: Int) -> String {
        "\(slot.day)/\(slot.session)/\(position)"
    }

    private static func prescribesSomething(_ session: CoachSession) -> Bool {
        !session.exercises.isEmpty || !(session.conditioning ?? "").isEmpty || session.activityTarget != nil
    }

    /// One exercise that stays, and the superset it was in.
    private struct Member {
        var exercise: CoachExercise
        var group: Int?
    }

    private static func exercises(of session: CoachSession, in slot: CoachLinkSlot,
                                  answers: [String: CoachLinkExerciseAnswer]) -> [CoachExercise] {
        let groups = supersets(in: session.exercises)
        var stays: [Member] = []
        for (position, exercise) in session.exercises.enumerated() {
            var copy = exercise
            switch answers[spot(slot, position)] {
            case .leaveOut: continue
            case .useBackup: if let backup = exercise.backup { copy = swapped(exercise, for: backup) }
            case .keep, nil: break
            }
            // Nothing keeps an unused backup, and one the plan defines would be added to the person's list.
            copy.backup = nil
            stays.append(Member(exercise: copy, group: groups[position]))
        }
        guard stays.count < session.exercises.count else { return stays.map(\.exercise) }
        return regrouped(stays, from: session.exercises, groups: groups)
    }

    /// `backup` at the sets, reps, rests and cue of `exercise`. The coach's name, words, video and weight
    /// were for the other movement, so they don't come along.
    private static func swapped(_ exercise: CoachExercise, for backup: CoachBackupExercise) -> CoachExercise {
        var copy = exercise
        copy.name = backup.name
        copy.catalogID = backup.catalogID
        copy.coachName = nil
        copy.coachVideoID = nil
        copy.description = nil
        copy.weight = nil
        return copy
    }

    /// Which superset each exercise is in, numbered in order: neighbours with the same label are one, up to
    /// ``WorkoutSupersets/maximumMembers``.
    private static func supersets(in exercises: [CoachExercise]) -> [Int?] {
        var groups: [Int?] = []
        var label: String?
        var number = 0
        var members = 0
        for exercise in exercises {
            if exercise.superset == nil {
                groups.append(nil)
            } else {
                if exercise.superset != label || members == WorkoutSupersets.maximumMembers {
                    number += 1
                    members = 0
                }
                members += 1
                groups.append(number)
            }
            label = exercise.superset
        }
        return groups
    }

    /// Mends the supersets something was left out of. The rest after a round is the first member's, so
    /// whoever is first now takes it, and one left alone is an ordinary exercise. Two supersets that became
    /// neighbours under one label stay two.
    private static func regrouped(_ stays: [Member], from original: [CoachExercise], groups: [Int?]) -> [CoachExercise] {
        var result: [CoachExercise] = []
        var usedLabels = Set(original.compactMap(\.superset))
        var labels: [Int: String] = [:]
        for (place, member) in stays.enumerated() {
            var exercise = member.exercise
            if let group = member.group {
                let isFirst = place == 0 || stays[place - 1].group != group
                if isFirst, let first = groups.firstIndex(of: group) {
                    exercise.restSeconds = original[first].restSeconds ?? exercise.restSeconds
                    if result.last?.superset != nil, result.last?.superset == exercise.superset,
                       let free = WorkoutSupersets.labels.first(where: { !usedLabels.contains($0) }) {
                        usedLabels.insert(free)
                        labels[group] = free
                    }
                }
                exercise.superset = labels[group] ?? exercise.superset
                if stays.filter({ $0.group == group }).count == 1 {
                    exercise.superset = nil
                    exercise.switchSeconds = nil
                }
            }
            result.append(exercise)
        }
        return result
    }
}
