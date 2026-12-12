import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// Pins the erg rowing log (owner's picks 2026-12-11): the /500 m split worked out from time and
/// meters, the monitor's clock read and written to the tenth, interval totals summed from the
/// pieces, the bounds a stored log is held to, the tolerant decode of old and newer rows, and the
/// Log sheet's draft round trip.
@MainActor
struct RowingLogTests {

    // MARK: - Split math and the monitor's clock

    @Test func theSplitIsWorkedOutFromTimeAndMeters() {
        let piece = RowingPiece(seconds: 452.4, meters: 2_000)
        #expect(piece.splitSeconds == 113.1)
        #expect(RowingClock.text(seconds: 113.1) == "1:53.1")
        #expect(RowingClock.split(seconds: 120, meters: 500) == 120)
        #expect(RowingClock.split(seconds: 120, meters: 0) == nil, "no meters, no split")
        #expect(RowingClock.split(seconds: 0, meters: 500) == nil, "no time, no split")
    }

    @Test func theClockIsWrittenAsTheMonitorWritesIt() {
        #expect(RowingClock.text(seconds: 452.4) == "7:32.4")
        #expect(RowingClock.text(seconds: 45) == "0:45.0")
        #expect(RowingClock.text(seconds: 3_723.5) == "1:02:03.5")
        #expect(RowingClock.text(seconds: 59.96) == "1:00.0", "rounded to the tenth before it is split up")
        #expect(RowingClock.restText(seconds: 120) == "2:00")
        #expect(RowingClock.restText(seconds: 45) == "0:45")
    }

    @Test func typedTimesReadForgivinglyButNeverWrongly() {
        #expect(RowingClock.seconds(from: "7:32.4") == 452.4)
        #expect(RowingClock.seconds(from: "7:32,4") == 452.4, "a comma is a decimal mark too")
        #expect(RowingClock.seconds(from: " 20 ") == 1_200, "a bare number is minutes, as in every Duration field")
        #expect(RowingClock.seconds(from: "7.5") == 450)
        #expect(RowingClock.seconds(from: "1:02:03") == 3_723)
        for bad in ["", "7:60", "7.5:30", "1:", ":30", "abc", "0", "0:00.0", "-3:00", "1:2:3:4", "999:00:00"] {
            #expect(RowingClock.seconds(from: bad) == nil, "\(bad) is not a time")
        }
    }

    // MARK: - Interval totals

    @Test func intervalTotalsAreSummedFromThePieces() {
        let log = RowingLog(pieces: [
            RowingPiece(seconds: 225, meters: 1_000), RowingPiece(seconds: 227.3, meters: 1_000),
            RowingPiece(seconds: 226, meters: 1_000), RowingPiece(seconds: 224.1, meters: 1_000),
        ], restSeconds: 120, pieceKind: .distance)
        #expect(log.isIntervals)
        #expect(log.totalMeters == 4_000)
        #expect(log.workSeconds == 902.4)
        #expect(log.averageSplitSeconds == 112.8)
        #expect(log.sessionSeconds == 902.4 + 360, "three rests between four pieces")
        #expect(log.durationMinutes == 21)
        #expect(abs((log.distanceMiles ?? 0) - 4_000 / 1_609.344) < 0.000_001)
    }

    @Test func theAverageSplitWeighsLongerPiecesMore() {
        // 500 m at 2:00 and 1,500 m at 6:30: 8:30 over 2,000 m is 2:07.5, not the mean of the two splits.
        let log = RowingLog(pieces: [RowingPiece(seconds: 120, meters: 500), RowingPiece(seconds: 390, meters: 1_500)])
        #expect(log.averageSplitSeconds == 127.5)
    }

    @Test func aSinglePieceCarriesNoRestOrKind() {
        let log = RowingLog(pieces: [RowingPiece(seconds: 452.4, meters: 2_000)], restSeconds: 120, pieceKind: .time)
        #expect(!log.isIntervals && log.restSeconds == nil && log.pieceKind == nil)
        #expect(log.durationMinutes == 8)
    }

    @Test func aLogIsBoundedWhereItEnters() {
        let many = Array(repeating: RowingPiece(seconds: 60, meters: 250), count: 45)
        #expect(RowingLog(pieces: many).pieces.count == RowingLog.maxPieces)
        let mixed = [RowingPiece(seconds: 0, meters: 500), RowingPiece(seconds: 60, meters: 0),
                     RowingPiece(seconds: 60, meters: 250), RowingPiece(seconds: .nan, meters: 250)]
        #expect(RowingLog(pieces: mixed).pieces == [RowingPiece(seconds: 60, meters: 250)])
        let rests = [-5, 0, RowingLog.maxRestSeconds + 1].map {
            RowingLog(pieces: Array(many.prefix(2)), restSeconds: $0).restSeconds
        }
        #expect(rests.allSatisfy { $0 == nil })
    }

    // MARK: - Tolerant decoding

    static let oldRow = #"""
    {"name":"Rowing","type":"Cardio","mode":"activity","activityType":"rowing","exercises":"","notes":"",
     "duration":20,"distanceMiles":2.5,"muscleGroups":[],"unknownMuscleGroupTokens":[],"intensity":"moderate",
     "completedAt":0,"loggedAt":0}
    """#

    @Test func aRowWrittenBeforeTheLogDecodesWithoutOne() throws {
        let workout = try JSONDecoder().decode(Workout.self, from: Data(Self.oldRow.utf8))
        #expect(workout.rowingLog == nil)
        #expect(workout.duration == 20 && workout.distanceMiles == 2.5)
        let encoded = try #require(String(data: JSONEncoder().encode(workout), encoding: .utf8))
        #expect(!encoded.contains("rowingLog"), "a row without a log stays byte-identical")
    }

    @Test func aLoggedRowRoundTrips() throws {
        var workout = try JSONDecoder().decode(Workout.self, from: Data(Self.oldRow.utf8))
        workout.applyRowingLog(RowingLog(pieces: [RowingPiece(seconds: 225, meters: 1_000), RowingPiece(seconds: 230.5, meters: 1_000)],
                                         restSeconds: 90, pieceKind: .distance))
        let decoded = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(workout))
        #expect(decoded == workout)
        #expect(decoded.rowingLog?.pieces.count == 2 && decoded.rowingLog?.restSeconds == 90)
        #expect(decoded.rowingLog?.pieceKind == .distance)
    }

    @Test func aNewerBuildsLogKeepsWhatThisBuildDoesNotKnow() throws {
        let json = #"""
        {"pieces":[{"seconds":225,"meters":1000,"strokeRate":24},{"seconds":0,"meters":1000},{"meters":500}],
         "restSeconds":120,"pieceKindToken":"calories","dragFactor":125}
        """#
        let log = try JSONDecoder().decode(RowingLog.self, from: Data(json.utf8))
        #expect(log.pieces == [RowingPiece(seconds: 225, meters: 1_000)], "invalid pieces are dropped, not fatal")
        #expect(log.pieceKind == nil && log.pieceKindToken == "calories", "an unknown kind reads as none and is kept")
        let object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(log)) as? [String: Any])
        #expect(object["dragFactor"] as? Int == 125, "a newer build's key is written back")
        #expect(object["pieceKindToken"] as? String == "calories")
    }

    @Test func aLogWithNoValidPieceReadsAsNone() throws {
        let json = Self.oldRow.replacingOccurrences(of: #""duration":20"#,
                                                    with: #""duration":20,"rowingLog":{"pieces":[{"seconds":0,"meters":0}]}"#)
        let workout = try JSONDecoder().decode(Workout.self, from: Data(json.utf8))
        #expect(workout.rowingLog == nil)
    }

    // MARK: - The workout's minutes and distance

    func workout(activity: WorkoutActivityType?, exercises: String = "", guided: Bool? = nil) -> Workout {
        Workout(name: "Row", type: .cardio, mode: activity == nil ? .strengthTraining : .activity,
                activityType: activity, exercises: exercises, rpe: nil, notes: "", duration: 30,
                distanceMiles: nil, loggedFromGuidedSession: guided, intensity: .moderate)
    }

    static let twoK = RowingLog(pieces: [RowingPiece(seconds: 452.4, meters: 2_000)])

    @Test func aWholeRowTakesItsMinutesAndDistanceFromTheLog() {
        var row = workout(activity: .rowing)
        row.applyRowingLog(Self.twoK)
        #expect(row.duration == 8)
        #expect(abs((row.distanceMiles ?? 0) - 2_000 / 1_609.344) < 0.000_001)
    }

    @Test func aGuidedRowKeepsTheLongerOfItsMinutes() {
        var row = workout(activity: .rowing, guided: true)
        row.applyRowingLog(Self.twoK)
        #expect(row.duration == 30, "the run held 30 minutes, warm-up included")
    }

    static func row(minutes: Double) -> RowingLog {
        RowingLog(pieces: [RowingPiece(seconds: minutes * 60, meters: 2_000)])
    }

    @Test func aCorrectedGuidedRowIsMeasuredAgainstTheRunsOwnMinutes() throws {
        var row = workout(activity: .rowing, guided: true)
        row.applyRowingLog(Self.row(minutes: 45))
        #expect(row.duration == 45 && row.rowingLog?.heldMinutes == 30)
        row.applyRowingLog(Self.row(minutes: 7.5))
        #expect(row.duration == 30, "the mistyped 45 is gone; the run's own 30 minutes stay")
        let reread = try JSONDecoder().decode(Workout.self, from: JSONEncoder().encode(row))
        #expect(reread.rowingLog?.heldMinutes == 30, "the run's minutes survive a relaunch")
        row.applyRowingLog(nil)
        #expect(row.duration == 30 && row.rowingLog == nil, "clearing puts the run's minutes back")
    }

    @Test func aHandLoggedRowFollowsItsOwnCorrections() {
        var row = workout(activity: .rowing)
        row.applyRowingLog(Self.row(minutes: 45))
        row.applyRowingLog(Self.row(minutes: 7.5))
        #expect(row.duration == 8 && row.rowingLog?.heldMinutes == nil)
    }

    @Test func heldMinutesDecodeWithinBounds() throws {
        let json = #"{"pieces":[{"seconds":225,"meters":1000}],"heldMinutes":99999}"#
        #expect(try JSONDecoder().decode(RowingLog.self, from: Data(json.utf8)).heldMinutes == nil)
    }

    @Test func aGymSessionsRowLeavesTheSessionsOwnNumbers() {
        var session = workout(activity: nil, exercises: "Back squat - 3 x 5\nRowing machine - 10 min")
        #expect(session.offersRowingLog)
        session.applyRowingLog(Self.twoK)
        #expect(session.rowingLog == Self.twoK)
        #expect(session.duration == 30 && session.distanceMiles == nil)
        session.applyRowingLog(nil)
        #expect(session.rowingLog == nil)
    }

    @Test func onlyARowOffersTheLog() {
        #expect(workout(activity: .rowing).offersRowingLog)
        #expect(!workout(activity: .running).offersRowingLog)
        #expect(!workout(activity: nil, exercises: "Bent-over row - 3 x 8").offersRowingLog)
        #expect(RowingLog.namesRowingMachine("Rowing machine - 8 × 1 min hard / 1 min easy"))
    }

    // MARK: - The Log sheet's draft

    @Test func aSinglePieceNeedsBothTimeAndMeters() {
        var draft = RowingLogDraft()
        draft.single.time = "7:32.4"
        #expect(draft.log == nil)
        #expect(draft.minutesWithoutMeters == 8, "the time alone still keeps its minutes")
        draft.single.meters = "2,000"
        #expect(draft.log == Self.twoK)
        #expect(draft.minutesWithoutMeters == nil)
    }

    @Test func distancePiecesCopyTheirMetersAndStayBounded() {
        var draft = RowingLogDraft()
        draft.single = RowingPieceDraft(time: "3:45.0", meters: "1000")
        draft.setIntervals(true)
        #expect(draft.pieces.count == RowingLogDraft.startingIntervalPieces)
        #expect(draft.pieces.allSatisfy { $0.meters == "1000" })
        #expect(draft.pieces.dropFirst().allSatisfy { $0.time.isEmpty }, "only the set part is copied")
        draft.setPieceCount(99)
        #expect(draft.pieces.count == RowingLog.maxPieces)
        draft.setPieceCount(1)
        #expect(draft.pieces.count == RowingLogDraft.minimumIntervalPieces)
    }

    @Test func timePiecesCopyTheirTime() {
        var draft = RowingLogDraft()
        draft.isIntervals = true
        draft.pieceKind = .time
        draft.pieces = [RowingPieceDraft(time: "2:00", meters: "520")]
        draft.setPieceCount(8)
        #expect(draft.pieces.count == 8 && draft.pieces.allSatisfy { $0.time == "2:00" })
        #expect(draft.pieces.dropFirst().allSatisfy { $0.meters.isEmpty })
    }

    @Test func intervalDraftsReadOnlyCompletePieces() {
        var draft = RowingLogDraft()
        draft.isIntervals = true
        draft.pieces = [RowingPieceDraft(time: "3:45", meters: "1000"), RowingPieceDraft(time: "", meters: "1000"),
                        RowingPieceDraft(time: "3:47.3", meters: "1000")]
        draft.rest = "2:00"
        let log = draft.log
        #expect(log?.pieces.count == 2 && log?.restSeconds == 120 && log?.pieceKind == .distance)
    }

    @Test func aStoredLogReopensAsTyped() {
        let log = RowingLog(pieces: [RowingPiece(seconds: 225, meters: 1_000), RowingPiece(seconds: 227.3, meters: 1_000)],
                            restSeconds: 120, pieceKind: .distance)
        #expect(RowingLogDraft(log: log).log == log)
        #expect(RowingLogDraft(log: Self.twoK).log == Self.twoK)
        let again = RowingLogDraft(repeating: log)
        #expect(again.isIntervals && again.rest == "2:00" && again.pieces.map(\.meters) == ["1000", "1000"])
        #expect(again.pieces.allSatisfy { $0.time.isEmpty }, "Log it again repeats the setup, never the times")
    }

    @Test func aHalfFilledPieceHoldsSave() {
        var draft = RowingLogDraft()
        draft.isIntervals = true
        draft.pieces = (0..<4).map { _ in RowingPieceDraft(time: "3:45", meters: "1000") }
        #expect(draft.isReadyToLog)
        draft.pieces[2].time = ""
        #expect(draft.isIncomplete(allowingTimeOnly: true) && !draft.isReadyToLog,
                "a piece with only its meters is never quietly dropped")
        draft.pieces[2].meters = ""
        #expect(draft.isReadyToLog, "an empty piece is simply not rowed")
        draft.rest = "two minutes"
        #expect(!draft.isReadyToLog, "a rest that does not read holds Save too")
    }

    @Test func aLoneTimeIsEnoughOnTheLogSheetOnly() {
        var draft = RowingLogDraft()
        draft.single.time = "20"
        #expect(draft.isReadyToLog && draft.loggedMinutes == 20)
        #expect(draft.isIncomplete(allowingTimeOnly: false), "the Edit and guided sheets need the meters too")
        draft.single = RowingPieceDraft(meters: "2000")
        #expect(!draft.isReadyToLog && draft.loggedMinutes == nil, "meters alone have no minutes")
    }

    @Test func logItAgainNeverSavesLastTimesMinutes() {
        let again = RowingLogDraft(repeating: Self.twoK)
        #expect(again.loggedMinutes == nil && !again.isReadyToLog,
                "the hidden Duration field never stands in for the row's own time")
    }

    @Test func switchingPieceKindsAndBackIsNoChange() {
        let original = RowingLogDraft(log: Self.twoK)
        var draft = original
        draft.setIntervals(true)
        draft.setIntervals(false)
        #expect(draft.log == original.log)
    }

    // MARK: - Export

    @Test func theTrainerExportCarriesTheRow() throws {
        let log = RowingLog(pieces: [RowingPiece(seconds: 225, meters: 1_000), RowingPiece(seconds: 230, meters: 1_000)],
                            restSeconds: 120, pieceKind: .distance)
        let export = TrainerExportBundle.RowingExport(log)
        #expect(export.meters == 2_000 && export.workSeconds == 455 && export.averageSplitSecondsPer500m == 113.8)
        #expect(export.restSecondsBetweenPieces == 120 && export.pieces?.count == 2)
        #expect(TrainerExportBundle.RowingExport(Self.twoK).pieces == nil, "a single piece is its totals")
    }
}
