import CryptoKit
@testable import Fernlet
@testable import FernletCoachPairing
import FernletDomainModel
import Foundation
import Testing

/// What a check-in holds: each part exactly when it is switched on, looked at in what the coach's app reads out of a real file.
struct CoachCheckInDraftTests {
    private typealias Samples = CheckInDraftSamples

    /// On, `value` is in the file. Off, neither it nor any of `markers` is, and everything else is as before.
    private func check<Value: Equatable>(_ part: CheckIn.Part, _ value: (CheckIn) -> Value?, is expected: Value, markers: [String],
                                         sourceLocation: SourceLocation = #_sourceLocation) throws {
        let facts = try Samples.facts()
        var choices = Samples.choices()
        let on = try Samples.read(facts, choices)
        #expect(value(on.checkIn) == expected, sourceLocation: sourceLocation)
        #expect(on.checkIn.switchedOn == Samples.everything, sourceLocation: sourceLocation)
        for marker in markers { #expect(on.text.contains(marker), "\(marker) is missing", sourceLocation: sourceLocation) }
        choices.switchedOn.remove(part)
        let off = try Samples.read(facts, choices)
        #expect(value(off.checkIn) == nil, sourceLocation: sourceLocation)
        #expect(off.checkIn.switchedOn == Samples.everything.subtracting([part]), sourceLocation: sourceLocation)
        #expect(Set(off.checkIn.sentParts) == Samples.everything.subtracting([part]), sourceLocation: sourceLocation)
        for marker in markers { #expect(!off.text.contains(marker), "\(marker) went along", sourceLocation: sourceLocation) }
    }

    // MARK: Part by part

    @Test("Weight goes only when it is switched on")
    func weight() throws {
        try check(.weight, \.weight, is: try CheckInSamples.measured(.bodyWeight, 164_237, .pound, on: 25), markers: ["164237", "bodyWeight"])
    }

    @Test("Age goes only when it is switched on")
    func age() throws { try check(.age, \.age, is: 47, markers: ["\"age\":47"]) }

    @Test("Injury notes go only when they are switched on")
    func injuryNotes() throws {
        let areas = [CheckIn.InjuryNotes.Area("shoulder", .mild), .init("knee", .severe)]
        try check(.injuryNotes, { $0.injuryNotes.map { Set($0.areas.map { "\($0.area) \($0.severity.rawValue)" } + [$0.note ?? ""]) } },
                  is: Set(areas.map { "\($0.area) \($0.severity.rawValue)" } + ["Marker-tendon"]), markers: ["Marker-tendon", "knee", "shoulder", "severe"])
    }

    @Test("What to avoid goes only when it is switched on")
    func avoid() throws { try check(.avoid, \.avoid, is: CheckIn.Avoid(movements: ["lunge"]), markers: ["lunge", "movements"]) }

    @Test("Workouts go only when they are switched on")
    func workouts() throws {
        try check(.workouts, \.workouts, is: try Samples.facts().workouts, markers: ["Marker-legs", "Marker-press", "Marker-squat", "45000"])
    }

    @Test("Food goes only when it is switched on")
    func food() throws { try check(.food, \.food, is: try Samples.facts().food, markers: ["Marker-porridge", "calories"]) }

    @Test("Measurements go only when they are switched on")
    func measurements() throws {
        let typed = [try CheckInSamples.measured(.waist, 31_577, .inch, on: 25), try CheckInSamples.measured(.upperArm, 13_119, .inch, on: 25)]
        try check(.measurements, \.measurements, is: typed, markers: ["31577", "13119", "upperArm"])
    }

    @Test("Sleep goes only when it is switched on")
    func sleep() throws { try check(.sleep, \.sleep, is: CheckIn.Sleep(minutes: 433, nights: 13), markers: ["\"minutes\":433", "nights"]) }

    @Test("Water goes only when it is switched on")
    func water() throws { try check(.water, \.water, is: try CheckInSamples.amount(56_789, .fluidOunce), markers: ["56789", "fluidOunce"]) }

    @Test("The goal goes only when it is switched on")
    func goal() throws { try check(.goal, \.goal, is: "Marker-goal", markers: ["Marker-goal"]) }

    @Test("The note goes only when it is switched on")
    func note() throws { try check(.note, \.note, is: "Marker-note\nMarker-second", markers: ["Marker-note", "Marker-second"]) }

    // MARK: All of it

    @Test("With everything off only the dates, the name and what is saved from the coach go")
    func nothingOn() throws {
        var choices = Samples.choices()
        choices.switchedOn = []
        let read = try Samples.read(try Samples.facts(), choices)
        var bare = CheckIn(made: 1_798_000_000, since: try Samples.day(0), until: try Samples.day(13), name: "Marker-alex")
        (bare.savedPlans, bare.savedVideos) = ([HandOverSamples.id(2)], [HandOverSamples.id(3)])
        #expect(read.checkIn == bare && read.checkIn.sentParts.isEmpty)
        let fields = try #require(try JSONSerialization.jsonObject(with: Data(read.text.utf8)) as? [String: Any])
        #expect(Set(fields.keys) == ["made", "since", "until", "name", "switchedOn", "savedPlans", "savedVideos"])
        #expect(read.text.components(separatedBy: "Marker-").count == 2, "only the name")
    }

    @Test("Photos can't be switched on")
    func photos() throws {
        #expect(!CoachCheckInChoices.onAtFirst.contains(.photos) && !CoachCheckInChoices(last: [.photos, .sleep]).switchedOn.contains(.photos))
        var choices = Samples.choices()
        choices.switchedOn.insert(.photos)
        let read = try Samples.read(try Samples.facts(), choices)
        #expect(read.checkIn.switchedOn == Samples.everything && !read.text.contains("photos"))
    }

    @Test("A part with nothing behind it had no switch to see, so the bytes don't name it either")
    func nothingBehind() throws {
        var facts = try Samples.facts()
        (facts.workouts, facts.food, facts.sleep, facts.water) = ([], [], nil, nil)
        let read = try Samples.read(facts, Samples.choices())
        #expect(read.checkIn.workouts == nil && read.checkIn.food == nil && read.checkIn.switchedOn == Set(read.checkIn.sentParts))
        for part in ["workouts", "food", "sleep", "water"] { #expect(!read.text.contains("\"\(part)\""), "\(part) was named") }
    }

    @Test("Each injury area and the note go only when they are picked")
    func picked() throws {
        let facts = try Samples.facts()
        var choices = Samples.choices()
        (choices.pickedAreas, choices.picksInjuryNote) = ([.knee], false)
        #expect(choices.pickedCount == 1)
        var read = try Samples.read(facts, choices)
        #expect(read.checkIn.injuryNotes == .init(areas: [.init("knee", .severe)]) && !read.text.contains("shoulder") && !read.text.contains("Marker-tendon"))
        (choices.pickedAreas, choices.picksInjuryNote) = ([], true)
        read = try Samples.read(facts, choices)
        #expect(read.checkIn.injuryNotes == .init(note: "Marker-tendon") && !read.text.contains("knee"))
        choices.picksInjuryNote = false
        read = try Samples.read(facts, choices)
        #expect(read.checkIn.injuryNotes == nil && !read.checkIn.switchedOn.contains(.injuryNotes) && choices.pickedCount == 0)
        // An area that was picked and isn't set any more.
        choices.pickedAreas = [.neck]
        #expect(try Samples.read(facts, choices).checkIn.injuryNotes == nil)
    }

    @Test("Age, injury notes and what to avoid start off, and the last two are never remembered")
    func defaults() {
        let first = CoachCheckInChoices()
        #expect(first.switchedOn == [.workouts, .food, .sleep, .water, .weight, .measurements, .goal, .note])
        #expect(first.pickedAreas.isEmpty && !first.picksInjuryNote && first.waist.isEmpty && first.upperArm.isEmpty && first.note.isEmpty)
        #expect(CoachCheckInChoices(last: Set(CheckIn.Part.allCases)).switchedOn == Samples.everything.subtracting([.injuryNotes, .avoid]))
        #expect(CoachCheckInChoices(last: []).switchedOn.isEmpty)
        #expect(Samples.choices().toRemember == Samples.everything.subtracting([.injuryNotes, .avoid]))
    }

    // MARK: What is too long

    @Test("Two hundred meals fit, and with one more the oldest whole day stays out and is named")
    func mostMeals() throws {
        var facts = try Samples.facts()
        facts.food = try (0..<10).map { try Samples.foodDay($0, meals: 20) }
        var draft = CoachCheckInDraft(facts, Samples.choices(), now: Samples.now)
        #expect(try Samples.read(draft).checkIn.food == facts.food && draft.foodDaysLeftOut.isEmpty)
        facts.food[9] = try Samples.foodDay(9, meals: 21)
        draft = CoachCheckInDraft(facts, Samples.choices(), now: Samples.now)
        #expect(try Samples.read(draft).checkIn.food == Array(facts.food.dropFirst()))
        #expect(draft.foodDaysLeftOut == [try Samples.day(0)])
        // Food that is switched off isn't left out: nobody asked for it.
        var choices = Samples.choices()
        choices.switchedOn.remove(.food)
        #expect(CoachCheckInDraft(facts, choices, now: Samples.now).foodDaysLeftOut.isEmpty)
    }

    @Test("Of more than fourteen days the newest go, and the others are named, oldest first")
    func mostDays() throws {
        var facts = try Samples.facts()
        facts.food = try [3, 0, 15, 7, 1, 2, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14].map { try Samples.foodDay($0, meals: 1) }
        let draft = CoachCheckInDraft(facts, Samples.choices(), now: Samples.now)
        #expect(try Samples.read(draft).checkIn.food?.map(\.day) == (2...15).map { try Samples.day($0) })
        #expect(draft.foodDaysLeftOut == [try Samples.day(0), try Samples.day(1)])
    }

    /// So many workouts that they alone are nearly, or more than, what a document holds.
    private func longFacts(nameLength: Int) throws -> CoachCheckInFacts {
        var facts = try Samples.facts()
        let exercises = Array(repeating: CheckIn.Exercise(name: String(repeating: "x", count: nameLength)), count: CheckInLimits.exercises), day = try Samples.day(2)
        facts.workouts = (0..<CheckInLimits.workouts).map { _ in .init(id: UUID(), day: day, title: "Long", exercises: exercises) }
        facts.food = try (0..<14).map { try Samples.foodDay($0, meals: 14, name: String(repeating: "y", count: CheckInLimits.nameLength)) }
        return facts
    }

    @Test("When all of it is too much, as many of the oldest food days stay out as it takes and no more")
    func fitted() throws {
        let facts = try longFacts(nameLength: 80), draft = CoachCheckInDraft(facts, Samples.choices(), now: Samples.now)
        #expect(draft.checkIn.isGood && draft.checkIn.document() == nil && draft.foodDaysLeftOut.isEmpty)
        let fitted = try #require(draft.fitted()), read = try Samples.read(fitted), left = fitted.foodDaysLeftOut
        #expect((1..<14).contains(left.count) && left == facts.food.prefix(left.count).map(\.day))
        #expect(read.checkIn.food == Array(facts.food.dropFirst(left.count)) && read.checkIn.workouts == draft.checkIn.workouts)
        var oneMore = fitted.checkIn
        oneMore.food = Array(facts.food.dropFirst(left.count - 1))
        #expect(oneMore.isGood && oneMore.document() == nil, "one day less would have been enough")
        // What fits is left alone, and what never fits isn't cut in secret.
        let small = CoachCheckInDraft(try Samples.facts(), Samples.choices(), now: Samples.now)
        #expect(small.fitted() == small)
        #expect(CoachCheckInDraft(try longFacts(nameLength: 120), Samples.choices(), now: Samples.now).fitted() == nil)
    }

    // MARK: Odd characters

    @Test("No odd character makes it unsendable", arguments: [
        "Leg\u{0}day\u{7}", "\u{202E}Leg day\u{2066}", "Leg\r\nday", "Leg\u{2028}day\u{2029}", "Leg\u{200B}day", "Leg\tday  ", String(repeating: "Leg day ", count: 5_000),
        String(repeating: "👨‍👩‍👧‍👦", count: 600), "\u{E000}Leg",
    ])
    func oddCharacters(_ text: String) throws {
        var facts = try Samples.facts(), choices = Samples.choices()
        (facts.name, facts.goal, facts.injuryNote, choices.note) = (text, text, text, text)
        let draft = CoachCheckInDraft(facts, choices, now: Samples.now), read = try Samples.read(try #require(draft.fitted()))
        #expect(read.checkIn.name != nil && read.checkIn.goal != nil && read.checkIn.note != nil && read.checkIn.injuryNotes?.note != nil)
        let line = try #require(CoachCheckInText.line(text))
        #expect(PlainText.isGood(line, most: CheckInLimits.nameLength) && line.contains("L") || line.contains("👨‍👩‍👧‍👦"))
    }

    @Test("Text with nothing to see is left out, and the rest goes", arguments: ["", "   ", "\n\t\n", "\u{200B}\u{200D}", "\u{202E}", "\u{0}", "\u{2800}", "\u{301}"])
    func nothingToSee(_ text: String) throws {
        var facts = try Samples.facts(), choices = Samples.choices()
        (facts.name, facts.goal, facts.injuryNote, choices.note) = (text, text, text, text)
        choices.pickedAreas = []
        let read = try Samples.read(facts, choices)
        #expect(read.checkIn.name == nil && read.checkIn.goal == nil && read.checkIn.note == nil && read.checkIn.injuryNotes == nil)
        #expect(read.checkIn.workouts == facts.workouts && CoachCheckInText.line(text) == nil && CoachCheckInText.lines(text) == nil)
    }

    @Test("One letter under thousands of accents is left out, and the rest goes")
    func accents() throws {
        var facts = try Samples.facts()
        facts.goal = "L" + String(repeating: "\u{301}", count: 20_000)
        let read = try Samples.read(facts, Samples.choices())
        #expect(read.checkIn.goal == nil && read.checkIn.workouts == facts.workouts)
    }

    @Test("Text is cut to what fits, and a note keeps its lines")
    func cut() throws {
        let long = String(repeating: "a", count: 3_000)
        #expect(CoachCheckInText.line(long)?.count == CheckInLimits.nameLength && CoachCheckInText.lines(long)?.count == CheckInLimits.noteLength)
        #expect(CoachCheckInText.lines(" One\r\nTwo\u{2028}Three\tfour \n") == "One\nTwo\nThree four")
        #expect(CoachCheckInText.line("One\r\nTwo\tthree") == "One Two three")
        #expect(CoachCheckInText.line("Crème brûlée 焼き鳥 🍗") == "Crème brûlée 焼き鳥 🍗")
    }
}
