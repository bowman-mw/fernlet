import FernletCoachPairing
import FernletUI
import Foundation

/// What is said about a typed measurement that can't be right.
extension CoachCheckInCopy {
    /// Nil when there is nothing to say.
    static func problem(_ reading: CoachCheckInMeasurement.Reading, of measurement: CoachCheckInMeasurement, inInches: Bool) -> String? {
        switch reading {
        case .empty, .good: nil
        case .tooBig(let typed, let guess?): tooBig(measured(typed, inInches), guess.formatted(), isWaist: measurement == .waist)
        case .tooBig(let typed, nil): tooBig(measured(typed, inInches), isWaist: measurement == .waist)
        case .tooSmall(let typed): tooSmall(measured(typed, inInches), isWaist: measurement == .waist)
        case .notANumber: String(localized: "coachCheckIn.measure.notANumber", defaultValue: "That isn’t a number.", comment: "Under the box for a waist or an upper arm")
        }
    }

    static func unit(inInches: Bool) -> String { inInches ? UnitLength.inches.symbol : UnitLength.centimeters.symbol }

    private static func measured(_ number: Double, _ inInches: Bool) -> String {
        Measurement(value: number, unit: inInches ? UnitLength.inches : .centimeters)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...3))))
    }

    private static func tooBig(_ typed: String, _ guess: String, isWaist: Bool) -> String {
        if isWaist {
            return String(localized: "coachCheckIn.measure.waist.guess", defaultValue: "\(typed) is too big for a waist. Did you mean \(guess)?",
                          comment: "Under the box for a waist. Arguments: what was typed with its unit, '332 in', and what it may have been, '33.2'.")
        }
        return String(localized: "coachCheckIn.measure.arm.guess", defaultValue: "\(typed) is too big for an upper arm. Did you mean \(guess)?",
                      comment: "Under the box for an upper arm. Arguments: what was typed with its unit, '126 in', and what it may have been, '12.6'.")
    }

    private static func tooBig(_ typed: String, isWaist: Bool) -> String {
        if isWaist {
            return String(localized: "coachCheckIn.measure.waist.big", defaultValue: "\(typed) is too big for a waist.",
                          comment: "Under the box for a waist. Argument: what was typed with its unit, '5000 in'.")
        }
        return String(localized: "coachCheckIn.measure.arm.big", defaultValue: "\(typed) is too big for an upper arm.",
                      comment: "Under the box for an upper arm. Argument: what was typed with its unit, '5000 in'.")
    }

    private static func tooSmall(_ typed: String, isWaist: Bool) -> String {
        if isWaist {
            return String(localized: "coachCheckIn.measure.waist.small", defaultValue: "\(typed) is too small for a waist.",
                          comment: "Under the box for a waist. Argument: what was typed with its unit, '3 in'.")
        }
        return String(localized: "coachCheckIn.measure.arm.small", defaultValue: "\(typed) is too small for an upper arm.",
                      comment: "Under the box for an upper arm. Argument: what was typed with its unit, '1 in'.")
    }
}
