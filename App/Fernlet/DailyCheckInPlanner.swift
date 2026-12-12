import AppServices
import FernletDomainModel
import FernletFoundation
import Foundation

// DailyCheckInPlanner.swift
//
// The daily check-in's words, chosen from what has been logged. A local notification's text is fixed when it
// is filed, so the app plans the next ``DailyCheckInPlanner/windowDays`` days at once and re-plans whenever it
// goes to the background: the coming messages always follow the latest logs. Each line is kept from repeating
// for ``DailyCheckInPlanner/repeatGapDays`` days, even when the same things keep being true, by a small history
// of which line went to which day.
//
// The words reach the Lock Screen, so they name only broad things (water, meals, a journal note, movement,
// sleep, care) and never a number, a food, a mood, a body measure or anything from the private areas.

/// What the recent days' logs say, as the check-in reads them.
nonisolated struct DailyCheckInSignals: Equatable, Sendable {
    /// Something was logged today already (only matters for a check-in still to come today).
    var loggedToday = false
    /// Nothing was logged on any of the last three days before today.
    var quietFewDays = false
    /// Water was logged, but on average under half of the day's target.
    var waterLow = false
    /// Meals were logged on at least five of the last seven days.
    var mealsSteady = false
    /// Other things were logged this week, but no journal note.
    var journalQuiet = false
    /// A workout in the last three days.
    var movedRecently = false
    /// A care task ticked on at least four of the last seven days.
    var careSteady = false
    /// Other things were logged this week, but no sleep.
    var sleepUnlogged = false

    /// The conditions that hold, for the planner's line matching.
    var conditions: Set<DailyCheckInLine.Condition> {
        var set: Set<DailyCheckInLine.Condition> = []
        if loggedToday { set.insert(.loggedToday) }
        if quietFewDays { set.insert(.quietFewDays) }
        if waterLow { set.insert(.waterLow) }
        if mealsSteady { set.insert(.mealsSteady) }
        if journalQuiet { set.insert(.journalQuiet) }
        if movedRecently { set.insert(.movedRecently) }
        if careSteady { set.insert(.careSteady) }
        if sleepUnlogged { set.insert(.sleepUnlogged) }
        return set
    }

    /// Reads the signals from the last seven days before today and today itself.
    ///
    /// - Parameters:
    ///   - today: Today's day.
    ///   - previous: The seven days before today, any order; a day with nothing logged may be absent.
    ///   - hydrationTarget: The day's water target in bottles.
    static func read(today: FernletDay, previous: [FernletDay], hydrationTarget: Int) -> DailyCheckInSignals {
        var signals = DailyCheckInSignals()
        signals.loggedToday = hasAnything(today)
        let sorted = previous.sorted { $0.date > $1.date }
        let lastThree = sorted.prefix(3)
        signals.quietFewDays = !lastThree.contains(where: hasAnything)
        let week = sorted.prefix(7)
        let anythingThisWeek = week.contains(where: hasAnything) || signals.loggedToday
        let waterDays = week.filter { $0.bottleCount > 0 }
        if !waterDays.isEmpty, hydrationTarget > 0 {
            let average = Double(waterDays.map(\.bottleCount).reduce(0, +)) / Double(waterDays.count)
            signals.waterLow = average < Double(hydrationTarget) / 2
        }
        signals.mealsSteady = week.filter { !$0.meals.isEmpty }.count >= 5
        signals.journalQuiet = anythingThisWeek && !week.contains { !$0.journals.isEmpty } && today.journals.isEmpty
        signals.movedRecently = lastThree.contains { !$0.workouts.isEmpty } || !today.workouts.isEmpty
        signals.careSteady = week.filter { !$0.completedPersonalCareTaskIDs.isEmpty }.count >= 4
        signals.sleepUnlogged = anythingThisWeek && !week.contains { $0.sleep != nil } && today.sleep == nil
        return signals
    }

    /// Whether anything at all was logged on `day`.
    static func hasAnything(_ day: FernletDay) -> Bool {
        !day.meals.isEmpty || !day.workouts.isEmpty || !day.journals.isEmpty || day.sleep != nil
            || day.bottleCount > 0 || !day.completedPersonalCareTaskIDs.isEmpty
    }
}

/// One check-in message: a stable id (kept in the repeat history), the condition it speaks to (nil: any
/// day), and its words.
nonisolated struct DailyCheckInLine: Equatable, Sendable {
    /// What a line speaks to.
    enum Condition: String, CaseIterable, Sendable {
        case loggedToday, quietFewDays, waterLow, mealsSteady, journalQuiet, movedRecently, careSteady, sleepUnlogged
    }

    let id: String
    let condition: Condition?
    let title: String
    let body: String
}

/// Plans the coming check-ins: which line goes to which day.
nonisolated enum DailyCheckInPlanner {
    /// How many days are filed ahead with words picked from the logs.
    static let windowDays = 21
    /// How many days the check-in reaches in all: after the planned days, the seven weekday messages carry on
    /// (`NotificationService.dailyCheckInContent(variant:)`) until this day. iOS cannot start a repeating
    /// notification on a future date, so the fallback is one-off requests too; 49 of them stays well inside
    /// iOS's 64 pending notifications, leaving room for workout and cooking cues. Every launch and every
    /// trip to the background re-plans from today, so the fallback only shows after three weeks away.
    static let totalDays = 49
    /// The fewest days between two uses of the same line.
    static let repeatGapDays = 14

    /// One planned day: its key, its line.
    struct Pick: Equatable, Sendable {
        let dayKey: String
        let line: DailyCheckInLine
    }

    /// Picks a line for each day in `dayKeys` (in order).
    ///
    /// A line used within ``repeatGapDays`` before a day (in `history`, or earlier in this plan) is never
    /// picked for it while any other line is free. A line that speaks to one of the day's conditions is
    /// preferred on about half the days, so the general lines keep their turn even when a condition holds
    /// for weeks.
    ///
    /// - Parameters:
    ///   - dayKeys: The `yyyy-MM-dd` days to plan, earliest first.
    ///   - conditions: The conditions for each day (today's may include ``DailyCheckInLine/Condition/loggedToday``).
    ///   - history: Which line went to which past day.
    ///   - lines: The catalogue (``DailyCheckInCatalog/lines``).
    static func plan(dayKeys: [String], conditions: (String) -> Set<DailyCheckInLine.Condition>,
                     history: [String: String], lines: [DailyCheckInLine]) -> [Pick] {
        var used = history
        var picks: [Pick] = []
        for dayKey in dayKeys {
            let recent = recentlyUsed(before: dayKey, in: used)
            let free = lines.filter { !recent.contains($0.id) }
            let held = conditions(dayKey)
            let matching = free.filter { $0.condition.map(held.contains) ?? false }
            let general = free.filter { $0.condition == nil }
            let seed = stableHash(dayKey)
            let pool: [DailyCheckInLine]
            if !matching.isEmpty && (seed % 2 == 0 || general.isEmpty) {
                pool = matching
            } else if !general.isEmpty {
                pool = general
            } else {
                // Everything was used inside the gap (a catalogue smaller than the gap): the least recent wins.
                pool = [leastRecentlyUsed(lines, in: used)]
            }
            let line = pool[seed % pool.count]
            used[dayKey] = line.id
            picks.append(Pick(dayKey: dayKey, line: line))
        }
        return picks
    }

    /// The line ids used on the ``repeatGapDays`` days before `dayKey`.
    static func recentlyUsed(before dayKey: String, in history: [String: String]) -> Set<String> {
        guard let day = FernletDate.date(fromDayKey: dayKey) else { return [] }
        var ids: Set<String> = []
        for back in 1...repeatGapDays {
            guard let earlier = Calendar.current.date(byAdding: .day, value: -back, to: day) else { continue }
            if let id = history[FernletDate.dayKey(for: earlier)] { ids.insert(id) }
        }
        return ids
    }

    private static func leastRecentlyUsed(_ lines: [DailyCheckInLine], in history: [String: String]) -> DailyCheckInLine {
        let lastUse = Dictionary(history.map { ($0.value, $0.key) }, uniquingKeysWith: max)
        return lines.min { (lastUse[$0.id] ?? "") < (lastUse[$1.id] ?? "") } ?? lines[0]
    }

    /// A hash that is the same on every launch (Swift's `hashValue` is seeded per process).
    static func stableHash(_ text: String) -> Int {
        var value: UInt64 = 1469598103934665603
        for byte in text.utf8 { value = (value ^ UInt64(byte)) &* 1099511628211 }
        return Int(value % UInt64(Int32.max))
    }

    // MARK: - History

    private static let historyKey = "dailyCheckIn.lineHistory"

    /// Which line went to which day, the last ~month of it. Device-local.
    static func loadHistory(_ defaults: UserDefaults = .standard) -> [String: String] {
        defaults.dictionary(forKey: historyKey) as? [String: String] ?? [:]
    }

    /// Keeps the days before `todayKey` from `history` (pruned to 35 days) plus `picks`, so a re-plan
    /// replaces the coming days' choices instead of counting them twice.
    static func saveHistory(_ picks: [Pick], todayKey: String, previous history: [String: String],
                            _ defaults: UserDefaults = .standard) {
        let cutoff = FernletDate.date(fromDayKey: todayKey)
            .flatMap { Calendar.current.date(byAdding: .day, value: -35, to: $0) }
            .map(FernletDate.dayKey(for:)) ?? ""
        var kept = history.filter { $0.key < todayKey && $0.key >= cutoff }
        for pick in picks { kept[pick.dayKey] = pick.line.id }
        defaults.set(kept, forKey: historyKey)
    }

    /// Removes the history — the "Delete everything" funnel's call: a line's id says what that day's logs
    /// looked like (water low, meals steady). A plain `UserDefaults` removal has no failure signal.
    static func clearHistory(_ defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: historyKey)
    }
}

/// Every check-in line. General lines alone outnumber ``DailyCheckInPlanner/repeatGapDays``, so a day always
/// has a free one; each condition has several of its own.
nonisolated enum DailyCheckInCatalog {
    static var lines: [DailyCheckInLine] { general + conditional }

    /// One line. The words are `LocalizedStringResource` parameters so Xcode extracts each literal into the
    /// string catalog for translation, as it does for every resource-typed argument.
    private static func line(_ id: String, _ condition: DailyCheckInLine.Condition?, _ title: LocalizedStringResource,
                             _ body: LocalizedStringResource) -> DailyCheckInLine {
        DailyCheckInLine(id: id, condition: condition, title: AddressedCopy.plain(title), body: AddressedCopy.plain(body))
    }

    static var general: [DailyCheckInLine] {
        [
            line("g01", nil, "A gentle check-in", "However today went, a small note of care still counts."),
            line("g02", nil, "How's today feeling?", "A word, a meal, a glass of water — whatever you log is enough."),
            line("g03", nil, "Your companion's waving", "Come say hello when you have a minute."),
            line("g04", nil, "A small pause", "Take a breath. If you'd like, jot down one thing from today."),
            line("g05", nil, "Still here for you", "Busy day or quiet one, a tiny check-in is plenty."),
            line("g06", nil, "Room for a note?", "One line about today is a lovely thing to look back on."),
            line("g07", nil, "Little things count", "Water, rest, a kind moment — any of them is worth a tap."),
            line("g08", nil, "Hello from Fernlet", "No to-do list here. Just a soft spot to land."),
            line("g09", nil, "A moment for you", "Whatever today asked of you, you can set it down for a minute."),
            line("g10", nil, "Checking in", "How are you, really? The map is here whenever you want it."),
            line("g11", nil, "One small thing", "Pick one easy thing to log, or just open the app and look around."),
            line("g12", nil, "A soft reminder", "You don't have to catch anything up. Today is enough."),
            line("g13", nil, "Your little corner", "Your companion kept your spot warm."),
            line("g14", nil, "Nothing to prove", "Logging isn't a test. A rough note is still a note."),
            line("g15", nil, "A quiet hello", "If today was a lot, a glass of water and a breath count too."),
            line("g16", nil, "Time for you", "A minute with Fernlet, whenever suits you."),
            line("g17", nil, "Today, gently", "Anything you noticed about today is worth keeping."),
            line("g18", nil, "Here when you are", "Open up when you like — there's no wrong time."),
        ]
    }

    static var conditional: [DailyCheckInLine] {
        [
            line("t01", .loggedToday, "Nice to see you today", "You've already checked in — this is just a hello."),
            line("t02", .loggedToday, "Already on it", "You logged something today. That's plenty; rest easy."),
            line("t03", .loggedToday, "Thanks for today", "Whatever you added today is safely kept."),
            line("t04", .loggedToday, "Just a wave", "You've been here today. Nothing more needed."),
            line("q01", .quietFewDays, "Welcome back, anytime", "It's been a quiet few days. No catching up — just start from today."),
            line("q02", .quietFewDays, "We kept your spot", "Whenever you're ready, one small thing is a fine place to start."),
            line("q03", .quietFewDays, "No pressure", "Quiet days happen. Your companion's just glad you're around."),
            line("q04", .quietFewDays, "Hello again", "Nothing was missed. Today is a fresh page."),
            line("w01", .waterLow, "A sip, maybe?", "A glass of water is a small, kind thing to do for yourself."),
            line("w02", .waterLow, "Water break", "If there's a glass nearby, now's a gentle time for it."),
            line("w03", .waterLow, "Thirsty day?", "A few sips count. Log one if you like."),
            line("w04", .waterLow, "Something to drink", "Water, tea, whatever suits — a little goes a long way."),
            line("m01", .mealsSteady, "Your meals are adding up", "You've kept a lovely rhythm with meals this week."),
            line("m02", .mealsSteady, "Nicely nourished", "All those meals you've logged make a gentle picture of your week."),
            line("m03", .mealsSteady, "Steady and kind", "Thanks for looking after your meals lately."),
            line("m04", .mealsSteady, "A good rhythm", "Meals most days this week. However tonight goes is fine."),
            line("j01", .journalQuiet, "A line for today?", "A few words in your journal can make a day easier to remember."),
            line("j02", .journalQuiet, "Anything on your mind?", "Your journal is open if you'd like somewhere to put it."),
            line("j03", .journalQuiet, "One sentence", "What was one small moment from today?"),
            line("j04", .journalQuiet, "Notes to self", "Your journal's been quiet. It's there if a thought wants out."),
            line("v01", .movedRecently, "You've been moving", "Nice work lately. Rest counts as much as the effort."),
            line("v02", .movedRecently, "Easy does it", "After moving recently, a gentle evening is well earned."),
            line("v03", .movedRecently, "Body says thanks", "You moved this week. A stretch or some water would be lovely."),
            line("v04", .movedRecently, "Rest is part of it", "Your body's been busy. Let today be as easy as it needs."),
            line("c01", .careSteady, "Taking care of you", "You've been keeping up your care routine — that matters."),
            line("c02", .careSteady, "Little rituals", "Your care tasks have been ticking along nicely."),
            line("c03", .careSteady, "Kind to yourself", "All those small care moments add up."),
            line("c04", .careSteady, "Routine, gently", "Thanks for looking after yourself this week."),
            line("s01", .sleepUnlogged, "How did you sleep?", "If you remember last night, a quick sleep note helps the picture."),
            line("s02", .sleepUnlogged, "Rest matters", "Logging sleep now and then shows how your days and nights connect."),
            line("s03", .sleepUnlogged, "Winding down soon?", "A gentle night is worth looking after too."),
            line("s04", .sleepUnlogged, "Sleep, softly", "No need to be exact — a rough guess at last night's sleep is fine."),
        ]
    }
}
