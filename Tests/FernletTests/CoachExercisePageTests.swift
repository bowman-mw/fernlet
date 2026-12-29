import CryptoKit
import FernletCoachLink
@testable import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing
@testable import Fernlet

/// A coach's exercise in Fernlet: what its page shows, the swap and the skip for one day, and what the Move page says of the day.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachExercisePageTests {
    private nonisolated static let squat = "Goblet squat", bridge = "Glute bridge"
    private nonisolated static let videoID = UUID()

    /// A phone that knows Sam, with a workout of theirs planned.
    @MainActor private final class Phone {
        let rig: CoachMeetingRig, coachID: UUID
        var store: FernletStore { rig.store }

        init() throws {
            rig = try CoachMeetingRig()
            try rig.save()
            try rig.meet()
            coachID = try #require(try rig.book.records().first?.coachID)
            store.refreshShownCoaches()
        }

        /// - Parameter isVouchedFor: Sam really handed it over. If not, it only has their id in it.
        @discardableResult func plan(_ lines: [String], backups: [String: String] = [squat: "Box squat"], on offset: Int = 0, isVouchedFor: Bool = true) throws -> PlannedExerciseSource {
            let row = PlannedWorkout(
                name: "Lower", split: .legs, source: .coach, exercises: lines.joined(separator: "\n"), notes: "", duration: nil,
                coach: PlannedWorkoutCoach(id: coachID, exerciseNames: [bridge: "Sam's bridge"], videoIDs: [squat: videoID], words: [squat: "Sit down."], backups: backups))
            store.planWorkout(row, date: rig.links.day(offset))
            try rig.bench.inbox.update {
                $0.receipts.append(CoachLinkReceipt(
                    digest: UUID().uuidString, kind: .plan, contentID: UUID(), title: "Lower", coachID: coachID, isFromPairedCoach: isVouchedFor ? true : nil, coachName: "Sam", savedAt: Date(),
                    rows: [CoachLinkReceiptRow(slot: CoachLinkSlot(day: 1, session: 0), rowID: row.id, dayKey: rig.links.day(offset), written: "", sent: "")]))
            }
            store.refreshShownCoaches()
            return PlannedExerciseSource(workoutID: row.id, dayKey: rig.links.day(offset))
        }

        func lines(_ offset: Int = 0) -> [String]? { rig.links.rows(offset).first?.exerciseLines }
    }

    private static let line = "Goblet squat - 4 x 8-10 @ 16 kg (RPE 7) (rest 120 s)"

    // MARK: The page

    @Test("The page has the coach's name by id, the plan in figures, their words and the backup; the video once it is here")
    func content() throws {
        let phone = try Phone(), source = try phone.plan([Self.line, "Glute bridge - 3 x 15"])
        let content = try #require(phone.store.coachExercise(Self.squat, in: source))
        #expect(content.coach == "Sam" && content.title == "Goblet squat" && content.titleInSentence == "goblet squat")
        #expect(content.hasVideo && content.video == nil && content.words?.steps == ["Sit down."] && content.backup?.name == "Box squat")
        #expect(CoachExerciseCopy.sets(try #require(content.plan)) == "4 × 8 to 10, rest 120 s")
        #expect(CoachExerciseCopy.sets(try #require(content.plan), withRest: false) == "4 × 8 to 10")
        #expect(phone.store.coachExercise(Self.bridge, in: source) == nil, "Sam said nothing about it but a name")

        let movie = Data("movie".utf8), file = try CoachFileBench.file(movie, id: Self.videoID), vault = phone.store.coachFiles.vault
        try vault.begin(file, from: phone.coachID)
        try vault.write(movie, to: file, from: phone.coachID, at: 0)
        try vault.finish(file, from: phone.coachID)
        phone.store.refreshShownCoaches()
        #expect(phone.store.coachExercise(Self.squat, in: source)?.video?.id == Self.videoID)
    }

    @Test("A plan that only has Sam's id in it isn't shown as Sam's")
    func claimed() throws {
        let phone = try Phone(), source = try phone.plan([Self.line], isVouchedFor: false)
        let row = try #require(phone.rig.links.rows(0).first)
        #expect(phone.store.shownCoach(of: row) == nil && phone.store.coachExercise(Self.squat, in: source) == nil)
        #expect(!phone.store.swapForDay(Self.squat, in: source) && !phone.store.skipForDay(Self.squat, in: source))
        #expect(phone.lines() == [Self.line])
    }

    @Test("A decoy, a wipe, the feature switched off and an unknown coach show nothing, and nothing can be swapped")
    func hidden() throws {
        let phone = try Phone(), source = try phone.plan([Self.line])
        let row = try #require(phone.rig.links.rows(0).first)
        func isHidden() -> Bool {
            phone.store.coachExercise(Self.squat, in: source) == nil && phone.store.shownCoach(of: row) == nil
                && !phone.store.swapForDay(Self.squat, in: source) && !phone.store.skipForDay(Self.squat, in: source)
        }
        phone.store.duressSessionActive = true
        #expect(isHidden())
        phone.store.duressSessionActive = false
        #expect(CoachMeetingFeature.$testOverride.withValue(false) { isHidden() })
        #expect(phone.store.coachExercise(Self.squat, in: source) != nil && phone.lines() == [Self.line])
        var strange = row
        strange.coach?.id = UUID()
        #expect(phone.store.shownCoach(of: strange) == nil && phone.store.coachExercise(Self.squat, of: strange, on: source.dayKey) == nil)
    }

    @Test("A plan handed over at a meeting keeps the video's id, the words and the backup")
    func byHandOver() throws {
        let rig = try CoachMeetingRig()
        try rig.save()
        let squat = CoachExercise(name: Self.squat, sets: 3, reps: "8", backup: CoachBackupExercise(name: "Box squat"), coachVideoID: Self.videoID, description: "Sit down.")
        let link = CoachLink(coach: CoachLinkCoach(id: rig.coach.standing.coach, name: "Sam"), content: .plan(CoachLinkTestBench.plan([[CoachLinkTestBench.session("Lower", [squat])]])))
        rig.coach.give(try #require(HandOverItem(id: link.id, kind: .plan, document: CoachLinkDocuments.data(for: link))))
        _ = try rig.meeting
        try rig.meet()
        let coach = try #require(rig.links.rows(0).first?.coach)
        #expect(coach.id == rig.coach.standing.coach && coach.videoIDs == [Self.squat: Self.videoID])
        #expect(coach.words == [Self.squat: "Sit down."] && coach.backups == [Self.squat: "Box squat"])
    }

    // MARK: Swap for today

    @Test("A swap keeps the sets, reps and rest, drops the weight, says what it stands in for, and leaves other days alone")
    func swap() throws {
        let phone = try Phone(), source = try phone.plan([Self.line, "Glute bridge - 3 x 15"])
        try phone.plan([Self.line], on: 7)
        #expect(phone.store.swapForDay(Self.squat, in: source))
        #expect(phone.lines() == ["Box squat - 4 x 8-10 (RPE 7) (rest 120 s)", "Glute bridge - 3 x 15"])
        let row = try #require(phone.rig.links.rows(0).first)
        #expect(row.coach?.insteadOf == ["Box squat": Self.squat] && row.id == source.workoutID)
        #expect(row.coach?.exerciseNames["Box squat"] == nil && row.coach?.videoIDs["Box squat"] == nil && row.coach?.words["Box squat"] == nil)
        #expect(phone.store.coachExercise("Box squat", in: source) == nil, "none of it was about the backup")
        #expect(phone.lines(7) == [Self.line])
        #expect(!phone.store.swapForDay(Self.squat, in: source), "it is done already")
    }

    @Test("No swap in the past, for a workout that is done, for a backup that is in the workout, unknown, or against what the person avoids")
    func noSwap() throws {
        let phone = try Phone()
        func offers(_ source: PlannedExerciseSource) -> Bool { phone.store.coachExercise(Self.squat, in: source)?.backup != nil }
        #expect(try offers(phone.plan([Self.line], on: 1)) && !offers(phone.plan([Self.line], on: -1)))
        #expect(try !offers(phone.plan([Self.line, "Box squat - 3 x 5"], on: 2)))
        #expect(try !offers(phone.plan([Self.line], backups: [Self.squat: "Zorbing with a twist"], on: 3)))
        let done = try phone.plan([Self.line], on: 0)
        #expect(offers(done))
        phone.store.settings.workoutProfile.avoidedMovements = [.squat]
        #expect(!offers(done) && !phone.store.swapForDay(Self.squat, in: done))
        phone.store.settings.workoutProfile.avoidedMovements = []
        phone.store.completePlannedWorkout(try #require(phone.rig.links.rows(0).first { $0.id == done.workoutID }), date: phone.store.todayKey)
        #expect(!offers(done) && !phone.store.skipForDay(Self.squat, in: done))
    }

    @Test("Nothing is changed while a guided workout is under way")
    func duringARun() throws {
        let phone = try Phone(), source = try phone.plan([Self.line, "Glute bridge - 3 x 15"])
        let row = try #require(phone.rig.links.rows(0).first), later = try phone.plan([Self.line], on: 1)
        #expect(phone.store.startGuidedRun(try #require(phone.store.guidedSession(forPlanned: row, date: source.dayKey))))
        for place in [source, later] {
            let content = try #require(phone.store.coachExercise(Self.squat, in: place))
            #expect(content.backup == nil && content.words != nil)
            #expect(!phone.store.swapForDay(Self.squat, in: place) && !phone.store.skipForDay(Self.squat, in: place))
        }
        #expect(phone.lines() == row.exerciseLines)
    }

    @Test("Skipping takes the line out for that day, and a workout with nothing left goes")
    func skip() throws {
        let phone = try Phone(), source = try phone.plan([Self.line, "Glute bridge - 3 x 15"]), only = try phone.plan([Self.line], on: 1)
        #expect(phone.store.skipForDay(Self.squat, in: source) && phone.lines() == ["Glute bridge - 3 x 15"])
        #expect(!phone.store.skipForDay(Self.squat, in: source))
        #expect(phone.store.skipForDay(Self.squat, in: only) && phone.rig.links.rows(1).isEmpty)
    }

    @Test("Skipping mends supersets as the settler does")
    func supersets() throws {
        func skipped(_ name: String, _ lines: [String]) throws -> [String] {
            let row = PlannedWorkout(name: "S", split: .legs, source: .coach, exercises: lines.joined(separator: "\n"), notes: "", duration: nil)
            return try #require(CoachDayChange.skipped(row, name)).exerciseLines
        }
        let pair = ["Bench press - 3 x 8 (rest 120 s) (switch 5 s) (superset A)", "Barbell row - 3 x 10 (rest 15 s) (switch 5 s) (superset A)", "Plank - 2 x 30 s"]
        #expect(try skipped("Bench press", pair) == ["Barbell row - 3 x 10 (rest 120 s)", "Plank - 2 x 30 s"])
        #expect(try skipped("Barbell row", pair) == ["Bench press - 3 x 8 (rest 120 s)", "Plank - 2 x 30 s"])
        #expect(try skipped("Plank", pair) == Array(pair.prefix(2)))
        func member(_ name: String, _ rest: Int) -> String { "\(name) - 3 x 8 (rest \(rest) s) (superset A)" }
        #expect(try skipped("Plank", [member("Bench press", 90), member("Barbell row", 0), "Plank - 2 x 30 s", member("Leg curl", 60), member("Leg press", 0)])
            == [member("Bench press", 90), member("Barbell row", 0), "Leg curl - 3 x 8 (rest 60 s) (superset B)", "Leg press - 3 x 8 (rest 0 s) (superset B)"])
        #expect(try skipped("Bench press", [member("Bench press", 90), member("Barbell row", 0), member("Leg curl", 0)])
            == [member("Barbell row", 90), member("Leg curl", 0)])
    }

    @Test("Only a weight goes with a swap, in either form", arguments: [
        ("3 x 8 @ 60 kg", "3 x 8"), ("3 x 8 @ 62,5 kg (rest 90 s)", "3 x 8 (rest 90 s)"), ("3 x 8 45 lb", "3 x 8"), ("3 x 8", "3 x 8"),
        ("3 x 8 (last set 40 kg)", "3 x 8 (last set 40 kg)"), ("3 x 30 s @ 10 kg (superset A)", "3 x 30 s (superset A)"),
    ])
    func weights(_ before: String, _ after: String) throws {
        let row = PlannedWorkout(name: "S", split: .legs, source: .coach, exercises: "Goblet squat - \(before)", notes: "", duration: nil)
        #expect(try #require(CoachDayChange.swapped(row, "Goblet squat", for: "Box squat")).exercises == "Box squat - \(after)")
    }

    // MARK: The Move page

    @Test("A planned workout is what today's card offers, a day with only a walk says so, and one that is done is done")
    func moveCard() throws {
        let phone = try Phone(), store = phone.store
        func card() -> PlannedWorkoutCard? { PlannedWorkoutCard.resolve(store.day.plannedWorkouts, logged: store.day.workouts, isFromCoach: store.coachBook.isFromPlan) }
        #expect(card() == nil, "then the card may say that nothing is planned")
        #expect(!store.isTodaysGuidedPlanApproved, "the only plan the card used to look at, which a coach's never is")
        phone.rig.links.planSwim(on: 0)
        #expect(card() == nil, "a day without anything from a coach is as it was")
        let source = try phone.plan([Self.line])
        #expect(card()?.state == .ready(sessionID: source.workoutID) && card()?.next?.id == source.workoutID)
        for row in store.day.plannedWorkouts { store.completePlannedWorkout(row, date: store.todayKey) }
        #expect(card()?.state == .allComplete(remainingMovement: false))
    }

    @Test("The how-to page of an exercise opened from nowhere, or with nothing from the coach, is Fernlet's own")
    func fernletsPage() throws {
        #expect(ExerciseHowToRequest(name: Self.squat).plannedIn == nil)
        let source = try RepoRoot.source("App/Fernlet/Coaches/Exercise/CoachExercisePageView.swift")
        #expect(source.contains("ExerciseHowToSheet(exerciseName: request.name, sex: sex, preferences: store)"))
        #expect(CoachMeetingFeature.isOnInShippingBuilds == false)
    }
}
