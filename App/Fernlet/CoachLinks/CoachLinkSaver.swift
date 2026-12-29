import FernletCoachLink
import FernletDomainModel
import FernletExchange
import FernletFoundation
import Foundation

/// A decided plan, ready to save: the plan with its answers carried out, and what makes room for it.
struct CoachLinkSettlement {
    /// The link.
    var link: CoachLink
    /// Who it is from.
    var standing: CoachLinkStanding
    /// The plan to write.
    var settled: CoachLinkPlanSettler.Settled
    /// The day plan day 1 lands on.
    var startDayKey: String
    /// What the plan was compared with.
    var comparison: CoachLinkPlanComparison
    /// Workouts of the same plan that go first.
    var removals: [CoachLinkDatedRow]
    /// Receipt rows of the workouts that stay as they are.
    var carried: [CoachLinkReceiptRow]
    /// The days where the plan replaces what the person had.
    var dayPolicies: [String: CoachPlanCollisionPolicy]
    /// The receipt this one takes over from, when the plan was saved before.
    var previous: CoachLinkReceipt?
    /// The receipt to write, still without its rows.
    var receipt: CoachLinkReceipt
    /// What the person chose.
    var choices: [CoachLinkChoice]
}

/// Everything needed to put the calendar back. In memory, with the saved page.
struct CoachLinkUndo {
    /// One planned workout the link wrote.
    struct Added {
        /// Its id.
        var rowID: UUID
        /// Its day.
        var dayKey: String
        /// Its digest as written.
        var written: String
        /// The session it came from.
        var slot: CoachLinkSlot?
    }

    /// What was written.
    var added: [Added] = []
    /// What was taken away: the day, the workout, and the slot whose new workout replaced it, if one did.
    var removed: [(dayKey: String, row: PlannedWorkout, slot: CoachLinkSlot?)] = []
    /// Exercises added to the person's list.
    var exerciseNames: [String] = []
    /// The earlier receipt of the same plan.
    var previous: CoachLinkReceipt?
}

/// A plan that was saved, for its page.
struct CoachLinkSavedPlan: Identifiable {
    /// One day of the plan.
    struct Day: Identifiable, Equatable {
        /// The day.
        var id: String { dayKey }
        /// The day.
        var dayKey: String
        /// The plan's workouts on it, as they are on the calendar.
        var workouts: [PlannedWorkout]
    }

    /// The link's id.
    var id: UUID { link.id }
    /// The link: its video count, and its plan's own note.
    let link: CoachLink
    /// Who it is from.
    let standing: CoachLinkStanding
    /// Its receipt: the title and the start day.
    let receipt: CoachLinkReceipt
    /// Its workouts from today on, a plan's kept ones included.
    let days: [Day]
    /// What the person chose, in the order of the days.
    let choices: [CoachLinkChoice]
    /// Whether it took over from the same plan saved before.
    let isUpdate: Bool
    /// What ``CoachLinkSaver`` needs.
    let undo: CoachLinkUndo

    /// How many workouts it has.
    var workoutCount: Int { days.reduce(0) { $0 + $1.workouts.count } }

    /// The coach's note on the plan, if any.
    var note: String? {
        guard case .plan(let plan) = link.content, let notes = plan.notes, !notes.isEmpty else { return nil }
        return notes
    }
}

/// A recipe that was saved, for its page.
struct CoachLinkSavedRecipe: Identifiable {
    /// The link's id.
    var id: UUID { link.id }
    /// The link.
    let link: CoachLink
    /// Who it is from.
    let standing: CoachLinkStanding
    /// Its receipt.
    let receipt: CoachLinkReceipt
    /// The recipe in the book.
    let recipe: RecipeDefinition
    /// Recipes it uses that came along and were new here.
    let alsoAdded: [RecipeDefinition]
}

/// Writes a decided plan or a recipe, and takes it back.
///
/// **Order: the store, then the receipt.** The inbox is read before anything is touched, the workouts are
/// written and flushed, and the receipt goes last, in the same write that takes the link off the waiting
/// list. A step that fails puts everything back and answers nil, so a plan is never half saved, and never
/// marked as saved when it is not. If the app dies between the flush and the receipt the plan is there without
/// one: the next tap shows those days as already taken rather than losing anything.
@MainActor
enum CoachLinkSaver {
    // MARK: A plan

    /// Saves `settlement`, or changes nothing and answers nil.
    static func save(_ settlement: CoachLinkSettlement, into store: FernletStore) -> CoachLinkSavedPlan? {
        guard canReadInbox(of: store) else { return nil }
        let slots = settlement.settled.slots
        let written = slots.compactMap { settlement.comparison.dayKeys[$0] }
        let touched = Set(written + settlement.removals.map(\.dayKey))
        let before = rows(on: touched, in: store)
        let exercises = Set(store.settings.customExercises.map(\.name))
        for old in settlement.removals { store.deletePlannedWorkout(old.row, date: old.dayKey) }
        let applied = slots.isEmpty || apply(settlement, to: store)
        var undo = changes(since: before, settlement: settlement, in: store)
        undo.exerciseNames = store.settings.customExercises.map(\.name).filter { !exercises.contains($0) }
        let isWhole = undo.added.count == slots.count && undo.added.allSatisfy { $0.slot != nil }
        guard applied, isWhole, store.flushPendingSnapshotSave() else {
            return giveUp(undo, in: store, reason: "store")
        }
        let receipt = finished(settlement, added: undo.added, today: store.todayKey)
        guard write(receipt, today: store.todayKey, in: store) else {
            return giveUp(undo, in: store, reason: "receipt")
        }
        return CoachLinkSavedPlan(link: settlement.link, standing: settlement.standing, receipt: receipt,
                                  days: days(of: receipt, in: store), choices: settlement.choices,
                                  isUpdate: settlement.previous != nil, undo: undo)
    }

    /// Takes a saved plan back, from its page: removes the workouts it wrote that were not done or edited
    /// since, restores the ones it replaced, removes exercises it added that nothing uses, and forgets the
    /// receipt so the link works again. False when the phone could not be written to; it can be tried again.
    static func undo(_ saved: CoachLinkSavedPlan, in store: FernletStore) -> Bool {
        reverse(saved.undo, in: store)
        guard store.flushPendingSnapshotSave() else { return false }
        return forget(saved.receipt, bringingBack: saved.undo.previous, in: store)
    }

    private static func apply(_ settlement: CoachLinkSettlement, to store: FernletStore) -> Bool {
        let review = store.reviewCoachPlan(settlement.settled.plan, startingOn: settlement.startDayKey)
        return store.applyCoachPlan(review, startingOn: settlement.startDayKey, struckExerciseKeys: [],
                                    collisionPolicy: .keepBoth, dayPolicies: settlement.dayPolicies) != nil
    }

    /// The planned workouts on `dayKeys`.
    private static func rows(on dayKeys: Set<String>, in store: FernletStore) -> [String: [PlannedWorkout]] {
        Dictionary(uniqueKeysWithValues: dayKeys.map { ($0, store.loadDay(for: $0).plannedWorkouts) })
    }

    /// What is different on the days of `before`. The importer writes a day's sessions in order, so its new
    /// workouts pair with that day's slots one by one.
    private static func changes(since before: [String: [PlannedWorkout]], settlement: CoachLinkSettlement,
                                in store: FernletStore) -> CoachLinkUndo {
        var undo = CoachLinkUndo(previous: settlement.previous)
        let replaced = Dictionary(settlement.removals.map { ($0.row.id, $0.slot) }, uniquingKeysWith: { first, _ in first })
        for (dayKey, old) in before.sorted(by: { $0.key < $1.key }) {
            let now = store.loadDay(for: dayKey).plannedWorkouts
            let fresh = now.filter { row in !old.contains { $0.id == row.id } }
            let slots = settlement.settled.slots.filter { settlement.comparison.dayKeys[$0] == dayKey }
            for (place, row) in fresh.enumerated() {
                undo.added.append(.init(rowID: row.id, dayKey: dayKey, written: CoachLinkFingerprint.row(row),
                                        slot: slots.indices.contains(place) ? slots[place] : nil))
            }
            for row in old where !now.contains(where: { $0.id == row.id }) {
                undo.removed.append((dayKey, row, replaced[row.id]))
            }
        }
        return undo
    }

    private static func giveUp(_ undo: CoachLinkUndo, in store: FernletStore, reason: String) -> CoachLinkSavedPlan? {
        reverse(undo, in: store)
        let isBack = store.flushPendingSnapshotSave()
        FernletAuditLog.log("coachLink.save.failed", context: ["reason": reason, "putBack": String(isBack)])
        return nil
    }

    /// Puts the calendar and the exercise list back. Safe to run twice.
    private static func reverse(_ undo: CoachLinkUndo, in store: FernletStore) {
        var staying = Set<CoachLinkSlot>()
        for added in undo.added {
            let now = store.loadDay(for: added.dayKey).plannedWorkouts.first { $0.id == added.rowID }
            if let now, CoachLinkFingerprint.row(now) == added.written {
                store.deletePlannedWorkout(now, date: added.dayKey)
            } else if let slot = added.slot, now != nil || isDone(added, in: store) {
                staying.insert(slot)
            }
        }
        for (dayKey, row, slot) in undo.removed {
            // The coach's earlier version doesn't come back beside a newer one that was done or edited.
            if let slot, staying.contains(slot) { continue }
            guard !store.loadDay(for: dayKey).plannedWorkouts.contains(where: { $0.id == row.id }) else { continue }
            store.planWorkout(row, date: dayKey)
        }
        removeUnusedExercises(undo.exerciseNames, from: store)
    }

    private static func isDone(_ added: CoachLinkUndo.Added, in store: FernletStore) -> Bool {
        store.loadDay(for: added.dayKey).workouts.contains { $0.plannedWorkoutID == added.rowID }
    }

    /// Removes the exercises in `names` that no planned or logged workout names.
    private static func removeUnusedExercises(_ names: [String], from store: FernletStore) {
        guard !names.isEmpty else { return }
        let texts = store.loadDays().values.flatMap { day in
            day.plannedWorkouts.map(\.exercises) + day.workouts.map(\.exercises)
        }
        for name in names where !texts.contains(where: { $0.localizedCaseInsensitiveContains(name) }) {
            store.deleteCustomExercise(named: name)
        }
    }

    /// `settlement`'s receipt with its rows: the workouts just written, and the ones left standing.
    private static func finished(_ settlement: CoachLinkSettlement, added: [CoachLinkUndo.Added], today: String) -> CoachLinkReceipt {
        var receipt = settlement.receipt
        let written = added.compactMap { row in
            row.slot.map {
                CoachLinkReceiptRow(slot: $0, rowID: row.rowID, dayKey: row.dayKey, written: row.written,
                                    sent: settlement.comparison.sent[$0] ?? "")
            }
        }
        receipt.rows = (settlement.carried + written).filter { $0.dayKey >= today }
            .sorted { ($0.dayKey, $0.slot.session) < ($1.dayKey, $1.slot.session) }
        let gone = (settlement.previous?.dayKeys ?? []).filter { $0 < today }
        // A workout the coach took out and the person kept is theirs now, not a day of the plan.
        receipt.dayKeys = Set(gone + receipt.rows.filter { !$0.sent.isEmpty }.map(\.dayKey)).sorted()
        return receipt
    }

    /// The plan's workouts that are on the calendar now, wherever the person has put them.
    private static func days(of receipt: CoachLinkReceipt, in store: FernletStore) -> [CoachLinkSavedPlan.Day] {
        let ids = Set(receipt.rows.map(\.rowID))
        return store.loadDays().compactMap { dayKey, day in
            let workouts = day.plannedWorkouts.filter { ids.contains($0.id) }
            return workouts.isEmpty ? nil : CoachLinkSavedPlan.Day(dayKey: dayKey, workouts: workouts)
        }.sorted { $0.dayKey < $1.dayKey }
    }

    // MARK: A recipe

    /// Puts the link's recipe in the recipe book, through the importer every shared recipe uses. Nil, with
    /// nothing changed, when it can't be saved.
    static func saveRecipe(_ link: CoachLink, url: URL, standing: CoachLinkStanding, into store: FernletStore) -> CoachLinkSavedRecipe? {
        guard case .recipe(let payload) = link.content, canReadInbox(of: store) else { return nil }
        let held = Set(store.recipes.map(\.id))
        let imported: RecipeDefinition
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.withoutEscapingSlashes]
            imported = try store.importRecipe(from: String(decoding: try encoder.encode(payload), as: UTF8.self), id: UUID())
        } catch {
            FernletAuditLog.log("coachLink.recipe.refused")
            return nil
        }
        let recipe = store.recipes.first { $0.id == imported.id } ?? imported
        let others = store.recipes.filter { !held.contains($0.id) && $0.id != recipe.id }
        let receipt = CoachLinkReceipt(digest: CoachLinkReader.digest(url), linkID: link.id, kind: .recipe, contentID: recipe.id,
                                       title: recipe.name, coachID: link.coach?.id, isFromPairedCoach: standing.isStranger ? nil : true,
                                       coachName: standing.name ?? "", savedAt: Date())
        guard store.flushPendingSnapshotSave(), write(receipt, today: store.todayKey, in: store) else {
            for added in [recipe] + others { store.deleteRecipe(added) }
            let isBack = store.flushPendingSnapshotSave()
            FernletAuditLog.log("coachLink.save.failed", context: ["reason": "recipe", "putBack": String(isBack)])
            return nil
        }
        return CoachLinkSavedRecipe(link: link, standing: standing, receipt: receipt, recipe: recipe, alsoAdded: others)
    }

    /// Takes a saved recipe back out of the book, with the recipes that came along for it and nothing else
    /// uses. False, with nothing changed, when it was edited since; false too when the phone could not be
    /// written to.
    static func undo(_ saved: CoachLinkSavedRecipe, in store: FernletStore) -> Bool {
        if let now = store.recipes.first(where: { $0.id == saved.recipe.id }) {
            guard now.updatedAt == saved.recipe.updatedAt else { return false }
            store.deleteRecipe(now)
        }
        // Last first: a recipe that came along can use one before it.
        for other in saved.alsoAdded.reversed() {
            guard let now = store.recipes.first(where: { $0.id == other.id }), now.updatedAt == other.updatedAt,
                  store.recipesUsing(now).isEmpty else { continue }
            store.deleteRecipe(now)
        }
        guard store.flushPendingSnapshotSave() else { return false }
        return forget(saved.receipt, bringingBack: nil, in: store)
    }

    // MARK: The inbox

    private static func canReadInbox(of store: FernletStore) -> Bool {
        do {
            _ = try store.coachLinkInbox.contents()
            return true
        } catch {
            FernletAuditLog.log("coachLink.inbox.unreadable")
            return false
        }
    }

    /// Records `receipt` and takes its link off the waiting list, in one write. Older receipts of the same
    /// plan lose their rows, and every receipt its days gone by.
    private static func write(_ receipt: CoachLinkReceipt, today: String, in store: FernletStore) -> Bool {
        change(store.coachLinkInbox) { kept in
            kept.waiting.removeAll { $0.isOfSameLink(as: receipt) }
            kept.receipts.removeAll { $0.isOfSameLink(as: receipt) }
            for index in kept.receipts.indices {
                let isOlder = kept.receipts[index].contentID == receipt.contentID && kept.receipts[index].coachID == receipt.coachID
                kept.receipts[index].rows.removeAll { isOlder || $0.dayKey < today }
            }
            kept.receipts.insert(receipt, at: 0)
        }
    }

    /// Forgets `receipt`, and gives the earlier one of the same plan its rows again.
    private static func forget(_ receipt: CoachLinkReceipt, bringingBack previous: CoachLinkReceipt?, in store: FernletStore) -> Bool {
        change(store.coachLinkInbox) { kept in
            kept.receipts.removeAll { $0.digest == receipt.digest || $0.digest == previous?.digest }
            if let previous { kept.receipts.insert(previous, at: 0) }
        }
    }

    private static func change(_ inbox: CoachLinkInbox, _ body: (inout CoachLinkInboxContents) -> Void) -> Bool {
        do {
            try inbox.update(body)
            return true
        } catch {
            FernletAuditLog.log("coachLink.inbox.writeFailed")
            return false
        }
    }
}
