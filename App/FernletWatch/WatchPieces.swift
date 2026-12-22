import FernletDomainModel
import Foundation

/// The rules of the faces' pieces, the Smart Stack's cards and the two controls (watch plan step 11, picks B to F): what each
/// says, when it next says something else, and which of them a change touches.
///
/// Compiled into the iPhone app, whose tests run it, the watch app and the watch's widgets. Pure values: no clock, and no
/// words, which are the widgets' own (`WatchPieceWords`).
nonisolated enum WatchPiece: String, CaseIterable, Hashable, Sendable {
    // The raw values are the widgets' kinds. watchOS keeps them on people's faces: never change one.
    case sprout = "FernletWatchSprout"
    case water = "FernletWatchWater"
    case workout = "FernletWatchWorkout"
    case breathe = "FernletWatchBreathe"

    /// The Water control's kind, and the Breathe control's. Kept in people's Control Centers: never change one.
    static let waterControl = "FernletWatchWaterControl"
    static let breatheControl = "FernletWatchBreatheControl"

    /// What a tap on it opens.
    var door: WatchDoor {
        switch self {
        case .sprout: .today
        case .water: .water
        case .workout: .workout
        case .breathe: .breathe
        }
    }

    /// The pieces that show something else at `now` once `before` became `after`. A face may redraw only so often in a day,
    /// so what did not change is left alone.
    static func changed(from before: WatchShared, to after: WatchShared, at now: Date, calendar: Calendar = .current) -> Set<WatchPiece> {
        let old = before.today(at: now, calendar: calendar), new = after.today(at: now, calendar: calendar)
        return Set(allCases.filter { !$0.isSame(old, new) })
    }

    private func isSame(_ old: WatchToday, _ new: WatchToday) -> Bool {
        switch self {
        case .sprout: old.name == new.name && old.look == new.look && old.state == new.state && old.bedtime == new.bedtime
        case .water: old.bottles == new.bottles && old.target == new.target
        case .workout: old.workout == new.workout
        case .breathe: old.bedtime == new.bedtime
        }
    }

    /// The nights ahead a timeline covers, and the ones the Smart Stack is told about.
    static let timelineNights = 3
    static let suggestedNights = 7

    /// When this piece says something else after `date` with nothing new from the iPhone, soonest first.
    func changes(_ shared: WatchShared, after date: Date, calendar: Calendar = .current) -> [Date] {
        switch self {
        case .sprout:
            return WatchToday.changes(shared, after: date, calendar: calendar)
        case .water, .workout:
            return [calendar.nextDate(after: date, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime)]
                .compactMap(\.self)
        case .breathe:
            return WatchBedtime(shared.list).windDowns(after: date, nights: Self.timelineNights, calendar: calendar)
                .flatMap { [$0.start, $0.end] }.filter { $0 > date }
        }
    }
}

extension WatchBedtime {
    /// The half hours before bedtime, when Breathe says "Winding down" and suggests itself (pick E): the one `date` falls in,
    /// if any, and those of the coming nights. None without a night.
    nonisolated func windDowns(after date: Date, nights: Int, calendar: Calendar = .current) -> [DateInterval] {
        var found: [DateInterval] = [], from = date
        for _ in 0..<max(nights, 0) {
            guard let bedtime = nextBedtime(after: from, calendar: calendar) else { break }
            found.append(DateInterval(start: bedtime.addingTimeInterval(-Self.beforeBedtime), end: bedtime))
            from = bedtime
        }
        return found
    }

    /// Whether `date` is in the half hour before bedtime. Over at bedtime itself.
    nonisolated func isWindingDown(at date: Date, calendar: Calendar = .current) -> Bool {
        windDowns(after: date, nights: 1, calendar: calendar).first.map { $0.start <= date } ?? false
    }

    private nonisolated static let beforeBedtime: TimeInterval = 1_800
}

/// How Sprout does, in the words of pick B: the day's state, or asleep, and nothing else. A feeling is never one of them.
nonisolated enum WatchSproutWord: String, CaseIterable, Hashable, Sendable {
    /// Its name alone: no news yet today.
    case nameOnly
    case thriving, okay, tired, resting, sick, asleep

    init(_ today: WatchToday) {
        guard !today.isAsleep else { self = .asleep; return }
        switch today.state {
        case .thriving: self = .thriving
        case .okay: self = .okay
        case .tired: self = .tired
        case .resting: self = .resting
        case .sick: self = .sick
        case nil: self = .nameOnly
        }
    }
}

/// The drops of a Water card (pick C): one for each bottle of the target, by the iPhone widget's own rule.
nonisolated enum WatchDrops: Hashable, Sendable {
    case row(full: Int, of: Int)
    /// One drop and "9 / 12": past ``mostDrops``, or at the largest text.
    case count(Int, of: Int)
    /// The iPhone's `WidgetWater.maxDrops`.
    static let mostDrops = 8

    init(bottles: Int, target: Int, largestText: Bool) {
        let bottles = max(bottles, 0), target = max(target, 0)
        self = largestText || target == 0 || target > Self.mostDrops ? .count(bottles, of: target)
            : .row(full: min(bottles, target), of: target)
    }

    /// How much of the round piece's ring is filled.
    static func share(bottles: Int, target: Int) -> Double {
        target > 0 ? min(1, max(0, Double(bottles) / Double(target))) : 0
    }
}
