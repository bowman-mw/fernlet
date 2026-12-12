//
//  FinishedWorkoutShareTests.swift
//  FernletTests
//
//  What sharing a finished workout sends and what it can't (owner's picks, 2026-12-12): the name, the
//  exercises and the sets and reps the person was going for, with the weights they lifted only when
//  they switch them on. Notes, effort, calories, heart rate and the date never go.
//

import Foundation
import Testing
import FernletDomainModel
import FernletExchange
import FernletFoundation
@testable import Fernlet

@MainActor
struct FinishedWorkoutShareTests {

    // MARK: What never goes

    /// Every private field is filled with something recognisable; none of it is in the packet, the
    /// text or the file's name, with the weights on or off.
    @Test func notesEffortCaloriesAndTheDateNeverGo() throws {
        let workout = Self.pushDay()
        let share = try #require(FinishedWorkoutShare(workout))
        for includesWeights in [false, true] {
            let packet = try share.packet(including: Set(share.lines.map(\.id)), includesWeights: includesWeights)
            let sent = try Self.words(in: packet)
                + share.text(named: workout.displayedName, including: Set(share.lines.map(\.id)), includesWeights: includesWeights)
                + (try ExchangeMessageFile(workoutPlan: packet)).filename
            for secret in ["shoulder", "Slept badly", "RPE", "431", "8.5", "2026-12", "fixedDate", "did"] {
                #expect(!sent.contains(secret), "\(secret) went with includesWeights \(includesWeights)")
            }
            #expect(packet.plan.startPolicy == .onAccept)
            #expect(!packet.includesNotes)
        }
    }

    /// An effort rating is taken out wherever it is typed: before the sets, after them, in a line of
    /// the person's own words and after a timed line's minutes.
    @Test(arguments: ["Squat (RPE 8) - 5 x 5", "Squat - 5 x 5 (RPE 8)", "Squat - 5 x 5 @ RPE 8", "sled pushes, RPE 9, till tired",
                      "Bike - 30 min (RPE 7)", "Row - 20 min, RPE 7-8", "Squat - 5 x 5 @ 7-8 RPE"])
    func anEffortRatingInALineNeverGoes(line: String) throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Bench press - 3 x 8\n\(line)")))
        #expect(share.lines.count == 2)
        #expect(share.lines.allSatisfy { !$0.text.localizedCaseInsensitiveContains("rpe") && !$0.name.localizedCaseInsensitiveContains("rpe") })
        #expect(share.lines.allSatisfy { !$0.text.contains("7") && !$0.text.contains("8") || $0.text == "Bench press - 3 x 8" })
    }

    /// A weight typed without a unit doesn't go either, and a line whose sets can't be told from it waits
    /// for a tick.
    @Test func aBareWeightNeverGoesWithTheSwitchOff() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 3 x 8\nSquat 225 5x5\nBench press 185x5\nSquat 225 x 5 x 3")))
        #expect(share.lines.map(\.isReadable) == [true, true, false, false])
        #expect(share.lines[1].text == "Squat - 5 x 5")
        let everything = try Self.words(in: share.packet(including: [0, 1, 2, 3], includesWeights: false))
        #expect(!everything.contains("225") && !everything.contains("185"))
    }

    /// Words about a body, in a name or after the minutes, wait for a tick, and never reach the Messages
    /// list, which doesn't show the lines.
    @Test(arguments: ["Easy walk - 20 min, left knee sore", "Goblet squat (bad knee) 3x10", "Squat knee sore 3x5",
                      "Bike - 30 min, 250kcal", "Bike - 30 min 142bpm", "Easy knee rehab walk - 20 min"])
    func wordsAboutTheBodyWaitForATick(line: String) throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Bench press - 3 x 8\n\(line)")))
        #expect(share.readableIDs == [0])
        #expect(share.knownIDs == [0])
    }

    /// A plain name Fernlet doesn't know goes from Move, where the person sees it, not from the list.
    @Test func anUnknownNameIsSeenBeforeItGoes() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Bench press - 3 x 8\nKrankenpress 3x10")))
        #expect(share.readableIDs == [0, 1])
        #expect(share.knownIDs == [0])
    }

    /// Two exercises on one line aren't one exercise with the other's weight.
    @Test func aSupersetOnOneLineWaitsForATick() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 3 x 8\nBench press 3x8 / Row 3x10 @ 100 lb")))
        #expect(share.readableIDs == [0])
        #expect(share.lines[1].weight == nil)
    }

    /// The same lift twice keeps each line's own weight.
    @Test func eachLineKeepsItsOwnWeight() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 1 x 10 @ 95 lb\nBench press - 3 x 5 @ 185 lb",
            results: [ExerciseResult(name: "Bench press", prescribedSets: 3, targetReps: 5, selectedWeight: 185,
                                     unit: .lb, actualReps: [5, 5, 5], setWeights: [185, 185, 185])])))
        #expect(share.lines.map(\.weight) == [95, 185])
    }

    /// The switch is off until it is turned on, is kept as it was left, and Delete Everything's fresh
    /// settings turn it off again.
    @Test func theWeightsSwitchStartsOffAndIsKept() throws {
        var settings = FernletSettings()
        #expect(!settings.workoutShareIncludesWeights)
        settings.workoutShareIncludesWeights = true
        let kept = try JSONDecoder().decode(FernletSettings.self, from: JSONEncoder().encode(settings))
        #expect(kept.workoutShareIncludesWeights)
    }

    /// A timed line that also names calories or a heart rate is the person's own wording: out until ticked.
    @Test func aTimedLineWithCaloriesOrAHeartRateStaysOut() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 3 x 8\nBike - 30 min, 250 kcal\nBike - 30 min avg HR 145\nBike - 30 min")))
        #expect(share.lines.map(\.isReadable) == [true, false, false, true])
    }

    /// Warm-up sets are not the workout.
    @Test func rampSetsAreLeftOut() throws {
        let ramp = "Bench press - 1 x 5 @ 95 lb \(WorkoutWarmUpSets.rampLineTag)"
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "\(ramp)\nBench press - 3 x 8 @ 185 lb")))
        #expect(share.lines.map(\.text) == ["Bench press - 3 x 8"])
        #expect(share.lines.first?.weight == 185)
    }

    // MARK: Sets, reps and weights

    /// A missed rep stays with the person: the goal goes, not the list of what was done.
    @Test func aMissedRepSendsTheGoal() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 3 x 8 @ 185 lb (did 8 @ 185, 8 @ 185, 6 @ 175)",
            results: [ExerciseResult(name: "Bench press", prescribedSets: 3, targetReps: 8, selectedWeight: 185,
                                     unit: .lb, actualReps: [8, 8, 6], setWeights: [185, 185, 175])])))
        let line = try #require(share.lines.first)
        #expect(line.text == "Bench press - 3 x 8")
        #expect(line.setsAndReps == "3 × 8")
        #expect(line.weightText == "185 lb")
    }

    /// Off, the packet is the version every build reads and holds no weight, whether it was typed or
    /// recorded; on, the weights travel beside the lines, never in them.
    @Test func weightsTravelOnlyWhenIncludedAndNeverInALine() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 3 x 8 @ 185 lb\nCurl 3x12 @ 12,5 kg\nPush-up - 2 x 15")))
        let without = try share.packet(including: share.readableIDs, includesWeights: false)
        #expect(without.formatVersion == WorkoutPlanExchangePacket.formatVersion)
        #expect(without.weights == nil)
        let bytes = try Self.words(in: without)
        #expect(!bytes.contains("185") && !bytes.contains("12,5") && !bytes.contains("12.5"))

        let with = try share.packet(including: share.readableIDs, includesWeights: true)
        #expect(with.weights == [ExchangeWorkoutWeight(line: 0, weight: 185, unit: .lb),
                                 ExchangeWorkoutWeight(line: 1, weight: 12.5, unit: .kg)])
        #expect(with.sharedWorkout?.lines == without.sharedWorkout?.lines)
        #expect(with.sharedWorkout?.lines == ["Bench press - 3 x 8", "Curl - 3 x 12", "Push-up - 2 x 15"])
        #expect(try WorkoutPlanExchangePacket.decode(with.encodedData()) == with)
    }

    /// A workout with no weights has nothing for the switch to add, so the packet is the same either way.
    @Test func aWorkoutWithoutWeightsIsTheSamePacketEitherWay() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Push-up - 2 x 15")))
        #expect(!share.hasWeights(including: share.readableIDs))
        #expect(try share.packet(including: share.readableIDs, includesWeights: true)
                == share.packet(including: share.readableIDs, includesWeights: false))
    }

    /// The text for someone without Fernlet says what the sheet lists.
    @Test func theTextReadsAsTheSheetDoes() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Bench press - 3 x 8 @ 185 lb\nPush-up - 2 x 15")))
        #expect(share.text(named: "Push day", including: share.readableIDs, includesWeights: false)
                == "Push day\nBench press: 3 × 8\nPush-up: 2 × 15")
        #expect(share.text(named: "Push day", including: share.readableIDs, includesWeights: true)
                == "Push day\nBench press: 3 × 8 · 185 lb\nPush-up: 2 × 15")
        #expect(share.lines.first?.sentValue(includesWeights: true) == "3 × 8 · 185 lb")
        #expect(share.lines.first?.sentValue(includesWeights: false) == "3 × 8")
    }

    // MARK: Which workouts, which lines

    /// A line Fernlet can't split is out until ticked, and its weight never goes even then.
    @Test func anUnreadableLineIsOutUntilTicked() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(
            exercises: "Bench press - 3 x 8\nband stuff till shoulder felt ok, then 20 lb plate")))
        #expect(share.readableIDs == [0])
        #expect(try share.packet(including: share.readableIDs, includesWeights: false).sharedWorkout?.lines == ["Bench press - 3 x 8"])
        let ticked = try share.packet(including: [0, 1], includesWeights: true)
        #expect(ticked.sharedWorkout?.lines.count == 2)
        #expect(!(try Self.words(in: ticked)).contains("20 lb"))
    }

    @Test func aHealthImportAndAWorkoutWithoutExercisesHaveNoShare() {
        var imported = Self.workout(exercises: "Bench press - 3 x 8")
        imported.healthKitUUID = UUID()
        #expect(FinishedWorkoutShare(imported) == nil)
        imported.healthKitAuthored = true
        #expect(FinishedWorkoutShare(imported) != nil, "Fernlet's own workout, saved to Health, is still the person's")
        #expect(FinishedWorkoutShare(Self.workout(exercises: "")) == nil)
        #expect(FinishedWorkoutShare(Self.workout(exercises: "Rowing machine - 20 min")) == nil)
        #expect(FinishedWorkoutShare(Self.workout(exercises: "easy laps")) == nil)
    }

    @Test func nothingTickedSendsNothing() throws {
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Bench press - 3 x 8")))
        #expect(throws: ExchangePacketError.invalidPayload) { try share.packet(including: [], includesWeights: true) }
    }

    // MARK: Messages and the file

    /// An ordinary workout is a card; one whose words are past the card's size is its file.
    @Test func messagesOffersTheCardThenTheFile() throws {
        let share = try #require(FinishedWorkoutShare(Self.pushDay()))
        #expect(FinishedWorkoutMessagesOffer(try share.packet(including: share.readableIDs, includesWeights: true)) == .card)

        var generator = SystemRandomNumberGenerator()
        let long = (0..<50).map { index in
            let word = String((0..<240).map { _ in Character(UnicodeScalar(UInt8.random(in: 97...122, using: &generator))) })
            return "\(word) \(index) - 3 x 8"
        }.joined(separator: "\n")
        let big = try #require(FinishedWorkoutShare(Self.workout(exercises: long)))
        #expect(FinishedWorkoutMessagesOffer(try big.packet(including: big.readableIDs, includesWeights: false)) == .file)
    }

    /// The shared file is the workout's own, opens as the same packet, and is gone once discarded.
    @Test func theSharedFileIsNamedForTheWorkoutAndCleanedUp() throws {
        let store = makeTestStore()
        let share = try #require(FinishedWorkoutShare(Self.workout(exercises: "Bench press - 3 x 8 @ 185 lb", name: "Push/day \(UUID().uuidString.prefix(6))")))
        let packet = try share.packet(including: share.readableIDs, includesWeights: true)
        let url = try store.writeWorkoutShareFile(packet)
        #expect(url.pathExtension == "fernletplan")
        #expect(url.lastPathComponent.hasPrefix("Push-day"))
        guard case .workoutPlan(let record) = FernletExchangeFileItem.resolve(data: try Data(contentsOf: url),
                                                                             pathExtension: url.pathExtension) else {
            Issue.record("The shared file did not open as a workout.")
            return
        }
        #expect(record.packet == packet)
        #expect(record.suggestedStartDayKey == nil)
        #expect(store.discardExportedFile(at: url))
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    // MARK: Fixtures

    /// A packet's bytes without its ids and hash, whose hex digits could spell any number by chance.
    static func words(in packet: WorkoutPlanExchangePacket) throws -> String {
        String(decoding: try packet.encodedData(), as: UTF8.self)
            .replacingOccurrences(of: packet.contentHash, with: "")
            .replacingOccurrences(of: packet.packetID.uuidString, with: "")
    }

    static func pushDay() -> Workout {
        Workout(name: "Push day", type: .upper, exercises: "Bench press - 3 x 8 @ 185 lb (RPE 8)\nOverhead press - 3 x 8 @ 105 lb (did 8, 8, 6)",
                rpe: 8.5, notes: "Left shoulder a bit tight. Slept badly.", duration: 52, activeEnergyKcal: 431, effort: 8,
                intensity: .hard, completedAt: Date(timeIntervalSince1970: 1_797_000_000))
    }

    static func workout(exercises: String, results: [ExerciseResult]? = nil, name: String = "Push day") -> Workout {
        Workout(name: name, type: .upper, exercises: exercises, rpe: nil, notes: "", duration: nil,
                intensity: .moderate, exerciseResults: results)
    }
}
