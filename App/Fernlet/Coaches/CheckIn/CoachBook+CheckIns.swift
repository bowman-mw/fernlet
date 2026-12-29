import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation

/// What this phone remembers about one coach's check-ins, in the coach's record: it goes when they are removed, and with everything else in a wipe.
///
/// It says that something was sent and which kinds of things, never what was in it.
nonisolated struct CoachCheckInMemory: Codable, Equatable, Sendable {
    /// One check-in that the coach's device said it has.
    struct Sent: Codable, Equatable, Identifiable, Sendable {
        let id: UUID
        let at: Date
        /// The last day it was about. The next one begins the day after.
        let until: CalendarDay
        /// The words of `CheckIn.Part` for what was in it.
        let parts: [String]
    }

    /// A planned workout of theirs that was done. The logged workout itself keeps no word of a coach.
    struct Done: Codable, Equatable, Sendable {
        /// The planned workout, which the logged one names.
        let workout: UUID
        /// The coach's plan and its day, counted from zero. Nil when that wasn't known any more.
        var plan: UUID?, planDay: Int?
        /// What was done instead of what, by Fernlet's names.
        var insteadOf: [String: String]
    }

    static let mostSent = 200, mostDone = 200

    /// The page before the first check-in was read.
    var hasReadFirst = false
    /// The switches of the last one; nil before there was one.
    var switches: [String]?
    /// Newest first.
    var sent: [Sent] = []
    /// Newest first.
    var done: [Done] = []

    /// ``switches`` as this version knows them.
    var lastSwitches: Set<CheckIn.Part>? { switches.map { Set($0.compactMap(CheckIn.Part.init(rawValue:))) } }
}

extension CoachBook {
    /// What is remembered of the check-ins for the coach of the record `id`.
    func checkIns(for id: UUID) throws -> CoachCheckInMemory { try record(id).checkIns ?? CoachCheckInMemory() }

    /// "I understand, go on", before the first one.
    func noteReadFirst(for id: UUID) throws { try changeCheckIns(id) { $0.hasReadFirst = true } }

    /// The coach's device has this check-in. The same one again counts once.
    func noteSent(_ checkIn: CheckIn, id: UUID, at now: Date, switches: Set<CheckIn.Part>, to coach: UUID) throws {
        guard let until = checkIn.until else { return }
        let sent = CoachCheckInMemory.Sent(id: id, at: now, until: until, parts: checkIn.sentParts.map(\.rawValue).sorted())
        try changeCheckIns(coach) {
            guard !$0.sent.contains(where: { $0.id == id }) else { return }
            $0.sent = Array(([sent] + $0.sent).prefix(CoachCheckInMemory.mostSent))
            $0.switches = switches.map(\.rawValue).sorted()
        }
    }

    /// A planned workout was done, and its row is about to go. Remembers which plan it was from, and what was swapped, if it is from a coach here.
    ///
    /// Nothing comes back to the caller: a workout is logged whether or not this could be kept.
    func noteDone(_ planned: PlannedWorkout) {
        guard CoachMeetingFeature.isOn, let coachID = planned.coach?.id else { return }
        do {
            guard let record = try records().first(where: { $0.coachID == coachID }) else { return }
            var done = CoachCheckInMemory.Done(workout: planned.id, insteadOf: planned.coach?.insteadOf ?? [:])
            for receipt in try inbox.contents().receipts where receipt.coachID == coachID && receipt.isFromPairedCoach == true {
                guard let row = receipt.rows.first(where: { $0.rowID == planned.id }) else { continue }
                (done.plan, done.planDay) = (receipt.contentID, max(0, row.slot.day - 1))
                break
            }
            try changeCheckIns(record.id) {
                $0.done = Array(([done] + $0.done.filter { $0.workout != planned.id }).prefix(CoachCheckInMemory.mostDone))
            }
        } catch {
            FernletAuditLog.log("coachBook.done.notNoted")
        }
    }

    /// The plans of the coach that are saved here, by their own ids.
    func savedPlans(from coachID: UUID) throws -> [UUID] {
        let receipts = try inbox.contents().receipts.filter { $0.coachID == coachID && $0.isFromPairedCoach == true && $0.kind == .plan }
        return Set(receipts.map(\.contentID)).sorted { $0.uuidString < $1.uuidString }
    }

    /// The key a check-in for the coach of the record `id` is locked to now. Nil while this phone has heard of none.
    func receivingKey(for id: UUID) throws -> ReceivingKey? { AcceptedKey.current(for: try known(id), try acceptedKey(for: id)) }

    private func changeCheckIns(_ id: UUID, _ body: (inout CoachCheckInMemory) -> Void) throws {
        try change(id) { record in
            var memory = record.checkIns ?? CoachCheckInMemory()
            body(&memory)
            record.checkIns = memory
        }
    }
}

extension CheckIn {
    /// What is really in it, in the order the pages name them.
    nonisolated var sentParts: [Part] {
        let there: [(Part, Bool)] = [(.workouts, workouts != nil), (.food, food != nil), (.sleep, sleep != nil), (.water, water != nil), (.weight, weight != nil),
                                     (.measurements, measurements != nil), (.age, age != nil), (.goal, goal != nil), (.avoid, avoid != nil),
                                     (.injuryNotes, injuryNotes != nil), (.note, note != nil)]
        return there.filter(\.1).map(\.0)
    }
}
