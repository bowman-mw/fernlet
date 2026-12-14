//
//  PlannedWorkoutShareTests.swift
//  FernletTests
//
//  What sharing a planned workout sends (2026-12-13): the exercises without the weights written in them,
//  the day, and the notes as written; and that the sheet lists exactly that.
//

import Foundation
import Testing
import FernletDomainModel
import FernletExchange
@testable import Fernlet

@MainActor
struct PlannedWorkoutShareTests {

    @Test func theDayAndNotesGoAndWrittenWeightsDoNot() throws {
        let share = try #require(Self.share(Self.planned("Bench press - 3 x 8 @ 185 lb\nRow - 3 x 10", notes: "Slow on the way down.")))
        #expect(share.lines == ["Bench press - 3 x 8", "Row - 3 x 10"])
        #expect(share.notes == "Slow on the way down.")
        #expect(share.packet.weights == nil)
        #expect(share.packet.plan.startPolicy == .fixedDate(dayKey: "2026-12-15"))
        let sent = try FinishedWorkoutShareTests.words(in: share.packet) + share.text
        #expect(!sent.contains("185"))
    }

    /// Everything the packet carries in words is on the sheet, so nothing goes unseen.
    @Test func theSheetListsWhatThePacketCarries() throws {
        let share = try #require(Self.share(Self.planned("Bench press - 3 x 8 @ 185 lb\nSomething of my own", notes: "Warm up well.")))
        let shared = try #require(share.packet.sharedWorkout)
        #expect(share.lines == shared.lines)
        #expect(share.notes == shared.notes)
        #expect(share.name == shared.name)
        for part in share.lines + [share.notes, share.name, share.dayText] { #expect(share.text.contains(part)) }
    }

    /// The minutes, calories and effort planned for it aren't on the sheet, and aren't sent.
    @Test func targetsStayBehind() throws {
        var planned = Self.planned("Bench press - 3 x 8")
        planned.duration = 47
        planned.targetEnergyKcal = 431
        planned.targetEffort = 9
        let sent = try FinishedWorkoutShareTests.words(in: #require(Self.share(planned)).packet)
        #expect(!sent.contains("47") && !sent.contains("431"))
    }

    /// A plan left on a past day is offered for today, not for a day that is gone.
    @Test func aPastDayIsOfferedForToday() throws {
        let planned = Self.planned("Bench press - 3 x 8")
        #expect(PlannedWorkoutShare(planned, dayKey: "2026-12-01", todayKey: "2026-12-13")?.dayKey == "2026-12-13")
        #expect(PlannedWorkoutShare(planned, dayKey: "2026-12-20", todayKey: "2026-12-13")?.dayKey == "2026-12-20")
    }

    @Test func aPlanWithNothingToSendHasNoShare() {
        #expect(Self.share(Self.planned("")) == nil)
        var run = Self.planned(WorkoutActivityType.running.defaultName)
        run.mode = .activity
        run.activityType = .running
        #expect(Self.share(run) == nil, "a run's targets don't go, so only its name would")
        run.exercises = "Easy run - 20 min"
        #expect(Self.share(run) != nil)
    }

    /// A plan with only notes sends them as its lines, listed once.
    @Test func notesAloneAreListedOnce() throws {
        let share = try #require(Self.share(Self.planned("", notes: "Bench press - 3 x 8")))
        #expect(share.lines == ["Bench press - 3 x 8"])
        #expect(share.notes.isEmpty)
    }

    /// Messages takes it as a card with its day, and the nearby radio as a shared workout.
    @Test func everyWayOutTakesIt() throws {
        let share = try #require(Self.share(Self.planned("Bench press - 3 x 8 @ 185 lb", notes: "Slow.")))
        #expect(FinishedWorkoutMessagesOffer(share.packet, scheduledStartDayKey: share.dayKey) == .card)
        _ = try FernletMessagesCard.workoutMessage(for: share.packet, scheduledStartDayKey: share.dayKey)
        #expect(FernletStore.isSharedWorkoutPacket(try share.packet.encodedData()))
        _ = try ExchangeMessageFile(workoutPlan: share.packet)
    }

    /// The friend reviews it as any shared workout: the exercises and notes, and none of the sender's weights.
    @Test func theFriendReviewsItWithoutTheSendersWeights() throws {
        let share = try #require(Self.share(Self.planned("Bench press - 3 x 8 @ 185 lb", notes: "Slow.")))
        let review = try #require(makeTestStore().friendWorkoutReview(for: share.packet))
        #expect(review.rows.map(\.line) == ["Bench press - 3 x 8"])
        #expect(review.rows.allSatisfy { $0.theirs == nil })
        #expect(review.notes == "Slow.")
    }

    // MARK: Fixtures

    private static func share(_ planned: PlannedWorkout) -> PlannedWorkoutShare? {
        PlannedWorkoutShare(planned, dayKey: "2026-12-15", todayKey: "2026-12-13")
    }

    private static func planned(_ exercises: String, notes: String = "") -> PlannedWorkout {
        PlannedWorkout(name: "Push day", split: .upper, source: .user, mode: .strengthTraining, exercises: exercises,
                       muscleGroups: [.chest], notes: notes, duration: nil)
    }
}
