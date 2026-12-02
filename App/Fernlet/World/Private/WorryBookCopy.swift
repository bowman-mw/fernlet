import Foundation

/// The words the Worry box book adds or names once (owner, 2026-12-02). Everything else on its two pages is the
/// Worry box's existing copy, written where it is drawn, and the bar's arrows and "of 2" are the passport's
/// (``PassportBookCopy``).
nonisolated enum WorryBookCopy {
    /// "Set one down": page 1's name, in the page's header and in the bar under the book.
    static let setOneDown = LocalizedStringResource(
        "Set one down", comment: "Worry box book: the name of its first page, where a worry is written")
    /// "In the box": page 2's name, in the page's header and in the bar under the book.
    static let inTheBox = LocalizedStringResource(
        "In the box", comment: "Worry box book: the name of its second page, which lists the worries the box is keeping")
    /// The empty box's second line. The page to write on is the one before, so it no longer says "above".
    static let emptyDetail = LocalizedStringResource(
        "That's a good thing. Write one whenever something feels heavy.",
        comment: "Worry box book, second page: under 'The box is empty right now.'")
    /// "Keep it", on the strip that follows a release. Its own key since before the book: the bare words are
    /// also Move's "Remove workout?" answer, and the two may need different words in Spanish.
    static let keepIt = LocalizedStringResource(
        "worryBox.undo.keep", defaultValue: "Keep it",
        comment: "Worry Box undo strip: keeps a worry the user just released, before it is deleted for good")

    /// "Set down 2 days ago": under a kept worry, when it was written.
    static func setDown(_ when: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "Set down \(when)",
            comment: "Worry box book: under a kept worry, when it was written. The placeholder is a relative date such as '2 days ago' or 'yesterday'")
    }
}
