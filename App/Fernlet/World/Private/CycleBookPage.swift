import FernletLockUI
import FernletLook
import FernletUI
import PrivateHealthStore
import SwiftUI

/// Everything one month's page of the Cycle book draws, worked out from the month alone by
/// ``CycleTrackerView``. The book asks for two pages during a turn (the one left and the one reached), so a
/// page is a value of its month: nothing here reads "the month on screen".
///
/// Each list is already gated the way the screen gates it: empty while its half is hidden, so a page can only
/// draw what its conditions (``CycleBookConditions``) allow.
struct CycleBookPageContent {
    /// The book's name in the header row: "Cycle", or "Intimacy" when only that half shows
    /// (``PrivateHubSection/title(visibility:)``).
    let bookTitle: String
    /// The month this page is.
    let month: CycleBookMonth
    /// The page's title: the phase name or one of the two neutral lines on this month, the month's name on a
    /// past month.
    let headline: Text
    /// The pieces this page shows.
    let parts: Set<CycleBookPart>
    /// The month's cells.
    let grid: CycleMonthModel
    /// The prediction behind the forecast and the averages; nil while predictions are hidden or absent.
    let prediction: CyclePrediction?
    /// How many earlier cycle notes cannot be opened on this iPhone.
    let unopenableNotes: Int
    /// Whether "Remove them" is already running.
    let isRemovingNotes: Bool
    /// "How your phases tend to go": one finished sentence per trend.
    let trendLines: [String]
    /// "Recent events" (this month's page).
    let recentEvents: [CycleDayEntry]
    /// "Logged in November" (a past month's page).
    let monthEvents: [CycleDayEntry]
    /// The privacy line, naming only the visible halves.
    let privacy: Text
}

/// What a Cycle page's controls do. The page itself changes nothing: every tap goes back to
/// ``CycleTrackerView``, which owns the stores, the pushed day page and the sheets.
struct CycleBookActions {
    /// A past or present day in the grid was tapped.
    let openDay: (Date) -> Void
    /// "Remove them" on the earlier-notes note.
    let removeNotes: () -> Void
    /// "Not now" on the earlier-notes note.
    let hideNotes: () -> Void
    /// "Turn on" on the "Period-aware care" note.
    let turnOnPeriodAwareCare: () -> Void
    /// "Not now" on the "Period-aware care" note.
    let dismissPrimer: () -> Void
}

/// One month's page of the Cycle book (owner, 2026-12-02), on the book's paper with no card round a section.
///
/// Top to bottom: the header row ("CYCLE" or "INTIMACY", the month and year); the title, with the forecast under it on this
/// month; the earlier-notes note; the month grid and its legend; the "log 3 cycles" line; the one-time
/// "Period-aware care" note; "How your phases tend to go"; "Recent events" (or, on a past month, "Logged in
/// November"); the two average lines; the privacy line. The Log control is pinned at the foot. Which of these
/// show is ``CycleBookPageContent/parts``.
///
/// The title carries `screen.cycle`. The page has no side effects, so the turning leaf's copy of it draws the
/// same thing and does nothing.
struct CycleBookPage<Log: View>: View {
    private let content: CycleBookPageContent
    private let actions: CycleBookActions
    private let log: Log
    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo
    /// Whether this is the spread's left page.
    @Environment(\.privateBookPageIsLeft) private var isLeft

    init(content: CycleBookPageContent, actions: CycleBookActions, @ViewBuilder log: () -> Log) {
        self.content = content
        self.actions = actions
        self.log = log()
    }

    var body: some View {
        // The open iPhone Duo's spread (owner, 2026-12-14): the whole month on the left page, the rest on the right.
        let drawsMonth = duo.foldX == nil || isLeft, drawsRest = duo.foldX == nil || !isLeft
        PrivateBookPage(title: Text(verbatim: content.bookTitle), detail: Text(verbatim: content.month.title)) {
            if drawsMonth { lead }
            if drawsRest, shows(.earlierNotes) { earlierNotes }
            if drawsMonth {
                CycleBookMonthGrid(model: content.grid, onDayTapped: actions.openDay)
                CycleBookLegend(showsFlow: shows(.flowLegend), showsIntimacy: shows(.intimacyLegend))
            }
            if drawsRest { rest }
        } foot: {
            // The Log control keeps its own width at the trailing edge, as Write does in the journal; on a spread it is
            // the right page's.
            if drawsRest {
                log
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    /// Everything under the month: hints, trends, what was logged, the averages, and who sees it.
    @ViewBuilder
    private var rest: some View {
        if shows(.predictionHint) { line(Text("Log at least 3 cycles to see predictions.")) }
        if shows(.primer) { primer }
        if shows(.phaseTrends) { trends }
        if shows(.recentEvents) { recent }
        if shows(.monthEvents) { logged }
        if shows(.averages), let prediction = content.prediction {
            CycleBookAverages(prediction: prediction)
        }
        line(content.privacy)
    }

    private func shows(_ part: CycleBookPart) -> Bool {
        content.parts.contains(part)
    }

    /// The title and, on this month with a prediction, the forecast under it.
    private var lead: some View {
        VStack(alignment: .leading, spacing: 4) {
            PrivateBookTitle(content.headline)
                .accessibilityIdentifier("screen.cycle")
            if shows(.forecast), let prediction = content.prediction {
                CycleBookForecast(prediction: prediction)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A quiet line of the page (the "log 3 cycles" line, the privacy line).
    private func line(_ text: Text) -> some View {
        text
            .font(PassportBookType.rowSmall)
            .foregroundStyle(PassportBookPalette.dim)
            .fernletWrappingText()
    }

    /// "Some earlier cycle notes can't be opened here": the lock module's own card (its wording and its two
    /// identifiers live there), framed as a note of the page.
    private var earlierNotes: some View {
        FernletUnopenableEntriesCard(
            counts: FernletUnopenableEntryCounts(cycleEntries: content.unopenableNotes),
            isWorking: content.isRemovingNotes,
            wording: .earlierCycleNotes,
            onRemove: actions.removeNotes,
            onNotNow: actions.hideNotes
        )
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(WorldPalette.ink, lineWidth: 1.5))
    }

    /// The one-time "Period-aware care" note and its two buttons.
    private var primer: some View {
        CycleBookNote {
            HStack(spacing: 8) {
                WorldSpriteView(sprite: WorldSprites.star, scale: 2)
                Text("Period-aware care")
                    .font(PrivateBookType.noteTitle)
                    .foregroundStyle(PassportBookPalette.text)
                    .fernletWrappingText()
                    .accessibilityAddTraits(.isHeader)
            }
            Text("Once you've logged a few cycles, Fernlet can gently soften your daily score on the phases that tend to be harder for you, and show a cycle chip and outlook on Home. It's optional, stays on this device, and never leaves the app.")
                .font(PassportBookType.rowSmall)
                .foregroundStyle(PassportBookPalette.dim)
                .fernletWrappingText()
            AdaptiveStack(spacing: 10, horizontalAlignment: .leading) {
                Button("Turn on", action: actions.turnOnPeriodAwareCare)
                    .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
                Button("Not now", action: actions.dismissPrimer)
                    .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
            }
        }
    }

    /// "How your phases tend to go": abstract sentences, no numbers.
    private var trends: some View {
        VStack(alignment: .leading, spacing: 5) {
            CycleBookCaption(text: Text("How your phases tend to go"))
            ForEach(Array(content.trendLines.enumerated()), id: \.offset) { _, sentence in
                Text(verbatim: sentence)
                    .font(PassportBookType.body)
                    .foregroundStyle(PassportBookPalette.text)
                    .fernletWrappingText()
            }
        }
    }

    /// "Recent events": the newest logged days, or the empty line.
    private var recent: some View {
        VStack(alignment: .leading, spacing: 5) {
            CycleBookCaption(text: Text("Recent events"))
            if content.recentEvents.isEmpty {
                line(Text("No cycle events in the last 90 days."))
            } else {
                CycleBookEventRows(entries: content.recentEvents)
            }
        }
    }

    /// "Logged in November": what was logged in a past month, newest first.
    private var logged: some View {
        VStack(alignment: .leading, spacing: 5) {
            CycleBookCaption(text: Text(CycleBookCopy.logged(in: content.month.name)))
            CycleBookEventRows(entries: content.monthEvents)
        }
    }
}
