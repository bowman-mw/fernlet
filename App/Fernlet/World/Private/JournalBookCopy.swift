import Foundation

/// The words the Journal book adds (owner, 2026-12-02). Everything else on its pages is the journal's own
/// wording, read from the catalog by the keys the screen always used.
nonisolated enum JournalBookCopy {
    /// "The whole day": the quiet link at the foot of a page, which pushes the day page.
    static let wholeDay = LocalizedStringResource("The whole day",
                                                  comment: "Journal book: the link at the foot of a day's page that opens that whole day (score, meals, movement, water, rest, care)")
    /// "Previous day": VoiceOver's and Voice Control's name for the bar's ‹.
    static let previousDay = LocalizedStringResource("Previous day",
                                                     comment: "Journal book: VoiceOver and Voice Control name of the arrow that turns to the day before")
    /// "Next day": VoiceOver's and Voice Control's name for the bar's ›.
    static let nextDay = LocalizedStringResource("Next day",
                                                 comment: "Journal book: VoiceOver and Voice Control name of the arrow that turns to the day after")
    /// "Today": the bar's middle on today's page, and its VoiceOver label and Voice Control name there (the
    /// journal's own key).
    static let today = LocalizedStringResource("Today")

    /// "Opens the month": VoiceOver's hint on the bar's middle, whose label is the day shown.
    static let opensMonth = LocalizedStringResource("Opens the month",
                                                    comment: "Journal book: VoiceOver hint on the middle of the bar under the book, which shows the day and opens the month calendar")

    /// The words a Voice Control user sees in the bar's middle on another day's page ("Sat, Nov 28"), as a
    /// name: the date is already in the reader's language, so it passes through the catalog's "%@".
    static func shown(_ date: String) -> LocalizedStringResource {
        LocalizedStringResource("\(date)")
    }
}
