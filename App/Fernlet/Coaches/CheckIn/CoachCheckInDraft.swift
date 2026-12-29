import CryptoKit
import FernletCoachPairing
import FernletDomainModel
import FernletFoundation
import Foundation

/// A check-in as it would go, for the look-over and then for the file: what the pages show is read from ``checkIn``, never from the facts again.
nonisolated struct CoachCheckInDraft: Equatable, Sendable, CoachUnprinted {
    let checkIn: CheckIn
    /// The days whose food log stays out because all of it is too long, oldest first.
    let foodDaysLeftOut: [CalendarDay]
    /// The ids of the workouts another app saved to Apple Health, to mark on the phone. Not part of the check-in.
    let healthWorkouts: Set<UUID>

    /// The one place a check-in is put together. A part that is switched off isn't looked at.
    init(_ facts: CoachCheckInFacts, _ choices: CoachCheckInChoices, now: Date) {
        let on = choices.switchedOn.subtracting([.photos])
        var made = CheckIn(made: Int(now.timeIntervalSince1970), since: facts.since, until: facts.until,
                           name: facts.name.flatMap { CoachCheckInText.line($0) }, switchedOn: on)
        if on.contains(.weight) { made.weight = facts.weight }
        if on.contains(.age) { made.age = facts.age }
        if on.contains(.injuryNotes) { made.injuryNotes = Self.injuryNotes(facts, choices) }
        if on.contains(.avoid), !facts.movements.isEmpty { made.avoid = CheckIn.Avoid(movements: facts.movements.map(\.rawValue)) }
        if on.contains(.workouts), !facts.workouts.isEmpty { made.workouts = Array(facts.workouts.suffix(CheckInLimits.workouts)) }
        if on.contains(.measurements) { made.measurements = Self.measurements(facts, choices) }
        if on.contains(.sleep) { made.sleep = facts.sleep }
        if on.contains(.water) { made.water = facts.water }
        if on.contains(.goal) { made.goal = facts.goal.flatMap { CoachCheckInText.line($0, most: CheckInLimits.goalLength) } }
        if on.contains(.note) { made.note = CoachCheckInText.lines(choices.note) }
        made.savedPlans = Array(facts.savedPlans.prefix(CheckInLimits.ids))
        made.savedVideos = Array(facts.savedVideos.prefix(CheckInLimits.ids))
        var leftOut: [CalendarDay] = []
        if on.contains(.food), !facts.food.isEmpty {
            let fits = Self.fitting(facts.food)
            (made.food, leftOut) = (fits.days, fits.leftOut)
        }
        // A part with nothing behind it had no switch on the page, so the coach isn't told of it either.
        made.switchedOn = Set(made.sentParts)
        (checkIn, foodDaysLeftOut, healthWorkouts) = (made, leftOut, facts.healthWorkouts)
    }

    private init(_ checkIn: CheckIn, leftOut: [CalendarDay], healthWorkouts: Set<UUID>) {
        (self.checkIn, foodDaysLeftOut, self.healthWorkouts) = (checkIn, leftOut, healthWorkouts)
    }

    /// The same without the oldest day of the food log. Nil when there is none to leave out.
    private var withoutOldestFoodDay: CoachCheckInDraft? {
        guard var days = checkIn.food?.sorted(by: { $0.day < $1.day }), !days.isEmpty else { return nil }
        var shorter = checkIn
        let oldest = days.removeFirst()
        shorter.food = days
        return CoachCheckInDraft(shorter, leftOut: foodDaysLeftOut + [oldest.day], healthWorkouts: healthWorkouts)
    }

    /// Whole days only, the newest first, until the next one is too much.
    private static func fitting(_ food: [CheckIn.FoodDay]) -> (days: [CheckIn.FoodDay], leftOut: [CalendarDay]) {
        var kept: [CheckIn.FoodDay] = [], count = 0
        let newestFirst = food.sorted { $0.day > $1.day }
        for day in newestFirst.prefix(CheckInLimits.foodDays) {
            guard count + day.meals.count <= CheckInLimits.meals else { break }
            kept.append(day)
            count += day.meals.count
        }
        return (kept.reversed(), newestFirst.dropFirst(kept.count).map(\.day).reversed())
    }

    private static func injuryNotes(_ facts: CoachCheckInFacts, _ choices: CoachCheckInChoices) -> CheckIn.InjuryNotes? {
        let areas = facts.areas.filter { choices.pickedAreas.contains($0.area) }.map {
            CheckIn.InjuryNotes.Area($0.area.rawValue, $0.severity == .severe ? .severe : .mild)
        }
        let note = choices.picksInjuryNote ? facts.injuryNote.flatMap { CoachCheckInText.lines($0) } : nil
        return areas.isEmpty && note == nil ? nil : CheckIn.InjuryNotes(areas: areas, note: note)
    }

    private static func measurements(_ facts: CoachCheckInFacts, _ choices: CoachCheckInChoices) -> [Measured]? {
        let typed = CoachCheckInMeasurement.allCases.compactMap { one -> Measured? in
            guard case .good(let amount) = one.read(choices.text(of: one), inInches: facts.usesImperial) else { return nil }
            return Measured(one.what, amount, on: facts.until)
        }
        return typed.isEmpty ? nil : typed
    }

    /// The same, without as many of the oldest days of its food log as it takes to fit. What the person looks over is this one: nothing is left
    /// out behind their back later. Nil when it can't be sent at all.
    ///
    /// The shared rules measure a document only while they make a file, so one is made here for keys that nobody keeps.
    func fitted() -> CoachCheckInDraft? {
        let nobody: ReceivingPrivateKey
        do { nobody = ReceivingPrivateKey(try XWingMLKEM768X25519.PrivateKey()) } catch { return nil }
        var draft = self
        for _ in 0...CheckInLimits.foodDays {
            do throws(CheckInFile.NotMade) {
                _ = try draft.locked(id: UUID(), signedBy: PhoneLastingKey(Curve25519.Signing.PrivateKey()), for: nobody.publicHalf)
                return draft
            } catch .tooLarge {
                guard let shorter = draft.withoutOldestFoodDay else { return nil }
                draft = shorter
            } catch { return nil }
        }
        return nil
    }

    /// Locks it for the coach.
    func locked(id: UUID, signedBy key: PhoneLastingKey, for receivingKey: ReceivingKey) throws(CheckInFile.NotMade) -> Data {
        try CheckInFile.make(checkIn, id: id, signedBy: key, for: receivingKey)
    }
}

/// Makes a text of the person's fit what a check-in takes, so that one odd character never stops all of it.
nonisolated enum CoachCheckInText {
    /// One line. Nil when nothing is left to see.
    static func line(_ text: String, most: Int = CheckInLimits.nameLength) -> String? { clean(text, most: most, keepsLines: false) }

    /// A note, with its line breaks. Nil when nothing is left to see.
    static func lines(_ text: String) -> String? { clean(text, most: CheckInLimits.noteLength, keepsLines: true) }

    private static func clean(_ text: String, most: Int, keepsLines: Bool) -> String? {
        var plain = String.UnicodeScalarView()
        for scalar in text.replacingOccurrences(of: "\r\n", with: "\n").unicodeScalars.prefix(8 * most) {
            let isOdd = [.control, .lineSeparator, .paragraphSeparator].contains(scalar.properties.generalCategory)
            if scalar.properties.isBidiControl { continue }
            plain.append(isOdd ? (keepsLines && scalar != "\t" ? "\n" : " ") : scalar)
        }
        var short = String(String(plain).trimmingCharacters(in: .whitespacesAndNewlines).prefix(most))
        for _ in 0..<most where short.utf8.count > 4 * most { short.removeLast() }
        // The same rule as for a name on the coach's list: something in it has to be seen.
        let seen = String(short.unicodeScalars.filter { !$0.properties.isWhitespace }.prefix(20))
        return ShownName(seen) == nil ? nil : short
    }
}
