//
//  FriendWorkoutReviewTests.swift
//  FernletTests
//
//  The friend's side of a shared workout (owner's picks, 2026-12-12): weights come from the friend's own
//  training and are the ones the guided run works out; one they type is written and stays, one they
//  don't keeps up with their training; the sender's are shown only when included and never written.
//

import Foundation
import Testing
import FernletDomainModel
import FernletExchange
import FernletFoundation
import FernletUI
@testable import Fernlet

/// Serialized: the store tests open a planned workout's guided run, as `PlannedWorkoutRunTests` do.
@MainActor
@Suite(.serialized) struct FriendWorkoutReviewTests {

    // MARK: Fixtures

    private static func packet(_ lines: [String], weights: [ExchangeWorkoutWeight]? = nil) throws -> WorkoutPlanExchangePacket {
        try WorkoutPlanExchangePacket(
            plan: ExchangeWorkoutPlanBuilder.finishedPlan(id: UUID(), name: "Push day", isActivity: false, lines: lines),
            weights: weights)
    }

    private static func review(_ lines: [String], weights: [ExchangeWorkoutWeight]? = nil,
                               in store: FernletStore) throws -> FriendWorkoutReview {
        try #require(store.friendWorkoutReview(for: packet(lines, weights: weights)))
    }

    /// One earlier guided session of `name` at `weight` × 8, every set done, `daysAgo` days back.
    private static func logEarlier(_ name: String, weight: Double, daysAgo: Int, in store: FernletStore) {
        let date = Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
        let result = ExerciseResult(
            name: name, prescribedSets: 3, targetReps: 8, rangeLow: weight - 10, rangeHigh: weight + 10,
            suggestedWeight: weight, selectedWeight: weight, unit: .lb, equipment: .barbell
        )
        let workout = Workout(
            name: "Earlier", type: .upper, exercises: result.loggedLine, rpe: nil, notes: "", duration: nil,
            loggedFromGuidedSession: true, intensity: .moderate, exerciseResults: [result]
        )
        store.addWorkout(workout, date: FernletDate.dayKey(for: date))
    }

    /// The weights the guided run would start today's only planned workout with, by step.
    private static func runWeights(in store: FernletStore) throws -> [Double?] {
        let planned = try #require(store.day.plannedWorkouts.first)
        let session = try #require(store.guidedSession(forPlanned: planned, date: store.todayKey))
        return session.exercises.map { $0.guidance?.prescription?.suggested }
    }

    // MARK: Where a weight comes from

    @Test func aWeightComesFromTheFriendsOwnTrainingAndIsTheOneTheRunStartsWith() throws {
        let store = makeTestStore()
        Self.logEarlier("Bench press", weight: 135, daysAgo: 7, in: store)
        let review = try Self.review(["Bench press - 3 x 8", "Back squat - 3 x 8"], in: store)

        let bench = try #require(review.rows.first)
        let own = try #require(bench.fromTraining)
        #expect(own.unit == .lb)
        #expect(bench.shownWeight == own)
        #expect(bench.typed == nil)
        #expect(review.rows[1].takesWeight)
        #expect(review.rows[1].shownWeight == nil, "a lift never logged starts blank")
        #expect(!review.hasNoTrainingWeights)

        #expect(store.addFriendWorkout(review, on: store.todayKey))
        let planned = try #require(store.day.plannedWorkouts.first)
        #expect(planned.exercises == "Bench press - 3 x 8\nBack squat - 3 x 8", "Fernlet's weight isn't written into the plan")
        #expect(try Self.runWeights(in: store) == [own.value, nil])
        #expect(store.friendWorkoutWeights(in: store.day.plannedWorkouts) == [planned.id: [0: "~\(own.text)"]])
    }

    @Test func withNothingLoggedEveryWeightIsBlank() throws {
        let review = try Self.review(["Bench press - 3 x 8", "Plank - 3 x 30 s"], in: makeTestStore())
        #expect(review.hasNoTrainingWeights)
        #expect(review.rows.allSatisfy { $0.shownWeight == nil })
        #expect(review.rows.map(\.takesWeight) == [true, false], "a hold needs no weight")
    }

    @Test func fernletsWeightKeepsUpWithTrainingAndATypedOneStays() throws {
        let store = makeTestStore()
        Self.logEarlier("Bench press", weight: 135, daysAgo: 9, in: store)
        Self.logEarlier("Back squat", weight: 185, daysAgo: 9, in: store)
        var review = try Self.review(["Bench press - 3 x 8", "Back squat - 3 x 8"], in: store)
        review.rows[1].typed = FriendWorkoutReview.Weight(value: 125, unit: .lb)
        #expect(store.addFriendWorkout(review, on: store.todayKey))
        #expect(store.day.plannedWorkouts.first?.exerciseLines == ["Bench press - 3 x 8", "Back squat - 3 x 8 @ 125 lb"])
        let before = try Self.runWeights(in: store)

        Self.logEarlier("Bench press", weight: 185, daysAgo: 2, in: store)
        Self.logEarlier("Back squat", weight: 255, daysAgo: 2, in: store)
        let after = try Self.runWeights(in: store)
        #expect(try #require(after[0]) > #require(before[0]), "Fernlet's keeps up")
        #expect(before[1] == 125)
        #expect(after[1] == 125, "the typed one stays")
        let shown = store.friendWorkoutWeights(in: store.day.plannedWorkouts).values.first
        #expect(shown?[1] == nil, "a line with a typed weight shows only that")
    }

    // MARK: The sender's weights

    @Test func theSendersWeightIsShownOnlyWhenIncludedAndNeverWritten() throws {
        let store = makeTestStore()
        let without = try Self.review(["Bench press - 3 x 8"], in: store)
        #expect(!without.showsTheirWeights)

        let with = try Self.review(["Bench press - 3 x 8"], weights: [.init(line: 0, weight: 185, unit: .lb)], in: store)
        #expect(with.rows[0].theirs == FriendWorkoutReview.Weight(value: 185, unit: .lb))
        #expect(with.rows[0].shownWeight == nil, "theirs isn't the friend's")
        #expect(with.plannedWorkout()?.exercises == "Bench press - 3 x 8")
    }

    /// A build before 2026-12-12 left its weights in the text of a version-1 packet.
    @Test func aWeightInAnEarlierBuildsTextIsNobodysHere() throws {
        let plan = CoachPlan(
            title: "Push day", coachDisplayName: "Fernlet", startPolicy: .fixedDate(dayKey: "2026-12-14"),
            days: [CoachPlanDay(dayIndex: 1, title: "Push day", sessions: [
                CoachSession(title: "Push day", conditioning: "Bench press - 3 x 8 @ 185 lb")
            ])])
        let packet = try WorkoutPlanExchangePacket.decode(WorkoutPlanExchangePacket(plan: plan).encodedData())
        let review = try #require(makeTestStore().friendWorkoutReview(for: packet))
        #expect(review.rows[0].theirs == nil)
        #expect(review.rows[0].shownWeight == nil)
        #expect(review.plannedWorkout()?.exercises == "Bench press - 3 x 8")
    }

    /// "75%" isn't a weight, but the line parser reads its number as one.
    @Test func aPercentageIsNotReadAsAWeight() throws {
        let review = try Self.review(["Bench press - 3 x 8 @ 75%"], in: makeTestStore())
        #expect(review.rows[0].shownWeight == nil)
        #expect(review.plannedWorkout()?.exercises == "Bench press - 3 x 8")
    }

    @Test func aTrainersPlanHasNoFriendsReview() throws {
        let plan = CoachPlan(title: "Block A", coachDisplayName: "Sam", days: [
            CoachPlanDay(dayIndex: 1, title: "Day 1", sessions: [
                CoachSession(title: "Push", exercises: [CoachExercise(name: "Bench press", sets: 3, reps: "8")])
            ])
        ])
        #expect(makeTestStore().friendWorkoutReview(for: try WorkoutPlanExchangePacket(plan: plan)) == nil)
    }

    // MARK: Clashes

    @Test func aClashStartsIncludedWithItsReasonAndCanBeTurnedOff() throws {
        let store = makeTestStore()
        store.settings.workoutProfile.avoidedMovements = [.squat]
        var review = try Self.review(["Bench press - 3 x 8", "Back squat - 3 x 8"], in: store)
        #expect(review.rows[0].warning == nil)
        #expect(review.rows[1].warning?.contains("you avoid squat movements") == true)
        #expect(review.includedRows.count == 2)

        review.rows[1].isIncluded = false
        #expect(review.plannedWorkout()?.exercises == "Bench press - 3 x 8")
        review.rows[0].isIncluded = false
        #expect(review.plannedWorkout() == nil)
        #expect(!store.addFriendWorkout(review, on: store.todayKey))
        #expect(store.day.plannedWorkouts.isEmpty)
    }

    // MARK: Lines

    @Test func aLineFernletCannotSplitPassesThrough() throws {
        let lines = ["Bench press - 3 x 8", "band stuff till shoulder felt ok", "Easy cardio - 20 min"]
        let review = try Self.review(lines, in: makeTestStore())
        #expect(review.rows.map(\.isEditable) == [true, false, false])
        #expect(review.plannedWorkout()?.exerciseLines == lines)
    }

    /// A cue the editor has no place for stays on a line nobody changed.
    @Test func anUnchangedLineKeepsItsCue() throws {
        var review = try Self.review(["Dumbbell row - 3 x 8-12 each side"], in: makeTestStore())
        #expect(review.plannedWorkout()?.exercises == "Dumbbell row - 3 x 8-12 each side")
        review.rows[0].sets = 4
        #expect(review.plannedWorkout()?.exercises == "Dumbbell row - 4 x 8-12")
    }

    // MARK: The plan

    /// Whatever a line says past its name, sets and reps is shown, since it goes into the plan.
    @Test func wordsThatGoIntoThePlanAreShown() throws {
        var review = try Self.review(["Dumbbell lunge - 3 x 10 each side", "Bench press - 3 x 8", "Squat 5x5"], in: makeTestStore())
        #expect(review.rows.map(\.moreInLine) == ["Dumbbell lunge - 3 x 10 each side", nil, nil])
        review.rows[0].sets = 4
        #expect(review.rows[0].moreInLine == nil, "a changed row is rewritten, so nothing else goes in")
    }

    /// A lift its usual bar isn't here for still takes a weight, so the friend can type one.
    @Test func aLiftWithoutItsGearHereStillTakesAWeight() throws {
        let store = makeTestStore()
        let packet = try Self.packet(["Bench press - 3 x 8", "Push-up - 2 x 15"])
        let shared = try #require(packet.sharedWorkout)
        let bare = WorkoutLocation(name: "Park", ownedEquipment: [])
        let review = FriendWorkoutReview(shared, weights: nil, location: bare, load: WorkoutLoadContext(exposures: [:], today: Date(), defaultUnit: .lb),
                                         limits: store.settings.workoutProfile.injuryLimits)
        #expect(review.rows[0].warning != nil)
        #expect(review.rows[0].takesWeight)
    }

    @Test func aPlannedWorkoutKeepsItsNotesAndGoesOnTheDayPicked() throws {
        let store = makeTestStore()
        let sent = PlannedWorkout(name: "Pull day", split: .upper, source: .user, exercises: "Dumbbell row - 3 x 8",
                                  notes: "Slow on the way down.", duration: 40)
        let packet = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(from: sent, dayKey: store.todayKey))
        let review = try #require(store.friendWorkoutReview(for: packet))
        #expect(review.notes == "Slow on the way down.")

        let tomorrow = try #require(Calendar.current.date(byAdding: .day, value: 1, to: .now))
        let dayKey = FernletDate.dayKey(for: tomorrow)
        #expect(store.addFriendWorkout(review, on: dayKey))
        #expect(store.day.plannedWorkouts.isEmpty)
        let planned = try #require(store.loadDay(for: dayKey).plannedWorkouts.first)
        #expect(planned.source == .friend)
        #expect(planned.name == "Pull day")
        #expect(planned.notes == "Slow on the way down.")
    }

    @Test func undoingACompletedOnePutsItBackAsAFriends() throws {
        let store = makeTestStore()
        #expect(store.addFriendWorkout(try Self.review(["Bench press - 3 x 8"], in: store), on: store.todayKey))
        let planned = try #require(store.day.plannedWorkouts.first)
        store.completePlannedWorkout(planned, date: store.todayKey)
        let logged = try #require(store.day.workouts.first)
        #expect(store.removeWorkout(id: logged.id, date: store.todayKey))
        #expect(store.day.plannedWorkouts.first?.source == .friend)
    }

    /// A friend's workout says so even for someone who never had a trainer's plan; their own doesn't.
    @Test func onlyAFriendsRowAlwaysSaysWhoPlannedIt() {
        func row(_ source: WorkoutPlanSource, hasTrainer: Bool) -> PlannedWorkoutRow {
            PlannedWorkoutRow(
                plannedWorkout: PlannedWorkout(name: "Push day", split: .upper, source: source, notes: "", duration: nil),
                showsPlanSourceTag: hasTrainer, showsCompleteAction: true, onComplete: {}, onEdit: {}, onDelete: {})
        }
        #expect(row(.friend, hasTrainer: false).showsSourceTag)
        #expect(!row(.user, hasTrainer: false).showsSourceTag)
        #expect(row(.user, hasTrainer: true).showsSourceTag)
    }

    // MARK: Changing a row

    @Test(arguments: [("8", "9", "7"), ("8-12", "9-13", "7-11"), ("30 s", "35 s", "25 s")])
    func repsStepAsTheyAreWritten(_ text: String, _ up: String, _ down: String) throws {
        let reps = try #require(FriendWorkoutReps(text))
        #expect(reps.text == text)
        var raised = reps
        raised.move(1)
        #expect(raised.text == up)
        var lowered = reps
        lowered.move(-1)
        #expect(lowered.text == down)
    }

    @Test func repsStopAtTheirBoundsAndWordsAreLeftAlone() throws {
        var one = try #require(FriendWorkoutReps("1-3"))
        one.move(-1)
        #expect(one.text == "1-3")
        var most = try #require(FriendWorkoutReps("\(LoggedSet.maxReps)"))
        most.move(1)
        #expect(most.low == LoggedSet.maxReps)
        var hold = try #require(FriendWorkoutReps("5 s"))
        hold.move(-1)
        #expect(hold.text == "5 s")
        #expect(FriendWorkoutReps("AMRAP") == nil)
        #expect(FriendWorkoutReps("") == nil)
    }

    @Test func aTypedWeightIsKeptAndClearingItGoesBackToFernlets() throws {
        let store = makeTestStore()
        Self.logEarlier("Bench press", weight: 135, daysAgo: 7, in: store)
        let review = try Self.review(["Bench press - 3 x 8"], in: store)
        let own = try #require(review.rows[0].fromTraining)

        var draft = FriendWorkoutRowDraft(review.rows[0], defaultUnit: .kg)
        #expect(draft.weight.isEmpty)
        #expect(draft.unit == .lb, "the unit the row already shows, not the phone's")
        #expect(FriendWorkoutReviewSheet.applying(draft, to: review) == review, "opening and closing changes nothing")

        draft.weight = "122,5"
        let typed = FriendWorkoutReviewSheet.applying(draft, to: review)
        #expect(typed.rows[0].shownWeight == FriendWorkoutReview.Weight(value: 122.5, unit: .lb))
        #expect(typed.plannedWorkout()?.exercises == "Bench press - 3 x 8 @ 122.5 lb")

        var again = FriendWorkoutRowDraft(typed.rows[0], defaultUnit: .kg)
        #expect(!again.weight.isEmpty)
        again.weight = ""
        #expect(FriendWorkoutReviewSheet.applying(again, to: typed).rows[0].shownWeight == own)
    }

    @Test(arguments: ["0", "0.04", "5001", "abc", "-20"])
    func aWeightNoOneLiftsIsNotTaken(_ text: String) throws {
        let review = try Self.review(["Bench press - 3 x 8"], in: makeTestStore())
        var draft = FriendWorkoutRowDraft(review.rows[0], defaultUnit: .lb)
        draft.weight = text
        #expect(FriendWorkoutReviewSheet.applying(draft, to: review).rows[0].typed == nil)
    }

    @Test func theFieldUsesTheSendersUnitBeforeThePhones() throws {
        let review = try Self.review(["Bench press - 3 x 8", "Back squat - 3 x 8"],
                                     weights: [.init(line: 0, weight: 80, unit: .kg)], in: makeTestStore())
        #expect(FriendWorkoutRowDraft(review.rows[0], defaultUnit: .lb).unit == .kg)
        #expect(FriendWorkoutRowDraft(review.rows[1], defaultUnit: .lb).unit == .lb)
    }

    // MARK: The sheet

    @Test func theWaitingCopyIsClearedOnlyOnceTheWorkoutIsSaved() {
        var cleared = 0
        let failed = FriendWorkoutReviewSheet.outcome(isSaved: false, title: "Push day") { cleared += 1; return true }
        #expect(failed.event == .failed)
        #expect(cleared == 0)

        let landed = FriendWorkoutReviewSheet.outcome(isSaved: true, title: "Push day") { cleared += 1; return true }
        #expect(landed.event == .done)
        #expect(landed.line.contains("Push day"))
        #expect(cleared == 1)
        #expect(FriendWorkoutReviewSheet.outcome(isSaved: true, title: "Push day") { false }.event == .caveat)
    }

    @Test func theReviewOpensOnTheSendersDayUnlessItIsPast() {
        #expect(FriendWorkoutReviewSheet.startDayKey(suggested: "2026-12-14", today: "2026-12-12") == "2026-12-14")
        #expect(FriendWorkoutReviewSheet.startDayKey(suggested: "2026-12-10", today: "2026-12-12") == "2026-12-12")
        #expect(FriendWorkoutReviewSheet.startDayKey(suggested: nil, today: "2026-12-12") == "2026-12-12")
        #expect(FriendWorkoutReviewSheet.startDayKey(suggested: "not a day", today: "2026-12-12") == "2026-12-12")
    }
}
