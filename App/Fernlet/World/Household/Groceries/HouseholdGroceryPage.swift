// HouseholdGroceryPage.swift
// Fernlet
//
// Groceries, in a household (step 3c): everyone's list, the person's own, a basket for each, and the field that adds one
// thing. One tick means "I have it, or just got it": the line drops into the basket, which empties for everyone once the whole
// list is ticked, or when somebody carries it in. Nothing here says who added or ticked something, and nothing empties by
// itself with time.
//
// The page is there only while groceries show on this device: switched off, left, or after the duress code, it closes, and the
// recipe book's button under it is today's List again.

import FernletDomainModel
import FernletHousehold
import FernletUI
import SwiftUI

/// What the Groceries page opens over itself.
enum HouseholdGrocerySheet: Identifiable {
    /// Which dinners?
    case dinners
    /// One line, as it was when it was held.
    case line(HouseholdGroceryLine)
    /// What is in a list's basket.
    case basket(HouseholdGroceryList)
    /// What was carried in from a list since the page opened.
    case carried(HouseholdGroceryList)
    /// Share as text.
    case share
    /// What are the basics?
    case basics

    var id: String {
        switch self {
        case .dinners: "dinners"
        case .line(let line): "line-\(line.id)"
        case .basket(let list): "basket-\(list.rawValue)"
        case .carried(let list): "carried-\(list.rawValue)"
        case .share: "share"
        case .basics: "basics"
        }
    }
}

/// The Groceries page.
///
/// **Equatable, and whoever pushes it applies `.equatable()`:** the stack rebuilds a pushed page from its destination closure on
/// each of its updates, with new closures (see `HouseholdFoodShelf`).
struct HouseholdGroceryPage: View, Equatable {
    var store: FernletStore
    /// Opens Which dinners? with the page: the planner's button.
    var startsPicking = false
    /// A day of the week Which dinners? offers: the one the planner showed, or with `nil` this one.
    var plannerWeek: Date?
    /// What opens with the page in a DEBUG test scene, and whether a ticked line hangs in the air there.
    var opening: HouseholdGrocerySheet?
    var holdsDrops = false

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.store === rhs.store && lhs.startsPicking == rhs.startsPicking && lhs.plannerWeek == rhs.plannerWeek }

    @State private var sheet: HouseholdGrocerySheet?
    /// The lines that were just ticked, here or by somebody else, on their way into a basket.
    @State private var dropping: [HouseholdGroceryLine] = []
    /// The name of what the arrow just moved to Just you with sync off, until the note about it is closed.
    @State private var movedHere: String?
    /// Whether the last thing that was to go on a list could not: Just you takes nothing more here.
    @State private var isRefused = false
    @State private var hasOpened = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var board: HouseholdGroceryBoard { store.household.groceries }
    private var actions: HouseholdGroceryActions { store.household.groceryActions }
    /// At the accessibility sizes the field scrolls with the list: pinned it would take the screen.
    private var pinsField: Bool { board.mayWrite && !dynamicTypeSize.isAccessibilitySize }

    /// How long a line takes to drop.
    static let dropSeconds = 0.9

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let scene { HouseholdGroceryCarriedIn(board: board, list: scene, look: store.settings.companionAppearance) { sheet = .carried(scene) } }
                VStack(alignment: .leading, spacing: 14) {
                    HouseholdGroceryNotice(board: board)
                    if board.isEmpty, scene == nil, dropping.isEmpty { emptyList } else { lists }
                    if board.mayWrite, !pinsField { field }
                }
                .padding(.horizontal, 18)
            }
            .padding(.top, scene == nil ? 14 : 0)
            .padding(.bottom, 28)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsField || isRefused {
                VStack(spacing: 10) {
                    if isRefused { refusal }
                    if pinsField { field }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(WorldPalette.page)
                // A container of its own: the page's identifier would go on the field and the share button instead of theirs.
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("groceries.bottom")
            }
        }
        .fernletPageBackground()
        .fernletPushedPage(HouseholdPageCopy.partGroceries)
        .navigationBarTitleDisplayMode(.inline)
        // No floating Done: it would lie over Share, or over the field itself. The return key says Done, and moving the list puts it away.
        .scrollDismissesKeyboard(.immediately)
        .refreshable { await actions.refresh() }
        .sheet(item: $sheet) { sheetView($0).worldDesignLanguage() }
        .onAppear(perform: opened)
        .onDisappear { actions.pageClosed() }
        .onChange(of: board.isOn, initial: true) { _, isOn in if !isOn { leave() } }
        .onChange(of: board.shelf) { before, now in drop(from: before, to: now) }
        .task(id: dropping.map(\.id)) { await land() }
        .onChange(of: scene) { _, list in if let list { sayCarriedIn(list) } }
        .accessibilityIdentifier("groceries.page")
    }

    // MARK: - Opening and closing

    private func opened() {
        actions.pageOpened()
        guard !hasOpened else { return }
        hasOpened = true
        sheet = opening ?? (startsPicking && board.mayWrite ? .dinners : nil)
    }

    private func leave() {
        sheet = nil
        dismiss()
    }

    // MARK: - The drop

    /// The list whose carried-in picture shows: the last one carried in, until something is in its basket again.
    private var scene: HouseholdGroceryList? {
        guard let list = board.lastCarried, board.carried[list]?.lines.isEmpty == false, board.shelf.basket(list).isEmpty else { return nil }
        return list
    }

    /// Says what the picture's words say: the list under VoiceOver's cursor is gone.
    private func sayCarriedIn(_ list: HouseholdGroceryList) {
        let left = board.shelf.open(list).count
        let words = left == 0 ? [HouseholdGroceryCopy.everything, HouseholdGroceryCopy.everythingLine] : [HouseholdGroceryCopy.carriedIn, HouseholdGroceryCopy.carriedLine(left)]
        FernletAnnouncer.system.announce(.success, resolved: words.map { AddressedCopy.plain($0) }.joined(separator: " "))
    }

    /// Lines that were on a list a moment ago and are in its basket now drop into it, whoever ticked them. With Reduce Motion
    /// they are simply there.
    private func drop(from before: HouseholdGroceryShelf, to now: HouseholdGroceryShelf) {
        guard !reduceMotion, before.isOn, now.isOn else { return }
        // R2: the two lists.
        for list in HouseholdGroceryList.allCases {
            let wasOpen = Set(before.open(list).map(\.id)), inBasket = Set(now.basket(list).map(\.id))
            let ticked = now.basket(list).filter { wasOpen.contains($0.id) }
            withAnimation(.easeOut(duration: 0.2)) {
                dropping.removeAll { $0.list == list && !inBasket.contains($0.id) }
                dropping += ticked.filter { line in !dropping.contains { $0.id == line.id } }
            }
        }
    }

    /// The lines in the air land after a moment.
    private func land() async {
        guard !dropping.isEmpty, !holdsDrops else { return }
        do { try await Task.sleep(for: .seconds(Self.dropSeconds)) } catch { return }
        withAnimation(.easeIn(duration: 0.25)) { dropping = [] }
    }

    // MARK: - The lists

    private var emptyList: some View {
        VStack(alignment: .leading, spacing: 14) {
            HouseholdGrocerySign(title: HouseholdGroceryCopy.everyones(0), detail: HouseholdGroceryCopy.noNames)
            FernletCard {
                VStack(alignment: .leading, spacing: 12) {
                    WorldSpriteView(sprite: WorldSprites.basket, scale: 6).frame(maxWidth: .infinity)
                    HouseholdJoinBodyText(text: Text(HouseholdGroceryCopy.empty))
                    if board.mayWrite { pickDinners(isMain: true) }
                }
            }
            basicsLink
        }
        .accessibilityIdentifier("groceries.empty")
    }

    @ViewBuilder private var lists: some View {
        if board.mayWrite, scene == nil {
            HouseholdBody(text: Text(HouseholdGroceryCopy.tip))
            pickDinners(isMain: false)
        }
        if showsEveryones {
            HouseholdGrocerySign(title: HouseholdGroceryCopy.everyones(board.shelf.everyones.count), detail: HouseholdGroceryCopy.noNames)
            section(.everyones)
            if showsHint { HouseholdNote(text: Text(HouseholdGroceryCopy.hold)) }
            basicsLink
        }
        if showsMine {
            HouseholdGrocerySign(title: HouseholdGroceryCopy.justYou(board.shelf.mine.count),
                                 detail: board.syncIsOff ? HouseholdGroceryCopy.onlyOnThis(board.device) : HouseholdGroceryCopy.onlyYou)
            section(.mine)
        }
        syncNote
    }

    /// Everyone's shows while anything is on it or in its basket, and for the way to the basics.
    private var showsEveryones: Bool { isThere(.everyones) || (showsBasics && scene != .everyones) }
    /// Just you is hidden while it is empty.
    private var showsMine: Bool { isThere(.mine) }
    private func isThere(_ list: HouseholdGroceryList) -> Bool {
        !board.shelf.open(list).isEmpty || !board.shelf.basket(list).isEmpty || dropping.contains { $0.list == list }
    }
    /// "Hold a line to change it or take it off": until something is in a basket, and not where the basics' line is.
    private var showsHint: Bool {
        board.mayWrite && !board.shelf.everyones.isEmpty && !showsBasics && scene == nil && board.notice == nil
            && HouseholdGroceryList.allCases.allSatisfy { board.shelf.basket($0).isEmpty }
    }
    private var showsBasics: Bool { board.sharing == .basics && board.mayWrite }

    /// One list: its lines, what is dropping, and its basket without that.
    @ViewBuilder private func section(_ list: HouseholdGroceryList) -> some View {
        let lines = board.shelf.open(list), air = dropping.filter { $0.list == list }
        if !lines.isEmpty {
            HouseholdGroceryCard {
                // R2: bounded by the rows a household holds.
                ForEach(lines) { line in
                    HouseholdGroceryRow(line: line, mayWrite: board.mayWrite, isOpen: sheet?.id == HouseholdGrocerySheet.line(line).id, tick: { tick(line) }, move: { move(line) },
                                        open: { sheet = .line(line) }, remove: { actions.remove(line) })
                }
            }
        }
        ForEach(air) { HouseholdGroceryDroppingLine(line: $0).transition(.asymmetric(insertion: .opacity, removal: .offset(y: 36).combined(with: .opacity))) }
        let inIt = board.shelf.basket(list).filter { line in !air.contains { $0.id == line.id } }
        if !inIt.isEmpty { HouseholdGroceryBasketRow(list: list, lines: inIt) { sheet = .basket(list) } }
        if scene != list, let carried = board.carried[list], !carried.lines.isEmpty {
            HouseholdPageButton(title: Text(HouseholdGroceryCopy.putSomethingBack), sprite: WorldSprites.basket) { sheet = .carried(list) }
                .accessibilityIdentifier("groceries.putSomethingBack")
        }
    }

    private func pickDinners(isMain: Bool) -> some View {
        HouseholdPageButton(title: Text(HouseholdGroceryCopy.pickDinners), kind: isMain ? .primary : .secondary, sprite: WorldSprites.bowlInk) { sheet = .dinners }
            .accessibilityIdentifier("groceries.pickDinners")
    }

    @ViewBuilder private var basicsLink: some View {
        if showsBasics {
            Button { sheet = .basics } label: {
                HStack(spacing: 8) {
                    WorldSpriteView(sprite: HouseholdGrocerySprites.jar, scale: 2)
                    Text(HouseholdGroceryCopy.basics(board.shelf.basics.count)).font(FernletFramedFont.buttonSmall).foregroundStyle(WorldPalette.mossInk).fernletWrappingText()
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("groceries.basics")
        }
    }

    @ViewBuilder private var syncNote: some View {
        if let movedHere, let other = board.otherDevice {
            HouseholdNoticeCard(sprite: HouseholdPageSprites.pad, title: Text(HouseholdGroceryWording.onThisOnly(movedHere, device: board.device)),
                                detail: Text(HouseholdGroceryCopy.syncIsOffLine(other)), onClose: {
                actions.readSyncNote()
                self.movedHere = nil
            })
            .accessibilityIdentifier("groceries.syncNote")
        }
    }

    private var field: some View {
        HouseholdGroceryAddRow(board: board, actions: actions, share: { sheet = .share }, added: { note($0) })
    }

    /// Over the field, where a person who typed or tapped an arrow looks: what they wanted is not there.
    private var refusal: some View {
        HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdGroceryCopy.cantSave), onClose: { isRefused = false })
            .accessibilityIdentifier("groceries.refused")
    }

    // MARK: - Acts

    private func tick(_ line: HouseholdGroceryLine) {
        FernletFeedback.system.play(.tick)
        actions.tick(line)
        // The line leaves the list under VoiceOver's cursor: it is said where it went.
        FernletAnnouncer.system.announce(.status, resolved: [HouseholdGroceryWording.name(line), AddressedCopy.plain(HouseholdGroceryCopy.dropping)].joined(separator: ", "))
    }

    /// Says that something could not go on its list, or takes that off again.
    private func note(_ outcome: HouseholdGroceryChange) {
        isRefused = outcome == .refused
        guard isRefused else { return }
        FernletFeedback.system.play(.failed)
        FernletAnnouncer.system.announce(.error, resolved: AddressedCopy.plain(HouseholdGroceryCopy.cantSave))
    }

    private func move(_ line: HouseholdGroceryLine) {
        let outcome = actions.move(line)
        note(outcome)
        guard outcome != .refused else { return }
        FernletFeedback.system.play(.moved)
        noteMoved(line, to: line.list.other)
    }

    /// The first thing that goes to Just you while sync is off says that it stays on this device.
    private func noteMoved(_ line: HouseholdGroceryLine, to list: HouseholdGroceryList) {
        guard list == .mine, board.syncIsOff, !board.syncNoteWasRead, board.otherDevice != nil else { return }
        movedHere = HouseholdGroceryWording.name(line)
    }

    // MARK: - Sheets

    @ViewBuilder private func sheetView(_ shown: HouseholdGrocerySheet) -> some View {
        switch shown {
        case .dinners: HouseholdGroceryDinnersSheet(board: board, actions: actions, plannerWeek: plannerWeek)
        case .line(let line): HouseholdGroceryLineSheet(store: store, line: line) { noteMoved(line, to: $0) }
        case .basket(let list): HouseholdGroceryBasketSheet(store: store, list: list, showsCarried: false)
        case .carried(let list): HouseholdGroceryBasketSheet(store: store, list: list, showsCarried: true)
        case .share: HouseholdGroceryShareSheet(board: board)
        case .basics: HouseholdGroceryBasicsSheet(store: store)
        }
    }
}

// MARK: - Notices

/// The one notice at the top of the list: that it is paused, or the one the household page shows now, in the list's own words
/// where those differ.
struct HouseholdGroceryNotice: View {
    let board: HouseholdGroceryBoard

    var body: some View {
        if board.isPaused {
            HouseholdNoticeCard(sprite: WorldSprites.lock, title: Text(HouseholdPageCopy.pausedTitle(board.household)), detail: Text(HouseholdGroceryCopy.pausedLine))
                .accessibilityIdentifier("groceries.paused")
        } else if let notice = board.notice {
            card(notice).accessibilityIdentifier("groceries.notice")
        }
    }

    @ViewBuilder private func card(_ notice: HouseholdNotice) -> some View {
        let device = board.device
        switch notice {
        case .changesWaiting(let count):
            HouseholdNoticeCard(sprite: HouseholdPageSprites.cloudOff, title: Text(HouseholdPageCopy.changesWaitingTitle(count)),
                                detail: Text(HouseholdPageCopy.changesWaitingLine(device)))
        case .noICloud:
            HouseholdNoticeCard(sprite: HouseholdPageSprites.cloudOff, title: Text(HouseholdPageCopy.noICloudTitle(device)), detail: Text(HouseholdGroceryCopy.noICloudLine))
        case .iCloudFull:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.iCloudFullTitle), detail: Text(HouseholdPageCopy.iCloudFullLine(device)))
        case .noRoomToShare:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.noRoomTitle), detail: Text(HouseholdPageCopy.noRoomLine(device)))
        case .gettingReady:
            HouseholdNoticeCard(sprite: WorldSprites.clock, title: Text(HouseholdPageCopy.gettingReadyTitle(board.household)), detail: Text(HouseholdPageCopy.gettingReadyLine))
        case .updateFernlet:
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdPageCopy.updateTitle), detail: Text(HouseholdPageCopy.updateLine(device)))
        // Just you's own sign says that sync is off.
        case .syncOff: EmptyView()
        }
    }
}

// MARK: - Carried in

/// The picture after a basket was carried in, what became of the list, and the way to put something back: at the top of the page
/// until something is ticked again or the page is left.
struct HouseholdGroceryCarriedIn: View {
    let board: HouseholdGroceryBoard
    let list: HouseholdGroceryList
    /// The person's companion.
    let look: CompanionAppearance
    let putBack: () -> Void

    var body: some View {
        let left = board.shelf.open(list).count
        VStack(spacing: 14) {
            HouseholdGroceryCarryingScene(look: look)
            VStack(spacing: 14) {
                VStack(spacing: 6) {
                    HouseholdHeading(text: Text(left == 0 ? HouseholdGroceryCopy.everything : HouseholdGroceryCopy.carriedIn))
                    Text(left == 0 ? HouseholdGroceryCopy.everythingLine : HouseholdGroceryCopy.carriedLine(left))
                        .font(FernletFramedFont.body)
                        .foregroundStyle(WorldPalette.bark)
                        .multilineTextAlignment(.center)
                        .fernletWrappingText()
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("groceries.carried")
                if board.mayWrite {
                    HouseholdPageButton(title: Text(HouseholdGroceryCopy.putSomethingBack), sprite: WorldSprites.basket, action: putBack)
                        .accessibilityIdentifier("groceries.putSomethingBack")
                }
            }
            .padding(.horizontal, 18)
        }
    }
}

/// Sprout carrying the basket home over the meadow to the house. With Reduce Motion it is simply there. One picture to
/// VoiceOver.
struct HouseholdGroceryCarryingScene: View {
    let look: CompanionAppearance
    @State private var isHome = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private static let height: CGFloat = 250

    var body: some View {
        ZStack {
            // The day's meadow: the dusk over the whole picture is what dark mode adds, as on the joining screens.
            OnboardingMapMeadow(palette: NatureFogPalette(dark: false, highContrast: contrast == .increased),
                                corridor: 12 ... Self.height, path: 12 ... Self.height)
                .equatable()
            VStack(spacing: 40) {
                HStack(alignment: .bottom, spacing: 16) {
                    WorldSpriteView(sprite: ClosetSprites.flower, scale: 3)
                    WorldSpriteView(sprite: HouseholdCodeSprites.house, scale: 10)
                    WorldSpriteView(sprite: ClosetSprites.flower, scale: 3)
                }
                carrier.offset(x: isHome || reduceMotion ? 0 : -150, y: isHome || reduceMotion ? 0 : 24)
            }
            .padding(.vertical, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .modifier(HouseholdJoinNightDim())
        .clipped()
        .overlay(alignment: .bottom) { WorldPalette.ink.frame(height: 2) }
        .task {
            guard !reduceMotion, !isHome else { return }
            // A slide that starts before the first drawn frame has no place to start from.
            do { try await Task.sleep(for: .milliseconds(34)) } catch { return }
            withAnimation(.easeOut(duration: 1.4)) { isHome = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(HouseholdGroceryCopy.carryingScene))
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("groceries.scene")
    }

    private var carrier: some View {
        HStack(alignment: .bottom, spacing: 0) {
            WorldCompanionSprite(state: .thriving, look: WorldCompanionLook(appearance: look, state: .thriving, asleep: false), pixelScale: 3)
            WorldSpriteView(sprite: WorldSprites.basket, scale: 3.6).padding(.leading, -6)
        }
    }
}
