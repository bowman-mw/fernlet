// FeelingWords.swift
// FernletDomainWords
//
// The six moods' labels. In this module, with their own string catalog, so the Apple Watch draws them without linking
// the domain model (2027-01-01). The tokens themselves are in FernletDomainCore (`FeelingTag.swift`).

import FernletDomainCore
import Foundation

/// The words for `FeelingTag`, whose cases and frozen raw values live in `FernletDomainCore`.
extension FeelingTag {
    /// The localized mood-chip label.
    ///
    /// Was `rawValue.capitalized`, which cannot be localized at all — it is the token wearing a
    /// coat of paint. `rawValue` is FROZEN: it is the value stored in the sealed journal column,
    /// the `MemoryNote` category, the parked-token side channel's vocabulary, AND the
    /// accessibility identifier the UI-test suite selects mood chips by. Only this is text a
    /// person reads.
    ///
    /// A mood describes the person who logged it, so Spanish agrees "Quiet" and "Tired" with them
    /// (*Tranquila*, *Cansada*): those two resolve through ``AddressedCopy`` for `address`, the
    /// effective profile's `BiologicalSex.termOfAddress` (a view's `fernletTermOfAddress`). The
    /// other four read the same for everyone and stay plain keys. A label spliced into a longer
    /// sentence (the journal calendar cell's spoken line) is this inflected `String`, so the word
    /// agrees there too.
    public func label(addressing address: TermOfAddress) -> String {
        switch self {
        case .bright:
            String(localized: "feeling.bright", defaultValue: "Bright", bundle: .module,
                   comment: "Journal mood tag: the brightest of the six moods")
        case .good:
            String(localized: "feeling.good", defaultValue: "Good", bundle: .module,
                   comment: "Journal mood tag: a good day")
        case .neutral:
            String(localized: "feeling.neutral", defaultValue: "Neutral", bundle: .module,
                   comment: "Journal mood tag: neither good nor bad")
        case .quiet:
            AddressedCopy.string(LocalizedStringResource("feeling.quiet", defaultValue: "Quiet", bundle: .module,
                                                         comment: "Journal mood tag: a subdued, low-key day"),
                                 addressing: address)
        case .tired:
            AddressedCopy.string(LocalizedStringResource("feeling.tired", defaultValue: "Tired", bundle: .module,
                                                         comment: "Journal mood tag: a tired day"),
                                 addressing: address)
        case .hard:
            String(localized: "feeling.hard", defaultValue: "Hard", bundle: .module,
                   comment: "Journal mood tag: the hardest of the six moods")
        }
    }
}
