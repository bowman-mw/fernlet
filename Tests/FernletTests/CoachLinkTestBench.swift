import FernletCoachLink
import FernletDomainModel
import FernletFoundation
import Foundation
@testable import Fernlet

/// A store with an inbox file of its own, and links made the way the Coach app makes them.
@MainActor
struct CoachLinkTestBench {
    nonisolated static let coachID = UUID(uuidString: "11111111-2222-4333-8444-555555555555") ?? UUID()
    nonisolated static let bench = CoachExercise(name: "Bench press", sets: 3, reps: "8", restSeconds: 90)
    nonisolated static let row = CoachExercise(name: "Barbell row", sets: 3, reps: "10", restSeconds: 60)
    nonisolated static let plank = CoachExercise(name: "Plank", sets: 2, reps: "30 s")
    nonisolated static let sam = CoachLinkStanding.yourCoach(name: "Sam")
    nonisolated static let stranger = CoachLinkStanding.stranger(claimedName: "Sam")

    let store: FernletStore
    let inboxURL: URL

    init() {
        store = makeTestStore()
        inboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("coach-links-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("CoachLinkInbox.json", isDirectory: false)
        store.coachLinkInbox = CoachLinkInbox(fileURL: inboxURL)
    }

    /// The day `offset` days from the store's today.
    func day(_ offset: Int) -> String {
        FernletStore.dayKey(startingOn: store.todayKey, offsetBy: offset) ?? ""
    }

    func rows(_ offset: Int) -> [PlannedWorkout] { store.loadDay(for: day(offset)).plannedWorkouts }

    /// A new inbox over the same file, as after a relaunch.
    func relaunch() { store.coachLinkInbox = CoachLinkInbox(fileURL: inboxURL) }

    /// Puts a workout of the person's own on a day.
    @discardableResult func planSwim(on offset: Int) -> PlannedWorkout {
        let swim = PlannedWorkout(name: "Swim", split: .cardio, source: .user, mode: .activity, activityType: .swimmingPool,
                                  exercises: "Swim", notes: "", duration: 30)
        store.planWorkout(swim, date: day(offset))
        return swim
    }

    func open(_ url: URL, _ standing: CoachLinkStanding? = nil, isDecoy: Bool = false, now: Date = Date()) -> CoachLinkArrival {
        CoachLinksFeature.$testOverride.withValue(true) {
            CoachLinkReceiver.open(url, store: store, isDecoy: isDecoy, standing: standing, now: now)
        }
    }

    func decide(_ url: URL, _ standing: CoachLinkStanding = stranger) throws -> CoachLinkDecision {
        CoachLinkDecision(link: try CoachLinkReader.read(url), standing: standing, url: url, store: store)
    }

    static func session(_ title: String, _ exercises: [CoachExercise]) -> CoachSession {
        CoachSession(title: title, exercises: exercises)
    }

    /// A plan with one day for each list of sessions; an empty list is a rest day.
    static func plan(id: UUID = UUID(), start: String? = nil, newExercises: [CoachExerciseDefinition] = [],
                     _ days: [[CoachSession]]) -> CoachPlan {
        CoachPlan(planID: id, title: "Winter strength", coachDisplayName: "", notes: "Keep moving.",
                  startPolicy: start.map { .fixedDate(dayKey: $0) } ?? .onAccept,
                  days: days.enumerated().map { offset, sessions in
                      CoachPlanDay(dayIndex: offset + 1, title: "Day", isRestDay: sessions.isEmpty, sessions: sessions)
                  }, newExercises: newExercises)
    }

    static func url(_ plan: CoachPlan, coachID: UUID = coachID, name: String = "Sam", made: Date = Date()) throws -> URL {
        try CoachLinkWriter.url(for: CoachLink(made: made, coach: CoachLinkCoach(id: coachID, name: name), newVideoCount: 2, content: .plan(plan)))
    }

    static func recipeURL() throws -> URL {
        let soup = SharedRecipePayload(name: "Lentil soup", servings: 4, notes: "", ingredients: [
            SharedRecipeIngredient(name: "Red lentils", quantity: 1, unit: "cup", protein: 46, carbs: 115, fat: 2),
        ])
        return try CoachLinkWriter.url(for: CoachLink(coach: CoachLinkCoach(id: coachID, name: "Sam"), content: .recipe(soup)))
    }
}

/// A test's way to the one case it expects.
extension CoachLinkArrival {
    var savedPlan: CoachLinkSavedPlan? { if case .saved(let saved) = self { saved } else { nil } }
    var receipt: CoachLinkReceipt? { if case .alreadyHave(let receipt) = self { receipt } else { nil } }
    var isPlan: Bool { if case .plan = self { true } else { false } }
}
