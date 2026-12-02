import SwiftUI
import FernletDomainModel
import FernletUI

/// The closet as Sprout's inventory (game feel item 4, review page "Sprout's Closet", draft 2, approved by the
/// owner 2026-12-02): Sprout with its four slots and Look + Shop on top, then tabs per type with counts, one
/// thin sort-and-search row (pinned once you scroll), and the grid. All groups by type under folding wooden
/// signs; the sort is separate, so Newest on All is one flat grid. No limit on items; it opens on All.
///
/// A tap wears a piece or takes it off; the long press (and VoiceOver's actions) holds Edit drawing, Rename,
/// List in your shop and Delete, with today's refusal alerts and today's audited delete. Starter pieces (today's
/// built-in accessory, clothing and side item) sit in their tabs with a leaf pip. Pushed within the passport's
/// or the Customize page's navigation stack, so it pushes the Creation Studio without nesting sheets.
struct WardrobeView: View {
    var store: FernletStore
    /// Forwarded to every ``CreationStudioView`` pushed from here so the host can block a dismiss over an
    /// unsaved drawing. Nil when there is no host to tell.
    var studioDraftIsDirty: Binding<Bool>? = nil
    /// Whether the closet starts with Sprout's stage (the passport's way in). A slot page's way in leaves it
    /// out, so the two never loop.
    var showsWearing = false
    /// The word on the plate's Back where this page draws its own plate (no World plate above it).
    var backTitle: LocalizedStringResource = ClosetCopy.passport

    @State var tab = ClosetTab.all
    @AppStorage("fernlet.closet.sort") var sortRaw = ClosetSort.byType.rawValue
    /// Folded groups on All · By type, as comma-joined `ItemSlot` raw values. Remembered on this phone.
    @AppStorage("fernlet.closet.folded") var foldedRaw = ""
    @State var query = ""
    @State var isSearching = false
    @State var note: LocalizedStringResource?
    @State var noteID = UUID()
    @State var shopAlert: ShopAlert?
    /// Deleting a designed item is irreversible, so the menu only ever ASKS.
    @State var pendingDelete: DestructiveConfirmation?
    @State var renaming: CustomizationItem?
    @State var renameText = ""
    @State var isDesigningNewItem = false
    @State var newItemSlot: ItemSlot?
    /// The studio for an EXISTING item, by id: the studio saves through the store, so a value-keyed route
    /// would change identity on save and tear its own destination down mid-flight.
    @State var editingItemID: UUID?
    @State var isShowingShop = false
    @State var isShowingLook = false
    /// A starter piece's color page (Accessory, Clothing or Side item).
    @State var openSlot: CustomizeSlot?
    @State var peek = CustomizePeek()
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) var reduceMotion

    /// "Wardrobe", the page's title on the plate.
    static let title = LocalizedStringResource("Wardrobe", comment: "Wardrobe page title: the companion's closet of designed items")

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                    if showsWearing {
                        ClosetStage(store: store, note: note, openSlot: { open($0, proxy: proxy) },
                                    openLook: { isShowingLook = true }, openShop: { isShowingShop = true })
                    }
                    Section { closetContent } header: { pinnedBar.id(Self.tabsAnchorID) }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .fernletPageBackground()
        .closetPage(Self.title, back: backTitle, trailing: { CustomizeCoinPill(balance: store.coinBalance) })
        .task(id: noteID) {
            // A newer change restarts the wait (cancelling this one), so a cancelled wait leaves the line be.
            do { try await Task.sleep(for: .seconds(2.5)) } catch { return }
            note = nil
        }
        .fernletPrompt(shopAlert?.title ?? Text(verbatim: ""), isPresented: $shopAlert.isPresent(), presenting: shopAlert,
                       tone: .problem) { _ in FernletPromptButton("OK") } message: { $0.message(in: .wardrobe) }
        .destructiveConfirmation($pendingDelete)
        .alert(Text(ClosetCopy.renameTitle(renaming.map(displayName) ?? "")), isPresented: isRenaming) {
            TextField(String(localized: ClosetCopy.renameField), text: $renameText,
                      prompt: .fieldPrompt(verbatim: String(localized: ClosetCopy.renameField)))
                .accessibilityIdentifier("closet.rename.field")
            Button(String(localized: ClosetCopy.cancel), role: .cancel) { renaming = nil }
            Button(String(localized: ClosetCopy.save)) { commitRename() }
        }
        .sheet(isPresented: $isShowingLook) {
            ClosetLookSheet(store: store, isStudioDraftDirty: studioDraftIsDirty ?? .constant(false))
        }
        .navigationDestination(isPresented: $isDesigningNewItem) {
            CreationStudioView(store: store, draftIsDirty: studioDraftIsDirty, onExit: { isDesigningNewItem = false },
                               initialSlot: newItemSlot)
        }
        .navigationDestination(item: $editingItemID) { id in editor(forItemID: id) }
        .navigationDestination(item: $openSlot) { slot in
            CustomizeSlotPage(store: store, slot: slot, peek: $peek, isStudioDraftDirty: studioDraftIsDirty ?? .constant(false))
        }
        .navigationDestination(isPresented: $isShowingShop) {
            YourShopView(store: store).fernletPushedPage("Your shop")
        }
    }

    /// The tabs and the sort row, pinned under the plate once Sprout scrolls away.
    private var pinnedBar: some View {
        VStack(spacing: 8) {
            ClosetTabBar(tab: $tab, counts: ClosetLayout.counts(pieces))
            if hasOwnItems {
                ClosetSortRow(tab: tab, sort: sortBinding, query: $query, isSearching: $isSearching)
            }
        }
        .padding(.vertical, 6)
        .background(WorldPalette.page)
    }

    @ViewBuilder
    private var closetContent: some View {
        let sections = ClosetLayout.sections(pieces, tab: tab, sort: sort, query: query, folded: folded)
        let found = sections.contains { !$0.pieces.isEmpty }
        if !query.isEmpty, !found {
            noMatchCard
        } else {
            if !hasOwnItems, tab == .all, query.isEmpty {
                emptyCloset
            } else if query.isEmpty, let slot = tab.slot, !hasOwnItems(in: slot) {
                emptyTabCard(slot)
            }
            ForEach(sections) { section in sectionView(section) }
            Text("Everything you've unlocked stays unlocked.")
                .font(.fernlet(.bodySmall))
                .foregroundStyle(WorldPalette.dim)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .fernletWrappingText()
                .accessibilityIdentifier("wardrobe.unlockedNote")
        }
    }

    @ViewBuilder
    private func sectionView(_ section: ClosetSection) -> some View {
        if let slot = section.slot {
            ClosetSign(slot: slot, count: section.pieces.count, isFolded: section.isFolded) { toggleFold(slot) }
        }
        if !section.isFolded {
            grid(cells(for: section))
        }
    }

    /// A section's tiles, led by its plus unless a search is on or the empty-tab card already offers one.
    private func cells(for section: ClosetSection) -> [ClosetCell] {
        let plusSlot = section.slot ?? tab.slot
        let showsPlus = query.isEmpty && (plusSlot.map(hasOwnItems(in:)) ?? hasOwnItems)
        return (showsPlus ? [.plus(plusSlot)] : []) + section.pieces.map(ClosetCell.piece)
    }

    /// Rows of tiles: a plain stack of rows rather than a lazy grid, which the accessibility audit reads
    /// as losing elements.
    private func grid(_ cells: [ClosetCell]) -> some View {
        let columns = dynamicTypeSize.isAccessibilitySize ? 4 : 5
        let rows = stride(from: 0, to: cells.count, by: columns).map { Array(cells[$0..<min($0 + columns, cells.count)]) }
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: 10) {
                    ForEach(rows[index]) { cell in cellView(cell) }
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func cellView(_ cell: ClosetCell) -> some View {
        let side: CGFloat = dynamicTypeSize.isAccessibilitySize ? 64 : 56
        switch cell {
        case .plus(let slot):
            ClosetPlusTile(slot: slot, side: side) { design(slot) }
        case .piece(let piece):
            ClosetTile(piece: piece, texture: item(for: piece)?.texture, provenance: provenance(piece), side: side) { tap(piece) }
                .contextMenu { menu(for: piece) }
                .accessibilityActions { menu(for: piece) }
        }
    }
}

/// One cell of the closet's grid: the plus that opens the Studio, or a piece.
enum ClosetCell: Identifiable {
    case plus(ItemSlot?)
    case piece(ClosetPiece)

    var id: String {
        switch self {
        case .plus(let slot): "plus." + (slot?.rawValue ?? "any")
        case .piece(let piece): piece.wornKey
        }
    }
}
