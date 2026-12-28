import FernletDomainModel
import FernletExerciseArt
import FernletLook
import FernletUI
import SwiftUI

/// "Swap for today": the coach's other exercise in the place of this one, or this one left out, on that day only.
struct CoachExerciseSwapSheet: View {
    let content: CoachExerciseContent
    let source: PlannedExerciseSource
    let sex: BiologicalSex
    let store: FernletStore
    /// The day was changed, so the page of the exercise that isn't in it any more closes.
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    /// As wide as the card is on the narrowest phone.
    private static let pictureWidth: CGFloat = 300

    var body: some View {
        VStack(spacing: 0) {
            SheetHeader(title: Text(verbatim: CoachExerciseCopy.swapForToday), onDone: { dismiss() })
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CoachLinkText(CoachExerciseCopy.swapIntro(content.coach))
                    if let backup = content.backup {
                        offer(backup)
                        CoachLinkButton(title: CoachExerciseCopy.use(CoachExerciseCopy.inSentence(backup.name, nil)), sprite: WorldSprites.check, identifier: "coach.swap.use") {
                            close(after: store.swapForDay(content.name, in: source))
                        }
                    }
                    CoachLinkButton(title: CoachExerciseCopy.skip, kind: .secondary, identifier: "coach.swap.skip") {
                        close(after: store.skipForDay(content.name, in: source))
                    }
                    CoachLinkNote(CoachExerciseCopy.swapNote(content.coach))
                }
                .padding(20)
            }
        }
        .background(WorldPalette.paper.ignoresSafeArea())
        .uxScreenAnchor("sheet.coachSwap")
    }

    private func offer(_ backup: CoachExerciseContent.Backup) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: CoachExerciseCopy.insteadOf(content.titleInSentence))
                .font(FernletFramedFont.noteBold)
                .foregroundStyle(WorldPalette.dim)
                .fernletWrappingText()
                .accessibilityAddTraits(.isHeader)
            CoachLinkCard {
                VStack(alignment: .leading, spacing: 12) {
                    CoachLinkExercisePicture(name: backup.name, sex: sex, width: Self.pictureWidth).frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: ExerciseHowToCatalog.displayName(for: backup.name))
                            .font(FernletFramedFont.cardTitle)
                            .foregroundStyle(WorldPalette.bark)
                            .fernletWrappingText()
                        if let plan = content.plan { CoachLinkText(CoachExerciseCopy.sameSets(plan, needsNoWeight: backup.needsNoWeight), isQuiet: true) }
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Closes the exercise's page with the sheet once the day is changed. When it couldn't be changed any more, only the sheet closes, and
    /// the page behind it shows what is still possible.
    private func close(after changed: Bool) {
        if changed { onChanged() } else { dismiss() }
    }
}
