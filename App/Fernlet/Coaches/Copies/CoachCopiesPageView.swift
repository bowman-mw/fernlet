import FernletFoundation
import FernletLook
import FernletUI
import SwiftUI

/// "Copies from sessions": what one coach gave the person, a row for each day. It closes with the last one, and when nothing about a
/// coach may be shown.
struct CoachCopiesPage: View {
    let store: FernletStore
    /// The coach's own id.
    let coachID: UUID
    @State private var isDeleting = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let copies = store.copiesToShow(from: coachID), coach = store.coachNameInSentence(coachID)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if !copies.isEmpty { page(copies, coach: coach) }
            }
            .padding(18)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: CoachMeetCopy.copiesFromSessions)
        .onAppear { if copies.isEmpty { dismiss() } }
        .onChange(of: copies.isEmpty) { _, isEmpty in
            guard isEmpty else { return }
            isDeleting = false
            dismiss()
        }
        .sheet(isPresented: $isDeleting) {
            CoachCopyDeleteSheet(words: copies.count == 1 ? copies.first.map { .one($0, coach: coach) } : .all(copies, coach: coach),
                                 delete: { try store.coachFiles.deleteCopies(from: coachID) }, onClose: { isDeleting = false })
                .fernletSheet()
                .worldDesignLanguage()
        }
        .accessibilityIdentifier("coach.copiesPage")
    }

    @ViewBuilder private func page(_ copies: [CoachKeptCopy], coach: String) -> some View {
        CoachCopyOnlyHere(sentence: CoachMeetCopy.copiesAreNowhereElse)
        FernletFramedSection(header: nil) {
            ForEach(copies) { copy in
                NavigationLink { CoachCopyPage(store: store, coachID: coachID, id: copy.id) } label: { CoachCopyRow(copy: copy) }
                    .buttonStyle(FernletRowButtonStyle())
                    .accessibilityIdentifier("coach.copies.row")
            }
        }
        CoachMeetFoot(text: CoachMeetCopy.gaveYouThese(coach))
        CoachCopyDeleteLink(title: copies.count == 1 ? CoachMeetCopy.deleteCopy : CoachMeetCopy.deleteCopies(copies.count)) { isDeleting = true }
    }
}

/// "Fri 11 Dec" over "3 clips, 2 things to work on".
private struct CoachCopyRow: View {
    let copy: CoachKeptCopy

    var body: some View {
        HStack(spacing: 12) {
            CoachMeetIcon(sprite: WorldSprites.flag)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CoachLinkCopy.day(copy.made)).font(FernletFramedFont.rowTitleBold).foregroundStyle(WorldPalette.bark).fernletWrappingText()
                if let counts = CoachCopyContent.counts(of: copy) {
                    Text(verbatim: counts).font(FernletFramedFont.rowDetail).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
            }
            .multilineTextAlignment(.leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The green note over the copies: "Only on this phone." and where they aren't.
struct CoachCopyOnlyHere: View {
    let sentence: String

    private var words: AttributedString {
        var bold = AttributedString(CoachMeetCopy.onlyHere)
        bold.font = FernletFramedFont.bodyBold
        return bold + AttributedString(" " + sentence)
    }

    var body: some View {
        CoachLinkCard(fill: CoachLinkPalette.green) {
            HStack(spacing: 14) {
                CoachMeetIcon(sprite: WorldSprites.lock)
                Text(words).font(FernletFramedFont.body).foregroundStyle(WorldPalette.bark).lineSpacing(2).fernletWrappingText()
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The red words under a page that ask before anything is deleted.
struct CoachCopyDeleteLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(FernletFramedFont.button).foregroundStyle(Color.terracottaInk).multilineTextAlignment(.center).fernletWrappingText()
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("coach.copy.delete")
    }
}

extension FernletStore {
    /// The coach's copies, the newest first. None where nothing about a coach may be shown.
    func copiesToShow(from coachID: UUID) -> [CoachKeptCopy] { mayShowCoaches ? coachFiles.copies(from: coachID) : [] }

    /// The name of the coach with this id of their own, as it stands in a sentence.
    func coachNameInSentence(_ coachID: UUID) -> String {
        CoachMeetName.inSentence(coachesInSettings.first { $0.coachID == coachID }?.name ?? "")
    }
}
