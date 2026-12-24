import FernletLook
import FernletUI
import SwiftUI
import WorldMapStore

/// The last page of the Places book, "Places you return to" (owner, 2026-12-02; `b2-where-been`'s second card
/// laid straight on the paper): each place and its visit count, never a date, most visited first. A tap
/// renames a place; its long-press menu and VoiceOver actions also open it in Apple Maps and delete it (W-14,
/// `ref-del-menu`). A place shows the person's own name, else the name Apple Maps gave again by its
/// reference, else "A place you return to" (offline, or no reference). With no places it says which kinds
/// show here and which never do. "Delete all of it" is pinned at the foot, and stays there with nothing kept.
struct PlacesBookReturnedPage: View {
    let places: [PlaceRecord]
    /// The names Apple Maps gave again for this look, by place id.
    let names: [UUID: WorldPlaceName]
    /// Opens a place with Apple's reference in Apple Maps (form answer 53): the row's long-press menu
    /// and VoiceOver action, beside the rename alert's button.
    let onOpenInMaps: (PlaceRecord) -> Void
    /// Asks to delete a place (its confirmation, `ref-del-confirm`).
    let onDelete: (PlaceRecord) -> Void
    let onRename: (PlaceRecord) -> Void
    /// Asks to delete everything (its confirmation follows).
    let onDeleteAll: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        PrivateBookPage(title: Text(WorldPlacesCopy.returnedTitle), detail: Text(WorldPlacesCopy.countNoDates)) {
            PrivateBookTitle(Text(WorldPlacesCopy.returnedTitle))
            if places.isEmpty {
                PlacesBookNote(WorldPlacesCopy.noPlaces)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(places) { place in
                        PassportBookPalette.rule.frame(height: 1)
                            .accessibilityHidden(true)
                        row(place)
                    }
                }
            }
        } foot: {
            PrivateBookFootLink(title: WorldPlacesCopy.deleteAll, sprite: WorldSprites.bin, spriteLeads: true,
                                ink: Color.terracottaInk, action: onDeleteAll)
                .accessibilityIdentifier("private.places.deleteAll")
        }
    }

    /// One place: its name and visit count; a tap renames it. Its long-press menu (the paper menu)
    /// and its VoiceOver actions are ``WorldPlaceRowAction``'s: Open in Apple Maps with Apple's reference,
    /// and Delete this place; VoiceOver's also Rename.
    private func row(_ place: PlaceRecord) -> some View {
        Button { onRename(place) } label: {
            rowLabel(place)
                .padding(.vertical, 5)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(WorldPlacesCopy.renameHint))
        .fernletContextMenu(addsActions: false) {
            if WorldPlaceRowAction.menu(for: place).contains(.openInMaps) {
                FernletMenuButton(Text(WorldPlaceRowAction.openInMaps.title)) { perform(.openInMaps, on: place) } icon: {
                    WorldSpriteView(sprite: WorldSprites.pin, scale: 2)
                }
            }
            FernletMenuSection {
                FernletMenuButton(Text(WorldPlaceRowAction.delete.title), role: .destructive) { perform(.delete, on: place) } icon: {
                    WorldSpriteView(sprite: WorldSprites.bin, scale: 2, tint: Color.terracottaInk)
                }
            }
        }
        .accessibilityActions {
            ForEach(WorldPlaceRowAction.spoken(for: place), id: \.self) { action in
                Button { perform(action, on: place) } label: { Text(action.title) }
            }
        }
    }

    /// Does `action` to `place`.
    private func perform(_ action: WorldPlaceRowAction, on place: PlaceRecord) {
        switch action {
        case .rename: onRename(place)
        case .openInMaps: onOpenInMaps(place)
        case .delete: onDelete(place)
        }
    }

    /// The place's name and its visit count: side by side, or the count under the name at the accessibility
    /// text sizes.
    private func rowLabel(_ place: PlaceRecord) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            Text(verbatim: WorldPlacesCopy.placeTitle(place, name: names[place.id]))
                .font(PassportBookType.rowName)
                .foregroundStyle(PassportBookPalette.text)
                .fixedSize(horizontal: false, vertical: true)
            if !stacked { Spacer(minLength: 8) }
            Text(verbatim: WorldPlacesCopy.visits(place.visits))
                .font(PassportBookType.body)
                .foregroundStyle(PassportBookPalette.dim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
