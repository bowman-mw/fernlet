import FernletLook
import FernletUI
import LocalPersistence
import SwiftUI

/// The pure half of Trends' gathering card (owner-approved review, section 2 "Trends"): which
/// signals are ready for a card of their own, which wait in the gathering card, and the words each
/// waiting row says.
///
/// "Ready" reads the FROZEN value token: a signal is ready when its value is anything but
/// `"insufficient data"` (`DerivedSignalFactory`), the same literal the AI gate in
/// `LaunchPreparationService` compares, so the two never disagree about what is readable.
enum TrendsGathering {
    /// The frozen token a signal carries while it has too few days to be read.
    static let insufficientToken = "insufficient data"

    /// The signals that get a card of their own, in factory order.
    static func readySignals(_ signals: [DerivedSignalRecord]) -> [DerivedSignalRecord] {
        signals.filter { $0.value != insufficientToken }
    }

    /// The signals that fold into the gathering card, in factory order: every signal in
    /// `dayProgress` without a ready record. With no signals at all (nothing logged) that is all
    /// seven, at 0; an empty `dayProgress` falls back to the empty window's seven rows.
    static func waitingRows(signals: [DerivedSignalRecord], dayProgress: [SignalDayProgress]) -> [SignalDayProgress] {
        let ready = Set(readySignals(signals).map(\.signalName))
        let progress = dayProgress.isEmpty ? DerivedSignalFactory.dayProgress(from: []) : dayProgress
        return progress.filter { ready.contains($0.signalName) == false }
    }

    /// Whether a waiting row has all its days yet still cannot be read: a nutrient window whose
    /// meals carry too few details. Its line says so instead of what counts.
    static func lacksNutrientDetails(_ row: SignalDayProgress) -> Bool {
        row.signalName.hasPrefix("micronutrientGaps") && row.have >= row.need
    }

    /// The row's dim line: what counts toward the signal, or the nutrient-details note.
    static func detailLine(for row: SignalDayProgress) -> String {
        guard lacksNutrientDetails(row) == false else {
            return String(localized: "trends.gathering.notEnoughNutrientDetails",
                          defaultValue: "Not enough nutrient details on these meals yet.",
                          comment: "Trends, gathering card: a nutrients row whose days are all there, but whose meals carry too few vitamin and mineral details to read yet. Calm, no pressure.")
        }
        return whatCounts(for: row.signalName)
    }

    /// The day count on the right of a row, e.g. "1 of 2".
    static func countText(for row: SignalDayProgress) -> String {
        String(localized: "trends.gathering.count", defaultValue: "\(row.have) of \(row.need)",
               comment: "Trends, gathering card: how many days a trend has of the days it needs, e.g. '1 of 2'. Arguments: days it has, then days it needs.")
    }

    /// The row's one VoiceOver sentence, e.g. "Mood trend, 1 of 2 days with a journal mood."
    static func spokenLine(for row: SignalDayProgress) -> String {
        let title = SignalPresentation.title(for: row.signalName)
        guard lacksNutrientDetails(row) == false else {
            return String(localized: "trends.gathering.row.accessibilityNote",
                          defaultValue: "\(title), \(row.have) of \(row.need). \(detailLine(for: row))",
                          comment: "Trends, gathering card, VoiceOver: a nutrients row whose days are all there but whose meals lack details. Arguments: the trend's title, days it has, days it needs, then the sentence 'Not enough nutrient details on these meals yet.'")
        }
        return String(localized: "trends.gathering.row.accessibility",
                      defaultValue: "\(title), \(row.have) of \(row.need) \(whatCounts(for: row.signalName)).",
                      comment: "Trends, gathering card, VoiceOver: one trend still gathering days, e.g. 'Mood trend, 1 of 2 days with a journal mood.' Arguments: the trend's title, days it has, days it needs, then what counts as a day (e.g. 'days with a journal mood').")
    }

    /// What counts as a day toward each signal, worded to follow "1 of 2".
    static func whatCounts(for signalName: String) -> String {
        switch signalName {
        case "moodTrend":
            String(localized: "trends.gathering.counts.moodTrend", defaultValue: "days with a journal mood",
                   comment: "Trends, gathering card: what counts toward the Mood trend. Follows a count like '1 of 2'. Lowercase.")
        case "energyTrend":
            String(localized: "trends.gathering.counts.energyTrend", defaultValue: "days with sleep, a mood or a workout",
                   comment: "Trends, gathering card: what counts toward the Energy trend. Follows a count like '1 of 2'. Lowercase.")
        case "eatingPattern":
            String(localized: "trends.gathering.counts.eatingPattern", defaultValue: "days with a meal",
                   comment: "Trends, gathering card: what counts toward the Eating pattern. Follows a count like '1 of 2'. Lowercase.")
        case "progressionTrend":
            String(localized: "trends.gathering.counts.progressionTrend", defaultValue: "days with a workout",
                   comment: "Trends, gathering card: what counts toward Progression. Follows a count like '1 of 2'. Lowercase.")
        case "intensityReadiness":
            String(localized: "trends.gathering.counts.intensityReadiness", defaultValue: "a day with anything logged, in the last 3",
                   comment: "Trends, gathering card: what counts toward Readiness, which needs one day with anything logged among the last 3 days. Follows a count like '0 of 1'. Lowercase.")
        case "micronutrientGaps7Day":
            String(localized: "trends.gathering.counts.micronutrients7Day", defaultValue: "days with nutrient details, of the last 7",
                   comment: "Trends, gathering card: what counts toward 7-day nutrients: days among the last 7 whose meals carry vitamin and mineral details. Follows a count like '3 of 7'. Lowercase.")
        case "micronutrientGaps14Day":
            String(localized: "trends.gathering.counts.micronutrients14Day", defaultValue: "days with nutrient details, of the last 14",
                   comment: "Trends, gathering card: what counts toward 14-day nutrients: days among the last 14 whose meals carry vitamin and mineral details. Follows a count like '3 of 14'. Lowercase.")
        default:
            ""
        }
    }
}

/// Trends' one composition, shared by the World page and the sheet: the ready signals as today's
/// cards (``SignalDetailRow``) in factory order, then every signal still gathering days folded into
/// one ``TrendsGatheringCard`` at the bottom.
struct TrendsSignalList: View {
    let signals: [DerivedSignalRecord]
    let dayProgress: [SignalDayProgress]

    var body: some View {
        ForEach(TrendsGathering.readySignals(signals)) { signal in
            SignalDetailRow(signal: signal)
        }
        let waiting = TrendsGathering.waitingRows(signals: signals, dayProgress: dayProgress)
        if waiting.isEmpty == false {
            TrendsGatheringCard(rows: waiting)
        }
    }
}

/// The gathering card: one framed card titled "Not enough days yet", with a row per trend that is
/// still gathering days — its pixel icon, title, "1 of 2", what counts, and one square per day it
/// needs. Counts only, never dates, and no pressure words.
struct TrendsGatheringCard: View {
    let rows: [SignalDayProgress]
    @Environment(\.fernletFramedLook) private var environmentLook

    /// The framed look's tokens; the World look when a surface has not set one.
    private var look: FernletFramedLook { environmentLook ?? WorldTheme.framedLook }

    var body: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(String(localized: "trends.gathering.title", defaultValue: "Not enough days yet",
                                comment: "Trends: title of the one card that gathers every trend still short of days. Calm, no pressure."))
                        .font(FernletFramedFont.sheetTitle)
                        .foregroundStyle(look.text)
                        .fernletWrappingText()
                        .accessibilityAddTraits(.isHeader)
                    Text(String(localized: "trends.gathering.subtitle", defaultValue: "Each trend gets its own card once its squares fill.",
                                comment: "Trends, gathering card: the line under its title. Each row has one small square per day a trend needs; when they all fill, the trend moves to a card of its own."))
                        .font(FernletFramedFont.note)
                        .foregroundStyle(look.dim)
                        .fernletWrappingText()
                }
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        TrendsDashedRule(color: look.rule)
                    }
                    TrendsGatheringRow(row: row, look: look)
                }
            }
        }
    }
}

/// One trend in the gathering card. A single VoiceOver element that reads the whole row as one
/// sentence; the icon and the squares are hidden.
struct TrendsGatheringRow: View {
    let row: SignalDayProgress
    let look: FernletFramedLook

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            WorldSpriteView(sprite: WorldSignalCard.sprite(for: row.signalName), scale: 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(SignalPresentation.title(for: row.signalName))
                        .font(FernletFramedFont.rowTitle)
                        .foregroundStyle(look.text)
                        .fernletWrappingText()
                    Spacer(minLength: 8)
                    Text(TrendsGathering.countText(for: row))
                        .font(FernletFramedFont.rowValue)
                        .monospacedDigit()
                        .foregroundStyle(look.text)
                }
                Text(TrendsGathering.detailLine(for: row))
                    .font(FernletFramedFont.rowDetail)
                    .foregroundStyle(look.dim)
                    .fernletWrappingText()
                TrendsDaySquares(have: row.have, need: row.need, look: look)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(TrendsGathering.spokenLine(for: row)))
    }
}

/// One pixel-art square per day a trend needs, filled moss from the left by count (never by date)
/// and the paper's low tone after that, each in a 2-pt ink frame with sharp corners. Wraps onto more
/// lines when there are many (14). Decorative beside the count it repeats.
struct TrendsDaySquares: View {
    let have: Int
    let need: Int
    let look: FernletFramedLook
    /// About 11 pt at the default text size, growing with Dynamic Type.
    @ScaledMetric(relativeTo: .footnote) private var side: CGFloat = 11

    var body: some View {
        FlowLayout(spacing: 4) {
            ForEach(0..<max(need, 0), id: \.self) { index in
                Rectangle()
                    .fill(index < have ? WorldPalette.moss : look.paperLow)
                    .overlay(Rectangle().strokeBorder(look.ink, lineWidth: FernletFramedLook.frameWidth))
                    .frame(width: side, height: side)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The light dashed rule between the gathering card's rows. Decorative.
struct TrendsDashedRule: View {
    let color: Color

    var body: some View {
        TrendsHorizontalLine()
            .stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            .frame(height: 1.5)
            .accessibilityHidden(true)
    }
}

/// A horizontal line through the middle of its frame, for ``TrendsDashedRule``.
struct TrendsHorizontalLine: Shape {
    /// The line from the frame's left edge to its right, at mid-height.
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
