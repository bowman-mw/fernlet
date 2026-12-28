import FernletLook
import FernletUI
import SwiftUI

/// Settings → Home map → **Download maps** (owner, 2026-12-27): off until the person says yes, here or in setup. Turned
/// on the first time it asks setup's question in the same words; turned off with maps on the iPhone, it offers to
/// delete them.
struct MapDownloadsSwitch: View {
    let maps: MapStoreKeeper
    /// Asks for the regions the person needs now, once downloads are on.
    let onDownload: () -> Void
    @State private var isAsking = false
    @State private var isOfferingDelete = false

    var body: some View {
        Toggle(isOn: binding) {
            SettingsIconRowLabel(sprite: WorldSprites.pin, title: Text(MapsCopy.download), detail: Text(MapsCopy.what))
                .padding(.vertical, 7)
        }
        .accessibilityIdentifier("settings.homeMap.downloadMaps")
        // Both answers are plain, so they look alike (owner 2026-12-27): with one a way out, the other is drawn green.
        .fernletPrompt(Text(MapsCopy.question), isPresented: $isAsking, tone: .serious) {
            FernletPromptButton(Text(MapsCopy.download)) {
                maps.choose(.download)
                onDownload()
            }
            FernletPromptButton(Text(MapsCopy.standard)) { maps.choose(.standard) }
        } message: {
            Text(MapsCopy.privacy)
        }
        .fernletPrompt(Text(MapsCopy.deleteQuestion), isPresented: $isOfferingDelete, tone: .serious) {
            FernletPromptButton(Text(MapsCopy.delete), role: .destructive) {
                FernletFeedback.system.play(maps.deleteMaps() ? .done : .failed)
            }
            FernletPromptButton(Text(MapsCopy.keep), role: .cancel)
        } message: {
            Text(MapsCopy.deleteDetail)
        }
    }

    /// On asks first; off stops downloads at once.
    private var binding: Binding<Bool> {
        Binding(get: { maps.choice == .download }, set: { on in
            guard !on else {
                isAsking = true
                return
            }
            maps.choose(.standard)
            isOfferingDelete = maps.offersDelete
        })
    }
}
