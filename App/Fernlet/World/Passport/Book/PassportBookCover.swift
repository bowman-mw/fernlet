import SwiftUI

/// The colours of a book's cover and what its closed face carries. The passport's pieces (``PassportCoverBoard``,
/// ``PassportCoverFace``) read them from the environment, so another book can be drawn with the same pieces in its
/// own colour (the Private books, ``PrivateBookCover``). The default, ``passport``, is Sprout's passport exactly.
nonisolated struct PassportBookCoverColors: Equatable, Sendable {
    /// The cover's face.
    let cover: Color
    /// The light along its top edge.
    let high: Color
    /// The shade of the spine band and the bottom edge.
    let low: Color
    /// Whether the closed face carries the passport's letters, ring, name and chip. Without them it is the plain
    /// board with its gold stitching, hidden from VoiceOver.
    let showsEmblem: Bool

    /// Sprout's passport: green, with its letters and emblem.
    static let passport = PassportBookCoverColors(cover: PassportBookPalette.cover, high: PassportBookPalette.coverHigh,
                                                  low: PassportBookPalette.coverLow, showsEmblem: true)
}

/// What is printed on a page's paper under its content (``PassportPagePaper``).
nonisolated enum PassportPagePrint: Sendable {
    /// The passport's faint wave print (off with Increase Contrast).
    case security
    /// Plain paper.
    case none
}

extension EnvironmentValues {
    /// The cover the passport's pieces draw; Sprout's passport unless a book sets its own.
    @Entry var passportBookCover = PassportBookCoverColors.passport
    /// The print on the pages' paper; the passport's security print unless a book turns it off.
    @Entry var passportPagePrint = PassportPagePrint.security
}
