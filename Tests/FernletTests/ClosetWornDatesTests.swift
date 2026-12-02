import Foundation
import Testing
import FernletDomainModel
import FernletPersistence
import LocalPersistence
import CloudKitSync
import DiaryStore
@testable import Fernlet

/// The Wardrobe's "Worn lately" sort reads `FernletSettings.lastWornAtByItemID` (owner's pick Q4, game feel
/// item 4, 2026-12-02): stamped when a piece goes on, pruned when an item is deleted, newest-wins on a sync,
/// optional on decode so older blobs still load, and never part of the item a friend's phone receives.
@MainActor
struct ClosetWornDatesTests {
    private let day = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func anOlderSettingsBlobWithoutTheFieldStillDecodes() throws {
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(FernletSettings())) as? [String: Any] ?? [:]
        json.removeValue(forKey: "lastWornAtByItemID")
        let decoded = try JSONDecoder().decode(FernletSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.lastWornAtByItemID.isEmpty)
    }

    @Test func theDatesRoundTripThroughTheSyncedBlob() throws {
        var settings = FernletSettings()
        settings.lastWornAtByItemID = ["starter.mug": day]
        let decoded = try JSONDecoder().decode(FernletSettings.self, from: JSONEncoder().encode(settings))
        #expect(decoded.lastWornAtByItemID == ["starter.mug": day])
    }

    @Test func equippingStampsTheItemAndDeletingPrunesIt() {
        let store = makeStore()
        let id = UUID()
        store.diary.equipCustomItem(id: id, slot: .hat)
        #expect(store.settings.lastWornAtByItemID[id.uuidString] != nil)
        store.diary.clearEquipReferences(forItemID: id)
        #expect(store.settings.lastWornAtByItemID[id.uuidString] == nil)
    }

    @Test func aStarterPieceIsStampedUnderItsOwnKey() {
        let store = makeStore()
        store.diary.recordWorn(key: ClosetStarter.mug.wornKey, at: day)
        #expect(store.settings.lastWornAtByItemID["starter.mug"] == day)
    }

    @Test func aSyncKeepsTheNewerDatePerPiece() {
        let store = makeStore()
        store.diary.recordWorn(key: "a", at: day.addingTimeInterval(100))
        store.diary.recordWorn(key: "b", at: day)
        var remote = store.settings
        remote.lastWornAtByItemID = ["a": day, "b": day.addingTimeInterval(50), "c": day]
        store.diary.applyDiarySlice(snapshot(with: remote))
        #expect(store.settings.lastWornAtByItemID["a"] == day.addingTimeInterval(100))
        #expect(store.settings.lastWornAtByItemID["b"] == day.addingTimeInterval(50))
        #expect(store.settings.lastWornAtByItemID["c"] == day)
    }

    @Test func theItemAFriendReceivesCarriesNoWornDate() throws {
        let item = CustomizationItem(name: "Cap", slot: .hat, texture: .blank(for: .hat, palette: ItemDesignPalette.hexes),
                                     designer: ItemDesigner(id: UUID()))
        let json = String(decoding: try JSONEncoder().encode(item), as: UTF8.self).lowercased()
        #expect(!json.contains("worn"))
    }

    // MARK: - Helpers

    private func snapshot(with settings: FernletSettings) -> FernletSnapshot {
        FernletSnapshot(todayKey: "2026-12-02", day: FernletDay(date: "2026-12-02"), settings: settings,
                        recentMeals: [], previousJournals: [], memories: [], goals: [], workshop: WorkshopData())
    }

    private func makeStore() -> FernletStore {
        let controller = PersistenceController(inMemory: true)
        let legacyURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("json")
        return FernletStore(
            date: day,
            repository: CoreDataFernletRepository(
                controller: controller,
                legacyRepository: LocalFernletRepository(fileURL: legacyURL)
            ),
            savedRecipeRepository: SavedRecipeRepository(
                controller: controller,
                legacyRepository: LegacySavedRecipeJSONRepository(fileURL: legacyURL)
            ),
            customItemRepository: CustomItemRepository(controller: controller),
            coinLedgerRepository: CoinLedgerRepository(controller: controller),
            milestoneLedgerRepository: MilestoneLedgerRepository(controller: controller),
            photoDocumentsDirectory: uniquePhotoDirectory()
        )
    }
}
