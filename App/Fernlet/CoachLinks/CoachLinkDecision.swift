import FernletCoachLink
import FernletDomainModel
import FernletFoundation
import Foundation

/// Why ``CoachLinkDecision/save()`` saved nothing. Nothing changed in any of these.
nonisolated enum CoachLinkSaveProblem: Equatable, Sendable {
    /// The plan can't be saved at all: see ``CoachLinkDecision/blockers``.
    case blocked
    /// A question is still open, or the calendar changed and there is a new one.
    case questionsLeft
    /// Everything was left out.
    case nothingLeft
    /// Fernlet could not write to the phone. The link still works.
    case notSaved
}

/// One plan from a link while the person decides about it.
///
/// It asks; it never chooses. What clashes with the person's limits or equipment comes from the importer's
/// own review (``FernletStore/reviewCoachPlan(_:startingOn:)``), and answers are carried out by changing the
/// plan before that same importer saves it.
@MainActor
@Observable
final class CoachLinkDecision: Identifiable {
    /// The link.
    let link: CoachLink
    /// Who it is from.
    let standing: CoachLinkStanding
    /// Where the person trains, which the equipment questions are about.
    private(set) var location: WorkoutLocation
    /// What stops the plan, in the importer's words. With any, nothing can be saved.
    private(set) var blockers: [CoachPlanIssue] = []
    /// Why the last ``save()`` saved nothing.
    private(set) var saveProblem: CoachLinkSaveProblem?
    /// The answers so far. One whose question has gone is kept and does nothing.
    private(set) var answers: CoachLinkAnswers

    /// The link's address, for the inbox.
    @ObservationIgnored let url: URL
    /// The plan as it was handed over in person; nil for a link.
    @ObservationIgnored private let document: Data?
    @ObservationIgnored private let store: FernletStore
    @ObservationIgnored private let digest: String
    private var start: String
    private var plan: CoachPlan
    private var comparison: CoachLinkPlanComparison
    private var previous: CoachLinkReceipt?
    private var allExerciseQuestions: [CoachLinkExerciseQuestion] = []
    /// The days the plan is new to that already have a workout.
    private(set) var dayQuestions: [CoachLinkDayQuestion] = []
    private var saved: CoachLinkSavedPlan?

    /// A decision about `link`, which came from `url`. One put aside before opens with its answers and its
    /// start day.
    ///
    /// Without `startDayKey` a plan starts on its own fixed day while that is ahead, else today; one sent
    /// again keeps the start it has here, unless the coach moved it.
    ///
    /// - Parameter document: The plan as it was handed over. Nil takes the one that waits under the same `url`.
    init(link: CoachLink, standing: CoachLinkStanding, url: URL, store: FernletStore, startDayKey: String? = nil, document: Data? = nil) {
        self.link = link
        self.standing = standing
        self.url = url
        self.store = store
        digest = CoachLinkReader.digest(url)
        let kept = Self.contents(of: store.coachLinkInbox)
        let waiting = kept?.waiting.first { $0.isOf(digest: CoachLinkReader.digest(url), linkID: link.id) }
        self.document = document ?? (waiting?.url == url ? waiting?.document : nil)
        let sent = Self.sentPlan(of: link)
        let earlier = Self.previous(of: link, plan: sent, in: kept)
        let first = startDayKey ?? waiting?.startDayKey ?? Self.defaultStart(of: sent, previous: earlier, today: store.todayKey)
        let start = Self.allowed(first, previous: earlier, today: store.todayKey) ? first : store.todayKey
        self.start = start
        previous = earlier
        plan = sent
        answers = waiting?.answers ?? CoachLinkAnswers()
        location = store.trainingSettings.activeWorkoutLocation
        comparison = CoachLinkPlanComparison(plan: sent, named: sent, startingOn: start, previous: earlier, store: store)
        refresh()
    }

    // MARK: What the screens read

    /// The day plan day 1 lands on. A day gone by, or not a day, is ignored. Changing it looks at the
    /// calendar again and keeps the answers that still apply.
    var startDayKey: String {
        get { start }
        set {
            guard newValue != start, Self.allowed(newValue, previous: previous, today: store.todayKey) else { return }
            start = newValue
            refresh()
        }
    }

    /// The plan under Fernlet's exercise names, for the summary.
    var reviewedPlan: CoachPlan { plan }

    /// Whether the same plan was saved before, so only what is different changes.
    var isUpdate: Bool { previous != nil }

    /// The flagged exercises to ask about. None for a workout whose own version the person keeps.
    var exerciseQuestions: [CoachLinkExerciseQuestion] {
        let kept = Set(changeQuestions.filter { answers.changes[$0.id] == .keepMine }.map(\.record.slot))
        return allExerciseQuestions.filter { !kept.contains($0.slot) }
    }

    /// The workouts both sides changed since this plan was last saved.
    var changeQuestions: [CoachLinkChangeQuestion] { comparison.questions }

    /// How many questions are open.
    var unansweredCount: Int {
        exerciseQuestions.filter { answers.exercises[$0.id] == nil }.count
            + dayQuestions.filter { answers.days[$0.id] == nil }.count
            + changeQuestions.filter { answers.changes[$0.id] == nil }.count
    }

    /// Whether ``save()`` has everything it needs.
    var canSave: Bool { blockers.isEmpty && unansweredCount == 0 }

    /// The answer given to `question`, or nil.
    func answer(to question: CoachLinkExerciseQuestion) -> CoachLinkExerciseAnswer? { answers.exercises[question.id] }

    /// The answer given to `question`, or nil.
    func answer(to question: CoachLinkDayQuestion) -> CoachLinkDayAnswer? { answers.days[question.id] }

    /// The answer given to `question`, or nil.
    func answer(to question: CoachLinkChangeQuestion) -> CoachLinkChangeAnswer? { answers.changes[question.id] }

    // MARK: Answers

    /// Answers `question`. "Use the backup" is ignored when there is none that passes.
    func answer(_ question: CoachLinkExerciseQuestion, _ answer: CoachLinkExerciseAnswer) {
        guard answer != .useBackup || question.backup != nil else { return }
        answers.exercises[question.id] = answer
    }

    /// Answers `question`.
    func answer(_ question: CoachLinkDayQuestion, _ answer: CoachLinkDayAnswer) {
        answers.days[question.id] = answer
    }

    /// Answers every day question the same way ("Do the same for all 3").
    func answerAllDays(_ answer: CoachLinkDayAnswer) {
        for question in dayQuestions { answers.days[question.id] = answer }
    }

    /// Answers `question`.
    func answer(_ question: CoachLinkChangeQuestion, _ answer: CoachLinkChangeAnswer) {
        answers.changes[question.id] = answer
    }

    // MARK: Endings

    /// Saves the plan, or nil with ``saveProblem`` set and nothing changed. Looks at the calendar once more
    /// first, so an answer never settles something the person has not seen.
    func save() -> CoachLinkSavedPlan? {
        if let saved { return saved }
        refresh()
        saveProblem = nil
        guard blockers.isEmpty else { return refuse(.blocked) }
        guard unansweredCount == 0 else { return refuse(.questionsLeft) }
        let settlement = settlement()
        guard !settlement.settled.slots.isEmpty || previous != nil else { return refuse(.nothingLeft) }
        guard let result = CoachLinkSaver.save(settlement, into: store) else { return refuse(.notSaved) }
        saved = result
        return result
    }

    /// Puts the link in the inbox with the answers so far. False when it could not be written; the link in
    /// the message still works.
    @discardableResult func decideLater() -> Bool {
        let waiting = CoachLinkWaiting(digest: digest, linkID: link.id, url: url, keptAt: Date(), title: plan.title,
                                       coachName: standing.name ?? "", startDayKey: start,
                                       unansweredCount: unansweredCount, answers: answers,
                                       document: document, coachID: document == nil ? nil : link.coach?.id)
        return changeInbox { kept in
            // The first time it was put aside is what keeps it readable.
            var entry = waiting
            entry.keptAt = kept.waiting.first { $0.isOfSameLink(as: entry) }?.keptAt ?? entry.keptAt
            kept.waiting.removeAll { $0.isOfSameLink(as: entry) }
            kept.waiting.insert(entry, at: 0)
        }
    }

    /// "Don't keep it": takes the link out of the inbox if it was waiting. False when that failed.
    @discardableResult func dontKeep() -> Bool {
        changeInbox { [digest, link] kept in kept.waiting.removeAll { $0.isOf(digest: digest, linkID: link.id) } }
    }

    private func changeInbox(_ change: (inout CoachLinkInboxContents) -> Void) -> Bool {
        do {
            try store.coachLinkInbox.update(change)
            return true
        } catch {
            FernletAuditLog.log("coachLink.inbox.writeFailed")
            return false
        }
    }

    private func refuse(_ problem: CoachLinkSaveProblem) -> CoachLinkSavedPlan? {
        saveProblem = problem
        return nil
    }
}

// MARK: - Reading the plan and the calendar

extension CoachLinkDecision {
    /// Reviews the plan against the calendar, the person's limits and their place, as they are now.
    private func refresh() {
        let sent = Self.sentPlan(of: link)
        previous = Self.previous(of: link, plan: sent, in: Self.contents(of: store.coachLinkInbox))
        if !Self.allowed(start, previous: previous, today: store.todayKey) { start = store.todayKey }
        var asked = sent
        asked.edits = []
        let review = store.reviewCoachPlan(sent.edits.isEmpty ? sent : asked, startingOn: start)
        plan = review.plan
        blockers = (sent.edits.isEmpty ? [] : [Self.changesIssue(in: sent)]) + review.blockers
        location = store.trainingSettings.activeWorkoutLocation
        comparison = CoachLinkPlanComparison(plan: sent, named: plan, startingOn: start, previous: previous, store: store)
        let slots = comparison.writes.union(comparison.questions.filter { $0.theirs != nil }.map(\.record.slot))
        allExerciseQuestions = exerciseQuestions(in: slots, flags: review.safetyFlags)
        dayQuestions = dayQuestions(for: slots)
    }

    /// A flag's reason depends only on the exercise, the place and the person, so it holds wherever the
    /// exercise is; the questions are per occurrence.
    private func exerciseQuestions(in slots: Set<CoachLinkSlot>, flags: [CoachPlanSafetyFlag]) -> [CoachLinkExerciseQuestion] {
        let reasons = Dictionary(flags.map { ($0.exerciseKey, $0.reason) }, uniquingKeysWith: { first, _ in first })
        var questions: [CoachLinkExerciseQuestion] = []
        for (slot, day, session) in sessions(in: slots) {
            for (position, exercise) in session.exercises.enumerated() {
                guard let reason = reasons[CoachPlan.normalizedName(exercise.name)] else { continue }
                let backup = exercise.backup.flatMap { reasons[CoachPlan.normalizedName($0.name)] == nil ? $0 : nil }
                questions.append(CoachLinkExerciseQuestion(
                    id: CoachLinkPlanSettler.spot(slot, position), slot: slot, position: position,
                    dayKey: comparison.dayKeys[slot] ?? start, sessionTitle: session.title.isEmpty ? day.title : session.title,
                    exercise: exercise, reason: reason, backup: backup))
            }
        }
        return questions
    }

    /// Days with a workout of the person's that this plan has not been on before. A day it is already on was
    /// answered when it was saved.
    private func dayQuestions(for slots: Set<CoachLinkSlot>) -> [CoachLinkDayQuestion] {
        let known = Set(previous?.rows.map(\.rowID) ?? [])
        let knownDays = Set(previous?.rows.map(\.dayKey) ?? [])
        let byDay = Dictionary(grouping: sessions(in: slots), by: \.slot.day)
        return byDay.keys.sorted().compactMap { day -> CoachLinkDayQuestion? in
            guard let found = byDay[day], let slot = found.first?.slot, let dayKey = comparison.dayKeys[slot],
                  !knownDays.contains(dayKey) else { return nil }
            let yours = store.loadDay(for: dayKey).plannedWorkouts
            guard !yours.isEmpty, !yours.contains(where: { known.contains($0.id) }) else { return nil }
            let state = CoachLinkFingerprint.digest(yours.flatMap { [$0.id.uuidString, CoachLinkFingerprint.row($0)] })
            return CoachLinkDayQuestion(id: "\(dayKey)/\(day)#\(state)", dayKey: dayKey, yours: yours, theirs: found.map(\.session))
        }
    }

    /// The sessions at `slots`, in the plan's order.
    private func sessions(in slots: Set<CoachLinkSlot>) -> [(slot: CoachLinkSlot, day: CoachPlanDay, session: CoachSession)] {
        plan.days.sorted { $0.dayIndex < $1.dayIndex }.flatMap { day in
            day.sessions.enumerated().compactMap { place, session in
                let slot = CoachLinkSlot(day: day.dayIndex, session: place)
                return slots.contains(slot) ? (slot, day, session) : nil
            }
        }
    }

    /// The plan to save and everything the saver needs with it. Only for a decision with nothing open.
    private func settlement() -> CoachLinkSettlement {
        let taken = changeQuestions.filter { answers.changes[$0.id] == .useTheirs }
        let slots = comparison.writes.union(taken.filter { $0.theirs != nil }.map(\.record.slot))
        var settled = CoachLinkPlanSettler.settled(plan, slots: slots, answers: openAnswers)
        // A stranger's link can name any coach's id. Kept on the workout, it would one day draw that coach.
        if standing.isStranger { settled.plan.coachID = nil }
        var removals = comparison.removals
        for question in taken {
            guard let mine = question.mine, let dayKey = question.mineDayKey else { continue }
            removals.append(CoachLinkDatedRow(dayKey: dayKey, row: mine, slot: question.record.slot))
        }
        let swapped = dayQuestions.filter { answers.days[$0.id] == .swap }.map { ($0.dayKey, CoachPlanCollisionPolicy.replace) }
        let receipt = CoachLinkReceipt(
            digest: digest, linkID: link.id, kind: .plan, contentID: plan.planID, title: plan.title, coachID: link.coach?.id,
            isFromPairedCoach: standing.isStranger ? nil : true, coachName: standing.name ?? "", savedAt: Date(), startDayKey: start, sentStartDayKey: Self.fixedStart(of: plan))
        return CoachLinkSettlement(
            link: link, standing: standing, settled: settled, startDayKey: start, comparison: comparison, removals: removals,
            carried: comparison.carried + changeQuestions.filter { answers.changes[$0.id] == .keepMine }.map(\.record),
            dayPolicies: Dictionary(swapped, uniquingKeysWith: { first, _ in first }),
            previous: previous, receipt: receipt, choices: choices())
    }

    /// The answers to the exercise questions asked now, and no older ones.
    private var openAnswers: [String: CoachLinkExerciseAnswer] {
        let open = Set(exerciseQuestions.map(\.id))
        return answers.exercises.filter { open.contains($0.key) }
    }

    /// What was chosen, in the order of the days.
    private func choices() -> [CoachLinkChoice] {
        var made: [CoachLinkChoice] = []
        for question in exerciseQuestions {
            let name = question.exercise.coachName ?? question.exercise.name
            let kind: CoachLinkChoice.Kind = switch answers.exercises[question.id] {
            case .useBackup: .usedBackup(backup: question.backup?.name ?? name, insteadOf: name)
            case .leaveOut: .leftOut(name)
            case .keep, nil: .kept(name)
            }
            made.append(CoachLinkChoice(id: "exercise/\(question.id)", dayKey: question.dayKey, kind: kind))
        }
        for question in dayQuestions {
            made.append(CoachLinkChoice(id: "day/\(question.id)", dayKey: question.dayKey,
                                        kind: answers.days[question.id] == .swap ? .swapped(question.yours) : .keptBoth(question.yours)))
        }
        for question in changeQuestions {
            made.append(CoachLinkChoice(id: "change/\(question.id)", dayKey: question.dayKey,
                                        kind: answers.changes[question.id] == .useTheirs ? .usedTheirs : .keptMine))
        }
        // Stable within a day: exercises, then the day, then a change.
        return made.enumerated().sorted { ($0.element.dayKey, $0.offset) < ($1.element.dayKey, $1.offset) }.map(\.element)
    }
}

// MARK: - The rules

extension CoachLinkDecision {
    /// The link's plan. A recipe has none, and an empty plan blocks itself.
    private static func sentPlan(of link: CoachLink) -> CoachPlan {
        guard case .plan(let plan) = link.content else {
            return CoachPlan(title: CoachPlan.untitled, coachDisplayName: "", days: [])
        }
        return plan
    }

    /// The receipt of the same plan saved before, from the same coach's id. The names may differ.
    private static func previous(of link: CoachLink, plan: CoachPlan, in kept: CoachLinkInboxContents?) -> CoachLinkReceipt? {
        kept?.receipts.first { $0.kind == .plan && $0.contentID == plan.planID && $0.coachID == link.coach?.id }
    }

    /// The day the coach's plan asks to start on.
    private static func fixedStart(of plan: CoachPlan) -> String? {
        guard case .fixedDate(let dayKey) = plan.startPolicy, FernletDate.date(fromDayKey: dayKey) != nil else { return nil }
        return dayKey
    }

    private static func defaultStart(of plan: CoachPlan, previous: CoachLinkReceipt?, today: String) -> String {
        let fixed = fixedStart(of: plan)
        if let kept = previous?.startDayKey, fixed == previous?.sentStartDayKey || (fixed ?? "") < today { return kept }
        return max(fixed ?? today, today)
    }

    /// Whether a plan can start on `dayKey`: a real day, today or later, or the start it already has.
    private static func allowed(_ dayKey: String, previous: CoachLinkReceipt?, today: String) -> Bool {
        guard let date = FernletDate.date(fromDayKey: dayKey), FernletDate.dayKey(for: date) == dayKey else { return false }
        return dayKey >= today || dayKey == previous?.startDayKey
    }

    /// A link brings new workouts. Changes to workouts already planned need the review a pasted plan gets,
    /// so a plan holding any is refused whole rather than saved without them.
    private static func changesIssue(in plan: CoachPlan) -> CoachPlanIssue {
        CoachPlanIssue(kind: .blocking, subject: plan.title, detail: String(
            localized: "coachLink.blocked.changes",
            defaultValue: "This plan changes workouts you already have, and a link can only bring new ones.",
            comment: "Shown when a plan opened from a coach's link can't be saved, because it tries to rewrite workouts already on the person's calendar."))
    }

    /// What the inbox holds, or nil when it can't be read. ``CoachLinkSaver`` then refuses to save.
    private static func contents(of inbox: CoachLinkInbox) -> CoachLinkInboxContents? {
        do {
            return try inbox.contents()
        } catch {
            FernletAuditLog.log("coachLink.inbox.unreadable")
            return nil
        }
    }
}
