@testable import Fernlet
import FernletCoachPairing
import Foundation
import Testing

/// The gentle look at a typed measurement: it catches a missing point, never a body.
struct CoachCheckInMeasurementTests {
    private typealias Measurement = CoachCheckInMeasurement

    private func good(_ thousandths: Int, _ unit: Amount.Unit) throws -> Measurement.Reading { .good(try CheckInSamples.amount(thousandths, unit)) }

    @Test("A number that can be right is read as it was typed, in inches and in centimeters")
    func right() throws {
        #expect(try Measurement.waist.read("33.2", inInches: true) == good(33_200, .inch))
        #expect(try Measurement.waist.read(" 84 ", inInches: false) == good(84_000, .centimeter))
        #expect(try Measurement.upperArm.read("12.25", inInches: true) == good(12_250, .inch))
        #expect(try Measurement.upperArm.read("31.5", inInches: false) == good(31_500, .centimeter))
        #expect(Measurement.waist.what == .waist && Measurement.upperArm.what == .upperArm)
    }

    @Test("A comma is a point too")
    func comma() throws {
        #expect(try Measurement.waist.read("33,2", inInches: true) == good(33_200, .inch))
        #expect(try Measurement.upperArm.read("31,5", inInches: false) == good(31_500, .centimeter))
    }

    @Test("332 inches is too big, and may have been 33.2")
    func missingPoint() {
        #expect(Measurement.waist.read("332", inInches: true) == .tooBig(typed: 332, guess: 33.2))
        #expect(Measurement.upperArm.read("125", inInches: true) == .tooBig(typed: 125, guess: 12.5))
        #expect(Measurement.waist.read("845", inInches: false) == .tooBig(typed: 845, guess: 84.5))
        #expect(Measurement.upperArm.read("315", inInches: false) == .tooBig(typed: 315, guess: 31.5))
        // Nothing is guessed when that can't be right either.
        #expect(Measurement.waist.read("5000", inInches: true) == .tooBig(typed: 5_000, guess: nil))
    }

    @Test("The edges are wide, and part of what can be right")
    func edges() throws {
        #expect(try Measurement.waist.read("12", inInches: true) == good(12_000, .inch) && Measurement.waist.read("120", inInches: true) == good(120_000, .inch))
        #expect(try Measurement.upperArm.read("4", inInches: true) == good(4_000, .inch) && Measurement.upperArm.read("40", inInches: true) == good(40_000, .inch))
        #expect(try Measurement.waist.read("304.8", inInches: false) == good(304_800, .centimeter))
        #expect(Measurement.waist.read("304.9", inInches: false) == .tooBig(typed: 304.9, guess: 30.49))
    }

    @Test("Too small is said")
    func tooSmall() {
        #expect(Measurement.waist.read("3.3", inInches: true) == .tooSmall(typed: 3.3) && Measurement.waist.read("0", inInches: true) == .tooSmall(typed: 0))
        #expect(Measurement.waist.read("30", inInches: false) == .tooSmall(typed: 30) && Measurement.upperArm.read("10", inInches: false) == .tooSmall(typed: 10))
    }

    @Test("Nothing typed is no mistake, and words are no number")
    func others() {
        for text in ["", "  ", "\n"] { #expect(Measurement.waist.read(text, inInches: true) == .empty) }
        for text in ["abc", "33 in", "-33", "3.3.3", "nan", "inf"] { #expect(Measurement.waist.read(text, inInches: true) == .notANumber, "\(text)") }
    }

    @Test("A wrong one holds the look-over back, unless measurements are switched off")
    func areGood() {
        var choices = CoachCheckInChoices()
        #expect(choices.areMeasurementsGood(inInches: true), "nothing typed")
        choices.waist = "33.2"
        #expect(choices.areMeasurementsGood(inInches: true) && choices.text(of: .waist) == "33.2" && choices.text(of: .upperArm).isEmpty)
        for wrong in ["332", "1", "abc"] {
            choices.upperArm = wrong
            choices.switchedOn.insert(.measurements)
            #expect(!choices.areMeasurementsGood(inInches: true))
            choices.switchedOn.remove(.measurements)
            #expect(choices.areMeasurementsGood(inInches: true))
        }
    }

    @Test("One that can't be right never goes, also past the look")
    func neverSent() throws {
        var choices = CheckInDraftSamples.choices()
        (choices.waist, choices.upperArm) = ("332", "")
        let read = try CheckInDraftSamples.read(try CheckInDraftSamples.facts(), choices)
        #expect(read.checkIn.measurements == nil && !read.checkIn.switchedOn.contains(.measurements))
        var metric = try CheckInDraftSamples.facts()
        metric.usesImperial = false
        (choices.waist, choices.upperArm) = ("84,5", "31")
        #expect(try CheckInDraftSamples.read(metric, choices).checkIn.measurements?.map(\.amount)
            == [CheckInSamples.amount(84_500, .centimeter), CheckInSamples.amount(31_000, .centimeter)])
    }
}
