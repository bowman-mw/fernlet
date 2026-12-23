import RelevanceKit
import SwiftUI
import WidgetKit

/// One moment of a piece.
struct WatchPieceEntry: TimelineEntry {
    let date: Date
    /// What the watch knows then. Nil draws the piece without a number, a state or a name: in Apple's stand-in for a piece,
    /// which watchOS also shows in place of the real one, and when the file cannot be opened yet.
    let today: WatchToday?

    /// Nothing known. Never a sample that could be taken for the person's own.
    static func unknown(at date: Date) -> WatchPieceEntry { WatchPieceEntry(date: date, today: nil) }

    init(date: Date, today: WatchToday?) {
        self.date = date
        self.today = today
    }

    init(_ shared: WatchShared, at date: Date) { self.init(date: date, today: shared.today(at: date)) }

    /// "Winding down": the half hour before bedtime.
    var isWindingDown: Bool { today?.bedtime.isWindingDown(at: date) ?? false }
}

/// Reads the shared file for one piece, with an entry for each moment the piece says something else by itself: midnight,
/// falling asleep, waking, the half hour before bedtime. Everything else comes with a reload the watch app asks for.
struct WatchPieceProvider: TimelineProvider {
    let piece: WatchPiece
    /// When to look again at a file that could not be opened: the watch was not unlocked since it started.
    private static let lookAgain: TimeInterval = 900

    func placeholder(in context: Context) -> WatchPieceEntry { .unknown(at: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (WatchPieceEntry) -> Void) {
        let now = Date()
        completion(WatchWater.shared().map { WatchPieceEntry($0, at: now) } ?? .unknown(at: now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchPieceEntry>) -> Void) {
        let now = Date()
        guard let shared = WatchWater.shared() else {
            completion(Timeline(entries: [.unknown(at: now)], policy: .after(now.addingTimeInterval(Self.lookAgain))))
            return
        }
        // The control has no timeline of its own. This one is made anew after midnight, so the control's count of yesterday
        // goes with the piece's.
        if piece == .water { ControlCenter.shared.reloadControls(ofKind: WatchPiece.waterControl) }
        let changes = piece.changes(shared, after: now)
        completion(Timeline(entries: ([now] + changes).map { WatchPieceEntry(shared, at: $0) }, policy: changes.isEmpty ? .never : .atEnd))
    }

    /// When the Smart Stack may bring the card up by itself: Breathe in the half hour before bedtime, and the others never,
    /// so they cannot feel like a nudge (pick E).
    func relevance() async -> WidgetRelevance<Void> {
        guard piece == .breathe, let shared = WatchWater.shared() else { return WidgetRelevance([]) }
        let windows = WatchBedtime(shared.list).windDowns(after: Date(), nights: WatchPiece.suggestedNights)
        // Not `.scheduled`: that one asks for more attention, "important content or requires action".
        return WidgetRelevance(windows.map { WidgetRelevanceAttribute(context: .date(interval: $0, kind: .default)) })
    }
}
