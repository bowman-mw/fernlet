// CoachPlanTextReader.swift
// FernletDomainModel
//
// Reads a workout plan written in ordinary text into a `CoachPlan` (2026-12-18). The copied prompt asks
// an assistant for JSON, but people ask their own way and get days, bullets and tables back, which the
// paste sheet used to refuse outright.
//
// Deterministic on purpose: no model reads these lines, so nothing in the plan can be invented. A line
// becomes an exercise only when it carries sets AND reps, every line that isn't used is handed back to
// be shown, and the result goes through the same checks and review screen as a JSON plan.

import Foundation
import FernletFoundation

/// A pasted plan, and the lines of it that Fernlet couldn't use.
public nonisolated struct CoachPlanReading: Equatable, Sendable, Identifiable {
    public var id: UUID { plan.planID }
    public var plan: CoachPlan
    /// Lines of a written plan that became neither a day nor an exercise, in order, for the review screen
    /// to show. Empty for a JSON plan. At most ``CoachPlanTextReader/maxUnusedLines``.
    public var unusedLines: [String]

    public init(plan: CoachPlan, unusedLines: [String] = []) {
        self.plan = plan
        self.unusedLines = unusedLines
    }
}

/// Reads a written plan line by line: day and week headings open days, lines with sets and reps become
/// exercises, a table's columns are read by their headings, and cardio with a time becomes the day's
/// conditioning. Bounded by ``maxLines`` and ``CoachPlanLimits``.
public nonisolated struct CoachPlanTextReader {

    /// The most lines read; a thirty-day plan with every set on its own line is well under it.
    public static let maxLines = 2_000
    /// The most of one line that is read: longer than any exercise with its notes.
    private static let maxLineCharacters = 1_000
    /// The most unused lines handed back.
    public static let maxUnusedLines = 40
    private static let maxUnusedCharacters = 160

    /// The plan written in `text`, or nil when it holds no exercise and no session.
    ///
    /// - Parameters:
    ///   - today: the day weekday headings count from: a plan that opens on Monday is hinted to start on
    ///     the next one, today included.
    ///   - calendar: the calendar that day is read in.
    public static func read(_ text: String, today: Date = Date(), calendar: Calendar = .current) -> CoachPlanReading? {
        var reader = CoachPlanTextReader()
        let lines = text.split(whereSeparator: \.isNewline).prefix(maxLines)
        for line in lines.compactMap({ CoachPlanTextLine(String($0.prefix(maxLineCharacters))) }) { reader.take(line) }
        return reader.finished(today: today, calendar: calendar)
    }

    // MARK: - State

    /// The day being read. It can stand for several (``indices``) when its heading named several.
    private struct OpenDay {
        var indices: [Int]
        var title: String
        var exercises: [CoachExercise] = []
        var conditioning: [String] = []
    }

    /// What a table's columns hold, by position.
    private struct Columns {
        var name: Int
        var sets: Int?
        var reps: Int?
        var day: Int?
        var headings: [String]
    }

    private var planTitle: String?
    private var days: [CoachPlanDay] = []
    private var current: OpenDay?
    private var unused: [String] = []
    /// The last short lines not understood yet: the next line may make one a day or an exercise's name.
    private var held: [CoachPlanTextLine] = []
    private var heldSets: String?
    private var columns: Columns?
    private var ignoresTable = false
    private var tableDay = ""
    private var isInNotes = false
    /// A "Day" or weekday heading was seen, so other headings only divide a day up.
    private var hasDayHeadings = false
    /// The day being read is past the last one a plan can hold.
    private var isPastLimit = false
    private var firstWeek: Int?
    private var week: Int?
    private var firstWeekday: Int?
    /// How many times a plan without week headings has started its days again.
    private var weeksRepeated = 0

    // MARK: - Lines

    private mutating func take(_ line: CoachPlanTextLine) {
        if takeTable(line) || takeWeek(line) || takeDay(line.text) || takeNotesHeading(line) { return }
        if isInNotes || isPastLimit { return setAside(line.text) }
        if takeExercises(line.text) || takeLabel(line.text) || takeConditioning(line.text) { return }
        hold(line)
    }

    private mutating func setAside(_ text: String) {
        guard unused.count < Self.maxUnusedLines else { return }
        unused.append(String(text.prefix(Self.maxUnusedCharacters)))
    }

    private mutating func takeWeek(_ line: CoachPlanTextLine) -> Bool {
        guard (line.cells ?? []).count(where: { !CoachPlanTextLine.isBlank($0) }) <= 1,
              let heading = CoachPlanWeekHeading(line.text) else { return false }
        // "Week 2: add 5 lb" is advice, not a heading.
        let opensDay = CoachPlanDayHeading(heading.rest) != nil
        guard heading.rest.isEmpty || opensDay || line.isHeading else { return false }
        closeDay()
        isInNotes = false
        firstWeek = firstWeek ?? heading.week
        week = heading.week
        if heading.isRange { setAside(line.text) }
        return opensDay ? takeDay(heading.rest) : true
    }

    private mutating func takeDay(_ text: String) -> Bool {
        guard let heading = CoachPlanDayHeading(text) else { return false }
        closeDay()
        isInNotes = false
        hasDayHeadings = true
        var indices: [Int] = []
        for number in heading.numbers { indices.append(dayIndex(number: number, beside: indices)) }
        for weekday in heading.weekdays { indices.append(dayIndex(weekday: weekday, beside: indices)) }
        let kept = indices.filter { (1...CoachPlanLimits.maxDays).contains($0) }
        isPastLimit = kept.isEmpty
        guard !kept.isEmpty else { setAside(text); return true }
        current = OpenDay(indices: kept, title: heading.title)
        if !heading.body.isEmpty, !takeExercises(heading.body), !takeConditioning(heading.body) { setAside(heading.body) }
        return true
    }

    private mutating func takeNotesHeading(_ line: CoachPlanTextLine) -> Bool {
        guard line.couldBeAName, CoachPlanPrescription(line.text) == nil,
              line.text.prefixMatch(of: /(?:notes?|tips?|progression|nutrition|guidelines?|general|key|how to|deload|reminders?|why|recovery tips)\b/.ignoresCase()) != nil,
              line.isHeading || line.text.split(separator: " ").count <= 3 else { return false }
        closeDay()
        isInNotes = true
        setAside(line.text)
        return true
    }

    // MARK: - Day numbers

    /// The plan day `number` means: counted from the first week seen, and moved on by whole weeks when the
    /// numbers start again ("Day 1" to "Day 3", then "Day 1" once more). `beside` is the days the same
    /// heading has already named.
    private mutating func dayIndex(number: Int, beside others: [Int]) -> Int {
        guard let week, let firstWeek, number <= 7 else { return movedOn(number, beside: others) }
        return max(0, week - firstWeek) * 7 + number
    }

    private mutating func dayIndex(weekday: Int, beside others: [Int]) -> Int {
        let first = firstWeekday ?? weekday
        firstWeekday = first
        let index = (weekday - first + 7) % 7 + 1
        guard let week, let firstWeek else { return movedOn(index, beside: others) }
        return max(0, week - firstWeek) * 7 + index
    }

    /// `index` in the week being read, or a week later when the plan already holds that day. Days may
    /// come out of order ("Monday & Thursday", then "Tuesday & Friday"), so only a repeat moves on.
    private mutating func movedOn(_ index: Int, beside others: [Int]) -> Int {
        // An overview of the days ("Day 3: Rest") before the plan itself is not a week already done.
        if !days.contains(where: { !$0.sessions.isEmpty }) {
            days = []
            weeksRepeated = 0
        }
        let taken = Set(days.map(\.dayIndex) + others)
        if taken.contains(index + weeksRepeated * 7) { weeksRepeated += 1 }
        return index + weeksRepeated * 7
    }

    private mutating func openUnnumberedDay(title: String) {
        closeDay()
        let next = (days.map(\.dayIndex).max() ?? 0) + 1
        isPastLimit = next > CoachPlanLimits.maxDays
        guard !isPastLimit else { return setAside(title) }
        current = OpenDay(indices: [next], title: String(title.prefix(CoachPlanLimits.maxNameCharacters)))
    }

    // MARK: - Exercises

    /// Takes every exercise on the line, or says it holds none.
    private mutating func takeExercises(_ text: String) -> Bool {
        guard let first = CoachPlanPrescription(text) else { return false }
        let several = Self.severalExercises(in: text)
        if !several.isEmpty {
            settleHeld()
            for prescription in several { add(prescription) }
            return true
        }
        var prescription = first
        if prescription.name.isEmpty {
            guard let named = held.popLast() else { return false }
            prescription.name = Self.withoutColon(named.text)
        }
        guard CoachPlanTextLine.couldBeAName(prescription.name) else { return false }
        settleHeld()
        add(prescription)
        return true
    }

    /// The exercises of a line that lists several ("Bench press 3x5, Row 3x8"), or none when any part of
    /// it isn't a whole exercise, so a comma inside one exercise's notes never splits it.
    private static func severalExercises(in text: String) -> [CoachPlanPrescription] {
        let parts = text.split(whereSeparator: { $0 == "," || $0 == ";" }).prefix(CoachPlanLimits.maxExercisesPerSession)
        guard parts.count > 1 else { return [] }
        let read = parts.compactMap { CoachPlanPrescription(String($0)) }
        let areWhole = read.allSatisfy { part in
            CoachPlanTextLine.couldBeAName(part.name)
                && part.name.prefixMatch(of: /(?:then|plus|and|followed|drop|back-?off)\b/.ignoresCase()) == nil
        }
        return read.count == parts.count && areWhole ? read : []
    }

    private mutating func add(_ prescription: CoachPlanPrescription) {
        if current == nil { openUnnumberedDay(title: "") }
        guard let day = current, day.exercises.count < CoachPlanLimits.maxExercisesPerSession else {
            return setAside("\(prescription.name) \(prescription.sets) x \(prescription.reps)")
        }
        let guidance = String(prescription.rest.prefix(CoachPlanLimits.maxTextCharacters))
        current?.exercises.append(CoachExercise(
            name: prescription.name, sets: prescription.sets, reps: prescription.reps,
            restSeconds: CoachPlanPrescription.restSeconds(in: guidance), guidance: guidance.isEmpty ? nil : guidance))
    }

    /// Takes a line that says more about the exercise above it ("Rest: 2 min"), or gives its sets or reps
    /// on a line of their own.
    private mutating func takeLabel(_ text: String) -> Bool {
        if let sets = text.wholeMatch(of: /sets?\s*[:=]\s*(.{1,20})/.ignoresCase()), !held.isEmpty {
            heldSets = String(sets.output.1)
            return true
        }
        if let reps = text.wholeMatch(of: /reps?\s*[:=]\s*(.{1,60})/.ignoresCase()), let sets = heldSets {
            heldSets = nil
            return takeExercises("\(sets) x \(reps.output.1)")
        }
        let says = /(?:rest|notes?|tempo|rpe|rir|weight|load|cues?|tips?|intensity)\s*(?:[:=]|\s[-–]|\s?\d).*/.ignoresCase()
        guard held.isEmpty, text.wholeMatch(of: says) != nil, let last = current?.exercises.indices.last else { return false }
        let joined = [current?.exercises[last].guidance, CoachPlanPrescription.guidance(text)].compactMap { $0 }.joined(separator: ", ")
        guard joined.count <= CoachPlanLimits.maxTextCharacters else { return false }
        current?.exercises[last].guidance = joined
        current?.exercises[last].restSeconds = CoachPlanPrescription.restSeconds(in: joined)
        return true
    }

    private mutating func takeConditioning(_ text: String) -> Bool {
        // "Tennis 60 min": any activity counts once the line says how long or how far.
        let isMeasured = CoachPlanActivityWords.minutes(in: text) != nil || CoachPlanActivityWords.miles(in: text) != nil
        guard text.contains(where: \.isNumber),
              Self.kind(of: text) != nil || (isMeasured && Self.activityKind(of: text) != nil) else { return false }
        settleHeld()
        if current == nil { openUnnumberedDay(title: "") }
        guard current != nil else { return false }
        current?.conditioning.append(text)
        return true
    }

    /// Cardio or mobility, when the words name one.
    private static func kind(of text: String) -> SessionKind? {
        if text.firstMatch(of: /\b(?:stretch\w*|yoga|mobility|foam roll\w*|pilates)\b/.ignoresCase()) != nil { return .mobility }
        let cardio = /\b(?:run|running|jog|jogging|walk|walking|bike|biking|cycle|cycling|row|rowing|swim|swimming|elliptical|stairmaster|stair climber|cardio|zone\s*\d|hiit|sprints?|treadmill|hike|hiking)\b/.ignoresCase()
        return text.firstMatch(of: cardio) == nil ? nil : .cardio
    }

    /// The kind of session the activity named in `text` is, or nil for none. Recovery is a rest day.
    private static func activityKind(of text: String) -> SessionKind? {
        guard let activity = CoachPlanActivityWords.activity(in: text), activity != .preparationAndRecovery else { return nil }
        return CoachPlanActivityWords.sessionKind(for: activity)
    }

    // MARK: - Short lines waiting to be understood

    private mutating func hold(_ line: CoachPlanTextLine) {
        guard line.couldBeAName, line.cells == nil else { return setAside(line.text) }
        held.append(line)
        guard held.count > 2 else { return }
        let oldest = held.removeFirst()
        if !useAsTitle(oldest) { setAside(oldest.text) }
    }

    /// Decides what the held lines were now that an exercise follows them: with no day headings, the last
    /// one that reads as a heading opens a day; with them, headings only divide the day.
    private mutating func settleHeld() {
        let lines = held
        held = []
        heldSets = nil
        let opener = hasDayHeadings ? nil : lines.lastIndex { Self.readsAsDay($0) }
        for (offset, line) in lines.enumerated() {
            if offset == opener {
                openUnnumberedDay(title: Self.withoutColon(line.text))
            } else if !line.isHeading || !(hasDayHeadings || Self.isSection(line.text) || useAsTitle(line)) {
                setAside(line.text)
            }
        }
    }

    /// Keeps the first heading above the plan as its name.
    private mutating func useAsTitle(_ line: CoachPlanTextLine) -> Bool {
        guard planTitle == nil, days.isEmpty, current == nil, line.isHeading, !Self.isSection(line.text) else { return false }
        planTitle = Self.withoutColon(line.text)
        return true
    }

    private static func readsAsDay(_ line: CoachPlanTextLine) -> Bool {
        guard !isSection(line.text) else { return false }
        return line.isHeading || line.text.firstMatch(of: /\b(?:push|pull|legs?|upper|lower|full[ -]body|workout|session|chest|back|arms|shoulders|glutes)\b/.ignoresCase()) != nil
    }

    /// A heading that divides a workout rather than naming one.
    private static func isSection(_ text: String) -> Bool {
        text.prefixMatch(of: /(?:warm|cool|main|accessor|finisher|core|abs|superset|circuit|strength|conditioning|cardio|mobility|stretch|exercises?|compound|isolation|optional)/.ignoresCase()) != nil
    }

    private static func withoutColon(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " :"))
    }

    // MARK: - Tables

    private mutating func takeTable(_ line: CoachPlanTextLine) -> Bool {
        guard let cells = line.cells else {
            columns = nil
            ignoresTable = false
            return false
        }
        // A day written across the whole table ("| **Day 1: Push** | | |") is a heading like any other.
        guard cells.count(where: { !CoachPlanTextLine.isBlank($0) }) > 1 else { return false }
        if let heading = Self.columns(cells) {
            columns = heading
            ignoresTable = false
            tableDay = ""
            return true
        }
        if columns == nil, cells.contains(where: { $0.wholeMatch(of: /(?:day|focus|workout|muscles?|muscle groups?)/.ignoresCase()) != nil }) {
            ignoresTable = true
        }
        if ignoresTable || isInNotes || isPastLimit { setAside(line.text); return true }
        guard let columns, cells.indices.contains(columns.name) else { return false }
        takeRow(cells, columns: columns, text: line.text)
        return true
    }

    /// The columns of a table's heading row, or nil when the row isn't one that lists exercises.
    private static func columns(_ cells: [String]) -> Columns? {
        func position(_ matches: (String) -> Bool) -> Int? { cells.firstIndex { matches($0.lowercased()) } }
        guard let name = position({ $0.hasPrefix("exercise") || $0.hasPrefix("movement") || $0 == "lift" }),
              position({ $0.contains("set") || $0.contains("rep") }) != nil else { return nil }
        return Columns(name: name, sets: position { $0.contains("set") }, reps: position { $0.contains("rep") },
                       day: position { $0.hasPrefix("day") }, headings: cells.map { $0.lowercased() })
    }

    private mutating func takeRow(_ cells: [String], columns: Columns, text: String) {
        func cell(_ position: Int?) -> String { position.flatMap { cells.indices.contains($0) ? cells[$0] : nil } ?? "" }
        let day = cell(columns.day)
        if !day.isEmpty, day != tableDay {
            tableDay = day
            if !takeDay(Int(day) == nil ? day : "Day \(day)") { openUnnumberedDay(title: day) }
        }
        let used = Set([columns.name, columns.sets, columns.reps, columns.day].compactMap { $0 })
        let others = cells.indices.filter { !used.contains($0) && !CoachPlanTextLine.isBlank(cells[$0]) }.map { position -> String in
            // A rest or a tempo is only numbers without its heading ("90", "3110").
            let heading = columns.headings.indices.contains(position) ? columns.headings[position] : ""
            return ["rest", "tempo"].first(where: heading.contains).map { "\($0) \(cells[position])" } ?? cells[position]
        }
        // One column for both ("Sets x Reps") already reads as "4 x 8".
        let amounts = columns.sets == columns.reps ? cell(columns.sets) : "\(cell(columns.sets)) x \(cell(columns.reps))"
        guard !cell(columns.name).isEmpty, var prescription = CoachPlanPrescription(amounts) else {
            let words = cells.indices.filter { $0 != columns.day && !CoachPlanTextLine.isBlank(cells[$0]) }.map { cells[$0] }
            if !takeConditioning(words.joined(separator: ", ")) { setAside(text) }
            return
        }
        prescription.name = cell(columns.name)
        prescription.rest = ([prescription.rest] + others.map(CoachPlanPrescription.guidance)).filter { !$0.isEmpty }.joined(separator: ", ")
        guard CoachPlanTextLine.couldBeAName(prescription.name) else { return setAside(text) }
        settleHeld()
        add(prescription)
    }

    // MARK: - Finishing

    private mutating func closeDay() {
        for line in held where !useAsTitle(line) { setAside(line.text) }
        held = []
        heldSets = nil
        guard let day = current else { return }
        current = nil
        // "Day 4: 30 min easy run" says its session in the heading; "Day 3: Rest" says there is none.
        let titleKind = Self.kind(of: day.title) ?? Self.activityKind(of: day.title)
        var conditioning = day.conditioning
        if day.exercises.isEmpty, conditioning.isEmpty, titleKind != nil { conditioning = [day.title] }
        guard !day.exercises.isEmpty || !conditioning.isEmpty else {
            if day.title.firstMatch(of: /\b(?:rest|off|recovery)\b/.ignoresCase()) != nil {
                days += day.indices.map { CoachPlanDay(dayIndex: $0, title: day.title, isRestDay: true) }
            } else if !day.title.isEmpty {
                setAside(day.title)
            }
            return
        }
        // Cardio on a lifting day is a workout of its own; a short warm-up stays a note on the lifting.
        let apart = day.exercises.isEmpty ? [] : conditioning.filter(Self.isOwnWorkout).prefix(CoachPlanLimits.maxSessionsPerDay - 1)
        conditioning.removeAll { apart.contains($0) }
        let text = String(conditioning.joined(separator: "\n").prefix(CoachPlanLimits.maxTextCharacters))
        let kind = day.exercises.isEmpty ? titleKind ?? Self.kind(of: text) ?? Self.activityKind(of: text) ?? .cardio : .strength
        let session = CoachSession(title: day.title, kind: kind.rawValue, conditioning: text.isEmpty ? nil : text,
                                   exercises: day.exercises)
        let others = apart.map { line in
            CoachSession(title: String(line.prefix(CoachPlanLimits.maxNameCharacters)),
                         kind: (Self.kind(of: line) ?? Self.activityKind(of: line) ?? .cardio).rawValue, conditioning: line)
        }
        days += day.indices.map { CoachPlanDay(dayIndex: $0, title: day.title, sessions: [session] + others) }
    }

    /// Whether a cardio line is long enough to be more than a warm-up or a finisher's note.
    private static func isOwnWorkout(_ line: String) -> Bool {
        guard !CoachPlanActivityWords.isWarmUpOrCoolDown(line) else { return false }
        return (CoachPlanActivityWords.minutes(in: line) ?? 0) > 10 || CoachPlanActivityWords.miles(in: line) != nil
    }

    private mutating func finished(today: Date, calendar: Calendar) -> CoachPlanReading? {
        closeDay()
        guard days.contains(where: { !$0.sessions.isEmpty }) else { return nil }
        // Rest days after the last session say nothing the calendar doesn't.
        let last = days.filter { !$0.sessions.isEmpty }.map(\.dayIndex).max() ?? 0
        let plan = CoachPlan(
            title: String((planTitle ?? CoachPlan.untitled).prefix(CoachPlanLimits.maxNameCharacters)), coachDisplayName: "",
            startPolicy: startPolicy(today: today, calendar: calendar),
            days: days.filter { $0.dayIndex <= last }.sorted { $0.dayIndex < $1.dayIndex })
        // A day's name from an overview of the week is used after all, by the day itself.
        let titles = Set(plan.days.map(\.title))
        return CoachPlanReading(plan: plan, unusedLines: unused.filter { !titles.contains($0) })
    }

    /// A plan written by weekday starts on the next such day, so its Monday lands on a Monday.
    private func startPolicy(today: Date, calendar: Calendar) -> CoachPlanStartPolicy {
        guard let firstWeekday else { return .onAccept }
        let ahead = (firstWeekday - calendar.component(.weekday, from: today) + 7) % 7
        guard let start = calendar.date(byAdding: .day, value: ahead, to: today) else { return .onAccept }
        return .fixedDate(dayKey: FernletDate.dayKey(for: start))
    }
}
