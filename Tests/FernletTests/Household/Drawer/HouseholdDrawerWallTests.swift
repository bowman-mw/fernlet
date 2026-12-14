// HouseholdDrawerWallTests.swift
// A source wall. Plan section 18: "The shelf's carrier, the hand-over and the catch-ups don't accept it
// (compile-time, plus a source wall), so 'never sent to the household' is true of the code."

import Foundation
import Testing

@Suite struct HouseholdDrawerWallTests {
    private static let row = "HouseholdDrawerRow"
    private static let sealed = "HouseholdSealedDrawerRecord"

    private func offenders(_ sources: [String: String], _ word: String, except: (String) -> Bool) -> [String] {
        sources.filter { !except(URL(fileURLWithPath: $0.key).lastPathComponent) && $0.value.contains(word) }.keys.sorted()
    }

    @Test func noFileOfTheCoreButTheDrawersOwnNamesADrawerRow() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
        // A wall that scanned nothing proves nothing.
        #expect(sources.count >= 20, "scanned \(sources.count) files")
        let isDrawers: (String) -> Bool = { $0.hasPrefix("HouseholdDrawer") }
        #expect(sources.keys.contains { isDrawers(URL(fileURLWithPath: $0).lastPathComponent) })
        for word in [Self.row, Self.sealed] {
            #expect(offenders(sources, word, except: isDrawers).isEmpty, "\(word)")
        }
    }

    @Test func theShelfsSeamNamesNoDrawerRecordAndTheDrawersSeamNoRow() throws {
        let shelf = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdTransport.swift"))
        #expect(shelf.contains("public protocol HouseholdTransporting"))
        #expect(!shelf.contains(Self.row) && !shelf.contains(Self.sealed))
        let drawer = try #require(HouseholdUnitRepoRoot.source("FernletKit/Sources/FernletDomainModel/HouseholdAccount.swift"))
        #expect(drawer.contains("public protocol HouseholdDrawerCarrying"))
        #expect(!drawer.contains(Self.row))
        // The drawer's carrier is handed none of a shelf's records, and none of a shelf's plan.
        #expect(!drawer.contains(": [HouseholdSealedRecord]") && !drawer.contains("plan: HouseholdTransportPlan"))
    }

    @Test func noOtherModuleNamesAnOpenDrawerRow() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources")
        #expect(sources.count >= 100, "scanned \(sources.count) files")
        #expect(offenders(sources, Self.row) { $0.hasPrefix("HouseholdDrawer") }.isEmpty)
        let carriers = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/CloudKitSync")
        #expect(carriers.count >= 10)
        #expect(offenders(carriers, Self.row) { _ in false }.isEmpty, "a carrier sees sealed bytes only")
    }

    @Test func theDrawersOwnFilesNameNoShelfRowNoHandOverAndNoShelfsCarrier() {
        // The other direction: nothing of the drawer reaches for what carries a shelf.
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
            .filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdDrawer") }
        #expect(sources.count >= 7)
        for word in ["HouseholdLastingRow", "HouseholdTransporting", "HouseholdSealedRecord", "HouseholdReplica", "HouseholdHandOver"] {
            #expect(offenders(sources, word) { _ in false }.isEmpty, "\(word)")
        }
    }

    /// Just you groceries (step 3c): the desk alone puts a line there or takes one out, and nothing of it is on the way to a shelf,
    /// a hand-over or a catch-up.
    @Test func onlyTheGroceryDeskTouchesJustYou() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources")
        let desk: (String) -> Bool = { $0.hasPrefix("HouseholdDrawer") || $0.hasPrefix("HouseholdGroceryDesk") || $0 == "HouseholdGroceryRows.swift" }
        #expect(offenders(sources, ".justYou", except: desk).isEmpty)
        #expect(sources.contains { $0.key.hasSuffix("HouseholdGroceryDesk+Acts.swift") && $0.value.contains("put(.justYou") })
        let app = HouseholdUnitRepoRoot.swiftSources(under: "App/Fernlet")
        #expect(app.count >= 200, "scanned \(app.count) files")
        for word in ["put(.justYou", "visible(.justYou"] { #expect(offenders(app, word) { _ in false }.isEmpty, "\(word)") }
    }

    /// Nor does what passes only in person (step 3a) reach for the drawer: a person's private things are in no
    /// catch-up, and the drawer names none of its rows.
    @Test func whatPassesOnlyInPersonNamesNothingOfTheDrawer() {
        let sources = HouseholdUnitRepoRoot.swiftSources(under: "FernletKit/Sources/FernletHousehold")
        let catchUp = sources.filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdToday") }
        #expect(catchUp.count >= 10, "scanned \(catchUp.count) files")
        for word in [Self.row, Self.sealed, "HouseholdDrawer", "loadDrawer", "saveDrawer"] {
            #expect(offenders(catchUp, word) { _ in false }.isEmpty, "\(word)")
        }
        let drawer = sources.filter { URL(fileURLWithPath: $0.key).lastPathComponent.hasPrefix("HouseholdDrawer") }
        #expect(drawer.count >= 7 && offenders(drawer, "HouseholdToday") { _ in false }.isEmpty)
    }

    @Test func theScannerFindsAPlantedName() {
        let planted = ["/x/HouseholdReplica+Outbox.swift": "func seal(_ row: HouseholdDrawerRow) {}", "/x/HouseholdDrawer.swift": "HouseholdDrawerRow"]
        #expect(offenders(planted, Self.row) { $0.hasPrefix("HouseholdDrawer") } == ["/x/HouseholdReplica+Outbox.swift"])
    }
}
