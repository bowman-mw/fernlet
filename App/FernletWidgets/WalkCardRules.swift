// WalkCardRules.swift
// FernletWidgets  —  compiled into BOTH the Fernlet app target AND the FernletWidgets extension.
//
// The walk card's rules, all pure (hike Live Activity step 2, 2026-12-30): how a walk's numbers become the
// card's snapshot (`WalkCardState`), the words the card shows for them (`WalkCardText`), and when the app
// may redraw it (`WalkCardRule`). The app uses the same words to decide a redraw that the widget uses to draw,
// so the card is redrawn exactly when something a person can read has changed.

import Foundation

/// A walk's numbers as the card's snapshot.
nonisolated enum WalkCardState {
    /// The most heights the hill picture carries (the system keeps a snapshot small).
    static let maxColumns = 48
    /// The fewest known heights that make a hill worth drawing.
    static let minProfileHeights = 8
    /// The least height, in metres, the picture's full scale stands for, so a flat walk's few metres of
    /// wavering do not draw as a mountain.
    static let minSpan = 20.0

    /// The snapshot for a walk `metres` long whose points have `altitudes` (one per point, nil without one),
    /// with `climb` as the recorder counts it (nil until it can be trusted).
    ///
    /// A number that is not finite or is below zero is never shown: the distance falls to 0, the climb to none.
    /// The hill is drawn only with a climb.
    static func make(kind: WalkActivityAttributes.Kind, metres: Double, climb: (up: Double, down: Double)?,
                     altitudes: [Double?], phase: WalkActivityAttributes.ContentState.Phase = .walking,
                     ended: Date? = nil) -> WalkActivityAttributes.ContentState {
        let length = metres.isFinite ? max(metres, 0) : 0
        var known: (up: Double, down: Double)?
        if let climb, climb.up.isFinite, climb.down.isFinite, climb.up >= 0, climb.down >= 0 { known = climb }
        return WalkActivityAttributes.ContentState(
            kind: kind, metres: length, up: known?.up, down: known?.down,
            profile: known == nil ? [] : profile(altitudes), phase: phase, ended: phase == .done ? ended : nil)
    }

    /// `altitudes` as at most ``maxColumns`` heights from 0 (the lowest) to 255 (the highest): the known
    /// heights in order, in equal runs, each run's mean. Empty with fewer than ``minProfileHeights`` known.
    ///
    /// Bounded: one pass over the heights (a line stops at 50,000 points) and at most 48 columns.
    static func profile(_ altitudes: [Double?]) -> [UInt8] {
        let known = altitudes.compactMap { $0 }.filter(\.isFinite)
        guard known.count >= minProfileHeights else { return [] }
        let columns = min(maxColumns, known.count)
        var means: [Double] = []
        means.reserveCapacity(columns)
        for column in 0..<columns {
            let from = column * known.count / columns
            let to = max(from + 1, (column + 1) * known.count / columns)
            let run = known[from..<min(to, known.count)]
            means.append(run.reduce(0, +) / Double(max(run.count, 1)))
        }
        guard let low = means.min(), let high = means.max() else { return [] }
        let span = max(high - low, minSpan)
        return means.map { UInt8(max(0, min(255, (($0 - low) / span * 255).rounded()))) }
    }
}

/// The card's words for a walk's numbers: the app's own outdoor forms ("2.4 mi", "840 ft"), which the widget
/// extension cannot reach, so they are written again here and a test holds the two together.
nonisolated enum WalkCardText {
    /// Metres in a mile.
    static let metresPerMile = 1.609344 * 1_000

    /// "2.4 mi", or "3.9 km": one decimal, two under a tenth (`OutdoorDistance.text`).
    static func distance(metres: Double, imperial: Bool, locale: Locale, wide: Bool = false) -> String {
        let length = metres.isFinite ? max(metres, 0) : 0
        let value = imperial ? length / metresPerMile : length / 1_000
        let digits = value > 0 && value < 0.095 ? 2 : 1
        return Measurement(value: value, unit: imperial ? UnitLength.miles : UnitLength.kilometers)
            .formatted(.measurement(width: wide ? .wide : .abbreviated, usage: .asProvided,
                                    numberFormatStyle: .number.precision(.fractionLength(digits))).locale(locale))
    }

    /// "840 ft", or "256 m", to the whole unit (`OutdoorWords.height`); nil for a height that isn't known.
    /// A known height of none reads "0 ft": the card says what was measured.
    static func height(metres: Double?, imperial: Bool, locale: Locale, wide: Bool = false) -> String? {
        guard let metres, metres.isFinite else { return nil }
        let stored = Measurement(value: max(metres, 0), unit: UnitLength.meters)
        let shown = imperial ? stored.converted(to: .feet) : stored
        return shown.formatted(.measurement(width: wide ? .wide : .abbreviated, usage: .asProvided,
                                            numberFormatStyle: .number.precision(.fractionLength(0))).locale(locale))
    }

    /// A measurement's number and its unit apart ("2.4" and "mi"), for the card's big number with a small
    /// unit; the whole text and no unit when there is no space between them.
    static func parts(_ text: String) -> (number: String, unit: String) {
        guard let gap = text.firstIndex(where: \.isWhitespace) else { return (text, "") }
        return (String(text[..<gap]), String(text[text.index(after: gap)...]))
    }

    /// The whole hours, minutes and seconds between two moments as "2:31:05"; "0:00:00" when they are out of
    /// order.
    static func elapsed(from start: Date, to end: Date, locale: Locale) -> String {
        let seconds = max(0, end.timeIntervalSince(start).rounded())
        return Duration.seconds(seconds.isFinite ? seconds : 0)
            .formatted(.time(pattern: .hourMinuteSecond).locale(locale))
    }

    /// Everything of `state` a person can read on the card, in one fixed order: what ``WalkCardRule`` compares.
    static func shown(_ state: WalkActivityAttributes.ContentState, imperial: Bool, locale: Locale) -> [String] {
        [state.kind.rawValue, state.phase.rawValue,
         distance(metres: state.metres, imperial: imperial, locale: locale),
         height(metres: state.up, imperial: imperial, locale: locale) ?? "",
         height(metres: state.down, imperial: imperial, locale: locale) ?? ""]
    }
}

/// When the app may redraw the walk card.
nonisolated enum WalkCardRule {
    /// The least time between two redraws while the walk records, in seconds.
    static let minimumGap: TimeInterval = 15
    /// How long after a redraw the card says "Paused", in seconds: the app has sent no news (it was closed, or
    /// the iPhone stopped it), as the workout card does.
    static let staleAfter: TimeInterval = 30 * 60
    /// How long the "done" card stays on the Lock Screen, in seconds.
    static let doneStays: TimeInterval = 30 * 60

    /// Whether `next` should be sent, given the snapshot the card shows now (`shown`, nil for none) and when
    /// that one was sent.
    ///
    /// The first snapshot always goes, and so does a change of phase (the end is never held back). Otherwise
    /// only when a text the card shows would change (the hill alone never redraws it), and no sooner than
    /// ``minimumGap`` after the last one. A clock that went backwards does not hold a redraw.
    static func shouldPost(_ next: WalkActivityAttributes.ContentState, over shown: WalkActivityAttributes.ContentState?,
                           postedAt: Date?, now: Date, imperial: Bool, locale: Locale) -> Bool {
        guard let shown, let postedAt else { return true }
        guard next.phase == shown.phase else { return true }
        guard WalkCardText.shown(next, imperial: imperial, locale: locale)
                != WalkCardText.shown(shown, imperial: imperial, locale: locale) else { return false }
        let waited = now.timeIntervalSince(postedAt)
        return waited < 0 || waited >= minimumGap
    }

    /// When a snapshot sent at `posted` goes stale: ``staleAfter`` later while the walk records; never once it
    /// is done (the totals stay true).
    static func staleDate(posted: Date, phase: WalkActivityAttributes.ContentState.Phase) -> Date? {
        phase == .walking ? posted.addingTimeInterval(staleAfter) : nil
    }

    /// The upper end of the card's ticking time: the system ends an activity after 8 hours and shows its last
    /// card for up to 4 more, so 12 hours on the clock is as far as it can ever be read.
    static func clockEnd(started: Date) -> Date {
        started.addingTimeInterval(12 * 60 * 60)
    }
}
