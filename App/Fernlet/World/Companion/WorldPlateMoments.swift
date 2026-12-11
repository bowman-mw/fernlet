import FernletDomainModel
import Observation
import SwiftUI

/// Where a screen tells Sprout that something happened (Game feel item 1): `WorldPlateMoments.post(.photoAdded)`.
/// The plate on screen plays the moment's reaction and says its line; with no plate on screen, on a Private
/// page, at night and on an unwell or resting day nothing happens. A moment posted from a sheet plays once the
/// sheet has closed.
///
/// Most moments need no call: the plate watches the day itself (``WorldPlateDaySnapshot``) for a meal, water,
/// a workout, sleep, a care task, a mood and a saved recipe, whichever screen logged them.
@Observable
final class WorldPlateMoments {
    /// One posted moment; the serial tells two of the same kind apart.
    nonisolated struct Posted: Equatable, Sendable {
        /// What happened.
        let moment: WorldPlateMoment
        /// Its place in this run's posts.
        let serial: Int
    }

    /// The one hub for the app.
    static let shared = WorldPlateMoments()

    /// The moment posted last.
    private(set) var latest: Posted?
    /// How many lines each set has given this run, so the next line differs.
    @ObservationIgnored private var turns: [String: Int] = [:]
    /// The panels a decoy session has opened with a line: a decoy keeps nothing on disk.
    @ObservationIgnored private var decoySpoken: Set<String> = []

    /// Tells the plate on screen that `moment` happened.
    static func post(_ moment: WorldPlateMoment) {
        shared.latest = Posted(moment: moment, serial: (shared.latest?.serial ?? 0) + 1)
    }

    /// The next turn for a set of lines: the day's number, so each day starts on a different line, plus how
    /// many this run has already said.
    func nextTurn(for set: String, at date: Date = Date(), calendar: Calendar = .current) -> Int {
        let said = turns[set, default: 0]
        turns[set] = said + 1
        return (calendar.ordinality(of: .day, in: .era, for: date) ?? 0) + said
    }

    /// Whether Sprout has already opened `panel` with a line today. A decoy session reads memory only.
    func hasSpoken(on panel: WorldPanel, dayKey: String, decoy: Bool) -> Bool {
        decoy ? decoySpoken.contains(panel.rawValue) : WorldPlateVoice.spokenPanels(on: dayKey).contains(panel.rawValue)
    }

    /// Records that Sprout opened `panel` with a line today.
    func recordSpoken(on panel: WorldPanel, dayKey: String, decoy: Bool) {
        if decoy {
            decoySpoken.insert(panel.rawValue)
        } else {
            WorldPlateVoice.recordSpoken(panel, on: dayKey)
        }
    }
}

/// What the plate reads of the day to notice a moment by itself: counts and the latest mood, never what was
/// logged. Two snapshots of the same day are compared (``moment(from:to:)``); nothing is stored.
nonisolated struct WorldPlateDaySnapshot: Equatable {
    /// The latest quick mood: which check-in, and its tag.
    nonisolated struct Mood: Equatable {
        /// The check-in's id.
        let id: UUID
        /// How the day felt.
        let tag: FeelingTag
    }

    /// The day's key.
    var day = ""
    /// Meals logged.
    var meals = 0
    /// Bottles of water.
    var bottles = 0
    /// Workouts the person logged (Apple Health's imports don't count).
    var workouts = 0
    /// Last night's sleep.
    var sleep: SleepLog?
    /// Care tasks ticked.
    var care = 0
    /// The latest "How today felt".
    var mood: Mood?
    /// Recipes in the book.
    var recipes = 0

    /// What happened between two snapshots of one day, or nil: a meal before water before a workout, sleep, a
    /// care task, a mood and a recipe, since logging a meal can save a recipe too. Only a rise counts (Undo and
    /// Edit day take things away), and a new day is never a moment.
    static func moment(from old: WorldPlateDaySnapshot, to new: WorldPlateDaySnapshot) -> WorldPlateMoment? {
        guard old.day == new.day else { return nil }
        if new.meals > old.meals { return .mealLogged }
        if new.bottles > old.bottles { return .waterLogged }
        if new.workouts > old.workouts { return .workoutSaved }
        if new.sleep != old.sleep, new.sleep != nil { return .sleepSaved }
        if new.care > old.care { return .careTicked }
        if new.mood != old.mood, new.mood != nil { return .moodPicked }
        if new.recipes > old.recipes { return .recipeSaved }
        return nil
    }
}

extension WorldPlateDaySnapshot {
    /// The day as `store` holds it now (a decoy session's journal is its own).
    @MainActor
    init(store: FernletStore) {
        let day = store.day
        self.day = day.date
        meals = day.meals.count
        bottles = day.bottleCount
        workouts = day.workouts.filter { $0.healthKitUUID == nil }.count
        sleep = day.sleep
        // A counter's tap marks ("<id>#<n>") are not tasks of their own.
        care = day.completedPersonalCareTaskIDs.filter { !$0.contains("#") }.count
        mood = store.todayJournals.last { $0.isQuickMood }.map { Mood(id: $0.id, tag: $0.tag) }
        recipes = store.recipes.count + store.savedRecipes.count
    }
}

extension EnvironmentValues {
    /// The store a panel's plate draws Sprout from; nil (outside the app's root) draws none.
    @Entry var worldPlateStore: FernletStore? = nil
}
