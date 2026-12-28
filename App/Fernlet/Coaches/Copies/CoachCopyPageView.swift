import FernletCoachPairing
import FernletLook
import FernletUI
import SwiftUI

/// Which copy, for whoever opens its page.
struct CoachCopyPlace: Hashable {
    /// The coach's own id.
    let coachID: UUID
    /// The copy's.
    let id: UUID
}

/// Opens the page of a copy above the page this is on, once there is one to show.
struct CoachCopyDestination: ViewModifier {
    let store: FernletStore
    @Binding var place: CoachCopyPlace?

    func body(content: Content) -> some View {
        content.navigationDestination(item: $place) { CoachCopyPage(store: store, coachID: $0.coachID, id: $0.id) }
    }
}

/// One copy a coach gave: the clips of the person, what to work on, and what was measured. It closes once the copy is gone, and when
/// nothing about a coach may be shown.
struct CoachCopyPage: View {
    let store: FernletStore
    /// The coach's own id.
    let coachID: UUID
    /// The copy's.
    let id: UUID
    @State private var isDeleting = false
    /// Clips the phone can't open.
    @State private var unreadable: Set<CoachKeptFile> = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let copy = store.copiesToShow(from: coachID).first { $0.id == id }, coach = store.coachNameInSentence(coachID)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let copy { page(copy, coach: coach) }
            }
            .padding(18)
        }
        .fernletPageBackground()
        .fernletPushedPage(verbatim: copy.map { CoachMeetCopy.with(coach, on: $0.made) } ?? CoachMeetCopy.copiesFromSessions)
        .onAppear { if copy == nil { dismiss() } }
        .onChange(of: copy == nil) { _, isGone in
            guard isGone else { return }
            isDeleting = false
            dismiss()
        }
        .sheet(isPresented: $isDeleting) {
            CoachCopyDeleteSheet(words: copy.map { .one($0, coach: coach) }, delete: { try store.coachFiles.deleteCopy(id, from: coachID) },
                                 onClose: { isDeleting = false })
                .fernletSheet()
                .worldDesignLanguage()
        }
        .accessibilityIdentifier("coach.copyPage")
    }

    @ViewBuilder private func page(_ copy: CoachKeptCopy, coach: String) -> some View {
        let content = CoachCopyContent(copy, unreadable: unreadable), vault = store.coachFiles.vault
        CoachCopyOnlyHere(sentence: CoachMeetCopy.copyIsNowhereElse)
        if !content.clips.isEmpty {
            CoachCopyClips(content: content, vault: vault) { unreadable.insert($0) }
        }
        if !content.advice.isEmpty {
            FernletFramedSection(header: Text(verbatim: CoachMeetCopy.workOnHeading)) {
                ForEach(content.advice) { CoachCopyAdviceRow(advice: $0, vault: vault) }
            }
        }
        if !content.measurements.isEmpty {
            FernletFramedSection(header: Text(verbatim: CoachMeetCopy.measuredTogether)) {
                ForEach(content.measurements) { FernletKeyValueRow(key: Text(verbatim: $0.name), value: Text(verbatim: $0.value), showsRule: false) }
            }
        }
        let foot = [CoachMeetCopy.keepsThisToo(coach)] + (copy.document.clips.isEmpty ? [] : [CoachMeetCopy.canAskForClips(coach)])
        CoachMeetFoot(text: foot.joined(separator: " "))
        CoachCopyDeleteLink(title: CoachMeetCopy.deleteCopy) { isDeleting = true }
    }
}

/// The clips, two beside each other, or under each other at accessibility text sizes. Each plays where it is.
private struct CoachCopyClips: View {
    let content: CoachCopyContent
    let vault: CoachFileVault
    let onUnreadable: (CoachKeptFile) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let column = GridItem(.flexible(), spacing: 12, alignment: .top)
        VStack(alignment: .leading, spacing: FernletFrameRule.labelGap) {
            SectionLabel(Text(verbatim: content.film)).padding(.horizontal, 4)
            LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize ? [column] : [column, column], spacing: 12) {
                ForEach(content.clips) { clip in
                    CoachVideoPlayerView(entry: clip.entry, vault: vault, label: clip.label) { onUnreadable(clip.entry) }
                }
            }
        }
    }
}

/// What to work on in one exercise, beside a small picture from its first clip.
private struct CoachCopyAdviceRow: View {
    let advice: CoachCopyContent.Advice
    let vault: CoachFileVault
    @State private var still: CGImage?

    var body: some View {
        HStack(spacing: 12) {
            if let still {
                Image(decorative: still, scale: 1).resizable().scaledToFill().frame(width: 54, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(WorldPalette.ink, lineWidth: 2))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: advice.exercise).font(FernletFramedFont.rowTitleBold).fernletWrappingText()
                Text(verbatim: advice.text).font(FernletFramedFont.body).fernletWrappingText()
            }
            .foregroundStyle(WorldPalette.bark)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 11)
        .accessibilityElement(children: .combine)
        .task(id: advice.clip) { await makeStill() }
    }

    private func makeStill() async {
        guard let clip = advice.clip, let playback = CoachVideoPlayback(entry: clip, vault: vault) else { return }
        if await playback.prepare() { still = playback.still }
        playback.close()
    }
}
