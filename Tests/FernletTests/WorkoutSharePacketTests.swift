//
//  WorkoutSharePacketTests.swift
//  FernletTests
//
//  The two versions of a shared workout's packet (2026-12-12): version 1 without weights, byte for byte
//  what every earlier build reads, and version 2 with the weights the sender chose to include, which an
//  earlier build turns away as a format it doesn't know. Also the weights taken out of the text itself.
//

import CryptoKit
import Foundation
import Testing
import FernletDomainModel
import FernletExchange

/// Pins the versions, what each may carry, and that a weight never travels or arrives inside a line.
struct WorkoutSharePacketTests {

    // MARK: Fixtures

    private static let idText = "0F1E2D3C-4B5A-4678-9ABC-DEF012345678"

    private static func plan(_ lines: [String] = ["Bench press - 3 x 8", "Push-up - 2 x 15"]) throws -> CoachPlan {
        ExchangeWorkoutPlanBuilder.finishedPlan(id: try #require(UUID(uuidString: idText)), name: "Push day",
                                                isActivity: false, lines: lines)
    }

    /// A plan with its lines as given: what a build before 2026-12-12 sent for a planned workout.
    private static func olderBuildPlan(_ text: String, notes: String? = nil) -> CoachPlan {
        CoachPlan(title: "Push day", coachDisplayName: "Fernlet", startPolicy: .fixedDate(dayKey: "2026-12-14"),
                  days: [CoachPlanDay(dayIndex: 1, title: "Push day", sessions: [
                      CoachSession(title: "Push day", notes: notes, conditioning: text)
                  ])])
    }

    private static func trainersPlan() -> CoachPlan {
        CoachPlan(title: "Block A", coachDisplayName: "Sam", days: [
            CoachPlanDay(dayIndex: 1, title: "Day 1", sessions: [
                CoachSession(title: "Push", conditioning: "Finish with 3 x 20 @ 50 lb",
                             exercises: [CoachExercise(name: "Bench press", sets: 3, reps: "8")])
            ])
        ])
    }

    /// What the packet's hash covers, written out here so a test can re-hash a packet it changed.
    private struct HashInput: Encodable {
        var format: String
        var version: Int
        var packetID: UUID
        var originContentID: UUID
        var plan: CoachPlan
        var weights: [ExchangeWorkoutWeight]?
    }

    private static func hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// `packet` changed by `change` and hashed again, so only its shape can be refused.
    private static func rehashed(
        _ packet: WorkoutPlanExchangePacket, _ change: (inout WorkoutPlanExchangePacket) -> Void
    ) throws -> Data {
        var changed = packet
        change(&changed)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        changed.contentHash = hex(try encoder.encode(HashInput(
            format: changed.format, version: changed.formatVersion, packetID: changed.packetID,
            originContentID: changed.originContentID, plan: changed.plan, weights: changed.weights
        )))
        return try changed.encodedData()
    }

    private static func keys(of data: Data) throws -> Set<String> {
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return Set(object.keys)
    }

    /// An earlier build's reader: one version, and no idea of `weights`.
    private struct OldReader: Decodable {
        var format: String
        var formatVersion: Int
        var packetID: UUID
        var originContentID: UUID
        var plan: CoachPlan
        var contentHash: String

        static func decode(_ data: Data) throws -> OldReader {
            let packet = try JSONDecoder().decode(OldReader.self, from: data)
            guard packet.format == WorkoutPlanExchangePacket.format, packet.formatVersion == 1 else {
                throw ExchangePacketError.unsupportedFormat
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let expected = hex(try encoder.encode(HashInput(
                format: packet.format, version: packet.formatVersion, packetID: packet.packetID,
                originContentID: packet.originContentID, plan: packet.plan, weights: nil
            )))
            guard packet.contentHash == expected else { throw ExchangePacketError.invalidHash }
            return packet
        }
    }

    // MARK: Version 1

    /// The bytes an earlier build hashed, written by hand: a plan without weights still hashes to them.
    @Test func aPlanWithoutWeightsHashesAsItAlwaysHas() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan())
        let preimage = #"{"format":"fernlet.exchange.workout-plan","originContentID":"\#(Self.idText)","packetID":"\#(Self.idText)","#
            + #""plan":{"coachDisplayName":"Fernlet","days":[{"dayIndex":1,"isRestDay":false,"sessions":[{"#
            + #""conditioning":"Bench press - 3 x 8\nPush-up - 2 x 15","exercises":[],"kind":"strength","title":"Push day"}],"#
            + #""title":"Push day"}],"edits":[],"format":"fernlet.coach.plan","newExercises":[],"planID":"\#(Self.idText)","#
            + #""schemaVersion":1,"startPolicy":{"kind":"onAccept"},"title":"Push day"},"version":1}"#

        #expect(packet.formatVersion == 1)
        #expect(packet.contentHash == Self.hex(Data(preimage.utf8)))
        #expect(try Self.keys(of: packet.encodedData()) == ["format", "formatVersion", "packetID", "originContentID", "plan", "contentHash"])
        #expect(try OldReader.decode(packet.encodedData()).plan == packet.plan)
        #expect(try WorkoutPlanExchangePacket.decode(packet.encodedData()) == packet)
        #expect(!packet.includesWeights)
    }

    @Test func anEmptyListOfWeightsIsNoWeights() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan(), weights: [])
        #expect(packet.formatVersion == 1)
        #expect(packet.weights == nil)
    }

    /// A finished workout has no notes and no day to carry.
    @Test func aFinishedWorkoutCarriesNoNotesAndNoDay() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan())
        #expect(!packet.includesNotes)
        #expect(packet.plan.startPolicy == .onAccept)
        #expect(packet.sharedWorkout?.notes == "")
    }

    // MARK: Version 2

    @Test func weightsTravelInVersionTwoAndBack() throws {
        let weights = [ExchangeWorkoutWeight(line: 0, weight: 185, unit: .lb), ExchangeWorkoutWeight(line: 1, weight: 12.5, unit: .kg)]
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan(), weights: weights)
        #expect(packet.formatVersion == 2)
        #expect(packet.includesWeights)

        let read = try WorkoutPlanExchangePacket.decode(packet.encodedData())
        #expect(read == packet)
        #expect(read.weights == weights)
        #expect(read.sharedWorkout?.lines == ["Bench press - 3 x 8", "Push-up - 2 x 15"], "no line says a weight")
    }

    @Test func anEarlierBuildTurnsVersionTwoAwayAsAFormatItDoesNotKnow() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.plan(), weights: [.init(line: 0, weight: 185, unit: .lb)])
        #expect(throws: ExchangePacketError.unsupportedFormat) { try OldReader.decode(packet.encodedData()) }
    }

    @Test func crossedVersionsAreRefused() throws {
        let plain = try WorkoutPlanExchangePacket(plan: Self.plan())
        let weighted = try WorkoutPlanExchangePacket(plan: Self.plan(), weights: [.init(line: 0, weight: 185, unit: .lb)])
        // The helper's own hash is right: an unchanged packet still reads.
        #expect(try WorkoutPlanExchangePacket.decode(Self.rehashed(weighted) { _ in }) == weighted)

        let versionOneWithWeights = try Self.rehashed(weighted) { $0.formatVersion = 1 }
        #expect(throws: ExchangePacketError.invalidPayload) { try WorkoutPlanExchangePacket.decode(versionOneWithWeights) }
        let versionTwoWithout = try Self.rehashed(plain) { $0.formatVersion = 2 }
        #expect(throws: ExchangePacketError.invalidPayload) { try WorkoutPlanExchangePacket.decode(versionTwoWithout) }
        // Version 3 is a trainer's structured exercises, and neither of these has one.
        for packet in [plain, weighted] {
            let versionThree = try Self.rehashed(packet) { $0.formatVersion = 3 }
            #expect(throws: ExchangePacketError.invalidPayload) { try WorkoutPlanExchangePacket.decode(versionThree) }
        }
        let versionFour = try Self.rehashed(weighted) { $0.formatVersion = 4 }
        #expect(throws: ExchangePacketError.unsupportedFormat) { try WorkoutPlanExchangePacket.decode(versionFour) }
    }

    @Test func aChangedWeightIsRefused() throws {
        var packet = try WorkoutPlanExchangePacket(plan: Self.plan(), weights: [.init(line: 0, weight: 185, unit: .lb)])
        packet.weights = [.init(line: 0, weight: 315, unit: .lb)]
        let data = try packet.encodedData()
        #expect(throws: ExchangePacketError.invalidHash) { try WorkoutPlanExchangePacket.decode(data) }
    }

    /// Weights no one could have logged, or that don't fit the lines, are refused whoever hashed them.
    @Test(arguments: [
        [ExchangeWorkoutWeight(line: 0, weight: 0, unit: .lb)],
        [ExchangeWorkoutWeight(line: 0, weight: -5, unit: .lb)],
        [ExchangeWorkoutWeight(line: 0, weight: ExerciseResult.maxWeight + 1, unit: .lb)],
        [ExchangeWorkoutWeight(line: 2, weight: 100, unit: .lb)],
        [ExchangeWorkoutWeight(line: -1, weight: 100, unit: .lb)],
        [ExchangeWorkoutWeight(line: 0, weight: 100, unit: .lb), ExchangeWorkoutWeight(line: 0, weight: 105, unit: .lb)],
        [ExchangeWorkoutWeight(line: 1, weight: 100, unit: .lb), ExchangeWorkoutWeight(line: 0, weight: 105, unit: .lb)]
    ])
    func weightsThatDoNotFitAreRefused(_ weights: [ExchangeWorkoutWeight]) throws {
        let plan = try Self.plan()
        #expect(throws: ExchangePacketError.invalidPayload) { try WorkoutPlanExchangePacket(plan: plan, weights: weights) }
        let honest = try WorkoutPlanExchangePacket(plan: plan, weights: [.init(line: 0, weight: 185, unit: .lb)])
        let forged = try Self.rehashed(honest) { $0.weights = weights }
        #expect(throws: ExchangePacketError.invalidPayload) { try WorkoutPlanExchangePacket.decode(forged) }
    }

    @Test func aTrainersPlanCarriesNoWeightsAndKeepsItsText() throws {
        let plan = Self.trainersPlan()
        #expect(throws: ExchangePacketError.invalidPayload) {
            try WorkoutPlanExchangePacket(plan: plan, weights: [.init(line: 0, weight: 185, unit: .lb)])
        }
        let packet = try WorkoutPlanExchangePacket(plan: plan)
        #expect(packet.sharedWorkout == nil, "a trainer's plan keeps the plan review")
        #expect(packet.planWithoutLineWeights == plan)
    }

    // MARK: An earlier build's text

    /// A build before 2026-12-12 sent "@ 185 lb" in the line, which became the friend's own weight.
    @Test func aWeightAnEarlierBuildLeftInTheTextIsTakenOut() throws {
        let packet = try WorkoutPlanExchangePacket(plan: Self.olderBuildPlan("Bench press - 3 x 8 @ 185 lb\n\nPush-up - 2 x 15"))
        let read = try WorkoutPlanExchangePacket.decode(packet.encodedData())
        #expect(read.sharedWorkout?.lines == ["Bench press - 3 x 8", "Push-up - 2 x 15"])
        #expect(!read.includesWeights, "its weight isn't offered as one the sender chose to include")
        #expect(read.planWithoutLineWeights.days[0].sessions[0].conditioning == "Bench press - 3 x 8\nPush-up - 2 x 15")
    }

    @Test func aPlannedWorkoutSendsItsNotesAndNotItsWeights() throws {
        let workout = PlannedWorkout(name: "Pull day", split: .upper, source: .user,
                                     exercises: "Barbell row - 3 x 8 @ 135 lb", notes: "Slow on the way down.", duration: 40)
        let packet = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(from: workout, dayKey: "2026-12-14"))
        #expect(packet.includesNotes)
        #expect(packet.sharedWorkout?.notes == "Slow on the way down.")
        let text = String(decoding: try packet.encodedData(), as: UTF8.self)
        #expect(!text.contains("135"))
    }

    /// Notes that are also the workout's lines go as written; only the lines lose their weights.
    @Test func notesWithNoExercisesGoAsWritten() throws {
        let workout = PlannedWorkout(name: "Legs", split: .lower, source: .user, exercises: "",
                                     notes: "Squat - 5 x 5 @ 225 lb", duration: 40)
        let packet = try WorkoutPlanExchangePacket(plan: ExchangeWorkoutPlanBuilder.oneDayPlan(from: workout, dayKey: "2026-12-14"))
        #expect(packet.includesNotes)
        #expect(packet.sharedWorkout?.notes == "Squat - 5 x 5 @ 225 lb")
        #expect(packet.sharedWorkout?.lines == ["Squat - 5 x 5"])
    }

    // MARK: Lines

    @Test(arguments: [
        ("Squat - 5 x 5 @ 225 lb", "Squat - 5 x 5"),
        ("Squat 5x5 @225", "Squat 5x5"),
        ("Squat - 3 x 8 - 135 lb", "Squat - 3 x 8"),
        ("Bench press - 3 x 8 @ 62,5 kg", "Bench press - 3 x 8"),
        ("Bench press - 3 x 8 @ 135-155 lb", "Bench press - 3 x 8"),
        ("Bench press - 3 x 8 @ 185 lb, 2 min rest", "Bench press - 3 x 8, 2 min rest"),
        ("Bench press - 3 x 8 (did 8 @ 100, 8 @ 95)", "Bench press - 3 x 8"),
        ("Sentadilla - 3 x 8 @ 60 kilos", "Sentadilla - 3 x 8"),
        ("Goblet squat 24kg - 3 x 10", "Goblet squat - 3 x 10"),
        ("135 lb", ""),
        ("Squat 225 5x5", "Squat 5x5"),
        ("Squat 225 x 5 x 3", "Squat 5 x 3"),
        ("Bench press 185x5", "Bench press 5"),
        ("Bench press - 3 x 8 at 225", "Bench press - 3 x 8"),
        ("Bench press - 3 x 8, 225#", "Bench press - 3 x 8"),
        ("Deadlift - 1 x 1 @ 1,050 lb", "Deadlift - 1 x 1")
    ])
    func aWeightIsTakenOutOfALine(_ line: String, _ expected: String) {
        #expect(ExchangeWorkoutLine.withoutWeights(line) == expected)
    }

    /// Numbers that aren't weights stay: a pace, a percentage, an effort, a distance, a rest, a hold.
    @Test(arguments: [
        "Run 10 km @ 5:30", "Squat - 3 x 8 @ 75%", "Bench press - 3 x 8 (RPE 7)", "Bench press - 3 x 8 @ RPE 8",
        "Bench press - 3 x 8 @ 8 RPE", "Row - 3 x 500 m, 2 min rest", "Plank - 3 x 30 s", "Dumbbell lunge - 3 x 10 each side",
        "Run 400 x 4", "Jump rope 100x3", "Row 500 x 4", "Bike - 20 min at 150 bpm", "Squat - 3 x 8 at 75%"
    ])
    func aLineWithoutAWeightIsUnchanged(_ line: String) {
        #expect(ExchangeWorkoutLine.withoutWeights(line) == line)
    }

    @Test func aLineThatWasOnlyAWeightGoesFromTheText() {
        #expect(ExchangeWorkoutLine.withoutWeights(inText: " Squat - 5 x 5 @ 225 lb \n\n135 lb\nPlank - 45 s") == "Squat - 5 x 5\nPlank - 45 s")
    }

    // MARK: Someone else's text

    /// The patterns take time with the square of a line's length, so only a line's start is read.
    @Test func aHugeLineIsCutBeforeItIsRead() throws {
        let line = "@5 a" + String(repeating: " ", count: 200_000) + "b"
        let packet = try WorkoutPlanExchangePacket(plan: Self.olderBuildPlan(line))
        let took = try ContinuousClock().measure { _ = try #require(packet.sharedWorkout) }
        #expect(took < .seconds(1))
        #expect(try #require(packet.sharedWorkout).lines.allSatisfy { $0.count <= ExchangeWorkoutLine.maximumCharacters })
    }

    /// Words past a plan's limits aren't a workout the friend's review opens: the plan review refuses them.
    @Test func wordsPastAPlansLimitsAreNotASharedWorkout() throws {
        let notes = String(repeating: "n", count: CoachPlanLimits.maxTextCharacters + 1)
        #expect(try WorkoutPlanExchangePacket(plan: Self.olderBuildPlan("Squat - 5 x 5", notes: notes)).sharedWorkout == nil)
        var named = Self.olderBuildPlan("Squat - 5 x 5")
        named.days[0].sessions[0].title = String(repeating: "n", count: CoachPlanLimits.maxNameCharacters + 1)
        #expect(try WorkoutPlanExchangePacket(plan: named).sharedWorkout == nil)
    }
}
