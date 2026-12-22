import Foundation
import FernletDomainModel
import FernletFoundation

/// What the person logs on the watch for the iPhone to keep (watch plan step 11): a bottle more or fewer (pick C), how
/// today feels (H) and a finished breathing session (I). Each has an id made up on the watch, so the iPhone counts it once
/// however often it comes, and the watch deletes it once the iPhone says it has it (``WatchListBody/got``).
///
/// Compiled into the iPhone app, the watch app and the watch's widgets. Plain values and rules: no clock, no store.

/// One tap on + or −, on the day it was made.
nonisolated struct WatchWaterTap: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    /// The watch's day when it was tapped.
    var dayKey: String
    /// 1 for a bottle more, -1 for one fewer.
    var change: Int
    var at: Date

    init(id: UUID, dayKey: String, change: Int, at: Date) {
        self.id = id
        self.dayKey = dayKey
        self.change = change
        self.at = at
    }

    /// A tap made now.
    init(_ change: Int, at now: Date) {
        self.init(id: UUID(), dayKey: FernletDate.dayKey(for: now), change: change.signum(), at: now)
    }

    /// The most bottles a day holds, as on the iPhone (`DiaryStore.setBottleCount`).
    static let mostBottles = 30

    /// `bottles` after `taps`, one at a time, never below 0 nor above ``mostBottles``: the same on both devices.
    static func bottles(_ bottles: Int, after taps: [WatchWaterTap]) -> Int {
        taps.reduce(min(max(bottles, 0), mostBottles)) { min(max($0 + $1.change.signum(), 0), mostBottles) }
    }
}

/// How the day feels, from one of the six.
nonisolated struct WatchFeeling: Codable, Hashable, Sendable, Identifiable {
    var id: UUID
    var dayKey: String
    /// `FeelingTag`'s frozen token.
    var tag: String
    var at: Date
}

/// A breathing session done to its end. Nothing about one ended early, and nothing about grounding, is ever recorded.
nonisolated struct WatchBreath: Codable, Hashable, Sendable, Identifiable {
    /// The two patterns, by the iPhone's frozen tokens (`BreathingPreset.id`).
    enum Pattern: String, CaseIterable, Sendable {
        case box, relax
    }

    var id: UUID
    /// ``Pattern``'s token.
    var pattern: String
    var minutes: Int
    var endedAt: Date

    /// How long a session may be, in minutes.
    static let lengths = 1...3

    /// When it was done, or nil for one that makes no sense.
    var interval: DateInterval? {
        guard Self.lengths.contains(minutes) else { return nil }
        return DateInterval(start: endedAt.addingTimeInterval(-60 * Double(minutes)), end: endedAt)
    }
}

/// The body of a ``WatchLink/Kind/logged`` message: everything the watch holds that the iPhone has not said it has, in the
/// order it was made. The whole of it each time, so nothing can arrive out of its order.
nonisolated struct WatchLoggedBody: Codable, Hashable, Sendable {
    var water: [WatchWaterTap]?
    var feelings: [WatchFeeling]?
    var breaths: [WatchBreath]?

    /// The most of each the watch keeps, and so the most one message holds.
    static let mostTaps = 256
    static let mostFeelings = 60
    static let mostBreaths = 60

    var isEmpty: Bool { (water ?? []).isEmpty && (feelings ?? []).isEmpty && (breaths ?? []).isEmpty }

    /// Whether it holds no more than a watch keeps.
    var isSound: Bool {
        (water ?? []).count <= Self.mostTaps && (feelings ?? []).count <= Self.mostFeelings
            && (breaths ?? []).count <= Self.mostBreaths
    }

    /// When the newest of it was made. The same things are so always written to the same bytes.
    var madeAt: Date {
        ((water ?? []).map(\.at) + (feelings ?? []).map(\.at) + (breaths ?? []).map(\.endedAt)).max()
            ?? Date(timeIntervalSince1970: 0)
    }
}

/// Where a feeling goes among a day's entries, as `FernletStore.logQuickMood` would have filed it when it was tapped: a
/// second tap changes the first in place, a written entry keeps its place after it, and a tap that comes late never
/// changes a newer one.
nonisolated enum WatchFeelingRule {
    /// What to do with a feeling.
    enum Place: Equatable, Sendable {
        /// Change the check-in at this place, or only note that it was tapped again when it says the same.
        case change(Int)
        /// Put a new check-in at this place.
        case insert(Int)
        /// A newer check-in stands in its place, or it is there already.
        case leave
    }

    /// The place of `feeling` among `entries`, in their order. `changedAt` says when a check-in last changed in place,
    /// which its date does not.
    static func place(of feeling: WatchFeeling, among entries: [JournalEntry], changedAt: (UUID) -> Date?) -> Place {
        guard !entries.contains(where: { $0.id == feeling.id }) else { return .leave }
        let place = (entries.lastIndex { $0.date <= feeling.at }).map { $0 + 1 } ?? 0
        if place < entries.count, isCheckIn(entries[place]) { return .leave }
        guard place > 0, isCheckIn(entries[place - 1]) else { return .insert(place) }
        let before = entries[place - 1]
        if let changed = changedAt(before.id), changed > feeling.at { return .leave }
        return .change(place - 1)
    }

    private static func isCheckIn(_ entry: JournalEntry) -> Bool { entry.isQuickMood && entry.text.isEmpty }
}
