import FernletDomainModel
import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// What the controls on a Journal page do. The page only draws; the screen that owns the book (``JournalView``)
/// turns pages, raises sheets and pushes the day page.
struct JournalBookPageActions {
    /// A day in the week strip was tapped: turn to it (its day key).
    let turnTo: (String) -> Void
    /// "Write", or "How was today?" on an empty today: open the writing sheet.
    let write: () -> Void
    /// An entry was tapped: open it in the editor.
    let edit: (JournalEntry) -> Void
    /// "The whole day": push the day page.
    let wholeDay: () -> Void
    /// "Edit day" on a past day's page: open the day's edit sheet.
    let editDay: () -> Void
}

/// One day's page of the Journal book (owner, 2026-12-02), top to bottom: the header row ("Journal" and the
/// day's month and year), the week strip, the date as the page's title, on today's page the one-tap mood
/// row, then the day's entries on ruled lines that run to the foot of the page. The foot row holds "The whole
/// day" and, on today, Write; on a past day, Edit day.
///
/// It keeps nothing: the week's days and the day's entries are handed in, so the turning leaf's copy draws
/// exactly what the page does, and what was read is dropped by its owner when Private locks.
struct JournalBookDayPage: View {
    let store: FernletStore
    /// The page: days from today (0 is today).
    let offset: Int
    let todayKey: String
    /// The days the week strip reads its fills from (only this week's are looked at).
    let days: [String: FernletDay]
    /// The day's entries as a surface may show them, in the order they were written.
    let entries: [JournalEntry]
    /// The moment Home's looking-back card named, on the page it opened; nil on every other page.
    var ribbon: LookBackWindow?
    let actions: JournalBookPageActions
    @Environment(\.passportPageIsLeafCopy) private var isLeafCopy
    /// Which iPhone Duo screen this is; the iPhone layout everywhere else.
    @Environment(\.duoLayout) private var duo

    var body: some View {
        let date = JournalBookDays.date(at: offset, todayKey: todayKey)
        let isToday = offset == 0
        PrivateBookPage(title: Text("Journal"), detail: Text(verbatim: date.formatted(.dateTime.month(.wide).year()))) {
            if let ribbon { LookBackRibbon(window: ribbon) }
            // The open iPhone Duo has the whole month on the left page.
            if duo.foldX == nil {
                JournalBookWeekStrip(week: JournalBookWeek(shownDate: date, days: days, todayKey: todayKey),
                                     onPick: actions.turnTo)
            }
            dateTitle(date)
            if isToday {
                // One-tap mood check-in, straight on the paper: a tag-only entry, no writing required.
                QuickMoodRow(store: store)
            }
            JournalBookLines(listing: JournalBookListing(entries: entries, isToday: isToday),
                             onWrite: actions.write, onEdit: actions.edit)
        } foot: {
            JournalBookFoot(isToday: isToday, actions: actions)
        }
    }

    /// The date as the page's title ("Tuesday, December 1"), in the reader's own date format. It carries the
    /// screen's identifier, which the turning leaf's copy does not repeat.
    private func dateTitle(_ date: Date) -> some View {
        PrivateBookTitle(Text(verbatim: FernletDate.niceDate(for: date)))
            .accessibilityIdentifier(isLeafCopy ? "screen.journal.leaf" : "screen.journal")
    }
}

/// The week strip at the top of a Journal page: the weekday initials over the seven days of the shown day's
/// week, each drawn by the month calendar's own cell (``JournalCalendarCell``), so its fill, today's outline,
/// a future day's dimming and its spoken name are the calendar's. The day shown is ringed when it is not
/// today. A past day or today turns the book to it; a future day is off.
///
/// Seven cells share the page's width, so the strip stops growing at the largest standard text size and
/// shows a day large when it is held (the large content viewer).
struct JournalBookWeekStrip: View {
    let week: JournalBookWeek
    /// Turns to a day (its day key).
    let onPick: (String) -> Void

    var body: some View {
        EqualColumnGrid(columns: 7, horizontalSpacing: 5, verticalSpacing: 3) {
            ForEach(Array(week.symbols.enumerated()), id: \.offset) { _, symbol in
                // Seven single letters are noise to VoiceOver; each cell names its own weekday.
                Text(verbatim: symbol)
                    .font(PassportBookType.cellName)
                    .foregroundStyle(PassportBookPalette.dim)
                    .accessibilityHidden(true)
            }
            ForEach(Array(week.cells.enumerated()), id: \.offset) { _, cell in
                JournalCalendarCell(cell: cell) {
                    if let key = cell.dateKey, !cell.isFuture { onPick(key) }
                }
                .journalBookShownDay(week.marksAsShown(cell))
                .accessibilityShowsLargeContentViewer { Text(cell.day ?? 0, format: .number) }
                .accessibilityHidden(cell.day == nil)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

extension View {
    /// Marks a calendar cell as the day the Journal book is open at: a moss ring just inside the cell's edge,
    /// with a line of paper inside it so it reads on any fill, and the selected trait. Drawn inside the cell,
    /// so the page's scroll never clips it.
    func journalBookShownDay(_ isShown: Bool) -> some View {
        overlay {
            if isShown {
                let shape = RoundedRectangle(cornerRadius: 8)
                ZStack {
                    shape.strokeBorder(PassportBookPalette.moss, lineWidth: 2)
                    shape.inset(by: 2).strokeBorder(PassportBookPalette.paper, lineWidth: 1.5)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

/// The ruled lines of a Journal page: the day's entries, each its feeling on one line and its words on the
/// lines under it, or the one line a day without entries shows. The rules run on to the foot of the page in
/// every state. An entry opens the editor; "How was today?" opens the writing sheet.
struct JournalBookLines: View {
    let listing: JournalBookListing
    let onWrite: () -> Void
    let onEdit: (JournalEntry) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch listing {
            case .entries(let entries):
                ForEach(entries) { entry in
                    Button { onEdit(entry) } label: { JournalBookEntryLines(entry: entry) }
                        .buttonStyle(.plain)
                }
            case .invitation:
                Button(action: onWrite) { quietLine(Text("How was today?"), rows: 2) }
                    .buttonStyle(.plain)
            case .nothing:
                quietLine(Text("No journal entries"), rows: 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privateBookRuled()
    }

    /// A line in the quiet colour on the first rule. As a button it takes two rules' height, so its target is
    /// a finger tall while everything on the lines stays a whole number of rules.
    private func quietLine(_ text: Text, rows: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PrivateBookRuledText(text.foregroundStyle(PassportBookPalette.dim))
            if rows > 1 {
                Color.clear.frame(height: CGFloat(rows - 1) * PrivateBookRuling.pitch(for: typeSize))
            }
        }
        .contentShape(Rectangle())
    }
}

/// One journal entry on the ruled lines: a framed swatch in the feeling's colour and the feeling's name on
/// one line, then the words, each line of them on its own rule. An entry with no words keeps the journal's
/// two honest lines in the quiet colour (``JournalBookEntryWords``).
struct JournalBookEntryLines: View {
    let entry: JournalEntry
    /// The user's term of address, which the Quiet and Tired labels agree with.
    @Environment(\.fernletTermOfAddress) private var termOfAddress

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PrivateBookRuledRow {
                RoundedRectangle(cornerRadius: 2)
                    .fill(entry.tag.color)
                    .frame(width: 12, height: 12)
                    .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(WorldPalette.ink, lineWidth: 1.5))
                    .accessibilityHidden(true)
                Text(verbatim: entry.tag.label(addressing: termOfAddress))
            }
            PrivateBookRuledText(words)
            if !entry.emotions.isEmpty {
                PrivateBookRuledText(Text(verbatim: entry.emotions.joined(separator: ", "))
                    .foregroundStyle(PassportBookPalette.moss))
            }
        }
        .contentShape(Rectangle())
    }

    /// The entry's words, or the line that stands in for them.
    private var words: Text {
        switch JournalBookEntryWords(entry) {
        case .written(let text): Text(verbatim: text)
        case .quickMood: Text("A quick mood check-in.").foregroundStyle(PassportBookPalette.dim)
        case .sealed: Text("This entry is sealed.").foregroundStyle(PassportBookPalette.dim)
        }
    }
}

/// The foot row of a Journal page: on the left the quiet link "The whole day" with a pixel chevron
/// (``PrivateBookFootLink``); on the right Write on today's page ("New journal entry" to VoiceOver, as the journal's Write always was) or
/// Edit day with the pixel pen on a past day's. Side by side, or stacked at the accessibility text sizes.
struct JournalBookFoot: View {
    let isToday: Bool
    let actions: JournalBookPageActions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
        layout {
            PrivateBookFootLink(title: JournalBookCopy.wholeDay, sprite: WorldSprites.chevR, action: actions.wholeDay)
            if !stacked { Spacer(minLength: 8) }
            if isToday { writeButton } else { editDayButton }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var writeButton: some View {
        Button(action: actions.write) {
            PrivateBookPillLabel(sprite: WorldSprites.plus, onAccent: true, title: Text("Write"))
        }
        .buttonStyle(ActionPillButtonStyle(.primary, size: .small))
        .accessibilityLabel(Text("New journal entry"))
        // Voice Control answers to the drawn word first, then the longer spoken name.
        .accessibilityInputLabels([Text("Write"), Text("New journal entry")])
    }

    private var editDayButton: some View {
        Button(action: actions.editDay) {
            PrivateBookPillLabel(sprite: WorldSprites.pen, title: Text("Edit day"))
        }
        .buttonStyle(ActionPillButtonStyle(.secondary, size: .small))
    }
}

/// The day the Journal book's "Edit day" has open in ``DayEditSheet``: its key and the day as it stood when
/// the sheet was asked for, its journal words opened as the day page opens them. Dropped when Private locks.
struct JournalBookDayEdit: Identifiable {
    let dateKey: String
    let day: FernletDay

    var id: String { dateKey }
}
