import Foundation

/// A day in the calendar of whoever wrote it down, without a time or a time zone. "2026-12-27" in a document.
public struct CalendarDay: Hashable, Comparable, Codable, Sendable {
    public let year: Int, month: Int, day: Int

    /// Nil for a day there isn't, or one outside 1900 to 2199.
    public init?(year: Int, month: Int, day: Int) {
        guard (1_900...2_199).contains(year), (1...12).contains(month), (1...Self.days(in: month, year)).contains(day) else { return nil }
        (self.year, self.month, self.day) = (year, month, day)
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.singleValueContainer(), text = try box.decode(String.self)
        let parts = text.split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard parts.count == 3, let day = CalendarDay(year: parts[0], month: parts[1], day: parts[2]), day.text == text else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "not a day")
        }
        self = day
    }

    public func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(text)
    }

    public static func < (one: CalendarDay, other: CalendarDay) -> Bool { one.number < other.number }

    /// Days are counted from here, so that two of them have a distance.
    var number: Int {
        let years = month > 2 ? year : year - 1, months = month > 2 ? month - 3 : month + 9
        return 365 * years + years / 4 - years / 100 + years / 400 + (153 * months + 2) / 5 + day
    }

    private var text: String { "\(year)-\(Digits.of(UInt64(month), 2))-\(Digits.of(UInt64(day), 2))" }

    private static func days(in month: Int, _ year: Int) -> Int {
        switch month {
        case 2: year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }
}

/// So much of something, in the unit it was written down in. Nothing is ever converted on the way, so what was typed is what is read.
public struct Amount: Hashable, Codable, Sendable {
    /// **The words here are never changed.**
    public enum Unit: String, Codable, CaseIterable, Sendable {
        case pound, kilogram, inch, centimeter, second, count, fluidOunce, milliliter, meter, kilometer, mile
    }

    /// More than anything measured here.
    public static let mostThousandths = 100_000_000

    /// Thousandths of the unit, so that no number is rounded in between.
    public let thousandths: Int
    public let unit: Unit

    /// Nil below zero or far beyond anything measured.
    public init?(thousandths: Int, unit: Unit) {
        guard (0...Self.mostThousandths).contains(thousandths) else { return nil }
        (self.thousandths, self.unit) = (thousandths, unit)
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        guard let amount = Amount(thousandths: try box.decode(Int.self, forKey: .thousandths), unit: try box.decode(Unit.self, forKey: .unit)) else {
            throw DecodingError.dataCorruptedError(forKey: .thousandths, in: box, debugDescription: "out of range")
        }
        self = amount
    }

    /// The keys in a document. Never changed.
    private enum CodingKeys: String, CodingKey { case thousandths, unit }
}

/// Something that was measured on a day.
public struct Measured: Hashable, Codable, Sendable {
    /// **The words here are never changed.** They are the ones the coach's app measures.
    public enum What: String, Codable, CaseIterable, Sendable {
        case bodyWeight, waist, hips, upperArm, sitAndReach, plank, pushUps

        /// The units it can have.
        public var units: Set<Amount.Unit> {
            switch self {
            case .bodyWeight: [.pound, .kilogram]
            case .waist, .hips, .upperArm, .sitAndReach: [.inch, .centimeter]
            case .plank: [.second]
            case .pushUps: [.count]
            }
        }
    }

    public let what: What
    public let amount: Amount
    public let day: CalendarDay

    /// Nil when the unit doesn't fit.
    public init?(_ what: What, _ amount: Amount, on day: CalendarDay) {
        guard what.units.contains(amount.unit) else { return nil }
        (self.what, self.amount, self.day) = (what, amount, day)
    }

    public init(from decoder: any Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let what = try box.decode(What.self, forKey: .what), amount = try box.decode(Amount.self, forKey: .amount)
        guard let measured = Measured(what, amount, on: try box.decode(CalendarDay.self, forKey: .day)) else {
            throw DecodingError.dataCorruptedError(forKey: .amount, in: box, debugDescription: "another unit")
        }
        self = measured
    }

    /// The keys in a document. Never changed.
    private enum CodingKeys: String, CodingKey { case what, amount, day }
}

/// What text of the other person may be, before it is drawn.
enum PlainText {
    /// Something that can be seen, within the length, with no character that turns the direction or, unless there may be lines, breaks one.
    static func isGood(_ text: String, most: Int, lines: Bool = false) -> Bool {
        guard text.count <= most, text.utf8.count <= 4 * most, text.unicodeScalars.contains(where: ShownName.isSeen) else { return false }
        return text.unicodeScalars.allSatisfy { scalar in
            if lines, scalar == "\n" { return true }
            let kind = scalar.properties
            return ![.control, .lineSeparator, .paragraphSeparator].contains(kind.generalCategory) && !kind.isBidiControl
        }
    }

    static func areGood(_ texts: [String]?, count: Int, most: Int, lines: Bool = false) -> Bool {
        guard let texts else { return true }
        return texts.count <= count && texts.allSatisfy { isGood($0, most: most, lines: lines) }
    }
}
