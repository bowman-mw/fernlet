import CryptoKit
import FernletDomainModel
import FernletFoundation
import Foundation

/// What to do about one flagged exercise. Stored with a waiting plan: FROZEN.
nonisolated enum CoachLinkExerciseAnswer: String, Codable, Sendable {
    /// Do the coach's backup, at the same sets and reps.
    case useBackup
    /// Leave this one out.
    case leaveOut
    /// Keep it anyway.
    case keep
}

/// What to do about one day that already has a workout. Stored with a waiting plan: FROZEN.
nonisolated enum CoachLinkDayAnswer: String, Codable, Sendable {
    /// The coach's in place of the person's own.
    case swap
    /// Both.
    case keepBoth
}

/// What to do about a workout both sides changed. Stored with a waiting plan: FROZEN.
nonisolated enum CoachLinkChangeAnswer: String, Codable, Sendable {
    /// Leave the person's as it is.
    case keepMine
    /// Take the coach's.
    case useTheirs
}

/// One exercise, on one day, that clashes with what the person avoids or what their place has.
nonisolated struct CoachLinkExerciseQuestion: Identifiable, Equatable, Sendable {
    /// "day/session/exercise": this one, not every exercise of the name.
    let id: String
    /// The session it is in.
    let slot: CoachLinkSlot
    /// Its place in the session, from 0.
    let position: Int
    /// The day it falls on, with the start day as it is now.
    let dayKey: String
    /// The session's title, or its day's.
    let sessionTitle: String
    /// The exercise, under Fernlet's name; `coachName` is the coach's own, when they have one.
    let exercise: CoachExercise
    /// Why it is asked about: the safety check's own localized clause, "you avoid lunge movements".
    let reason: String
    /// The coach's backup, only when it passes the same check. With nil there is no "use the backup" answer.
    let backup: CoachBackupExercise?
}

/// One day the plan is new to that already has a workout.
nonisolated struct CoachLinkDayQuestion: Identifiable, Equatable {
    /// Changes with the day, the plan's day and the workouts already there.
    let id: String
    /// The day.
    let dayKey: String
    /// What the person has planned.
    let yours: [PlannedWorkout]
    /// What the plan brings.
    let theirs: [CoachSession]
}

/// One workout of a plan sent before that the person changed and the coach changed too.
nonisolated struct CoachLinkChangeQuestion: Identifiable, Equatable {
    /// Changes with either side.
    let id: String
    /// The day the coach's plan puts it on now, or had it on when they took it out.
    let dayKey: String
    /// The person's; nil when they removed it.
    let mine: PlannedWorkout?
    /// The day the person has it on; nil when they removed it.
    let mineDayKey: String?
    /// The coach's; nil when they took it out. Never nil together with ``mine``.
    let theirs: CoachSession?
    /// What the receipt keeps of it if the person keeps theirs.
    let record: CoachLinkReceiptRow
}

/// One thing the person chose, for the saved page.
nonisolated struct CoachLinkChoice: Identifiable, Equatable {
    /// What was chosen.
    enum Kind: Equatable {
        /// The backup is in, the main exercise isn't.
        case usedBackup(backup: String, insteadOf: String)
        /// This exercise was left out.
        case leftOut(String)
        /// This flagged exercise was kept.
        case kept(String)
        /// The coach's took the place of these.
        case swapped([PlannedWorkout])
        /// These stay beside the coach's.
        case keptBoth([PlannedWorkout])
        /// The person's own version stays.
        case keptMine
        /// The coach's version replaced the person's.
        case usedTheirs
    }

    /// The question it answers.
    let id: String
    /// The day it is about.
    let dayKey: String
    /// The choice. Exercise names are the coach's where they have one.
    let kind: Kind
}

/// Digests that tell whether something is still what it was, and say nothing of what it is.
nonisolated enum CoachLinkFingerprint {
    /// A planned workout: everything a person can change. Not its id, its muscles (they follow from its
    /// exercises) or its day, which a receipt keeps beside it.
    static func row(_ row: PlannedWorkout) -> String {
        digest([
            row.name, row.split.rawValue, row.mode.rawValue, row.activityType?.rawValue ?? "", row.exercises, row.notes,
            row.duration.map(String.init) ?? "", row.targetDistanceMiles.map { String($0) } ?? "",
            row.targetEnergyKcal.map { String($0) } ?? "", row.targetEffort.map(String.init) ?? "",
        ])
    }

    /// A coach's session as sent. `dayTitle` counts because a session without a title is named after its day.
    static func session(_ session: CoachSession, in dayTitle: String) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return digest([dayTitle, String(decoding: try encoder.encode(session), as: UTF8.self)])
        } catch {
            // Unreadable counts as changed: it can only lead to a question, never to a lost change.
            FernletAuditLog.log("coachLink.fingerprint.failed")
            return UUID().uuidString
        }
    }

    /// The first half of the SHA-256 of `parts`, in hex.
    static func digest(_ parts: [String]) -> String {
        let joined = parts.map { "\($0.utf8.count):\($0)" }.joined(separator: "|")
        return SHA256.hash(data: Data(joined.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
