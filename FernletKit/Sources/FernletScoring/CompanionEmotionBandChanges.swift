import Foundation
import FernletDomainModel

/// A moment the day's DRAWN band changes on its own: from ``at`` on, the companion's band is ``state``.
///
/// What a friend's gold heart fading looks like to the emotion engine (state map `companion-emotion#2`,
/// owner's pick 2026-12-01: the feeling reads the band that is drawn). A gold heart lifts the drawn band
/// while it lasts (`GoldHeartRules`), so when it fades the band can drop — Okay back to Tired — and the
/// feeling has to drop with it, at that instant, on the widget too, where no app is running to recompute.
public nonisolated struct CompanionBandChange: Equatable, Sendable {
    /// The instant the band changes, on a whole second.
    public let at: Date
    /// The band from that instant on.
    public let state: CompanionState

    public init(at: Date, state: CompanionState) {
        self.at = at
        self.state = state
    }
}

extension CompanionEmotionEngine {
    /// The most band changes one timeline follows (R2): a gold heart's end each, and there are at most
    /// two gold hearts; the rest are dropped.
    public static let maxBandChanges = 4

    /// The emotion across the day containing `date`, as ``timeline(for:dayContaining:calendar:)``, with the
    /// band changing at each of `bandChanges`: up to the first change the feeling reads `inputs.state`, and
    /// from each change on it reads that change's band.
    ///
    /// A change at or before the day's start sets the band for the whole day; one on or after the next local
    /// midnight is dropped, because past midnight only the clock is known and the band no longer shows. With
    /// no change left this is exactly ``timeline(for:dayContaining:calendar:)``.
    ///
    /// - Parameters:
    ///   - inputs: The inputs, with the band drawn at the day's start. Pass `widgetSafe` inputs for the widget.
    ///   - date: Any instant of the day.
    ///   - bandChanges: When the drawn band changes, in any order.
    ///   - calendar: The calendar the day is read in.
    /// - Returns: The moments, one per change of feeling, at most ``maxTimelineMoments`` plus ``maxBandChanges``.
    public static func timeline(for inputs: CompanionEmotionInputs, dayContaining date: Date,
                                bandChanges: [CompanionBandChange],
                                calendar: Calendar = .current) -> [CompanionEmotionMoment] {
        let dayStart = calendar.startOfDay(for: date)
        let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        var first = inputs
        var segments: [(from: Date, inputs: CompanionEmotionInputs)] = []
        for change in bandChanges.sorted(by: { $0.at < $1.at }).prefix(maxBandChanges) {
            if change.at <= dayStart {
                first.state = change.state
            } else if change.at < nextDayStart {
                var next = segments.last?.inputs ?? first
                next.state = change.state
                segments.append((change.at, next))
            }
        }
        let base = timeline(for: first, dayContaining: date, calendar: calendar)
        guard !segments.isEmpty else { return base }
        return spliced(base: base, segments: segments, dayContaining: date, nextDayStart: nextDayStart,
                       calendar: calendar)
    }

    /// `base` up to the first segment, then each segment's own timeline from its start to the next one's,
    /// with a moment at each segment's start, and repeats of the same feeling dropped (the moment at the
    /// next midnight is always kept, as ``timeline(for:dayContaining:calendar:)`` keeps it).
    static func spliced(base: [CompanionEmotionMoment], segments: [(from: Date, inputs: CompanionEmotionInputs)],
                        dayContaining date: Date, nextDayStart: Date,
                        calendar: Calendar) -> [CompanionEmotionMoment] {
        assert(!segments.isEmpty, "a splice needs a segment")
        var raw = base.filter { $0.at < segments[0].from }
        for (index, segment) in segments.enumerated() {
            let until = index + 1 < segments.count ? segments[index + 1].from : nil
            raw.append(CompanionEmotionMoment(at: segment.from,
                                              emotion: emotion(for: segment.inputs, at: segment.from, calendar: calendar)))
            let own = timeline(for: segment.inputs, dayContaining: date, calendar: calendar)
            raw += own.filter { moment in moment.at > segment.from && until.map { moment.at < $0 } ?? true }
        }
        var moments: [CompanionEmotionMoment] = []
        for moment in raw.prefix(maxTimelineMoments * 3) {
            if let last = moments.last, last.emotion == moment.emotion, moment.at != nextDayStart { continue }
            moments.append(moment)
        }
        return Array(moments.prefix(maxTimelineMoments + maxBandChanges))
    }
}
