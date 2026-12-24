// HouseholdHousePage.swift
// Fernlet
//
// Inside the household's house (step 4a; the drawings' `a2`, `h1`, `s3`): the room with everyone who lives here, then a tile for
// each room of the house that is on on this device (Groceries, Plants, Pets, Gym; Plants and Pets only once step 4b gives them),
// and Decorate where the room may be changed here, then Manage. Two to a row, the last one wide when they are odd; one to a row at
// accessibility sizes. Each tile is one VoiceOver stop, its name and then what is in it.
//
// The page is a snapshot taken as it opens: somebody else's change shows from the next opening, a change made here at once.

import FernletDomainModel
import FernletHousehold
import FernletLook
import FernletUI
import SwiftUI

/// The sheet the house opens in: its own stack under the wooden plate, the household's name and Sprout's house on it.
struct HouseholdHouseSheet: View {
    let board: HouseholdHouseBoard
    var actions = HouseholdHouseActions.inert
    /// Decorate opens with the page, in a DEBUG test scene.
    var opensDecorate = false
    /// The decoration a DEBUG test scene starts Decorate with.
    var decorating: HouseholdHouseDecorating?
    let onClose: () -> Void

    var body: some View {
        WorldPanelFrame(panel: .friends, title: board.household, icon: WorldPlaceSprites.house, onClose: onClose) {
            NavigationStack {
                HouseholdHousePage(board: board, actions: actions, opensDecorate: opensDecorate, decorating: decorating).equatable()
            }
        }
    }
}

/// The house's page.
///
/// **Equatable, and whoever shows it applies `.equatable()`:** the stack rebuilds a page from its destination closure on each of its
/// updates, with new closures; this one has a destination of its own and would loop (see `HouseholdGroceryPage`).
struct HouseholdHousePage: View, Equatable {
    let board: HouseholdHouseBoard
    var actions = HouseholdHouseActions.inert
    /// Decorate opens with the page, in a DEBUG test scene.
    var opensDecorate = false
    /// The decoration a DEBUG test scene starts Decorate with.
    var decorating: HouseholdHouseDecorating?

    /// Equal on what it draws; the closures are the host's and do not count.
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.board == rhs.board && lhs.opensDecorate == rhs.opensDecorate && lhs.decorating == rhs.decorating
    }

    /// The manage row shows only where the host offers it.
    private var manage: (() -> Void)? { actions.openManage }

    @State private var showsDecorate = false
    @State private var hasOpened = false
    /// The room as this person left Decorate, shown until the board has it (their own change shows at once).
    @State private var left: HouseholdHouseRoom?

    var body: some View {
        TimelineView(.everyMinute) { timeline in
            HouseholdPageColumn {
                HouseholdHouseRoomScene(room: room, people: board.people, pets: board.petLooks,
                                        isEvening: Self.isEvening(board, at: timeline.date))
                notice
                HouseholdHouseTiles(tiles: tiles)
                if let manage { HouseholdHouseManageButton(household: board.household, action: manage) }
                HouseholdNote(text: Text(HouseholdHouseCopy.note)).accessibilityIdentifier("household.house.note")
            }
        }
        .navigationDestination(isPresented: $showsDecorate) {
            HouseholdHouseDecoratePage(household: board.household, room: room, isEvening: Self.isEvening(board, at: Date()),
                                       mayWrite: board.mayWrite, start: decorating, apply: apply).equatable()
        }
        .onAppear {
            guard !hasOpened else { return }
            hasOpened = true
            if opensDecorate { showsDecorate = true }
        }
        .onChange(of: board.room) { _, _ in left = nil }
        .accessibilityIdentifier("household.house.page")
    }

    /// The room drawn: as this person left it, until the board has caught up.
    private var room: HouseholdHouseRoom { left ?? board.room }

    /// Whether to draw the evening: the board's when it says, else dusk and night by the clock.
    static func isEvening(_ board: HouseholdHouseBoard, at date: Date) -> Bool {
        board.isEvening ?? [.dusk, .night].contains(CompanionDayPhase.current(date: date))
    }

    private func apply(_ from: HouseholdHouseRoom, _ to: HouseholdHouseRoom) {
        guard from != to else { return }
        left = to
        actions.apply(from, to)
    }

    // MARK: - Tiles

    /// The tiles, in the drawing's order; only the rooms that are on here.
    var tiles: [HouseholdHouseTile] {
        var tiles: [HouseholdHouseTile] = []
        if let count = board.groceriesToGet {
            tiles.append(HouseholdHouseTile(id: "groceries", sprite: WorldSprites.basket, name: HouseholdHouseCopy.groceries,
                                            detail: Text(HouseholdHouseCopy.toGet(count)), action: actions.openGroceries))
        }
        if let plants = board.plants {
            tiles.append(HouseholdHouseTile(id: "plants", sprite: HouseholdHouseSprites.basil, name: HouseholdHouseCopy.plants,
                                            detail: Text(verbatim: plants.detail), action: actions.openPlants))
        }
        if let pets = board.pets {
            tiles.append(HouseholdHouseTile(id: "pets", sprite: HouseholdHouseSprites.paw, name: HouseholdHouseCopy.pets,
                                            detail: Text(verbatim: pets.detail), action: actions.openPets))
        }
        if let count = board.gymThings {
            tiles.append(HouseholdHouseTile(id: "gym", sprite: HouseholdHouseSprites.dumbbell, name: HouseholdHouseCopy.gym,
                                            detail: Text(HouseholdHouseCopy.things(count)), action: actions.openGym))
        }
        if board.mayWrite {
            tiles.append(HouseholdHouseTile(id: "decorate", sprite: HouseholdTableSprites.lamp, name: HouseholdHouseCopy.decorate,
                                            detail: nil, action: { showsDecorate = true }))
        }
        return tiles
    }

    // MARK: - The notice

    @ViewBuilder private var notice: some View {
        if let notice = board.notice {
            HouseholdHouseNotice(notice: notice, household: board.household, device: board.device)
                .accessibilityIdentifier("household.house.notice")
        }
    }
}

/// One tile: its icon, its name and what is in it.
struct HouseholdHouseTile: Identifiable {
    /// Its token, for the accessibility identifier.
    let id: String
    let sprite: WorldSprite
    let name: LocalizedStringResource
    /// What is in it; none for Decorate.
    let detail: Text?
    let action: () -> Void
}

/// The tiles: two to a row, the last wide when they are odd; one to a row at accessibility sizes.
struct HouseholdHouseTiles: View {
    let tiles: [HouseholdHouseTile]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let perRow = dynamicTypeSize.isAccessibilitySize ? 1 : 2
        VStack(spacing: 12) {
            // R2: at most five tiles, so three rows.
            ForEach(Array(stride(from: 0, to: tiles.count, by: perRow)), id: \.self) { start in
                let row = Array(tiles[start ..< min(start + perRow, tiles.count)])
                HStack(alignment: .top, spacing: 12) {
                    ForEach(row) { tile in
                        HouseholdHouseTileButton(tile: tile, isWide: row.count < perRow || perRow == 1)
                    }
                }
            }
        }
    }
}

/// A tile as a button (`tile` in the drawings).
private struct HouseholdHouseTileButton: View {
    let tile: HouseholdHouseTile
    /// Alone on its row: the icon beside the words.
    let isWide: Bool
    @Environment(\.fernletFramedLook) private var look

    var body: some View {
        Button(action: tile.action) {
            Group {
                if isWide {
                    HStack(alignment: .center, spacing: 12) { icon; words }
                } else {
                    VStack(alignment: .leading, spacing: 6) { icon; words }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .fernletFrameRulePiece(.tile, fill: look?.paper ?? WorldPalette.paper, cornerRadius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("household.house.tile.\(tile.id)")
    }

    private var icon: some View {
        WorldPlaqueIcon(sprite: tile.sprite, scale: 2)
            .frame(width: 36, height: 36)
            .fernletFrameRulePiece(.iconSquare, fill: WorldPalette.sage, cornerRadius: 8)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tile.name)
                .font(FernletFramedFont.bodyBold)
                .foregroundStyle(look?.text ?? WorldPalette.bark)
                .fernletWrappingText()
            if let detail = tile.detail {
                detail
                    .font(FernletFramedFont.note)
                    .foregroundStyle(look?.dim ?? WorldPalette.dim)
                    .fernletWrappingText()
            }
        }
    }
}

/// "Manage" under the tiles (owner, 2026-12-17): the household's own page, with who lives here and what is shared.
private struct HouseholdHouseManageButton: View {
    let household: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(HouseholdHouseCopy.manage).frame(maxWidth: .infinity)
        }
        .buttonStyle(ActionPillButtonStyle(.secondary))
        .accessibilityHint(Text(HouseholdHouseCopy.manageHint(household)))
        .accessibilityIdentifier("household.house.manage")
    }
}

/// The household's notice over the house's tiles, as the other rooms of the house say it.
struct HouseholdHouseNotice: View {
    let notice: HouseholdNotice
    let household: String
    let device: String

    var body: some View {
        switch notice {
        case .changesWaiting(let count):
            HouseholdNoticeCard(sprite: HouseholdPageSprites.cloudOff, title: Text(HouseholdPageCopy.changesWaitingTitle(count)),
                                detail: Text(HouseholdPageCopy.changesWaitingLine(device)))
        case .noICloud:
            HouseholdNoticeCard(sprite: HouseholdPageSprites.cloudOff, title: Text(HouseholdPageCopy.noICloudTitle(device)), detail: Text(HouseholdPageCopy.noICloudLine))
        case .iCloudFull:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.iCloudFullTitle), detail: Text(HouseholdPageCopy.iCloudFullLine(device)))
        case .noRoomToShare:
            HouseholdNoticeCard(sprite: SettingsTileArt.cloud, title: Text(HouseholdPageCopy.noRoomTitle), detail: Text(HouseholdPageCopy.noRoomLine(device)))
        case .gettingReady:
            HouseholdNoticeCard(sprite: WorldSprites.clock, title: Text(HouseholdPageCopy.gettingReadyTitle(household)), detail: Text(HouseholdPageCopy.gettingReadyLine))
        case .updateFernlet:
            HouseholdNoticeCard(sprite: FriendsSprites.info, title: Text(HouseholdPageCopy.updateTitle), detail: Text(HouseholdPageCopy.updateLine(device)))
        case .syncOff: EmptyView()
        }
    }
}
