import FernletCoachPairing
import FernletFoundation
import Foundation
import Observation

/// One check-in for one coach while it is made: what there is, what the person chose, and what they look over.
///
/// It is only in memory and goes with its pages.
@MainActor
@Observable
final class CoachCheckInMaking: CoachUnprinted {
    /// A page above the one where the person chooses.
    enum Place: Hashable { case injuries, lookOver, workouts, food }

    /// Why the look-over didn't open.
    enum Problem { case hasNothing, cannotBeMade }

    let store: FernletStore
    let coach: CoachRecord
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private let gather: @MainActor () async throws -> CoachCheckInFacts?

    var path: [Place] = [] { didSet { if oldValue.contains(.injuries), !path.contains(.injuries) { leaveInjuries() } } }
    /// Nil until everything was read.
    private(set) var facts: CoachCheckInFacts?
    var choices = CoachCheckInChoices() { didSet { problem = nil } }
    private(set) var hasReadFirst = false
    private(set) var problem: Problem?
    /// What is looked over, and what goes. "Connect again" gives the same one.
    private(set) var handOver: CoachCheckInHandOver?
    /// It couldn't be read, or nothing about a coach may be shown: the pages close.
    private(set) var isUnavailable = false

    /// - Parameter gather: Another source of facts, for a test scene.
    init(for coach: CoachRecord, in store: FernletStore, now: @escaping () -> Date = { Date() }, gather: (@MainActor () async throws -> CoachCheckInFacts?)? = nil) {
        (self.coach, self.store, self.now) = (coach, store, now)
        self.gather = gather ?? {
            let today = now(), keys = CoachCheckInMaking.weightDays(through: today)
            let weights = await BodyWeightReader.load(from: keys.first, through: keys.last, isDecoy: store.duressSessionActive, source: HealthBodyWeightSource(),
                                                      calendar: store.bodybuildingWeekCalendar)
            return try CoachCheckInFacts.gather(for: coach, in: store, weights: weights, now: today)
        }
        do {
            guard store.mayShowCoaches else {
                isUnavailable = true
                return
            }
            let memory = try store.coachBook.checkIns(for: coach.id)
            (hasReadFirst, choices) = (memory.hasReadFirst, CoachCheckInChoices(last: memory.lastSwitches))
        } catch {
            FernletAuditLog.log("coachCheckIn.memory.unreadable")
            isUnavailable = true
        }
    }

    private static func weightDays(through today: Date) -> (first: String, last: String) {
        let first = Calendar.current.date(byAdding: .day, value: 1 - BodyWeightReader.maxDays, to: today) ?? today
        return (FernletDate.dayKey(for: first), FernletDate.dayKey(for: today))
    }

    func load() async {
        guard facts == nil, !isUnavailable else { return }
        do {
            facts = try await gather()
            isUnavailable = facts == nil
        } catch {
            FernletAuditLog.log("coachCheckIn.facts.unreadable")
            isUnavailable = true
        }
    }

    /// "I understand, go on". The page comes again next time when that couldn't be kept.
    func readFirst() {
        do { try store.coachBook.noteReadFirst(for: coach.id) } catch { FernletAuditLog.log("coachCheckIn.first.notNoted") }
        hasReadFirst = true
    }

    // MARK: Choosing

    func isOn(_ part: CheckIn.Part) -> Bool { choices.switchedOn.contains(part) }

    /// The injury notes open their page as they are switched on: the switch alone picks none.
    func set(_ part: CheckIn.Part, isOn: Bool) {
        if isOn { choices.switchedOn.insert(part) } else { choices.switchedOn.remove(part) }
        if part == .injuryNotes, isOn { path = [.injuries] }
    }

    /// The switch says whether any goes in.
    private func leaveInjuries() {
        if choices.pickedCount > 0 { choices.switchedOn.insert(.injuryNotes) } else { choices.switchedOn.remove(.injuryNotes) }
    }

    var canLookOver: Bool { facts.map { choices.areMeasurementsGood(inInches: $0.usesImperial) } ?? false }

    /// Puts it together and opens the look-over, or says why not.
    func lookOver() {
        guard let facts, canLookOver else { return }
        guard let draft = CoachCheckInDraft(facts, choices, now: now()).fitted() else {
            problem = .cannotBeMade
            return
        }
        guard !draft.checkIn.sentParts.isEmpty else {
            problem = .hasNothing
            return
        }
        handOver = CoachCheckInHandOver(draft, switches: choices.toRemember, for: coach, store: store, now: now)
        path = [.lookOver]
    }

    /// The parts that stay out and have something behind them, for "Not going in".
    var leftOut: [CheckIn.Part] {
        guard let facts, let sent = handOver?.draft.checkIn.sentParts else { return [] }
        return CheckIn.Part.asNamed.filter { !sent.contains($0) && facts.has($0, choices) }
    }
}

extension CoachCheckInFacts {
    /// Whether there is anything behind a part. What the person types counts once it is typed.
    nonisolated func has(_ part: CheckIn.Part, _ choices: CoachCheckInChoices) -> Bool {
        switch part {
        case .workouts: !workouts.isEmpty
        case .food: !food.isEmpty
        case .sleep: sleep != nil
        case .water: water != nil
        case .weight: weight != nil
        case .age: age != nil
        case .goal: goal != nil
        case .avoid: !movements.isEmpty
        case .injuryNotes: hasInjuryNotes
        case .measurements: !(choices.waist + choices.upperArm).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .note: CoachCheckInText.lines(choices.note) != nil
        case .photos: false
        }
    }
}
