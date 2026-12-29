import CryptoKit
@testable import Fernlet
@testable import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing

/// What the coach book remembers of check-ins: with its coach through a new pairing, and gone with them.
@MainActor
@Suite(.serialized, .coachMeetingOn) struct CoachBookCheckInsTests {
    private typealias Bench = CoachBookBench
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    /// A coach whose id is known, with a check-in and a finished workout remembered.
    private func remembered() throws -> (Bench, CoachRecord) {
        let bench = Bench(), sam = try bench.pair("Sam")
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: sam.id)
        try bench.book.noteReadFirst(for: sam.id)
        try note(1, in: bench, for: sam)
        bench.book.noteDone(planned())
        return (bench, sam)
    }

    private func note(_ number: Int, in bench: Bench, for coach: CoachRecord, id: UUID = UUID(), switches: Set<CheckIn.Part> = [.sleep, .age]) throws {
        var checkIn = CheckIn(made: number, since: try CheckInSamples.day(1), until: try CheckInSamples.day(20), switchedOn: [.sleep, .age, .goal])
        (checkIn.sleep, checkIn.age) = (.init(minutes: 433, nights: 13), 47)
        try bench.book.noteSent(checkIn, id: id, at: now.addingTimeInterval(Double(number)), switches: switches, to: coach.id)
    }

    private func planned(id: UUID = UUID()) -> PlannedWorkout {
        PlannedWorkout(id: id, name: "Legs", split: .lower, source: .coach, exercises: "Leg press - 3 x 10", notes: "", duration: nil,
                       coach: PlannedWorkoutCoach(id: HandOverSamples.id(1), insteadOf: ["Leg press": "Goblet squat"]))
    }

    @Test("It is kept in the coach's record, through a relaunch, with kinds and no values")
    func kept() throws {
        let (bench, sam) = try remembered(), before = try bench.book.checkIns(for: sam.id)
        #expect(before.hasReadFirst && before.sent.map(\.parts) == [["age", "sleep"]] && before.lastSwitches == [.age, .sleep])
        #expect(before.done.map(\.insteadOf) == [["Leg press": "Goblet squat"]] && before.done.first?.plan == nil)
        bench.relaunch()
        #expect(try bench.book.checkIns(for: sam.id) == before)
        #expect(try !String(contentsOf: bench.fileURL, encoding: .utf8).contains("minutes"))
    }

    @Test("The same check-in counts once")
    func once() throws {
        let bench = Bench(), sam = try bench.pair("Sam"), id = UUID()
        try note(1, in: bench, for: sam, id: id)
        try note(2, in: bench, for: sam, id: id, switches: [])
        let memory = try bench.book.checkIns(for: sam.id)
        #expect(memory.sent.map(\.at) == [now.addingTimeInterval(1)] && memory.lastSwitches == [.age, .sleep])
    }

    @Test("Paired again, under a new key or the same one, the coach keeps it")
    func pairedAgain() throws {
        let (bench, sam) = try remembered(), before = try bench.book.checkIns(for: sam.id), again = try bench.pair("Sam")
        try bench.book.replace(with: try bench.book.takeOut(again.id), standing: try HandOverSamples.standing(coach: 1, edition: 2))
        #expect(try bench.book.records().map(\.id) == [again.id] && bench.book.checkIns(for: again.id) == before)
        let other = Bench(), coach = try Bench.coach("Riley"), riley = try other.book.pair(coach, key: .init())
        try note(1, in: other, for: riley)
        try other.book.pair(coach, key: .init())
        #expect(try other.book.checkIns(for: riley.id).sent.count == 1)
    }

    @Test("It goes with the coach, and nobody else's does")
    func removed() throws {
        let (bench, sam) = try remembered(), riley = try bench.pair("Riley")
        try note(2, in: bench, for: riley)
        try bench.book.remove(sam.id)
        #expect(throws: CoachBookProblem.unknownCoach) { try bench.book.checkIns(for: sam.id) }
        #expect(try bench.book.checkIns(for: riley.id).sent.count == 1)
        #expect(try !String(contentsOf: bench.fileURL, encoding: .utf8).contains("Goblet"))
    }

    @Test("Deleting everything takes it too")
    func reset() throws {
        let (bench, sam) = try remembered()
        try bench.book.reset()
        #expect(!FileManager.default.fileExists(atPath: bench.fileURL.path))
        #expect(throws: CoachBookProblem.unknownCoach) { try bench.book.checkIns(for: sam.id) }
        #expect(try bench.pair("Sam").checkIns == nil)
    }

    @Test("A file from before check-ins still reads, and words of a later version are passed over")
    func oldFile() throws {
        let bench = Bench(), sam = try bench.pair("Sam")
        #expect(try !String(contentsOf: bench.fileURL, encoding: .utf8).contains("checkIns"), "nothing is written before the first")
        bench.relaunch()
        #expect(try bench.book.records().map(\.id) == [sam.id] && bench.book.checkIns(for: sam.id) == CoachCheckInMemory())
        #expect(try bench.book.checkIns(for: sam.id).lastSwitches == nil)
        var memory = CoachCheckInMemory()
        memory.switches = ["sleep", "a later word"]
        #expect(memory.lastSwitches == [.sleep])
    }

    @Test("Two hundred of each are kept, the newest first")
    func most() throws {
        let bench = Bench(), sam = try bench.pair("Sam")
        try bench.book.keep(HandOverSamples.standing(coach: 1), for: sam.id)
        let workouts = (0..<203).map { _ in UUID() }
        for (number, workout) in workouts.enumerated() {
            try note(number, in: bench, for: sam)
            bench.book.noteDone(planned(id: workout))
        }
        let memory = try bench.book.checkIns(for: sam.id)
        #expect(memory.sent.map(\.at) == (3..<203).reversed().map { now.addingTimeInterval(Double($0)) })
        #expect(memory.done.map(\.workout) == workouts.dropFirst(3).reversed())
        // The same workout again moves to the front and is there once.
        bench.book.noteDone(planned(id: workouts[50]))
        let after = try bench.book.checkIns(for: sam.id).done.map(\.workout)
        #expect(after.first == workouts[50] && after.count == 200 && Set(after).count == 200)
    }
}
