import FernletDomainModel
import FernletLook
import FernletUI
import SwiftUI

/// Settings › Sharing (World `b3-sharing-settings`, approved 2026-10-24; supersedes `b2-settings-sharing`):
/// what a recipe the person shares carries, the manual clipboard/paste plan exchange gate, and what
/// trainer summaries include.
///
/// "Recipes you share" is new from the owner's note on the share sheet (2026-10-24): Include notes and
/// Include picture moved here from every share, on by default as the sheet's switches were. The rest is
/// the Sharing page as it was, in framed sections. Every switch writes the synced settings and schedules
/// a save; nothing here sends anything.
struct SharingSettingsView: View {
    var store: FernletStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                FernletFramedSection("Recipes you share") {
                    switchRow("Include notes", sprite: WorldSprites.doc, detail: "Your notes go along with the recipe.",
                              isOn: binding(\.recipeShareIncludesNotes), identifier: "settings.sharing.recipeNotes")
                    switchRow("Include picture", sprite: WorldSprites.photo, detail: "The recipe's photo goes along, if it has one.",
                              isOn: binding(\.recipeShareIncludesPicture), identifier: "settings.sharing.recipePicture")
                }
                FernletFramedSection("Manual plan exchange",
                                     footer: "Copied text leaves Fernlet when you paste it elsewhere. Pasted plans are not from a verified coach, so Fernlet shows every day for review before adding anything.") {
                    SettingsMoreSwitchRow(
                        title: Text("Manual plan exchange")
                            .font(FernletFramedFont.rowTitleBold)
                            .foregroundStyle(WorldPalette.bark),
                        sprite: WorldSprites.swap,
                        short: "Copy a training summary for an AI assistant, then paste its plan into Fernlet.",
                        full: "Lets you copy a training summary and prompt for an AI assistant, then paste its workout plan back into Fernlet.",
                        isOn: binding(\.coachExchangeEnabled), identifier: "settings.sharing.planExchange"
                    )
                }
                trainerSummaries
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 28)
        }
        .fernletPageBackground()
        // In the World panel the title and Back go on the wooden plate (`b1-frame-push`).
        .fernletPushedPage("Sharing settings")
    }

    /// Trainer summaries: the five optional categories, under the line saying they are additions.
    private var trainerSummaries: some View {
        FernletFramedSection(header: Text("Trainer summaries"),
                             footer: Text("These choices apply to every summary prepared from Move or Shortcuts.")) {
            Text("Also include in trainer summaries")
                .font(FernletFramedFont.rowDetailBold)
                .foregroundStyle(WorldPalette.dim)
            switchRow("Your goal", sprite: WorldSprites.target, isOn: binding(\.trainerExportIncludesGoal))
            switchRow("Hydration", sprite: WorldSprites.drop, isOn: binding(\.trainerExportIncludesHydration))
            switchRow("Sleep summaries", sprite: SettingsShortcutSprite.inkMoon, isOn: binding(\.trainerExportIncludesSleep))
            switchRow("Days you were unwell", sprite: WorldSprites.bandage, isOn: binding(\.trainerExportIncludesSickness))
            switchRow("Wellbeing score", sprite: WorldSprites.star, isOn: binding(\.trainerExportIncludesWellbeing))
        }
    }

    /// One switch row: its pixel icon (`sprite`, game feel item 3), the name, an optional line under it,
    /// and the framed switch the root's toggle style draws. `LocalizedStringKey`, so every call site's
    /// literals reach the catalog. The name and line keep the page's bold and dim inks.
    private func switchRow(_ title: LocalizedStringKey, sprite: WorldSprite, detail: LocalizedStringKey? = nil,
                           isOn: Binding<Bool>, identifier: String? = nil) -> some View {
        Toggle(isOn: isOn) {
            SettingsIconRowLabel(
                sprite: sprite,
                title: Text(title)
                    .font(FernletFramedFont.rowTitleBold)
                    .foregroundStyle(WorldPalette.bark),
                detail: detail.map {
                    Text($0)
                        .font(FernletFramedFont.rowDetail)
                        .foregroundStyle(WorldPalette.dim)
                }
            )
        }
        .accessibilityIdentifier(identifier ?? "settings.sharing.toggle")
    }

    /// A settings value as a binding that writes the synced settings and schedules their save.
    private func binding(_ keyPath: WritableKeyPath<FernletSettings, Bool>) -> Binding<Bool> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                store.settings[keyPath: keyPath] = newValue
                store.scheduleSnapshotSave()
            }
        )
    }
}
