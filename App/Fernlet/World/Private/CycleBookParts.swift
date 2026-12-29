import FernletLook
import FernletUI
import PrivateHealthStore
import SwiftUI

/// The month grid on a Cycle page (owner, 2026-12-02): the weekday initials, then the calendar's own day cells
/// (``CycleCalendarCell`` over ``CycleMonthModel``) with their fills, the heart for intimacy and their spoken
/// labels. It has no month title and no arrows: the bar under the book turns the month.
///
/// As in the shared month card, the initials and the blank cells before day 1 are hidden from VoiceOver, on
/// the contract that each cell names its own weekday (`CycleMonthCell.accessibilityLabel`). A past or present
/// day reports a tap; a future day and a blank do nothing.
struct CycleBookMonthGrid: View {
    let model: CycleMonthModel
    let onDayTapped: (Date) -> Void
    @Environment(\.fernletFramedLook) private var look

    /// Between cells: tighter than the card's, for the page's narrower column.
    private static var gap: CGFloat { 4 }

    var body: some View {
        // Not lazy: a month is at most 49 cells, and a lazy grid tears down the rows larger text pushes away.
        EqualColumnGrid(columns: 7, horizontalSpacing: Self.gap, verticalSpacing: Self.gap) {
            ForEach(Array(model.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                Text(verbatim: symbol)
                    .font(PassportBookType.heading)
                    .foregroundStyle(PassportBookPalette.dim)
                    .accessibilityHidden(true)
            }
            ForEach(Array(model.cells.enumerated()), id: \.offset) { _, cell in
                CycleCalendarCell(cell: cell) {
                    guard let date = cell.date, !cell.isFuture else { return }
                    onDayTapped(date)
                }
                .accessibilityHidden(cell.day == nil)
            }
        }
        // An everyday cell's wash is the paper's low tone: on the book's page that is the page's own.
        .environment(\.fernletFramedLook, look?.onBookPaper())
        // Seven columns of the page hold a two-digit numeral up to the first accessibility size; past it the
        // numeral would be cut short. The grid stops growing there, as the passport's pages do, and every
        // cell's spoken label still says the whole day.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

private extension FernletFramedLook {
    /// The look with its recessed tone taken from the book's paper, so a plain past day reads on the page in
    /// both appearances (the panel's own low tone is the dark page's colour).
    func onBookPaper() -> FernletFramedLook {
        var look = self
        look.paperLow = PassportBookPalette.paper2
        return look
    }
}

/// The key under a Cycle page's grid: the three flow swatches while the period half shows, the heart and
/// "Intimacy" while the intimacy half shows. A hidden half leaves no trace. It wraps onto new rows at larger
/// text sizes.
struct CycleBookLegend: View {
    let showsFlow: Bool
    let showsIntimacy: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        FlowLayout(spacing: 12) {
            if showsFlow {
                // The swatch names come from the flow fork the cells and the log sheet use.
                ForEach([
                    (Color.dustyRose.opacity(0.22), PeriodFlowLevel.light),
                    (Color.dustyRose.opacity(0.40), PeriodFlowLevel.medium),
                    (Color.dustyRose.opacity(0.60), PeriodFlowLevel.heavy)
                ], id: \.1) { color, level in
                    PrivateLegendSwatch(fill: color, label: Text(verbatim: level.displayName))
                }
            }
            if showsIntimacy {
                HStack(spacing: 4) {
                    if look != nil {
                        WorldSpriteView(sprite: WorldSprites.heartSm, scale: 2)
                    } else {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 8))
                            .foregroundStyle(Color.terracotta)
                            .accessibilityHidden(true)
                    }
                    Text("Intimacy")
                        .font(look != nil ? FernletFramedFont.rowDetail.weight(.medium) : .fernlet(.labelSmall))
                        .foregroundStyle(look?.dim ?? Color.slate)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

/// The forecast under this month's title: "Likely next period", the date range, the confidence chip and
/// "Cycles tracked: n", laid straight on the page. Shown only when the page's conditions allow
/// (``CycleBookPart/forecast``).
struct CycleBookForecast: View {
    let prediction: CyclePrediction

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Likely next period")
                .font(PassportBookType.rowSmall)
                .foregroundStyle(PassportBookPalette.dim)
                .fernletWrappingText()
            // Side by side while both fit; the chip drops under the dates when they do not.
            SpreadOrStackLayout(spacing: 4, minimumGap: 8) {
                Text(verbatim: formattedRange(prediction.likelyStartRange))
                    .font(PassportBookType.count)
                    .foregroundStyle(PassportBookPalette.text)
                    .fernletWrappingText()
                Text(verbatim: confidenceLabel(for: prediction.confidence))
                    .font(PassportBookType.heading)
                    .foregroundStyle(PassportBookPalette.moss)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(PassportBookPalette.moss.opacity(0.16), in: Capsule())
            }
            Text("Cycles tracked: \(prediction.cyclesObserved)")
                .font(PassportBookType.rowSmall)
                .foregroundStyle(PassportBookPalette.dim)
                .fernletWrappingText()
        }
    }

    /// The likely start window, each end already localized by `formatted`. The range is a key so a
    /// translator owns the dash and the order.
    private func formattedRange(_ range: ClosedRange<Date>) -> String {
        let start = range.lowerBound.formatted(.dateTime.month(.abbreviated).day())
        guard !Calendar.current.isDate(range.lowerBound, inSameDayAs: range.upperBound) else { return start }
        let end = range.upperBound.formatted(.dateTime.month(.abbreviated).day())
        return String(localized: "cycle.prediction.range", defaultValue: "\(start) – \(end)",
                      comment: "Predictions card: the likely window for the next period, e.g. 'Oct 3 – Oct 7'. Arguments: the first and last day.")
    }

    /// The confidence chip's words, resolved here because the chip draws an already-final string.
    private func confidenceLabel(for confidence: Double) -> String {
        if confidence < 0.4 {
            return String(localized: "cycle.prediction.confidence.low", defaultValue: "Low confidence",
                          comment: "Predictions card chip: the next-period prediction is uncertain")
        }
        if confidence < 0.7 {
            return String(localized: "cycle.prediction.confidence.building", defaultValue: "Building confidence",
                          comment: "Predictions card chip: the prediction is getting more reliable as cycles are logged")
        }
        return String(localized: "cycle.prediction.confidence.high", defaultValue: "High confidence",
                      comment: "Predictions card chip: the next-period prediction is reliable")
    }
}

/// The two average lines near the foot of this month's page: the average cycle length and how much the cycles
/// vary. Shown with the forecast (``CycleBookPart/averages``).
struct CycleBookAverages: View {
    let prediction: CyclePrediction

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Average cycle length: \(prediction.averageCycleLength) days")
                .font(PassportBookType.body)
                .foregroundStyle(PassportBookPalette.text)
                .fernletWrappingText()
            // Automatic grammar agreement: a 1-day variation read "±1 days" in English.
            Text("Your cycles vary by about ±^[\(prediction.variationDays) day](inflect: true).")
                .font(PassportBookType.rowSmall)
                .foregroundStyle(PassportBookPalette.dim)
                .fernletWrappingText()
        }
    }
}

/// A small heading inside a Cycle page ("RECENT EVENTS"): the passport's small capitals in moss. A header for
/// VoiceOver's rotor. Pass ordinary case; it is uppercased here.
struct CycleBookCaption: View {
    let text: Text

    var body: some View {
        text
            .font(PassportBookType.heading)
            .tracking(1.5)
            .textCase(.uppercase)
            .foregroundStyle(PassportBookPalette.moss)
            .fernletWrappingText()
            .accessibilityAddTraits(.isHeader)
    }
}

/// A list of logged days on a Cycle page ("Recent events", "Logged in November"): a hairline, then the date in
/// bold and what was logged ("Medium · Cramps, Fatigue"). At the accessibility text sizes the two stack. Each
/// row is one VoiceOver element.
struct CycleBookEventRows: View {
    let entries: [CycleDayEntry]
    /// The date column's least width, so the second column lines up down the list; it grows with the text.
    @ScaledMetric(relativeTo: .footnote) private var dateColumn: CGFloat = 78

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(entries) { entry in
                PassportBookPalette.rule.frame(height: 1)
                    .accessibilityHidden(true)
                AdaptiveStack(spacing: 8, horizontalAlignment: .leading, verticalAlignment: .firstTextBaseline) {
                    Text(verbatim: entry.date.formatted(.dateTime.month(.abbreviated).day()))
                        .font(PassportBookType.rowName)
                        .foregroundStyle(PassportBookPalette.text)
                        .frame(minWidth: dateColumn, alignment: .leading)
                    detail(of: entry)
                        .font(PassportBookType.body)
                        .foregroundStyle(PassportBookPalette.text)
                        .fernletWrappingText()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 7)
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// The flow word, then the day's symptoms as the locale lists them.
    private func detail(of entry: CycleDayEntry) -> Text {
        let flow = entry.flowDisplayName
        let symptoms = entry.symptomFlags.map(\.displayName)
        guard !symptoms.isEmpty else { return Text(verbatim: flow) }
        return Text("\(flow) · \(symptoms.formatted(.list(type: .and, width: .narrow)))")
    }
}

/// A small framed note on a Cycle page (the one-time tip): its parts stacked at the leading edge inside the
/// books' note frame (``PrivateBookNoteFrame``). Only a note is framed; a section of the page never is.
struct CycleBookNote<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) { content }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .privateBookNote()
    }
}
