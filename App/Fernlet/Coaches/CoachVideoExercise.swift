import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation

/// An exercise that a coach's own video shows, for the words about that video.
nonisolated struct CoachVideoExercise: Hashable, Sendable {
    /// As the plan's pages write it.
    let name: String
    /// The same after other words: "Goblet squat and glute bridge".
    let nameInSentence: String
    /// Whether Fernlet shows how to do it without the video.
    let hasOwnVersion: Bool

    /// - Parameters:
    ///   - stored: The name Fernlet stores for the exercise.
    ///   - coachName: What the coach calls it, if that is something else.
    init(stored: String, coachName: String?) {
        let shown = coachName ?? ExerciseHowToCatalog.displayName(for: stored)
        name = shown
        hasOwnVersion = ExerciseHowToCatalog.entry(for: stored) != nil
        nameInSentence = coachName == nil && hasOwnVersion ? Self.lowered(shown) : shown
    }

    /// Fernlet's names that begin with somebody's name or a country, which English writes large everywhere.
    private static let large: Set<Substring> = ["Arnold", "Bulgarian", "Nordic", "Pallof", "Romanian", "Russian", "Smith", "Turkish"]

    /// The first letter small, unless it stands alone, as in "T-bar row", or belongs to a name.
    private static func lowered(_ name: String) -> String {
        let first = name.prefix { $0.isLetter }
        guard first.count > 1, !large.contains(first) else { return name }
        return name.prefix(1).lowercased() + name.dropFirst()
    }
}

/// The exercises by the id of the video that shows them, in the plan's order.
typealias CoachVideoExercises = [UUID: [CoachVideoExercise]]

/// Which of a coach's videos the plans on this phone name. A video that no plan names has no place here.
@MainActor enum CoachVideosInPlans {
    /// The videos of one plan.
    static func named(in plan: CoachPlan) -> CoachVideoExercises {
        let plan = plan.resolvingCatalogIDs(in: WorkoutExerciseCatalog.allExercises).namingStoredExercises()
        var found: CoachVideoExercises = [:]
        for exercise in plan.days.flatMap(\.sessions).flatMap(\.exercises) + plan.edits.flatMap({ $0.exercises ?? [] }) {
            guard let video = exercise.coachVideoID else { continue }
            add(CoachVideoExercise(stored: exercise.name, coachName: exercise.coachName), to: video, in: &found)
        }
        return found
    }

    /// The videos of a plan as it was handed over. None when it can't be read.
    static func named(in document: Data, id: UUID, from coach: UUID) -> CoachVideoExercises {
        do {
            guard case .plan(let plan) = try CoachLinkDocuments.link(in: document, kind: .plan, id: id, from: coach).content else { return [:] }
            return named(in: plan)
        } catch {
            FernletAuditLog.log("coachMeeting.plan.unreadable")
            return [:]
        }
    }

    /// The videos of the plans of `coach` that wait for the person, and of the workouts that are planned.
    static func kept(from coach: UUID, in store: FernletStore) -> CoachVideoExercises {
        var found: CoachVideoExercises = [:]
        for waiting in CoachLinkReceiver.contents(of: store)?.waiting ?? [] where waiting.coachID == coach {
            guard let document = waiting.document, let id = waiting.linkID else { continue }
            found.merge(named(in: document, id: id, from: coach)) { first, _ in first }
        }
        for workout in store.loadDays().values.flatMap(\.plannedWorkouts) {
            guard let theirs = workout.coach, theirs.id == coach else { continue }
            for (exercise, video) in theirs.videoIDs.sorted(by: { $0.key < $1.key }) {
                add(CoachVideoExercise(stored: exercise, coachName: theirs.exerciseNames[exercise]), to: video, in: &found)
            }
        }
        return found
    }

    private static func add(_ exercise: CoachVideoExercise, to video: UUID, in found: inout CoachVideoExercises) {
        if found[video]?.contains(exercise) != true { found[video, default: []].append(exercise) }
    }
}
