import CryptoKit
@testable import Fernlet
@testable import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing

/// Made-up facts for a check-in, each with a word or a number of its own that is nowhere else, and the way through a real file and back.
enum CheckInDraftSamples {
    /// Everything that can be switched on.
    static let everything = Set(CheckIn.Part.allCases).subtracting([.photos])
    static let now = Date(timeIntervalSince1970: 1_798_000_000)

    /// The day `number` days after December 12.
    static func day(_ number: Int) throws -> CalendarDay { try CheckInSamples.day(12 + number) }

    /// Every field there is.
    static func facts() throws -> CoachCheckInFacts {
        var facts = CoachCheckInFacts(since: try day(0), until: try day(13), dayCount: 14, name: "Marker-alex")
        facts.workouts = [.init(id: HandOverSamples.id(1), day: try day(2), title: "Marker-legs", plan: HandOverSamples.id(2), planDay: 0, minutes: 48,
                                exercises: [.init(name: "Marker-press", insteadOf: "Marker-squat", sets: [.init(reps: 10, weight: try CheckInSamples.amount(45_000, .pound))])])]
        facts.food = [try foodDay(1, meals: 1, name: "Marker-porridge")]
        (facts.sleep, facts.water, facts.waterDays) = (.init(minutes: 433, nights: 13), try CheckInSamples.amount(56_789, .fluidOunce), 9)
        facts.weight = try CheckInSamples.measured(.bodyWeight, 164_237, .pound, on: 25)
        (facts.age, facts.goal) = (47, "Marker-goal")
        facts.movements = [.lunge]
        facts.areas = [.init(area: .knee, severity: .severe), .init(area: .shoulder, severity: .mild)]
        facts.injuryNote = "Marker-tendon"
        (facts.savedPlans, facts.savedVideos) = ([HandOverSamples.id(2)], [HandOverSamples.id(3)])
        return facts
    }

    static func foodDay(_ number: Int, meals: Int, name: String = "Soup") throws -> CheckIn.FoodDay {
        .init(day: try day(number), meals: Array(repeating: .init(name, time: .lunch, calories: 320, protein: 12, carbs: 54, fat: 6), count: meals))
    }

    /// Everything on, picked and typed.
    static func choices() -> CoachCheckInChoices {
        var choices = CoachCheckInChoices()
        (choices.switchedOn, choices.pickedAreas, choices.picksInjuryNote) = (everything, [.knee, .shoulder], true)
        (choices.waist, choices.upperArm, choices.note) = ("31.577", "13.119", "Marker-note\nMarker-second")
        return choices
    }

    /// A check-in after it went through a file, as the coach's app reads it.
    struct Read {
        let checkIn: CheckIn
        /// Its document.
        let text: String

        init(_ checkIn: CheckIn) throws {
            self.checkIn = checkIn
            text = String(decoding: try #require(checkIn.document()), as: UTF8.self)
        }
    }

    /// Locks it with made-up keys, and opens the file.
    static func read(_ draft: CoachCheckInDraft) throws -> Read {
        let phone = Curve25519.Signing.PrivateKey(), coach = try CheckInSamples.receivingKey(1), id = UUID()
        let opened = try CheckInFile.open(try draft.locked(id: id, signedBy: PhoneLastingKey(phone), for: coach.publicHalf), with: [coach])
        #expect(opened.id == id && opened.sender == phone.publicKey.rawRepresentation && opened.checkIn == draft.checkIn)
        return try Read(opened.checkIn)
    }

    static func read(_ facts: CoachCheckInFacts, _ choices: CoachCheckInChoices) throws -> Read { try read(CoachCheckInDraft(facts, choices, now: now)) }
}
