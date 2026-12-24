import FernletLook
import SwiftUI
import FernletDomainModel
import FernletUI

// WardrobeView's data, actions, menus and empty states (game feel item 4, approved 2026-12-02).
extension WardrobeView {
    // MARK: - Data

    /// Every piece the closet shows; a decoy session shows the fresh passport's look with nothing worn.
    var pieces: [ClosetPiece] {
        let isDecoy = store.duressSessionActive
        return ClosetLayout.pieces(items: store.customItems,
                                   wornIDs: isDecoy ? [] : Set(store.equippedCustomItems.map(\.id)),
                                   appearance: isDecoy ? .standard : store.settings.companionAppearance,
                                   lastWorn: store.settings.lastWornAtByItemID)
    }

    var hasOwnItems: Bool { !store.customItems.isEmpty }

    func hasOwnItems(in slot: ItemSlot) -> Bool { store.customItems.contains { $0.slot == slot } }

    func item(for piece: ClosetPiece) -> CustomizationItem? {
        guard case .custom(let id) = piece.id else { return nil }
        return store.customItems.first { $0.id == id }
    }

    func displayName(_ item: CustomizationItem) -> String { item.name.isEmpty ? item.slot.label : item.name }

    /// Who made it, as VoiceOver reads it after the name.
    func provenance(_ piece: ClosetPiece) -> String {
        guard let item = item(for: piece) else {
            return AddressedCopy.plain(ClosetCopy.cameWith(AddressedCopy.argument(CustomizeNightCopy.companionName(store))))
        }
        return store.isSelfDesigned(item) ? String(localized: "designed by you")
            : String(localized: "Designed by \(store.designerDisplayName(for: item))")
    }

    // MARK: - Actions

    /// A tap: wear it, or take it off if it's on (owner's pick Q5 A). Equip lands as `logged`, taking off is
    /// a changed choice (`tick`), as the closet's swipe played before.
    func tap(_ piece: ClosetPiece) {
        let name = piece.name
        switch piece.id {
        case .custom(let id):
            guard let item = store.customItems.first(where: { $0.id == id }) else { return }
            if piece.isWorn { store.unequipCustomSlot(item.slot) } else { store.equipCustomItem(id: id, slot: item.slot) }
        case .starter(let starter):
            let look = store.settings.companionAppearance
            store.setCompanionAppearance(piece.isWorn ? starter.takenOff(from: look) : starter.worn(in: look))
            if !piece.isWorn { store.recordClosetWorn(key: starter.wornKey) }
        }
        FernletFeedback.system.play(piece.isWorn ? .tick : .logged)
        let line = piece.isWorn ? ClosetCopy.tookOff(name) : ClosetCopy.nowWearing(name)
        note = line
        noteID = UUID()
        // Spoken through the addressed reader, which parses Markdown: the item's name, which a person typed,
        // goes in escaped (the drawn line above is a `Text` and needs none).
        let spokenName = AddressedCopy.argument(name)
        let spoken = piece.isWorn ? ClosetCopy.tookOff(spokenName) : ClosetCopy.nowWearing(spokenName)
        FernletAnnouncer.system.announce(.status, resolved: AddressedCopy.plain(spoken))
    }

    func design(_ slot: ItemSlot?) {
        newItemSlot = slot
        isDesigningNewItem = true
    }

    /// A slot beside Sprout: its tab, scrolled so the tabs sit under the plate.
    func open(_ slot: ItemSlot, proxy: ScrollViewProxy) {
        query = ""
        isSearching = false
        tab = ClosetTab(slot: slot)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
            proxy.scrollTo(Self.tabsAnchorID, anchor: .top)
        }
    }

    static var tabsAnchorID: String { "closet.tabs" }

    var sort: ClosetSort { ClosetSort(rawValue: sortRaw) ?? .byType }

    var sortBinding: Binding<ClosetSort> {
        Binding { sort } set: { sortRaw = $0.rawValue }
    }

    var folded: Set<ItemSlot> {
        Set(foldedRaw.split(separator: ",").compactMap { ItemSlot(rawValue: String($0)) })
    }

    func toggleFold(_ slot: ItemSlot) {
        FernletFeedback.system.play(.tick)
        var set = folded
        if set.contains(slot) { set.remove(slot) } else { set.insert(slot) }
        foldedRaw = ItemSlot.allCases.filter(set.contains).map(\.rawValue).joined(separator: ",")
    }

    // MARK: - The long press

    /// The piece's held menu (the paper menu): wear or take off, then what its kind allows. Delete sits under
    /// a rule with the bin, as a removing row does on every menu.
    @FernletMenuRows
    func menu(for piece: ClosetPiece) -> [FernletMenuRow] {
        FernletMenuButton(Text(piece.isWorn ? ClosetCopy.takeOff : ClosetCopy.wear)) { tap(piece) }
        if let item = item(for: piece) {
            FernletMenuButton(Text(ClosetCopy.editDrawing)) { editingItemID = item.id }
            FernletMenuButton(Text(ClosetCopy.rename)) {
                renameText = item.name
                renaming = item
            }
            // Only your own designs can be listed (provenance: no reselling).
            if store.isSelfDesigned(item) {
                FernletMenuButton(Text(item.isShareable ? ClosetCopy.unlist : ClosetCopy.list)) { toggleListing(item) }
            }
            FernletMenuSection {
                FernletMenuButton(Text(ClosetCopy.delete), role: .destructive) { pendingDelete = deleteConfirmation(for: item) } icon: {
                    WorldSpriteView(sprite: WorldSprites.bin, scale: 2, tint: Color.terracottaInk)
                }
            }
        } else if case .starter(let starter) = piece.id {
            FernletMenuButton(Text(ClosetCopy.changeColor)) { openSlot = Self.colorPage(for: starter) }
        }
    }

    /// The Rename prompt's buttons for `item`, which each button keeps: `renaming` may be nil again by the
    /// time a button's action runs.
    @FernletPromptButtons
    func renameButtons(_ item: CustomizationItem) -> [FernletPromptButton] {
        FernletPromptButton(Text(ClosetCopy.cancel), role: .cancel) { renaming = nil }
        FernletPromptButton(Text(ClosetCopy.save), role: .main) { commitRename(item) }
    }

    /// The slot page holding a starter piece's colors.
    static func colorPage(for starter: ClosetStarter) -> CustomizeSlot {
        switch starter.slot {
        case .hat, .face: .accessory
        case .body: .clothing
        case .heldItem: .sideItem
        }
    }

    var isRenaming: Binding<Bool> {
        Binding { renaming != nil } set: { if !$0 { renaming = nil } }
    }

    /// Saves the new name through the Studio's own rules: sanitized and capped; a listed item whose new
    /// name fails the shop's check keeps its old name and shows today's "name flagged" alert.
    func commitRename(_ renamed: CustomizationItem) {
        var item = renamed
        renaming = nil
        let name = ItemNameModeration.sanitizedName(renameText)
        if item.isShareable, !ItemNameModeration.isAllowedForListing(name) {
            FernletFeedback.system.play(.caveat)
            shopAlert = .nameFlagged
            return
        }
        item.name = name
        store.saveCustomItem(item)
    }

    /// The "are you sure" behind Delete. Names the item and what leaving the closet costs, and routes through
    /// the audited app-target confirmation so the deletion leaves the same trail every destructive path does.
    func deleteConfirmation(for item: CustomizationItem) -> DestructiveConfirmation {
        let label = displayName(item)
        return DestructiveConfirmation(
            title: "Delete “\(label)”?",
            message: "It leaves your closet and your companion. This can't be undone.",
            confirmLabel: "Delete",
            auditEvent: "wardrobe.customItem.deleted",
            tone: .ask,
            perform: { store.deleteCustomItem(id: item.id) }
        )
    }

    /// Unlisting is always allowed. Listing goes through the store gate (cap + name moderation); the price
    /// is the item's current price, clamped into range.
    func toggleListing(_ item: CustomizationItem) {
        if item.isShareable {
            store.unlistCustomItem(id: item.id)
            return
        }
        let outcome = store.listCustomItemForSale(id: item.id, price: ClothingShopLimits.clampedPrice(item.price))
        if let cue = Self.listingFeedbackEvent(for: outcome) { FernletFeedback.system.play(cue) }
        switch outcome {
        case .listed: break
        case .notAllowed:
            // Unreachable behind the self-designed gate above; named so a drifted gate isn't silent.
            assertionFailure("toggleListing reached .notAllowed behind the self-designed guard")
        case .nameFlagged: shopAlert = .nameFlagged
        case .capReached: shopAlert = .capReached
        case .storeBanned(let remainingSeconds): shopAlert = .storeBanned(remainingSeconds: remainingSeconds)
        }
    }

    /// What a "List in your shop" feels like once the shop has answered (report B16): a refusal is a
    /// `caveat`; a listing that lands plays nothing extra (the coin pip shows it). Unlisting never refuses.
    static func listingFeedbackEvent(for outcome: FernletStore.ShopListingResult) -> FernletFeedbackEvent? {
        switch outcome {
        case .listed, .notAllowed: nil
        case .nameFlagged, .capReached, .storeBanned: .caveat
        }
    }
}

// WardrobeView's empty states and the edit route.
extension WardrobeView {
    /// The edit-path studio, resolved from the live store so a save is reflected without re-pushing. The item
    /// can vanish underneath us (a delete from another surface); an empty page beats a force-unwrap.
    @ViewBuilder
    func editor(forItemID id: UUID) -> some View {
        if let item = store.customItems.first(where: { $0.id == id }) {
            CreationStudioView(store: store, editingItem: item, draftIsDirty: studioDraftIsDirty,
                               onExit: { editingItemID = nil })
        } else {
            Color.parchment.ignoresSafeArea()
        }
    }

    /// The empty closet (design `b2-wardrobe`, kept): the pixel face, the title, the invitation and the button.
    var emptyCloset: some View {
        FernletCard {
            VStack(spacing: 10) {
                WorldSpriteView(sprite: WorldSprites.face, scale: 4)
                    .padding(.top, 8)
                Text("Your closet is empty")
                    .font(.fernlet(.headerMedium))
                    .foregroundStyle(WorldPalette.bark)
                    .multilineTextAlignment(.center)
                Text("Make the first little thing for your companion to wear. New creations appear on your companion right away, and on the map as pixel art.")
                    .font(.fernlet(.bodySmall))
                    .foregroundStyle(WorldPalette.dim)
                    .multilineTextAlignment(.center)
                    .fernletWrappingText()
                Button("Design your first item") { design(nil) }
                    .buttonStyle(ActionPillButtonStyle(.primary))
                    .accessibilityIdentifier("closet.design.first")
                    .padding(.vertical, 8)
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// A type tab with nothing of the person's own: one plain card that opens the Studio on that type.
    func emptyTabCard(_ slot: ItemSlot) -> some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(ClosetCopy.emptyTabTitle).font(.fernlet(.headerMedium)).foregroundStyle(WorldPalette.bark)
                Text(ClosetCopy.emptyTabDetail).font(.fernlet(.bodySmall)).foregroundStyle(WorldPalette.dim)
                    .fernletWrappingText()
                Button { design(slot) } label: { Text(ClosetCopy.designNew(slot)) }
                    .buttonStyle(ActionPillButtonStyle(.primary))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A search that found nothing: on a type tab, Search everything; and the Studio on this tab's type.
    var noMatchCard: some View {
        FernletCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(ClosetCopy.noMatch(query)).font(.fernlet(.headerMedium)).foregroundStyle(WorldPalette.bark)
                    .fernletWrappingText()
                HStack(spacing: 8) {
                    if tab != .all {
                        Button { tab = .all } label: { Text(ClosetCopy.searchEverything) }
                            .buttonStyle(ActionPillButtonStyle(.secondary))
                    }
                    Button { design(tab.slot) } label: { Text(ClosetCopy.designNew(tab.slot)) }
                        .buttonStyle(ActionPillButtonStyle(.primary))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("closet.search.none")
    }
}
