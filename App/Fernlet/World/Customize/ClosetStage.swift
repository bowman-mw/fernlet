import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

/// The top of the closet (game feel item 4, draft 2's calm top, approved 2026-12-02): Sprout as it looks
/// now with the four slots round it, and Look and Shop under it. A slot shows what's worn there, dashed when
/// empty; tapping it opens that type's tab. A decoy session shows the fresh passport's look.
struct ClosetStage: View {
    var store: FernletStore
    /// The short line after a change ("Now wearing Red cap"), shown for a moment.
    let note: LocalizedStringResource?
    let openSlot: (ItemSlot) -> Void
    let openLook: () -> Void
    let openShop: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 6))
        layout {
            pair(.hat, .face)
            center.frame(maxWidth: .infinity)
            pair(.body, .heldItem)
        }
        .padding(10)
        .background(WorldPalette.paper, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(WorldPalette.ink, lineWidth: 2))
        .background { RoundedRectangle(cornerRadius: 10).fill(WorldPalette.ink).offset(y: 3) }
    }

    private var center: some View {
        VStack(spacing: 6) {
            let now = WorldCompanionLook.current(store: store, at: Date(), night: .awake)
            WorldCompanionCanvas(grid: WorldCompanionPainter.paint(state: now.state, look: now.look, pose: now.pose,
                                                                   increasedContrast: contrast == .increased),
                                 scale: 4, footprint: .frame)
                .accessibilityHidden(true)
            if let note {
                Text(note).font(.fernlet(.labelSmall)).foregroundStyle(WorldPalette.bark)
                    .multilineTextAlignment(.center).fernletWrappingText()
            }
            HStack(spacing: 6) {
                chip(ClosetCopy.look, sprite: ClosetSprites.palette, id: "closet.look", action: openLook)
                chip(ClosetCopy.shop, sprite: FriendsSprites.shop, id: "closet.shop", action: openShop)
            }
        }
    }

    private func pair(_ top: ItemSlot, _ bottom: ItemSlot) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            slotButton(top)
            slotButton(bottom)
        }
    }

    private func slotButton(_ slot: ItemSlot) -> some View {
        let worn = ClosetStageSlot.worn(in: slot, store: store)
        return Button { openSlot(slot) } label: {
            VStack(spacing: 3) {
                Group {
                    switch worn {
                    case .item(let item): CustomItemThumbnail(texture: item.texture, size: 46)
                    case .starter(let starter): WorldSpriteView(sprite: ClosetSprites.art(for: starter), scale: 3)
                    case .none: Color.clear
                    }
                }
                .frame(width: 52, height: 52)
                .background(worn == .none ? Color.clear : WorldPalette.sage, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(worn == .none ? WorldPalette.dim : WorldPalette.ink,
                                                                        style: StrokeStyle(lineWidth: 2, dash: worn == .none ? [4, 3] : [])))
                Text(verbatim: slot.label).font(.fernlet(.labelSmall)).foregroundStyle(WorldPalette.bark)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: slot.label))
        .accessibilityValue(Text(verbatim: worn.name ?? CompanionAccessory.none.label))
        .accessibilityIdentifier("closet.slot.\(slot.rawValue)")
    }

    private func chip(_ title: LocalizedStringResource, sprite: WorldSprite, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                WorldSpriteView(sprite: sprite, scale: 2)
                Text(title).font(.fernlet(.label))
            }
            .foregroundStyle(WorldPalette.bark)
            .padding(.horizontal, 9).frame(minHeight: 36)
            .background(WorldPalette.paperLight, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(WorldPalette.ink, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .fernletTapTarget()
        .accessibilityIdentifier(id)
    }
}

/// What a slot beside Sprout shows: the person's own item first, else a starter piece, else nothing.
enum ClosetStageSlot: Equatable {
    case item(CustomizationItem)
    case starter(ClosetStarter)
    case none

    /// The worn piece's name, nil when the slot is empty.
    var name: String? {
        switch self {
        case .item(let item): item.name.isEmpty ? item.slot.label : item.name
        case .starter(let starter): starter.name
        case .none: nil
        }
    }

    /// What `slot` holds now; a decoy session holds nothing but the standard look's leaf.
    @MainActor
    static func worn(in slot: ItemSlot, store: FernletStore) -> ClosetStageSlot {
        let isDecoy = store.duressSessionActive
        if !isDecoy, let item = store.equippedCustomItems.first(where: { $0.slot == slot }) { return .item(item) }
        let look = isDecoy ? CompanionAppearance.standard : store.settings.companionAppearance
        if let starter = ClosetStarter.allCases.first(where: { $0.slot == slot && $0.isWorn(in: look) }) { return .starter(starter) }
        return .none
    }
}

/// Look (game feel item 4, draft 2): Body, Hair, Eyes, Pattern and Backdrop in a half sheet that stops
/// below Sprout, so every change shows on the stage. Each tile opens today's page for it, unchanged.
struct ClosetLookSheet: View {
    var store: FernletStore
    @Binding var isStudioDraftDirty: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var openSlot: CustomizeSlot?
    @State private var peek = CustomizePeek()

    /// The slots the sheet holds (Hair included: owner's pick Q2 A).
    static let slots: [CustomizeSlot] = [.body, .hair, .eyes, .pattern, .background]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(ClosetCopy.lookTitle(CustomizeNightCopy.companionName(store)))
                            .font(WorldType.plateTitle).foregroundStyle(WorldPalette.bark)
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 8)
                        WorldCloseButton { dismiss() }
                    }
                    PassportSproutPairs {
                        ForEach(summaries, id: \.slot) { tile($0) }
                    }
                    Text("Everything you've unlocked stays unlocked.")
                        .font(.fernlet(.bodySmall)).foregroundStyle(WorldPalette.dim).fernletWrappingText()
                }
                .padding(20)
            }
            .background { WorldPageBackground().ignoresSafeArea() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(item: $openSlot) { slot in
                CustomizeSlotPage(store: store, slot: slot, peek: $peek, isStudioDraftDirty: $isStudioDraftDirty)
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var summaries: [CustomizeSlotSummary] {
        CustomizeSlotSummary.all(appearance: store.settings.companionAppearance, equipped: store.equippedCustomItems,
                                 isDecoy: store.duressSessionActive)
            .filter { Self.slots.contains($0.slot) }
    }

    private func tile(_ summary: CustomizeSlotSummary) -> some View {
        let title = AddressedCopy.plain(summary.slot.title)
        let look = store.duressSessionActive ? CompanionAppearance.standard : store.settings.companionAppearance
        return Button { openSlot = summary.slot } label: {
            PassportSproutButtonFace(label: title, value: summary.value) {
                CustomizeSlotIcon(slot: summary.slot, appearance: look, state: store.liveCompanionState)
            } trailing: { EmptyView() }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: summary.value))
        .accessibilityInputLabels([Text(verbatim: title)])
        .accessibilityIdentifier("closet.look.\(summary.slot.token)")
    }
}
