import Foundation
import FernletDomainModel

// Apart from WatchLogged.swift, and in the iPhone app's own folder: this rule reads the journal, which only the iPhone
// has. The watch and its widgets compile WatchLogged.swift and never this file, so neither needs the journal's types.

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
