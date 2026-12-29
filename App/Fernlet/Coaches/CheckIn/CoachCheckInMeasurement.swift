import FernletCoachPairing
import FernletDomainModel
import Foundation

/// The two measurements the person can type, and the gentle look at whether a number can be right.
nonisolated enum CoachCheckInMeasurement: String, CaseIterable, Sendable {
    case waist, upperArm

    /// What a typed text turned out to be.
    enum Reading: Equatable, Sendable {
        case empty
        case good(Amount)
        /// It can't be right. `guess`: the same digits with the point one place further left, when that can be.
        case tooBig(typed: Double, guess: Double?)
        case tooSmall(typed: Double)
        case notANumber
    }

    var what: Measured.What { self == .waist ? .waist : .upperArm }

    /// Wide on purpose: it catches a missing point, never a body.
    private var inches: ClosedRange<Double> { self == .waist ? 12...120 : 4...40 }

    /// Reads `text`, typed in inches or centimeters.
    func read(_ text: String, inInches: Bool) -> Reading {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .empty }
        guard let typed = LocaleTolerantNumber.double(from: text), typed.isFinite, typed >= 0 else { return .notANumber }
        let factor = inInches ? 1 : Self.centimetersPerInch
        let range = inches.lowerBound * factor...inches.upperBound * factor
        if typed > range.upperBound {
            let guess = typed / 10
            return .tooBig(typed: typed, guess: range.contains(guess) ? guess : nil)
        }
        guard typed >= range.lowerBound else { return .tooSmall(typed: typed) }
        return Amount(thousandths: Int((typed * 1_000).rounded()), unit: inInches ? .inch : .centimeter).map(Reading.good) ?? .notANumber
    }

    private static let centimetersPerInch = 2.54
}

extension CoachCheckInChoices {
    nonisolated func text(of measurement: CoachCheckInMeasurement) -> String { measurement == .waist ? waist : upperArm }

    /// Whether every measurement is empty or can be right. The look-over doesn't open before, unless measurements are switched off.
    nonisolated func areMeasurementsGood(inInches: Bool) -> Bool {
        guard switchedOn.contains(.measurements) else { return true }
        return CoachCheckInMeasurement.allCases.allSatisfy {
            switch $0.read(text(of: $0), inInches: inInches) {
            case .empty, .good: true
            case .tooBig, .tooSmall, .notANumber: false
            }
        }
    }
}
