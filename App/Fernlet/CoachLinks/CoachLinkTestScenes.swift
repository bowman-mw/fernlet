#if DEBUG
import AIProviders
import CloudKitSync
import CryptoKit
import DiaryStore
import FernletCoachLink
import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import FernletHousehold
import FernletLook
import FernletPersistence
import FernletUI
import FoodCatalog
import LocalPersistence
import StoreCore
import SwiftUI
import UIKit

/// DEBUG-only: one coach link page with sample data, on a store in memory
/// (`FERNLET_UI_TEST_COACH_LINKS=<scene>`). The pages go through the app's own host, so a tap goes on as it would.
struct CoachLinkTestScene: View {
    /// Every scene, for the screenshot script.
    static let names = ["off", "broken", "update", "updateRecipe", "expired", "notSaved", "again", "againRecipe", "receiveOff",
                        "stranger", "strangerRecipe", "someone", "someoneRecipe", "decide", "decideAnswered", "days", "keep", "keepStranger",
                        "change", "blocked", "saved", "savedStranger", "savedRecipe", "plan", "waiting", "receive",
                        "unsure", "unsureRecipe", "key", "keyFirst", "keyMatches", "keyWrong", "keyUpdate"]

    let scene: String
    @State private var store: FernletStore?
    @State private var presenter = CoachLinkPresenter(request: CoachLinkRequest())

    var body: some View {
        ZStack {
            WorldPageBackground().ignoresSafeArea()
            if let store {
                content(store)
                    .modifier(CoachLinkHost(presenter: presenter, store: store, onMealsLogged: .none, onRecheck: {}, onClosed: {}))
            }
        }
        .worldDesignLanguage()
        .task {
            guard store == nil else { return }
            let made = CoachLinkSceneStore.make()
            store = made
            CoachLinkSceneStore.stage(scene, store: made, presenter: presenter)
        }
    }

    @ViewBuilder private func content(_ store: FernletStore) -> some View {
        VStack(spacing: 18) {
            if scene == "waiting" {
                // The card needs no switch here: the slot that asks for it has its own test.
                CoachLinkWaitingCard(waiting: CoachLinkSceneStore.waiting(store, left: 3)) {}
                CoachLinkWaitingCard(waiting: CoachLinkSceneStore.waiting(store, left: 0)) {}
            }
            if scene == "receive" {
                FernletFramedSection(header: nil) {
                    let choices = CoachLinkReceivingChoices(inbox: store.coachLinkInbox), id = CoachLinkSceneStore.coachID
                    CoachLinkReceivingRow(coachName: "Sam", read: { try choices.isReceiving(from: id) }, write: { try choices.setReceiving($0, from: id) })
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
    }
}

/// The store, the links and the pages of the scenes.
@MainActor
enum CoachLinkSceneStore {
    static let coachID = UUID(uuidString: "6F0A9C3E-2B7D-4E1A-9C55-0000000000C0") ?? UUID()
    private static let sam = CoachLinkStanding.yourCoach(name: "Sam")
    private static let other = CoachLinkStanding.someoneElse(coachName: "Sam")
    private static let stranger = CoachLinkStanding.stranger(claimedName: "Riley")

    /// An empty store in memory with an inbox of its own, at a gym without a barbell or a bench.
    static func make() -> FernletStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("coach-link-scene-\(UUID().uuidString)", isDirectory: true)
        let legacy = folder.appendingPathComponent("none.json")
        let controller = PersistenceController(inMemory: true)
        let defaults = UserDefaults(suiteName: "fernlet.coachLink.scene") ?? .standard
        let store = FernletStore(
            repository: CoreDataFernletRepository(controller: controller, legacyRepository: LocalFernletRepository(fileURL: legacy)),
            savedRecipeRepository: SavedRecipeRepository(controller: controller, legacyRepository: LegacySavedRecipeJSONRepository(fileURL: legacy)),
            customItemRepository: CustomItemRepository(controller: controller), coinLedgerRepository: CoinLedgerRepository(controller: controller),
            milestoneLedgerRepository: MilestoneLedgerRepository(controller: controller), sensitiveVisibilityDefaults: defaults,
            appGroupDirectory: folder, sharedRecipeImportQueueFileURL: folder.appendingPathComponent("queue.json"),
            photoDocumentsDirectory: folder, proximitySupportDirectory: folder, aiQuotaDefaults: defaults, foodSearchCorrectionDefaults: defaults)
        store.settings.aiStatus = .off
        store.coachLinkInbox = CoachLinkInbox(fileURL: folder.appendingPathComponent("CoachLinkInbox.json"))
        let home = WorkoutLocation(name: "Home", ownedEquipment: Set(GymEquipment.allCases).subtracting([.barbell, .weightBench]))
        store.settings.workoutLocations = [home]
        store.settings.activeWorkoutLocationID = home.id
        return store
    }

    /// Opens `scene`'s page.
    static func stage(_ scene: String, store: FernletStore, presenter: CoachLinkPresenter) {
        switch scene {
        case "off": presenter.show(.refusal(.off))
        case "broken": presenter.show(.refusal(.broken))
        case "update": presenter.show(.refusal(.needsUpdate(isRecipe: false)))
        case "updateRecipe": presenter.show(.refusal(.needsUpdate(isRecipe: true)))
        case "expired": presenter.show(.refusal(.expired))
        case "notSaved": presenter.show(.refusal(.notSaved))
        case "receiveOff": presenter.show(.receivingOff(coachID: coachID, coachName: "Sam", url: url(1)))
        case "strangerRecipe": presenter.show(.reviewRecipe(recipeLink, stranger, url: url(1)))
        case "someoneRecipe": presenter.show(.reviewRecipe(recipeLink, other, url: url(1)))
        case "unsure": presenter.show(.reviewPlan(decision(easy(store), .cannotTellWhose(coachName: "Sam"), store)))
        case "unsureRecipe": presenter.show(.reviewRecipe(recipeLink, .cannotTellWhose(coachName: "Sam"), url: url(1)))
        case "keyUpdate": presenter.show(.refusal(.keyNeedsUpdate))
        case "key", "keyFirst", "keyMatches", "keyWrong": stageKey(scene, presenter)
        case "stranger": presenter.show(.reviewPlan(decision(baseBuilding, stranger, store)))
        case "someone": presenter.show(.reviewPlan(decision(easy(store), other, store)))
        default: stageDecision(scene, store: store, presenter: presenter)
        }
    }

    /// Sam's new key, on one of its pages. Nothing is saved: the number that is typed belongs to no coach here.
    private static func stageKey(_ scene: String, _ presenter: CoachLinkPresenter) {
        let signer = Curve25519.Signing.PrivateKey()
        func standing(_ edition: UInt32) throws -> CoachStanding? {
            CoachStanding(coach: coachID, edition: edition, receivingKey: try ReceivingPrivateKey(.generate()).publicHalf.bytes, removedDevices: [])
        }
        guard let old = try? standing(1), let new = try? standing(2), let notice = try? NewKeyNotice(of: new, signedBy: CoachLastingKey(signer)) else { return }
        var sam = CoachRecord(id: UUID(), coachKey: signer.publicKey.rawRepresentation, name: "Sam", pairedAt: Date(), phoneMark: "")
        if scene != "keyFirst" { sam.standing = CoachStoredStanding(old) }
        let step: CoachLinkNewKey.Step = scene == "keyMatches" ? .matches : scene == "keyWrong" ? .wrong : .ask
        presenter.show(.newKey(CoachLinkNewKey(notice, from: sam, step: step)))
    }

    private static func stageDecision(_ scene: String, store: FernletStore, presenter: CoachLinkPresenter) {
        switch scene {
        case "decide", "decideAnswered":
            planOwn("Swim", .swimmingPool, on: 6, store)
            let decision = decision(winter(store), sam, store)
            if scene == "decideAnswered" { answer(decision) }
            presenter.show(.decide(decision))
        case "days":
            for offset in [4, 6, 8] { planOwn("Swim", .swimmingPool, on: offset, store) }
            presenter.show(.decide(decision(easy(store), sam, store)))
        case "keep", "keepStranger": presenter.show(.decide(decision(winter(store), scene == "keep" ? other : stranger, store)))
        case "change": stageChange(store, presenter)
        case "blocked":
            var plan = easy(store)
            plan.schemaVersion = 99
            presenter.show(.decide(decision(plan, sam, store)))
        default: stageSaved(scene, store: store, presenter: presenter)
        }
    }

    private static func stageSaved(_ scene: String, store: FernletStore, presenter: CoachLinkPresenter) {
        switch scene {
        case "saved", "savedStranger", "plan", "again":
            planOwn("Swim", .swimmingPool, on: 6, store)
            let decision = decision(winter(store), scene == "savedStranger" ? stranger : sam, store)
            answer(decision)
            guard let saved = decision.save() else { return }
            if scene == "again" {
                presenter.show(.alreadyHave(saved.receipt, coachName: "Sam"))
            } else {
                presenter.show(scene == "plan" ? .plan(saved.receipt) : .savedPlan(saved))
            }
        case "savedRecipe", "againRecipe":
            guard let saved = CoachLinkSaver.saveRecipe(recipeLink, url: url(1), standing: sam, into: store) else { return }
            if scene == "againRecipe" {
                presenter.show(.alreadyHave(saved.receipt, coachName: "Sam"))
            } else {
                presenter.show(.savedRecipe(saved))
            }
        default: break
        }
    }

    /// The plan was saved, the person changed its first workout, and the coach did too.
    private static func stageChange(_ store: FernletStore, _ presenter: CoachLinkPresenter) {
        var plan = easy(store)
        _ = decision(plan, sam, store).save()
        let day = dayKey(4, store)
        guard var mine = store.loadDay(for: day).plannedWorkouts.first else { return }
        mine.exercises = mine.exercises.replacingOccurrences(of: "Glute bridge - 3 x 15", with: "Glute bridge - 2 x 10")
        store.planWorkout(mine, date: day)
        plan.days[0].sessions[0].exercises[0] = CoachExercise(name: "Leg press", sets: 3, reps: "8-10", restSeconds: 90)
        presenter.show(.decide(CoachLinkDecision(link: link(plan), standing: sam, url: url(2), store: store)))
    }

    /// The backup, no bench press, and both on the day with the swim.
    private static func answer(_ decision: CoachLinkDecision) {
        for question in decision.exerciseQuestions { decision.answer(question, question.backup == nil ? .leaveOut : .useBackup) }
        decision.answerAllDays(.keepBoth)
    }

    static func planOwn(_ name: String, _ type: WorkoutActivityType, on offset: Int, _ store: FernletStore) {
        store.planWorkout(PlannedWorkout(name: name, split: .cardio, source: .user, mode: .activity, activityType: type,
                                         exercises: name, notes: "", duration: 30), date: dayKey(offset, store))
    }

    // MARK: Links

    static func waiting(_ store: FernletStore, left: Int) -> CoachLinkWaiting {
        CoachLinkWaiting(digest: "scene\(left)", url: url(left), keptAt: Date(), title: "Winter strength, part 2", coachName: "Sam",
                         startDayKey: store.todayKey, unansweredCount: left)
    }

    static func dayKey(_ offset: Int, _ store: FernletStore) -> String {
        FernletStore.dayKey(startingOn: store.todayKey, offsetBy: offset) ?? store.todayKey
    }

    private static func url(_ number: Int) -> URL {
        URL(string: "fernlet://plan/#scene\(number)") ?? URL(filePath: "/")
    }

    private static func link(_ plan: CoachPlan) -> CoachLink {
        CoachLink(coach: CoachLinkCoach(id: coachID, name: "Sam"), newVideoCount: 2, content: .plan(plan))
    }

    private static func decision(_ plan: CoachPlan, _ standing: CoachLinkStanding, _ store: FernletStore) -> CoachLinkDecision {
        CoachLinkDecision(link: link(plan), standing: standing, url: url(1), store: store)
    }

    /// A week with two exercises this gym can't do, one with a backup it can.
    static func winter(_ store: FernletStore) -> CoachPlan {
        plan("Winter strength, part 2", store, lower: [
            CoachExercise(name: "Romanian deadlift", sets: 3, reps: "10", restSeconds: 120, backup: CoachBackupExercise(name: "Cable pull-through")),
        ], upper: [CoachExercise(name: "Bench press", sets: 3, reps: "8", restSeconds: 120)])
    }

    /// The same week with nothing to ask about.
    static func easy(_ store: FernletStore) -> CoachPlan {
        plan("Winter strength, part 2", store, lower: [], upper: [])
    }

    private static func plan(_ title: String, _ store: FernletStore, lower: [CoachExercise], upper: [CoachExercise]) -> CoachPlan {
        let legs = [CoachExercise(name: "Goblet squat", sets: 3, reps: "8-10", restSeconds: 90), CoachExercise(name: "Glute bridge", sets: 3, reps: "15"),
                    CoachExercise(name: "Dead bug", sets: 2, reps: "8")]
        let arms = [CoachExercise(name: "Dumbbell row", sets: 3, reps: "10", restSeconds: 90), CoachExercise(name: "Plank", sets: 3, reps: "30 s")]
        return CoachPlan(planID: UUID(uuidString: "6F0A9C3E-2B7D-4E1A-9C55-000000000001") ?? UUID(), title: title, coachDisplayName: "Sam",
                         coachID: coachID, notes: "Same lifts, a little heavier. Take your time.", startPolicy: .fixedDate(dayKey: dayKey(4, store)), days: [
                            CoachPlanDay(dayIndex: 1, title: "Lower", sessions: [CoachSession(title: "Lower", exercises: legs + lower)]),
                            CoachPlanDay(dayIndex: 3, title: "Upper", sessions: [CoachSession(title: "Upper", exercises: arms + upper)]),
                            CoachPlanDay(dayIndex: 5, title: "Full body", sessions: [CoachSession(title: "Full body", exercises: legs + arms)]),
                            CoachPlanDay(dayIndex: 7, title: "Walk", sessions: [CoachSession(title: "Walk", kind: "cardio", activity: "walking", durationMinutes: 30)]),
                         ])
    }

    private static var baseBuilding: CoachPlan {
        let session = CoachSession(title: "Base", exercises: [CoachExercise(name: "Goblet squat", sets: 3, reps: "10")])
        return CoachPlan(title: "Base building", coachDisplayName: "Riley", days: (1...14).map { day in
            let trains = [1, 3, 5, 8, 10, 12].contains(day)
            return CoachPlanDay(dayIndex: day, title: "Day", isRestDay: !trains, sessions: trains ? [session] : [])
        })
    }

    static let recipeLink = CoachLink(coach: CoachLinkCoach(id: coachID, name: "Sam"), content: .recipe(SharedRecipePayload(
        name: "Lentil soup", servings: 4, notes: "Freeze half. It keeps for three months.", ingredients: [
            SharedRecipeIngredient(name: "Red lentils, dry", quantity: 1, unit: "cup", protein: 46, carbs: 121, fat: 4),
            SharedRecipeIngredient(name: "Crushed tomatoes", quantity: 1, unit: "can", protein: 7, carbs: 29, fat: 1),
            SharedRecipeIngredient(name: "Carrots", quantity: 2, unit: "medium", protein: 1, carbs: 12, fat: 0),
            SharedRecipeIngredient(name: "Onion", quantity: 1, unit: "medium", protein: 1, carbs: 10, fat: 0),
            SharedRecipeIngredient(name: "Garlic", quantity: 3, unit: "cloves", protein: 1, carbs: 3, fat: 0),
            SharedRecipeIngredient(name: "Vegetable stock", quantity: 4, unit: "cups", protein: 2, carbs: 12, fat: 0),
            SharedRecipeIngredient(name: "Olive oil", quantity: 1, unit: "tbsp", protein: 0, carbs: 0, fat: 14),
            SharedRecipeIngredient(name: "Parsley, chopped", quantity: 0.25, unit: "cup", protein: 0, carbs: 1, fat: 0),
            SharedRecipeIngredient(name: "Lemon juice", quantity: 1, unit: "tbsp", protein: 0, carbs: 1, fat: 0),
        ], steps: [RecipeStep(text: "Simmer everything until the lentils fall apart.", durationSeconds: 1_500)])))
}
#endif
