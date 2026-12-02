import Foundation

/// The words the Private books' shared pieces add. Each book's own words (its header, its bar's labels, its
/// arrows' names) come from the page that draws it.
nonisolated enum PrivateBookCopy {
    /// "Pages": VoiceOver's name for the bar under a book, unless the book gives its own. The passport's line,
    /// so the catalog gains no key.
    static let pages = PassportBookCopy.pages
}
