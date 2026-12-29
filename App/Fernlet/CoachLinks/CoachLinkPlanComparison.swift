import FernletDomainModel
import FernletFoundation
import Foundation

/// A planned workout and the day it is on.
nonisolated struct CoachLinkDatedRow: Equatable {
    /// The day.
    var dayKey: String
    /// The planned workout.
    var row: PlannedWorkout
    /// The slot of the plan it came from.
    var slot: CoachLinkSlot
}

/// What a plan would do to the calendar: everything it brings, or, when the same plan came before, only what
/// is different.
///
/// For a plan sent again, each workout is compared three ways: as Fernlet wrote it, as it is now, and as the
/// coach sends it now.
/// - Only the coach changed it: it is replaced.
/// - Only the person did, or nobody: it stays.
/// - Both did, removing it included: the person is asked.
/// - Done, or being done right now: it stays, whatever the coach sends.
/// Days already gone are never written.
struct CoachLinkPlanComparison {
    /// Sessions to write.
    var writes: Set<CoachLinkSlot> = []
    /// Workouts those replace, or the coach took out.
    var removals: [CoachLinkDatedRow] = []
    /// The receipt's rows for the workouts left standing.
    var carried: [CoachLinkReceiptRow] = []
    /// Workouts both sides changed.
    var questions: [CoachLinkChangeQuestion] = []
    /// The digest of every session of the plan as sent, by slot.
    var sent: [CoachLinkSlot: String] = [:]
    /// The day of every session of the plan, by slot.
    var dayKeys: [CoachLinkSlot: String] = [:]

    /// A planned workout as it stands, with its day.
    private typealias Standing = (dayKey: String, row: PlannedWorkout)

    /// Compares `plan`, as sent, with what `previous` wrote and what `store` holds now. `named` is the same
    /// plan under Fernlet's exercise names, for the questions.
    init(plan: CoachPlan, named: CoachPlan, startingOn startDayKey: String, previous: CoachLinkReceipt?, store: FernletStore) {
        var sessions: [CoachLinkSlot: CoachSession] = [:]
        for (day, namedDay) in zip(plan.days, named.days) where !day.isRestDay {
            guard let dayKey = FernletStore.dayKey(startingOn: startDayKey, offsetBy: day.dayIndex - 1) else { continue }
            for (place, session) in day.sessions.enumerated() {
                let slot = CoachLinkSlot(day: day.dayIndex, session: place)
                sent[slot] = CoachLinkFingerprint.session(session, in: day.title)
                dayKeys[slot] = dayKey
                sessions[slot] = namedDay.sessions.indices.contains(place) ? namedDay.sessions[place] : session
            }
        }
        let ahead = Set(dayKeys.filter { $0.value >= store.todayKey }.keys)
        guard let previous, !previous.rows.isEmpty else {
            writes = ahead
            return
        }
        let records = Dictionary(previous.rows.map { ($0.slot, $0) }, uniquingKeysWith: { first, _ in first })
        writes = ahead.filter { records[$0] == nil }
        let days = store.loadDays()
        let standing = Self.standing(days)
        let finished = Self.finished(days, running: store.guidedRunState?.plannedWorkoutID)
        for record in previous.rows.sorted(by: { ($0.slot.day, $0.slot.session) < ($1.slot.day, $1.slot.session) }) {
            // A session whose new day has gone by stays as it was.
            guard ahead.contains(record.slot) || dayKeys[record.slot] == nil else {
                carried.append(record)
                continue
            }
            settle(record, theirs: sessions[record.slot], mine: standing[record.rowID],
                   isFinished: finished.contains(record.rowID))
        }
    }

    /// Places one workout of the plan as it was sent before.
    private mutating func settle(_ record: CoachLinkReceiptRow, theirs: CoachSession?, mine: Standing?, isFinished: Bool) {
        var updated = record
        updated.sent = sent[record.slot] ?? ""
        updated.dayKey = dayKeys[record.slot] ?? record.dayKey
        guard !isFinished else {
            carried.append(updated)
            return
        }
        let coachChanged = updated != record
        let personChanged = mine.map { $0.dayKey != record.dayKey || CoachLinkFingerprint.row($0.row) != record.written } ?? true
        guard coachChanged, mine != nil || theirs != nil else {
            carried.append(updated)
            return
        }
        guard personChanged else {
            if let mine { removals.append(CoachLinkDatedRow(dayKey: mine.dayKey, row: mine.row, slot: record.slot)) }
            if theirs != nil { writes.insert(record.slot) }
            return
        }
        let state = CoachLinkFingerprint.digest([
            updated.sent, updated.dayKey, mine?.dayKey ?? "", mine.map { CoachLinkFingerprint.row($0.row) } ?? "",
        ])
        questions.append(CoachLinkChangeQuestion(
            id: "\(record.slot.day)/\(record.slot.session)#\(state)", dayKey: updated.dayKey,
            mine: mine?.row, mineDayKey: mine?.dayKey, theirs: theirs, record: updated))
    }

    /// Every planned workout, by id.
    private static func standing(_ days: [String: FernletDay]) -> [UUID: Standing] {
        var found: [UUID: Standing] = [:]
        for (dayKey, day) in days {
            for row in day.plannedWorkouts { found[row.id] = (dayKey, row) }
        }
        return found
    }

    /// The planned workouts that were done, and the one being done now.
    private static func finished(_ days: [String: FernletDay], running: UUID?) -> Set<UUID> {
        Set(days.values.flatMap { $0.workouts.compactMap(\.plannedWorkoutID) } + [running].compactMap(\.self))
    }
}
