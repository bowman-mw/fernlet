import FernletDomainModel
import Foundation

/// The Stamp book's own copy. Every string resolves through the app's catalog; the counted ones reuse
/// the plural-ruled milestone keys (``MilestonesCopy``).
enum StampBookCopy {
    /// What lands next, under the dashed slot's “Next”: “a breathing break”.
    static func nextLabel(for kind: MilestoneEventKind) -> String {
        switch kind {
        case .journal: String(localized: "stampBook.next.journal", defaultValue: "a journal moment",
                              comment: "Stamp book: under 'Next' on the dashed keepsake slot, the next kind of care to land. Lowercase, a quiet noun phrase.")
        case .meal: String(localized: "stampBook.next.meal", defaultValue: "a noted meal",
                           comment: "Stamp book: under 'Next' on the dashed keepsake slot, the first logged meal. Lowercase noun phrase.")
        case .workout: String(localized: "stampBook.next.workout", defaultValue: "a workout on purpose",
                              comment: "Stamp book: under 'Next' on the dashed keepsake slot, the first logged workout. Lowercase noun phrase.")
        case .water: String(localized: "stampBook.next.water", defaultValue: "a well-watered day",
                            comment: "Stamp book: under 'Next' on the dashed keepsake slot, the first day the water target is met. Lowercase noun phrase.")
        case .breathing: String(localized: "stampBook.next.breathing", defaultValue: "a breathing break",
                                comment: "Stamp book: under 'Next' on the dashed keepsake slot, the first finished breathing exercise. Lowercase noun phrase.")
        case .worry: String(localized: "stampBook.next.worry", defaultValue: "a worry let go",
                            comment: "Stamp book: under 'Next' on the dashed keepsake slot, the first worry released from the Worry Box. Lowercase noun phrase.")
        case .resetBoundary: ""
        }
    }

    /// A medal's one VoiceOver sentence: the warm count, then its gifts when it has any.
    static func medalAccessibility(_ row: MilestoneRowModel) -> String {
        guard row.giftCount > 0 else { return row.headline }
        let gifts = MilestonesCopy.giftsOnShelf(row.giftCount)
        return String(localized: "stampBook.medal.accessibility", defaultValue: "\(row.headline) \(gifts).",
                      comment: "Stamp book, VoiceOver for a keepsake medal: the warm count sentence ('You've written 2 journal moments.'), then its gifts ('1 gift on the shelf').")
    }
}
