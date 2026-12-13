//
//  PlannedWorkoutShare.swift
//  Fernlet
//
//  What sharing a planned workout sends (2026-12-13), by the rules the Messages list already follows
//  (owner's picks, 2026-12-12): its name, its day, its exercises without the weights written in them, and
//  its notes as written. Targets (minutes, distance, calories, effort) don't go.
//

import FernletDomainModel
import FernletExchange
import FernletFoundation
import Foundation

/// A planned workout, read into what a share sends.
///
/// The lines and notes are read back out of the packet, so what the sheet lists is what goes.
struct PlannedWorkoutShare: Equatable {
    /// What Messages, the file and the nearby radio send.
    let packet: WorkoutPlanExchangePacket
    /// The workout's name as the screen draws it.
    let name: String
    /// The day the friend is offered: the plan's own, or today for a plan left on a past day.
    let dayKey: String
    /// The exercises as drawn, without weights.
    let lines: [String]
    /// The notes, as written. Empty when there are none, or when a plan without exercises sends its notes
    /// as its lines, so nothing is listed twice.
    let notes: String

    /// The share for `planned` on `dayKey`, or nil when it has none: a plan with no exercises or notes,
    /// one that is only an activity's name (a run, a swim), or one longer than a friend's Fernlet reads.
    init?(_ planned: PlannedWorkout, dayKey: String, todayKey: String) {
        guard !Self.isOnlyAnActivity(planned) else { return nil }
        var sent = planned
        sent.name = String(planned.name.prefix(CoachPlanLimits.maxNameCharacters))
        let offeredDay = max(dayKey, todayKey)
        let packet: WorkoutPlanExchangePacket
        do {
            packet = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(from: sent, dayKey: offeredDay))
        } catch {
            FernletAuditLog.log("workoutShare.planned.unavailable", context: ["error": String(describing: type(of: error))])
            return nil
        }
        guard let shared = packet.sharedWorkout else { return nil }
        let lines = shared.lines.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        self.packet = packet
        name = sent.displayedName
        self.dayKey = offeredDay
        sent.exercises = lines.joined(separator: "\n")
        self.lines = sent.displayedExerciseLines.map { WorkoutMeasurementEntry.drawnLine($0) }
        notes = planned.exerciseLines.isEmpty ? "" : shared.notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// "Tuesday, December 15".
    var dayText: String {
        (FernletDate.date(fromDayKey: dayKey) ?? .now).formatted(.dateTime.weekday(.wide).month(.wide).day())
    }

    /// Readable text for someone without Fernlet: the name, the day, a line per exercise, then the notes.
    var text: String {
        let workout = ([name, dayText] + lines).joined(separator: "\n")
        return notes.isEmpty ? workout : "\(workout)\n\n\(notes)"
    }

    /// Whether the plan says no more than which activity it is: its targets don't go, so nothing would.
    private static func isOnlyAnActivity(_ planned: PlannedWorkout) -> Bool {
        guard planned.mode == .activity, let activity = planned.activityType else { return false }
        return planned.exerciseLines.allSatisfy { $0 == activity.defaultName }
    }
}
