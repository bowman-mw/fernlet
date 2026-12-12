import Foundation
import Testing
import FernletDomainModel
@testable import Fernlet

/// The Wardrobe's inventory order (game feel item 4, approved 2026-12-02): tabs filter by type, All groups by
/// type under signs, the sort is separate, search looks inside the tab, and starter pieces sit in the tabs.
struct ClosetLayoutTests {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func item(_ name: String, _ slot: ItemSlot, minutes: Double) -> CustomizationItem {
        CustomizationItem(name: name, slot: slot, texture: .blank(for: slot, palette: ItemDesignPalette.hexes),
                          designer: ItemDesigner(id: UUID()), createdAt: start.addingTimeInterval(minutes * 60))
    }

    private func names(_ sections: [ClosetSection]) -> [[String]] {
        sections.map { $0.pieces.map(\.name) }
    }

    @Test func countsIncludeTheStarterPiecesInTheirTabs() {
        let items = [item("Red cap", .hat, minutes: 0), item("Scarf two", .body, minutes: 1)]
        let pieces = ClosetLayout.pieces(items: items, wornIDs: [], appearance: .standard, lastWorn: [:])
        let counts = ClosetLayout.counts(pieces)
        #expect(counts[.all] == 2 + ClosetStarter.allCases.count)
        #expect(counts[.hats] == 3)
        #expect(counts[.face] == 1)
        #expect(counts[.outfits] == 3)
        #expect(counts[.held] == 4)
    }

    @Test func byTypeOnAllGroupsUnderASignPerTypeAndSkipsEmptyTypes() {
        let items = [item("Old cap", .hat, minutes: 0), item("New cap", .hat, minutes: 5)]
        let pieces = ClosetLayout.pieces(items: items, wornIDs: [], appearance: .standard, lastWorn: [:])
            .filter { if case .starter = $0.id { return false } else { return true } }
        let sections = ClosetLayout.sections(pieces, tab: .all, sort: .byType, query: "", folded: [])
        #expect(sections.map(\.slot) == [.hat])
        #expect(names(sections) == [["New cap", "Old cap"]])
    }

    @Test func newestOnAllIsOneFlatGridWithStartersLast() {
        let items = [item("Cap", .hat, minutes: 0), item("Coat", .body, minutes: 9)]
        let pieces = ClosetLayout.pieces(items: items, wornIDs: [], appearance: .standard, lastWorn: [:])
        let sections = ClosetLayout.sections(pieces, tab: .all, sort: .newest, query: "", folded: [])
        #expect(sections.count == 1)
        #expect(sections[0].slot == nil)
        #expect(Array(sections[0].pieces.prefix(2).map(\.name)) == ["Coat", "Cap"])
        #expect(sections[0].pieces.last?.id == .starter(.waterBottle))
    }

    @Test func aTypeTabNeverGroupsAndTreatsByTypeAsNewest() {
        #expect(ClosetSort.byType.effective(on: .hats) == .newest)
        #expect(!ClosetSort.choices(for: .face).contains(.byType))
        #expect(ClosetSort.choices(for: .all).first == .byType)
    }

    @Test func aFoldedSignHidesItsGroupButASearchOpensIt() {
        let pieces = ClosetLayout.pieces(items: [item("Mask", .face, minutes: 0)], wornIDs: [], appearance: .standard,
                                         lastWorn: [:])
        let folded = ClosetLayout.sections(pieces, tab: .all, sort: .byType, query: "", folded: [.face])
        #expect(folded.first { $0.slot == .face }?.isFolded == true)
        let searched = ClosetLayout.sections(pieces, tab: .all, sort: .byType, query: "mask", folded: [.face])
        #expect(searched.first { $0.slot == .face }?.isFolded == false)
    }

    @Test func searchLooksOnlyInsideTheTabIgnoringCase() {
        let items = [item("Red cap", .hat, minutes: 0), item("Red scarf", .body, minutes: 1)]
        let pieces = ClosetLayout.pieces(items: items, wornIDs: [], appearance: .standard, lastWorn: [:])
        let hats = ClosetLayout.sections(pieces, tab: .hats, sort: .newest, query: "RED", folded: [])
        #expect(names(hats) == [["Red cap"]])
        let nothing = ClosetLayout.sections(pieces, tab: .hats, sort: .newest, query: "dragon", folded: [])
        let allEmpty = nothing.allSatisfy { $0.pieces.isEmpty }
        #expect(allEmpty)
    }

    @Test func wornLatelyPutsWhatIsOnFirstThenTheLatestDateThenNewest() {
        let cap = item("Cap", .hat, minutes: 0)
        let coat = item("Coat", .body, minutes: 1)
        let mask = item("Mask", .face, minutes: 2)
        let pieces = ClosetLayout.pieces(items: [cap, coat, mask], wornIDs: [cap.id], appearance: CompanionAppearance(),
                                         lastWorn: [coat.id.uuidString: start.addingTimeInterval(3_600)])
            .filter { if case .starter = $0.id { return false } else { return true } }
        let order = ClosetLayout.ordered(pieces, by: .wornLately).map(\.name)
        #expect(order == ["Cap", "Coat", "Mask"])
    }

    @Test func anUnnamedItemShowsAndSortsByItsTypeName() {
        let pieces = ClosetLayout.pieces(items: [item("", .heldItem, minutes: 0)], wornIDs: [], appearance: .standard,
                                         lastWorn: [:])
        #expect(pieces.first?.name == ItemSlot.heldItem.label)
    }

    @Test func starterPiecesWearAndComeOffThroughTheirOwnField() {
        var look = CompanionAppearance()
        look.accessory = .none
        let leafOn = ClosetStarter.sproutLeaf.worn(in: look)
        #expect(ClosetStarter.sproutLeaf.isWorn(in: leafOn))
        // Glasses have their own field on the face (2026-12-11): they go on with the leaf and come off alone.
        let glassesOn = ClosetStarter.glasses.worn(in: leafOn)
        #expect(ClosetStarter.sproutLeaf.isWorn(in: glassesOn) && ClosetStarter.glasses.isWorn(in: glassesOn))
        #expect(ClosetStarter.glasses.takenOff(from: glassesOn) == leafOn)
        // Taking off a piece that isn't on changes nothing.
        #expect(ClosetStarter.mug.takenOff(from: glassesOn) == glassesOn)
    }

    @Test func aSlotOpensItsOwnTab() {
        for slot in ItemSlot.allCases {
            #expect(ClosetTab(slot: slot).slot == slot)
        }
    }
}
