import FernletCoachPairing
import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// "Delete this copy?": what goes, and what the coach still has.
struct CoachCopyDeleteSheet: View {
    /// What the sheet says about one copy, or about all of a coach's.
    struct Words {
        let title: String, goes: String, theirs: String, delete: String, keep: String

        static func one(_ copy: CoachKeptCopy, coach: String) -> Words {
            let document = copy.document, isWhole = !copy.clips.isEmpty && !document.measurements.isEmpty && document.exercises.contains { $0.workOn?.isEmpty == false }
            return Words(title: CoachMeetCopy.deleteCopyQuestion, goes: isWhole ? CoachMeetCopy.allOfItGoes(copy.clips.count) : CoachMeetCopy.everythingInItGoes,
                         theirs: theirs([copy], coach: coach), delete: CoachMeetCopy.deleteCopy, keep: CoachMeetCopy.keepCopy)
        }

        static func all(_ copies: [CoachKeptCopy], coach: String) -> Words {
            Words(title: CoachMeetCopy.deleteCopiesQuestion(copies.count), goes: CoachMeetCopy.everythingInThemGoes, theirs: theirs(copies, coach: coach),
                  delete: CoachMeetCopy.deleteCopies(copies.count), keep: CoachMeetCopy.keepCopies)
        }

        /// The clips are the coach's to delete also when they never came over.
        private static func theirs(_ copies: [CoachKeptCopy], coach: String) -> String {
            let hasClips = copies.contains { !$0.document.clips.isEmpty }
            return ([CoachMeetCopy.coachHasTheirs(coach)] + (hasClips ? [CoachMeetCopy.askForClips(coach)] : [])).joined(separator: " ")
        }
    }

    /// Nil for a moment while the sheet closes after the last copy went.
    let words: Words?
    /// Throws, with everything as it was, when it can't be done.
    let delete: () throws -> Void
    let onClose: () -> Void
    @State private var hasFailed = false

    var body: some View {
        if let words {
            CoachLinkSheetPage(title: words.title) {
                CoachMeetLines(lines: [.init(sprite: FoodSprites.camera, tint: nil, text: words.goes),
                                       .init(sprite: WorldSprites.xx, tint: WorldPalette.iconInk, text: CoachMeetCopy.noOtherCopy),
                                       .init(sprite: FriendsSprites.people, tint: CoachLinkPalette.icon, text: words.theirs)])
            } footer: {
                if hasFailed { CoachLinkNote(CoachLinkCopy.notWritten, fill: CoachLinkPalette.yellow) }
                CoachLinkButton(title: words.delete, kind: .destructive, identifier: "coach.copy.delete.confirm", action: confirm)
                CoachLinkButton(title: words.keep, kind: .secondary, identifier: "coach.copy.delete.keep", action: onClose)
            }
            .accessibilityIdentifier("coach.copy.deleteSheet")
        }
    }

    private func confirm() {
        do {
            try delete()
            FernletAuditLog.log("coachCopy.deleted")
            onClose()
        } catch {
            hasFailed = true
        }
    }
}
