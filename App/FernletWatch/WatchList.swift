import Foundation
import FernletDomainModel

/// What the iPhone tells the watch for its faces, cards and Today page (watch plan step 11, pick A, approved 2026-12-21).
/// Kept as the latest only, beside ``WatchContext``, and nothing here is added without the owner's word: never the care
/// score, hearts, a reason, a meal, calories, protein, carbs or fat, weight, the cycle, intimacy, the journal, friends or
/// places. In a decoy it holds exactly what the iPhone's Home Screen widgets show there (`FernletStore+WatchList.swift`).
///
/// Compiled into the iPhone app, the watch app and the watch's widgets. Plain values: no clock, no store. Everything but
/// the day is optional, so a build that leaves a field out, or adds one, is still read.
nonisolated struct WatchList: Codable, Hashable, Sendable {
    /// The iPhone's day (`FernletDate.dayKey`) that ``state``, ``bottles`` and ``isRestDay`` belong to.
    var dayKey: String
    /// The companion's own name; nil when it was never given one, so "Sprout".
    var name: String?
    /// How it looks: body, clothes and colours.
    var look: WatchSproutLook?
    /// How it is doing, as `CompanionState`'s frozen token: the Lock Screen widget's five. Never a feeling such as hungry
    /// or sad, nor why. Nil once the day is over. Asleep is worked out on the watch (``WatchBedtime``).
    var state: String?
    /// Bottles of water today, and the target.
    var bottles: Int?
    var target: Int?
    /// Whether today is a rest day. Nil reads as no.
    var isRestDay: Bool?
    /// About how many minutes the workout on offer takes, as Move says it. The workout itself is already on the watch.
    var nextMinutes: Int?
    /// Bedtime and wake-up time from Companion feelings, in minutes after midnight.
    var bedtimeMinute: Int?
    var wakeMinute: Int?
    /// How Fernlet addresses the person: ``feminine``, or anything else for masculine, as in a guided run
    /// (`GuidedWorkoutRunState.AddressToken`).
    var address: String?
    static let feminine = "feminine"

    /// The keys as sent: never renamed.
    enum CodingKeys: String, CodingKey, CaseIterable {
        case dayKey = "day", name, look, state, bottles, target, isRestDay = "rest", nextMinutes = "minutes"
        case bedtimeMinute = "bedtime", wakeMinute = "wake", address
    }

    /// The target until the person sets one (`FernletSettings.hydrationTarget`).
    static let standardTarget = 4

    /// The list once its day is over: how the companion is doing and the rest day are gone and water starts at 0, on
    /// `dayKey`; the rest stays until the iPhone says otherwise.
    func startingDay(_ dayKey: String) -> WatchList {
        guard dayKey != self.dayKey else { return self }
        var next = self
        next.dayKey = dayKey
        next.state = nil
        next.bottles = 0
        next.isRestDay = nil
        return next
    }
}

/// The body of a ``WatchLink/Kind/list`` message: the list, and which of the watch's own bottles, feelings and breathing
/// sessions the iPhone has by now. In one message, so the bottles counted and the taps they include always agree.
nonisolated struct WatchListBody: Codable, Hashable, Sendable {
    var list: WatchList
    /// The ids the watch made up for them, the latest the iPhone took last. Nil for none.
    var got: [UUID]?
}

/// The companion's night, by the iPhone's own rule (`CompanionSleepWindow`; `WatchListTests` holds the two equal): sleepy
/// for half an hour after bedtime, then asleep until the wake-up time.
nonisolated struct WatchBedtime: Hashable, Sendable {
    /// In minutes after midnight.
    let bedtimeMinute: Int
    let wakeMinute: Int
    /// How long after bedtime the companion falls asleep, in minutes.
    static let windDownMinutes = 30
    private static let day = 1_440
    /// 22:30 to 07:00, until the person sets their own.
    static let standard = WatchBedtime(bedtimeMinute: 1_350, wakeMinute: 420)

    init(bedtimeMinute: Int, wakeMinute: Int) {
        self.bedtimeMinute = Self.folded(bedtimeMinute)
        self.wakeMinute = Self.folded(wakeMinute)
    }

    /// The one `list` says, or the standard one.
    init(_ list: WatchList?) {
        self.init(bedtimeMinute: list?.bedtimeMinute ?? Self.standard.bedtimeMinute,
                  wakeMinute: list?.wakeMinute ?? Self.standard.wakeMinute)
    }

    /// Whether the companion is asleep at `date`.
    func isAsleep(at date: Date, calendar: Calendar = .current) -> Bool {
        let minute = Self.minute(of: date, calendar)
        return isNight(minute) && Self.folded(minute - bedtimeMinute) >= Self.windDownMinutes
    }

    /// When the companion next falls asleep and next wakes after `date`; none without a night.
    func changes(after date: Date, calendar: Calendar = .current) -> [Date] {
        guard bedtimeMinute != wakeMinute, Self.folded(wakeMinute - bedtimeMinute) > Self.windDownMinutes else { return [] }
        return [Self.folded(bedtimeMinute + Self.windDownMinutes), wakeMinute].compactMap {
            calendar.nextDate(after: date, matching: DateComponents(hour: $0 / 60, minute: $0 % 60), matchingPolicy: .nextTime)
        }.sorted()
    }

    /// The next bedtime after `date`; nil without a night.
    func nextBedtime(after date: Date, calendar: Calendar = .current) -> Date? {
        guard bedtimeMinute != wakeMinute else { return nil }
        return calendar.nextDate(after: date, matching: DateComponents(hour: bedtimeMinute / 60, minute: bedtimeMinute % 60),
                                 matchingPolicy: .nextTime)
    }

    private func isNight(_ minute: Int) -> Bool {
        bedtimeMinute != wakeMinute && Self.folded(minute - wakeMinute) >= Self.folded(bedtimeMinute - wakeMinute)
    }

    private static func minute(of date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private static func folded(_ minute: Int) -> Int { ((minute % day) + day) % day }
}
