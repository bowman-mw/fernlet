#if DEBUG
import CryptoKit
import FernletCoachPairing
import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// DEBUG-only: one page of a check-in for a coach, with made-up data on a store in memory (`FERNLET_UI_TEST_COACH_MEET=<scene>`). The coach's
/// side runs the real rules, so a tap goes on as it would.
struct CoachCheckInTestScene: View {
    let scene: String
    @State private var stage: CoachCheckInStage?

    var body: some View {
        ZStack {
            Color.clear
            if let stage { page(stage) }
        }
        .task {
            guard stage == nil else { return }
            let made = CoachCheckInStage(scene)
            await made?.prepare()
            stage = made
            await made?.goOn()
        }
    }

    @ViewBuilder private func page(_ stage: CoachCheckInStage) -> some View {
        if let meeting = stage.meeting {
            CoachMeetView(store: stage.store, make: { _ in meeting }, readiness: { nil }, checkIn: stage.handOver, onClose: {})
        } else if let making = stage.making {
            CoachCheckInFlow(making: making, make: { _ in stage.meet() }, onClose: {})
        } else {
            WorldPanelFrame(panel: .settings, onClose: {}) {
                CoachCheckInSavedScene(store: stage.store, coach: stage.coach, showsSent: scene == "checkInSent")
            }
            .overlay {
                if scene == "checkInRemove" {
                    Color.clear.sheet(isPresented: .constant(true)) {
                        CoachRemoveSheet(name: "Sam", sentCheckIns: 3, remove: { throw CoachBookProblem.notWritten }, onClose: {}).fernletSheet().worldDesignLanguage()
                    }
                }
            }
        }
    }
}

/// A coach's page above Settings, and the list of what was sent above that.
private struct CoachCheckInSavedScene: View {
    let store: FernletStore
    let coach: CoachRecord?
    @State private var path: [Int]

    init(store: FernletStore, coach: CoachRecord?, showsSent: Bool) {
        (self.store, self.coach) = (store, coach)
        _path = State(initialValue: showsSent ? [0, 1] : [0])
    }

    var body: some View {
        NavigationStack(path: $path) {
            Color.clear.toolbar(.hidden, for: .navigationBar).navigationDestination(for: Int.self) { place in
                if place == 1, let coach { CoachCheckInsSentPage(store: store, coach: coach) } else { CoachesPage(store: store) }
            }
        }
    }
}

/// The store, the coach's device and the check-in of a scene, brought to where the scene is.
@MainActor final class CoachCheckInStage {
    /// The scenes of a check-in.
    nonisolated static let scenes = ["checkInCoach", "checkInCoachNew", "checkInFirst", "checkInChoose", "checkInChoose14", "checkInNumber", "checkInInjury", "checkInLook", "checkInWorkouts",
                                     "checkInFood", "checkInFoodLong", "checkInSent", "checkInHanding", "checkInHanded", "checkInDropped", "checkInNoKey", "checkInNotTaken", "checkInRemove"]
    private static let handed = ["checkInHanding", "checkInHanded", "checkInDropped", "checkInNoKey", "checkInNotTaken"]
    private static let mostSteps = 400

    let scene: String
    private let base: CoachMeetStage
    private let key = XWingKey.make()
    private(set) var making: CoachCheckInMaking?
    private(set) var meeting: CoachMeeting?
    var store: FernletStore { base.store }
    var coach: CoachRecord? { store.coachesInSettings.first }
    var handOver: CoachCheckInHandOver? { making?.handOver }

    init?(_ scene: String) {
        guard Self.scenes.contains(scene), let base = CoachMeetStage("coach") else { return nil }
        (self.scene, self.base) = (scene, base)
        if ["checkInCoach", "checkInSent", "checkInRemove"].contains(scene) {
            sendThree()
            return
        }
        guard scene != "checkInCoachNew", let coach else { return }
        if scene != "checkInFirst" {
            do { try store.coachBook.noteReadFirst(for: coach.id) } catch { return nil }
        }
        let isLong = ["checkInChoose14", "checkInFoodLong"].contains(scene), now = CoachCheckInSamples.now
        making = CoachCheckInMaking(for: coach, in: store, now: { now }, gather: { try CoachCheckInSamples.facts(isLong: isLong) })
    }

    /// Opens the page of the scene, before it is shown.
    func prepare() async {
        await making?.load()
        switch scene {
        case "checkInNumber":
            making?.choices.waist = "332"
            making?.choices.upperArm = "12.6"
        case "checkInInjury":
            making?.choices.pickedAreas = [.knee]
            making?.path = [.injuries]
        case "checkInLook", "checkInWorkouts", "checkInFood", "checkInFoodLong": lookOver()
        case _ where Self.handed.contains(scene):
            lookOver()
            meeting = meet()
            bring()
        default: break
        }
    }

    /// Lets the radio go on by itself where it doesn't stand still.
    func goOn() async {
        guard !["checkInHanding", "checkInDropped"].contains(scene) else { return }
        for _ in 0..<36_000 {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            base.radio.deliver()
        }
    }

    private func lookOver() {
        making?.choices.waist = "33.2"
        making?.choices.upperArm = "12.6"
        making?.choices.note = "Knee felt fine on the box squat. Wednesday was short, I ran out of time."
        making?.set(.avoid, isOn: true)
        making?.lookOver()
        if scene == "checkInWorkouts" { making?.path.append(.workouts) }
        if scene.hasPrefix("checkInFood") { making?.path.append(.food) }
    }

    /// The coach's device waits near by, with the key that opens check-ins but in one scene.
    func meet() -> CoachMeeting? {
        let hasKey = scene != "checkInNoKey"
        guard let key, let standing = CoachStanding(coach: CoachLinkSceneStore.coachID, edition: 2, receivingKey: hasKey ? key.bytes : nil, removedDevices: []) else { return nil }
        base.coach.standing = standing
        if scene == "checkInNotTaken" { base.coach.refusesCheckIns = .cannotOpen }
        base.coach.waitForKnownPhone()
        return CoachMeeting.make(store: store, radio: { base.radio })
    }

    /// Goes to the page of the scene, a message at a time.
    private func bring() {
        guard let meeting, let handOver, let row = meeting.rows.first else { return }
        meeting.choose(row.id)
        for _ in 0..<Self.mostSteps {
            base.radio.deliver(atMost: 1)
            handOver.follow(meeting)
            if scene == "checkInHanding" || scene == "checkInDropped", let sent = meeting.checkIn?.sent, sent > 0 { break }
        }
        guard scene == "checkInDropped" else { return }
        base.radio.drop()
        base.radio.neverComesBack()
    }

    private func sendThree() {
        guard let coach else { return }
        do {
            try store.coachBook.noteReadFirst(for: coach.id)
            for (checkIn, date) in try CoachCheckInSamples.sent() { try store.coachBook.noteSent(checkIn, id: UUID(), at: date, switches: checkIn.switchedOn, to: coach.id) }
        } catch {
            return
        }
    }

    /// A key that opens check-ins, for as long as the scene is up.
    private enum XWingKey {
        static func make() -> ReceivingKey? {
            do { return ReceivingPrivateKey(try XWingMLKEM768X25519.PrivateKey()).publicHalf } catch { return nil }
        }
    }
}

/// Made-up days of a made-up person.
@MainActor enum CoachCheckInSamples {
    /// Sun 13 Dec 2026, 6:40 pm.
    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 18, minute: 40)) ?? .now

    private static func day(_ number: Int, _ month: Int = 12) throws -> CalendarDay {
        guard let day = CalendarDay(year: 2026, month: month, day: number) else { throw CoachBookProblem.notWritten }
        return day
    }

    /// Seven days in inches and pounds, or fourteen in centimeters with more meals than fit.
    static func facts(isLong: Bool) throws -> CoachCheckInFacts {
        var facts = try CoachCheckInFacts(since: isLong ? day(30, 11) : day(7), until: day(13), dayCount: isLong ? 14 : 7, name: "Alex", usesImperial: !isLong)
        facts.workouts = try workouts()
        facts.food = isLong ? try [food(day(30, 11), times: 4)] + (1...13).map { food(try day($0), times: 4) } : try (7...12).map { food(try day($0), times: 1) }
        facts.sleep = CheckIn.Sleep(minutes: 430, nights: isLong ? 14 : 7)
        facts.isSleepFromHealth = true
        facts.water = Amount(thousandths: isLong ? 1_650_000 : 56_000, unit: isLong ? .milliliter : .fluidOunce)
        facts.waterDays = isLong ? 14 : 7
        facts.weight = try Amount(thousandths: isLong ? 75_500 : 166_500, unit: isLong ? .kilogram : .pound).flatMap { Measured(.bodyWeight, $0, on: try day(13)) }
        facts.age = 34
        facts.goal = "Get stronger"
        facts.movements = [.lunge]
        facts.areas = [.init(area: .knee, severity: .severe), .init(area: .shoulder, severity: .mild)]
        facts.injuryNote = "Left knee sore going down stairs since 2 Nov. Shoulder healed in August."
        facts.savedPlans = [UUID()]
        facts.savedVideos = [UUID()]
        return facts
    }

    private static func food(_ day: CalendarDay, times: Int) -> CheckIn.FoodDay {
        let meals: [CheckIn.FoodDay.Meal] = [.init("Overnight oats", time: .breakfast, calories: 380, protein: 21, carbs: 52, fat: 9), .init("Turkey chili", time: .lunch, calories: 402, protein: 34, carbs: 38, fat: 12),
                                             .init("Banana bread", time: .snack, calories: 238, protein: 4, carbs: 40, fat: 8), .init("Chicken, rice and broccoli", time: .dinner, calories: 690, protein: 52, carbs: 78, fat: 16)]
        return CheckIn.FoodDay(day: day, meals: (0..<times).flatMap { _ in meals })
    }

    private static func workouts() throws -> [CheckIn.Workout] {
        func sets(_ reps: [Int], pounds: Int? = nil) -> [CheckIn.Exercise.Set] {
            reps.map { .init(reps: $0, weight: pounds.flatMap { Amount(thousandths: $0 * 1_000, unit: .pound) }) }
        }
        return try [CheckIn.Workout(id: UUID(), day: day(7), title: "Lower body", exercises: [
                    .init(name: "Box squat", insteadOf: "Goblet squat", sets: sets([10, 10, 10], pounds: 30)), .init(name: "Glute bridge", sets: sets([15, 15, 15])),
                    .init(name: "Romanian deadlift", sets: sets([10, 10, 10], pounds: 40)), .init(name: "Calf raise", sets: sets([20, 20]))]),
                CheckIn.Workout(id: UUID(), day: day(9), title: "Upper body", minutes: 48, exercises: [
                    .init(name: "Bench press", sets: sets([8], pounds: 30) + sets([8, 7], pounds: 35)), .init(name: "Lat pulldown", sets: sets([10, 10, 9], pounds: 60)),
                    .init(name: "Dumbbell row", isSkipped: true)]),
                CheckIn.Workout(id: UUID(), day: day(11), title: "Full body", exercises: [
                    .init(name: "Goblet squat", sets: sets([10, 8, 8], pounds: 35)), .init(name: "Split squat hold", sets: [.init(seconds: 30), .init(seconds: 30)])]),
                CheckIn.Workout(id: UUID(), day: day(13), title: "Walk", minutes: 35)]
    }

    /// Three check-ins, the oldest first.
    static func sent() throws -> [(CheckIn, Date)] {
        func one(_ until: CalendarDay, _ parts: Set<CheckIn.Part>) -> (CheckIn, Date) {
            var checkIn = CheckIn(made: 0, since: until, until: until, switchedOn: parts)
            if parts.contains(.workouts) { checkIn.workouts = [] }
            if parts.contains(.food) { checkIn.food = [] }
            if parts.contains(.sleep) { checkIn.sleep = CheckIn.Sleep(minutes: 430, nights: 7) }
            if parts.contains(.water) { checkIn.water = Amount(thousandths: 56_000, unit: .fluidOunce) }
            if parts.contains(.weight) { checkIn.weight = Amount(thousandths: 166_500, unit: .pound).flatMap { Measured(.bodyWeight, $0, on: until) } }
            if parts.contains(.goal) { checkIn.goal = "Get stronger" }
            if parts.contains(.note) { checkIn.note = "A quiet week." }
            return (checkIn, until.date)
        }
        return try [one(day(22, 11), [.workouts, .goal]), one(day(29, 11), [.workouts, .food, .sleep, .water, .note]), one(day(6), [.workouts, .food, .sleep, .weight])]
    }
}
#endif
