// HouseholdTableKeeping.swift
// Fernlet
//
// What this device keeps in memory for the household's shared table (household step 3b), and nowhere else: the meals this person
// cooked or logged whose dishes may go on it, with the recipe as it was cooked; and how far the question "have some?" has come.
// `FernletStore+HouseholdTable.swift` and `FernletStore+HouseholdTableCooking.swift` are the only ones that write it.
//
// NOTHING OF IT IS ON DISK. What has to outlast Fernlet is three optional keys of the cooking run's own file
// (`CookingRunState.dishMealID`), and those are only in a run that began where there is a table. Nothing here, and nothing
// there, says that a decoy was open: what is cooked in one is simply never kept.

import FernletDomainModel
import FernletHousehold
import Foundation
import Observation

/// Something this person cooked, or logged from a recipe's page, whose dish may go on the table.
nonisolated struct HouseholdTableCook: Equatable, Sendable, Identifiable {
    /// The id the meal is logged under, or would be: which dish it is.
    let mealID: UUID
    /// The recipe's id in the book.
    let recipeID: UUID
    /// The recipe as it was when the cook began, with everything inside it: used also where it has been deleted meanwhile.
    let content: HouseholdRecipeContent
    /// How many servings were cooked, where that is known.
    var yield: Int?
    /// When the cook finished; `nil` while it goes on.
    var cookedAt: Date?
    /// Whether it was cooked in cooking mode. One that was only logged goes on the table when the person says so, never by itself.
    var isFromCooking = true
    /// What this person logged of it, while that is in their days.
    var logged: HouseholdTableMeal?
    /// Whether it is being settled where the dish stands: no line is shown until it is.
    var isSettling = false
    /// Whether a line may be shown on All done and on the finished cook's card: the page has been up for a minute, or the cook
    /// was finished outside Fernlet.
    var showsLine = false
    /// Whether the table can't take it, since the recipe is too long.
    var isTooLong = false

    /// Which one.
    var id: UUID { mealID }
}

/// The cooks and the question, in memory.
@MainActor
@Observable
final class HouseholdTableKeeping {
    /// The most cooks kept; past it the oldest go. Their dishes stay on the table all the same.
    static let maxCooks = 12
    /// How long All done is up before a dish goes on by itself.
    static let minute: TimeInterval = 60

    /// The cooks, the newest last.
    private(set) var cooks: [HouseholdTableCook] = []
    /// The cook of a recipe without steps that is on All done: it has no run.
    @ObservationIgnored var cookWithoutSteps: UUID?
    /// The dish of the run that was last seen under way, so that its copy goes when the run does.
    @ObservationIgnored private var underWay: UUID?
    /// The finished cooks that were looked at since Fernlet came to the front: once each.
    @ObservationIgnored var lookedAt: Set<UUID> = []
    /// A finished cook whose card is gone (6 hours) while its dish still has to go on.
    @ObservationIgnored private(set) var overdue: CookingRunState?
    /// The id the next recipe that is logged gets: the cook's that is being answered. Taken once.
    @ObservationIgnored private var nextMealID: UUID?
    /// A dish that was cooked and not logged, until its strip can be shown: the cooking screen has gone and it is known where it stands.
    @ObservationIgnored var notNow: HouseholdTableNotNow?
    /// Meals that went from the person's days while there was no table to tell (a decoy, a pause).
    @ObservationIgnored var goneUnheard: Set<UUID> = []
    /// Whether Fernlet is in front.
    @ObservationIgnored var isInFront = false
    /// Waits, for a minute on All done and a moment before the card; a test hands its own.
    @ObservationIgnored var wait: @MainActor (TimeInterval) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }

    /// How far the question has come.
    enum Asking: Equatable {
        /// Nothing is asked.
        case no
        /// What the person's other devices know is being read.
        case reading
        /// The card is up.
        case up
    }

    /// How far the question has come.
    @ObservationIgnored private(set) var asking = Asking.no
    /// The dishes the card has asked about since it came up.
    @ObservationIgnored private(set) var askedAbout: Set<HouseholdDishKey> = []
    /// Who was here when it came up, and since, in that order: people only come, they don't go while it is up. People and not their
    /// names: two may have the same, and one who is blocked meanwhile is named no more.
    @ObservationIgnored private(set) var here: [HouseholdMemberID] = []
    /// The devices of others that a catch-up was finished with, in the order they came.
    @ObservationIgnored private(set) var met: [(person: HouseholdMemberID, device: Data)] = []
    @ObservationIgnored private var readingTask: Task<Void, Never>?
    /// The cooks whose dishes are being put on the table, each until its end.
    @ObservationIgnored private var settling: [UUID: Task<Void, Never>] = [:]

    isolated deinit {
        readingTask?.cancel()
    }

    // MARK: - Cooks

    /// The cook with this meal id.
    func cook(_ mealID: UUID) -> HouseholdTableCook? { cooks.last { $0.mealID == mealID } }

    /// Keeps a cook, in place of one with the same id.
    func keep(_ cook: HouseholdTableCook) {
        cooks.removeAll { $0.mealID == cook.mealID }
        cooks.append(cook)
        if cooks.count > Self.maxCooks { cooks.removeFirst(cooks.count - Self.maxCooks) }
        if cook.cookedAt == nil { underWay = cook.mealID }
    }

    /// Changes a cook that is kept; nothing for one that isn't.
    func change(_ mealID: UUID, _ change: (inout HouseholdTableCook) -> Void) {
        guard let index = cooks.lastIndex(where: { $0.mealID == mealID }) else { return }
        change(&cooks[index])
    }

    /// Lets go of a cook: nothing of it goes on a table any more from here.
    func letGo(of mealID: UUID) {
        cooks.removeAll { $0.mealID == mealID }
        if cookWithoutSteps == mealID { cookWithoutSteps = nil }
        if underWay == mealID { underWay = nil }
        if overdue?.dishMealID == mealID { overdue = nil }
    }

    /// The run moved, here or from the Lock Screen: its finish is noted beside the copy.
    func runWasSeen(_ run: CookingRunState) {
        guard run.isFinished, let dish = run.dishMealID, cook(dish)?.cookedAt == nil else { return }
        change(dish) { $0.cookedAt = run.finishedAt ?? run.updatedAt }
        if underWay == dish { underWay = nil }
    }

    /// The run is over. One that never finished leaves nothing.
    func runEnded() {
        if let underWay { letGo(of: underWay) }
    }

    /// Whether the file of an abandoned run is kept a while: the cook finished and its 2 days aren't up, so its dish goes on the
    /// table the next time Fernlet is opened.
    func isOwedADish(of run: CookingRunState, now: Date) -> Bool {
        guard run.isFinished, run.dishMealID != nil, let finishedAt = run.finishedAt,
              now < finishedAt.addingTimeInterval(HouseholdTableDish.stays) else {
            overdue = nil
            return false
        }
        overdue = run
        return true
    }

    /// The overdue cook was seen to.
    func overdueIsDone() { overdue = nil }

    // MARK: - Settling

    /// Runs `work`, which settles where a cook's dish stands, beside what the person goes on with. It is never cancelled: the
    /// answer was given.
    func settle(_ work: @escaping @MainActor () async -> Void) {
        let id = UUID()
        settling[id] = Task { [weak self] in
            await work()
            self?.settling[id] = nil
        }
    }

    /// Waits until no cook is being settled. For tests, like the desks' own.
    func settled() async {
        // R2: bounded; each turn ends one cook's settling.
        for _ in 0 ..< 64 {
            guard let task = settling.values.first else { return }
            await task.value
        }
    }

    // MARK: - The meal's id

    /// Runs `log`, the logging of one cook, with `id` as the id the meal gets. Returns whether a meal took it.
    func logging(as id: UUID, _ log: () -> Void) -> Bool {
        nextMealID = id
        log()
        let wasTaken = nextMealID == nil
        nextMealID = nil
        return wasTaken
    }

    /// The id the meal that is being logged has to get, once; `nil` for every meal but a cook's that is being answered.
    func takeMealID() -> UUID? {
        defer { nextMealID = nil }
        return nextMealID
    }

    // MARK: - Asking

    /// Begins to ask: `read` looks at what the other devices know, and says at its end whether the card comes up.
    func beginAsking(_ read: @escaping @MainActor () async -> Bool) {
        guard asking == .no else { return }
        asking = .reading
        readingTask = Task { [weak self] in
            let comesUp = await read()
            guard !Task.isCancelled, let self, self.asking == .reading else { return }
            self.asking = comesUp ? .up : .no
            self.onAsked?()
        }
    }

    /// Called when the reading is over: draw again.
    @ObservationIgnored var onAsked: (@MainActor () -> Void)?

    /// Nothing is asked any more, or not now: the card goes, and the next one takes its names afresh.
    func stopAsking() {
        readingTask?.cancel()
        readingTask = nil
        asking = .no
        askedAbout = []
        here = []
    }

    /// The card is up with these dishes, and these people are here.
    func isAsking(about dishes: [HouseholdDishKey], here people: [HouseholdMemberID]) {
        askedAbout.formUnion(dishes)
        // R2: bounded by the people of a household.
        for person in people where !here.contains(person) { here.append(person) }
    }

    /// A catch-up with this device of somebody else's was finished.
    func hasMet(_ person: HouseholdMemberID, device: Data) {
        guard !met.contains(where: { $0.device == device }) else { return }
        met.append((person, device))
    }

    /// Whom of those met `near` still names, in the order they came. The others are forgotten: they come again.
    func metAndNear(_ near: Set<Data>) -> [(person: HouseholdMemberID, device: Data)] {
        met.removeAll { !near.contains($0.device) }
        return met
    }

    // MARK: - The end

    /// The household is open here no more: nothing is kept of it.
    func forget() {
        stopAsking()
        cooks = []
        cookWithoutSteps = nil
        underWay = nil
        overdue = nil
        nextMealID = nil
        notNow = nil
        lookedAt = []
        goneUnheard = []
        met = []
    }
}
