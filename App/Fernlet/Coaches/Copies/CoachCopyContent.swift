import FernletCoachPairing
import Foundation

/// What the page of a coach's copy shows, in its order.
struct CoachCopyContent {
    /// A clip that is here, and what VoiceOver calls it.
    struct Clip: Identifiable {
        let entry: CoachKeptFile
        let label: String
        var id: UUID { entry.id }
    }

    /// What to work on in one exercise.
    struct Advice: Identifiable {
        /// Its place in the copy.
        let id: Int
        let exercise: String
        let text: String
        /// A clip of it, for a small picture.
        let clip: CoachKeptFile?
    }

    /// A measurement's name and value.
    struct Measurement: Identifiable {
        let id: Int
        let name: String
        let value: String
    }

    let clips: [Clip]
    let film: String
    let advice: [Advice]
    let measurements: [Measurement]

    /// - Parameter unreadable: Clips the phone can't open, which aren't shown.
    init(_ copy: CoachKeptCopy, unreadable: Set<CoachKeptFile> = []) {
        let here = copy.clips.filter { !unreadable.contains($0.value) }
        let exercises = copy.document.exercises.map { exercise in
            (words: CoachVideoExercise(stored: exercise.name, coachName: nil), workOn: exercise.workOn, clips: exercise.clips.filter { here[$0.id] != nil })
        }
        clips = exercises.flatMap { exercise in
            exercise.clips.enumerated().compactMap { place, clip in
                here[clip.id].map { Clip(entry: $0, label: CoachMeetCopy.clip(of: exercise.words.name, place + 1, of: exercise.clips.count)) }
            }
        }
        let film = CoachMeetCopy.onFilm(clips.count)
        let fromSides = exercises.first { Set($0.clips.map(\.angle)).count > 1 }
        self.film = fromSides.map { CoachMeetCopy.onFilm(film, $0.words.nameInSentence, sides: Set($0.clips.map(\.angle)).count) } ?? film
        advice = exercises.enumerated().compactMap { place, exercise in
            guard let text = exercise.workOn, !text.isEmpty else { return nil }
            return Advice(id: place, exercise: exercise.words.name, text: text, clip: exercise.clips.first.flatMap { here[$0.id] })
        }
        measurements = copy.document.measurements.enumerated().map { Measurement(id: $0, name: $1.what.shownName, value: $1.amount.shown) }
    }

    /// "3 clips, 2 things to work on", or how many measurements when there is neither. Nil for a copy with nothing in it.
    static func counts(of copy: CoachKeptCopy) -> String? {
        let things = copy.document.exercises.filter { $0.workOn?.isEmpty == false }.count, measured = copy.document.measurements.count
        var parts: [String] = []
        if !copy.clips.isEmpty { parts.append(CoachMeetCopy.clips(copy.clips.count)) }
        if things > 0 { parts.append(CoachMeetCopy.thingsToWorkOn(things)) }
        if parts.isEmpty, measured > 0 { parts.append(CoachMeetCopy.measurements(measured)) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

extension Measured.What {
    /// What the page calls it.
    var shownName: String {
        switch self {
        case .bodyWeight: String(localized: "coachCopy.measure.bodyWeight", defaultValue: "Body weight", comment: "A measurement in a coach's copy")
        case .waist: String(localized: "coachCopy.measure.waist", defaultValue: "Waist", comment: "A measurement in a coach's copy")
        case .hips: String(localized: "coachCopy.measure.hips", defaultValue: "Hips", comment: "A measurement in a coach's copy")
        case .upperArm: String(localized: "coachCopy.measure.upperArm", defaultValue: "Upper arm", comment: "A measurement in a coach's copy")
        case .sitAndReach: String(localized: "coachCopy.measure.sitAndReach", defaultValue: "Sit and reach", comment: "A measurement in a coach's copy: how far somebody reaches past their feet, sitting")
        case .plank: String(localized: "coachCopy.measure.plank", defaultValue: "Plank", comment: "A measurement in a coach's copy: how long somebody held a plank")
        case .pushUps: String(localized: "coachCopy.measure.pushUps", defaultValue: "Push-ups in a minute", comment: "A measurement in a coach's copy")
        }
    }
}

extension Amount {
    /// "167 lb", "1:10" or "22", in the unit it was written down in.
    var shown: String {
        let number = Double(thousandths) / 1_000
        return switch unit {
        case .pound: Self.words(number, UnitMass.pounds)
        case .kilogram: Self.words(number, UnitMass.kilograms)
        case .inch: Self.words(number, UnitLength.inches)
        case .centimeter: Self.words(number, UnitLength.centimeters)
        case .fluidOunce: Self.words(number, UnitVolume.fluidOunces)
        case .milliliter: Self.words(number, UnitVolume.milliliters)
        case .meter: Self.words(number, UnitLength.meters)
        case .kilometer: Self.words(number, UnitLength.kilometers)
        case .mile: Self.words(number, UnitLength.miles)
        case .second: Duration.milliseconds(thousandths).formatted(.time(pattern: .minuteSecond))
        case .count: number.formatted()
        }
    }

    /// Never converted: a coach's pounds stay pounds on a phone that counts in kilograms.
    private static func words<Kind: Dimension>(_ number: Double, _ unit: Kind) -> String {
        Measurement(value: number, unit: unit).formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number))
    }
}
